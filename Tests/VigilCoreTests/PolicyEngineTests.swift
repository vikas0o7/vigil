import Foundation
import Testing
@testable import VigilCore

@Suite("PolicyEngineTests")
struct PolicyEngineTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeSession(checkpointRequestedAt: Date? = nil, graceRemaining: Int = 3) -> AgentSession {
        AgentSession(
            conversationId: "conv-1",
            cwd: "/tmp/project",
            modelName: "gemini",
            startedAt: now.addingTimeInterval(-120),
            lastHeartbeat: now,
            invocationCount: 1,
            checkpointRequestedAt: checkpointRequestedAt,
            graceInvocationsRemaining: graceRemaining
        )
    }

    @Test func allowsWhenAllMetricsHealthy() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 16, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(fiveHourRemainingPct: 15.0, fiveHourSource: .synced, weeklyRemainingPct: 25.0, weeklySource: .synced),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .allow)
    }

    @Test func triggersGracefulCheckpointAtExactBatteryThreshold15() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 15, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .requestGracefulCheckpoint(reason: .batteryLow(percentage: 15, threshold: 15)))
    }

    @Test func ignoresLowBatteryWhenPluggedIntoACByDefault() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 10, isCharging: true, isPluggedIn: true, sourceDescription: "AC Power"),
            quota: QuotaState(),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .allow)
    }

    @Test func triggersCriticalBatteryFailsafeImmediatelyAt10Percent() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 10, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .terminateHardFailsafe(reason: .batteryCritical(percentage: 10)))
    }

    @Test func triggersOnFiveHourQuotaStrictlyBelow15() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(fiveHourRemainingPct: 14.9, fiveHourSource: .synced, weeklyRemainingPct: 50, weeklySource: .synced),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .requestGracefulCheckpoint(reason: .fiveHourQuotaLow(remainingPct: 14.9, threshold: 15)))
    }

    @Test func triggersOnWeeklyQuotaStrictlyBelow25() {
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(fiveHourRemainingPct: 60, fiveHourSource: .synced, weeklyRemainingPct: 24.9, weeklySource: .synced),
            session: makeSession(),
            manualPause: false,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .requestGracefulCheckpoint(reason: .weeklyQuotaLow(remainingPct: 24.9, threshold: 25)))
    }

    @Test func allowsGraceStepThenTerminatesWhenCheckpointWritten() {
        let requestedSession = makeSession(checkpointRequestedAt: now.addingTimeInterval(-10), graceRemaining: 2)

        let stepDecision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(),
            session: requestedSession,
            manualPause: true,
            manualPauseReason: "user",
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(stepDecision == .allowGraceStep(reason: .manualPause(note: "user"), remaining: 1))

        let readyDecision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(),
            session: requestedSession,
            manualPause: true,
            manualPauseReason: "user",
            checkpointFileModifiedAfterRequest: true,
            now: now
        )
        #expect(readyDecision == .terminateCheckpointReady(reason: .manualPause(note: "user")))
    }

    @Test func terminatesHardWhenGraceBudgetExhausted() {
        let exhaustedSession = makeSession(checkpointRequestedAt: now.addingTimeInterval(-20), graceRemaining: 0)
        let decision = PolicyEngine.evaluate(
            config: .default,
            battery: BatteryStatus(percentage: 80, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"),
            quota: QuotaState(),
            session: exhaustedSession,
            manualPause: true,
            manualPauseReason: nil,
            checkpointFileModifiedAfterRequest: false,
            now: now
        )
        #expect(decision == .terminateHardFailsafe(reason: .manualPause(note: nil)))
    }
}
