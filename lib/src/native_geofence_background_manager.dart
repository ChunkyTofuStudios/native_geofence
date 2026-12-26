import 'dart:async';

import 'package:native_geofence/src/generated/platform_bindings.g.dart';
import 'package:native_geofence/src/model/model_mapper.dart';
import 'package:native_geofence/src/model/native_geofence_exception.dart';

class NativeGeofenceBackgroundManager {
  static NativeGeofenceBackgroundManager? _instance;

  /// The singleton instance of [NativeGeofenceBackgroundManager].
  ///
  /// WARNING: Can only be accessed within Geofence callbacks. Trying to access
  /// this anywhere else will throw an [AssertionError].
  static NativeGeofenceBackgroundManager get instance {
    final instance = _instance;
    if (instance == null) {
      throw AssertionError(
        'NativeGeofenceBackgroundManager has not been initialized yet; '
        'Are you running within a Geofence callback?',
      );
    }
    return instance;
  }

  final NativeGeofenceBackgroundApi _api;

  NativeGeofenceBackgroundManager._(this._api);

  /// Promote the geofence callback to an Android foreground service.
  ///
  /// Android only, has no effect on iOS (but is safe to call).
  ///
  /// Completes once the service has started. Throws [NativeGeofenceException]
  /// if Android refuses to start it, e.g. when location access isn't
  /// available. Catch it to keep running as a background service.
  Future<void> promoteToForeground() async => _api
      .promoteToForeground()
      .catchError(NativeGeofenceExceptionMapper.catchError<void>);

  /// Demote the geofence service from an Android foreground service to a
  /// background service.
  ///
  /// Android only, has no effect on iOS (but is safe to call).
  ///
  /// Throws [NativeGeofenceException].
  Future<void> demoteToBackground() async => _api
      .demoteToBackground()
      .catchError(NativeGeofenceExceptionMapper.catchError<void>);
}

/// Private method internal to plugin, do not use.
Future<void> createNativeGeofenceBackgroundManagerInstance() async {
  final api = NativeGeofenceBackgroundApi();
  NativeGeofenceBackgroundManager._instance = NativeGeofenceBackgroundManager._(
    api,
  );
  await api.triggerApiInitialized();
}
