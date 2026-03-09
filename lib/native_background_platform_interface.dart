import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'native_background_method_channel.dart';

/// The platform interface for native_background plugin.
///
/// Platform-specific implementations should extend this class and register
/// themselves via [instance] setter.
abstract class NativeBackgroundPlatform extends PlatformInterface {
  NativeBackgroundPlatform() : super(token: _token);

  static final Object _token = Object();
  static NativeBackgroundPlatform _instance = MethodChannelNativeBackground();

  static NativeBackgroundPlatform get instance => _instance;

  static set instance(NativeBackgroundPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Start the background service with given configuration.
  Future<bool> startService({
    String notificationTitle = 'Background Service',
    String notificationContent = 'Service is running in background',
    int heartbeatIntervalMinutes = 15,
    String heartbeatTitle = 'Service Active',
    String heartbeatContent = 'Background service is still running',
    bool autoStartOnBoot = true,
  }) {
    throw UnimplementedError('startService() has not been implemented.');
  }

  /// Stop the background service.
  Future<bool> stopService() {
    throw UnimplementedError('stopService() has not been implemented.');
  }

  /// Check if the background service is currently running.
  Future<bool> isServiceRunning() {
    throw UnimplementedError('isServiceRunning() has not been implemented.');
  }

  /// Request battery optimization exemption (opens system dialog).
  Future<bool> requestBatteryOptimization() {
    throw UnimplementedError('requestBatteryOptimization() has not been implemented.');
  }

  /// Check if the app is exempted from battery optimization.
  Future<bool> isBatteryOptimized() {
    throw UnimplementedError('isBatteryOptimized() has not been implemented.');
  }

  /// Open battery optimization settings page.
  Future<bool> openBatterySettings() {
    throw UnimplementedError('openBatterySettings() has not been implemented.');
  }

  /// Get the last [lineCount] lines of service logs.
  Future<String> getServiceLogs({int lineCount = 100}) {
    throw UnimplementedError('getServiceLogs() has not been implemented.');
  }

  /// Get ALL service logs including rotated/old logs.
  /// Useful for comprehensive debugging.
  Future<String> getAllServiceLogs() {
    throw UnimplementedError('getAllServiceLogs() has not been implemented.');
  }

  /// Clear all service logs.
  Future<bool> clearServiceLogs() {
    throw UnimplementedError('clearServiceLogs() has not been implemented.');
  }

  /// Get comprehensive diagnostics about the service and device.
  Future<Map<String, dynamic>> getDiagnostics() {
    throw UnimplementedError('getDiagnostics() has not been implemented.');
  }

  /// Get the platform version string.
  Future<String?> getPlatformVersion() {
    throw UnimplementedError('getPlatformVersion() has not been implemented.');
  }
}
