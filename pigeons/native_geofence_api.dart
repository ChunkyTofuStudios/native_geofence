import 'package:pigeon/pigeon.dart';

// After modifying this file run:
// dart run pigeon --input pigeons/native_geofence_api.dart && dart format .

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/platform_bindings.g.dart',
    dartPackageName: 'native_geofence',
    // Must match the podspec source_files glob. See: a714099 (SPM migration).
    swiftOut:
        'ios/native_geofence/Sources/native_geofence/Generated/FlutterBindings.g.swift',
    kotlinOut:
        'android/src/main/kotlin/com/chunkytofustudios/native_geofence/generated/FlutterBindings.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.chunkytofustudios.native_geofence.generated',
    ),
  ),
)
/// Geofencing events.
///
/// See the helpful illustration at:
/// https://developer.android.com/develop/sensors-and-location/location/geofencing
enum GeofenceEvent {
  enter,
  exit,

  /// Not supported on iOS.
  dwell,
}

class LocationWire {
  final double latitude;
  final double longitude;

  const LocationWire({required this.latitude, required this.longitude});
}

class IosGeofenceSettingsWire {
  final bool initialTrigger;

  const IosGeofenceSettingsWire({required this.initialTrigger});
}

class AndroidGeofenceSettingsWire {
  final List<GeofenceEvent> initialTriggers;
  final int? expirationDurationMillis;
  final int loiteringDelayMillis;
  final int? notificationResponsivenessMillis;

  const AndroidGeofenceSettingsWire({
    required this.initialTriggers,
    this.expirationDurationMillis,
    required this.loiteringDelayMillis,
    this.notificationResponsivenessMillis,
  });
}

class AndroidNotificationSettingsWire {
  final String? channelName;
  final String? title;
  final String? text;
  final String? smallIcon;

  const AndroidNotificationSettingsWire({
    this.channelName,
    this.title,
    this.text,
    this.smallIcon,
  });
}

class GeofenceWire {
  final String id;
  final LocationWire location;
  final double radiusMeters;
  final List<GeofenceEvent> triggers;
  final IosGeofenceSettingsWire iosSettings;
  final AndroidGeofenceSettingsWire androidSettings;
  final int callbackHandle;

  const GeofenceWire({
    required this.id,
    required this.location,
    required this.radiusMeters,
    required this.triggers,
    required this.iosSettings,
    required this.androidSettings,
    required this.callbackHandle,
  });
}

class ActiveGeofenceWire {
  final String id;
  final LocationWire location;
  final double radiusMeters;
  final List<GeofenceEvent> triggers;

  final AndroidGeofenceSettingsWire? androidSettings;

  const ActiveGeofenceWire({
    required this.id,
    required this.location,
    required this.radiusMeters,
    required this.triggers,
    required this.androidSettings,
  });
}

class GeofenceCallbackParamsWire {
  final List<ActiveGeofenceWire> geofences;
  final GeofenceEvent event;
  final LocationWire? location;
  final int callbackHandle;
  // Milliseconds since epoch. A primitive is used because Pigeon does not
  // support DateTime.
  final int? triggerTimestampMillis;

  const GeofenceCallbackParamsWire({
    required this.geofences,
    required this.event,
    required this.location,
    required this.callbackHandle,
    required this.triggerTimestampMillis,
  });
}

/// Errors that can occur when interacting with the native geofence API.
enum NativeGeofenceErrorCode {
  unknown,

  /// A plugin internal error. Please report these as bugs on GitHub.
  pluginInternal,

  /// The arguments passed to the method are invalid.
  invalidArguments,

  /// An error occurred while communicating with the native platform.
  channelError,

  /// The required location permission was not granted.
  ///
  /// On Android we need: `ACCESS_FINE_LOCATION`
  /// On iOS we need: `NSLocationWhenInUseUsageDescription`
  ///
  /// Please use an external permission manager such as "permission_handler" to
  /// request the permission from the user.
  missingLocationPermission,

  /// The required background location permission was not granted.
  ///
  /// On Android we need: `ACCESS_BACKGROUND_LOCATION` (for API level 29+)
  /// On iOS we need: `NSLocationAlwaysAndWhenInUseUsageDescription`
  ///
  /// Please use an external permission manager such as "permission_handler" to
  /// request the permission from the user.
  missingBackgroundLocationPermission,

  /// The geofence deletion failed because the geofence was not found.
  /// This is safe to ignore.
  geofenceNotFound,

  /// The specified geofence callback was not found.
  /// This can happen for old geofence callback functions that were
  /// moved/renamed. Please re-create those geofences.
  callbackNotFound,

  /// The specified geofence callback function signature is invalid.
  /// This can happen if the callback function signature has changed or due to
  /// plugin contract changes.
  callbackInvalid,

  /// The geofence could not be created because the app already has the
  /// maximum number of geofences the platform allows.
  ///
  /// On iOS an app can monitor up to 20 regions, including regions monitored
  /// by other plugins or SDKs in the app.
  /// On Android an app can register up to 100 geofences.
  ///
  /// Remove geofences that are no longer needed before creating new ones.
  geofenceLimitExceeded,
}

@HostApi()
abstract class NativeGeofenceApi {
  void initialize({required int callbackDispatcherHandle});

  @asyncCallback
  void createGeofence({required GeofenceWire geofence});

  @asyncCallback
  void reCreateAfterReboot();

  @asyncCallback
  List<String> getGeofenceIds();

  @asyncCallback
  List<ActiveGeofenceWire> getGeofences();

  @asyncCallback
  void removeGeofenceById({required String id});

  @asyncCallback
  void removeAllGeofences();

  void setAndroidNotificationSettings({
    required AndroidNotificationSettingsWire settings,
  });
}

@HostApi()
abstract class NativeGeofenceBackgroundApi {
  void triggerApiInitialized();

  @asyncCallback
  void promoteToForeground();

  void demoteToBackground();
}

@FlutterApi()
abstract class NativeGeofenceTriggerApi {
  @asyncCallback
  void geofenceTriggered(GeofenceCallbackParamsWire params);
}
