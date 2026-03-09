import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'native_background_platform_interface.dart';

/// Method channel implementation of [NativeBackgroundPlatform].
///
/// This bridges the Dart API calls to native platform via method channels.
class MethodChannelNativeBackground extends NativeBackgroundPlatform {
  @visibleForTesting
  final methodChannel = const MethodChannel('native_background');

  @override
  Future<bool> startService({
    String notificationTitle = 'Background Service',
    String notificationContent = 'Service is running in background',
    int heartbeatIntervalMinutes = 15,
    String heartbeatTitle = 'Service Active',
    String heartbeatContent = 'Background service is still running',
    bool autoStartOnBoot = true,
  }) async {
    final result = await methodChannel.invokeMethod<bool>('startService', {
      'notificationTitle': notificationTitle,
      'notificationContent': notificationContent,
      'heartbeatIntervalMinutes': heartbeatIntervalMinutes,
      'heartbeatTitle': heartbeatTitle,
      'heartbeatContent': heartbeatContent,
      'autoStartOnBoot': autoStartOnBoot,
    });
    return result ?? false;
  }

  @override
  Future<bool> stopService() async {
    final result = await methodChannel.invokeMethod<bool>('stopService');
    return result ?? false;
  }

  @override
  Future<bool> isServiceRunning() async {
    final result = await methodChannel.invokeMethod<bool>('isServiceRunning');
    return result ?? false;
  }

  @override
  Future<bool> requestBatteryOptimization() async {
    final result = await methodChannel.invokeMethod<bool>('requestBatteryOptimization');
    return result ?? false;
  }

  @override
  Future<bool> isBatteryOptimized() async {
    final result = await methodChannel.invokeMethod<bool>('isBatteryOptimized');
    return result ?? false;
  }

  @override
  Future<bool> openBatterySettings() async {
    final result = await methodChannel.invokeMethod<bool>('openBatterySettings');
    return result ?? false;
  }

  @override
  Future<String> getServiceLogs({int lineCount = 100}) async {
    final result = await methodChannel.invokeMethod<String>('getServiceLogs', {'lineCount': lineCount});
    return result ?? '';
  }

  @override
  Future<String> getAllServiceLogs() async {
    final result = await methodChannel.invokeMethod<String>('getAllServiceLogs');
    return result ?? '';
  }

  @override
  Future<bool> clearServiceLogs() async {
    final result = await methodChannel.invokeMethod<bool>('clearServiceLogs');
    return result ?? false;
  }

  @override
  Future<Map<String, dynamic>> getDiagnostics() async {
    final result = await methodChannel.invokeMethod<Map>('getDiagnostics');
    return result?.cast<String, dynamic>() ?? {};
  }

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
