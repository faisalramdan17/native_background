import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_background/native_background.dart';

import 'logs_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NativeBackgroundExampleApp());
}

class NativeBackgroundExampleApp extends StatelessWidget {
  const NativeBackgroundExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Native Background Service Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF6750A4),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF6750A4),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: const HomePage(),
    );
  }
}

// ──────────────────────────────────────────────
// Home Page
// ──────────────────────────────────────────────

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _plugin = NativeBackground();

  bool _isRunning = false;
  bool _isBatteryOptimized = false;
  Map<String, dynamic> _diagnostics = {};
  Timer? _statusTimer;

  // Configuration
  int _heartbeatMinutes = 15;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAll();

    // Poll service status every 5 seconds
    _statusTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkServiceStatus());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAll();
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([_checkServiceStatus(), _checkBatteryOptimization(), _loadDiagnostics()]);
  }

  Future<void> _checkServiceStatus() async {
    try {
      final isRunning = await _plugin.isServiceRunning();
      if (mounted) setState(() => _isRunning = isRunning);
    } on PlatformException catch (e) {
      debugPrint('Error checking service status: $e');
    }
  }

  Future<void> _checkBatteryOptimization() async {
    try {
      final isOptimized = await _plugin.isBatteryOptimized();
      if (mounted) setState(() => _isBatteryOptimized = isOptimized);
    } on PlatformException catch (e) {
      debugPrint('Error checking battery: $e');
    }
  }

  Future<void> _loadDiagnostics() async {
    try {
      final diag = await _plugin.getDiagnostics();
      if (mounted) setState(() => _diagnostics = diag);
    } on PlatformException catch (e) {
      debugPrint('Error loading diagnostics: $e');
    }
  }

  Future<void> _startService() async {
    try {
      await _plugin.startService(
        notificationTitle: 'CaritaHub Background',
        notificationContent: 'Service aktif berjalan di background',
        heartbeatIntervalMinutes: _heartbeatMinutes,
        heartbeatTitle: '💚 Service Aktif',
        heartbeatContent: 'Background service masih berjalan dengan baik',
        autoStartOnBoot: true,
      );
      await _refreshAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Service started successfully'), backgroundColor: Colors.green),
        );
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Failed to start: ${e.message}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _stopService() async {
    try {
      await _plugin.stopService();
      await _refreshAll();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('🛑 Service stopped'), backgroundColor: Colors.orange));
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Failed to stop: ${e.message}'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _requestBatteryOptimization() async {
    try {
      await _plugin.requestBatteryOptimization();
    } on PlatformException catch (e) {
      debugPrint('Battery optimization request failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Background Service'),
        centerTitle: true,
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshAll, tooltip: 'Refresh')],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ── Service Status Card ──
            _ServiceStatusCard(isRunning: _isRunning, onStart: _startService, onStop: _stopService),
            const SizedBox(height: 16),

            // ── Configuration Card ──
            _ConfigCard(
              heartbeatMinutes: _heartbeatMinutes,
              onChanged: (value) {
                setState(() => _heartbeatMinutes = value);
              },
            ),
            const SizedBox(height: 16),

            // ── Battery Optimization Card ──
            _BatteryCard(
              isBatteryOptimized: _isBatteryOptimized,
              onRequestOptimization: _requestBatteryOptimization,
              onOpenSettings: () => _plugin.openBatterySettings(),
            ),
            const SizedBox(height: 16),

            // ── Diagnostics Card ──
            _DiagnosticsCard(diagnostics: _diagnostics),
            const SizedBox(height: 16),

            // ── View Logs Button ──
            _ViewLogsCard(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LogsScreen())),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Service Status Card
// ──────────────────────────────────────────────

class _ServiceStatusCard extends StatelessWidget {
  final bool isRunning;
  final VoidCallback onStart;
  final VoidCallback onStop;

  const _ServiceStatusCard({required this.isRunning, required this.onStart, required this.onStop});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // Status indicator
            AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isRunning ? Colors.green.withAlpha(30) : Colors.red.withAlpha(30),
                border: Border.all(color: isRunning ? Colors.green : Colors.red, width: 3),
              ),
              child: Icon(
                isRunning ? Icons.play_arrow_rounded : Icons.stop_rounded,
                size: 40,
                color: isRunning ? Colors.green : Colors.red,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isRunning ? 'SERVICE RUNNING' : 'SERVICE STOPPED',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isRunning ? Colors.green : Colors.red,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isRunning
                  ? 'Background service is active and will persist even if you close the app'
                  : 'Tap START to begin the background service',
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 20),

            // Action buttons
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: isRunning ? null : onStart,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('START'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: isRunning ? onStop : null,
                    icon: const Icon(Icons.stop),
                    label: const Text('STOP'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Configuration Card
// ──────────────────────────────────────────────

class _ConfigCard extends StatelessWidget {
  final int heartbeatMinutes;
  final ValueChanged<int> onChanged;

  const _ConfigCard({required this.heartbeatMinutes, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Configuration',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Heartbeat Notification Interval',
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: heartbeatMinutes.toDouble(),
                    min: 1,
                    max: 60,
                    divisions: 59,
                    label: '$heartbeatMinutes min',
                    onChanged: (v) => onChanged(v.round()),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$heartbeatMinutes min',
                    style: TextStyle(fontWeight: FontWeight.bold, color: colorScheme.onPrimaryContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Notification will be sent every $heartbeatMinutes minutes to verify service is alive.',
              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Battery Optimization Card
// ──────────────────────────────────────────────

class _BatteryCard extends StatelessWidget {
  final bool isBatteryOptimized;
  final VoidCallback onRequestOptimization;
  final VoidCallback onOpenSettings;

  const _BatteryCard({
    required this.isBatteryOptimized,
    required this.onRequestOptimization,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isBatteryOptimized ? Icons.battery_std : Icons.battery_alert,
                  color: isBatteryOptimized ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Text(
                  'Battery Optimization',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isBatteryOptimized ? Colors.green.withAlpha(20) : Colors.orange.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isBatteryOptimized ? Colors.green.withAlpha(50) : Colors.orange.withAlpha(50),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isBatteryOptimized ? Icons.check_circle : Icons.warning_amber,
                    color: isBatteryOptimized ? Colors.green : Colors.orange,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isBatteryOptimized
                          ? 'App is exempted from battery optimization'
                          : 'Battery optimization may kill the service!',
                      style: TextStyle(
                        color: isBatteryOptimized ? Colors.green.shade700 : Colors.orange.shade700,
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!isBatteryOptimized) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onRequestOptimization,
                      icon: const Icon(Icons.shield, size: 18),
                      label: const Text('Request Exemption'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(onPressed: onOpenSettings, child: const Text('Settings')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Diagnostics Card
// ──────────────────────────────────────────────

class _DiagnosticsCard extends StatelessWidget {
  final Map<String, dynamic> diagnostics;

  const _DiagnosticsCard({required this.diagnostics});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.analytics, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Diagnostics',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (diagnostics.isEmpty)
              Text('No diagnostics available', style: TextStyle(color: colorScheme.onSurfaceVariant))
            else
              ...diagnostics.entries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 160,
                        child: Text(
                          entry.key,
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${entry.value}',
                          style: TextStyle(color: colorScheme.onSurface, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// View Logs Card (Navigation)
// ──────────────────────────────────────────────

class _ViewLogsCard extends StatelessWidget {
  final VoidCallback onTap;

  const _ViewLogsCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 1,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.terminal, color: colorScheme.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Service Logs',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'View errors, stop events, and diagnostics',
                      style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
