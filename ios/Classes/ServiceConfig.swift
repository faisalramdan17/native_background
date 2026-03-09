import Foundation

/// Configuration for the iOS background service.
///
/// Mirrors the Android ServiceConfig for consistent cross-platform API.
@objc public class ServiceConfig: NSObject {
    
    @objc public let notificationTitle: String
    @objc public let notificationContent: String
    @objc public let heartbeatIntervalMinutes: Int
    @objc public let heartbeatTitle: String
    @objc public let heartbeatContent: String
    @objc public let autoStartOnBoot: Bool
    
    @objc public init(
        notificationTitle: String,
        notificationContent: String,
        heartbeatIntervalMinutes: Int,
        heartbeatTitle: String,
        heartbeatContent: String,
        autoStartOnBoot: Bool
    ) {
        self.notificationTitle = notificationTitle
        self.notificationContent = notificationContent
        self.heartbeatIntervalMinutes = heartbeatIntervalMinutes
        self.heartbeatTitle = heartbeatTitle
        self.heartbeatContent = heartbeatContent
        self.autoStartOnBoot = autoStartOnBoot
        super.init()
    }
    
    /// Default configuration.
    @objc public static let `default` = ServiceConfig(
        notificationTitle: "Background Service",
        notificationContent: "Service is running in background",
        heartbeatIntervalMinutes: 15,
        heartbeatTitle: "Service Active",
        heartbeatContent: "Background service is still running",
        autoStartOnBoot: true
    )
    
    /// Create from Flutter method call arguments.
    @objc public static func from(dictionary: [String: Any]) -> ServiceConfig {
        return ServiceConfig(
            notificationTitle: dictionary["notificationTitle"] as? String ?? "Background Service",
            notificationContent: dictionary["notificationContent"] as? String ?? "Service is running in background",
            heartbeatIntervalMinutes: dictionary["heartbeatIntervalMinutes"] as? Int ?? 15,
            heartbeatTitle: dictionary["heartbeatTitle"] as? String ?? "Service Active",
            heartbeatContent: dictionary["heartbeatContent"] as? String ?? "Background service is still running",
            autoStartOnBoot: dictionary["autoStartOnBoot"] as? Bool ?? true
        )
    }
}
