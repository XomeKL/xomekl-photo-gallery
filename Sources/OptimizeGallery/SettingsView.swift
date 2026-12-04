import SwiftUI

struct SettingsView: View {
    @ObservedObject var themeManager: ThemeManager

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
                Text("Оформление")
                    .font(.title3.weight(.semibold))
                Text("Выберите визуальную тему интерфейса OptimizeGallery.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: DesignTokens.Space.sm) {
                ForEach(AppTheme.allCases) { theme in
                    ThemeOptionRow(
                        theme: theme,
                        isSelected: themeManager.currentTheme == theme,
                        onSelect: {
                            themeManager.currentTheme = theme
                        }
                    )
                }
            }

            Spacer()
        }
        .padding(DesignTokens.Space.lg)
        .frame(width: 480, height: 390)
        .background(LiquidGlassBackdrop(theme: themeManager.currentTheme))
        .preferredColorScheme(themeManager.currentTheme.preferredColorScheme)
        .tint(themeManager.currentTheme.accentColor)
        .environment(\.themeAccent, themeManager.currentTheme.accentColor)
    }
}

private struct ThemeOptionRow: View {
    let theme: AppTheme
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: DesignTokens.Space.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.previewBackground)
                        .frame(width: 44, height: 34)
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        }

                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 14, height: 14)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(theme.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? theme.accentColor : Color.secondary.opacity(0.45))
            }
            .padding(DesignTokens.Space.sm)
            .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.title)
        .accessibilityValue(isSelected ? "Выбрано" : "Не выбрано")
        .liquidGlassSurface(
            cornerRadius: DesignTokens.Radius.md,
            tint: isSelected ? theme.accentColor.opacity(0.18) : nil,
            interactive: true
        )
    }
}
