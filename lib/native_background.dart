/// Native Background Service Plugin
///
/// A robust Flutter plugin for running persistent background services on Android.
/// The service continues running even when the app is killed and automatically
/// restarts after device reboot.
///
/// ## Features
/// - Persistent foreground service that survives app termination
/// - Auto-restart after device reboot via BOOT_COMPLETED receiver
/// - Periodic heartbeat notifications to prove service liveness
/// - Battery optimization exemption request
/// - File-based logging for debugging (survives process death)
/// - Comprehensive diagnostics
///
/// ## Quick Start
/// ```dart
/// final bg = NativeBackground();
///
/// // Start the service
/// await bg.startService(
///   notificationTitle: 'My App',
///   notificationContent: 'Running in background',
///   heartbeatIntervalMinutes: 15,
/// );
///
/// // Check status
/// final isRunning = await bg.isServiceRunning();
///
/// // Stop when done
/// await bg.stopService();
/// ```
library;

export 'native_background_platform_interface.dart';
export 'native_background_method_channel.dart';

import 'native_background_platform_interface.dart';

/// Main entry point for the Native Background Service plugin.
///
/// Provides a clean, high-level API for managing the background service
/// lifecycle, battery optimization, logging, and diagnostics.
class NativeBackground {
  /// Start the background service with the given configuration.
  ///
  /// The service will:
  /// 1. Show a persistent foreground notification
  /// 2. Send heartbeat notifications at the specified interval
  /// 3. Automatically restart if killed by system
  /// 4. Optionally restart on device reboot
  ///
  /// Parameters:
  /// - [notificationTitle] - Title for the persistent notification
  /// - [notificationContent] - Content text for the persistent notification
  /// - [heartbeatIntervalMinutes] - Interval between heartbeat notifications (default: 15)
  /// - [heartbeatTitle] - Title for heartbeat notifications
  /// - [heartbeatContent] - Content for heartbeat notifications
  /// - [autoStartOnBoot] - Whether to restart after device reboot (default: true)
  Future<bool> startService({
    String notificationTitle = 'Background Service',
    String notificationContent = 'Service is running in background',
    int heartbeatIntervalMinutes = 15,
    String heartbeatTitle = 'Service Active',
    String heartbeatContent = 'Background service is still running',
    bool autoStartOnBoot = true,
  }) {
    return NativeBackgroundPlatform.instance.startService(
      notificationTitle: notificationTitle,
      notificationContent: notificationContent,
      heartbeatIntervalMinutes: heartbeatIntervalMinutes,
      heartbeatTitle: heartbeatTitle,
      heartbeatContent: heartbeatContent,
      autoStartOnBoot: autoStartOnBoot,
    );
  }

  /// Stop the background service.
  ///
  /// This will:
  /// 1. Cancel the foreground notification
  /// 2. Cancel heartbeat alarm
  /// 3. Cancel restart alarm
  /// 4. Release wake lock
  Future<bool> stopService() {
    return NativeBackgroundPlatform.instance.stopService();
  }

  /// Check if the background service is currently running.
  Future<bool> isServiceRunning() {
    return NativeBackgroundPlatform.instance.isServiceRunning();
  }

  /// Request battery optimization exemption.
  ///
  /// Opens the system dialog to allow unrestricted battery usage.
  /// This is critical for the service to persist on most OEM Android devices.
  ///
  /// Returns true if the request was initiated successfully.
  Future<bool> requestBatteryOptimization() {
    return NativeBackgroundPlatform.instance.requestBatteryOptimization();
  }

  /// Check if the app is exempted from battery optimization.
  ///
  /// Returns true if the app is allowed unrestricted battery usage.
  Future<bool> isBatteryOptimized() {
    return NativeBackgroundPlatform.instance.isBatteryOptimized();
  }

  /// Open the system battery optimization settings page.
  Future<bool> openBatterySettings() {
    return NativeBackgroundPlatform.instance.openBatterySettings();
  }

  /// Get the last [lineCount] lines of service logs.
  ///
  /// These logs are written to a file on disk, so they survive
  /// process death and are available even after the app is killed.
  Future<String> getServiceLogs({int lineCount = 100}) {
    return NativeBackgroundPlatform.instance.getServiceLogs(lineCount: lineCount);
  }

  /// Get ALL service logs including rotated/archived logs.
  ///
  /// Returns older logs first, then current logs. Useful for
  /// comprehensive debugging of service stop/kill events.
  Future<String> getAllServiceLogs() {
    return NativeBackgroundPlatform.instance.getAllServiceLogs();
  }

  /// Clear all service logs.
  Future<bool> clearServiceLogs() {
    return NativeBackgroundPlatform.instance.clearServiceLogs();
  }

  /// Get comprehensive diagnostics about the service and device.
  ///
  /// Returns a map containing:
  /// - Service state (isRunning, startCount, lastStartTime)
  /// - Battery optimization status
  /// - Device information (manufacturer, model, SDK version)
  Future<Map<String, dynamic>> getDiagnostics() {
    return NativeBackgroundPlatform.instance.getDiagnostics();
  }

  /// Get the platform version string (for testing).
  Future<String?> getPlatformVersion() {
    return NativeBackgroundPlatform.instance.getPlatformVersion();
  }
}
