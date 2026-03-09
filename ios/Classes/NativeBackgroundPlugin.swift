import Flutter
import UIKit
import UserNotifications

/// Flutter plugin entry point for native_background on iOS.
///
/// Bridges the Dart API to native iOS background service implementation.
/// Handles all method channel calls matching the Android counterpart.
///
/// Method Channel API:
/// - startService(config)     → Start the background service
/// - stopService()            → Stop the background service
/// - isServiceRunning()       → Check if service is active
/// - requestBatteryOptimization() → Show Low Power Mode info (iOS equivalent)
/// - isBatteryOptimized()     → Check Low Power Mode status
/// - openBatterySettings()    → Open iOS Settings
/// - getServiceLogs()         → Get service log entries
/// - getAllServiceLogs()       → Get all logs including rotated
/// - clearServiceLogs()       → Clear log file
/// - getDiagnostics()         → Get comprehensive diagnostics
public class NativeBackgroundPlugin: NSObject, FlutterPlugin {
    
    private let serviceManager = BackgroundServiceManager.shared
    private let logger = ServiceLogger.shared
    
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "native_background",
            binaryMessenger: registrar.messenger()
        )
        let instance = NativeBackgroundPlugin()
        registrar.addMethodCallDelegate(instance, channel: channel)
        registrar.addApplicationDelegate(instance)
        
        // Register background tasks during plugin registration
        BackgroundServiceManager.shared.registerBackgroundTasks()
    }
    
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
            
        case "startService":
            handleStartService(call: call, result: result)
            
        case "stopService":
            handleStopService(result: result)
            
        case "isServiceRunning":
            result(serviceManager.isRunning)
            
        case "requestBatteryOptimization":
            handleRequestBatteryOptimization(result: result)
            
        case "isBatteryOptimized":
            // On iOS, "battery optimized" means Low Power Mode is OFF
            result(!ProcessInfo.processInfo.isLowPowerModeEnabled)
            
        case "openBatterySettings":
            handleOpenBatterySettings(result: result)
            
        case "getServiceLogs":
            handleGetServiceLogs(call: call, result: result)
            
        case "getAllServiceLogs":
            result(logger.readAllLogs())
            
        case "clearServiceLogs":
            logger.clearLogs()
            result(true)
            
        case "getDiagnostics":
            result(serviceManager.getDiagnostics())
            
        case "getPlatformVersion":
            result("iOS " + UIDevice.current.systemVersion)
            
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    
    // MARK: - Handler Methods
    
    private func handleStartService(call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        let config = ServiceConfig.from(dictionary: args)
        
        serviceManager.startService(config: config)
        result(true)
    }
    
    private func handleStopService(result: @escaping FlutterResult) {
        serviceManager.stopService()
        result(true)
    }
    
    private func handleRequestBatteryOptimization(result: @escaping FlutterResult) {
        // iOS doesn't have battery optimization exemption like Android.
        // Instead, show an alert about Low Power Mode if enabled.
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            logger.warn("Low Power Mode is enabled — background tasks may be throttled")
        }
        
        // Open battery settings
        if let url = URL(string: UIApplication.openSettingsURLString) {
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:]) { success in
                    result(success)
                }
            }
        } else {
            result(false)
        }
    }
    
    private func handleOpenBatterySettings(result: @escaping FlutterResult) {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:]) { success in
                    result(success)
                }
            }
        } else {
            result(false)
        }
    }
    
    private func handleGetServiceLogs(call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        let lineCount = args["lineCount"] as? Int ?? 100
        result(logger.readLastLines(lineCount))
    }
}

// MARK: - App Lifecycle Delegate

extension NativeBackgroundPlugin {
    
    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [AnyHashable: Any]? = nil
    ) -> Bool {
        logger.log("App launched (didFinishLaunchingWithOptions)")
        
        // If service was running before termination, re-activate
        if serviceManager.isRunning {
            logger.log("Service was previously active — restarting background tasks")
            let config = serviceManager.loadConfig()
            serviceManager.startService(config: config)
        }
        
        return true
    }
    
    public func applicationDidEnterBackground(_ application: UIApplication) {
        serviceManager.applicationDidEnterBackground()
    }
    
    public func applicationWillEnterForeground(_ application: UIApplication) {
        serviceManager.applicationWillEnterForeground()
    }
    
    public func applicationWillTerminate(_ application: UIApplication) {
        serviceManager.applicationWillTerminate()
    }
}

// MARK: - Notification Handling

extension NativeBackgroundPlugin: UNUserNotificationCenterDelegate {
    
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notification even when app is in foreground
        if #available(iOS 14.0, *) {
            completionHandler([.banner, .sound, .badge])
        } else {
            completionHandler([.alert, .sound, .badge])
        }
    }
    
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == "STOP_SERVICE" {
            serviceManager.stopService()
            logger.log("Service stopped via notification action")
        }
        completionHandler()
    }
}
