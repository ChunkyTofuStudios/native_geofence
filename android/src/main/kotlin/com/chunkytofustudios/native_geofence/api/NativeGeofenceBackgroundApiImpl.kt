package com.chunkytofustudios.native_geofence.api

import android.content.Context
import android.util.Log
import com.chunkytofustudios.native_geofence.NativeGeofenceForegroundService
import com.chunkytofustudios.native_geofence.NativeGeofenceBackgroundWorker
import com.chunkytofustudios.native_geofence.generated.NativeGeofenceBackgroundApi

class NativeGeofenceBackgroundApiImpl(
    private val context: Context,
    private val worker: NativeGeofenceBackgroundWorker
) : NativeGeofenceBackgroundApi {
    companion object {
        @JvmStatic
        private val TAG = "NativeGeofenceBackgroundApiImpl"
    }

    override fun triggerApiInitialized() {
        worker.triggerApiReady()
    }

    override fun promoteToForeground(callback: (Result<Unit>) -> Unit) {
        NativeGeofenceForegroundService.promote(context, worker) { result ->
            result.onSuccess { Log.d(TAG, "Promoted background service to foreground service.") }
            callback(result)
        }
    }

    override fun demoteToBackground() {
        NativeGeofenceForegroundService.demote(worker)
        Log.d(TAG, "Demoted foreground service back to background service.")
    }
}
