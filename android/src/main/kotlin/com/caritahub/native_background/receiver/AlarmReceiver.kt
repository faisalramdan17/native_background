package com.caritahub.native_background.receiver

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import com.caritahub.native_background.service.NativeBackgroundService
import com.caritahub.native_background.util.ServiceLogger
import com.caritahub.native_background.util.ServicePreferences
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Receives periodic alarm broadcasts to show heartbeat notifications.
 *
 * This serves two purposes:
 * 1. Visual proof that the background service is still alive
 * 2. Verification mechanism - if notifications stop, service died
 *
 * Each notification includes a timestamp so the user can see when
 * the last heartbeat occurred.
 */
class AlarmReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "AlarmReceiver"
        const val ACTION_HEARTBEAT = "com.caritahub.native_background.HEARTBEAT"
        const val REQUEST_CODE_HEARTBEAT = 30001
    }

    override fun onReceive(context: Context, intent: Intent) {
        Log.i(TAG, "Heartbeat alarm triggered")

        // Verify service is still supposed to be running
        if (!ServicePreferences.wasServiceRunning(context)) {
            Log.i(TAG, "Service not active, ignoring heartbeat")
            return
        }

        val config = ServicePreferences.loadConfig(context)
        val timestamp = SimpleDateFormat("HH:mm:ss dd/MM/yyyy", Locale.getDefault())
            .format(Date())

        val title = config.heartbeatTitle
        val content = "${config.heartbeatContent}\nLast check: $timestamp"

        ServiceLogger.log(context, "Heartbeat notification sent at $timestamp")

        showHeartbeatNotification(context, title, content)
    }

    private fun showHeartbeatNotification(context: Context, title: String, content: String) {
        val notificationManager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val notification = NotificationCompat.Builder(
            context,
            NativeBackgroundService.CHANNEL_ID_HEARTBEAT
        )
            .setContentTitle(title)
            .setContentText(content)
            .setStyle(NotificationCompat.BigTextStyle().bigText(content))
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setOngoing(true)
            .setAutoCancel(false)
            .setSilent(true) // Force silent
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()

        notificationManager.notify(
            NativeBackgroundService.NOTIFICATION_ID_HEARTBEAT,
            notification
        )
    }
}
