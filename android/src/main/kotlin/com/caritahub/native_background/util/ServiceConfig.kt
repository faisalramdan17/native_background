package com.caritahub.native_background.util

/**
 * Immutable configuration data class for the background service.
 *
 * All fields have sensible defaults so callers only need to override
 * what they care about.
 */
data class ServiceConfig(
    /** Title shown in the persistent foreground notification */
    val notificationTitle: String = "Background Service",

    /** Content text for the foreground notification */
    val notificationContent: String = "Service is running in background",

    /** Interval in minutes between heartbeat notifications (default: 15 min) */
    val heartbeatIntervalMinutes: Int = 15,

    /** Title for the periodic heartbeat notification */
    val heartbeatTitle: String = "Service Active",

    /** Content text for the heartbeat notification */
    val heartbeatContent: String = "Background service is still running",

    /** Whether to auto-restart the service after device reboot */
    val autoStartOnBoot: Boolean = true
) {
    /**
     * Converts this config to a Map for method channel serialization.
     */
    fun toMap(): Map<String, Any> = mapOf(
        "notificationTitle" to notificationTitle,
        "notificationContent" to notificationContent,
        "heartbeatIntervalMinutes" to heartbeatIntervalMinutes,
        "heartbeatTitle" to heartbeatTitle,
        "heartbeatContent" to heartbeatContent,
        "autoStartOnBoot" to autoStartOnBoot
    )

    companion object {
        /**
         * Creates a ServiceConfig from a method channel argument Map.
         */
        fun fromMap(map: Map<String, Any?>): ServiceConfig {
            return ServiceConfig(
                notificationTitle = map["notificationTitle"] as? String ?: "Background Service",
                notificationContent = map["notificationContent"] as? String
                    ?: "Service is running in background",
                heartbeatIntervalMinutes = (map["heartbeatIntervalMinutes"] as? Int) ?: 15,
                heartbeatTitle = map["heartbeatTitle"] as? String ?: "Service Active",
                heartbeatContent = map["heartbeatContent"] as? String
                    ?: "Background service is still running",
                autoStartOnBoot = map["autoStartOnBoot"] as? Boolean ?: true
            )
        }
    }
}
