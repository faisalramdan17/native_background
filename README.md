# native_background

A Flutter plugin that implements **robust native background services** on Android and iOS using best-practice platform-specific native APIs.

[![Platform](https://img.shields.io/badge/platform-android%20%7C%20ios-blue)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/dart-3.0+-brightgreen)](https://dart.dev)
[![Android](https://img.shields.io/badge/android-API%2026+-green)](https://developer.android.com)
[![iOS](https://img.shields.io/badge/ios-13.0+-lightgrey)](https://developer.apple.com)

> 🌏 **[Baca dalam Bahasa Indonesia →](README-ID.md)**

---

## Table of Contents

- [Features](#features)
- [Platform Comparison](#platform-comparison)
- [How It Works](#how-it-works)
  - [Android](#android-implementation)
  - [iOS](#ios-implementation)
- [Background Strategy Deep-Dive](#background-strategy-deep-dive)
  - [BGAppRefreshTask vs BGProcessingTask (iOS)](#bgappfreshtask-vs-bgprocessingtask-ios)
  - [Where are Notifications Set Up?](#where-are-notifications-set-up)
- [Installation](#installation)
- [Setup](#setup)
  - [Android Setup](#android-setup)
  - [iOS Setup](#ios-setup)
- [API Reference](#api-reference)
- [Usage Example](#usage-example)
- [Logging & Diagnostics](#logging--diagnostics)
- [File Structure](#file-structure)
- [FAQ](#faq)

---

## Features

| Feature | Android | iOS |
|---------|:-------:|:---:|
| Background service (foreground) | ✅ | ⚠️ BGTask |
| Persists after app killed | ✅ | ⚠️ Limited |
| Auto-restart on device reboot | ✅ | ⚠️ Next launch |
| Periodic heartbeat notifications | ✅ | ✅ |
| Configurable heartbeat interval | ✅ | ✅ |
| Battery optimization handling | ✅ | ✅ |
| File-based structured logging | ✅ | ✅ |
| Log levels (INFO/WARN/ERROR) | ✅ | ✅ |
| Stop-reason diagnostics | ✅ | ✅ |
| OOM / force-stop detection | ✅ Android 11+ | ✅ |
| Notification action (Stop button) | ✅ | ✅ |

---

## Platform Comparison

> [!IMPORTANT]
> **iOS and Android behave fundamentally differently regarding background execution.**
> Understanding this distinction is essential for setting correct expectations.

| Aspect | Android | iOS |
|--------|---------|-----|
| **Background model** | Foreground Service (persistent) | BGTaskScheduler (system-managed) |
| **Execution after kill** | ✅ Restarts automatically via `START_STICKY` + `AlarmManager` | ⚠️ Runs only when iOS decides to wake the app |
| **Execution time** | Unlimited (while service is running) | ~30s (Refresh) / Minutes (Processing) |
| **Heartbeat trigger** | `AlarmManager` exact repeating alarm | `BGAppRefreshTask` + timer |
| **Restart on boot** | ✅ `BOOT_COMPLETED` BroadcastReceiver | ⚠️ On next manual app launch |
| **Battery optimization** | ✅ Can request exemption (Doze bypass) | ⚠️ Low Power Mode throttles BGTasks |
| **Notification channel** | `NotificationChannel` (persistent foreground) | `UNUserNotificationCenter` (immediate delivery) |
| **Background worker** | `WorkManager` (boot) + `AlarmManager` (heartbeat) | `BGAppRefreshTask` + `BGProcessingTask` |

---

## How It Works

### Android Implementation

Android uses a **multi-layer persistent service architecture**:

```
┌─────────────────────────────────────────────────────────────┐
│                    Android Background Layers                 │
├─────────────────────────────────────────────────────────────┤
│  Layer 1: Foreground Service (NativeBackgroundService)       │
│  └─ Shows persistent notification                            │
│  └─ Runs in its own process                                  │
│  └─ START_STICKY → system restarts it if killed              │
│                                                              │
│  Layer 2: AlarmManager (Heartbeat)                           │
│  └─ Fires every N minutes regardless of Doze mode            │
│  └─ Triggers AlarmReceiver → sends local notification        │
│                                                              │
│  Layer 3: WorkManager (Boot Persistence)                     │
│  └─ BootReceiver catches BOOT_COMPLETED                      │
│  └─ Restarts service after device reboot                     │
│                                                              │
│  Layer 4: Enhanced Logging (ServiceLogger)                   │
│  └─ Captures exit reasons (Android 11+ getHistoricalProcessExitReasons)
│  └─ OOM kills, ANR, force stops, crashes                     │
└─────────────────────────────────────────────────────────────┘
```

**What happens when the app is killed:**

```
User force-kills app
        │
        ↓
onTaskRemoved() called → logs event + reschedules alarm
        │
        ↓
Service terminated by OS
        │
        ↓ (START_STICKY kicks in)
OS restarts service automatically
        │
        ↓
AlarmManager still fires at next interval
        │
        ↓
Heartbeat notification sent ✅
```

---

### iOS Implementation

iOS uses a **multi-layer best-effort background strategy**:

```
┌─────────────────────────────────────────────────────────────┐
│                      iOS Background Layers                   │
├─────────────────────────────────────────────────────────────┤
│  Layer 1: BGAppRefreshTask (~30s execution)                  │
│  └─ Scheduled with earliestBeginDate                         │
│  └─ System decides actual run time (ML-optimized)            │
│  └─ Good for quick heartbeat work                            │
│                                                              │
│  Layer 2: BGProcessingTask (minutes execution)               │
│  └─ Runs when device is idle (often overnight/charging)      │
│  └─ Longer execution window for heavier sync work            │
│                                                              │
│  Layer 3: beginBackgroundTask (extended runtime)             │
│  └─ ~30s when transitioning to background                    │
│  └─ Bridges gap between foreground and BGTask execution      │
│                                                              │
│  Layer 4: Local Notifications (UNUserNotificationCenter)     │
│  └─ Fired immediately from BGTask callbacks                  │
│  └─ Timer-based in foreground                                │
│  └─ Termination alert on app kill                            │
└─────────────────────────────────────────────────────────────┘
```

**What happens when the app is killed on iOS:**

```
iOS terminates app
        │
        ↓
applicationWillTerminate() called
 → logs termination event (memory, thermal state)
 → schedules BGAppRefreshTask + BGProcessingTask
 → fires "Service Terminated" local notification
        │
        ↓
BGTaskScheduler wakes app in background (system decides when)
        │
        ↓
handleAppRefresh() / handleProcessingTask() called
 → sends heartbeat notification
 → re-schedules next BGTask
        │
        ↓
User opens app → service re-activates automatically ✅
```

---

## Background Strategy Deep-Dive

### BGAppRefreshTask vs BGProcessingTask (iOS)

Both are part of Apple's `BackgroundTasks` framework (iOS 13+). They serve complementary roles:

| Aspect | `BGAppRefreshTask` | `BGProcessingTask` |
|--------|-------------------|--------------------|
| **Purpose** | Quick data refresh | Heavy background processing |
| **Execution time** | ~30 seconds | Several minutes (no hard limit) |
| **Frequency** | More frequent | Less frequent (system decides) |
| **Network required?** | ❌ Cannot specify | ✅ `requiresNetworkConnectivity` |
| **Charging required?** | ❌ Cannot specify | ✅ `requiresExternalPower` |
| **Runs when?** | System-learned (based on user habits) | Typically idle, often overnight |
| **Info.plist key** | `fetch` | `processing` |
| **Use case in this plugin** | Send heartbeat notification | Send heartbeat (backup layer) |
| **Analogy** | Waiter checking on you every 30 min | Chef cooking your full meal when kitchen is quiet |

**Timeline visualization:**

```
App goes background
      │
      ├──── Layer 3: beginBackgroundTask (~30s) ──────────────────┐
      │                                                            │ Bridge
      │                                                            │
      ├──── Layer 1: BGAppRefreshTask (~30s, more frequent) ──────┤
      │     System decides when (could be 15min - several hours)  │
      │                                                            │
      └──── Layer 2: BGProcessingTask (minutes, less frequent) ───┘
            Often runs overnight when device is idle + charging

Each task fires → sendHeartbeatNotification() → user sees proof ✅
```

> [!WARNING]
> `earliestBeginDate` is a **minimum delay hint**, not an exact schedule.
> The system can delay execution significantly based on battery, network, and user behavior patterns.

> [!TIP]
> **Low Power Mode** disables all background tasks. Our plugin detects this and logs a warning.
> Users should be advised to disable Low Power Mode for best reliability.

---

### Where are Notifications Set Up?

**100% in native Swift/Kotlin code — not in Flutter/Dart.**

This is a critical design decision. When the app is in the background and a `BGTask` fires, the **Flutter engine is NOT active**. Only native code runs. Therefore:

- **iOS**: `UNUserNotificationCenter` is set up in `BackgroundServiceManager.swift`
- **Android**: `NotificationManager` and `AlarmReceiver` are in Kotlin

```
Flow:
Flutter Dart → "startService" → NativeBackgroundPlugin (Swift/Kotlin)
                                        │
                                        ↓
                              BackgroundServiceManager
                                        │
                         ┌──────────────┴──────────────┐
                         ↓                              ↓
              requestNotificationPermission()   startHeartbeatTimer()
              (UNUserNotificationCenter)               │
                         │                    sendHeartbeatNotification()
                         ↓                    (UNUserNotificationCenter)
              Category + "Stop" action
```

---

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  native_background:
    path: ../  # or your path/git source
```

```bash
flutter pub get
```

---

## Setup

### Android Setup

**1. `android/app/src/main/AndroidManifest.xml`** — Add permissions:

```xml
<!-- Required permissions -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />

<application ...>
    <!-- Background Service -->
    <service
        android:name="com.caritahub.native_background.service.NativeBackgroundService"
        android:exported="false"
        android:foregroundServiceType="dataSync"
        android:stopWithTask="false" />

    <!-- Boot Receiver (auto-start after reboot) -->
    <receiver
        android:name="com.caritahub.native_background.receiver.BootReceiver"
        android:exported="true">
        <intent-filter>
            <action android:name="android.intent.action.BOOT_COMPLETED" />
            <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
        </intent-filter>
    </receiver>

    <!-- Alarm Receiver (heartbeat) -->
    <receiver
        android:name="com.caritahub.native_background.receiver.AlarmReceiver"
        android:exported="false" />
</application>
```

**2. That's it for Android!** The plugin handles everything else.

---

### iOS Setup

**1. `ios/Runner/Info.plist`** — Add background modes and task identifiers:

```xml
<!-- Background Modes -->
<key>UIBackgroundModes</key>
<array>
    <string>fetch</string>
    <string>processing</string>
</array>

<!-- BGTaskScheduler Permitted Identifiers (must match your bundle ID pattern) -->
<key>BGTaskSchedulerPermittedIdentifiers</key>
<array>
    <string>com.caritahub.nativeBackground.refresh</string>
    <string>com.caritahub.nativeBackground.processing</string>
</array>
```

**2. Xcode Capabilities** — Enable in Xcode:
- Open `Runner.xcworkspace`
- Target **Runner** → **Signing & Capabilities**
- Click **+ Capability**
- Add **Background Modes**
- Check ✅ **Background fetch**
- Check ✅ **Background processing**

> [!WARNING]
> The `BGTaskSchedulerPermittedIdentifiers` in Info.plist **must exactly match** the identifiers used in the Swift code. Otherwise BGTaskScheduler will silently fail to register.

**3. No AppDelegate changes needed.** The plugin registers as a `FlutterPlugin` and automatically hooks into the lifecycle via `registrar.addApplicationDelegate(instance)`.

---

## API Reference

### `startService()`

Starts the background service. On Android this launches a Foreground Service. On iOS this registers BGTasks and sends the first heartbeat.

```dart
await NativeBackground().startService(
  notificationTitle: 'My App',            // Foreground notification title (Android)
  notificationContent: 'Running...',      // Foreground notification body (Android)
  heartbeatIntervalMinutes: 15,           // Heartbeat interval (both platforms)
  heartbeatTitle: '💚 Still Running',     // Heartbeat notification title
  heartbeatContent: 'Service is active',  // Heartbeat notification body
  autoStartOnBoot: true,                  // Auto-restart on device reboot (Android)
);
```

### `stopService()`

```dart
await NativeBackground().stopService();
```

### `isServiceRunning()`

```dart
final bool running = await NativeBackground().isServiceRunning();
```

### `requestBatteryOptimization()`

- **Android**: Opens system dialog to exempt app from Doze/battery optimization
- **iOS**: Opens app Settings page (Low Power Mode info)

```dart
await NativeBackground().requestBatteryOptimization();
```

### `isBatteryOptimized()`

- **Android**: Returns `true` if app is **whitelisted** (NOT being optimized)
- **iOS**: Returns `true` if **Low Power Mode is OFF**

```dart
final bool ok = await NativeBackground().isBatteryOptimized();
```

### `getServiceLogs()`

Returns last N lines of file-based service logs. These survive process death.

```dart
final String logs = await NativeBackground().getServiceLogs(lineCount: 100);
```

### `getAllServiceLogs()`

Returns all logs including rotated/archived logs.

```dart
final String allLogs = await NativeBackground().getAllServiceLogs();
```

### `clearServiceLogs()`

```dart
await NativeBackground().clearServiceLogs();
```

### `getDiagnostics()`

Returns a `Map<String, dynamic>` with platform-specific diagnostic info.

```dart
final Map<String, dynamic> diag = await NativeBackground().getDiagnostics();
// Android keys: isRunning, platform, androidVersion, uptime, heartbeatCount,
//               lastHeartbeat, batteryOptimized, serviceRestartCount, ...
// iOS keys:     isRunning, platform, systemVersion, deviceModel, uptime,
//               heartbeatCount, lastHeartbeat, backgroundTimeRemaining,
//               batteryState, batteryLevel, lowPowerMode, ...
```

---

## Usage Example

```dart
import 'package:native_background/native_background.dart';

final _service = NativeBackground();

// Start
await _service.startService(
  notificationTitle: 'CaritaHub Background',
  notificationContent: 'Service berjalan di background',
  heartbeatIntervalMinutes: 15,
  heartbeatTitle: '💚 Service Aktif',
  heartbeatContent: 'Background service masih berjalan',
  autoStartOnBoot: true,
);

// Check
final bool running = await _service.isServiceRunning();

// Request battery exemption
await _service.requestBatteryOptimization();

// Get logs
final String logs = await _service.getServiceLogs(lineCount: 50);

// Stop
await _service.stopService();
```

---

## Logging & Diagnostics

Both platforms write **structured, file-based logs** that persist across app restarts:

```
[2026-03-04 09:00:00.000] [INFO] ═══ SERVICE STARTED ═══
[2026-03-04 09:00:00.001] [INFO]   Heartbeat interval: 15 min
[2026-03-04 09:15:00.123] [INFO] Heartbeat #1 sent at 09:15:00
[2026-03-04 09:30:00.456] [INFO] Heartbeat #2 sent at 09:30:00
[2026-03-04 10:00:15.789] [WARN] App entered background — extending execution
[2026-03-04 10:00:45.000] [WARN] ═══ APP TERMINATION EVENT ═══
[2026-03-04 10:00:45.001] [WARN]   System Uptime: 86400s
[2026-03-04 10:00:45.002] [WARN]   Thermal State: Nominal
[2026-03-04 10:00:45.003] [ERROR] Uncaught exception: java.lang.RuntimeException: ...
```

**Android additionally captures** (API 30+):
- `ActivityManager.getHistoricalProcessExitReasons()` — the **exact reason** the process was killed:
  - `REASON_ANR` — App Not Responding
  - `REASON_LOW_MEMORY` — OOM kill
  - `REASON_CRASH` — Unhandled exception
  - `REASON_USER_REQUESTED` — User force-stopped
  - `REASON_SIGNALED` — Signal kill
  - `REASON_EXCESSIVE_RESOURCE_USAGE` — CPU/memory exceeded limits

**The example app includes a dedicated `LogsScreen`** with:
- Color-coded log levels (🔴 ERROR, 🟠 WARN, 🟢 INFO)
- Filter chips by level
- Real-time search
- Recent / All logs toggle (includes rotated logs)
- Auto-refresh every 3 seconds
- STOP EVENT highlighting (service kills are visually prominent)
- Clipboard copy

---

## File Structure

```
native_background/
├── lib/
│   ├── native_background.dart                    # Public API
│   ├── native_background_platform_interface.dart  # Abstract interface
│   └── native_background_method_channel.dart      # Method channel bridge
│
├── android/src/main/kotlin/com/caritahub/native_background/
│   ├── NativeBackgroundPlugin.kt                 # Flutter ↔ Android bridge
│   ├── service/
│   │   └── NativeBackgroundService.kt            # Core foreground service
│   ├── receiver/
│   │   ├── AlarmReceiver.kt                      # Heartbeat alarm handler
│   │   └── BootReceiver.kt                       # Device reboot handler
│   └── util/
│       ├── ServiceConfig.kt                      # Configuration model
│       ├── ServiceLogger.kt                      # File-based logger
│       ├── ServicePreferences.kt                 # SharedPreferences wrapper
│       └── BatteryOptimizationHelper.kt          # Battery exemption helper
│
├── ios/Classes/
│   ├── NativeBackgroundPlugin.swift              # Flutter ↔ iOS bridge + lifecycle
│   ├── BackgroundServiceManager.swift            # Core BGTask manager
│   ├── ServiceConfig.swift                       # Configuration model
│   └── ServiceLogger.swift                       # File-based logger
│
└── example/
    ├── lib/
    │   ├── main.dart                             # Example app (home screen)
    │   └── logs_screen.dart                      # Dedicated logs viewer
    └── ios/Runner/
        └── Info.plist                            # Background modes + task IDs
```

---

## FAQ

### Q: Will the Android service truly survive after the app is killed?

**Yes**, on most devices. The `NativeBackgroundService` uses `START_STICKY` which instructs the OS to restart it. `AlarmManager` with `setExactAndAllowWhileIdle` fires even in Doze mode. However, **aggressive OEM ROM customizations** (Xiaomi MIUI, Huawei EMUI, OnePlus OxygenOS) may still kill background services. Users should:
1. Disable battery optimization for the app
2. Enable "autostart" in OEM settings
3. Lock the app in recent tasks

### Q: Is the iOS behavior truly "background"?

**It depends on the definition.** The iOS app cannot run a persistent background thread like Android. However:
- `BGAppRefreshTask` fires periodically (system-controlled)
- The app **wakes up** briefly to execute work and send notifications
- From the user's perspective, they receive heartbeat notifications proving the service is "alive"
- State is persisted in `UserDefaults` so the service re-activates on next app launch

### Q: What does "heartbeat interval" mean on iOS vs Android?

- **Android**: The alarm fires **exactly** every N minutes (±battery optimization state)
- **iOS**: `earliestBeginDate` sets a **minimum delay**. The system decides actual execution. If you set 15 minutes, it could fire in 15 minutes or 2 hours — the OS decides based on battery, user behavior, thermal state, etc.

### Q: Why are notifications handled in native code, not Dart?

When the OS wakes the app via `BGAppRefreshTask` (iOS) or fires an `AlarmReceiver` (Android), the **Flutter engine is not running**. Only native Swift/Kotlin code executes. Therefore all notification scheduling must be done natively. The Flutter Dart code only triggers the initial `startService()` call.

### Q: How do I debug background tasks on iOS?

Use Xcode's console and this LLDB command to simulate a task firing:
```lldb
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.caritahub.nativeBackground.refresh"]
```
Or pause in the debugger and run it via the debug console.

### Q: What permissions does the Android version need?

| Permission | Purpose |
|-----------|---------|
| `FOREGROUND_SERVICE` | Run foreground service |
| `FOREGROUND_SERVICE_DATA_SYNC` | Android 14+ foreground service type |
| `POST_NOTIFICATIONS` | Send heartbeat notifications (Android 13+) |
| `RECEIVE_BOOT_COMPLETED` | Auto-start after reboot |
| `WAKE_LOCK` | Keep CPU awake during alarm |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Request Doze exemption |
| `SCHEDULE_EXACT_ALARM` | Precise heartbeat timing |

---

## Platform-Specific Notes

### Android — OEM Compatibility

Some device manufacturers implement aggressive battery-saving that kills background apps. Recommended settings per OEM:

| OEM | Setting Location |
|-----|-----------------|
| Xiaomi (MIUI) | Settings → Apps → Manage Apps → [App] → Battery Saver → No restrictions + Autostart |
| Huawei (EMUI) | Settings → Battery → App Launch → [App] → Manage manually |
| Samsung (One UI) | Settings → Apps → [App] → Battery → Unrestricted |
| OnePlus | Settings → Battery → Battery Optimization → [App] → Don't Optimize |

### iOS — Low Power Mode

When **Low Power Mode** is enabled, iOS suspends ALL background tasks. The plugin detects this via `ProcessInfo.processInfo.isLowPowerModeEnabled` and:
- Logs a warning in the service log
- Reports `isBatteryOptimized()` as `false`
- Users should disable Low Power Mode for the service to run reliably

---

## Requirements

| Platform | Minimum Version |
|---------|----------------|
| Android (API) | 26 (Android 8.0 Oreo) |
| iOS | 13.0 |
| Flutter SDK | ≥ 3.3.0 |
| Dart SDK | ≥ 3.0.0 |
