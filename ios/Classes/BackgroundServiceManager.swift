import Foundation
import UIKit
import BackgroundTasks
import UserNotifications
import os.log

/// Central manager for iOS background service lifecycle.
///
/// iOS Background Execution Strategy (multi-layer):
///
/// Layer 1: BGAppRefreshTask — ~30s execution every ~15min (system-managed)
/// Layer 2: BGProcessingTask — up to several minutes for heavy work
/// Layer 3: beginBackgroundTask — extends runtime during app transitions
/// Layer 4: Silent push notifications — wake app from suspended state
/// Layer 5: Local notifications — periodic heartbeat to prove liveness
///
/// IMPORTANT: iOS does NOT allow truly persistent background services like Android.
/// The system decides when and how long background tasks run. This implementation
/// maximizes background execution within Apple's constraints.
///
/// Requirements:
/// - Info.plist: BGTaskSchedulerPermittedIdentifiers
/// - Capabilities: Background Modes → Background fetch, Background processing
@objc public class BackgroundServiceManager: NSObject {
    
    // MARK: - Singleton
    
    @objc public static let shared = BackgroundServiceManager()
    
    // MARK: - Constants
    
    private static let refreshTaskIdentifier = "com.caritahub.nativeBackground.refresh"
    private static let processingTaskIdentifier = "com.caritahub.nativeBackground.processing"
    private static let heartbeatCategoryIdentifier = "HEARTBEAT_NOTIFICATION"
    
    private static let prefsKey = "com.caritahub.nativeBackground"
    private static let isRunningKey = "isServiceRunning"
    private static let configKey = "serviceConfig"
    private static let startTimeKey = "serviceStartTime"
    private static let lastHeartbeatKey = "lastHeartbeatTime"
    private static let heartbeatCountKey = "heartbeatCount"
    
    // MARK: - Properties
    
    private let logger = ServiceLogger.shared
    private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
    private var heartbeatTimer: Timer?
    private var config: ServiceConfig = .default
    
    private let defaults = UserDefaults.standard
    
    /// Whether the background service is considered "running"
    @objc public var isRunning: Bool {
        get { defaults.bool(forKey: Self.prefsKey + "." + Self.isRunningKey) }
        set {
            defaults.set(newValue, forKey: Self.prefsKey + "." + Self.isRunningKey)
            defaults.synchronize()
        }
    }
    
    // MARK: - Init
    
    private override init() {
        super.init()
        logger.log("BackgroundServiceManager initialized")
    }
    
    // MARK: - Public API
    
    /// Register background task identifiers. MUST be called before app finishes launching.
    @objc public func registerBackgroundTasks() {
        if #available(iOS 13.0, *) {
            BGTaskScheduler.shared.register(
                forTaskWithIdentifier: Self.refreshTaskIdentifier,
                using: nil
            ) { [weak self] task in
                self?.handleAppRefresh(task: task as! BGAppRefreshTask)
            }
            
            BGTaskScheduler.shared.register(
                forTaskWithIdentifier: Self.processingTaskIdentifier,
                using: nil
            ) { [weak self] task in
                self?.handleProcessingTask(task: task as! BGProcessingTask)
            }
            
            logger.log("Background tasks registered")
        } else {
            logger.warn("BGTaskScheduler requires iOS 13+")
        }
    }
    
    /// Start the background service with configuration.
    @objc public func startService(config: ServiceConfig) {
        self.config = config
        saveConfig(config)
        isRunning = true
        
        defaults.set(Date().timeIntervalSince1970, forKey: Self.prefsKey + "." + Self.startTimeKey)
        defaults.synchronize()
        
        logger.log("═══ SERVICE STARTED ═══")
        logger.log("  Heartbeat interval: \(config.heartbeatIntervalMinutes) min")
        logger.log("  Notification title: \(config.notificationTitle)")
        
        // Request notification permissions
        requestNotificationPermission()
        
        // Schedule background tasks
        scheduleAppRefresh()
        scheduleProcessingTask()
        
        // Start heartbeat timer (while app is in foreground/background)
        startHeartbeatTimer()
        
        // Begin background task for extended execution during transition
        beginExtendedBackgroundTask()
        
        // Send initial heartbeat
        sendHeartbeatNotification()
        
        logger.log("Service start complete")
    }
    
    /// Stop the background service.
    @objc public func stopService() {
        logger.log("═══ SERVICE STOPPED ═══")
        
        isRunning = false
        
        // Cancel background tasks
        if #available(iOS 13.0, *) {
            BGTaskScheduler.shared.cancelAllTaskRequests()
        }
        
        // Stop heartbeat timer
        stopHeartbeatTimer()
        
        // End extended background task
        endExtendedBackgroundTask()
        
        // Remove pending notifications
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        
        // Reset counters
        defaults.removeObject(forKey: Self.prefsKey + "." + Self.heartbeatCountKey)
        defaults.synchronize()
        
        logger.log("Service stop complete")
    }
    
    /// Called when app enters background — maximizes background execution.
    @objc public func applicationDidEnterBackground() {
        guard isRunning else { return }
        
        logger.log("App entered background — extending execution")
        
        // IMPORTANT: Stop the foreground timer — BGTask will handle heartbeat in background.
        // Without this, both the timer (running in beginBackgroundTask window) AND
        // the BGTask can fire simultaneously → duplicate notifications.
        stopHeartbeatTimer()
        
        beginExtendedBackgroundTask()
        
        // Re-schedule background tasks
        scheduleAppRefresh()
        scheduleProcessingTask()
        
        // Schedule a single fallback notification in case BGTask is delayed.
        // This fires after 2x the heartbeat interval — only as a safety net.
        scheduleFallbackNotification()
    }
    
    /// Called when app enters foreground — refresh state.
    @objc public func applicationWillEnterForeground() {
        guard isRunning else { return }
        
        logger.log("App entered foreground")
        endExtendedBackgroundTask()
        
        // Cancel fallback notification (we're back in foreground, timer takes over)
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["heartbeat_fallback"])
        
        // Restart the foreground timer
        startHeartbeatTimer()
    }
    
    /// Called when app is about to terminate.
    @objc public func applicationWillTerminate() {
        guard isRunning else { return }
        
        logger.warn("═══ APP TERMINATING ═══")
        logger.logAppTermination()
        
        // Schedule background tasks to continue after termination
        scheduleAppRefresh()
        scheduleProcessingTask()
        
        // Schedule local notification to alert user
        if isRunning {
            scheduleTerminationNotification()
        }
    }
    
    // MARK: - Background Task Handlers
    
    @available(iOS 13.0, *)
    private func handleAppRefresh(task: BGAppRefreshTask) {
        logger.log("BGAppRefreshTask triggered")
        
        guard isRunning else {
            logger.log("Service not running, completing refresh task")
            task.setTaskCompleted(success: true)
            return
        }
        
        // Schedule next refresh immediately
        scheduleAppRefresh()
        
        // Create work item
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            
            self.logger.log("Executing background refresh work")
            self.sendHeartbeatNotification()
            
            task.setTaskCompleted(success: true)
        }
        
        // Handle expiration
        task.expirationHandler = { [weak self] in
            self?.logger.warn("BGAppRefreshTask expired")
            workItem.cancel()
            task.setTaskCompleted(success: false)
        }
        
        DispatchQueue.global(qos: .utility).async(execute: workItem)
    }
    
    @available(iOS 13.0, *)
    private func handleProcessingTask(task: BGProcessingTask) {
        logger.log("BGProcessingTask triggered")
        
        guard isRunning else {
            logger.log("Service not running, completing processing task")
            task.setTaskCompleted(success: true)
            return
        }
        
        // Schedule next processing task
        scheduleProcessingTask()
        
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            
            self.logger.log("Executing background processing work")
            self.sendHeartbeatNotification()
            
            // This is where heavy background work would go
            // (e.g., syncing data from wearables)
            
            task.setTaskCompleted(success: true)
        }
        
        task.expirationHandler = { [weak self] in
            self?.logger.warn("BGProcessingTask expired")
            workItem.cancel()
            task.setTaskCompleted(success: false)
        }
        
        DispatchQueue.global(qos: .utility).async(execute: workItem)
    }
    
    // MARK: - Background Task Scheduling
    
    private func scheduleAppRefresh() {
        guard #available(iOS 13.0, *) else { return }
        
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Double(config.heartbeatIntervalMinutes) * 60)
        
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.log("Scheduled BGAppRefreshTask in \(config.heartbeatIntervalMinutes) min")
        } catch {
            logger.error("Failed to schedule BGAppRefreshTask: \(error.localizedDescription)")
        }
    }
    
    private func scheduleProcessingTask() {
        guard #available(iOS 13.0, *) else { return }
        
        let request = BGProcessingTaskRequest(identifier: Self.processingTaskIdentifier)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: Double(config.heartbeatIntervalMinutes) * 60 * 2)
        
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.log("Scheduled BGProcessingTask")
        } catch {
            logger.error("Failed to schedule BGProcessingTask: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Extended Background Task
    
    private func beginExtendedBackgroundTask() {
        guard backgroundTaskIdentifier == .invalid else { return }
        
        backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask(
            withName: "NativeBackgroundService"
        ) { [weak self] in
            self?.logger.warn("Extended background task expired by system")
            self?.endExtendedBackgroundTask()
        }
        
        let remaining = UIApplication.shared.backgroundTimeRemaining
        logger.log("Extended background task started (remaining: \(String(format: "%.0f", remaining))s)")
    }
    
    private func endExtendedBackgroundTask() {
        guard backgroundTaskIdentifier != .invalid else { return }
        
        UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
        backgroundTaskIdentifier = .invalid
        logger.log("Extended background task ended")
    }
    
    // MARK: - Heartbeat Timer
    
    private func startHeartbeatTimer() {
        stopHeartbeatTimer()
        
        let interval = TimeInterval(config.heartbeatIntervalMinutes * 60)
        heartbeatTimer = Timer.scheduledTimer(
            withTimeInterval: interval,
            repeats: true
        ) { [weak self] _ in
            self?.sendHeartbeatNotification()
        }
        
        // Allow timer to fire even when scrolling
        if let timer = heartbeatTimer {
            RunLoop.current.add(timer, forMode: .common)
        }
        
        logger.log("Heartbeat timer started (interval: \(config.heartbeatIntervalMinutes) min)")
    }
    
    private func stopHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }
    
    // MARK: - Notifications
    
    private func requestNotificationPermission() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
            if granted {
                self?.logger.log("Notification permission granted")
            } else {
                self?.logger.warn("Notification permission denied: \(error?.localizedDescription ?? "unknown")")
            }
        }
        
        // Register heartbeat category with actions
        let stopAction = UNNotificationAction(
            identifier: "STOP_SERVICE",
            title: "Stop Service",
            options: .destructive
        )
        let category = UNNotificationCategory(
            identifier: Self.heartbeatCategoryIdentifier,
            actions: [stopAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }
    
    @objc public func sendHeartbeatNotification() {
        guard isRunning else { return }
        
        let count = defaults.integer(forKey: Self.prefsKey + "." + Self.heartbeatCountKey) + 1
        defaults.set(count, forKey: Self.prefsKey + "." + Self.heartbeatCountKey)
        defaults.set(Date().timeIntervalSince1970, forKey: Self.prefsKey + "." + Self.lastHeartbeatKey)
        defaults.synchronize()
        
        let content = UNMutableNotificationContent()
        content.title = config.heartbeatTitle
        
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let timeStr = formatter.string(from: Date())
        
        content.body = "\(config.heartbeatContent) (\(timeStr)) #\(count)"
        content.sound = .default
        content.categoryIdentifier = Self.heartbeatCategoryIdentifier
        content.badge = NSNumber(value: count)
        
        let request = UNNotificationRequest(
            identifier: "heartbeat_\(count)",
            content: content,
            trigger: nil // Deliver immediately
        )
        
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error = error {
                self?.logger.error("Failed to send heartbeat: \(error.localizedDescription)")
            } else {
                self?.logger.log("Heartbeat #\(count) sent at \(timeStr)")
            }
        }
    }
    
    private func scheduleTerminationNotification() {
        let content = UNMutableNotificationContent()
        content.title = "⚠️ Service Terminated"
        content.body = "Background service was terminated by the system. Open the app to restart."
        content.sound = .default
        content.categoryIdentifier = Self.heartbeatCategoryIdentifier
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "termination_alert",
            content: content,
            trigger: trigger
        )
        
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error = error {
                self?.logger.error("Failed to send termination notification: \(error.localizedDescription)")
            }
        }
    }
    
    /// Schedule a single fallback notification in case BGTask doesn't fire on time.
    /// This is cancelled if the app returns to foreground before it fires.
    private func scheduleFallbackNotification() {
        // Remove any existing fallback first to avoid stacking
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["heartbeat_fallback"])
        
        let count = defaults.integer(forKey: Self.prefsKey + "." + Self.heartbeatCountKey) + 1
        
        let content = UNMutableNotificationContent()
        content.title = config.heartbeatTitle
        content.body = "\(config.heartbeatContent) (fallback)"
        content.sound = .default
        content.categoryIdentifier = Self.heartbeatCategoryIdentifier
        content.badge = NSNumber(value: count)
        
        // Fire after 2x interval as a safety net
        let delay = TimeInterval(config.heartbeatIntervalMinutes * 60 * 2)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        let request = UNNotificationRequest(
            identifier: "heartbeat_fallback",
            content: content,
            trigger: trigger
        )
        
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error = error {
                self?.logger.error("Failed to schedule fallback notification: \(error.localizedDescription)")
            } else {
                self?.logger.log("Fallback notification scheduled (fires in \(Int(delay / 60)) min if BGTask doesn't fire)")
            }
        }
    }
    
    // MARK: - Configuration Persistence
    
    private func saveConfig(_ config: ServiceConfig) {
        let data: [String: Any] = [
            "notificationTitle": config.notificationTitle,
            "notificationContent": config.notificationContent,
            "heartbeatIntervalMinutes": config.heartbeatIntervalMinutes,
            "heartbeatTitle": config.heartbeatTitle,
            "heartbeatContent": config.heartbeatContent,
            "autoStartOnBoot": config.autoStartOnBoot,
        ]
        defaults.set(data, forKey: Self.prefsKey + "." + Self.configKey)
        defaults.synchronize()
    }
    
    func loadConfig() -> ServiceConfig {
        guard let data = defaults.dictionary(forKey: Self.prefsKey + "." + Self.configKey) else {
            return .default
        }
        return ServiceConfig.from(dictionary: data)
    }
    
    // MARK: - Diagnostics
    
    func getDiagnostics() -> [String: Any] {
        let startTime = defaults.double(forKey: Self.prefsKey + "." + Self.startTimeKey)
        let lastHeartbeat = defaults.double(forKey: Self.prefsKey + "." + Self.lastHeartbeatKey)
        let heartbeatCount = defaults.integer(forKey: Self.prefsKey + "." + Self.heartbeatCountKey)
        
        var uptime: String = "N/A"
        if startTime > 0 {
            let elapsed = Date().timeIntervalSince1970 - startTime
            let hours = Int(elapsed) / 3600
            let minutes = (Int(elapsed) % 3600) / 60
            uptime = "\(hours)h \(minutes)m"
        }
        
        var lastHeartbeatStr: String = "Never"
        if lastHeartbeat > 0 {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            lastHeartbeatStr = formatter.string(from: Date(timeIntervalSince1970: lastHeartbeat))
        }
        
        let backgroundRemaining = UIApplication.shared.backgroundTimeRemaining
        let backgroundRemainingStr: String
        if backgroundRemaining == .greatestFiniteMagnitude {
            backgroundRemainingStr = "Unlimited (foreground)"
        } else {
            backgroundRemainingStr = String(format: "%.0fs", backgroundRemaining)
        }
        
        return [
            "isRunning": isRunning,
            "platform": "iOS",
            "systemVersion": UIDevice.current.systemVersion,
            "deviceModel": UIDevice.current.model,
            "uptime": uptime,
            "heartbeatCount": heartbeatCount,
            "lastHeartbeat": lastHeartbeatStr,
            "backgroundTimeRemaining": backgroundRemainingStr,
            "heartbeatIntervalMinutes": config.heartbeatIntervalMinutes,
            "batteryState": getBatteryStateString(),
            "batteryLevel": String(format: "%.0f%%", UIDevice.current.batteryLevel * 100),
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
        ]
    }
    
    private func getBatteryStateString() -> String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        switch UIDevice.current.batteryState {
        case .unknown: return "Unknown"
        case .unplugged: return "Unplugged"
        case .charging: return "Charging"
        case .full: return "Full"
        @unknown default: return "Unknown"
        }
    }
}
