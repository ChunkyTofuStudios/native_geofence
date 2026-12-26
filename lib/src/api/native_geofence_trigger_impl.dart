import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:native_geofence/src/generated/platform_bindings.g.dart';
import 'package:native_geofence/src/model/model_mapper.dart';
import 'package:native_geofence/src/model/native_geofence_exception.dart';
import 'package:native_geofence/src/typedefs.dart';

class NativeGeofenceTriggerImpl implements NativeGeofenceTriggerApi {
  /// Cached instance of [NativeGeofenceTriggerImpl]
  static NativeGeofenceTriggerImpl? _instance;

  static void ensureInitialized() {
    _instance ??= NativeGeofenceTriggerImpl._();
  }

  NativeGeofenceTriggerImpl._() {
    NativeGeofenceTriggerApi.setUp(this);
  }

  @override
  Future<void> geofenceTriggered(GeofenceCallbackParamsWire params) async {
    try {
      await _runCallback(params);
      debugPrint('Geofence trigger callback completed.');
    } catch (e, stackTrace) {
      debugPrint('Geofence trigger callback failed: $e\n$stackTrace');
      // Don't rethrow: a [PlatformException] would be sent as is, and the
      // native side can't decode e.g. one that has no message.
      throw PlatformException(code: 'error', message: e.toString());
    }
  }

  Future<void> _runCallback(GeofenceCallbackParamsWire params) async {
    final callback = await _getCallback(params.callbackHandle);
    if (callback == null) {
      throw NativeGeofenceException(
        code: NativeGeofenceErrorCode.callbackNotFound,
        message:
            'The callback was renamed, moved or removed since the geofence was '
            'created. Please re-create the geofence.',
      );
    }
    if (callback is! GeofenceCallback) {
      throw NativeGeofenceException(
        code: NativeGeofenceErrorCode.callbackInvalid,
        message: 'Invalid callback type: ${callback.runtimeType.toString()}',
        details: 'Expected: GeofenceCallback',
      );
    }
    await callback(params.fromWire());
  }

  /// Returns null if the callback no longer exists.
  Future<Function?> _getCallback(int callbackHandle) {
    final completer = Completer<Function?>();
    Timer.run(() {
      try {
        completer.complete(
          PluginUtilities.getCallbackFromHandle(
            CallbackHandle.fromRawHandle(callbackHandle),
          ),
        );
      } on NoSuchMethodError {
        completer.complete(null);
      }
    });
    // If the callback's file no longer exists, the lookup aborts the above timer
    // without an error that can be caught.
    Timer.run(() {
      if (!completer.isCompleted) completer.complete(null);
    });
    return completer.future;
  }
}
