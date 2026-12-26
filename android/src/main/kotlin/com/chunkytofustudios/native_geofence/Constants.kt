package com.chunkytofustudios.native_geofence

class Constants {
    companion object {
        private const val PACKAGE_NAME = "com.chunkytofustudios.native_geofence"

        const val SHARED_PREFERENCES_KEY = "native_geofence_plugin_cache"
        const val PERSISTENT_GEOFENCES_IDS_KEY = "persistent_geofences_ids"
        const val PERSISTENT_GEOFENCE_KEY_PREFIX = "persistent_geofence/"
        const val GEOFENCES_REGISTERED_BY_KEY = "geofences_registered_by"

        const val CALLBACK_HANDLE_KEY = "$PACKAGE_NAME.callback_handle"
        const val CALLBACK_DISPATCHER_HANDLE_KEY = "callback_dispatch_handler"

        const val NOTIFICATION_CHANNEL_NAME_KEY = "notification_channel_name"
        const val NOTIFICATION_TITLE_KEY = "notification_title"
        const val NOTIFICATION_TEXT_KEY = "notification_text"
        const val NOTIFICATION_SMALL_ICON_KEY = "notification_small_icon"

        const val WORKER_PAYLOAD_KEY = "$PACKAGE_NAME.worker_payload"
        const val GEOFENCE_CALLBACK_WORK_GROUP = "geofence_callback_work_group"

        const val ISOLATE_HOLDER_WAKE_LOCK_TAG = "$PACKAGE_NAME:wake_lock"
    }
}
