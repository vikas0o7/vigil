import AppKit
import Foundation
import VigilCore

public enum PopoverTab: String, CaseIterable {
    case monitor = "Monitor"
    case settings = "Settings"
}

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var selectedTab: PopoverTab = .monitor
    @Published public var config: VigilConfig
    @Published public var state: RuntimeState
    @Published public var battery: BatteryStatus
    @Published public var installStatus: InstallStatus
    @Published public var now: Date
    @Published public var bannerNotice: String?
    @Published public var probeStatusText: String?

    public let isPreviewMode: Bool

    private let storage: VigilStorage?
    private let batteryReader: BatteryReading
    private let sleepExecutor: SleepExecuting
    private let assertionManager: SleepAssertionManager
    private let configDir: URL
    private let onQuit: (@MainActor () -> Void)?

    private var distributedObserver: NSObjectProtocol?
    private var tickTimer: Timer?
    private var pollTimer: Timer?
    private var lastLivePauseTriggerDate: Date?

    public init(
        storage: VigilStorage = VigilStorage(),
        batteryReader: BatteryReading = SystemBatteryReader(),
        sleepExecutor: SleepExecuting = SystemSleepExecutor(),
        assertionManager: SleepAssertionManager = SleepAssertionManager(),
        configDir: URL = AntigravityInstaller.defaultConfigDir,
        onQuit: (@MainActor () -> Void)? = nil
    ) {
        self.isPreviewMode = false
        self.storage = storage
        self.batteryReader = batteryReader
        self.sleepExecutor = sleepExecutor
        self.assertionManager = assertionManager
        self.configDir = configDir
        self.onQuit = onQuit

        let loadedConfig = storage.loadConfig()
        var loadedState = storage.loadState()
        let current = Date()
        _ = loadedState.pruneStaleSessions(ttlSeconds: loadedConfig.heartbeatTTLSeconds, now: current)
        _ = QuotaManager.applyResetsIfExpired(&loadedState.quota, now: current)

        self.config = loadedConfig
        self.state = loadedState
        self.battery = batteryReader.readStatus()
        self.installStatus = AntigravityInstaller.checkStatus(configDir: configDir)
        self.now = current

        syncAssertion()
        startObserving()
    }

    private init(
        previewConfig: VigilConfig,
        previewState: RuntimeState,
        previewBattery: BatteryStatus,
        previewInstallStatus: InstallStatus,
        previewTab: PopoverTab,
        now: Date
    ) {
        self.isPreviewMode = true
        self.storage = nil
        self.batteryReader = SystemBatteryReader()
        self.sleepExecutor = SystemSleepExecutor()
        self.assertionManager = SleepAssertionManager(dryRun: true)
        self.configDir = AntigravityInstaller.defaultConfigDir
        self.onQuit = nil

        self.selectedTab = previewTab
        self.config = previewConfig
        self.state = previewState
        self.battery = previewBattery
        self.installStatus = previewInstallStatus
        self.now = now
    }

    public static func preview(
        config: VigilConfig = .default,
        state: RuntimeState,
        battery: BatteryStatus,
        installStatus: InstallStatus,
        tab: PopoverTab = .monitor,
        now: Date = Date()
    ) -> AppViewModel {
        AppViewModel(
            previewConfig: config,
            previewState: state,
            previewBattery: battery,
            previewInstallStatus: installStatus,
            previewTab: tab,
            now: now
        )
    }

    deinit {
        if let observer = distributedObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        tickTimer?.invalidate()
        pollTimer?.invalidate()
    }

    // MARK: - Derived State

    public var activeSessionsSorted: [AgentSession] {
        state.activeSessions.values.sorted { $0.startedAt < $1.startedAt }
    }

    public var primarySession: AgentSession? {
        activeSessionsSorted.first
    }

    public var isKeepingAwake: Bool {
        !state.activeSessions.isEmpty && state.pendingSleep == nil
    }

    public var countdownSecondsRemaining: Int? {
        guard let pending = state.pendingSleep else { return nil }
        return max(0, Int(ceil(pending.scheduledFor.timeIntervalSince(now))))
    }

    public var statusBarSummaryText: String {
        if let remaining = countdownSecondsRemaining {
            return "\(remaining)s"
        }
        if isKeepingAwake {
            return battery.isAvailable ? "\(battery.percentage)%" : "ON"
        }
        return ""
    }

    public var statusPillTitle: String {
        if countdownSecondsRemaining != nil {
            return "Sleep pending"
        }
        if state.manualPauseRequested || primarySession?.checkpointRequestedAt != nil {
            return "Pausing"
        }
        if isKeepingAwake {
            return "Awake"
        }
        return "Idle"
    }

    // MARK: - Actions

    public func refreshFromDiskAndHardware() {
        guard !isPreviewMode, let storage else { return }
        now = Date()
        config = storage.loadConfig()
        var loaded = storage.loadState()
        let pruned = loaded.pruneStaleSessions(ttlSeconds: config.heartbeatTTLSeconds, now: now)
        let resetApplied = QuotaManager.applyResetsIfExpired(&loaded.quota, now: now)
        if pruned || resetApplied {
            try? storage.saveState(loaded)
        }
        state = loaded
        battery = batteryReader.readStatus()
        installStatus = AntigravityInstaller.checkStatus(configDir: configDir)

        evaluateLiveHardwareGuards()
        syncAssertion()
    }

    public func toggleKeepDisplayAwake() {
        config.keepDisplayAwake.toggle()
        persistConfig()
        syncAssertion()
    }

    public func updateConfig(_ mutate: (inout VigilConfig) -> Void) {
        mutate(&config)
        persistConfig()
        syncAssertion()
    }

    public func requestPauseAndCheckpoint() {
        guard !isPreviewMode, let storage else { return }
        let current = Date()
        try? storage.mutateState { s in
            s.manualPauseRequested = true
            s.manualPauseSleepAfter = config.autoSleepOnPause
            s.manualPauseReason = "Paused from menu bar"
        }
        now = current
        state = storage.loadState()
        bannerNotice = state.activeSessions.isEmpty
            ? "Pause armed for next agent turn."
            : "Checkpoint requested — waiting for active turn."
    }

    public func cancelPauseAndSleep() {
        guard !isPreviewMode, let storage else { return }
        try? storage.mutateState { s in
            s.manualPauseRequested = false
            s.manualPauseSleepAfter = false
            s.manualPauseReason = nil
            s.pendingSleep = nil
            for key in s.activeSessions.keys {
                s.activeSessions[key]?.checkpointRequestedAt = nil
                s.activeSessions[key]?.pauseReason = nil
            }
        }
        state = storage.loadState()
        bannerNotice = nil
        syncAssertion()
    }

    public func triggerManualSleepCountdown() {
        guard !isPreviewMode, let storage else { return }
        let current = Date()
        let delay = max(0, config.sleepCountdownSeconds)
        if delay == 0 {
            performSleepNow()
            return
        }
        try? storage.mutateState { s in
            s.pendingSleep = PendingSleep(
                reason: "Sleep requested from menu bar",
                requestedAt: current,
                scheduledFor: current.addingTimeInterval(Double(delay))
            )
        }
        now = current
        state = storage.loadState()
        syncAssertion()
    }

    public func setFiveHourQuota(_ pct: Double?) {
        mutateQuota { q in
            if let pct {
                q.fiveHourRemainingPct = min(100, max(0, pct))
                q.fiveHourSource = pct <= 0 ? .exhausted : .synced
                if q.fiveHourResetAt == nil {
                    q.fiveHourResetAt = Date().addingTimeInterval(5 * 3600)
                }
            } else {
                q.fiveHourRemainingPct = nil
                q.fiveHourResetAt = nil
                q.fiveHourSource = .autoErrorDetect
            }
            q.lastUpdatedAt = Date()
            q.lastErrorMessage = nil
        }
    }

    public func setWeeklyQuota(_ pct: Double?) {
        mutateQuota { q in
            if let pct {
                q.weeklyRemainingPct = min(100, max(0, pct))
                q.weeklySource = pct <= 0 ? .exhausted : .synced
                if q.weeklyResetAt == nil {
                    q.weeklyResetAt = Date().addingTimeInterval(7 * 24 * 3600)
                }
            } else {
                q.weeklyRemainingPct = nil
                q.weeklyResetAt = nil
                q.weeklySource = .autoErrorDetect
            }
            q.lastUpdatedAt = Date()
            q.lastErrorMessage = nil
        }
    }

    public func installAntigravityHooks() {
        guard !isPreviewMode else { return }
        let binaryPath = resolveHookBinaryPath()
        do {
            try AntigravityInstaller.install(hookBinaryPath: binaryPath, configDir: configDir)
            installStatus = AntigravityInstaller.checkStatus(configDir: configDir)
            bannerNotice = "Installed Antigravity hooks and /pause skill."
        } catch {
            bannerNotice = "Install failed: \(error.localizedDescription)"
        }
    }

    public func testQuotaProbeCommand() {
        let cmd = config.quotaProbeCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else {
            probeStatusText = "Enter a command returning JSON first."
            return
        }
        var probeQuota = state.quota
        if QuotaManager.runProbeIfConfigured(command: cmd, quota: &probeQuota, now: Date()) {
            state.quota = probeQuota
            try? storage?.saveState(state)
            let five = probeQuota.fiveHourRemainingPct.map { "\(Int($0.rounded()))%" } ?? "—"
            let week = probeQuota.weeklyRemainingPct.map { "\(Int($0.rounded()))%" } ?? "—"
            probeStatusText = "Probe ok: 5h \(five), weekly \(week)"
        } else {
            probeStatusText = "Probe failed or returned invalid JSON."
        }
    }

    public func openLatestCheckpoint() {
        guard let cp = state.lastCheckpoint else { return }
        let url = URL(fileURLWithPath: cp.path)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        }
    }

    public func quitApp() {
        assertionManager.release()
        if let onQuit {
            onQuit()
        } else {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Private

    private func startObserving() {
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: VigilNotifications.stateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshFromDiskAndHardware()
            }
        }

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSecondTick()
            }
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollHardwareAndProbe()
            }
        }
    }

    private func handleSecondTick() {
        now = Date()
        if let pending = state.pendingSleep, now >= pending.scheduledFor {
            performSleepNow()
        }
    }

    private func pollHardwareAndProbe() {
        guard !isPreviewMode else { return }
        now = Date()
        battery = batteryReader.readStatus()

        if !config.quotaProbeCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let storage {
            var q = state.quota
            if QuotaManager.runProbeIfConfigured(command: config.quotaProbeCommand, quota: &q, now: now) {
                try? storage.mutateState { s in
                    s.quota = q
                }
                state.quota = q
            }
        }

        evaluateLiveHardwareGuards()
        syncAssertion()
    }

    private func evaluateLiveHardwareGuards() {
        guard !isPreviewMode, let storage else { return }
        guard !state.activeSessions.isEmpty, state.pendingSleep == nil else { return }

        guard let reason = PolicyEngine.firstTriggeredReason(
            config: config,
            battery: battery,
            quota: state.quota,
            manualPause: state.manualPauseRequested,
            manualPauseReason: state.manualPauseReason
        ) else { return }

        if reason.isCriticalBattery {
            for session in state.activeSessions.values {
                _ = CheckpointManager.writeFallbackCheckpoint(
                    workspace: URL(fileURLWithPath: session.cwd, isDirectory: true),
                    conversationId: session.conversationId,
                    transcriptPath: session.transcriptPath,
                    reason: reason.displayText,
                    error: nil,
                    now: now
                )
            }
            triggerManualSleepCountdown()
            return
        }

        if !state.manualPauseRequested {
            let cooldownOk = lastLivePauseTriggerDate.map { now.timeIntervalSince($0) > 30 } ?? true
            if cooldownOk {
                lastLivePauseTriggerDate = now
                try? storage.mutateState { s in
                    s.manualPauseRequested = true
                    s.manualPauseSleepAfter = config.autoSleepOnPause
                    s.manualPauseReason = reason.displayText
                }
                state = storage.loadState()
            }
        }
    }

    private func performSleepNow() {
        assertionManager.release()
        if let storage {
            try? storage.mutateState { s in
                s.pendingSleep = nil
                s.manualPauseRequested = false
                s.manualPauseSleepAfter = false
                s.manualPauseReason = nil
            }
            state = storage.loadState()
        }
        try? sleepExecutor.sleepNow()
    }

    private func mutateQuota(_ body: (inout QuotaState) -> Void) {
        if isPreviewMode {
            body(&state.quota)
            return
        }
        guard let storage else { return }
        try? storage.mutateState { s in
            body(&s.quota)
        }
        state = storage.loadState()
        evaluateLiveHardwareGuards()
    }

    private func persistConfig() {
        guard !isPreviewMode, let storage else { return }
        try? storage.saveConfig(config)
    }

    private func syncAssertion() {
        guard !isPreviewMode else { return }
        if state.pendingSleep != nil {
            assertionManager.release()
            return
        }
        assertionManager.update(
            activeCount: state.activeSessions.count,
            keepDisplayAwake: config.keepDisplayAwake
        )
    }

    private func resolveHookBinaryPath() -> String {
        let bundleHelper = Bundle.main.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent("agent-vigil-hook")
        if FileManager.default.isExecutableFile(atPath: bundleHelper.path) {
            return bundleHelper.path
        }

        let sibling = Bundle.main.executableURL?
            .deletingLastPathComponent()
            .appendingPathComponent("agent-vigil-hook")
        if let sibling, FileManager.default.isExecutableFile(atPath: sibling.path) {
            return sibling.path
        }

        return "/Users/vikashsingh/Documents/projects/agent-vigil/dist/AgentVigil.app/Contents/Helpers/agent-vigil-hook"
    }
}
