package com.caritahub.native_background.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.caritahub.native_background.service.NativeBackgroundService
import com.caritahub.native_background.util.ServiceLogger
import com.caritahub.native_background.util.ServicePreferences

/**
 * Receives restart broadcasts when the service is unexpectedly killed.
 *
 * This acts as a safety net for aggressive OEM task killers (Xiaomi, Huawei, etc.)
 * that may ignore START_STICKY. The service schedules this alarm in onDestroy()
 * and onTaskRemoved() to ensure it comes back alive.
 */
class RestartReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "RestartReceiver"
        const val ACTION_RESTART = "com.caritahub.native_background.RESTART_SERVICE"
        const val REQUEST_CODE_RESTART = 20001
    }

    override fun onReceive(context: Context, intent: Intent) {
        Log.i(TAG, "Restart alarm triggered")
        ServiceLogger.log(context, "Restart alarm fired")

        // Check if service should be running
        if (!ServicePreferences.wasServiceRunning(context)) {
            Log.i(TAG, "Service was intentionally stopped, not restarting")
            return
        }

        // Check if service is already running
        if (NativeBackgroundService.isRunning(context)) {
            Log.i(TAG, "Service is already running, no restart needed")
            return
        }

        Log.i(TAG, "Restarting service")
        ServiceLogger.log(context, "Restarting service via RestartReceiver")

        try {
            val config = ServicePreferences.loadConfig(context)
            NativeBackgroundService.start(context, config)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to restart service", e)
            ServiceLogger.log(context, "Restart failed: ${e.message}")
        }
    }
}
