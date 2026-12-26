import 'package:flutter/services.dart';

import 'package:native_geofence/src/generated/platform_bindings.g.dart';
import 'package:native_geofence/src/model/model.dart';
import 'package:native_geofence/src/model/native_geofence_exception.dart';

extension LocationMapper on Location {
  LocationWire toWire() {
    return LocationWire(latitude: latitude, longitude: longitude);
  }
}

extension LocationWireMapper on LocationWire {
  Location fromWire() {
    return Location(latitude: latitude, longitude: longitude);
  }
}

extension IosGeofenceSettingsMapper on IosGeofenceSettings {
  IosGeofenceSettingsWire toWire() {
    return IosGeofenceSettingsWire(initialTrigger: initialTrigger);
  }
}

extension IosGeofenceSettingsWireMapper on IosGeofenceSettingsWire {
  IosGeofenceSettings fromWire() {
    return IosGeofenceSettings(initialTrigger: initialTrigger);
  }
}

extension AndroidGeofenceSettingsMapper on AndroidGeofenceSettings {
  AndroidGeofenceSettingsWire toWire() {
    return AndroidGeofenceSettingsWire(
      initialTriggers: initialTriggers.toList(),
      expirationDurationMillis: expiration?.inMilliseconds,
      loiteringDelayMillis: loiteringDelay.inMilliseconds,
      notificationResponsivenessMillis:
          notificationResponsiveness?.inMilliseconds,
    );
  }
}

extension AndroidNotificationSettingsMapper on AndroidNotificationSettings {
  AndroidNotificationSettingsWire toWire() {
    return AndroidNotificationSettingsWire(
      channelName: channelName,
      title: title,
      text: text,
      smallIcon: smallIcon,
    );
  }
}

extension AndroidGeofenceSettingsWireMapper on AndroidGeofenceSettingsWire {
  AndroidGeofenceSettings fromWire() {
    final expirationDurationMillis = this.expirationDurationMillis;
    final notificationResponsivenessMillis =
        this.notificationResponsivenessMillis;
    return AndroidGeofenceSettings(
      initialTriggers: initialTriggers.toSet(),
      expiration: expirationDurationMillis != null
          ? Duration(milliseconds: expirationDurationMillis)
          : null,
      loiteringDelay: Duration(milliseconds: loiteringDelayMillis),
      notificationResponsiveness: notificationResponsivenessMillis != null
          ? Duration(milliseconds: notificationResponsivenessMillis)
          : null,
    );
  }
}

extension GeofenceMapper on Geofence {
  GeofenceWire toWire(int callbackHandle) {
    return GeofenceWire(
      id: id,
      location: location.toWire(),
      radiusMeters: radiusMeters,
      triggers: triggers.toList(),
      iosSettings: iosSettings.toWire(),
      androidSettings: androidSettings.toWire(),
      callbackHandle: callbackHandle,
    );
  }
}

extension GeofenceWireMapper on GeofenceWire {
  Geofence fromWire() {
    return Geofence(
      id: id,
      location: location.fromWire(),
      radiusMeters: radiusMeters,
      triggers: triggers.toSet(),
      iosSettings: iosSettings.fromWire(),
      androidSettings: androidSettings.fromWire(),
    );
  }
}

extension ActiveGeofenceMapper on ActiveGeofence {
  ActiveGeofenceWire toWire() {
    return ActiveGeofenceWire(
      id: id,
      location: location.toWire(),
      radiusMeters: radiusMeters,
      triggers: triggers.toList(),
      androidSettings: androidSettings?.toWire(),
    );
  }
}

extension ActiveGeofenceWireMapper on ActiveGeofenceWire {
  ActiveGeofence fromWire() {
    return ActiveGeofence(
      id: id,
      location: location.fromWire(),
      radiusMeters: radiusMeters,
      triggers: triggers.toSet(),
      androidSettings: androidSettings?.fromWire(),
    );
  }
}

extension GeofenceCallbackParamsWireMapper on GeofenceCallbackParamsWire {
  GeofenceCallbackParams fromWire() {
    final triggerTimestampMillis = this.triggerTimestampMillis;
    return GeofenceCallbackParams(
      geofences: geofences.map((e) => e.fromWire()).toList(),
      event: event,
      location: location?.fromWire(),
      triggeredAt: triggerTimestampMillis != null
          ? DateTime.fromMillisecondsSinceEpoch(triggerTimestampMillis)
          : null,
    );
  }
}

extension NativeGeofenceExceptionMapper on NativeGeofenceException {
  static NativeGeofenceException fromPlatformException(PlatformException ex) {
    return NativeGeofenceException(
      code: ex.code == 'channel-error'
          ? NativeGeofenceErrorCode.channelError
          : NativeGeofenceErrorCode.values.firstWhere(
              (e) => e.index == (int.tryParse(ex.code) ?? 0),
              orElse: () => NativeGeofenceErrorCode.unknown,
            ),
      message: ex.message,
      details: ex.details,
      stacktrace: ex.stacktrace,
    );
  }

  static NativeGeofenceException fromException(
    Exception ex, [
    StackTrace? stacktrace,
  ]) {
    return NativeGeofenceException(
      code: NativeGeofenceErrorCode.unknown,
      message: ex.toString(),
      stacktrace: stacktrace?.toString() ?? StackTrace.current.toString(),
    );
  }

  static NativeGeofenceException fromError(
    dynamic error, [
    StackTrace? stacktrace,
  ]) {
    if (error is NativeGeofenceException) {
      return error;
    }
    if (error is PlatformException) {
      return fromPlatformException(error);
    }
    if (error is Exception) {
      return fromException(error, stacktrace);
    }
    return NativeGeofenceException(
      code: NativeGeofenceErrorCode.unknown,
      message: error.toString(),
      stacktrace: stacktrace?.toString() ?? StackTrace.current.toString(),
    );
  }

  static T catchError<T>(dynamic error, StackTrace stacktrace) {
    throw fromError(error, stacktrace);
  }
}
