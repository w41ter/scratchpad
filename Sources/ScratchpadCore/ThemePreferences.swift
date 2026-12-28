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

public enum NoteTabStyle: String, CaseIterable {
    case text
    case capsule

    public var title: String {
        switch self {
        case .text: return "文字"
        case .capsule: return "胶囊"
        }
    }
}

public enum NoteBarColorMode: String, CaseIterable {
    case application
    case footerFollowsEditor
    case barsFollowEditor

    public var title: String {
        switch self {
        case .application: return "跟随应用"
        case .footerFollowsEditor: return "仅底栏跟随编辑器"
        case .barsFollowEditor: return "上下栏跟随编辑器"
        }
    }
}

public final class ThemePreferences {
    private let defaults: UserDefaults
    private let key = "themeMode"
    private let tabStyleKey = "noteTabStyle"
    private let barColorModeKey = "noteBarColorMode"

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

    public var tabStyle: NoteTabStyle {
        get { defaults.string(forKey: tabStyleKey).flatMap(NoteTabStyle.init(rawValue:)) ?? .capsule }
        set { defaults.set(newValue.rawValue, forKey: tabStyleKey) }
    }

    public var barColorMode: NoteBarColorMode {
        get { defaults.string(forKey: barColorModeKey).flatMap(NoteBarColorMode.init(rawValue:)) ?? .application }
        set { defaults.set(newValue.rawValue, forKey: barColorModeKey) }
    }
}
