package com.caritahub.native_background

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import com.caritahub.native_background.service.NativeBackgroundService
import com.caritahub.native_background.util.BatteryOptimizationHelper
import com.caritahub.native_background.util.ServiceConfig
import com.caritahub.native_background.util.ServiceLogger
import com.caritahub.native_background.util.ServicePreferences

/**
 * Flutter plugin entry point for native_background.
 *
 * Bridges the Dart API to native Android background service implementation.
 * Implements ActivityAware to access Activity context for permission requests
 * and battery optimization dialogs.
 *
 * Method Channel API:
 * - startService(config)   → Start the foreground service
 * - stopService()          → Stop the foreground service
 * - isServiceRunning()     → Check if service is active
 * - requestBatteryOptimization() → Open battery optimization dialog
 * - isBatteryOptimized()   → Check battery optimization status
 * - getServiceLogs()       → Get service log entries
 * - clearServiceLogs()     → Clear log file
 * - getDiagnostics()       → Get comprehensive diagnostics
 */
class NativeBackgroundPlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware {

    companion object {
        private const val TAG = "NativeBackgroundPlugin"
        private const val CHANNEL_NAME = "native_background"
        private const val REQUEST_CODE_BATTERY_OPT = 9001
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null

    // ──────────────────────────────────────────────
    // FlutterPlugin Lifecycle
    // ──────────────────────────────────────────────

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
        Log.i(TAG, "Plugin attached to engine")
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        Log.i(TAG, "Plugin detached from engine")
    }

    // ──────────────────────────────────────────────
    // ActivityAware Lifecycle
    // ──────────────────────────────────────────────

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    // ──────────────────────────────────────────────
    // Method Channel Handler
    // ──────────────────────────────────────────────

    override fun onMethodCall(call: MethodCall, result: Result) {
        Log.d(TAG, "Method call: ${call.method}")

        when (call.method) {
            "startService" -> handleStartService(call, result)
            "stopService" -> handleStopService(result)
            "isServiceRunning" -> handleIsServiceRunning(result)
            "requestBatteryOptimization" -> handleRequestBatteryOptimization(result)
            "isBatteryOptimized" -> handleIsBatteryOptimized(result)
            "openBatterySettings" -> handleOpenBatterySettings(result)
            "getServiceLogs" -> handleGetServiceLogs(call, result)
            "getAllServiceLogs" -> handleGetAllServiceLogs(result)
            "clearServiceLogs" -> handleClearServiceLogs(result)
            "getDiagnostics" -> handleGetDiagnostics(result)
            "getPlatformVersion" -> result.success("Android ${Build.VERSION.RELEASE}")
            else -> result.notImplemented()
        }
    }

    // ──────────────────────────────────────────────
    // Handler Methods
    // ──────────────────────────────────────────────

    private fun handleStartService(call: MethodCall, result: Result) {
        try {
            @Suppress("UNCHECKED_CAST")
            val configMap = call.arguments as? Map<String, Any?> ?: emptyMap()
            val config = ServiceConfig.fromMap(configMap)

            Log.i(TAG, "Starting service with config: $config")
            ServiceLogger.log(context, "Starting service from Flutter")

            NativeBackgroundService.start(context, config)

            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start service", e)
            ServiceLogger.log(context, "Start failed: ${e.message}")
            result.error("START_FAILED", e.message, e.stackTraceToString())
        }
    }

    private fun handleStopService(result: Result) {
        try {
            Log.i(TAG, "Stopping service")
            ServiceLogger.log(context, "Stopping service from Flutter")

            NativeBackgroundService.stop(context)

            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to stop service", e)
            result.error("STOP_FAILED", e.message, e.stackTraceToString())
        }
    }

    private fun handleIsServiceRunning(result: Result) {
        try {
            val isRunning = NativeBackgroundService.isRunning(context)
            result.success(isRunning)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to check service status", e)
            result.error("CHECK_FAILED", e.message, null)
        }
    }

    private fun handleRequestBatteryOptimization(result: Result) {
        try {
            val intent = BatteryOptimizationHelper.createBatteryOptimizationIntent(context)

            if (intent == null) {
                // Already exempted
                result.success(true)
                return
            }

            val currentActivity = activity
            if (currentActivity != null) {
                currentActivity.startActivityForResult(intent, REQUEST_CODE_BATTERY_OPT)
                result.success(true)
            } else {
                // No activity available, try with FLAG_NEW_TASK
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(true)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to request battery optimization", e)
            result.error("BATTERY_OPT_FAILED", e.message, null)
        }
    }

    private fun handleIsBatteryOptimized(result: Result) {
        try {
            val isExempted = BatteryOptimizationHelper.isIgnoringBatteryOptimizations(context)
            result.success(isExempted)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to check battery optimization", e)
            result.error("CHECK_FAILED", e.message, null)
        }
    }

    private fun handleOpenBatterySettings(result: Result) {
        try {
            val intent = BatteryOptimizationHelper.createBatterySettingsIntent()

            val currentActivity = activity
            if (currentActivity != null) {
                currentActivity.startActivity(intent)
            } else {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
            }
            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open battery settings", e)
            result.error("SETTINGS_FAILED", e.message, null)
        }
    }

    private fun handleGetServiceLogs(call: MethodCall, result: Result) {
        try {
            val lineCount = call.argument<Int>("lineCount") ?: 100
            val logs = ServiceLogger.readLastLines(context, lineCount)
            result.success(logs)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to get service logs", e)
            result.error("LOGS_FAILED", e.message, null)
        }
    }

    private fun handleClearServiceLogs(result: Result) {
        try {
            ServiceLogger.clearLogs(context)
            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to clear service logs", e)
            result.error("CLEAR_FAILED", e.message, null)
        }
    }

    private fun handleGetAllServiceLogs(result: Result) {
        try {
            val logs = ServiceLogger.readAllLogs(context)
            result.success(logs)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to get all service logs", e)
            result.error("LOGS_FAILED", e.message, null)
        }
    }

    private fun handleGetDiagnostics(result: Result) {
        try {
            val serviceDiag = ServicePreferences.getDiagnostics(context)
            val batteryDiag = BatteryOptimizationHelper.getDiagnostics(context)

            val combined = mutableMapOf<String, Any>()
            combined.putAll(serviceDiag)
            combined.putAll(batteryDiag)

            result.success(combined)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to get diagnostics", e)
            result.error("DIAG_FAILED", e.message, null)
        }
    }
}
