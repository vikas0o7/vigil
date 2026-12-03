import AppKit
import SwiftUI
import VigilCore

@MainActor
public enum DemoSnapshots {
    public static var isRequested: Bool {
        guard let dir = ProcessInfo.processInfo.environment["AGENT_VIGIL_SNAPSHOT_DIR"] else { return false }
        return !dir.isEmpty
    }

    public static func runAndExit() -> Never {
        guard let outputPath = ProcessInfo.processInfo.environment["AGENT_VIGIL_SNAPSHOT_DIR"] else {
            exit(1)
        }
        let outputDir = URL(fileURLWithPath: outputPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let now = Date(timeIntervalSince1970: 1_764_780_000)
        let installed = InstallStatus(
            hooksInstalled: true,
            pauseSkillInstalled: true,
            hookBinaryPath: "/Applications/AgentVigil.app/Contents/Helpers/agent-vigil-hook",
            hookBinaryExists: true
        )
        let missingInstall = InstallStatus(
            hooksInstalled: false,
            pauseSkillInstalled: false,
            hookBinaryPath: nil,
            hookBinaryExists: false
        )

        let activeSession = AgentSession(
            conversationId: "conv-m4",
            cwd: "/Users/vikashsingh/Documents/projects/file-hydra",
            modelName: "Gemini 4 Neon",
            startedAt: now.addingTimeInterval(-1098),
            lastHeartbeat: now.addingTimeInterval(-4),
            invocationCount: 14
        )
        let latestCP = CheckpointSummary(
            path: "/Users/vikashsingh/Documents/projects/file-hydra/.agents/CHECKPOINT.md",
            workspaceName: "file-hydra",
            createdAt: now.addingTimeInterval(-1800),
            reason: "5h quota at 14% (< 15%)",
            mode: .agentGenerated
        )

        // 1 & 2: Active Awake Monitor (Light & Dark)
        var lightConfig = VigilConfig.default
        lightConfig.appearance = .light
        var darkConfig = VigilConfig.default
        darkConfig.appearance = .dark

        let awakeState = RuntimeState(
            activeSessions: ["conv-m4": activeSession],
            quota: QuotaState(
                fiveHourRemainingPct: 72,
                fiveHourSource: .synced,
                weeklyRemainingPct: 68,
                weeklySource: .synced,
                lastUpdatedAt: now
            ),
            lastCheckpoint: latestCP
        )
        let healthyBattery = BatteryStatus(
            percentage: 64,
            isCharging: false,
            isPluggedIn: false,
            sourceDescription: "Battery Power"
        )

        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: lightConfig, state: awakeState, battery: healthyBattery, installStatus: installed, tab: .monitor, now: now)),
            appearanceName: .aqua,
            to: outputDir.appendingPathComponent("01-monitor-awake-light.png")
        )
        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: darkConfig, state: awakeState, battery: healthyBattery, installStatus: installed, tab: .monitor, now: now)),
            appearanceName: .darkAqua,
            to: outputDir.appendingPathComponent("02-monitor-awake-dark.png")
        )

        // 3: Battery 15% Triggered + Countdown Banner (Dark)
        let countdownState = RuntimeState(
            activeSessions: [:],
            quota: QuotaState(
                fiveHourRemainingPct: 58,
                fiveHourSource: .synced,
                weeklyRemainingPct: 62,
                weeklySource: .synced,
                lastUpdatedAt: now
            ),
            pendingSleep: PendingSleep(
                reason: "Battery at 15% (<= 15%)",
                requestedAt: now.addingTimeInterval(-1),
                scheduledFor: now.addingTimeInterval(14)
            ),
            lastCheckpoint: CheckpointSummary(
                path: "/Users/vikashsingh/Documents/projects/file-hydra/.agents/CHECKPOINT.md",
                workspaceName: "file-hydra",
                createdAt: now.addingTimeInterval(-2),
                reason: "Battery at 15% (<= 15%)",
                mode: .agentGenerated
            )
        )
        let lowBattery = BatteryStatus(
            percentage: 15,
            isCharging: false,
            isPluggedIn: false,
            sourceDescription: "Battery Power"
        )
        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: darkConfig, state: countdownState, battery: lowBattery, installStatus: installed, tab: .monitor, now: now)),
            appearanceName: .darkAqua,
            to: outputDir.appendingPathComponent("03-monitor-countdown-dark.png")
        )

        // 4: Inline 5h Quota Sync Expanded + Low 5h Warning (Light)
        let quotaLowState = RuntimeState(
            activeSessions: ["conv-m4": activeSession],
            quota: QuotaState(
                fiveHourRemainingPct: 14,
                fiveHourSource: .synced,
                weeklyRemainingPct: 44,
                weeklySource: .synced,
                lastUpdatedAt: now
            ),
            manualPauseRequested: true,
            manualPauseSleepAfter: true,
            manualPauseReason: "5h quota at 14% (< 15%)"
        )
        renderSnapshot(
            PopoverRootView(
                viewModel: .preview(config: lightConfig, state: quotaLowState, battery: healthyBattery, installStatus: installed, tab: .monitor, now: now),
                initialExpandedQuota: .fiveHour
            ),
            appearanceName: .aqua,
            to: outputDir.appendingPathComponent("04-monitor-quota-sync-light.png")
        )

        // 5: Idle + Auto Error-Detect + Hooks Setup Banner (Dark)
        let idleState = RuntimeState(
            activeSessions: [:],
            quota: QuotaState(
                fiveHourRemainingPct: nil,
                fiveHourSource: .autoErrorDetect,
                weeklyRemainingPct: nil,
                weeklySource: .autoErrorDetect
            )
        )
        let acBattery = BatteryStatus(
            percentage: 92,
            isCharging: true,
            isPluggedIn: true,
            sourceDescription: "AC Power"
        )
        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: darkConfig, state: idleState, battery: acBattery, installStatus: missingInstall, tab: .monitor, now: now)),
            appearanceName: .darkAqua,
            to: outputDir.appendingPathComponent("05-monitor-idle-setup-dark.png")
        )

        // 6 & 7: Settings View (Light & Dark)
        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: lightConfig, state: awakeState, battery: healthyBattery, installStatus: installed, tab: .settings, now: now)),
            appearanceName: .aqua,
            to: outputDir.appendingPathComponent("06-settings-light.png")
        )
        renderSnapshot(
            PopoverRootView(viewModel: .preview(config: darkConfig, state: awakeState, battery: healthyBattery, installStatus: installed, tab: .settings, now: now)),
            appearanceName: .darkAqua,
            to: outputDir.appendingPathComponent("07-settings-dark.png")
        )

        print("Saved 7 snapshots to \(outputDir.path)")
        exit(0)
    }

    private static func renderSnapshot<V: View>(_ view: V, appearanceName: NSAppearance.Name, to fileURL: URL) {
        let appearance = NSAppearance(named: appearanceName)
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = appearance

        let fitting = hostingView.fittingSize
        let width: CGFloat = 368
        let height = max(200, ceil(fitting.height))
        let frame = CGRect(x: 0, y: 0, width: width, height: height)

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.isOpaque = true
        window.backgroundColor = .clear
        window.contentView = hostingView
        hostingView.frame = frame
        hostingView.layoutSubtreeIfNeeded()

        // Render at 2x Retina scale
        let scale: CGFloat = 2.0
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(width * scale),
            pixelsHigh: Int(height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return
        }
        rep.size = frame.size

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            appearance?.performAsCurrentDrawingAppearance {
                hostingView.displayIgnoringOpacity(frame, in: ctx)
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: fileURL, options: .atomic)
        }
        window.close()
    }
}
