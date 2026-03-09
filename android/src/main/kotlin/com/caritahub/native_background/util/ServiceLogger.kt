package com.caritahub.native_background.util

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.Process
import android.util.Log
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * File-based logger for the background service with log levels.
 *
 * Writes structured log entries to a file in the app's internal storage.
 * Essential because logcat is not available when the app process is killed.
 *
 * Log format: [TIMESTAMP] [LEVEL] message
 *
 * Features:
 * - Thread-safe via synchronized blocks
 * - Log levels: INFO, WARN, ERROR
 * - Exception stack trace capture
 * - System stop reason detection
 * - Auto-rotates when file exceeds max size
 * - Persistent across process death
 */
object ServiceLogger {

    private const val TAG = "ServiceLogger"
    private const val LOG_FILE_NAME = "native_background_service.log"
    private const val MAX_LOG_SIZE_BYTES = 1024 * 1024 // 1 MB
    private const val ROTATED_LOG_FILE_NAME = "native_background_service.log.old"

    private val dateFormat = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)

    enum class Level(val tag: String) {
        INFO("INFO"),
        WARN("WARN"),
        ERROR("ERROR")
    }

    // ──────────────────────────────────────────────
    // Public Logging API
    // ──────────────────────────────────────────────

    /**
     * Log an INFO level message.
     */
    fun log(context: Context, message: String) {
        writeLog(context, Level.INFO, message)
    }

    /**
     * Log a WARN level message.
     */
    fun warn(context: Context, message: String) {
        writeLog(context, Level.WARN, message)
    }

    /**
     * Log an ERROR level message.
     */
    fun error(context: Context, message: String, throwable: Throwable? = null) {
        val fullMessage = if (throwable != null) {
            val sw = StringWriter()
            throwable.printStackTrace(PrintWriter(sw))
            "$message\n  Exception: ${throwable.javaClass.simpleName}: ${throwable.message}\n  Stack: ${sw.toString().take(500)}"
        } else {
            message
        }
        writeLog(context, Level.ERROR, fullMessage)
    }

    /**
     * Log detailed system information about why a service may have stopped.
     * Call this in onDestroy/onTaskRemoved for maximum diagnostic value.
     */
    fun logServiceStopInfo(context: Context, reason: String) {
        val sb = StringBuilder()
        sb.appendLine("═══ SERVICE STOP EVENT ═══")
        sb.appendLine("  Reason: $reason")
        sb.appendLine("  PID: ${Process.myPid()}")
        sb.appendLine("  UID: ${Process.myUid()}")
        sb.appendLine("  Time: ${dateFormat.format(Date())}")

        // Memory info
        try {
            val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val memInfo = ActivityManager.MemoryInfo()
            activityManager.getMemoryInfo(memInfo)
            sb.appendLine("  Available RAM: ${memInfo.availMem / (1024 * 1024)} MB")
            sb.appendLine("  Total RAM: ${memInfo.totalMem / (1024 * 1024)} MB")
            sb.appendLine("  Low Memory: ${memInfo.lowMemory}")
        } catch (e: Exception) {
            sb.appendLine("  Memory info unavailable: ${e.message}")
        }

        // Historical exit reasons (Android 11+)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val exitReasons = activityManager.getHistoricalProcessExitReasons(
                    context.packageName, 0, 5
                )
                if (exitReasons.isNotEmpty()) {
                    sb.appendLine("  ── Recent Process Exit Reasons ──")
                    for (info in exitReasons) {
                        val reasonStr = getExitReasonString(info.reason)
                        val importanceStr = getImportanceString(info.importance)
                        sb.appendLine("    [${dateFormat.format(Date(info.timestamp))}]")
                        sb.appendLine("      Reason: $reasonStr (code ${info.reason})")
                        sb.appendLine("      Status: ${info.status}")
                        sb.appendLine("      Importance: $importanceStr")
                        sb.appendLine("      Description: ${info.description ?: "N/A"}")
                        sb.appendLine("      PSS: ${info.pss / 1024} MB, RSS: ${info.rss / 1024} MB")
                    }
                } else {
                    sb.appendLine("  No recent exit reasons recorded")
                }
            } catch (e: Exception) {
                sb.appendLine("  Exit reasons unavailable: ${e.message}")
            }
        } else {
            sb.appendLine("  Exit reasons: requires API 30+ (current: ${Build.VERSION.SDK_INT})")
        }

        sb.appendLine("═══════════════════════════")
        writeLog(context, Level.WARN, sb.toString())
    }

    /**
     * Log an uncaught exception with full stack trace.
     */
    fun logUncaughtException(context: Context, thread: Thread, throwable: Throwable) {
        val sw = StringWriter()
        throwable.printStackTrace(PrintWriter(sw))
        val message = """
            |═══ UNCAUGHT EXCEPTION ═══
            |  Thread: ${thread.name} (ID: ${thread.id})
            |  Exception: ${throwable.javaClass.name}
            |  Message: ${throwable.message}
            |  Stack Trace:
            |${sw.toString().lines().joinToString("\n") { "    $it" }}
            |═══════════════════════════
        """.trimMargin()
        writeLog(context, Level.ERROR, message)
    }

    // ──────────────────────────────────────────────
    // Read Logs
    // ──────────────────────────────────────────────

    /**
     * Read all log entries as a string.
     */
    @Synchronized
    fun readLogs(context: Context): String {
        return try {
            val logFile = getLogFile(context)
            if (logFile.exists()) logFile.readText() else ""
        } catch (e: Exception) {
            Log.e(TAG, "Failed to read logs", e)
            "Error reading logs: ${e.message}"
        }
    }

    /**
     * Get the last N lines of logs.
     */
    @Synchronized
    fun readLastLines(context: Context, lineCount: Int = 100): String {
        return try {
            val logFile = getLogFile(context)
            if (!logFile.exists()) return ""

            val lines = logFile.readLines()
            val start = maxOf(0, lines.size - lineCount)
            lines.subList(start, lines.size).joinToString("\n")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to read logs", e)
            "Error reading logs: ${e.message}"
        }
    }

    /**
     * Read ALL logs including rotated logs.
     * Returns older logs first, then current logs.
     */
    @Synchronized
    fun readAllLogs(context: Context): String {
        return try {
            val sb = StringBuilder()
            val rotatedFile = getRotatedLogFile(context)
            if (rotatedFile.exists()) {
                sb.appendLine("═══ OLDER LOGS ═══")
                sb.append(rotatedFile.readText())
                sb.appendLine()
                sb.appendLine("═══ CURRENT LOGS ═══")
            }
            val logFile = getLogFile(context)
            if (logFile.exists()) {
                sb.append(logFile.readText())
            }
            sb.toString()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to read all logs", e)
            "Error reading logs: ${e.message}"
        }
    }

    /**
     * Clear all logs.
     */
    @Synchronized
    fun clearLogs(context: Context) {
        try {
            getLogFile(context).delete()
            getRotatedLogFile(context).delete()
            Log.d(TAG, "Logs cleared")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to clear logs", e)
        }
    }

    // ──────────────────────────────────────────────
    // Internal
    // ──────────────────────────────────────────────

    @Synchronized
    private fun writeLog(context: Context, level: Level, message: String) {
        try {
            val logFile = getLogFile(context)

            // Rotate if too large
            if (logFile.exists() && logFile.length() > MAX_LOG_SIZE_BYTES) {
                rotateLog(context)
            }

            val timestamp = dateFormat.format(Date())
            val entry = "[$timestamp] [${level.tag}] $message\n"

            logFile.appendText(entry)

            // Also write to logcat
            when (level) {
                Level.INFO -> Log.i(TAG, message)
                Level.WARN -> Log.w(TAG, message)
                Level.ERROR -> Log.e(TAG, message)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to write log", e)
        }
    }

    private fun getLogFile(context: Context): File {
        return File(context.filesDir, LOG_FILE_NAME)
    }

    private fun getRotatedLogFile(context: Context): File {
        return File(context.filesDir, ROTATED_LOG_FILE_NAME)
    }

    private fun rotateLog(context: Context) {
        try {
            val logFile = getLogFile(context)
            val rotatedFile = getRotatedLogFile(context)

            if (rotatedFile.exists()) rotatedFile.delete()
            logFile.renameTo(rotatedFile)

            Log.d(TAG, "Log file rotated")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to rotate log file", e)
        }
    }

    // ──────────────────────────────────────────────
    // Android Exit Reason Helpers
    // ──────────────────────────────────────────────

    private fun getExitReasonString(reason: Int): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "UNKNOWN"
        return when (reason) {
            android.app.ApplicationExitInfo.REASON_ANR -> "ANR (App Not Responding)"
            android.app.ApplicationExitInfo.REASON_CRASH -> "CRASH"
            android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "NATIVE CRASH"
            android.app.ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "DEPENDENCY DIED"
            android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE RESOURCE USAGE"
            android.app.ApplicationExitInfo.REASON_EXIT_SELF -> "EXIT SELF"
            android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INIT FAILURE"
            android.app.ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW MEMORY (OOM)"
            android.app.ApplicationExitInfo.REASON_OTHER -> "OTHER"
            android.app.ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "PERMISSION CHANGE"
            android.app.ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED (killed by signal)"
            android.app.ApplicationExitInfo.REASON_UNKNOWN -> "UNKNOWN"
            android.app.ApplicationExitInfo.REASON_USER_REQUESTED -> "USER REQUESTED (force stop)"
            android.app.ApplicationExitInfo.REASON_USER_STOPPED -> "USER STOPPED (settings)"
            else -> "CODE_$reason"
        }
    }

    private fun getImportanceString(importance: Int): String {
        return when (importance) {
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "FOREGROUND"
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE -> "FOREGROUND_SERVICE"
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "VISIBLE"
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_SERVICE -> "SERVICE"
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_CACHED -> "CACHED"
            android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_GONE -> "GONE"
            else -> "IMPORTANCE_$importance"
        }
    }
}
