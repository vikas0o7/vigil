import Foundation
import VigilCore

private func readHookInputFromStdin() -> HookInput {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard !data.isEmpty,
          let input = try? JSONDecoder().decode(HookInput.self, from: data) else {
        return HookInput()
    }
    return input
}

private func writeHookOutput(_ output: HookOutput) throws {
    let encoder = JSONEncoder()
    let data = try encoder.encode(output)
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}

private func optionValue(_ flag: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func resolveExecutablePath() -> String {
    let arg0 = CommandLine.arguments[0]
    let url = URL(fileURLWithPath: arg0, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    return url.standardizedFileURL.resolvingSymlinksInPath().path
}

private func printHelp() {
    let text = """
    agent-vigil-hook — Antigravity lifecycle hook & power/checkpoint CLI

    Hook subcommands (stdin/stdout JSON):
      session-start         Register active agent session and inject saved checkpoint
      pre-invocation        Check battery/quota/pause policy before model call
      post-tool-use         Refresh active agent heartbeat lease
      stop                  Release session, write fallback checkpoint on error, schedule sleep

    CLI subcommands:
      status [--json]       Show active sessions, battery, quota, thresholds, and install state
      pause [--sleep] [--checkpoint-written] [--reason "..."]
                            Request active agent pause & checkpoint (or schedule sleep)
      resume                Clear pending pause and cancel scheduled sleep
      set-quota [--five-hour <0-100>] [--weekly <0-100>]
                [--reset-5h-hours <h>] [--reset-weekly-days <d>]
                [--clear-5h] [--clear-weekly]
      install [--binary <path>] [--config-dir <path>]
      uninstall [--config-dir <path>]
    """
    print(text)
}

private func printStatus(storage: VigilStorage, jsonOutput: Bool) throws {
    let config = storage.loadConfig()
    var state = storage.loadState()
    let now = Date()
    _ = state.pruneStaleSessions(ttlSeconds: config.heartbeatTTLSeconds, now: now)
    _ = QuotaManager.applyResetsIfExpired(&state.quota, now: now)
    let battery = SystemBatteryReader().readStatus()
    let install = AntigravityInstaller.checkStatus()

    if jsonOutput {
        struct StatusPayload: Encodable {
            var activeSessionCount: Int
            var awakeProtected: Bool
            var keepDisplayAwake: Bool
            var battery: BatteryStatus
            var quota: QuotaState
            var thresholds: VigilConfig
            var manualPauseRequested: Bool
            var pendingSleep: PendingSleep?
            var lastCheckpoint: CheckpointSummary?
            var hooksInstalled: Bool
            var pauseSkillInstalled: Bool
        }
        let payload = StatusPayload(
            activeSessionCount: state.activeSessions.count,
            awakeProtected: !state.activeSessions.isEmpty,
            keepDisplayAwake: config.keepDisplayAwake,
            battery: battery,
            quota: state.quota,
            thresholds: config,
            manualPauseRequested: state.manualPauseRequested,
            pendingSleep: state.pendingSleep,
            lastCheckpoint: state.lastCheckpoint,
            hooksInstalled: install.hooksInstalled,
            pauseSkillInstalled: install.pauseSkillInstalled
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(payload)
        print(String(data: data, encoding: .utf8) ?? "{}")
        return
    }

    let awakeStr = state.activeSessions.isEmpty
        ? "Idle (standard macOS sleep)"
        : "Awake (\(state.activeSessions.count) active session\(state.activeSessions.count == 1 ? "" : "s"), screen \(config.keepDisplayAwake ? "on" : "allowed off"))"
    let battStr = battery.isAvailable ? "\(battery.percentage)% (\(battery.sourceDescription))" : "No internal battery (\(battery.sourceDescription))"
    let fiveStr = state.quota.fiveHourRemainingPct.map { "\(Int($0.rounded()))% (\(state.quota.fiveHourSource.rawValue))" } ?? "Auto (Error detect)"
    let weekStr = state.quota.weeklyRemainingPct.map { "\(Int($0.rounded()))% (\(state.quota.weeklySource.rawValue))" } ?? "Auto (Error detect)"

    print("AgentVigil Status")
    print("  Power State:   \(awakeStr)")
    print("  Battery:       \(battStr)  [rule: <= \(config.batteryThresholdPct)%]")
    print("  5-Hour Quota:  \(fiveStr)  [rule: < \(config.fiveHourQuotaThresholdPct)%]")
    print("  Weekly Quota:  \(weekStr)  [rule: < \(config.weeklyQuotaThresholdPct)%]")
    print("  Hooks / Skill: hooks=\(install.hooksInstalled ? "installed" : "missing"), /pause=\(install.pauseSkillInstalled ? "installed" : "missing")")
    if let pending = state.pendingSleep {
        print("  Pending Sleep: \(pending.reason) (at \(pending.scheduledFor))")
    }
    if let cp = state.lastCheckpoint {
        print("  Checkpoint:    \(cp.path) (\(cp.mode.rawValue))")
    }
}

func runCLI() throws -> Int32 {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let cmd = args.first, cmd != "--help", cmd != "-h" else {
        printHelp()
        return 0
    }

    let storage = VigilStorage()
    let processor = HookProcessor(storage: storage)

    switch cmd {
    case "session-start":
        let out = try processor.handleSessionStart(readHookInputFromStdin())
        try writeHookOutput(out)
        return 0

    case "pre-invocation":
        let out = try processor.handlePreInvocation(readHookInputFromStdin())
        try writeHookOutput(out)
        return 0

    case "post-tool-use":
        let out = try processor.handlePostToolUse(readHookInputFromStdin())
        try writeHookOutput(out)
        return 0

    case "stop":
        let out = try processor.handleStop(readHookInputFromStdin())
        try writeHookOutput(out)
        return 0

    case "status":
        try printStatus(storage: storage, jsonOutput: args.contains("--json"))
        return 0

    case "pause":
        let sleepAfter = args.contains("--sleep")
        let checkpointWritten = args.contains("--checkpoint-written")
        let reason = optionValue("--reason", in: args) ?? "Paused via CLI"
        let config = storage.loadConfig()
        let now = Date()

        try storage.mutateState { state in
            state.manualPauseRequested = true
            state.manualPauseSleepAfter = sleepAfter
            state.manualPauseReason = reason
            if checkpointWritten {
                let cwd = FileManager.default.currentDirectoryPath
                let cpURL = CheckpointManager.checkpointURL(for: URL(fileURLWithPath: cwd, isDirectory: true))
                if FileManager.default.fileExists(atPath: cpURL.path) {
                    state.lastCheckpoint = CheckpointSummary(
                        path: cpURL.path,
                        workspaceName: URL(fileURLWithPath: cwd).lastPathComponent,
                        createdAt: now,
                        reason: reason,
                        mode: .agentGenerated
                    )
                }
                if sleepAfter && state.activeSessions.isEmpty {
                    state.pendingSleep = PendingSleep(
                        reason: reason,
                        requestedAt: now,
                        scheduledFor: now.addingTimeInterval(Double(max(0, config.sleepCountdownSeconds)))
                    )
                }
            }
        }
        print("AgentVigil pause recorded (sleep=\(sleepAfter)).")
        return 0

    case "resume":
        try storage.mutateState { state in
            state.manualPauseRequested = false
            state.manualPauseSleepAfter = false
            state.manualPauseReason = nil
            state.pendingSleep = nil
        }
        print("AgentVigil pause and pending sleep cleared.")
        return 0

    case "set-quota":
        let now = Date()
        try storage.mutateState { state in
            if args.contains("--clear-5h") {
                state.quota.fiveHourRemainingPct = nil
                state.quota.fiveHourResetAt = nil
                state.quota.fiveHourSource = .autoErrorDetect
            }
            if args.contains("--clear-weekly") {
                state.quota.weeklyRemainingPct = nil
                state.quota.weeklyResetAt = nil
                state.quota.weeklySource = .autoErrorDetect
            }
            if let raw5 = optionValue("--five-hour", in: args), let val5 = Double(raw5) {
                state.quota.fiveHourRemainingPct = min(100, max(0, val5))
                state.quota.fiveHourSource = val5 <= 0 ? .exhausted : .synced
            }
            if let rawW = optionValue("--weekly", in: args), let valW = Double(rawW) {
                state.quota.weeklyRemainingPct = min(100, max(0, valW))
                state.quota.weeklySource = valW <= 0 ? .exhausted : .synced
            }
            if let hrsRaw = optionValue("--reset-5h-hours", in: args), let hrs = Double(hrsRaw) {
                state.quota.fiveHourResetAt = now.addingTimeInterval(hrs * 3600)
            }
            if let daysRaw = optionValue("--reset-weekly-days", in: args), let days = Double(daysRaw) {
                state.quota.weeklyResetAt = now.addingTimeInterval(days * 24 * 3600)
            }
            state.quota.lastUpdatedAt = now
            state.quota.lastErrorMessage = nil
        }
        print("Updated AgentVigil quota state.")
        return 0

    case "install":
        let binaryPath = optionValue("--binary", in: args) ?? resolveExecutablePath()
        let configDir = optionValue("--config-dir", in: args).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AntigravityInstaller.defaultConfigDir
        try AntigravityInstaller.install(hookBinaryPath: binaryPath, configDir: configDir)
        print("Installed AgentVigil hooks and /pause skill into \(configDir.path) using \(binaryPath).")
        return 0

    case "uninstall":
        let configDir = optionValue("--config-dir", in: args).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? AntigravityInstaller.defaultConfigDir
        try AntigravityInstaller.uninstall(configDir: configDir)
        print("Removed AgentVigil hooks from \(configDir.path).")
        return 0

    default:
        FileHandle.standardError.write(Data("Unknown subcommand: \(cmd)\n".utf8))
        printHelp()
        return 2
    }
}

do {
    exit(try runCLI())
} catch {
    FileHandle.standardError.write(Data("agent-vigil-hook error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
