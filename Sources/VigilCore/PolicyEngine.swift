import Foundation

public enum PolicyDecision: Equatable, Sendable {
    case allow
    case requestGracefulCheckpoint(reason: PauseReason)
    case allowGraceStep(reason: PauseReason, remaining: Int)
    case terminateCheckpointReady(reason: PauseReason)
    case terminateHardFailsafe(reason: PauseReason)

    public var pauseReason: PauseReason? {
        switch self {
        case .allow:
            return nil
        case let .requestGracefulCheckpoint(reason),
             let .allowGraceStep(reason, _),
             let .terminateCheckpointReady(reason),
             let .terminateHardFailsafe(reason):
            return reason
        }
    }
}

public enum PolicyEngine {
    public static func firstTriggeredReason(
        config: VigilConfig,
        battery: BatteryStatus,
        quota: QuotaState,
        manualPause: Bool,
        manualPauseReason: String?
    ) -> PauseReason? {
        if battery.isAvailable && (!config.batteryOnlyWhenUnplugged || !battery.isPluggedIn) {
            let criticalThreshold = max(5, config.batteryThresholdPct - 5)
            if battery.percentage <= criticalThreshold {
                return .batteryCritical(percentage: battery.percentage)
            }
            if battery.percentage <= config.batteryThresholdPct {
                return .batteryLow(percentage: battery.percentage, threshold: config.batteryThresholdPct)
            }
        }

        if quota.fiveHourSource == .exhausted {
            return .fiveHourQuotaLow(remainingPct: quota.fiveHourRemainingPct, threshold: config.fiveHourQuotaThresholdPct)
        }
        if let five = quota.fiveHourRemainingPct, five < Double(config.fiveHourQuotaThresholdPct) {
            return .fiveHourQuotaLow(remainingPct: five, threshold: config.fiveHourQuotaThresholdPct)
        }

        if quota.weeklySource == .exhausted {
            return .weeklyQuotaLow(remainingPct: quota.weeklyRemainingPct, threshold: config.weeklyQuotaThresholdPct)
        }
        if let weekly = quota.weeklyRemainingPct, weekly < Double(config.weeklyQuotaThresholdPct) {
            return .weeklyQuotaLow(remainingPct: weekly, threshold: config.weeklyQuotaThresholdPct)
        }

        if manualPause {
            return .manualPause(note: manualPauseReason)
        }

        return nil
    }

    public static func evaluate(
        config: VigilConfig,
        battery: BatteryStatus,
        quota: QuotaState,
        session: AgentSession,
        manualPause: Bool,
        manualPauseReason: String?,
        checkpointFileModifiedAfterRequest: Bool,
        now: Date = Date()
    ) -> PolicyDecision {
        guard let reason = firstTriggeredReason(
            config: config,
            battery: battery,
            quota: quota,
            manualPause: manualPause,
            manualPauseReason: manualPauseReason
        ) else {
            return .allow
        }

        if reason.isCriticalBattery {
            return .terminateHardFailsafe(reason: reason)
        }

        if session.checkpointRequestedAt == nil {
            return .requestGracefulCheckpoint(reason: reason)
        }

        if checkpointFileModifiedAfterRequest {
            return .terminateCheckpointReady(reason: reason)
        }

        if session.graceInvocationsRemaining <= 0 {
            return .terminateHardFailsafe(reason: reason)
        }

        return .allowGraceStep(reason: reason, remaining: session.graceInvocationsRemaining - 1)
    }
}
