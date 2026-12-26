package com.chunkytofustudios.native_geofence

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import com.chunkytofustudios.native_geofence.util.Notifications
import kotlin.time.Duration.Companion.minutes

// TODO: Allow customizing notification details.
class NativeGeofenceForegroundService : Service() {
    companion object {
        @JvmStatic
        private val TAG = "NativeGeofenceForegroundService"

        // TODO: Consider using random ID.
        private const val NOTIFICATION_ID = 938130

        private val WAKE_LOCK_TIMEOUT = 5.minutes

        // The workers whose geofence callback is promoted, the service runs as long as there are any.
        // Callbacks that run for longer than a minute can overlap. Main thread only.
        private val promotedWorkers = mutableSetOf<NativeGeofenceBackgroundWorker>()

        // promoteToForeground() calls waiting for the service to start. Main thread only.
        private val pendingPromotions = mutableListOf<(Result<Unit>) -> Unit>()

        private var runningService: NativeGeofenceForegroundService? = null

        /// Starts the service. [callback] gets a failure if Android refuses it.
        fun promote(
            context: Context,
            worker: NativeGeofenceBackgroundWorker,
            callback: (Result<Unit>) -> Unit
        ) {
            val intent = Intent(context, NativeGeofenceForegroundService::class.java)
            try {
                val component =
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                checkNotNull(component) { "NativeGeofenceForegroundService is not in the manifest." }
            } catch (e: Exception) {
                callback(Result.failure(e))
                return
            }
            // The service starts later on this same thread, see onCreate() and onStartCommand().
            promotedWorkers.add(worker)
            pendingPromotions.add(callback)
        }

        /// Stops the service, unless another worker is promoted. Does nothing if [worker] isn't.
        fun demote(worker: NativeGeofenceBackgroundWorker) {
            if (promotedWorkers.remove(worker)) {
                runningService?.stopIfUnused()
            }
        }

        private fun completePromotions(result: Result<Unit>) {
            val callbacks = pendingPromotions.toList()
            pendingPromotions.clear()
            callbacks.forEach { it(result) }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    private var lastStartId = 0

    override fun onBind(p0: Intent): IBinder? {
        return null
    }

    override fun onCreate() {
        super.onCreate()
        val notification = Notifications.createForegroundServiceNotification(this)
        try {
            startForeground(NOTIFICATION_ID, notification)
        } catch (e: Exception) {
            // Android may refuse to start the foreground service, e.g. a
            // SecurityException when the manifest declares
            // foregroundServiceType="location" and location services are off
            // (Android 14+), or ForegroundServiceStartNotAllowedException when
            // the app is not allowed to start one from the background (Android
            // 12+). Uncaught, this crashes the whole process, including the
            // geofence callback that asked to be promoted. Stop instead, and
            // report the error to that callback.
            Log.e(TAG, "Could not start foreground service: $e")
            stopSelf()
            promotedWorkers.clear()
            completePromotions(Result.failure(e))
            return
        }

        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, Constants.ISOLATE_HOLDER_WAKE_LOCK_TAG)
            .apply { setReferenceCounted(false) }
        runningService = this

        Log.d(TAG, "Foreground service started with notification ID=$NOTIFICATION_ID.")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        // Restarts the timeout if the wake lock is already held for another callback.
        wakeLock?.acquire(WAKE_LOCK_TIMEOUT.inWholeMilliseconds)
        // Does nothing if onCreate() already reported a failure.
        completePromotions(Result.success(Unit))
        // The callback can complete before the service has started.
        stopIfUnused()
        // The geofence callback that promoted this service does not survive its process being
        // killed, so there is nothing for a restarted service to do.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        runningService = null
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
            }
        }
        wakeLock = null
        Log.d(TAG, "Foreground service stopped.")
        super.onDestroy()
    }

    private fun stopIfUnused() {
        if (promotedWorkers.isEmpty()) {
            // With the start ID, the service keeps running if another start is on its way.
            stopSelf(lastStartId)
        }
    }
}
