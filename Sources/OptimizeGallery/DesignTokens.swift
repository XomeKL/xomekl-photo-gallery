import AppKit
import SwiftUI

enum DesignTokens {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 22
    }

    /// Pantone Color of the Year 2027: PANTONE 14-4812 Aqua Splash (#85CED1)
    static let aquaSplash = Color(red: 133.0 / 255.0, green: 206.0 / 255.0, blue: 209.0 / 255.0)

    /// Adaptive accessible accent derived from Aqua Splash.
    /// Light mode: #16706F (~5.1:1 on #ECECEC windowBackground, ~5.9:1 on white).
    /// Dark mode: #72C8CC (~8.6:1 on #1E1E1E).
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark {
            return NSColor(srgbRed: 114.0 / 255.0, green: 200.0 / 255.0, blue: 204.0 / 255.0, alpha: 1.0)
        } else {
            return NSColor(srgbRed: 22.0 / 255.0, green: 112.0 / 255.0, blue: 111.0 / 255.0, alpha: 1.0)
        }
    })

    static let softAccentFill = aquaSplash.opacity(0.18)
    static let windowBackground = Color(NSColor.windowBackgroundColor)
    static let subtleSurface = Color(NSColor.controlBackgroundColor).opacity(0.65)
    static let hairline = Color(NSColor.separatorColor)
    static let specularHighlight = Color.white.opacity(0.28)
}

private struct ThemeAccentKey: EnvironmentKey {
    static let defaultValue: Color = DesignTokens.accent
}

extension EnvironmentValues {
    var themeAccent: Color {
        get { self[ThemeAccentKey.self] }
        set { self[ThemeAccentKey.self] = newValue }
    }
}

// MARK: - Liquid Glass Surfaces

struct LiquidGlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = DesignTokens.Radius.lg
    var tint: Color? = nil
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            let baseGlass: Glass = {
                var glass = Glass.regular
                if let tint {
                    glass = glass.tint(tint)
                }
                if interactive {
                    glass = glass.interactive()
                }
                return glass
            }()
            content
                .glassEffect(baseGlass, in: .rect(cornerRadius: cornerRadius))
        } else {
            content
                .background {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .fill(tint.opacity(0.12))
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            DesignTokens.specularHighlight,
                                            DesignTokens.hairline
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        }
                        .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 4)
                }
        }
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color? = nil
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            let baseGlass: Glass = {
                var glass = Glass.regular
                if let tint {
                    glass = glass.tint(tint)
                }
                if interactive {
                    glass = glass.interactive()
                }
                return glass
            }()
            content
                .glassEffect(baseGlass, in: .capsule)
        } else {
            content
                .background {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                Capsule().fill(tint.opacity(0.16))
                            }
                        }
                        .overlay {
                            Capsule().strokeBorder(DesignTokens.hairline, lineWidth: 1)
                        }
                }
        }
    }
}

extension View {
    func liquidGlassSurface(
        cornerRadius: CGFloat = DesignTokens.Radius.lg,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    func liquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint, interactive: interactive))
    }

    @ViewBuilder
    func liquidGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Ambient Backdrop for Liquid Glass Refraction

struct LiquidGlassBackdrop: View {
    var theme: AppTheme = .liquidGlass
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            DesignTokens.windowBackground

            RadialGradient(
                colors: [
                    theme.glowPrimary.opacity(colorScheme == .dark ? 0.14 : 0.16),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )

            RadialGradient(
                colors: [
                    theme.accentColor.opacity(colorScheme == .dark ? 0.10 : 0.08),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 40,
                endRadius: 460
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Glass Section Card

struct CleanSection<Content: View>: View {
    let title: String
    let systemImage: String
    var showDivider: Bool = true
    var onHelp: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(spacing: DesignTokens.Space.xs) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(themeAccent)
                    .frame(width: 26, height: 26)
                    .background(themeAccent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if let onHelp {
                    Button(action: onHelp) {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Справка: \(title)")
                }
            }

            content()
        }
        .padding(DesignTokens.Space.md)
        .liquidGlassSurface(cornerRadius: DesignTokens.Radius.lg)
    }
}
