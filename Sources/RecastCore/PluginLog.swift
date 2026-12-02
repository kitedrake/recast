import Foundation
import os

/// What Recast did with Audio Units, to explain a slow or failed conversion: the installed list read from macOS,
/// each plugin loaded for a file (in its own process or inside Recast, how long it took, its delay and tail),
/// failures, and plugin windows opened. Kept in memory for Window › Plugin Log and written to the system log
/// (subsystem `com.kitedrake.recast`, category `plugins`). Safe to use from any thread.
public final class PluginLog: @unchecked Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public enum Kind: String, Sendable { case info, warning, error }
        public let id: Int
        public let date: Date
        public let kind: Kind
        public let message: String

        /// One line for copying: `2026-12-02 14:03:07  error  song.wav: …`.
        public var line: String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return "\(formatter.string(from: date))  \(kind.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0))\(message)"
        }
    }

    public static let shared = PluginLog()
    /// Entries kept; older ones drop off.
    public static let limit = 500
    private static let system = Logger(subsystem: "com.kitedrake.recast", category: "plugins")

    private let lock = NSLock()
    private var stored: [Entry] = []
    private var nextID = 0
    private var onChange: (@Sendable () -> Void)?
    private let writesToSystemLog: Bool

    /// `systemLog: false` keeps it to memory (tests).
    public init(systemLog: Bool = true) {
        writesToSystemLog = systemLog
    }

    /// Called (on any thread) after every change.
    public func observe(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { onChange = handler }
    }

    public func add(_ kind: Entry.Kind, _ message: String) {
        let handler = lock.withLock { () -> (@Sendable () -> Void)? in
            stored.append(Entry(id: nextID, date: Date(), kind: kind, message: message))
            nextID += 1
            if stored.count > Self.limit { stored.removeFirst(stored.count - Self.limit) }
            return onChange
        }
        if writesToSystemLog {
            switch kind {
            case .info: Self.system.notice("\(message, privacy: .public)")
            case .warning: Self.system.warning("\(message, privacy: .public)")
            case .error: Self.system.error("\(message, privacy: .public)")
            }
        }
        handler?()
    }

    public var entries: [Entry] { lock.withLock { stored } }

    public func clear() {
        let handler = lock.withLock { () -> (@Sendable () -> Void)? in
            stored.removeAll()
            return onChange
        }
        handler?()
    }
}
