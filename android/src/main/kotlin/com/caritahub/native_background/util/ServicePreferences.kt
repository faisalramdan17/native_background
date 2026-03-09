package com.caritahub.native_background.util

import android.content.Context
import android.content.SharedPreferences
import android.util.Log

/**
 * SharedPreferences wrapper for persisting service state and configuration.
 *
 * Uses commit() instead of apply() for critical state (isRunning) to ensure
 * the data is written before the process might be killed.
 *
 * Stores:
 * - Service running state (survives process death)
 * - Full ServiceConfig (survives process death + reboot)
 * - Service start count for diagnostics
 */
object ServicePreferences {

    private const val TAG = "ServicePreferences"
    private const val PREFS_NAME = "native_background_prefs"

    // Keys
    private const val KEY_IS_RUNNING = "is_service_running"
    private const val KEY_WAS_RUNNING = "was_service_running"
    private const val KEY_NOTIFICATION_TITLE = "notification_title"
    private const val KEY_NOTIFICATION_CONTENT = "notification_content"
    private const val KEY_HEARTBEAT_INTERVAL = "heartbeat_interval_minutes"
    private const val KEY_HEARTBEAT_TITLE = "heartbeat_title"
    private const val KEY_HEARTBEAT_CONTENT = "heartbeat_content"
    private const val KEY_AUTO_START_ON_BOOT = "auto_start_on_boot"
    private const val KEY_START_COUNT = "start_count"
    private const val KEY_LAST_START_TIME = "last_start_time"

    private fun getPrefs(context: Context): SharedPreferences {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    /**
     * Mark the service as currently running.
     * Uses commit() to ensure persistence before potential process death.
     */
    fun setServiceRunning(context: Context, running: Boolean) {
        getPrefs(context).edit()
            .putBoolean(KEY_IS_RUNNING, running)
            .putBoolean(KEY_WAS_RUNNING, running)
            .apply {
                if (running) {
                    putLong(KEY_LAST_START_TIME, System.currentTimeMillis())
                    val count = getPrefs(context).getInt(KEY_START_COUNT, 0)
                    putInt(KEY_START_COUNT, count + 1)
                }
            }
            .commit() // commit() is intentional - must survive process death
        Log.d(TAG, "Service running state: $running")
    }

    /**
     * Check if the service is currently supposed to be running.
     */
    fun isServiceRunning(context: Context): Boolean {
        return getPrefs(context).getBoolean(KEY_IS_RUNNING, false)
    }

    /**
     * Check if the service was running before (for restart after boot/kill).
     */
    fun wasServiceRunning(context: Context): Boolean {
        return getPrefs(context).getBoolean(KEY_WAS_RUNNING, false)
    }

    /**
     * Save the full service configuration to SharedPreferences.
     */
    fun saveConfig(context: Context, config: ServiceConfig) {
        getPrefs(context).edit()
            .putString(KEY_NOTIFICATION_TITLE, config.notificationTitle)
            .putString(KEY_NOTIFICATION_CONTENT, config.notificationContent)
            .putInt(KEY_HEARTBEAT_INTERVAL, config.heartbeatIntervalMinutes)
            .putString(KEY_HEARTBEAT_TITLE, config.heartbeatTitle)
            .putString(KEY_HEARTBEAT_CONTENT, config.heartbeatContent)
            .putBoolean(KEY_AUTO_START_ON_BOOT, config.autoStartOnBoot)
            .commit()
        Log.d(TAG, "Config saved: $config")
    }

    /**
     * Load service configuration from SharedPreferences.
     * Returns defaults if no config was previously saved.
     */
    fun loadConfig(context: Context): ServiceConfig {
        val prefs = getPrefs(context)
        return ServiceConfig(
            notificationTitle = prefs.getString(KEY_NOTIFICATION_TITLE, "Background Service")!!,
            notificationContent = prefs.getString(KEY_NOTIFICATION_CONTENT, "Service is running")!!,
            heartbeatIntervalMinutes = prefs.getInt(KEY_HEARTBEAT_INTERVAL, 15),
            heartbeatTitle = prefs.getString(KEY_HEARTBEAT_TITLE, "Service Active")!!,
            heartbeatContent = prefs.getString(KEY_HEARTBEAT_CONTENT, "Background service is still running")!!,
            autoStartOnBoot = prefs.getBoolean(KEY_AUTO_START_ON_BOOT, true)
        )
    }

    /**
     * Get diagnostic information about the service.
     */
    fun getDiagnostics(context: Context): Map<String, Any> {
        val prefs = getPrefs(context)
        return mapOf(
            "isRunning" to prefs.getBoolean(KEY_IS_RUNNING, false),
            "wasRunning" to prefs.getBoolean(KEY_WAS_RUNNING, false),
            "startCount" to prefs.getInt(KEY_START_COUNT, 0),
            "lastStartTime" to prefs.getLong(KEY_LAST_START_TIME, 0),
            "autoStartOnBoot" to prefs.getBoolean(KEY_AUTO_START_ON_BOOT, true)
        )
    }

    /**
     * Clear all stored preferences.
     */
    fun clear(context: Context) {
        getPrefs(context).edit().clear().commit()
    }
}
