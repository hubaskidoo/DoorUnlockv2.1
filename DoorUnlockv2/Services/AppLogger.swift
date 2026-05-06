import Foundation

// MARK: - Log Level

enum LogLevel: String {
    case info  = "INFO"
    case warn  = "WARN"
    case error = "ERROR"
}

// MARK: - Log Entry

struct LogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let level: LogLevel
    let message: String

    // Formatted exactly as it appears in the log file
    var formatted: String {
        "\(Self.formatter.string(from: timestamp)) [\(level.rawValue)] \(message)"
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()
}

// MARK: - AppLogger

/// Simple file-backed logger. Thread-safe. Singleton.
///
/// Log file lives in the app's Documents directory so it persists across
/// launches and can be retrieved via Xcode's "Download Container" or
/// Files app (if UIFileSharingEnabled is set in Info.plist).
///
/// Future: transmit log via proxy — call AppLogger.shared.currentLogText()
/// and POST it. No changes to this class needed.

final class AppLogger: ObservableObject {

    static let shared = AppLogger()

    // Published so the log viewer updates live
    @Published private(set) var entries: [LogEntry] = []

    private let fileURL: URL
    private let queue = DispatchQueue(label: "com.company.doorunlock.logger", qos: .utility)
    private var fileHandle: FileHandle?

    private static let maxEntries = 500   // in-memory cap
    private static let maxFileBytes: Int = 1_000_000   // 1 MB; rotate at this size

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = docs.appendingPathComponent("doorunlock.log")
        openFile()
        loadRecentEntries()
        info("─── App launched ───")
    }

    // MARK: - Public logging API

    func info(_ message: String)  { log(message, level: .info) }
    func warn(_ message: String)  { log(message, level: .warn) }
    func error(_ message: String) { log(message, level: .error) }

    // MARK: - Full log text (for future transmission)

    func currentLogText() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    func clearLog() {
        queue.async { [weak self] in
            guard let self else { return }
            self.fileHandle?.truncateFile(atOffset: 0)
            self.fileHandle?.seek(toFileOffset: 0)
            DispatchQueue.main.async {
                self.entries.removeAll()
            }
            self.info("─── Log cleared ───")
        }
    }

    // MARK: - Private

    private func log(_ message: String, level: LogLevel) {
        let entry = LogEntry(timestamp: Date(), level: level, message: message)
        let line  = entry.formatted + "\n"

        queue.async { [weak self] in
            guard let self else { return }

            // Write to file
            if let data = line.data(using: .utf8) {
                self.fileHandle?.write(data)
            }

            // Rotate if needed
            if let size = try? self.fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               size > AppLogger.maxFileBytes {
                self.rotate()
            }

            // Update published entries on main thread
            DispatchQueue.main.async {
                self.entries.append(entry)
                if self.entries.count > AppLogger.maxEntries {
                    self.entries.removeFirst(self.entries.count - AppLogger.maxEntries)
                }
            }
        }
    }

    private func openFile() {
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: fileURL)
        fileHandle?.seekToEndOfFile()
    }

    private func rotate() {
        fileHandle?.closeFile()
        let backup = fileURL.deletingPathExtension().appendingPathExtension("1.log")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        openFile()
        info("─── Log rotated ───")
    }

    /// Load the last N lines from the file into memory on launch
    private func loadRecentEntries() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let lines = text.components(separatedBy: "\n")
            .filter { !$0.isEmpty }
            .suffix(AppLogger.maxEntries)

        let loaded: [LogEntry] = lines.compactMap { line in
            // Parse: "2025-01-01 12:00:00.000 [INFO] message"
            guard line.count > 28,
                  let levelStart = line.firstIndex(of: "["),
                  let levelEnd   = line.firstIndex(of: "]")
            else { return nil }

            let levelStr = String(line[line.index(after: levelStart)..<levelEnd])
            let level    = LogLevel(rawValue: levelStr) ?? .info
            let msgStart = line.index(after: levelEnd)
            let message  = String(line[msgStart...]).trimmingCharacters(in: .whitespaces)

            return LogEntry(timestamp: Date(), level: level, message: message)
        }

        DispatchQueue.main.async {
            self.entries = loaded
        }
    }
}
