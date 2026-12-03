import Foundation
import Testing
@testable import VigilCore

@Suite("HookProcessorTests")
struct HookProcessorTests {
    private struct MockBatteryReader: BatteryReading {
        var status: BatteryStatus
        func readStatus() -> BatteryStatus { status }
    }

    private func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func fullLifecycleLowBatteryGracefulCheckpointAndResume() throws {
        let home = try makeTempDir("vigil-home")
        let workspace = try makeTempDir("vigil-ws")
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: workspace)
        }

        let storage = VigilStorage(baseDirectory: home)
        let battery = MockBatteryReader(status: BatteryStatus(percentage: 15, isCharging: false, isPluggedIn: false, sourceDescription: "Battery Power"))
        let processor = HookProcessor(storage: storage, batteryReader: battery)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. SessionStart -> empty injectSteps (no checkpoint yet)
        let startOut = try processor.handleSessionStart(
            HookInput(conversationId: "c1", workspacePaths: [workspace.path], modelName: "gemini", cwd: workspace.path),
            now: t0
        )
        #expect(startOut.injectSteps == nil)
        #expect(storage.loadState().activeSessions["c1"] != nil)

        // 2. First PreInvocation at 15% battery -> injects graceful checkpoint request
        let pre1 = try processor.handlePreInvocation(
            HookInput(conversationId: "c1", workspacePaths: [workspace.path], cwd: workspace.path),
            now: t0.addingTimeInterval(5)
        )
        #expect(pre1.terminationBehavior == nil)
        #expect(pre1.injectSteps?.first?.systemMessage?.systemMessage.contains(".agents/CHECKPOINT.md") == true)

        // 3. Agent writes .agents/CHECKPOINT.md
        let cpURL = CheckpointManager.checkpointURL(for: workspace)
        try FileManager.default.createDirectory(at: cpURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "# Resume\n- Step 4 pending\n".write(to: cpURL, atomically: true, encoding: .utf8)

        // 4. Next PreInvocation sees updated checkpoint -> terminates turn cleanly
        let pre2 = try processor.handlePreInvocation(
            HookInput(conversationId: "c1", workspacePaths: [workspace.path], cwd: workspace.path),
            now: t0.addingTimeInterval(10)
        )
        #expect(pre2.terminationBehavior == "terminate")

        // 5. Stop -> clears session, schedules pending sleep
        let stopOut = try processor.handleStop(
            HookInput(conversationId: "c1", workspacePaths: [workspace.path], cwd: workspace.path, terminationReason: "TERMINAL_CUSTOM_HOOK", fullyIdle: true),
            now: t0.addingTimeInterval(11)
        )
        #expect(stopOut.decision == "stop")
        let stateAfterStop = storage.loadState()
        #expect(stateAfterStop.activeSessions.isEmpty)
        #expect(stateAfterStop.pendingSleep != nil)
        #expect(stateAfterStop.lastCheckpoint?.mode == .agentGenerated)

        // 6. Next SessionStart automatically injects saved checkpoint
        let healthyBattery = MockBatteryReader(status: BatteryStatus(percentage: 90, isCharging: true, isPluggedIn: true, sourceDescription: "AC Power"))
        let resumeProcessor = HookProcessor(storage: storage, batteryReader: healthyBattery)
        let resumeOut = try resumeProcessor.handleSessionStart(
            HookInput(conversationId: "c2", workspacePaths: [workspace.path], cwd: workspace.path),
            now: t0.addingTimeInterval(3600)
        )
        #expect(resumeOut.injectSteps?.first?.systemMessage?.systemMessage.contains("Step 4 pending") == true)
    }

    @Test func quotaErrorOnStopCreatesFallbackCheckpointAndExhaustsQuota() throws {
        let home = try makeTempDir("vigil-home-err")
        let workspace = try makeTempDir("vigil-ws-err")
        defer {
            try? FileManager.default.removeItem(at: home)
            try? FileManager.default.removeItem(at: workspace)
        }

        let storage = VigilStorage(baseDirectory: home)
        let battery = MockBatteryReader(status: BatteryStatus(percentage: 80, isCharging: true, isPluggedIn: true, sourceDescription: "AC Power"))
        let processor = HookProcessor(storage: storage, batteryReader: battery)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        _ = try processor.handleSessionStart(
            HookInput(conversationId: "c-err", workspacePaths: [workspace.path], cwd: workspace.path),
            now: t0
        )

        _ = try processor.handleStop(
            HookInput(
                conversationId: "c-err",
                workspacePaths: [workspace.path],
                cwd: workspace.path,
                terminationReason: "ERROR",
                error: "HTTP 429 RESOURCE_EXHAUSTED: 5-hour quota reached",
                fullyIdle: true
            ),
            now: t0.addingTimeInterval(30)
        )

        let state = storage.loadState()
        #expect(state.quota.fiveHourSource == .exhausted)
        #expect(state.quota.fiveHourRemainingPct == 0)
        #expect(state.lastCheckpoint?.mode == .fallback)
        #expect(state.pendingSleep != nil)
        #expect(FileManager.default.fileExists(atPath: CheckpointManager.checkpointURL(for: workspace).path))
    }
}
