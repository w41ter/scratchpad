import XCTest
@testable import ScratchpadCore

final class EditorPreferencesTests: XCTestCase {
    func testRemovedThemesFallBackToTheSameBrightness() throws {
        let suite = "EditorPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        defaults.set("celadon", forKey: "markdownTheme")
        XCTAssertEqual(preferences.markdownTheme, .xuanPaper)
        defaults.set("lamplight", forKey: "markdownTheme")
        XCTAssertEqual(preferences.markdownTheme, .inkNight)
    }

    func testMarkdownThemeDefaultsToAutoAndPersists() throws {
        let suite = "EditorPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        XCTAssertEqual(preferences.markdownTheme, .auto)
        preferences.markdownTheme = .deepSea
        XCTAssertEqual(EditorPreferences(defaults: defaults).markdownTheme, .deepSea)
        preferences.markdownTheme = .xuanPaper
        XCTAssertEqual(EditorPreferences(defaults: defaults).markdownTheme, .xuanPaper)
        preferences.markdownTheme = .solarizedLight
        XCTAssertEqual(EditorPreferences(defaults: defaults).markdownTheme, .solarizedLight)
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
