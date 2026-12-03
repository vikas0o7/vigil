import SwiftUI

// MARK: - design-taste-frontend Tokens (Sheet & Biro Light / x.ai Dark)

public struct VigilTheme {
    public let colorScheme: ColorScheme

    public var isDark: Bool { colorScheme == .dark }

    public var bg: Color {
        isDark ? Color(hex: 0x070708) : Color(hex: 0xFFFFFF)
    }

    public var surface: Color {
        isDark ? Color(hex: 0x151517) : Color(hex: 0xF4F4F4)
    }

    public var elevated: Color {
        isDark ? Color(hex: 0x1C1D20) : Color(hex: 0xEAEAEA)
    }

    public var ink: Color {
        isDark ? Color(hex: 0xF2F2F0) : Color(hex: 0x111111)
    }

    public var muted: Color {
        isDark ? Color(hex: 0x8E8E93) : Color(hex: 0x6B6B6B)
    }

    public var hairline: Color {
        isDark ? Color.white.opacity(0.11) : Color(hex: 0x111111).opacity(0.12)
    }

    public var topHighlight: Color {
        isDark ? Color.white.opacity(0.06) : Color.clear
    }

    // Cobalt / Biro Blue — never violet or lavender
    public var accent: Color {
        isDark ? Color(hex: 0x3B76F6) : Color(hex: 0x1A4BE0)
    }

    public var accentInk: Color {
        Color.white
    }

    public var ok: Color {
        isDark ? Color(hex: 0x22C55E) : Color(hex: 0x0F7D45)
    }

    public var warn: Color {
        isDark ? Color(hex: 0xEAB308) : Color(hex: 0xB45309)
    }

    public var danger: Color {
        isDark ? Color(hex: 0xEF4444) : Color(hex: 0xC81E1E)
    }

    public var trackBg: Color {
        isDark ? Color.white.opacity(0.09) : Color(hex: 0x111111).opacity(0.10)
    }

    public static let radiusLg: CGFloat = 8
    public static let radiusMd: CGFloat = 6
    public static let radiusSm: CGFloat = 4
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - Custom Brand Mark

/// Minimalist sharp geometric vigil mark (no emoji or generic SF symbol).
public struct VigilMark: View {
    public let ink: Color
    public let accent: Color
    public let isAwake: Bool

    public init(ink: Color, accent: Color, isAwake: Bool) {
        self.ink = ink
        self.accent = accent
        self.isAwake = isAwake
    }

    public var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            // Outer chamfered vigil aperture
            var outer = Path()
            outer.move(to: CGPoint(x: w * 0.12, y: h * 0.5))
            outer.addLine(to: CGPoint(x: w * 0.34, y: h * 0.18))
            outer.addLine(to: CGPoint(x: w * 0.66, y: h * 0.18))
            outer.addLine(to: CGPoint(x: w * 0.88, y: h * 0.5))
            outer.addLine(to: CGPoint(x: w * 0.66, y: h * 0.82))
            outer.addLine(to: CGPoint(x: w * 0.34, y: h * 0.82))
            outer.closeSubpath()

            ctx.stroke(outer, with: .color(ink), lineWidth: 1.5)

            // Center pulse core
            let coreSize: CGFloat = 4.5
            let coreRect = CGRect(
                x: (w - coreSize) / 2,
                y: (h - coreSize) / 2,
                width: coreSize,
                height: coreSize
            )
            ctx.fill(Path(roundedRect: coreRect, cornerRadius: 1), with: .color(isAwake ? accent : ink.opacity(0.45)))
        }
        .frame(width: 18, height: 18)
    }
}

// MARK: - Card & Button Primitives

public struct VigilCardModifier: ViewModifier {
    let theme: VigilTheme
    let padding: CGFloat

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: VigilTheme.radiusLg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: VigilTheme.radiusLg, style: .continuous)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
            .overlay(alignment: .top) {
                if theme.isDark {
                    Rectangle()
                        .fill(theme.topHighlight)
                        .frame(height: 1)
                        .padding(.horizontal, 6)
                }
            }
    }
}

extension View {
    public func vigilCard(_ theme: VigilTheme, padding: CGFloat = 12) -> some View {
        modifier(VigilCardModifier(theme: theme, padding: padding))
    }
}

public struct VigilPrimaryButtonStyle: ButtonStyle {
    let theme: VigilTheme

    public func makeBody(configuration: Configuration) -> some View {
        VigilPrimaryButtonBody(configuration: configuration, theme: theme)
    }

    private struct VigilPrimaryButtonBody: View {
        let configuration: Configuration
        let theme: VigilTheme
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.accentInk)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                        .fill(theme.accent.opacity(configuration.isPressed ? 0.84 : (isHovering ? 0.92 : 1.0)))
                )
                .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .onHover { isHovering = $0 }
        }
    }
}

public struct VigilSecondaryButtonStyle: ButtonStyle {
    let theme: VigilTheme
    var destructive: Bool = false

    public func makeBody(configuration: Configuration) -> some View {
        VigilSecondaryButtonBody(configuration: configuration, theme: theme, destructive: destructive)
    }

    private struct VigilSecondaryButtonBody: View {
        let configuration: Configuration
        let theme: VigilTheme
        let destructive: Bool
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(destructive ? theme.danger : theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                        .fill(isHovering ? theme.elevated : theme.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                        .strokeBorder(destructive ? theme.danger.opacity(0.45) : theme.hairline, lineWidth: 1)
                )
                .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .onHover { isHovering = $0 }
        }
    }
}

public struct VigilSwitch: View {
    @Binding public var isOn: Bool
    public let theme: VigilTheme

    public init(isOn: Binding<Bool>, theme: VigilTheme) {
        self._isOn = isOn
        self.theme = theme
    }

    public var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.12)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                    .fill(isOn ? theme.accent : theme.trackBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: VigilTheme.radiusSm, style: .continuous)
                            .strokeBorder(isOn ? Color.clear : theme.hairline, lineWidth: 1)
                    )
                    .frame(width: 34, height: 18)

                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .padding(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}
