import Foundation

public final class NoteWindowPreferences {
    private let defaults: UserDefaults
    private let key = "notesAlwaysOnTop"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var alwaysOnTop: Bool {
        get { defaults.object(forKey: key) == nil || defaults.bool(forKey: key) }
        set { defaults.set(newValue, forKey: key) }
    }
}
