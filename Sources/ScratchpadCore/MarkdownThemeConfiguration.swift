import Foundation

public enum MarkdownThemeSelection: RawRepresentable, Codable, Hashable {
    case preset(MarkdownThemeID)
    case custom(UUID)

    public static let automatic = Self.preset(.auto)

    public init?(rawValue: String) {
        if let preset = MarkdownThemeID(rawValue: rawValue) {
            self = .preset(preset)
        } else if rawValue.hasPrefix("custom:"), let id = UUID(uuidString: String(rawValue.dropFirst(7))) {
            self = .custom(id)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .preset(let id): return id.rawValue
        case .custom(let id): return "custom:\(id.uuidString)"
        }
    }
}

public enum MarkdownColorRole: String, Codable, CaseIterable {
    case background, text, heading, link, bold, italic, quote, inlineCode, codeBackground

    public static func rgb(from input: String) -> UInt32? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? trimmed.dropFirst() : trimmed[...]
        guard digits.utf8.count == 6, digits.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return UInt32(digits, radix: 16)
    }
}

public struct CustomMarkdownTheme: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public let base: MarkdownThemeID
    public var colors: [MarkdownColorRole: UInt32]

    public var isDark: Bool { base.isDark == true }

    public init(id: UUID = UUID(), name: String, base: MarkdownThemeID, colors: [MarkdownColorRole: UInt32] = [:]) {
        self.id = id
        self.name = name
        self.base = base == .auto ? .xuanPaper : base
        self.colors = colors
    }
}

public struct MarkdownThemeConfiguration: Codable, Equatable {
    public private(set) var selection: MarkdownThemeSelection
    public private(set) var customThemes: [CustomMarkdownTheme] = []
    private var light: MarkdownThemeSelection = .preset(.xuanPaper)
    private var dark: MarkdownThemeSelection = .preset(.inkNight)

    public init(selection: MarkdownThemeSelection = .automatic) {
        self.selection = .automatic
        select(selection)
    }

    public func customTheme(_ id: UUID) -> CustomMarkdownTheme? {
        customThemes.first { $0.id == id }
    }

    public func choices(isDark: Bool) -> [MarkdownThemeSelection] {
        let presets = MarkdownThemeID.allCases.filter { $0.isDark == isDark }.map(MarkdownThemeSelection.preset)
        return presets + customThemes.filter { $0.isDark == isDark }.map { .custom($0.id) }
    }

    public func isDark(_ choice: MarkdownThemeSelection) -> Bool? {
        switch choice {
        case .preset(let preset): return preset.isDark
        case .custom(let id): return customTheme(id)?.isDark
        }
    }

    public func preferredTheme(isDark: Bool) -> MarkdownThemeSelection {
        let preferred = isDark ? dark : light
        return self.isDark(preferred) == isDark ? preferred : Self.defaultTheme(isDark: isDark)
    }

    public func effectiveTheme(isDark: Bool) -> MarkdownThemeSelection {
        self.isDark(selection) != nil ? selection : preferredTheme(isDark: isDark)
    }

    public mutating func select(_ choice: MarkdownThemeSelection) {
        selection = isDark(choice) == nil ? .automatic : choice
    }

    public mutating func setPreferredTheme(_ choice: MarkdownThemeSelection, isDark: Bool) {
        guard self.isDark(choice) == isDark else { return }
        if isDark { dark = choice } else { light = choice }
    }

    public mutating func save(_ theme: CustomMarkdownTheme) {
        if let index = customThemes.firstIndex(where: { $0.id == theme.id }) {
            customThemes[index] = theme
        } else {
            customThemes.append(theme)
        }
    }

    public mutating func remove(_ id: UUID) {
        let choice = MarkdownThemeSelection.custom(id)
        customThemes.removeAll { $0.id == id }
        if selection == choice { selection = .automatic }
        if light == choice { light = Self.defaultTheme(isDark: false) }
        if dark == choice { dark = Self.defaultTheme(isDark: true) }
    }

    private static func defaultTheme(isDark: Bool) -> MarkdownThemeSelection {
        .preset(isDark ? .inkNight : .xuanPaper)
    }
}
