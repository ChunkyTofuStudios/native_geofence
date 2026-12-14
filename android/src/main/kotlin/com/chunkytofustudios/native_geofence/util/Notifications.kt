package com.chunkytofustudios.native_geofence.util

import android.annotation.SuppressLint
import android.app.Notification
import android.content.Context
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.chunkytofustudios.native_geofence.Constants
import com.chunkytofustudios.native_geofence.generated.AndroidNotificationSettingsWire

class Notifications {
    companion object {
        private const val DEFAULT_CHANNEL_NAME = "Geofence Events"
        private const val DEFAULT_TITLE = "Processing geofence event."
        private const val DEFAULT_TEXT =
            "We noticed you are near a key location and are checking if we can help."
        private const val DEFAULT_SMALL_ICON = "ic_launcher"

        /// Saves the settings set with NativeGeofenceManager.setAndroidNotificationSettings, so
        /// that they also apply when the app is not running. Null fields keep the defaults.
        fun saveSettings(context: Context, settings: AndroidNotificationSettingsWire) {
            val editor = context.getSharedPreferences(Constants.SHARED_PREFERENCES_KEY, Context.MODE_PRIVATE).edit()
            fun put(key: String, value: String?) {
                if (value == null) editor.remove(key) else editor.putString(key, value)
            }
            put(Constants.NOTIFICATION_CHANNEL_NAME_KEY, settings.channelName)
            put(Constants.NOTIFICATION_TITLE_KEY, settings.title)
            put(Constants.NOTIFICATION_TEXT_KEY, settings.text)
            put(Constants.NOTIFICATION_SMALL_ICON_KEY, settings.smallIcon)
            editor.apply()
        }

        fun createBackgroundWorkerNotification(context: Context): Notification {
            // Background Worker notification is only needed for Android 30 and below (30% of users
            // as of Jan 2025), so we are re-using the Foreground Service notification.
            return createForegroundServiceNotification(context)
        }

        fun createForegroundServiceNotification(context: Context): Notification {
            val p = context.getSharedPreferences(Constants.SHARED_PREFERENCES_KEY, Context.MODE_PRIVATE)
            val channelName = p.getString(Constants.NOTIFICATION_CHANNEL_NAME_KEY, null) ?: DEFAULT_CHANNEL_NAME
            val title = p.getString(Constants.NOTIFICATION_TITLE_KEY, null) ?: DEFAULT_TITLE
            val text = p.getString(Constants.NOTIFICATION_TEXT_KEY, null) ?: DEFAULT_TEXT
            val smallIcon = p.getString(Constants.NOTIFICATION_SMALL_ICON_KEY, null) ?: DEFAULT_SMALL_ICON

            val channelId = "native_geofence_plugin_channel"
            // Notification channels only exist on Android 26+, NotificationManagerCompat does not
            // create the channel on earlier versions. Creating an existing channel again updates
            // its name.
            val channel = NotificationChannelCompat.Builder(
                channelId,
                // This has to be at least IMPORTANCE_LOW.
                // Source: https://developer.android.com/develop/background-work/services/foreground-services#start
                NotificationManagerCompat.IMPORTANCE_LOW
            ).setName(channelName).build()

            NotificationManagerCompat.from(context).createNotificationChannel(channel)
            return NotificationCompat.Builder(context, channelId)
                .setContentTitle(title)
                .setContentText(text)
                .setSmallIcon(smallIconId(context, smallIcon))
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
        }

        /// The app's drawable or mipmap resource called [name], or the ic_launcher mipmap if there
        /// is none.
        @SuppressLint("DiscouragedApi") // Can't use R syntax in Flutter plugin.
        private fun smallIconId(context: Context, name: String): Int {
            val res = context.resources
            for (type in listOf("drawable", "mipmap")) {
                val id = res.getIdentifier(name, type, context.packageName)
                if (id != 0) return id
            }
            return res.getIdentifier(DEFAULT_SMALL_ICON, "mipmap", context.packageName)
        }
    }
}
