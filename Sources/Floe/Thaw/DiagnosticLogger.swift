//
//  DiagnosticLogger.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//  Floe changes © 2026 René Jiménez, under the same license.

import Foundation
import OSLog

/// Writes diagnostic log messages to a file on disk when enabled, so users
/// can capture detailed logs for troubleshooting without a debug build.
///
/// Log files are written to ~/Library/Logs/Floe/.
final nonisolated class DiagnosticLogger: Sendable {
    static let shared = DiagnosticLogger()

    /// Whether diagnostic logging to file is currently enabled.
    /// Thread-safe via OSAllocatedUnfairLock.
    private let isEnabledLock = OSAllocatedUnfairLock(initialState: false)

    var isEnabled: Bool {
        get { isEnabledLock.withLock { $0 } }
        set {
            let oldValue = isEnabledLock.withLock { current -> Bool in
                let old = current
                current = newValue
                return old
            }
            if newValue, !oldValue {
                openLogFile()
            } else if !newValue, oldValue {
                closeLogFile()
            }
        }
    }

    /// The directory where log files are stored.
    var logDirectory: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("Floe", isDirectory: true)
    }

    /// Returns the most recent log file in the log directory, if any.
    var latestLogFile: URL? {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: logDirectory,
            includingPropertiesForKeys: [.creationDateKey],
            options: .skipsHiddenFiles
        ) else {
            return nil
        }
        return contents
            .filter { $0.pathExtension == "log" }
            .sorted { a, b in
                let dateA = (try? a.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                let dateB = (try? b.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                return dateA > dateB
            }
            .first
    }

    /// The current log file URL, if logging is active.
    private let currentLogFileLock = OSAllocatedUnfairLock<URL?>(initialState: nil)

    var currentLogFile: URL? {
        currentLogFileLock.withLock { $0 }
    }

    /// The file handle for writing.
    private let fileHandleLock = OSAllocatedUnfairLock<FileHandle?>(initialState: nil)

    /// Internal logger for DiagnosticLogger's own messages.
    private let osLog = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "org.thaw.floe",
        category: "DiagnosticLogger"
    )

    /// Timestamp in each log line: yyyy-MM-dd HH:mm:ss.SSS, local time.
    ///
    /// A format style is Sendable, so unlike DateFormatter it can be shared
    /// by every thread that logs without a lock.
    private static let timestampStyle = Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits).\(secondFraction: .fractional(3))",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: .current,
        calendar: Calendar(identifier: .gregorian)
    )

    /// Timestamp in log file names: yyyy-MM-dd_HH-mm-ss, local time.
    private static let fileNameStyle = Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)_\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: .current,
        calendar: Calendar(identifier: .gregorian)
    )

    /// Serial queue for file I/O.
    let writeQueue = DispatchQueue(
        label: "org.thaw.floe.DiagnosticLogger.writeQueue",
        qos: .utility
    )

    private init() {
        // Intentionally empty: DiagnosticLogger is a singleton, and log file setup is deferred until logging is enabled.
    }

    // MARK: - File Management

    /// Enables diagnostic logging using a log file URL chosen by another
    /// process. A helper process of the app calls this with the main
    /// app's log path so both append to one file; minting a name from each
    /// wall clock can straddle a second and produce two files. Safe to call
    /// repeatedly; the existing handle is closed first.
    func attachToFile(at fileURL: URL) {
        let wasEnabled = isEnabledLock.withLock { current -> Bool in
            let was = current
            current = true
            return was
        }
        if wasEnabled {
            closeLogFile()
        }
        openLogFile(at: fileURL)
    }

    /// Creates the log directory if needed and opens a freshly minted
    /// log file. Called by the main app when diagnostic logging is
    /// turned on; the chosen URL is then shared with the XPC service
    /// via attachToFile(at:).
    private func openLogFile() {
        let dir = logDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            osLog.error("Failed to create log directory at \(dir.path): \(error)")
            isEnabledLock.withLock { $0 = false }
            return
        }

        let fileName = "floe_\(Self.fileNameStyle.format(Date())).log"
        openLogFile(at: dir.appendingPathComponent(fileName))
    }

    /// Opens the given file with O_APPEND and writes the per-process
    /// header. Shared by the main app's fresh-mint path and the XPC
    /// service's attach path so both processes use identical open and
    /// header logic.
    private func openLogFile(at fileURL: URL) {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            osLog.error("Failed to create log directory at \(dir.path): \(error)")
            isEnabledLock.withLock { $0 = false }
            return
        }

        // POSIX open(2) with O_APPEND so the main app and the XPC service can
        // share the file: FileHandle(forWritingTo:) would truncate it and
        // per-fd offsets would race. O_APPEND makes each write land at
        // end-of-file atomically between processes; FileHandle does not
        // expose these flags.
        let fd = open(fileURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else {
            osLog.error("Failed to open log file at \(fileURL.path): errno \(errno)")
            isEnabledLock.withLock { $0 = false }
            return
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        fileHandleLock.withLock { $0 = handle }
        currentLogFileLock.withLock { $0 = fileURL }

        // Each process writes its own header into the shared file. The
        // Process line distinguishes them; the per-line timestamps keep
        // chronological order.
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let header = """
        ========================================
        Floe Diagnostic Log
        Started: \(Self.timestampStyle.format(Date()))
        Process: \(ProcessInfo.processInfo.processName)
        Version: \(version) (\(build))
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        ========================================\n\n
        """
        if let data = header.data(using: .utf8), !Self.append(data, to: handle) {
            stopAfterFailedWrite(handle)
            return
        }

        osLog.info("Diagnostic logging started: \(fileURL.path, privacy: .public)")

        cleanupOldLogFiles(in: dir, keepCount: 5)
    }

    private func closeLogFile() {
        fileHandleLock.withLock { handle in
            if let handle {
                let ts = Self.timestampStyle.format(Date())
                let footer = "\n\(ts) [DiagnosticLogger] Diagnostic logging stopped\n"
                if let data = footer.data(using: .utf8) {
                    _ = Self.append(data, to: handle)
                }
                try? handle.close()
            }
            handle = nil
        }
        currentLogFileLock.withLock { $0 = nil }
        osLog.info("Diagnostic logging stopped")
    }

    /// False when the disk refused the write. FileHandle.write(_:) raises an Objective-C exception on a full or
    /// failing disk instead, which Swift can't catch, so Floe would quit.
    static func append(_ data: Data, to handle: FileHandle) -> Bool {
        (try? handle.write(contentsOf: data)) != nil
    }

    /// Lets the file go and leaves logging off until the user turns it on again. It takes fileHandleLock, so call it
    /// outside that lock. A file opened since the write failed, when logging was turned off and on, stays on: the
    /// check and the switch happen under one lock, so a new file cannot come in between.
    private func stopAfterFailedWrite(_ failed: FileHandle) {
        let isCurrent = fileHandleLock.withLock { handle in
            guard handle === failed else { return false }
            handle = nil
            currentLogFileLock.withLock { $0 = nil }
            isEnabledLock.withLock { $0 = false }
            return true
        }
        guard isCurrent else { return }
        try? failed.close()
        osLog.error("Diagnostic logging stopped: the log file could not be written")
    }

    private func cleanupOldLogFiles(in directory: URL, keepCount: Int) {
        writeQueue.async { [weak self] in
            guard let self else { return }
            do {
                let files = try FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: [.creationDateKey],
                    options: .skipsHiddenFiles
                )
                let logFiles = files
                    .filter { $0.pathExtension == "log" }
                    .sorted { a, b in
                        let dateA = (try? a.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                        let dateB = (try? b.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                        return dateA > dateB
                    }

                if logFiles.count > keepCount {
                    for file in logFiles.dropFirst(keepCount) {
                        try FileManager.default.removeItem(at: file)
                        osLog.debug("Removed old log file: \(file.lastPathComponent, privacy: .public)")
                    }
                }
            } catch {
                osLog.warning("Failed to clean up old log files: \(error)")
            }
        }
    }

    // MARK: - Logging

    /// Log levels matching OSLog conventions.
    enum Level: String {
        case debug = "DEBUG"
        case info = "INFO"
        case notice = "NOTICE"
        case warning = "WARNING"
        case error = "ERROR"
    }

    /// Writes a log message to the diagnostic log file.
    ///
    /// This is a no-op when diagnostic logging is disabled.
    ///
    /// - Parameters:
    ///   - level: The severity level.
    ///   - category: The logger category (e.g. "Catalog").
    ///   - message: The log message.
    func log(level: Level, category: String, message: String) {
        guard isEnabled else { return }

        let timestamp = Self.timestampStyle.format(Date())
        let line = "\(timestamp) [\(level.rawValue)] [\(category)] \(Self.oneLine(message))\n"

        guard let data = line.data(using: .utf8) else { return }

        writeQueue.async { [weak self] in
            guard let self else { return }
            let failed = fileHandleLock.withLock { handle -> FileHandle? in
                guard let handle, !Self.append(data, to: handle) else { return nil }
                return handle
            }
            if let failed {
                stopAfterFailedWrite(failed)
            }
        }
    }

    /// A message on one line, so text from elsewhere cannot start a record of its own or rewrite one in a terminal.
    /// Breaks are written as `\n`, `\r` and `\t`, every other control character, Unicode's line and paragraph
    /// separators and the marks that reverse text direction as `\u{…}`, and a backslash is doubled so a message cannot
    /// spell out an escape of its own.
    static func oneLine(_ message: String) -> String {
        var line = ""
        line.reserveCapacity(message.utf8.count)
        for scalar in message.unicodeScalars {
            switch scalar {
            case "\\": line += "\\\\"
            case "\n": line += "\\n"
            case "\r": line += "\\r"
            case "\t": line += "\\t"
            case _ where scalar.properties.generalCategory == .control || "\u{2028}\u{2029}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}".unicodeScalars.contains(scalar):
                line += "\\u{\(String(scalar.value, radix: 16))}"
            default: line.unicodeScalars.append(scalar)
            }
        }
        return line
    }
}

// MARK: - DiagLog

/// A lightweight diagnostic-aware logger that wraps os.Logger and
/// additionally writes to the diagnostic log file when enabled. Create one
/// per component, for example DiagLog(category: "Catalog") then
/// log.debug("something happened").
///
/// Every level gates on its listeners before evaluating the message: the
/// autoclosure stays un-evaluated unless the diagnostic file is open or
/// os_log will actually persist that level. Debug and info are not persisted
/// in a normal session, so debug call sites inside per-item loops cost one
/// flag check and build no string.
nonisolated struct DiagLog: Sendable {
    /// Asked whether a level is kept. Logger's own isEnabled(type:) is missing before macOS 26.4, and an app
    /// that calls it does not start there.
    private let osLog: OSLog
    private let osLogger: Logger
    private let category: String

    init(category: String) {
        self.osLog = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "org.thaw.floe", category: category)
        self.osLogger = Logger(osLog)
        self.category = category
    }

    func debug(_ message: @autoclosure () -> String) {
        guard DiagnosticLogger.shared.isEnabled || osLog.isEnabled(type: .debug) else { return }
        let msg = message()
        osLogger.debug("\(msg, privacy: .public)")
        DiagnosticLogger.shared.log(level: .debug, category: category, message: msg)
    }

    func info(_ message: @autoclosure () -> String) {
        guard DiagnosticLogger.shared.isEnabled || osLog.isEnabled(type: .info) else { return }
        let msg = message()
        osLogger.info("\(msg, privacy: .public)")
        DiagnosticLogger.shared.log(level: .info, category: category, message: msg)
    }

    func notice(_ message: @autoclosure () -> String) {
        // OSLogType has no notice level; .default is the nearest gate and is
        // always persisted, so the file flag is the meaningful one here.
        guard DiagnosticLogger.shared.isEnabled || osLog.isEnabled(type: .default) else { return }
        let msg = message()
        osLogger.notice("\(msg, privacy: .public)")
        DiagnosticLogger.shared.log(level: .notice, category: category, message: msg)
    }

    func warning(_ message: @autoclosure () -> String) {
        // OSLogType has no warning level; os.Logger's warning maps onto the
        // error level.
        guard DiagnosticLogger.shared.isEnabled || osLog.isEnabled(type: .error) else { return }
        let msg = message()
        osLogger.warning("\(msg, privacy: .public)")
        DiagnosticLogger.shared.log(level: .warning, category: category, message: msg)
    }

    func error(_ message: @autoclosure () -> String) {
        guard DiagnosticLogger.shared.isEnabled || osLog.isEnabled(type: .error) else { return }
        let msg = message()
        osLogger.error("\(msg, privacy: .public)")
        DiagnosticLogger.shared.log(level: .error, category: category, message: msg)
    }
}
