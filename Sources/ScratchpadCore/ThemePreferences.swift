import Foundation

/// Window chrome theme: the surrounding tabs, footer and settings window.
public enum ThemeMode: String, Codable, CaseIterable {
    case dark
    case light
    case system

    public var title: String {
        switch self {
        case .dark: return "深色"
        case .light: return "浅色"
        case .system: return "跟随系统"
        }
    }
}

public final class ThemePreferences {
    private let defaults: UserDefaults
    private let key = "themeMode"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var mode: ThemeMode {
        get {
            guard let raw = defaults.string(forKey: key) else { return .system }
            if let mode = ThemeMode(rawValue: raw) { return mode }
            // Older builds stored "default" and "eyeCare"; fold them into the three current modes.
            switch raw {
            case "eyeCare": return .light
            default: return .system
            }
        }
        set { defaults.set(newValue.rawValue, forKey: key) }
    }
}
