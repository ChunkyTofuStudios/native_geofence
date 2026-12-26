package com.chunkytofustudios.native_geofence.model

import com.chunkytofustudios.native_geofence.generated.GeofenceEvent
import com.chunkytofustudios.native_geofence.generated.GeofenceWire
import kotlinx.serialization.Serializable

@Serializable
data class GeofenceStorage(
    private val id: String,
    private val location: LocationStorage,
    private val radiusMeters: Double,
    private val triggers: List<GeofenceEvent>,
    private val iosSettings: IosGeofenceSettingsStorage,
    private val androidSettings: AndroidGeofenceSettingsStorage,
    private val callbackHandle: Long,
    // When the geofence expires, in milliseconds since the epoch. Null if it never expires, or if it
    // was saved by a version of the plugin before 1.6.0.
    private val expiresAtMillis: Long? = null,
    // The last event the geofence triggered, if any.
    private val lastEvent: GeofenceEvent? = null
) {
    companion object {
        fun fromWire(e: GeofenceWire, createdAtMillis: Long): GeofenceStorage {
            return GeofenceStorage(
                e.id,
                LocationStorage.fromWire(e.location),
                e.radiusMeters,
                e.triggers,
                IosGeofenceSettingsStorage.fromWire(e.iosSettings),
                AndroidGeofenceSettingsStorage.fromWire(e.androidSettings),
                e.callbackHandle,
                e.androidSettings.expirationDurationMillis?.let { createdAtMillis + it }
            )
        }
    }

    fun isExpired(nowMillis: Long): Boolean {
        return expiresAtMillis != null && nowMillis >= expiresAtMillis
    }

    fun toWire(): GeofenceWire {
        return GeofenceWire(
            id,
            location.toWire(),
            radiusMeters,
            triggers,
            iosSettings.toWire(),
            androidSettings.toWire(),
            callbackHandle
        )
    }

    // For re-creating the geofence, which must not change when it expires or repeat an event: the
    // expiration is the time it has left, and an initial trigger only applies if the geofence has not
    // reported it yet, e.g. because the user arrived while the device was off.
    fun toReCreatedWire(nowMillis: Long): GeofenceWire {
        val wire = toWire()
        val reported =
            if (lastEvent == GeofenceEvent.DWELL) setOf(GeofenceEvent.ENTER, GeofenceEvent.DWELL)
            else setOfNotNull(lastEvent)
        return wire.copy(
            androidSettings = wire.androidSettings.copy(
                initialTriggers = wire.androidSettings.initialTriggers - reported,
                expirationDurationMillis = expiresAtMillis?.minus(nowMillis)
                    ?: wire.androidSettings.expirationDurationMillis
            )
        )
    }
}
