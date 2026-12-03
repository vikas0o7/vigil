import SwiftUI
import VigilCore

public struct SettingsView: View {
    @ObservedObject public var viewModel: AppViewModel
    public let theme: VigilTheme

    public init(viewModel: AppViewModel, theme: VigilTheme) {
        self.viewModel = viewModel
        self.theme = theme
    }

    public var body: some View {
        VStack(spacing: 10) {
            thresholdsCard
            behaviorCard
            integrationCard
            footerRow
        }
    }

    // MARK: - Thresholds Card

    private var thresholdsCard: some View {
        VStack(spacing: 0) {
            stepperRow(
                title: "Battery sleep floor",
                valueText: "<= \(viewModel.config.batteryThresholdPct)%",
                canDecrement: viewModel.config.batteryThresholdPct > 5,
                canIncrement: viewModel.config.batteryThresholdPct < 50,
                onDecrement: { viewModel.updateConfig { $0.batteryThresholdPct = max(5, $0.batteryThresholdPct - 5) } },
                onIncrement: { viewModel.updateConfig { $0.batteryThresholdPct = min(50, $0.batteryThresholdPct + 5) } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Rectangle().fill(theme.hairline).frame(height: 1)

            toggleRow(
                title: "Only sleep on battery power",
                isOn: viewModel.config.batteryOnlyWhenUnplugged,
                onChange: { val in viewModel.updateConfig { $0.batteryOnlyWhenUnplugged = val } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            stepperRow(
                title: "5-hour quota cutoff",
                valueText: "< \(viewModel.config.fiveHourQuotaThresholdPct)%",
                canDecrement: viewModel.config.fiveHourQuotaThresholdPct > 0,
                canIncrement: viewModel.config.fiveHourQuotaThresholdPct < 50,
                onDecrement: { viewModel.updateConfig { $0.fiveHourQuotaThresholdPct = max(0, $0.fiveHourQuotaThresholdPct - 5) } },
                onIncrement: { viewModel.updateConfig { $0.fiveHourQuotaThresholdPct = min(50, $0.fiveHourQuotaThresholdPct + 5) } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Rectangle().fill(theme.hairline).frame(height: 1)

            stepperRow(
                title: "Weekly quota cutoff",
                valueText: "< \(viewModel.config.weeklyQuotaThresholdPct)%",
                canDecrement: viewModel.config.weeklyQuotaThresholdPct > 0,
                canIncrement: viewModel.config.weeklyQuotaThresholdPct < 50,
                onDecrement: { viewModel.updateConfig { $0.weeklyQuotaThresholdPct = max(0, $0.weeklyQuotaThresholdPct - 5) } },
                onIncrement: { viewModel.updateConfig { $0.weeklyQuotaThresholdPct = min(50, $0.weeklyQuotaThresholdPct + 5) } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .vigilCard(theme, padding: 0)
    }

    // MARK: - Behavior Card

    private var behaviorCard: some View {
        VStack(spacing: 0) {
            toggleRow(
                title: "Sleep automatically after pause",
                isOn: viewModel.config.autoSleepOnPause,
                onChange: { val in viewModel.updateConfig { $0.autoSleepOnPause = val } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            toggleRow(
                title: "Auto-inject checkpoint on resume",
                isOn: viewModel.config.autoInjectCheckpointOnResume,
                onChange: { val in viewModel.updateConfig { $0.autoInjectCheckpointOnResume = val } }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                Text("Pre-sleep countdown")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.ink)
                Spacer()
                HStack(spacing: 4) {
                    ForEach([0, 15, 30], id: \.self) { sec in
                        let selected = viewModel.config.sleepCountdownSeconds == sec
                        Button("\(sec)s") {
                            viewModel.updateConfig { $0.sleepCountdownSeconds = sec }
                        }
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(selected ? theme.accentInk : theme.muted)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                                .fill(selected ? theme.accent : theme.elevated)
                        )
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                Text("Appearance")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.ink)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(AppAppearance.allCases, id: \.self) { mode in
                        let selected = viewModel.config.appearance == mode
                        Button(mode.label) {
                            viewModel.updateConfig { $0.appearance = mode }
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(selected ? theme.accentInk : theme.muted)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                                .fill(selected ? theme.accent : theme.elevated)
                        )
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .vigilCard(theme, padding: 0)
    }

    // MARK: - Antigravity Integration Card

    private var integrationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Antigravity hooks & /pause skill")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                    Text(viewModel.installStatus.isFullyReady ? "Installed in ~/.gemini/config" : "Needs installation")
                        .font(.system(size: 11.5))
                        .foregroundStyle(viewModel.installStatus.isFullyReady ? theme.ok : theme.warn)
                }
                Spacer()
                Button(viewModel.installStatus.hooksInstalled ? "Reinstall" : "Install hooks") {
                    viewModel.installAntigravityHooks()
                }
                .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
            }

            Rectangle().fill(theme.hairline).frame(height: 1)

            VStack(alignment: .leading, spacing: 5) {
                Text("Quota probe command (optional)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.ink)

                HStack(spacing: 6) {
                    TextField(
                        "e.g. ~/.local/bin/quota-json",
                        text: Binding(
                            get: { viewModel.config.quotaProbeCommand },
                            set: { val in viewModel.updateConfig { $0.quotaProbeCommand = val } }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(theme.bg)
                    .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 1)
                    )

                    Button("Test") {
                        viewModel.testQuotaProbeCommand()
                    }
                    .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
                }

                if let status = viewModel.probeStatusText {
                    Text(status)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.muted)
                }
            }
        }
        .vigilCard(theme, padding: 12)
    }

    // MARK: - Footer

    private var footerRow: some View {
        HStack {
            Text("AgentVigil v1.0.0")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.muted)
            Spacer()
            Button("Quit AgentVigil") {
                viewModel.quitApp()
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(theme.muted)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Row Builders

    private func stepperRow(
        title: String,
        valueText: String,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.ink)
            Spacer()
            Text(valueText)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
                .frame(minWidth: 48, alignment: .trailing)

            HStack(spacing: 4) {
                Button("-") { onDecrement() }
                    .disabled(!canDecrement)
                    .frame(width: 24, height: 22)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 1)
                    )
                    .buttonStyle(.plain)

                Button("+") { onIncrement() }
                    .disabled(!canIncrement)
                    .frame(width: 24, height: 22)
                    .background(theme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                            .strokeBorder(theme.hairline, lineWidth: 1)
                    )
                    .buttonStyle(.plain)
            }
            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
        }
    }

    private func toggleRow(title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.ink)
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}
