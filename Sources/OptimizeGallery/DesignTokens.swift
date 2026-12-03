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
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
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
    static let hairline = Color.primary.opacity(0.08)
}

struct CleanSection<Content: View>: View {
    let title: String
    let systemImage: String
    var showDivider: Bool = true
    var onHelp: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(spacing: DesignTokens.Space.xs) {
                Label(title, systemImage: systemImage)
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

            if showDivider {
                Divider()
                    .padding(.top, DesignTokens.Space.xs)
            }
        }
    }
}
