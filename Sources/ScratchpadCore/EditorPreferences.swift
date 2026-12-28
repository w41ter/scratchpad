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

public struct EditorLayout: Equatable {
    public enum HorizontalInset: Int, CaseIterable {
        case compact = 12
        case medium = 20
        case wide = 28

        public var title: String {
            switch self {
            case .compact: return "紧凑 · 12 pt"
            case .medium: return "适中 · 20 pt"
            case .wide: return "宽松 · 28 pt"
            }
        }
    }

    public enum LineSpacing: Int, CaseIterable {
        case compact = 3
        case standard = 6
        case relaxed = 9

        public var title: String {
            switch self {
            case .compact: return "紧凑 · 3 pt"
            case .standard: return "标准 · 6 pt"
            case .relaxed: return "宽松 · 9 pt"
            }
        }
    }

    public static let fontSizes = 10...32
    public static let defaultValue = EditorLayout()

    public let horizontalInset: HorizontalInset
    public let fontSize: Int
    public let fontFamily: String?
    public let lineSpacing: LineSpacing

    public init(horizontalInset: HorizontalInset = .wide, fontSize: Int = 15,
                fontFamily: String? = nil, lineSpacing: LineSpacing = .standard) {
        self.horizontalInset = horizontalInset
        self.fontSize = min(Self.fontSizes.upperBound, max(Self.fontSizes.lowerBound, fontSize))
        self.fontFamily = fontFamily
        self.lineSpacing = lineSpacing
    }
}

public final class EditorPreferences {
    private let defaults: UserDefaults
    private let markdownThemeKey = "markdownTheme"
    private let markdownThemesKey = "markdownThemes"
    private let layoutKey = "editorLayout"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var markdownThemes: MarkdownThemeConfiguration {
        get {
            if let data = defaults.data(forKey: markdownThemesKey),
               var configuration = try? JSONDecoder().decode(MarkdownThemeConfiguration.self, from: data) {
                configuration.select(configuration.selection)
                return configuration
            }
            return MarkdownThemeConfiguration(selection: .preset(legacyMarkdownTheme))
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: markdownThemesKey)
            }
        }
    }

    private var legacyMarkdownTheme: MarkdownThemeID {
        guard let raw = defaults.string(forKey: markdownThemeKey) else { return .auto }
        if let theme = MarkdownThemeID(rawValue: raw) { return theme }
        switch raw {
        case "snow", "mist", "lilac", "rouge", "celadon", "letter": return .xuanPaper
        case "rime", "dusk", "pine", "lacquer", "lamplight": return .inkNight
        default: return .auto
        }
    }

    public var layout: EditorLayout {
        get {
            let stored = defaults.dictionary(forKey: layoutKey)
            return EditorLayout(
                horizontalInset: (stored?["horizontalInset"] as? Int)
                    .flatMap(EditorLayout.HorizontalInset.init(rawValue:)) ?? .wide,
                fontSize: stored?["fontSize"] as? Int ?? EditorLayout.defaultValue.fontSize,
                fontFamily: stored?["fontFamily"] as? String,
                lineSpacing: (stored?["lineSpacing"] as? Int)
                    .flatMap(EditorLayout.LineSpacing.init(rawValue:)) ?? .standard
            )
        }
        set {
            var stored: [String: Any] = [
                "horizontalInset": newValue.horizontalInset.rawValue,
                "fontSize": newValue.fontSize,
                "lineSpacing": newValue.lineSpacing.rawValue
            ]
            stored["fontFamily"] = newValue.fontFamily
            defaults.set(stored, forKey: layoutKey)
        }
    }
}
