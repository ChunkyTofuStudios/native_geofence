package com.chunkytofustudios.native_geofence.receivers

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.chunkytofustudios.native_geofence.api.NativeGeofenceApiImpl
import kotlin.time.Duration

class NativeGeofenceRebootBroadcastReceiver : BroadcastReceiver() {
    companion object {
        const val TAG = "NativeGeofenceRebootBroadcastReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val delay = when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED -> {
                Log.i(TAG, "Boot completed broadcast received. Re-creating geofences!")
                Duration.ZERO
            }
            // Play services removes the app's geofences when the app is updated.
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                Log.i(TAG, "App updated broadcast received. Re-creating geofences!")
                NativeGeofenceApiImpl.RE_CREATE_DELAY
            }
            else -> {
                Log.w(TAG, "Ignoring unexpected broadcast: ${intent.action}")
                return
            }
        }
        // Keeps the process alive until the geofences are re-created.
        val pendingResult = goAsync()
        Handler(Looper.getMainLooper()).postDelayed({
            NativeGeofenceApiImpl(context).reCreateAfterReboot { pendingResult.finish() }
        }, delay.inWholeMilliseconds)
    }
}
