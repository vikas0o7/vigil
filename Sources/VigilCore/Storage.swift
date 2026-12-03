import Foundation

public enum VigilNotifications {
    public static let stateChanged = Notification.Name("com.agentvigil.stateChanged")
}

/// Atomic file storage for VigilConfig and RuntimeState, coordinated across processes with flock.
public final class VigilStorage: @unchecked Sendable {
    public let baseDirectory: URL
    public let configURL: URL
    public let stateURL: URL
    private let lockURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else if let envHome = ProcessInfo.processInfo.environment["AGENT_VIGIL_HOME"], !envHome.isEmpty {
            self.baseDirectory = URL(fileURLWithPath: envHome, isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseDirectory = appSupport.appendingPathComponent("AgentVigil", isDirectory: true)
        }

        self.configURL = self.baseDirectory.appendingPathComponent("config.json")
        self.stateURL = self.baseDirectory.appendingPathComponent("state.json")
        self.lockURL = self.baseDirectory.appendingPathComponent(".lock")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func loadConfig() -> VigilConfig {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? decoder.decode(VigilConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    public func saveConfig(_ config: VigilConfig) throws {
        try withFileLock {
            try ensureDirectoryExists()
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
        }
        postStateChangedNotification()
    }

    public func loadState() -> RuntimeState {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? decoder.decode(RuntimeState.self, from: data) else {
            return RuntimeState()
        }
        return decoded
    }

    @discardableResult
    public func mutateState<T>(_ body: (inout RuntimeState) throws -> T) throws -> T {
        var result: T!
        try withFileLock {
            try ensureDirectoryExists()
            var current = loadStateUnlocked()
            result = try body(&current)
            let data = try encoder.encode(current)
            try data.write(to: stateURL, options: .atomic)
        }
        postStateChangedNotification()
        return result
    }

    public func saveState(_ state: RuntimeState) throws {
        try withFileLock {
            try ensureDirectoryExists()
            let data = try encoder.encode(state)
            try data.write(to: stateURL, options: .atomic)
        }
        postStateChangedNotification()
    }

    public func postStateChangedNotification() {
        DistributedNotificationCenter.default().postNotificationName(
            VigilNotifications.stateChanged,
            object: baseDirectory.path,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func loadStateUnlocked() -> RuntimeState {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? decoder.decode(RuntimeState.self, from: data) else {
            return RuntimeState()
        }
        return decoded
    }

    private func withFileLock<T>(_ block: () throws -> T) throws -> T {
        try ensureDirectoryExists()
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        if fd < 0 {
            return try block()
        }
        defer { close(fd) }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN) }
        return try block()
    }
}
