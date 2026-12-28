import XCTest
@testable import ScratchpadCore

final class NoteWindowPreferencesTests: XCTestCase {
    func testAlwaysOnTopDefaultsToEnabledAndPersistsChanges() throws {
        let suite = "NoteWindowPreferencesTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = NoteWindowPreferences(defaults: defaults)
        XCTAssertTrue(preferences.alwaysOnTop)
        preferences.alwaysOnTop = false
        XCTAssertFalse(NoteWindowPreferences(defaults: defaults).alwaysOnTop)
        preferences.alwaysOnTop = true
        XCTAssertTrue(NoteWindowPreferences(defaults: defaults).alwaysOnTop)
    }
}
