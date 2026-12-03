import Foundation

public enum AppAppearance: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public struct VigilConfig: Codable, Equatable, Sendable {
    public var batteryThresholdPct: Int
    public var batteryOnlyWhenUnplugged: Bool
    public var fiveHourQuotaThresholdPct: Int
    public var weeklyQuotaThresholdPct: Int
    public var keepDisplayAwake: Bool
    public var autoSleepOnPause: Bool
    public var sleepCountdownSeconds: Int
    public var maxGraceInvocations: Int
    public var autoInjectCheckpointOnResume: Bool
    public var quotaProbeCommand: String
    public var appearance: AppAppearance
    public var heartbeatTTLSeconds: Int

    public init(
        batteryThresholdPct: Int = 15,
        batteryOnlyWhenUnplugged: Bool = true,
        fiveHourQuotaThresholdPct: Int = 15,
        weeklyQuotaThresholdPct: Int = 25,
        keepDisplayAwake: Bool = true,
        autoSleepOnPause: Bool = true,
        sleepCountdownSeconds: Int = 15,
        maxGraceInvocations: Int = 3,
        autoInjectCheckpointOnResume: Bool = true,
        quotaProbeCommand: String = "",
        appearance: AppAppearance = .system,
        heartbeatTTLSeconds: Int = 600
    ) {
        self.batteryThresholdPct = batteryThresholdPct
        self.batteryOnlyWhenUnplugged = batteryOnlyWhenUnplugged
        self.fiveHourQuotaThresholdPct = fiveHourQuotaThresholdPct
        self.weeklyQuotaThresholdPct = weeklyQuotaThresholdPct
        self.keepDisplayAwake = keepDisplayAwake
        self.autoSleepOnPause = autoSleepOnPause
        self.sleepCountdownSeconds = sleepCountdownSeconds
        self.maxGraceInvocations = maxGraceInvocations
        self.autoInjectCheckpointOnResume = autoInjectCheckpointOnResume
        self.quotaProbeCommand = quotaProbeCommand
        self.appearance = appearance
        self.heartbeatTTLSeconds = heartbeatTTLSeconds
    }

    public static let `default` = VigilConfig()
}

public enum QuotaSource: String, Codable, Equatable, Sendable {
    case autoErrorDetect
    case synced
    case probe
    case exhausted
}

public struct QuotaState: Codable, Equatable, Sendable {
    public var fiveHourRemainingPct: Double?
    public var fiveHourResetAt: Date?
    public var fiveHourSource: QuotaSource
    public var weeklyRemainingPct: Double?
    public var weeklyResetAt: Date?
    public var weeklySource: QuotaSource
    public var lastUpdatedAt: Date?
    public var lastErrorMessage: String?

    public init(
        fiveHourRemainingPct: Double? = nil,
        fiveHourResetAt: Date? = nil,
        fiveHourSource: QuotaSource = .autoErrorDetect,
        weeklyRemainingPct: Double? = nil,
        weeklyResetAt: Date? = nil,
        weeklySource: QuotaSource = .autoErrorDetect,
        lastUpdatedAt: Date? = nil,
        lastErrorMessage: String? = nil
    ) {
        self.fiveHourRemainingPct = fiveHourRemainingPct
        self.fiveHourResetAt = fiveHourResetAt
        self.fiveHourSource = fiveHourSource
        self.weeklyRemainingPct = weeklyRemainingPct
        self.weeklyResetAt = weeklyResetAt
        self.weeklySource = weeklySource
        self.lastUpdatedAt = lastUpdatedAt
        self.lastErrorMessage = lastErrorMessage
    }
}

public struct AgentSession: Codable, Equatable, Sendable {
    public var conversationId: String
    public var cwd: String
    public var modelName: String
    public var startedAt: Date
    public var lastHeartbeat: Date
    public var invocationCount: Int
    public var checkpointRequestedAt: Date?
    public var graceInvocationsRemaining: Int
    public var pauseReason: String?
    public var transcriptPath: String?

    public init(
        conversationId: String,
        cwd: String,
        modelName: String,
        startedAt: Date,
        lastHeartbeat: Date,
        invocationCount: Int = 0,
        checkpointRequestedAt: Date? = nil,
        graceInvocationsRemaining: Int = 3,
        pauseReason: String? = nil,
        transcriptPath: String? = nil
    ) {
        self.conversationId = conversationId
        self.cwd = cwd
        self.modelName = modelName
        self.startedAt = startedAt
        self.lastHeartbeat = lastHeartbeat
        self.invocationCount = invocationCount
        self.checkpointRequestedAt = checkpointRequestedAt
        self.graceInvocationsRemaining = graceInvocationsRemaining
        self.pauseReason = pauseReason
        self.transcriptPath = transcriptPath
    }
}

public struct PendingSleep: Codable, Equatable, Sendable {
    public var reason: String
    public var requestedAt: Date
    public var scheduledFor: Date

    public init(reason: String, requestedAt: Date, scheduledFor: Date) {
        self.reason = reason
        self.requestedAt = requestedAt
        self.scheduledFor = scheduledFor
    }
}

public enum CheckpointMode: String, Codable, Equatable, Sendable {
    case agentGenerated
    case fallback
}

public struct CheckpointSummary: Codable, Equatable, Sendable {
    public var path: String
    public var workspaceName: String
    public var createdAt: Date
    public var reason: String
    public var mode: CheckpointMode

    public init(path: String, workspaceName: String, createdAt: Date, reason: String, mode: CheckpointMode) {
        self.path = path
        self.workspaceName = workspaceName
        self.createdAt = createdAt
        self.reason = reason
        self.mode = mode
    }
}

public struct RuntimeState: Codable, Equatable, Sendable {
    public var activeSessions: [String: AgentSession]
    public var quota: QuotaState
    public var manualPauseRequested: Bool
    public var manualPauseSleepAfter: Bool
    public var manualPauseReason: String?
    public var pendingSleep: PendingSleep?
    public var lastCheckpoint: CheckpointSummary?

    public init(
        activeSessions: [String: AgentSession] = [:],
        quota: QuotaState = QuotaState(),
        manualPauseRequested: Bool = false,
        manualPauseSleepAfter: Bool = false,
        manualPauseReason: String? = nil,
        pendingSleep: PendingSleep? = nil,
        lastCheckpoint: CheckpointSummary? = nil
    ) {
        self.activeSessions = activeSessions
        self.quota = quota
        self.manualPauseRequested = manualPauseRequested
        self.manualPauseSleepAfter = manualPauseSleepAfter
        self.manualPauseReason = manualPauseReason
        self.pendingSleep = pendingSleep
        self.lastCheckpoint = lastCheckpoint
    }

    /// Prunes sessions whose last heartbeat is older than `ttlSeconds`.
    public mutating func pruneStaleSessions(ttlSeconds: Int, now: Date) -> Bool {
        let cutoff = now.addingTimeInterval(-Double(ttlSeconds))
        let staleKeys = activeSessions.filter { $0.value.lastHeartbeat < cutoff }.map(\.key)
        guard !staleKeys.isEmpty else { return false }
        for key in staleKeys {
            activeSessions.removeValue(forKey: key)
        }
        return true
    }
}

public struct BatteryStatus: Codable, Equatable, Sendable {
    public var percentage: Int
    public var isCharging: Bool
    public var isPluggedIn: Bool
    public var sourceDescription: String
    public var isAvailable: Bool

    public init(
        percentage: Int,
        isCharging: Bool,
        isPluggedIn: Bool,
        sourceDescription: String,
        isAvailable: Bool = true
    ) {
        self.percentage = percentage
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.sourceDescription = sourceDescription
        self.isAvailable = isAvailable
    }

    public static let unavailable = BatteryStatus(
        percentage: 100,
        isCharging: false,
        isPluggedIn: true,
        sourceDescription: "AC Power",
        isAvailable: false
    )
}

public enum PauseReason: Equatable, Sendable {
    case batteryLow(percentage: Int, threshold: Int)
    case batteryCritical(percentage: Int)
    case fiveHourQuotaLow(remainingPct: Double?, threshold: Int)
    case weeklyQuotaLow(remainingPct: Double?, threshold: Int)
    case manualPause(note: String?)

    public var displayText: String {
        switch self {
        case let .batteryLow(pct, threshold):
            return "Battery at \(pct)% (<= \(threshold)%)"
        case let .batteryCritical(pct):
            return "Critical battery at \(pct)%"
        case let .fiveHourQuotaLow(pct, threshold):
            if let pct {
                return "5h quota at \(Int(pct.rounded()))% (< \(threshold)%)"
            }
            return "5h quota exhausted"
        case let .weeklyQuotaLow(pct, threshold):
            if let pct {
                return "Weekly quota at \(Int(pct.rounded()))% (< \(threshold)%)"
            }
            return "Weekly quota exhausted"
        case let .manualPause(note):
            if let note, !note.isEmpty {
                return "Paused: \(note)"
            }
            return "Manual pause requested"
        }
    }

    public var isCriticalBattery: Bool {
        if case .batteryCritical = self { return true }
        return false
    }
}

// MARK: - Antigravity Hook JSON Contracts

public struct HookInput: Codable, Sendable {
    public var conversationId: String?
    public var workspacePaths: [String]?
    public var transcriptPath: String?
    public var artifactDirectoryPath: String?
    public var modelName: String?
    public var lastUserInput: String?
    public var hookEventName: String?
    public var cwd: String?
    public var invocationNum: Int?
    public var initialNumSteps: Int?
    public var executionNum: Int?
    public var terminationReason: String?
    public var error: String?
    public var fullyIdle: Bool?
    public var continuationActive: Bool?
    public var stepIdx: Int?

    public init(
        conversationId: String? = nil,
        workspacePaths: [String]? = nil,
        transcriptPath: String? = nil,
        artifactDirectoryPath: String? = nil,
        modelName: String? = nil,
        lastUserInput: String? = nil,
        hookEventName: String? = nil,
        cwd: String? = nil,
        invocationNum: Int? = nil,
        initialNumSteps: Int? = nil,
        executionNum: Int? = nil,
        terminationReason: String? = nil,
        error: String? = nil,
        fullyIdle: Bool? = nil,
        continuationActive: Bool? = nil,
        stepIdx: Int? = nil
    ) {
        self.conversationId = conversationId
        self.workspacePaths = workspacePaths
        self.transcriptPath = transcriptPath
        self.artifactDirectoryPath = artifactDirectoryPath
        self.modelName = modelName
        self.lastUserInput = lastUserInput
        self.hookEventName = hookEventName
        self.cwd = cwd
        self.invocationNum = invocationNum
        self.initialNumSteps = initialNumSteps
        self.executionNum = executionNum
        self.terminationReason = terminationReason
        self.error = error
        self.fullyIdle = fullyIdle
        self.continuationActive = continuationActive
        self.stepIdx = stepIdx
    }

    public var resolvedWorkspaceURL: URL? {
        if let first = workspacePaths?.first, !first.isEmpty {
            return URL(fileURLWithPath: first, isDirectory: true)
        }
        if let cwd, !cwd.isEmpty {
            return URL(fileURLWithPath: cwd, isDirectory: true)
        }
        return nil
    }
}

public struct InjectedSystemMessage: Codable, Equatable, Sendable {
    public var systemMessage: String

    public init(systemMessage: String) {
        self.systemMessage = systemMessage
    }
}

public struct InjectedErrorMessage: Codable, Equatable, Sendable {
    public var userMessage: String

    public init(userMessage: String) {
        self.userMessage = userMessage
    }
}

public struct InjectedStep: Codable, Equatable, Sendable {
    public var systemMessage: InjectedSystemMessage?
    public var errorMessage: InjectedErrorMessage?

    public init(systemMessage: InjectedSystemMessage? = nil, errorMessage: InjectedErrorMessage? = nil) {
        self.systemMessage = systemMessage
        self.errorMessage = errorMessage
    }
}

public struct HookOutput: Codable, Equatable, Sendable {
    public var injectSteps: [InjectedStep]?
    public var terminationBehavior: String?
    public var decision: String?
    public var reason: String?

    public init(
        injectSteps: [InjectedStep]? = nil,
        terminationBehavior: String? = nil,
        decision: String? = nil,
        reason: String? = nil
    ) {
        self.injectSteps = injectSteps
        self.terminationBehavior = terminationBehavior
        self.decision = decision
        self.reason = reason
    }

    public static let empty = HookOutput()
}
