package com.caritahub.native_background.service

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import com.caritahub.native_background.receiver.AlarmReceiver
import com.caritahub.native_background.receiver.RestartReceiver
import com.caritahub.native_background.util.ServiceConfig
import com.caritahub.native_background.util.ServiceLogger
import com.caritahub.native_background.util.ServicePreferences

/**
 * A robust foreground service that persists even when the app is killed.
 *
 * Architecture decisions:
 * - Uses START_STICKY to request OS restart after termination
 * - Acquires partial WakeLock to prevent CPU sleep during critical operations
 * - Schedules restart via AlarmManager as fallback for aggressive OEMs
 * - Sends periodic notifications via AlarmManager to prove liveness
 * - stopWithTask=false in manifest ensures service survives task removal
 */
class NativeBackgroundService : Service() {

    companion object {
        private const val TAG = "NativeBgService"

        // Notification channels (v2 to force importance update in OS)
        const val CHANNEL_ID_FOREGROUND = "native_bg_foreground_v2"
        const val CHANNEL_ID_HEARTBEAT = "native_bg_heartbeat_v2"

        // Notification IDs
        const val NOTIFICATION_ID_FOREGROUND = 10001
        const val NOTIFICATION_ID_HEARTBEAT = 10002

        // Actions
        const val ACTION_START = "com.caritahub.native_background.ACTION_START"
        const val ACTION_STOP = "com.caritahub.native_background.ACTION_STOP"
        const val ACTION_UPDATE_CONFIG = "com.caritahub.native_background.ACTION_UPDATE_CONFIG"

        // Extras
        const val EXTRA_NOTIFICATION_TITLE = "notification_title"
        const val EXTRA_NOTIFICATION_CONTENT = "notification_content"
        const val EXTRA_HEARTBEAT_INTERVAL_MINUTES = "heartbeat_interval_minutes"
        const val EXTRA_HEARTBEAT_TITLE = "heartbeat_title"
        const val EXTRA_HEARTBEAT_CONTENT = "heartbeat_content"
        const val EXTRA_AUTO_START_ON_BOOT = "auto_start_on_boot"

        /**
         * Convenience method to start the service with proper configuration.
         */
        fun start(context: Context, config: ServiceConfig) {
            val intent = Intent(context, NativeBackgroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_NOTIFICATION_TITLE, config.notificationTitle)
                putExtra(EXTRA_NOTIFICATION_CONTENT, config.notificationContent)
                putExtra(EXTRA_HEARTBEAT_INTERVAL_MINUTES, config.heartbeatIntervalMinutes)
                putExtra(EXTRA_HEARTBEAT_TITLE, config.heartbeatTitle)
                putExtra(EXTRA_HEARTBEAT_CONTENT, config.heartbeatContent)
                putExtra(EXTRA_AUTO_START_ON_BOOT, config.autoStartOnBoot)
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /**
         * Convenience method to stop the service.
         */
        fun stop(context: Context) {
            val intent = Intent(context, NativeBackgroundService::class.java).apply {
                action = ACTION_STOP
            }
            context.startService(intent)
        }

        /**
         * Check if the service is currently running.
         */
        fun isRunning(context: Context): Boolean {
            return ServicePreferences.isServiceRunning(context)
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var isServiceStarted = false
    private lateinit var config: ServiceConfig

    // ──────────────────────────────────────────────
    // Service Lifecycle
    // ──────────────────────────────────────────────

    override fun onCreate() {
        super.onCreate()
        Log.i(TAG, "Service onCreate")
        ServiceLogger.log(this, "Service created")
        createNotificationChannels()

        // Install uncaught exception handler to log crashes
        val defaultHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            ServiceLogger.logUncaughtException(this, thread, throwable)
            defaultHandler?.uncaughtException(thread, throwable)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.i(TAG, "onStartCommand: action=${intent?.action}, flags=$flags, startId=$startId")

        when (intent?.action) {
            ACTION_START -> {
                ServiceLogger.log(this, "Service start requested from app")
                config = extractConfig(intent)
                ServicePreferences.saveConfig(this, config)
                startForegroundService()
            }
            ACTION_STOP -> {
                ServiceLogger.log(this, "Service stop requested from app")
                stopForegroundService()
                return START_NOT_STICKY
            }
            ACTION_UPDATE_CONFIG -> {
                ServiceLogger.log(this, "Config update requested")
                config = extractConfig(intent)
                ServicePreferences.saveConfig(this, config)
                updateNotification()
                scheduleHeartbeatAlarm()
            }
            null -> {
                // Service restarted by system after being killed
                // flags will contain START_FLAG_REDELIVERY or START_FLAG_RETRY
                val flagStr = when {
                    flags and START_FLAG_REDELIVERY != 0 -> "REDELIVERY"
                    flags and START_FLAG_RETRY != 0 -> "RETRY"
                    else -> "NONE($flags)"
                }
                ServiceLogger.warn(this, "Service restarted by system (null intent, flags=$flagStr)")
                ServiceLogger.logServiceStopInfo(this, "System restart (examining previous exit reasons)")
                config = ServicePreferences.loadConfig(this)
                startForegroundService()
            }
            else -> {
                ServiceLogger.warn(this, "Unknown action: ${intent.action}")
            }
        }

        // START_STICKY tells the OS to recreate the service after it's killed
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        Log.w(TAG, "Service onDestroy")

        if (isServiceStarted) {
            // Service was killed unexpectedly (not by user)
            ServiceLogger.error(this, "Service destroyed while still marked as running - UNEXPECTED KILL")
            ServiceLogger.logServiceStopInfo(this, "Unexpected destruction (service was active)")
            scheduleRestartAlarm()
        } else {
            ServiceLogger.log(this, "Service destroyed (clean shutdown)")
        }

        releaseWakeLock()
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.w(TAG, "Task removed (app swiped away)")
        ServiceLogger.warn(this, "App task removed (user swiped app from recents)")
        ServiceLogger.logServiceStopInfo(this, "Task removed by user")

        // Schedule restart alarm as a safety net
        scheduleRestartAlarm()

        super.onTaskRemoved(rootIntent)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        val levelStr = when (level) {
            TRIM_MEMORY_RUNNING_MODERATE -> "RUNNING_MODERATE"
            TRIM_MEMORY_RUNNING_LOW -> "RUNNING_LOW"
            TRIM_MEMORY_RUNNING_CRITICAL -> "RUNNING_CRITICAL"
            TRIM_MEMORY_UI_HIDDEN -> "UI_HIDDEN"
            TRIM_MEMORY_BACKGROUND -> "BACKGROUND"
            TRIM_MEMORY_MODERATE -> "MODERATE"
            TRIM_MEMORY_COMPLETE -> "COMPLETE"
            else -> "LEVEL_$level"
        }
        ServiceLogger.warn(this, "Memory trim requested: $levelStr")
        if (level >= TRIM_MEMORY_RUNNING_LOW) {
            ServiceLogger.logServiceStopInfo(this, "Memory trim $levelStr - service at risk")
        }
    }

    override fun onLowMemory() {
        super.onLowMemory()
        ServiceLogger.error(this, "LOW MEMORY WARNING - service may be killed by OOM killer")
        ServiceLogger.logServiceStopInfo(this, "Low memory event")
    }

    // ──────────────────────────────────────────────
    // Foreground Service Management
    // ──────────────────────────────────────────────

    private fun startForegroundService() {
        if (isServiceStarted) {
            Log.i(TAG, "Service already running, updating...")
            updateNotification()
            scheduleHeartbeatAlarm()
            return
        }

        Log.i(TAG, "Starting foreground service")
        ServiceLogger.log(this, "Starting foreground service")

        isServiceStarted = true
        ServicePreferences.setServiceRunning(this, true)

        // Acquire wake lock
        acquireWakeLock()

        // Start as foreground with notification
        val notification = buildForegroundNotification()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                // Android 14+ requires foreground service type
                startForeground(
                    NOTIFICATION_ID_FOREGROUND,
                    notification,
                    android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NOTIFICATION_ID_FOREGROUND, notification)
            }
            Log.i(TAG, "Foreground service started successfully")
            ServiceLogger.log(this, "Foreground service started successfully")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start foreground service", e)
            ServiceLogger.error(this, "Failed to start foreground service", e)
        }

        // Schedule periodic heartbeat notifications
        scheduleHeartbeatAlarm()
    }

    private fun stopForegroundService() {
        Log.i(TAG, "Stopping foreground service")
        ServiceLogger.log(this, "Service stopped by user")

        isServiceStarted = false
        ServicePreferences.setServiceRunning(this, false)

        // Cancel heartbeat alarm
        cancelHeartbeatAlarm()

        // Cancel restart alarm
        cancelRestartAlarm()

        // Release wake lock
        releaseWakeLock()

        // Stop foreground and remove notification
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }

        stopSelf()
    }

    // ──────────────────────────────────────────────
    // Notification Management
    // ──────────────────────────────────────────────

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            // Foreground service channel (silent, persistent)
            val foregroundChannel = NotificationChannel(
                CHANNEL_ID_FOREGROUND,
                "Background Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Persistent notification for background service"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            notificationManager.createNotificationChannel(foregroundChannel)

            // Heartbeat channel (silent for v2)
            val heartbeatChannel = NotificationChannel(
                CHANNEL_ID_HEARTBEAT,
                "Heartbeat Notifications",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Periodic notifications showing service is alive"
                setShowBadge(false)
            }
            notificationManager.createNotificationChannel(heartbeatChannel)
        }
    }

    private fun buildForegroundNotification(): Notification {
        val title = if (::config.isInitialized) config.notificationTitle else "Background Service"
        val content = if (::config.isInitialized) config.notificationContent else "Service is running"

        // Create pending intent to open the app
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = if (launchIntent != null) {
            PendingIntent.getActivity(
                this, 0, launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else null

        // Create stop action
        val stopIntent = Intent(this, NativeBackgroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this, 1, stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID_FOREGROUND)
            .setContentTitle(title)
            .setContentText(content)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setOngoing(true)
            .setAutoCancel(false)
            .setSilent(true) // Force silent
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pendingIntent)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Stop",
                stopPendingIntent
            )
            .build()
    }

    private fun updateNotification() {
        if (!isServiceStarted) return

        val notification = buildForegroundNotification()
        val notificationManager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID_FOREGROUND, notification)
    }

    // ──────────────────────────────────────────────
    // Heartbeat Alarm (Periodic Notification)
    // ──────────────────────────────────────────────

    private fun scheduleHeartbeatAlarm() {
        val intervalMinutes = if (::config.isInitialized) config.heartbeatIntervalMinutes else 15
        val intervalMs = intervalMinutes * 60 * 1000L

        Log.i(TAG, "Scheduling heartbeat alarm every $intervalMinutes minutes")
        ServiceLogger.log(this, "Heartbeat alarm scheduled: every ${intervalMinutes}m")

        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(this, AlarmReceiver::class.java).apply {
            action = AlarmReceiver.ACTION_HEARTBEAT
        }
        val pendingIntent = PendingIntent.getBroadcast(
            this, AlarmReceiver.REQUEST_CODE_HEARTBEAT, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Use setRepeating for reliability across OEM variations
        alarmManager.setRepeating(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + intervalMs,
            intervalMs,
            pendingIntent
        )
    }

    private fun cancelHeartbeatAlarm() {
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(this, AlarmReceiver::class.java).apply {
            action = AlarmReceiver.ACTION_HEARTBEAT
        }
        val pendingIntent = PendingIntent.getBroadcast(
            this, AlarmReceiver.REQUEST_CODE_HEARTBEAT, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager.cancel(pendingIntent)
    }

    // ──────────────────────────────────────────────
    // Restart Alarm (Safety Net)
    // ──────────────────────────────────────────────

    private fun scheduleRestartAlarm() {
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(this, RestartReceiver::class.java).apply {
            action = RestartReceiver.ACTION_RESTART
        }
        val pendingIntent = PendingIntent.getBroadcast(
            this, RestartReceiver.REQUEST_CODE_RESTART, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Restart in 3 seconds after being killed
        alarmManager.set(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + 3000,
            pendingIntent
        )

        Log.i(TAG, "Restart alarm scheduled in 3 seconds")
    }

    private fun cancelRestartAlarm() {
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(this, RestartReceiver::class.java).apply {
            action = RestartReceiver.ACTION_RESTART
        }
        val pendingIntent = PendingIntent.getBroadcast(
            this, RestartReceiver.REQUEST_CODE_RESTART, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager.cancel(pendingIntent)
    }

    // ──────────────────────────────────────────────
    // Wake Lock
    // ──────────────────────────────────────────────

    private fun acquireWakeLock() {
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "NativeBackground::ServiceWakeLock"
        ).apply {
            // Acquire with timeout of 24 hours, auto-renews on service tick
            acquire(24 * 60 * 60 * 1000L)
        }
        Log.i(TAG, "WakeLock acquired")
    }

    private fun releaseWakeLock() {
        wakeLock?.let {
            if (it.isHeld) {
                it.release()
                Log.i(TAG, "WakeLock released")
            }
        }
        wakeLock = null
    }

    // ──────────────────────────────────────────────
    // Configuration
    // ──────────────────────────────────────────────

    private fun extractConfig(intent: Intent): ServiceConfig {
        return ServiceConfig(
            notificationTitle = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE)
                ?: "Background Service",
            notificationContent = intent.getStringExtra(EXTRA_NOTIFICATION_CONTENT)
                ?: "Service is running in background",
            heartbeatIntervalMinutes = intent.getIntExtra(EXTRA_HEARTBEAT_INTERVAL_MINUTES, 15),
            heartbeatTitle = intent.getStringExtra(EXTRA_HEARTBEAT_TITLE)
                ?: "Service Active",
            heartbeatContent = intent.getStringExtra(EXTRA_HEARTBEAT_CONTENT)
                ?: "Background service is still running",
            autoStartOnBoot = intent.getBooleanExtra(EXTRA_AUTO_START_ON_BOOT, true)
        )
    }
}
