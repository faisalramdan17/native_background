import Foundation
import os.log

/// File-based logger for the iOS background service.
///
/// Writes structured log entries to a file in the app's Documents directory.
/// Essential because console output is not available when the app is terminated.
///
/// Log format: [TIMESTAMP] [LEVEL] message
///
/// Features:
/// - Thread-safe via serial dispatch queue
/// - Log levels: INFO, WARN, ERROR
/// - Auto-rotates when file exceeds max size
/// - Persistent across app launches
@objc public class ServiceLogger: NSObject {
    
    // MARK: - Singleton
    
    @objc public static let shared = ServiceLogger()
    
    // MARK: - Constants
    
    private static let logFileName = "native_background_service.log"
    private static let rotatedLogFileName = "native_background_service.log.old"
    private static let maxLogSizeBytes = 1024 * 1024 // 1 MB
    
    // MARK: - Properties
    
    private let queue = DispatchQueue(label: "com.caritahub.nativeBackground.logger", qos: .utility)
    private let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        return fmt
    }()
    
    private var logFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(Self.logFileName)
    }
    
    private var rotatedLogFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(Self.rotatedLogFileName)
    }
    
    private override init() {
        super.init()
    }
    
    // MARK: - Public Logging API
    
    /// Log an INFO level message.
    @objc public func log(_ message: String) {
        writeLog(level: "INFO", message: message)
    }
    
    /// Log a WARN level message.
    @objc public func warn(_ message: String) {
        writeLog(level: "WARN", message: message)
    }
    
    /// Log an ERROR level message.
    @objc public func error(_ message: String) {
        writeLog(level: "ERROR", message: message)
    }
    
    /// Log an error with associated Error object.
    @objc public func error(_ message: String, error: Error) {
        writeLog(level: "ERROR", message: "\(message)\n  Error: \(error.localizedDescription)")
    }
    
    /// Log app termination details.
    func logAppTermination() {
        let info = ProcessInfo.processInfo
        var message = "═══ APP TERMINATION EVENT ═══\n"
        message += "  Time: \(dateFormatter.string(from: Date()))\n"
        message += "  System Uptime: \(String(format: "%.0f", info.systemUptime))s\n"
        message += "  Low Power Mode: \(info.isLowPowerModeEnabled)\n"
        message += "  Physical Memory: \(info.physicalMemory / (1024 * 1024)) MB\n"
        message += "  Thermal State: \(thermalStateString(info.thermalState))\n"
        message += "  Active Processors: \(info.activeProcessorCount)\n"
        message += "═══════════════════════════"
        writeLog(level: "WARN", message: message)
    }
    
    // MARK: - Read Logs
    
    /// Read the last N lines of logs.
    @objc public func readLastLines(_ lineCount: Int = 100) -> String {
        return queue.sync {
            do {
                guard FileManager.default.fileExists(atPath: logFileURL.path) else { return "" }
                let content = try String(contentsOf: logFileURL, encoding: .utf8)
                let lines = content.components(separatedBy: "\n")
                let start = max(0, lines.count - lineCount)
                return Array(lines[start...]).joined(separator: "\n")
            } catch {
                os_log("Failed to read logs: %{public}@", error.localizedDescription)
                return "Error reading logs: \(error.localizedDescription)"
            }
        }
    }
    
    /// Read ALL logs including rotated logs.
    @objc public func readAllLogs() -> String {
        return queue.sync {
            var result = ""
            
            // Read rotated log first
            if FileManager.default.fileExists(atPath: rotatedLogFileURL.path) {
                do {
                    result += "═══ OLDER LOGS ═══\n"
                    result += try String(contentsOf: rotatedLogFileURL, encoding: .utf8)
                    result += "\n═══ CURRENT LOGS ═══\n"
                } catch {
                    result += "Error reading rotated logs: \(error.localizedDescription)\n"
                }
            }
            
            // Read current log
            if FileManager.default.fileExists(atPath: logFileURL.path) {
                do {
                    result += try String(contentsOf: logFileURL, encoding: .utf8)
                } catch {
                    result += "Error reading logs: \(error.localizedDescription)"
                }
            }
            
            return result
        }
    }
    
    /// Clear all logs.
    @objc public func clearLogs() {
        queue.sync {
            try? FileManager.default.removeItem(at: logFileURL)
            try? FileManager.default.removeItem(at: rotatedLogFileURL)
        }
    }
    
    // MARK: - Internal
    
    private func writeLog(level: String, message: String) {
        queue.async { [weak self] in
            guard let self = self else { return }
            
            let timestamp = self.dateFormatter.string(from: Date())
            let entry = "[\(timestamp)] [\(level)] \(message)\n"
            
            // Rotate if needed
            self.rotateIfNeeded()
            
            // Append to file
            if FileManager.default.fileExists(atPath: self.logFileURL.path) {
                if let handle = try? FileHandle(forWritingTo: self.logFileURL) {
                    handle.seekToEndOfFile()
                    if let data = entry.data(using: .utf8) {
                        handle.write(data)
                    }
                    handle.closeFile()
                }
            } else {
                try? entry.write(to: self.logFileURL, atomically: true, encoding: .utf8)
            }
            
            // Also log to system console
            switch level {
            case "ERROR":
                os_log(.error, "%{public}@", message)
            case "WARN":
                os_log(.info, "%{public}@", message)
            default:
                os_log(.debug, "%{public}@", message)
            }
        }
    }
    
    private func rotateIfNeeded() {
        guard FileManager.default.fileExists(atPath: logFileURL.path) else { return }
        
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: logFileURL.path)
            let size = attrs[.size] as? Int ?? 0
            
            if size > Self.maxLogSizeBytes {
                // Delete old rotated file
                try? FileManager.default.removeItem(at: rotatedLogFileURL)
                // Rename current to rotated
                try FileManager.default.moveItem(at: logFileURL, to: rotatedLogFileURL)
                os_log(.info, "Log file rotated")
            }
        } catch {
            os_log(.error, "Failed to rotate log: %{public}@", error.localizedDescription)
        }
    }
    
    private func thermalStateString(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}
