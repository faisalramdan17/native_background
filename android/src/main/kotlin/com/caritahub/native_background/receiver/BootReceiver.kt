package com.caritahub.native_background.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import com.caritahub.native_background.service.NativeBackgroundService
import com.caritahub.native_background.util.ServiceLogger
import com.caritahub.native_background.util.ServicePreferences

/**
 * Receives BOOT_COMPLETED broadcast to restart the background service
 * after device reboot.
 *
 * Registered in AndroidManifest with directBootAware=true to handle
 * both normal and direct boot scenarios.
 *
 * Also handles:
 * - LOCKED_BOOT_COMPLETED for direct boot
 * - QUICKBOOT_POWERON for HTC/Huawei fast boot
 */
class BootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "BootReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        Log.i(TAG, "Boot event received: $action")
        ServiceLogger.log(context, "Boot event: $action")

        // Only restart if auto-start is enabled and service was previously running
        val config = ServicePreferences.loadConfig(context)
        if (!config.autoStartOnBoot) {
            Log.i(TAG, "Auto-start on boot is disabled, skipping")
            ServiceLogger.log(context, "Auto-start disabled, skipping boot restart")
            return
        }

        if (!ServicePreferences.wasServiceRunning(context)) {
            Log.i(TAG, "Service was not running before reboot, skipping")
            ServiceLogger.log(context, "Service was not running before reboot")
            return
        }

        Log.i(TAG, "Restarting service after boot")
        ServiceLogger.log(context, "Restarting service after boot")

        try {
            NativeBackgroundService.start(context, config)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to restart service after boot", e)
            ServiceLogger.log(context, "Boot restart failed: ${e.message}")
        }
    }
}
