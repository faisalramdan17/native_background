import 'package:flutter_test/flutter_test.dart';
import 'package:native_background/native_background.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockNativeBackgroundPlatform with MockPlatformInterfaceMixin implements NativeBackgroundPlatform {
  @override
  Future<String?> getPlatformVersion() => Future.value('42');

  @override
  Future<bool> startService({
    String notificationTitle = 'Background Service',
    String notificationContent = 'Service is running in background',
    int heartbeatIntervalMinutes = 15,
    String heartbeatTitle = 'Service Active',
    String heartbeatContent = 'Background service is still running',
    bool autoStartOnBoot = true,
  }) => Future.value(true);

  @override
  Future<bool> stopService() => Future.value(true);

  @override
  Future<bool> isServiceRunning() => Future.value(false);

  @override
  Future<bool> requestBatteryOptimization() => Future.value(true);

  @override
  Future<bool> isBatteryOptimized() => Future.value(true);

  @override
  Future<bool> openBatterySettings() => Future.value(true);

  @override
  Future<String> getServiceLogs({int lineCount = 100}) => Future.value('test log');

  @override
  Future<String> getAllServiceLogs() => Future.value('all test logs');

  @override
  Future<bool> clearServiceLogs() => Future.value(true);

  @override
  Future<Map<String, dynamic>> getDiagnostics() => Future.value({'isRunning': false});
}

void main() {
  final NativeBackgroundPlatform initialPlatform = NativeBackgroundPlatform.instance;

  test('$MethodChannelNativeBackground is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelNativeBackground>());
  });

  test('getPlatformVersion', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    expect(await nativeBackgroundPlugin.getPlatformVersion(), '42');
  });

  test('startService', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    expect(await nativeBackgroundPlugin.startService(), true);
  });

  test('stopService', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    expect(await nativeBackgroundPlugin.stopService(), true);
  });

  test('isServiceRunning', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    expect(await nativeBackgroundPlugin.isServiceRunning(), false);
  });

  test('getDiagnostics', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    final diagnostics = await nativeBackgroundPlugin.getDiagnostics();
    expect(diagnostics, isA<Map<String, dynamic>>());
    expect(diagnostics['isRunning'], false);
  });

  test('getServiceLogs', () async {
    NativeBackground nativeBackgroundPlugin = NativeBackground();
    MockNativeBackgroundPlatform fakePlatform = MockNativeBackgroundPlatform();
    NativeBackgroundPlatform.instance = fakePlatform;

    expect(await nativeBackgroundPlugin.getServiceLogs(), 'test log');
  });
}
