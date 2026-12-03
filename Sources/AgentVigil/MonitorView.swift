import SwiftUI
import VigilCore

public enum QuotaRowKind: Equatable {
    case fiveHour
    case weekly
}

public struct MonitorView: View {
    @ObservedObject public var viewModel: AppViewModel
    public let theme: VigilTheme
    @Binding public var expandedQuotaRow: QuotaRowKind?

    @State private var draftQuotaValue: Double = 50

    public init(
        viewModel: AppViewModel,
        theme: VigilTheme,
        expandedQuotaRow: Binding<QuotaRowKind?>
    ) {
        self.viewModel = viewModel
        self.theme = theme
        self._expandedQuotaRow = expandedQuotaRow
    }

    public var body: some View {
        VStack(spacing: 10) {
            sessionCard
            guardsCard
            if let cp = viewModel.state.lastCheckpoint {
                checkpointCard(cp)
            }
            if viewModel.countdownSecondsRemaining == nil {
                actionRow
            }
        }
    }

    // MARK: - Active Session Card

    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let session = viewModel.primarySession {
                HStack(alignment: .firstTextBaseline) {
                    Text(workspaceName(for: session.cwd))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(elapsedString(since: session.startedAt, until: viewModel.now))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.muted)
                }

                HStack(spacing: 6) {
                    Text(session.modelName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                    Text("·")
                        .foregroundStyle(theme.muted)
                    Text(viewModel.config.keepDisplayAwake ? "Keeping display & Mac awake" : "Display may sleep; Mac stays awake")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }

                Divider()
                    .overlay(theme.hairline)

                HStack {
                    Text("Keep screen on while working")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    VigilSwitch(
                        isOn: Binding(
                            get: { viewModel.config.keepDisplayAwake },
                            set: { newVal in
                                viewModel.updateConfig { $0.keepDisplayAwake = newVal }
                            }
                        ),
                        theme: theme
                    )
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text("No active agent")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text("Mac can sleep")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }

                Text("Wake lock engages automatically when an Antigravity turn starts.")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .vigilCard(theme)
    }

    // MARK: - Guards Card (Battery, 5h Quota, Weekly Quota)

    private var guardsCard: some View {
        VStack(spacing: 0) {
            batteryRow
                .padding(.vertical, 10)
                .padding(.horizontal, 12)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            quotaRow(
                kind: .fiveHour,
                title: "5-hour quota",
                pct: viewModel.state.quota.fiveHourRemainingPct,
                source: viewModel.state.quota.fiveHourSource,
                threshold: viewModel.config.fiveHourQuotaThresholdPct,
                ruleLabel: "< \(viewModel.config.fiveHourQuotaThresholdPct)%"
            )
            .padding(.vertical, 10)
            .padding(.horizontal, 12)

            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            quotaRow(
                kind: .weekly,
                title: "Weekly quota",
                pct: viewModel.state.quota.weeklyRemainingPct,
                source: viewModel.state.quota.weeklySource,
                threshold: viewModel.config.weeklyQuotaThresholdPct,
                ruleLabel: "< \(viewModel.config.weeklyQuotaThresholdPct)%"
            )
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
        }
        .vigilCard(theme, padding: 0)
    }

    private var batteryRow: some View {
        let batt = viewModel.battery
        let threshold = viewModel.config.batteryThresholdPct
        let isTriggered = batt.isAvailable && (!viewModel.config.batteryOnlyWhenUnplugged || !batt.isPluggedIn) && batt.percentage <= threshold
        let barColor: Color = isTriggered ? theme.danger : (batt.isPluggedIn ? theme.ok : theme.ink)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Battery")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.ink)

                Text(batt.isAvailable ? (batt.isCharging ? "Charging" : (batt.isPluggedIn ? "AC Power" : "On battery")) : "Desktop AC")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.muted)

                Spacer()

                Text("<= \(threshold)%")
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(theme.muted)

                Text(batt.isAvailable ? "\(batt.percentage)%" : "AC")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isTriggered ? theme.danger : theme.ink)
                    .frame(minWidth: 38, alignment: .trailing)
            }

            if batt.isAvailable {
                thresholdBar(
                    fraction: Double(batt.percentage) / 100.0,
                    thresholdFraction: Double(threshold) / 100.0,
                    fillColor: barColor
                )
            }
        }
    }

    @ViewBuilder
    private func quotaRow(
        kind: QuotaRowKind,
        title: String,
        pct: Double?,
        source: QuotaSource,
        threshold: Int,
        ruleLabel: String
    ) -> some View {
        let isExpanded = expandedQuotaRow == kind
        let isExhausted = source == .exhausted
        let isLow = isExhausted || (pct.map { $0 < Double(threshold) } ?? false)
        let fillColor: Color = isLow ? theme.danger : (pct != nil ? theme.accent : theme.muted.opacity(0.35))

        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.12)) {
                    if isExpanded {
                        expandedQuotaRow = nil
                    } else {
                        draftQuotaValue = pct ?? 75
                        expandedQuotaRow = kind
                    }
                }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)

                    Text(sourceLabel(source))
                        .font(.system(size: 11.5))
                        .foregroundStyle(isExhausted ? theme.danger : theme.muted)

                    Spacer()

                    Text(ruleLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.muted)

                    Text(pct.map { "\(Int($0.rounded()))%" } ?? "Auto")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isLow ? theme.danger : theme.ink)
                        .frame(minWidth: 38, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let pct {
                thresholdBar(
                    fraction: pct / 100.0,
                    thresholdFraction: Double(threshold) / 100.0,
                    fillColor: fillColor
                )
            } else {
                // Indeterminate clean track with threshold notch
                thresholdBar(
                    fraction: 0,
                    thresholdFraction: Double(threshold) / 100.0,
                    fillColor: fillColor
                )
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Slider(value: $draftQuotaValue, in: 0...100)
                            .controlSize(.small)
                            .tint(theme.accent)

                        Text("\(Int(draftQuotaValue.rounded()))%")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }

                    HStack(spacing: 8) {
                        Button("Apply \(Int(draftQuotaValue.rounded()))%") {
                            let rounded = draftQuotaValue.rounded()
                            if kind == .fiveHour {
                                viewModel.setFiveHourQuota(rounded)
                            } else {
                                viewModel.setWeeklyQuota(rounded)
                            }
                            expandedQuotaRow = nil
                        }
                        .buttonStyle(VigilSecondaryButtonStyle(theme: theme))

                        Button("Reset to Auto") {
                            if kind == .fiveHour {
                                viewModel.setFiveHourQuota(nil)
                            } else {
                                viewModel.setWeeklyQuota(nil)
                            }
                            expandedQuotaRow = nil
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.muted)
                        .buttonStyle(.plain)

                        Spacer()
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func thresholdBar(fraction: Double, thresholdFraction: Double, fillColor: Color) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let clamped = min(1.0, max(0.0, fraction))
            let notchX = min(w - 2, max(1, w * min(1.0, max(0.0, thresholdFraction))))

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(theme.trackBg)
                    .frame(height: 4)

                if clamped > 0 {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(fillColor)
                        .frame(width: max(3, w * clamped), height: 4)
                }

                Rectangle()
                    .fill(theme.ink.opacity(0.65))
                    .frame(width: 1.5, height: 8)
                    .offset(x: notchX)
            }
        }
        .frame(height: 8)
    }

    // MARK: - Latest Checkpoint

    private func checkpointCard(_ cp: CheckpointSummary) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Checkpoint")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                    Text(cp.mode == .agentGenerated ? "Agent" : "Fallback")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }
                Text("\(cp.workspaceName) · \(cp.reason)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button("Open") {
                viewModel.openLatestCheckpoint()
            }
            .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
        }
        .vigilCard(theme, padding: 10)
    }

    // MARK: - Primary Action Row (One Filled Primary Button)

    private var actionRow: some View {
        HStack(spacing: 8) {
            if viewModel.countdownSecondsRemaining != nil {
                Button("Cancel sleep") {
                    viewModel.cancelPauseAndSleep()
                }
                .buttonStyle(VigilPrimaryButtonStyle(theme: theme))
                .frame(maxWidth: .infinity)
            } else if viewModel.state.manualPauseRequested {
                Button("Cancel pause") {
                    viewModel.cancelPauseAndSleep()
                }
                .buttonStyle(VigilPrimaryButtonStyle(theme: theme))
            } else {
                Button("Pause & checkpoint") {
                    viewModel.requestPauseAndCheckpoint()
                }
                .buttonStyle(VigilPrimaryButtonStyle(theme: theme))
            }

            if viewModel.countdownSecondsRemaining == nil {
                Button("Sleep Mac") {
                    viewModel.triggerManualSleepCountdown()
                }
                .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
            }
        }
    }

    // MARK: - Helpers

    private func workspaceName(for path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? "Workspace" : name
    }

    private func elapsedString(since start: Date, until now: Date) -> String {
        let secs = max(0, Int(now.timeIntervalSince(start)))
        let mins = secs / 60
        let hrs = mins / 60
        if hrs > 0 {
            return String(format: "%dh %02dm", hrs, mins % 60)
        }
        return String(format: "%dm %02ds", mins, secs % 60)
    }

    private func sourceLabel(_ source: QuotaSource) -> String {
        switch source {
        case .autoErrorDetect: return "Error detect"
        case .synced: return "Synced"
        case .probe: return "Probe"
        case .exhausted: return "Exhausted"
        }
    }
}
