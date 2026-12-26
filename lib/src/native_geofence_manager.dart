import 'dart:async';
import 'dart:ui';

import 'package:native_geofence/src/callback_dispatcher.dart';
import 'package:native_geofence/src/generated/platform_bindings.g.dart';
import 'package:native_geofence/src/model/model.dart';
import 'package:native_geofence/src/model/model_mapper.dart';
import 'package:native_geofence/src/model/native_geofence_exception.dart';
import 'package:native_geofence/src/platform/module.dart';
import 'package:native_geofence/src/typedefs.dart';

class NativeGeofenceManager {
  /// Cached instance of [NativeGeofenceManager]
  static NativeGeofenceManager? _instance;

  /// The singleton instance of [NativeGeofenceManager].
  ///
  /// Throws [NativeGeofenceException].
  static NativeGeofenceManager get instance {
    try {
      return _instance ??= NativeGeofenceManager._();
    } catch (e, stackTrace) {
      throw NativeGeofenceExceptionMapper.fromError(e, stackTrace);
    }
  }

  final NativeGeofenceApi _api;

  bool _isInitialized = false;

  NativeGeofenceManager._() : _api = NativeGeofenceApi();

  /// Initialize the plugin.
  ///
  /// Must be called before any other method, every time the app starts.
  ///
  /// On Android this also re-creates the geofences a few seconds later if Google
  /// Play services removed them, which it does e.g. when the app is updated.
  ///
  /// Throws [NativeGeofenceException].
  Future<void> initialize() async {
    final CallbackHandle? callback;
    try {
      callback = PluginUtilities.getCallbackHandle(callbackDispatcher);
    } catch (e, stackTrace) {
      throw NativeGeofenceExceptionMapper.fromError(e, stackTrace);
    }
    if (callback == null) {
      throw NativeGeofenceException.internal(
        message: 'Callback dispatcher is invalid.',
      );
    }
    await _api
        .initialize(callbackDispatcherHandle: callback.toRawHandle())
        .catchError(NativeGeofenceExceptionMapper.catchError<void>);
    _isInitialized = true;
  }

  /// Register for geofence events for a [Geofence].
  ///
  /// [region] is the geofence region to register with the system.
  /// [callback] is the method to be called when a geofence event associated
  /// with [region] occurs.
  ///
  /// Throws [NativeGeofenceException], for example with
  /// [NativeGeofenceErrorCode.geofenceLimitExceeded] when the app already has
  /// the maximum number of geofences.
  Future<void> createGeofence(
    Geofence geofence,
    GeofenceCallback callback,
  ) async {
    if (geofence.id.isEmpty) {
      throw NativeGeofenceException.invalidArgument(
        message: 'Geofence ID cannot be empty.',
      );
    }
    if (geofence.triggers.isEmpty) {
      throw NativeGeofenceException.invalidArgument(
        message: 'Geofence triggers cannot be empty.',
      );
    }
    if (!geofence.location.isValid) {
      throw NativeGeofenceException.invalidArgument(
        message: 'Geofence location is invalid.',
      );
    }
    if (geofence.radiusMeters <= 0) {
      throw NativeGeofenceException.invalidArgument(
        message: 'Geofence radius must be strictly positive.',
      );
    }
    if (isIos &&
        geofence.triggers.length == 1 &&
        geofence.triggers.first == GeofenceEvent.dwell) {
      throw NativeGeofenceException.invalidArgument(
        message: 'iOS does not support "GeofenceEvent.dwell".',
      );
    }
    final CallbackHandle? callbackHandle;
    try {
      callbackHandle = PluginUtilities.getCallbackHandle(callback);
    } catch (e, stackTrace) {
      throw NativeGeofenceExceptionMapper.fromError(e, stackTrace);
    }
    if (callbackHandle == null) {
      throw NativeGeofenceException.invalidArgument(
        message: 'Callback is invalid.',
      );
    }
    // Without the callback dispatcher, the geofence's events would be dropped.
    if (!_isInitialized) await initialize();
    return _api
        .createGeofence(geofence: geofence.toWire(callbackHandle.toRawHandle()))
        .catchError(NativeGeofenceExceptionMapper.catchError<void>);
  }

  /// Re-register geofences after reboot.
  ///
  /// Optional: This function can be called when the autostart feature is not
  /// working as it should (e.g. for some Android OEMs). This way you can ensure
  /// all Geofences are re-created at app launch.
  ///
  /// Re-created geofences only apply their
  /// [AndroidGeofenceSettings.initialTriggers] for an event that differs from
  /// their last one.
  /// On iOS this does nothing, since iOS keeps geofences across reboots.
  ///
  /// Throws [NativeGeofenceException] if the geofences can't be re-created.
  Future<void> reCreateAfterReboot() async => _api
      .reCreateAfterReboot()
      .catchError(NativeGeofenceExceptionMapper.catchError<void>);

  /// Get all registered [Geofence] IDs.
  ///
  /// If there are no geofences registered it returns an empty list.
  /// On Android this is the plugin's own record of the geofences it created,
  /// since Google Play services can't be asked for them.
  ///
  /// Throws [NativeGeofenceException].
  Future<List<String>> getRegisteredGeofenceIds() async => _api
      .getGeofenceIds()
      .catchError(NativeGeofenceExceptionMapper.catchError<List<String>>);

  /// Get all [Geofence] regions and their properties.
  ///
  /// If there are no geofences registered it returns an empty list.
  /// On Android this is the plugin's own record of the geofences it created,
  /// since Google Play services can't be asked for them.
  ///
  /// Throws [NativeGeofenceException].
  Future<List<ActiveGeofence>> getRegisteredGeofences() async => _api
      .getGeofences()
      .then((value) => value.map((e) => e.fromWire()).toList())
      .catchError(
        NativeGeofenceExceptionMapper.catchError<List<ActiveGeofence>>,
      );

  /// Stop receiving geofence events for a given [Geofence].
  ///
  /// If the [Geofence] is not registered, this method does nothing.
  ///
  /// Throws [NativeGeofenceException]. Might throw
  /// [NativeGeofenceErrorCode.geofenceNotFound] on Android.
  Future<void> removeGeofence(Geofence region) async =>
      removeGeofenceById(region.id);

  /// Stop receiving geofence events for an identifier associated with a
  /// geofence region.
  ///
  /// If a [Geofence] with the given ID is not registered, this method does
  /// nothing.
  ///
  /// Throws [NativeGeofenceException]. Might throw
  /// [NativeGeofenceErrorCode.geofenceNotFound] on Android.
  Future<void> removeGeofenceById(String id) async => _api
      .removeGeofenceById(id: id)
      .catchError(NativeGeofenceExceptionMapper.catchError<void>);

  /// Stop receiving geofence events for all registered geofences.
  ///
  /// If there are no geofences registered, this method does nothing.
  ///
  /// Throws [NativeGeofenceException].
  Future<void> removeAllGeofences() async => _api
      .removeAllGeofences()
      .catchError(NativeGeofenceExceptionMapper.catchError<void>);

  /// Android only: customize the notification Android shows while a geofence
  /// callback runs as a foreground service, and on Android 11 and lower while
  /// any geofence callback runs. See [AndroidNotificationSettings].
  ///
  /// The settings are saved, so they also apply when the app is not running.
  /// Call it again to change them, e.g. when the app's language changes.
  /// On iOS this does nothing.
  ///
  /// Throws [NativeGeofenceException].
  Future<void> setAndroidNotificationSettings(
    AndroidNotificationSettings settings,
  ) async {
    if (isIos) return;
    return _api
        .setAndroidNotificationSettings(settings: settings.toWire())
        .catchError(NativeGeofenceExceptionMapper.catchError<void>);
  }

  /// Android only: go back to the default notification, undoing
  /// [setAndroidNotificationSettings].
  ///
  /// On iOS this does nothing.
  ///
  /// Throws [NativeGeofenceException].
  Future<void> resetAndroidNotificationSettings() =>
      setAndroidNotificationSettings(const AndroidNotificationSettings());
}
