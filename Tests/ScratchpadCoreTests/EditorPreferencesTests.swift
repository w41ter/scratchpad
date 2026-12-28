import XCTest
@testable import ScratchpadCore

final class EditorPreferencesTests: XCTestCase {
    func testRemovedThemesFallBackToTheSameBrightness() throws {
        let suite = "EditorPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        defaults.set("celadon", forKey: "markdownTheme")
        XCTAssertEqual(preferences.markdownThemes.selection, .preset(.xuanPaper))
        defaults.set("lamplight", forKey: "markdownTheme")
        XCTAssertEqual(preferences.markdownThemes.selection, .preset(.inkNight))
    }

    func testMarkdownThemeDefaultsToAutoAndPersists() throws {
        let suite = "EditorPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        XCTAssertEqual(preferences.markdownThemes.selection, .automatic)
        for preset in [MarkdownThemeID.deepSea, .xuanPaper, .solarizedLight] {
            preferences.markdownThemes.select(.preset(preset))
            XCTAssertEqual(EditorPreferences(defaults: defaults).markdownThemes.selection, .preset(preset))
        }
    }

    func testCustomThemePersistsByIDAndDeletingItFallsBack() throws {
        let suite = "EditorPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        var theme = CustomMarkdownTheme(name: "我的浅色", base: .solarizedLight, colors: [.heading: 0x123456])
        let choice = MarkdownThemeSelection.custom(theme.id)
        XCTAssertEqual(MarkdownThemeSelection(rawValue: choice.rawValue), choice)

        var configuration = preferences.markdownThemes
        configuration.save(theme)
        configuration.setPreferredTheme(choice, isDark: false)
        configuration.setPreferredTheme(choice, isDark: true)
        configuration.select(choice)
        preferences.markdownThemes = configuration
        configuration = EditorPreferences(defaults: defaults).markdownThemes
        XCTAssertEqual(configuration.selection, choice)
        XCTAssertEqual(configuration.preferredTheme(isDark: false), choice)
        XCTAssertEqual(configuration.preferredTheme(isDark: true), .preset(.inkNight))
        XCTAssertEqual(configuration.customTheme(theme.id)?.colors, [.heading: 0x123456])

        theme.name = "浅色改名"
        configuration.save(theme)
        XCTAssertEqual(configuration.customThemes, [theme])
        XCTAssertEqual(configuration.preferredTheme(isDark: false), choice)
        configuration.remove(theme.id)
        preferences.markdownThemes = configuration
        XCTAssertEqual(preferences.markdownThemes.selection, .automatic)
        XCTAssertEqual(preferences.markdownThemes.effectiveTheme(isDark: false), .preset(.xuanPaper))
        XCTAssertTrue(preferences.markdownThemes.customThemes.isEmpty)
    }

    func testThemeColorsRequireSixHexDigits() {
        XCTAssertEqual(MarkdownColorRole.rgb(from: " #A1b2c3 "), 0xa1b2c3)
        XCTAssertEqual(MarkdownColorRole.rgb(from: "000000"), 0)
        for input in ["#fff", "#001122ff", "+abcd0", "#a1b2zz", "＃ffffff", ""] {
            XCTAssertNil(MarkdownColorRole.rgb(from: input), input)
        }
    }
    func testMarkdownThemeCatalog() {
        XCTAssertEqual(MarkdownThemeID.allCases, [.auto, .solarizedLight, .xuanPaper, .inkNight, .deepSea])
        XCTAssertNil(MarkdownThemeID.auto.isDark)
        XCTAssertEqual(MarkdownThemeID.solarizedLight.isDark, false)
        XCTAssertEqual(MarkdownThemeID.xuanPaper.isDark, false)
        XCTAssertEqual(MarkdownThemeID.inkNight.isDark, true)
        XCTAssertEqual(MarkdownThemeID.deepSea.isDark, true)
    }

    func testEditorLayoutDefaultsAndPersists() throws {
        let suite = "EditorLayoutTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        XCTAssertEqual(preferences.layout, EditorLayout(horizontalInset: .wide, fontSize: 15, lineSpacing: .standard))
        let customized = EditorLayout(horizontalInset: .compact, fontSize: 19, fontFamily: "Menlo", lineSpacing: .relaxed)
        preferences.layout = customized
        XCTAssertEqual(EditorPreferences(defaults: defaults).layout, customized)
        preferences.layout = .defaultValue
        XCTAssertEqual(EditorPreferences(defaults: defaults).layout, .defaultValue)
    }
}
