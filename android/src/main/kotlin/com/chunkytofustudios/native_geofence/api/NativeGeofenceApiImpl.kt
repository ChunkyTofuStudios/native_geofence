package com.chunkytofustudios.native_geofence.api

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import com.chunkytofustudios.native_geofence.Constants
import com.chunkytofustudios.native_geofence.generated.ActiveGeofenceWire
import com.chunkytofustudios.native_geofence.generated.AndroidNotificationSettingsWire
import com.chunkytofustudios.native_geofence.generated.FlutterError
import com.chunkytofustudios.native_geofence.generated.GeofenceWire
import com.chunkytofustudios.native_geofence.generated.NativeGeofenceApi
import com.chunkytofustudios.native_geofence.generated.NativeGeofenceErrorCode
import com.chunkytofustudios.native_geofence.util.GeofenceEvents
import com.chunkytofustudios.native_geofence.receivers.NativeGeofenceBroadcastReceiver
import com.chunkytofustudios.native_geofence.util.ActiveGeofenceWires
import com.chunkytofustudios.native_geofence.util.GeofenceWires
import com.chunkytofustudios.native_geofence.util.NativeGeofencePersistence
import com.chunkytofustudios.native_geofence.util.Notifications
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import kotlin.time.Duration.Companion.seconds

class NativeGeofenceApiImpl(private val context: Context) : NativeGeofenceApi {
    companion object {
        @JvmStatic
        private val TAG = "NativeGeofenceApiImpl"

        // Android allows an app to register up to 100 geofences.
        private const val MAX_GEOFENCES = 100

        // How long to wait before re-creating geofences after an app update. Play services can still
        // remove geofences for about a second after the update, and can trigger a false event for a
        // geofence that is added twice at once, e.g. because the app also creates it when it starts.
        private val RE_CREATE_DELAY = 10.seconds

        // Callbacks of the scheduled re-creation, empty if none is scheduled. Main thread only.
        private val scheduledReCreations = mutableListOf<(Result<Unit>) -> Unit>()

        // IDs of the geofences that are being created or removed, once per request. These must not be
        // re-created from their saved version at the same time. Main thread only.
        private val changingIds = mutableListOf<String>()
    }

    private val geofencingClient = LocationServices.getGeofencingClient(context)

    override fun initialize(callbackDispatcherHandle: Long) {
        context.getSharedPreferences(Constants.SHARED_PREFERENCES_KEY, Context.MODE_PRIVATE)
            .edit()
            .putLong(Constants.CALLBACK_DISPATCHER_HANDLE_KEY, callbackDispatcherHandle)
            .apply()
        Log.d(TAG, "Initialized NativeGeofenceApi.")

        if (NativeGeofencePersistence.getAllGeofenceIds(context).isEmpty()) {
            NativeGeofencePersistence.setGeofencesRegistered(context, true)
        } else if (!NativeGeofencePersistence.areGeofencesRegistered(context)) {
            scheduleReCreation {}
        }
    }

    override fun createGeofence(
        geofence: GeofenceWire,
        callback: (Result<Unit>) -> Unit
    ) {
        changingIds.add(geofence.id)
        addGeofence(geofence).run {
            addOnSuccessListener {
                NativeGeofencePersistence.saveGeofence(context, geofence)
                callback(Result.success(Unit))
            }
            addOnFailureListener {
                callback(Result.failure(getAddGeofenceError(it, geofence.id)))
            }
            addOnCompleteListener { changingIds.remove(geofence.id) }
        }
    }

    override fun setAndroidNotificationSettings(settings: AndroidNotificationSettingsWire) {
        Notifications.saveSettings(context, settings)
        Log.d(TAG, "Saved notification settings.")
    }

    // Re-creates the geofences once Play services is done removing them after an app update.
    fun scheduleReCreation(callback: (Result<Unit>) -> Unit) {
        scheduledReCreations.add(callback)
        if (scheduledReCreations.size > 1) {
            return
        }
        Handler(Looper.getMainLooper()).postDelayed({
            reCreateAfterReboot { result ->
                val callbacks = scheduledReCreations.toList()
                scheduledReCreations.clear()
                callbacks.forEach { it(result) }
            }
        }, RE_CREATE_DELAY.inWholeMilliseconds)
    }

    override fun reCreateAfterReboot(callback: (Result<Unit>) -> Unit) {
        // Until this succeeds, initialize() tries again the next time the app starts.
        NativeGeofencePersistence.setGeofencesRegistered(context, false)
        val geofences = NativeGeofencePersistence.getAllGeofences(context, forReCreation = true)
            .filter { it.id !in changingIds }
        // Added one by one, because a request has the same initial triggers for all of its geofences.
        Tasks.whenAll(geofences.map { addGeofence(it) }).run {
            addOnSuccessListener {
                NativeGeofencePersistence.setGeofencesRegistered(context, true)
                callback(Result.success(Unit))
            }
            addOnFailureListener {
                // The cause is the error of one of the geofences.
                callback(Result.failure(getAddGeofenceError(it.cause as? Exception ?: it, null)))
            }
        }
    }

    override fun getGeofenceIds(callback: (Result<List<String>>) -> Unit) {
        callback(Result.success(NativeGeofencePersistence.getAllGeofenceIds(context)))
    }

    override fun getGeofences(callback: (Result<List<ActiveGeofenceWire>>) -> Unit) {
        val geofences = NativeGeofencePersistence.getAllGeofences(context)
        callback(Result.success(geofences.map { ActiveGeofenceWires.fromGeofenceWire(it) }))
    }

    override fun removeGeofenceById(id: String, callback: (Result<Unit>) -> Unit) {
        changingIds.add(id)
        geofencingClient.removeGeofences(listOf(id)).run {
            addOnSuccessListener {
                NativeGeofencePersistence.removeGeofence(context, id)
                Log.d(TAG, "Removed Geofence ID=$id.")
                callback.invoke(Result.success(Unit))
            }
            addOnFailureListener {
                val existingIds = NativeGeofencePersistence.getAllGeofenceIds(context)
                val errorCode =
                    if (existingIds.contains(id)) NativeGeofenceErrorCode.PLUGIN_INTERNAL else NativeGeofenceErrorCode.GEOFENCE_NOT_FOUND
                Log.e(TAG, "Failure when removing Geofence ID=$id: $it")
                callback.invoke(
                    Result.failure(
                        FlutterError(
                            errorCode.raw.toString(),
                            it.toString()
                        )
                    )
                )
            }
            addOnCompleteListener { changingIds.remove(id) }
        }
    }

    override fun removeAllGeofences(callback: (Result<Unit>) -> Unit) {
        val ids = NativeGeofencePersistence.getAllGeofenceIds(context)
        changingIds.addAll(ids)
        geofencingClient.removeGeofences(getGeofencePendingIndent(context, null)).run {
            addOnSuccessListener {
                NativeGeofencePersistence.removeAllGeofences(context)
                Log.d(TAG, "Removed all geofences (if any).")
                callback.invoke(Result.success(Unit))
            }
            addOnFailureListener {
                Log.e(TAG, "Failed to remove all geofences: $it")
                callback.invoke(
                    Result.failure(
                        FlutterError(
                            NativeGeofenceErrorCode.PLUGIN_INTERNAL.raw.toString(),
                            it.toString()
                        )
                    )
                )
            }
            addOnCompleteListener { ids.forEach { changingIds.remove(it) } }
        }
    }

    private fun getGeofencePendingIndent(
        context: Context,
        callbackHandle: Long?
    ): PendingIntent {
        val intent = Intent(context, NativeGeofenceBroadcastReceiver::class.java)
        if (callbackHandle != null) {
            intent.putExtra(Constants.CALLBACK_HANDLE_KEY, callbackHandle)
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.getBroadcast(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            )
        } else {
            PendingIntent.getBroadcast(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun addGeofence(geofence: GeofenceWire): Task<Void> {
        // We try to create the Geofence without checking for permissions.
        // Only if creation fails we will alert the Flutter plugin of the permission issue.
        return geofencingClient.addGeofences(
            GeofencingRequest.Builder().apply {
                setInitialTrigger(GeofenceEvents.createMask(geofence.androidSettings.initialTriggers))
                addGeofence(GeofenceWires.toGeofence(geofence))
            }.build(),
            getGeofencePendingIndent(context, geofence.callbackHandle)
        ).run {
            addOnSuccessListener { Log.d(TAG, "Successfully added Geofence ID=${geofence.id}.") }
            addOnFailureListener { Log.e(TAG, "Failed to add Geofence ID=${geofence.id}: $it") }
        }
    }

    // geofenceId is the geofence that was to be created, null when re-creating the saved ones.
    private fun getAddGeofenceError(error: Exception, geofenceId: String?): FlutterError {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION)
            != PackageManager.PERMISSION_GRANTED
        ) {
            Log.e(TAG, "Lacking permission: ACCESS_FINE_LOCATION")
            return FlutterError(
                NativeGeofenceErrorCode.MISSING_LOCATION_PERMISSION.raw.toString(),
                "The ACCESS_FINE_LOCATION needs to be granted in order to setup geofences."
            )
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
            && ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
            != PackageManager.PERMISSION_GRANTED
        ) {
            Log.e(TAG, "Running on API ${Build.VERSION.SDK_INT} and lacking permission: ACCESS_BACKGROUND_LOCATION")
            return FlutterError(
                NativeGeofenceErrorCode.MISSING_BACKGROUND_LOCATION_PERMISSION.raw.toString(),
                "The ACCESS_BACKGROUND_LOCATION needs to be granted in order to setup geofences.",
                "Running on Android API ${Build.VERSION.SDK_INT}."
            )
        }

        if (isGeofenceLimitExceeded(error, geofenceId)) {
            return FlutterError(
                NativeGeofenceErrorCode.GEOFENCE_LIMIT_EXCEEDED.raw.toString(),
                "Android allows an app to register up to $MAX_GEOFENCES geofences.",
                error.toString()
            )
        }

        return FlutterError(NativeGeofenceErrorCode.PLUGIN_INTERNAL.raw.toString(), error.toString())
    }

    private fun isGeofenceLimitExceeded(error: Exception, geofenceId: String?): Boolean {
        if ((error as? ApiException)?.statusCode == GeofenceStatusCodes.GEOFENCE_TOO_MANY_GEOFENCES) {
            return true
        }
        // Play services can also report the limit as a generic error, e.g. "10: Maximum package
        // geofence allowance reached".
        if (error.message?.contains("package geofence allowance reached", ignoreCase = true) == true) {
            return true
        }
        // In case that wording changes, also check how many geofences are registered.
        return NativeGeofencePersistence.getAllGeofenceIds(context).union(listOfNotNull(geofenceId)).size > MAX_GEOFENCES
    }
}
