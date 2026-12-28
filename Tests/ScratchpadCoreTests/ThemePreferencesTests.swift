import XCTest
@testable import ScratchpadCore

final class ThemePreferencesTests: XCTestCase {
    func testDefaultsToSystemAndPersistsMode() throws {
        let suite = "ThemePreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ThemePreferences(defaults: defaults)
        XCTAssertEqual(preferences.mode, .system)
        preferences.mode = .dark
        XCTAssertEqual(ThemePreferences(defaults: defaults).mode, .dark)
        preferences.mode = .light
        XCTAssertEqual(ThemePreferences(defaults: defaults).mode, .light)
        preferences.mode = .system
        XCTAssertEqual(ThemePreferences(defaults: defaults).mode, .system)
        XCTAssertEqual(ThemeMode.allCases.map(\.title), ["深色", "浅色", "跟随系统"])
    }

    func testLegacyStoredModesMigrateToCurrentCatalog() throws {
        let suite = "ThemePreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ThemePreferences(defaults: defaults)
        defaults.set("default", forKey: "themeMode")
        XCTAssertEqual(preferences.mode, .system)
        defaults.set("eyeCare", forKey: "themeMode")
        XCTAssertEqual(preferences.mode, .light)
        defaults.set("unknown", forKey: "themeMode")
        XCTAssertEqual(preferences.mode, .system)
    }

    func testNoteAppearanceDefaultsToExistingStyleAndPersistsIndependently() throws {
        let suite = "ThemePreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ThemePreferences(defaults: defaults)
        XCTAssertEqual(preferences.tabStyle, .capsule)
        XCTAssertEqual(preferences.barColorMode, .application)

        preferences.tabStyle = .text
        for mode in NoteBarColorMode.allCases {
            preferences.barColorMode = mode
            let reloaded = ThemePreferences(defaults: defaults)
            XCTAssertEqual(reloaded.tabStyle, .text)
            XCTAssertEqual(reloaded.barColorMode, mode)
        }

        defaults.set("unknown", forKey: "noteTabStyle")
        defaults.set("unknown", forKey: "noteBarColorMode")
        XCTAssertEqual(preferences.tabStyle, .capsule)
        XCTAssertEqual(preferences.barColorMode, .application)
    }
}
