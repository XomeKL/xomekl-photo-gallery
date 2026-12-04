import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case liquidGlass
    case proDarkStudio
    case minimalLight
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass:
            return "Apple Liquid Glass"
        case .proDarkStudio:
            return "Pro Dark Studio"
        case .minimalLight:
            return "Ультра-минимализм"
        case .system:
            return "Системная"
        }
    }

    var subtitle: String {
        switch self {
        case .liquidGlass:
            return "Полупрозрачные стеклянные поверхности и акцент Aqua Splash"
        case .proDarkStudio:
            return "Тёмная студийная палитра с тёплым янтарным акцентом"
        case .minimalLight:
            return "Светлая воздушная палитра с графитовым акцентом"
        case .system:
            return "Адаптация под светлую или тёмную тему macOS"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .liquidGlass, .system:
            return nil
        case .proDarkStudio:
            return .dark
        case .minimalLight:
            return .light
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .liquidGlass, .system:
            return nil
        case .proDarkStudio:
            return NSAppearance(named: .darkAqua)
        case .minimalLight:
            return NSAppearance(named: .aqua)
        }
    }

    var accentColor: Color {
        switch self {
        case .liquidGlass, .system:
            return DesignTokens.accent
        case .proDarkStudio:
            return Color(red: 245.0 / 255.0, green: 166.0 / 255.0, blue: 35.0 / 255.0)
        case .minimalLight:
            return Color(red: 52.0 / 255.0, green: 68.0 / 255.0, blue: 84.0 / 255.0)
        }
    }

    var glowPrimary: Color {
        switch self {
        case .liquidGlass:
            return DesignTokens.aquaSplash
        case .proDarkStudio:
            return Color(red: 245.0 / 255.0, green: 166.0 / 255.0, blue: 35.0 / 255.0)
        case .minimalLight:
            return Color(red: 180.0 / 255.0, green: 196.0 / 255.0, blue: 212.0 / 255.0)
        case .system:
            return DesignTokens.aquaSplash.opacity(0.6)
        }
    }

    var previewBackground: Color {
        switch self {
        case .liquidGlass:
            return Color(red: 0.12, green: 0.16, blue: 0.18)
        case .proDarkStudio:
            return Color(red: 0.08, green: 0.08, blue: 0.10)
        case .minimalLight:
            return Color(red: 0.95, green: 0.96, blue: 0.97)
        case .system:
            return Color(NSColor.windowBackgroundColor)
        }
    }
}

@MainActor
final class ThemeManager: ObservableObject {
    private static let storageKey = "selectedAppTheme"
    private let defaults: UserDefaults

    @Published var currentTheme: AppTheme {
        didSet {
            guard oldValue != currentTheme else { return }
            defaults.set(currentTheme.rawValue, forKey: Self.storageKey)
            NSApp?.appearance = currentTheme.nsAppearance
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let raw = defaults.string(forKey: Self.storageKey) ?? AppTheme.liquidGlass.rawValue
        let initial = AppTheme(rawValue: raw) ?? .liquidGlass
        self.currentTheme = initial
        NSApp?.appearance = initial.nsAppearance
    }
}
