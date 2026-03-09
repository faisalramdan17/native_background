# native_background

Plugin Flutter yang mengimplementasikan **background service native yang robust** pada Android dan iOS menggunakan API native platform terbaik.

[![Platform](https://img.shields.io/badge/platform-android%20%7C%20ios-blue)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/dart-3.0+-brightgreen)](https://dart.dev)
[![Android](https://img.shields.io/badge/android-API%2026+-green)](https://developer.android.com)
[![iOS](https://img.shields.io/badge/ios-13.0+-lightgrey)](https://developer.apple.com)

> 🌐 **[Read in English →](README.md)**

---

## Daftar Isi

- [Fitur](#fitur)
- [Perbandingan Platform](#perbandingan-platform)
- [Cara Kerja](#cara-kerja)
  - [Android](#implementasi-android)
  - [iOS](#implementasi-ios)
- [Deep-Dive: Strategi Background iOS](#deep-dive-strategi-background-ios)
  - [BGAppRefreshTask vs BGProcessingTask](#bgappfreshtask-vs-bgprocessingtask)
  - [Di Mana Notification Di-Setup?](#di-mana-notification-di-setup)
- [Instalasi](#instalasi)
- [Setup](#setup)
  - [Android Setup](#android-setup)
  - [iOS Setup](#ios-setup)
- [API Reference](#api-reference)
- [Contoh Penggunaan](#contoh-penggunaan)
- [Logging & Diagnostik](#logging--diagnostik)
- [Struktur File](#struktur-file)
- [FAQ](#faq)

---

## Fitur

| Fitur | Android | iOS |
|-------|:-------:|:---:|
| Background service (foreground) | ✅ | ⚠️ BGTask |
| Tetap berjalan setelah app di-kill | ✅ | ⚠️ Terbatas |
| Auto-restart setelah device reboot | ✅ | ⚠️ Saat launch berikutnya |
| Notifikasi heartbeat berkala | ✅ | ✅ |
| Interval heartbeat bisa dikonfigurasi | ✅ | ✅ |
| Penanganan battery optimization | ✅ | ✅ |
| Logging berbasis file (structured) | ✅ | ✅ |
| Log levels (INFO/WARN/ERROR) | ✅ | ✅ |
| Diagnostik alasan service berhenti | ✅ | ✅ |
| Deteksi OOM / force-stop | ✅ Android 11+ | ✅ |
| Tombol "Stop" di notifikasi | ✅ | ✅ |

---

## Perbandingan Platform

> [!IMPORTANT]
> **iOS dan Android berperilaku sangat berbeda dalam hal eksekusi background.**
> Memahami perbedaan ini penting agar ekspektasi sesuai kenyataan.

| Aspek | Android | iOS |
|-------|---------|-----|
| **Model background** | Foreground Service (persisten) | BGTaskScheduler (dikelola sistem) |
| **Eksekusi setelah di-kill** | ✅ Restart otomatis via `START_STICKY` + `AlarmManager` | ⚠️ Hanya saat iOS memutuskan untuk membangunkan app |
| **Durasi eksekusi** | Tak terbatas (selama service berjalan) | ~30 detik (Refresh) / Beberapa menit (Processing) |
| **Trigger heartbeat** | `AlarmManager` alarm eksak berulang | `BGAppRefreshTask` + timer |
| **Restart saat reboot** | ✅ `BOOT_COMPLETED` BroadcastReceiver | ⚠️ Hanya saat app dibuka manual berikutnya |
| **Battery optimization** | ✅ Bisa minta pengecualian (bypass Doze) | ⚠️ Low Power Mode menekan BGTask |
| **Kanal notifikasi** | `NotificationChannel` (foreground persisten) | `UNUserNotificationCenter` (pengiriman langsung) |
| **Background worker** | `WorkManager` (boot) + `AlarmManager` (heartbeat) | `BGAppRefreshTask` + `BGProcessingTask` |

---

## Cara Kerja

### Implementasi Android

Android menggunakan **arsitektur service persisten berlapis**:

```
┌─────────────────────────────────────────────────────────────┐
│                   Lapisan Background Android                  │
├─────────────────────────────────────────────────────────────┤
│  Lapisan 1: Foreground Service (NativeBackgroundService)     │
│  └─ Menampilkan notifikasi persisten                         │
│  └─ Berjalan di prosesnya sendiri                            │
│  └─ START_STICKY → sistem me-restart jika di-kill            │
│                                                              │
│  Lapisan 2: AlarmManager (Heartbeat)                         │
│  └─ Tembak setiap N menit meski dalam mode Doze              │
│  └─ Memicu AlarmReceiver → kirim notifikasi lokal            │
│                                                              │
│  Lapisan 3: WorkManager (Persistensi Boot)                   │
│  └─ BootReceiver menangkap BOOT_COMPLETED                    │
│  └─ Me-restart service setelah device reboot                 │
│                                                              │
│  Lapisan 4: Enhanced Logging (ServiceLogger)                 │
│  └─ Menangkap alasan exit (Android 11+)                      │
│  └─ OOM kill, ANR, force stop, crash                         │
└─────────────────────────────────────────────────────────────┘
```

**Yang terjadi saat app di-kill:**

```
User paksa kill app
        │
        ↓
onTaskRemoved() dipanggil → log event + reschedule alarm
        │
        ↓
Service dihentikan OS
        │
        ↓ (START_STICKY bekerja)
OS me-restart service otomatis
        │
        ↓
AlarmManager tetap tembak pada interval berikutnya
        │
        ↓
Notifikasi heartbeat terkirim ✅
```

---

### Implementasi iOS

iOS menggunakan **strategi background berlapis dengan best-effort**:

```
┌─────────────────────────────────────────────────────────────┐
│                    Lapisan Background iOS                     │
├─────────────────────────────────────────────────────────────┤
│  Lapisan 1: BGAppRefreshTask (~30 detik eksekusi)            │
│  └─ Dijadwalkan dengan earliestBeginDate                     │
│  └─ Sistem memutuskan kapan berjalan (optimasi ML)           │
│  └─ Cocok untuk pekerjaan heartbeat cepat                    │
│                                                              │
│  Lapisan 2: BGProcessingTask (eksekusi beberapa menit)       │
│  └─ Berjalan saat device idle (biasanya malam/charging)      │
│  └─ Jendela eksekusi lebih panjang untuk sinkronisasi berat  │
│                                                              │
│  Lapisan 3: beginBackgroundTask (extended runtime)           │
│  └─ ~30 detik saat transisi ke background                    │
│  └─ Jembatan antara foreground dan eksekusi BGTask           │
│                                                              │
│  Lapisan 4: Local Notifications (UNUserNotificationCenter)   │
│  └─ Langsung dikirim dari callback BGTask                    │
│  └─ Timer-based saat di foreground                           │
│  └─ Alert terminasi saat app di-kill                         │
└─────────────────────────────────────────────────────────────┘
```

**Yang terjadi saat app di-kill di iOS:**

```
iOS menghentikan app
        │
        ↓
applicationWillTerminate() dipanggil
 → log event terminasi (memory, thermal state)
 → jadwalkan BGAppRefreshTask + BGProcessingTask
 → kirim notifikasi lokal "Service Terminated"
        │
        ↓
BGTaskScheduler membangunkan app di background (sistem yang putuskan kapan)
        │
        ↓
handleAppRefresh() / handleProcessingTask() dipanggil
 → kirim notifikasi heartbeat
 → jadwalkan BGTask berikutnya
        │
        ↓
User buka app → service aktif kembali otomatis ✅
```

---

## Deep-Dive: Strategi Background iOS

### BGAppRefreshTask vs BGProcessingTask

Keduanya merupakan bagian dari framework `BackgroundTasks` Apple (iOS 13+) dan saling melengkapi:

| Aspek | `BGAppRefreshTask` | `BGProcessingTask` |
|-------|-------------------|--------------------|
| **Tujuan** | Refresh data cepat | Pemrosesan berat di background |
| **Durasi eksekusi** | ~30 detik | Beberapa menit (tidak ada batas pasti) |
| **Frekuensi** | Lebih sering | Lebih jarang (ditentukan sistem) |
| **Butuh network?** | ❌ Tidak bisa ditentukan | ✅ `requiresNetworkConnectivity` |
| **Butuh charging?** | ❌ Tidak bisa ditentukan | ✅ `requiresExternalPower` |
| **Kapan berjalan?** | Dipelajari sistem (kebiasaan user) | Biasanya saat idle, sering malam hari |
| **Info.plist key** | `fetch` | `processing` |
| **Penggunaan di plugin ini** | Kirim notifikasi heartbeat | Kirim heartbeat (backup layer) |
| **Analogi** | Pelayan yang mampir tiap 30 menit | Chef memasak saat dapur sepi (malam) |

**Visualisasi timeline:**

```
App masuk background
      │
      ├──── Lapisan 3: beginBackgroundTask (~30 detik) ──────────────┐
      │                                                               │ Jembatan
      │                                                               │
      ├──── Lapisan 1: BGAppRefreshTask (~30 detik, lebih sering) ───┤
      │     Sistem menentukan kapan (bisa 15 menit - beberapa jam)   │
      │                                                               │
      └──── Lapisan 2: BGProcessingTask (menit, lebih jarang) ───────┘
            Sering berjalan malam hari saat device idle + charging

Setiap task tembak → sendHeartbeatNotification() → user lihat bukti ✅
```

**Detail cara sistem menjadwalkan BGAppRefreshTask:**

iOS menggunakan **Machine Learning** untuk belajar kapan user biasanya membuka app. Misalnya jika user selalu buka app jam 8 pagi, iOS akan menjadwalkan `BGAppRefreshTask` sekitar jam 7:55 agar data sudah fresh saat app dibuka.

```
Hari 1: User buka app jam 08:00 → iOS mencatat
Hari 2: User buka app jam 07:58 → iOS mencatat
Hari 3: iOS jadwalkan BGAppRefreshTask jam 07:50 → data sudah update jam 07:55
         User buka app jam 08:00 → data sudah fresh ✅
```

> [!WARNING]
> `earliestBeginDate` adalah **petunjuk minimum delay**, bukan jadwal pasti.
> Sistem bisa menunda eksekusi secara signifikan berdasarkan kondisi baterai, jaringan,
> pola perilaku pengguna, dan thermal state device.

> [!TIP]
> **Low Power Mode** menonaktifkan semua background task. Plugin kita mendeteksi ini
> dan mencatat warning. Pengguna sebaiknya mematikan Low Power Mode untuk keandalan optimal.

---

### Di Mana Notification Di-Setup?

**100% di kode native Swift/Kotlin — bukan di Flutter/Dart.**

Ini adalah keputusan desain yang krusial. Saat OS membangunkan app via `BGTask` (iOS) atau menembak `AlarmReceiver` (Android), **Flutter engine TIDAK aktif**. Hanya kode native yang berjalan. Oleh karena itu:

- **iOS**: `UNUserNotificationCenter` di-setup di `BackgroundServiceManager.swift`
- **Android**: `NotificationManager` dan `AlarmReceiver` ada di Kotlin

```
Alur:
Flutter Dart → "startService" → NativeBackgroundPlugin (Swift/Kotlin)
                                           │
                                           ↓
                                 BackgroundServiceManager
                                           │
                          ┌────────────────┴────────────────┐
                          ↓                                  ↓
             requestNotificationPermission()      startHeartbeatTimer()
             (UNUserNotificationCenter)                     │
                          │                       sendHeartbeatNotification()
                          ↓                       (UNUserNotificationCenter)
             Category + Action "Stop Service"
```

**Mengapa harus di native?**

Ketika BGTask tembak → Flutter engine tidak aktif → kode Dart tidak bisa dieksekusi → notifikasi tidak akan pernah terkirim jika ditangani di Dart. Ini prinsip yang sama seperti di Android di mana `AlarmReceiver.kt` menangani heartbeat alarm murni di native Kotlin tanpa melibatkan Flutter.

---

## Instalasi

Tambahkan ke `pubspec.yaml`:

```yaml
dependencies:
  native_background:
    path: ../  # atau path/git source kamu
```

```bash
flutter pub get
```

---

## Setup

### Android Setup

**1. `android/app/src/main/AndroidManifest.xml`** — Tambahkan permission:

```xml
<!-- Permission yang dibutuhkan -->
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

    <!-- Boot Receiver (auto-start setelah reboot) -->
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

**2. Selesai untuk Android!** Plugin menangani sisanya secara otomatis.

---

### iOS Setup

**1. `ios/Runner/Info.plist`** — Tambahkan background modes dan task identifier:

```xml
<!-- Background Modes -->
<key>UIBackgroundModes</key>
<array>
    <string>fetch</string>
    <string>processing</string>
</array>

<!-- BGTaskScheduler Permitted Identifiers (harus cocok dengan pola bundle ID kamu) -->
<key>BGTaskSchedulerPermittedIdentifiers</key>
<array>
    <string>com.caritahub.nativeBackground.refresh</string>
    <string>com.caritahub.nativeBackground.processing</string>
</array>
```

**2. Capabilities di Xcode:**
- Buka `Runner.xcworkspace` di Xcode
- Target **Runner** → **Signing & Capabilities**
- Klik **+ Capability**
- Tambahkan **Background Modes**
- Centang ✅ **Background fetch**
- Centang ✅ **Background processing**

> [!WARNING]
> `BGTaskSchedulerPermittedIdentifiers` di Info.plist **harus persis sama** dengan identifier yang digunakan di kode Swift. Jika tidak cocok, BGTaskScheduler akan gagal melakukan registrasi tanpa pesan error.

**3. Tidak perlu ubah AppDelegate.** Plugin mendaftarkan diri sebagai `FlutterPlugin` dan otomatis terhubung ke lifecycle via `registrar.addApplicationDelegate(instance)`.

---

## API Reference

### `startService()`

Memulai background service. Di Android ini meluncurkan Foreground Service. Di iOS ini mendaftarkan BGTask dan mengirim heartbeat pertama.

```dart
await NativeBackground().startService(
  notificationTitle: 'My App',                 // Judul notifikasi foreground (Android)
  notificationContent: 'Sedang berjalan...',   // Isi notifikasi foreground (Android)
  heartbeatIntervalMinutes: 15,                // Interval heartbeat (kedua platform)
  heartbeatTitle: '💚 Masih Berjalan',         // Judul notifikasi heartbeat
  heartbeatContent: 'Service aktif',           // Isi notifikasi heartbeat
  autoStartOnBoot: true,                       // Auto-restart setelah reboot (Android)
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

- **Android**: Buka dialog sistem untuk mengecualikan app dari Doze/battery optimization
- **iOS**: Buka halaman Settings app (info Low Power Mode)

```dart
await NativeBackground().requestBatteryOptimization();
```

### `isBatteryOptimized()`

- **Android**: Returns `true` jika app **tidak dibatasi** (diputihkan dari optimasi)
- **iOS**: Returns `true` jika **Low Power Mode MATI**

```dart
final bool ok = await NativeBackground().isBatteryOptimized();
```

### `getServiceLogs()`

Mengembalikan N baris terakhir log berbasis file. Log ini bertahan meski proses mati.

```dart
final String logs = await NativeBackground().getServiceLogs(lineCount: 100);
```

### `getAllServiceLogs()`

Mengembalikan semua log termasuk log yang sudah dirotasi/diarsipkan.

```dart
final String allLogs = await NativeBackground().getAllServiceLogs();
```

### `clearServiceLogs()`

```dart
await NativeBackground().clearServiceLogs();
```

### `getDiagnostics()`

Mengembalikan `Map<String, dynamic>` berisi info diagnostik spesifik platform.

```dart
final Map<String, dynamic> diag = await NativeBackground().getDiagnostics();
// Kunci Android: isRunning, platform, androidVersion, uptime, heartbeatCount,
//               lastHeartbeat, batteryOptimized, serviceRestartCount, ...
// Kunci iOS:    isRunning, platform, systemVersion, deviceModel, uptime,
//               heartbeatCount, lastHeartbeat, backgroundTimeRemaining,
//               batteryState, batteryLevel, lowPowerMode, ...
```

---

## Contoh Penggunaan

```dart
import 'package:native_background/native_background.dart';

final _service = NativeBackground();

// Mulai service
await _service.startService(
  notificationTitle: 'CaritaHub Background',
  notificationContent: 'Service aktif berjalan di background',
  heartbeatIntervalMinutes: 15,
  heartbeatTitle: '💚 Service Aktif',
  heartbeatContent: 'Background service masih berjalan dengan baik',
  autoStartOnBoot: true,
);

// Cek status
final bool running = await _service.isServiceRunning();

// Minta pengecualian baterai
await _service.requestBatteryOptimization();

// Ambil log
final String logs = await _service.getServiceLogs(lineCount: 50);

// Stop service
await _service.stopService();
```

---

## Logging & Diagnostik

Kedua platform menulis **log terstruktur berbasis file** yang bertahan antar restart app:

```
[2026-03-04 09:00:00.000] [INFO] ═══ SERVICE STARTED ═══
[2026-03-04 09:00:00.001] [INFO]   Interval heartbeat: 15 menit
[2026-03-04 09:15:00.123] [INFO] Heartbeat #1 terkirim jam 09:15:00
[2026-03-04 09:30:00.456] [INFO] Heartbeat #2 terkirim jam 09:30:00
[2026-03-04 10:00:15.789] [WARN] App masuk background — memperpanjang eksekusi
[2026-03-04 10:00:45.000] [WARN] ═══ APP TERMINATION EVENT ═══
[2026-03-04 10:00:45.001] [WARN]   Uptime Sistem: 86400 detik
[2026-03-04 10:00:45.002] [WARN]   Thermal State: Nominal
[2026-03-04 10:00:45.003] [ERROR] Uncaught exception: java.lang.RuntimeException: ...
```

**Android juga menangkap** (API 30+) via `ActivityManager.getHistoricalProcessExitReasons()`:
- **Alasan persis** kenapa proses di-kill:
  - `REASON_ANR` — App Not Responding (macet)
  - `REASON_LOW_MEMORY` — Dibunuh karena kehabisan RAM
  - `REASON_CRASH` — Exception tidak tertangani
  - `REASON_USER_REQUESTED` — User paksa berhenti
  - `REASON_SIGNALED` — Kill via sinyal
  - `REASON_EXCESSIVE_RESOURCE_USAGE` — CPU/memori melebihi batas

**App contoh dilengkapi `LogsScreen` tersendiri** dengan:
- Level log berwarna (🔴 ERROR, 🟠 WARN, 🟢 INFO)
- Filter chip per level
- Pencarian real-time
- Toggle Recent / All logs (termasuk log yang dirotasi)
- Auto-refresh setiap 3 detik
- Highlight STOP EVENT (kill service terlihat jelas)
- Salin ke clipboard

---

## Struktur File

```
native_background/
├── lib/
│   ├── native_background.dart                    # Public API
│   ├── native_background_platform_interface.dart  # Abstract interface
│   └── native_background_method_channel.dart      # Method channel bridge
│
├── android/src/main/kotlin/com/caritahub/native_background/
│   ├── NativeBackgroundPlugin.kt                 # Bridge Flutter ↔ Android
│   ├── service/
│   │   └── NativeBackgroundService.kt            # Core foreground service
│   ├── receiver/
│   │   ├── AlarmReceiver.kt                      # Handler alarm heartbeat
│   │   └── BootReceiver.kt                       # Handler reboot device
│   └── util/
│       ├── ServiceConfig.kt                      # Model konfigurasi
│       ├── ServiceLogger.kt                      # Logger berbasis file
│       ├── ServicePreferences.kt                 # Wrapper SharedPreferences
│       └── BatteryOptimizationHelper.kt          # Helper battery exemption
│
├── ios/Classes/
│   ├── NativeBackgroundPlugin.swift              # Bridge Flutter ↔ iOS + lifecycle
│   ├── BackgroundServiceManager.swift            # Core manager BGTask
│   ├── ServiceConfig.swift                       # Model konfigurasi
│   └── ServiceLogger.swift                       # Logger berbasis file
│
└── example/
    ├── lib/
    │   ├── main.dart                             # App contoh (layar utama)
    │   └── logs_screen.dart                      # Viewer log tersendiri
    └── ios/Runner/
        └── Info.plist                            # Background modes + task ID
```

---

## FAQ

### Q: Apakah Android service benar-benar tetap hidup setelah app di-kill?

**Ya**, di kebanyakan device. `NativeBackgroundService` menggunakan `START_STICKY` yang menginstruksikan OS untuk me-restart-nya. `AlarmManager` dengan `setExactAndAllowWhileIdle` tembak bahkan dalam mode Doze. Namun, **kustomisasi ROM OEM yang agresif** (Xiaomi MIUI, Huawei EMUI, OnePlus OxygenOS) masih bisa mematikan background service. User sebaiknya:
1. Nonaktifkan battery optimization untuk app
2. Aktifkan "Autostart" di pengaturan OEM
3. Kunci app di recent tasks

### Q: Apakah iOS benar-benar berjalan di background?

**Tergantung definisinya.** iOS tidak bisa menjalankan background thread persisten seperti Android. Namun:
- `BGAppRefreshTask` tembak secara berkala (dikontrol sistem)
- App **bangun sebentar** untuk mengeksekusi pekerjaan dan kirim notifikasi
- Dari perspektif user, mereka menerima notifikasi heartbeat sebagai bukti service "hidup"
- State disimpan di `UserDefaults` sehingga service aktif kembali saat app berikutnya dibuka

### Q: Apa arti "interval heartbeat" di iOS vs Android?

- **Android**: Alarm tembak **tepat** setiap N menit (±status battery optimization)
- **iOS**: `earliestBeginDate` hanya menetapkan **minimum delay**. Sistem memutuskan eksekusi aktual. Jika kamu set 15 menit, bisa tembak 15 menit atau 2 jam — OS yang putuskan berdasarkan baterai, pola user, thermal sate, dll.

### Q: Kenapa notification ditangani di kode native, bukan Dart?

Saat OS membangunkan app via `BGAppRefreshTask` (iOS) atau menembak `AlarmReceiver` (Android), **Flutter engine tidak berjalan**. Hanya kode Swift/Kotlin yang dieksekusi. Oleh karena itu semua penjadwalan notifikasi harus dilakukan secara native. Kode Flutter Dart hanya memicu panggilan `startService()` awal.

### Q: Bagaimana cara debug background task di iOS?

Gunakan konsol Xcode dan perintah LLDB ini untuk mensimulasikan task:
```lldb
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.caritahub.nativeBackground.refresh"]
```
Atau jeda di debugger dan jalankan via debug console.

### Q: Permission apa saja yang dibutuhkan di Android?

| Permission | Tujuan |
|-----------|--------|
| `FOREGROUND_SERVICE` | Menjalankan foreground service |
| `FOREGROUND_SERVICE_DATA_SYNC` | Tipe foreground service Android 14+ |
| `POST_NOTIFICATIONS` | Kirim notifikasi heartbeat (Android 13+) |
| `RECEIVE_BOOT_COMPLETED` | Auto-start setelah reboot |
| `WAKE_LOCK` | Jaga CPU tetap aktif saat alarm |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Minta pengecualian Doze |
| `SCHEDULE_EXACT_ALARM` | Timing heartbeat presisi |

---

## Catatan Spesifik Platform

### Android — Kompatibilitas OEM

Beberapa produsen device mengimplementasikan penghematan baterai agresif yang mematikan background app. Pengaturan yang disarankan per OEM:

| OEM | Lokasi Pengaturan |
|-----|------------------|
| Xiaomi (MIUI) | Pengaturan → Aplikasi → Kelola Aplikasi → [App] → Penghemat Baterai → Tidak ada batasan + Autostart |
| Huawei (EMUI) | Pengaturan → Baterai → Peluncuran Aplikasi → [App] → Kelola secara manual |
| Samsung (One UI) | Pengaturan → Aplikasi → [App] → Baterai → Tidak dibatasi |
| OnePlus | Pengaturan → Baterai → Optimasi Baterai → [App] → Jangan Optimalkan |

### iOS — Low Power Mode

Saat **Low Power Mode** aktif, iOS menangguhkan SEMUA background task. Plugin mendeteksi ini via `ProcessInfo.processInfo.isLowPowerModeEnabled` dan:
- Mencatat warning di log service
- Melaporkan `isBatteryOptimized()` sebagai `false`
- User sebaiknya menonaktifkan Low Power Mode agar service berjalan andal

---

## Requirements

| Platform | Versi Minimum |
|---------|--------------|
| Android (API) | 26 (Android 8.0 Oreo) |
| iOS | 13.0 |
| Flutter SDK | ≥ 3.3.0 |
| Dart SDK | ≥ 3.0.0 |
