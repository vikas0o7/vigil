import SwiftUI
import VigilCore

public struct PopoverRootView: View {
    @ObservedObject public var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemScheme
    @State private var expandedQuotaRow: QuotaRowKind?

    public init(viewModel: AppViewModel, initialExpandedQuota: QuotaRowKind? = nil) {
        self.viewModel = viewModel
        self._expandedQuotaRow = State(initialValue: initialExpandedQuota)
    }

    private var effectiveScheme: ColorScheme {
        switch viewModel.config.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var theme: VigilTheme {
        VigilTheme(colorScheme: effectiveScheme)
    }

    public var body: some View {
        VStack(spacing: 12) {
            headerBar

            if let banner = activeBanner {
                bannerView(banner)
            }

            if viewModel.selectedTab == .monitor {
                MonitorView(
                    viewModel: viewModel,
                    theme: theme,
                    expandedQuotaRow: $expandedQuotaRow
                )
            } else {
                SettingsView(viewModel: viewModel, theme: theme)
            }
        }
        .padding(14)
        .frame(width: 368)
        .background(theme.bg)
        .foregroundStyle(theme.ink)
        .preferredColorScheme(viewModel.config.appearance == .system ? nil : effectiveScheme)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            VigilMark(ink: theme.ink, accent: theme.accent, isAwake: viewModel.isKeepingAwake)

            Text("AgentVigil")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.ink)

            statusBadge

            Spacer(minLength: 4)

            // Sharp segmented switcher
            HStack(spacing: 2) {
                ForEach(PopoverTab.allCases, id: \.self) { tab in
                    let isSelected = viewModel.selectedTab == tab
                    Button {
                        withAnimation(.easeOut(duration: 0.12)) {
                            viewModel.selectedTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11.5, weight: .medium))
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isSelected ? theme.ink : theme.muted)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                                    .fill(isSelected ? theme.bg : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                                    .strokeBorder(isSelected ? theme.hairline : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var statusBadge: some View {
        let dotColor: Color
        if viewModel.countdownSecondsRemaining != nil {
            dotColor = theme.danger
        } else if viewModel.state.manualPauseRequested || viewModel.primarySession?.checkpointRequestedAt != nil {
            dotColor = theme.warn
        } else if viewModel.isKeepingAwake {
            dotColor = theme.ok
        } else {
            dotColor = theme.muted.opacity(0.6)
        }

        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(viewModel.statusPillTitle)
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(theme.muted)
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Contextual Banner

    private enum BannerContent {
        case countdown(seconds: Int, reason: String)
        case hooksMissing
        case pausing(reason: String)
        case notice(String)
    }

    private var activeBanner: BannerContent? {
        if let remaining = viewModel.countdownSecondsRemaining, let pending = viewModel.state.pendingSleep {
            return .countdown(seconds: remaining, reason: pending.reason)
        }
        if !viewModel.installStatus.hooksInstalled || !viewModel.installStatus.pauseSkillInstalled {
            return .hooksMissing
        }
        if viewModel.state.manualPauseRequested || viewModel.primarySession?.checkpointRequestedAt != nil {
            let reason = viewModel.primarySession?.pauseReason ?? viewModel.state.manualPauseReason ?? "Pause requested"
            return .pausing(reason: reason)
        }
        if let notice = viewModel.bannerNotice {
            return .notice(notice)
        }
        return nil
    }

    @ViewBuilder
    private func bannerView(_ content: BannerContent) -> some View {
        switch content {
        case let .countdown(seconds, reason):
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleeping in \(seconds)s")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.danger)
                    Text(reason)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("Cancel sleep") {
                    viewModel.cancelPauseAndSleep()
                }
                .buttonStyle(VigilPrimaryButtonStyle(theme: theme))
            }
            .padding(10)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous)
                    .strokeBorder(theme.danger.opacity(0.55), lineWidth: 1)
            )

        case .hooksMissing:
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Antigravity hooks not installed")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                    Text("Connect SessionStart, PreInvocation, and /pause.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Button("Install hooks") {
                    viewModel.installAntigravityHooks()
                }
                .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
            }
            .padding(10)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous)
                    .strokeBorder(theme.warn.opacity(0.55), lineWidth: 1)
            )

        case let .pausing(reason):
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Checkpoint requested")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.warn)
                    Text(reason)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("Resume") {
                    viewModel.cancelPauseAndSleep()
                }
                .buttonStyle(VigilSecondaryButtonStyle(theme: theme))
            }
            .padding(10)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous)
                    .strokeBorder(theme.warn.opacity(0.45), lineWidth: 1)
            )

        case let .notice(msg):
            HStack(spacing: 8) {
                Text(msg)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.ink)
                Spacer()
                Button("Dismiss") {
                    viewModel.bannerNotice = nil
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.accent)
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusMd, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
        }
    }
}
