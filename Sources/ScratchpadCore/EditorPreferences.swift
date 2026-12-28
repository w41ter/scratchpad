import Foundation

public enum MarkdownThemeID: String, Codable, CaseIterable {
    case auto
    case solarizedLight, xuanPaper
    case inkNight, deepSea

    public var title: String {
        switch self {
        case .auto: return "跟随外观"
        case .solarizedLight: return "经典浅色"
        case .xuanPaper: return "宣纸"
        case .inkNight: return "墨夜"
        case .deepSea: return "沧海"
        }
    }

    public var menuTitle: String {
        switch self {
        case .auto: return title
        case .solarizedLight: return "\(title) · Solarized Light"
        case .xuanPaper: return "\(title) · Xuan Paper"
        case .inkNight: return "\(title) · Ink Night"
        case .deepSea: return "\(title) · Deep Sea"
        }
    }

    /// A nil value means the palette follows the window appearance.
    public var isDark: Bool? {
        switch self {
        case .auto: return nil
        case .solarizedLight, .xuanPaper: return false
        case .inkNight, .deepSea: return true
        }
    }
}

public final class EditorPreferences {
    private let defaults: UserDefaults
    private let markdownThemeKey = "markdownTheme"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var markdownTheme: MarkdownThemeID {
        get {
            guard let raw = defaults.string(forKey: markdownThemeKey) else { return .auto }
            if let theme = MarkdownThemeID(rawValue: raw) { return theme }
            switch raw {
            case "snow", "mist", "lilac", "rouge", "celadon", "letter": return .xuanPaper
            case "rime", "dusk", "pine", "lacquer", "lamplight": return .inkNight
            default: return .auto
            }
        }
        set { defaults.set(newValue.rawValue, forKey: markdownThemeKey) }
    }
}
