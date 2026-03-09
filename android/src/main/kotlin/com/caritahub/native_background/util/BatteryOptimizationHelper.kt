package com.caritahub.native_background.util

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log

/**
 * Helper for managing battery optimization exemptions.
 *
 * Battery optimization is the #1 reason background services get killed
 * on most Android devices. This helper provides methods to check status
 * and request exemption.
 *
 * OEM-specific considerations:
 * - Xiaomi: Has additional "autostart" permission
 * - Huawei: Has its own power management
 * - Samsung: Has device care/battery optimization
 * - OnePlus: Has battery optimization
 *
 * For full OEM support, consider directing users to dontkillmyapp.com
 */
object BatteryOptimizationHelper {

    private const val TAG = "BatteryOptHelper"

    /**
     * Check if the app is exempted from battery optimization.
     */
    fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true

        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return powerManager.isIgnoringBatteryOptimizations(context.packageName)
    }

    /**
     * Request battery optimization exemption.
     * This opens the system dialog asking user to allow unrestricted battery usage.
     *
     * @return Intent to start, or null if not needed
     */
    fun createBatteryOptimizationIntent(context: Context): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null

        if (isIgnoringBatteryOptimizations(context)) {
            Log.i(TAG, "Already ignoring battery optimizations")
            return null
        }

        return Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.parse("package:${context.packageName}")
        }
    }

    /**
     * Open battery optimization settings page.
     */
    fun createBatterySettingsIntent(): Intent {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        } else {
            Intent(Settings.ACTION_SETTINGS)
        }
    }

    /**
     * Get comprehensive battery/power status for diagnostics.
     */
    fun getDiagnostics(context: Context): Map<String, Any> {
        val result = mutableMapOf<String, Any>()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            result["isIgnoringBatteryOptimizations"] =
                powerManager.isIgnoringBatteryOptimizations(context.packageName)
            result["isDeviceIdleMode"] = powerManager.isDeviceIdleMode
            result["isPowerSaveMode"] = powerManager.isPowerSaveMode
        }

        result["manufacturer"] = Build.MANUFACTURER
        result["model"] = Build.MODEL
        result["sdkVersion"] = Build.VERSION.SDK_INT

        return result
    }
}
