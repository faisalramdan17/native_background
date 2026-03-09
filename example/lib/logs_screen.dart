import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_background/native_background.dart';

/// Dedicated screen for viewing, filtering, and managing background service logs.
///
/// Features:
/// - Color-coded log levels (INFO=green, WARN=orange, ERROR=red)
/// - Filter by log level
/// - Search within logs
/// - Auto-refresh toggle
/// - Copy logs to clipboard
/// - View all logs (including rotated/old)
class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key});

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  final _plugin = NativeBackground();
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  String _rawLogs = ''; // ignore: unused_field
  List<_LogEntry> _allEntries = [];
  List<_LogEntry> _filteredEntries = [];
  bool _isLoading = true;
  bool _autoRefresh = false;
  bool _showAllLogs = false;
  Timer? _refreshTimer;

  // Filters
  bool _showInfo = true;
  bool _showWarn = true;
  bool _showError = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleAutoRefresh() {
    setState(() => _autoRefresh = !_autoRefresh);
    if (_autoRefresh) {
      _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) => _loadLogs());
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  Future<void> _loadLogs() async {
    try {
      final logs = _showAllLogs
          ? await _plugin.getAllServiceLogs()
          : await _plugin.getServiceLogs(lineCount: 500);

      if (!mounted) return;

      setState(() {
        _rawLogs = logs;
        _allEntries = _parseLogEntries(logs);
        _applyFilters();
        _isLoading = false;
      });

      // Scroll to top after load (since newest is on top)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.minScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _allEntries = [
          _LogEntry(
            timestamp: DateTime.now().toString(),
            level: _LogLevel.error,
            message: 'Failed to load logs: ${e.message}',
            rawLine: 'ERROR: ${e.message}',
          ),
        ];
        _applyFilters();
      });
    }
  }

  Future<void> _clearLogs() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Logs?'),
        content: const Text(
          'This will permanently delete all service logs including archived logs. This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _plugin.clearServiceLogs();
      await _loadLogs();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Logs cleared')));
      }
    }
  }

  void _copyLogsToClipboard() {
    final text = _filteredEntries.map((e) => e.rawLine).join('\n');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${_filteredEntries.length} log entries copied to clipboard')));
  }

  void _applyFilters() {
    _filteredEntries = _allEntries.where((entry) {
      // Level filter
      if (!_showInfo && entry.level == _LogLevel.info) return false;
      if (!_showWarn && entry.level == _LogLevel.warn) return false;
      if (!_showError && entry.level == _LogLevel.error) return false;

      // Search filter
      if (_searchQuery.isNotEmpty) {
        return entry.rawLine.toLowerCase().contains(_searchQuery.toLowerCase());
      }

      return true;
    }).toList();
  }

  List<_LogEntry> _parseLogEntries(String logs) {
    if (logs.trim().isEmpty) return [];

    final lines = logs.split('\n');
    final entries = <_LogEntry>[];
    _LogEntry? currentEntry;

    for (final line in lines) {
      if (line.trim().isEmpty) continue;

      // Try to parse structured log: [TIMESTAMP] [LEVEL] message
      final match = RegExp(
        r'^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3})\] \[(\w+)\] (.*)$',
      ).firstMatch(line);

      if (match != null) {
        // Save previous entry
        if (currentEntry != null) entries.add(currentEntry);

        final timestamp = match.group(1)!;
        final levelStr = match.group(2)!;
        final message = match.group(3)!;

        currentEntry = _LogEntry(
          timestamp: timestamp,
          level: _LogLevel.fromString(levelStr),
          message: message,
          rawLine: line,
        );
      } else if (currentEntry != null) {
        // Multi-line log entry (e.g., stack trace) - append to current
        currentEntry = _LogEntry(
          timestamp: currentEntry.timestamp,
          level: currentEntry.level,
          message: '${currentEntry.message}\n$line',
          rawLine: '${currentEntry.rawLine}\n$line',
        );
      } else {
        // Unstructured line (e.g., section headers)
        entries.add(_LogEntry(timestamp: '', level: _LogLevel.info, message: line, rawLine: line));
      }
    }

    // Don't forget the last entry
    if (currentEntry != null) entries.add(currentEntry);

    // Return reversed so newest entries are at the top (index 0)
    return entries.reversed.toList();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final errorCount = _allEntries.where((e) => e.level == _LogLevel.error).length;
    final warnCount = _allEntries.where((e) => e.level == _LogLevel.warn).length;
    final infoCount = _allEntries.where((e) => e.level == _LogLevel.info).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Service Logs'),
        centerTitle: true,
        actions: [
          // Auto-refresh toggle
          IconButton(
            icon: Icon(
              _autoRefresh ? Icons.sync : Icons.sync_disabled,
              color: _autoRefresh ? Colors.green : null,
            ),
            onPressed: _toggleAutoRefresh,
            tooltip: _autoRefresh ? 'Disable auto-refresh' : 'Enable auto-refresh (3s)',
          ),
          // Copy
          IconButton(
            icon: const Icon(Icons.copy),
            onPressed: _filteredEntries.isNotEmpty ? _copyLogsToClipboard : null,
            tooltip: 'Copy logs to clipboard',
          ),
          // Clear
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.red),
            onPressed: _clearLogs,
            tooltip: 'Clear all logs',
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Stats Bar ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: colorScheme.surfaceContainerHighest.withAlpha(80),
            child: Row(
              children: [
                _StatChip(
                  label: 'ERROR',
                  count: errorCount,
                  color: Colors.red,
                  isActive: _showError,
                  onTap: () {
                    setState(() {
                      _showError = !_showError;
                      _applyFilters();
                    });
                  },
                ),
                const SizedBox(width: 8),
                _StatChip(
                  label: 'WARN',
                  count: warnCount,
                  color: Colors.orange,
                  isActive: _showWarn,
                  onTap: () {
                    setState(() {
                      _showWarn = !_showWarn;
                      _applyFilters();
                    });
                  },
                ),
                const SizedBox(width: 8),
                _StatChip(
                  label: 'INFO',
                  count: infoCount,
                  color: Colors.green,
                  isActive: _showInfo,
                  onTap: () {
                    setState(() {
                      _showInfo = !_showInfo;
                      _applyFilters();
                    });
                  },
                ),
                const Spacer(),
                Text(
                  '${_filteredEntries.length}/${_allEntries.length}',
                  style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),

          // ── Search Bar ──
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search logs...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _applyFilters();
                                });
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onChanged: (value) {
                      setState(() {
                        _searchQuery = value;
                        _applyFilters();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                // Toggle all/recent logs
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Recent')),
                    ButtonSegment(value: true, label: Text('All')),
                  ],
                  selected: {_showAllLogs},
                  onSelectionChanged: (value) {
                    setState(() => _showAllLogs = value.first);
                    _loadLogs();
                  },
                  style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ],
            ),
          ),

          // ── Log Entries ──
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredEntries.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.terminal, size: 64, color: colorScheme.onSurfaceVariant.withAlpha(80)),
                        const SizedBox(height: 12),
                        Text(
                          _allEntries.isEmpty
                              ? 'No logs yet.\nStart the service to see logs.'
                              : 'No matching logs found.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: _filteredEntries.length,
                    itemBuilder: (context, index) {
                      return _LogEntryTile(entry: _filteredEntries[index]);
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        onPressed: _loadLogs,
        tooltip: 'Refresh',
        child: const Icon(Icons.refresh),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Log Level Enum
// ──────────────────────────────────────────────

enum _LogLevel {
  info,
  warn,
  error;

  static _LogLevel fromString(String s) {
    switch (s.toUpperCase()) {
      case 'WARN':
        return _LogLevel.warn;
      case 'ERROR':
        return _LogLevel.error;
      default:
        return _LogLevel.info;
    }
  }

  Color get color {
    switch (this) {
      case _LogLevel.info:
        return Colors.green;
      case _LogLevel.warn:
        return Colors.orange;
      case _LogLevel.error:
        return Colors.red;
    }
  }

  IconData get icon {
    switch (this) {
      case _LogLevel.info:
        return Icons.info_outline;
      case _LogLevel.warn:
        return Icons.warning_amber;
      case _LogLevel.error:
        return Icons.error_outline;
    }
  }

  String get label {
    switch (this) {
      case _LogLevel.info:
        return 'INFO';
      case _LogLevel.warn:
        return 'WARN';
      case _LogLevel.error:
        return 'ERROR';
    }
  }
}

// ──────────────────────────────────────────────
// Log Entry Model
// ──────────────────────────────────────────────

class _LogEntry {
  final String timestamp;
  final _LogLevel level;
  final String message;
  final String rawLine;

  const _LogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
    required this.rawLine,
  });
}

// ──────────────────────────────────────────────
// Stat Chip Widget
// ──────────────────────────────────────────────

class _StatChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;

  const _StatChip({
    required this.label,
    required this.count,
    required this.color,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? color.withAlpha(30) : Colors.grey.withAlpha(20),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isActive ? color.withAlpha(100) : Colors.grey.withAlpha(50)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: isActive ? color : Colors.grey),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isActive ? color : Colors.grey,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: isActive ? color : Colors.grey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────
// Log Entry Tile Widget
// ──────────────────────────────────────────────

class _LogEntryTile extends StatelessWidget {
  final _LogEntry entry;

  const _LogEntryTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isMultiLine = entry.message.contains('\n');
    final isStopEvent =
        entry.message.contains('SERVICE STOP EVENT') ||
        entry.message.contains('UNCAUGHT EXCEPTION') ||
        entry.message.contains('UNEXPECTED KILL');

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isStopEvent ? entry.level.color.withAlpha(15) : colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: isStopEvent ? Border.all(color: entry.level.color.withAlpha(60)) : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: entry.rawLine));
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Log entry copied'), duration: Duration(seconds: 1)));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row: icon + level + timestamp
              Row(
                children: [
                  Icon(entry.level.icon, size: 14, color: entry.level.color),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: entry.level.color.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      entry.level.label,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: entry.level.color,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (entry.timestamp.isNotEmpty)
                    Expanded(
                      child: Text(
                        entry.timestamp,
                        style: TextStyle(
                          fontSize: 10,
                          color: colorScheme.onSurfaceVariant.withAlpha(150),
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  if (isStopEvent)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.red.withAlpha(20),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.red.withAlpha(60)),
                      ),
                      child: const Text(
                        'STOP EVENT',
                        style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.red),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),

              // Message body
              SelectableText(
                entry.message,
                style: TextStyle(
                  fontSize: isMultiLine ? 11 : 12,
                  fontFamily: 'monospace',
                  color: colorScheme.onSurface,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
