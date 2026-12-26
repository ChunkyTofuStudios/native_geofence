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

        // promoteToForeground() calls waiting for the service to start. Main thread only.
        private val pendingPromotions = mutableListOf<(Result<Unit>) -> Unit>()

        /// Starts the service. [callback] gets a failure if Android refuses it.
        fun promote(context: Context, callback: (Result<Unit>) -> Unit) {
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
            pendingPromotions.add(callback)
        }

        private fun completePromotions(result: Result<Unit>) {
            val callbacks = pendingPromotions.toList()
            pendingPromotions.clear()
            callbacks.forEach { it(result) }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(p0: Intent): IBinder? {
        return null
    }

    override fun onCreate() {
        super.onCreate()
        val notification = Notifications.createForegroundServiceNotification(this)

        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager).run {
            newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, Constants.ISOLATE_HOLDER_WAKE_LOCK_TAG).apply {
                setReferenceCounted(false)
                acquire(WAKE_LOCK_TIMEOUT.inWholeMilliseconds)
            }
        }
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
            releaseWakeLock()
            stopSelf()
            completePromotions(Result.failure(e))
            return
        }

        Log.d(TAG, "Foreground service started with notification ID=$NOTIFICATION_ID.")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == Constants.ACTION_SHUTDOWN) {
            releaseWakeLock()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            Log.d(TAG, "Foreground service stopped.")
        } else {
            // Does nothing if onCreate() already reported a failure.
            completePromotions(Result.success(Unit))
        }
        // The geofence callback that promoted this service does not survive its process being
        // killed, so there is nothing for a restarted service to do.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    private fun releaseWakeLock() {
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
            }
        }
        wakeLock = null
    }
}
