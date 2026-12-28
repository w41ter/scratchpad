import AppKit
import ScratchpadCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hotKey: GlobalHotKey?
    private var noteWindow: NoteWindowController?
    private var settingsWindow: SettingsWindowController?
    private let preferences = ShortcutPreferences()
    private let themePreferences = ThemePreferences()
    private let editorPreferences: EditorPreferences
    private let noteWindowPreferences = NoteWindowPreferences()
    private var showMenuItem: NSMenuItem?
    private var themeMenuItems: [NSMenuItem] = []
    private let markdownThemeMenus = NSHashTable<NSMenu>.weakObjects()

    init(editorPreferences: EditorPreferences = EditorPreferences()) {
        self.editorPreferences = editorPreferences
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = themePreferences.mode.windowAppearance
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(systemThemeDidChange),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil
        )
        setupApplicationMenu()
        setupStatusItem()
        let controller = NoteWindowController(
            store: NoteStore(), shortcut: preferences.shortcut, themeMode: themePreferences.mode,
            markdownThemes: editorPreferences.markdownThemes,
            editorLayout: editorPreferences.layout,
            tabStyle: themePreferences.tabStyle, barColorMode: themePreferences.barColorMode,
            alwaysOnTop: noteWindowPreferences.alwaysOnTop
        )
        noteWindow = controller
        controller.onOpenSettings = { [weak self] in self?.showSettings() }
        controller.showAndFocus()
        do {
            hotKey = try GlobalHotKey(shortcut: preferences.shortcut) { [weak self] in self?.toggleNote() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "全局快捷键不可用"
            alert.informativeText = "\(error.localizedDescription)\n仍可使用菜单栏图标打开笔记。"
            alert.addButton(withTitle: "知道了")
            if let window = controller.window { alert.beginSheetModal(for: window) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        noteWindow?.confirmQuit() == false ? .terminateCancel : .terminateNow
    }

    func applicationWillResignActive(_ notification: Notification) { noteWindow?.flushSave() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showNote()
        return false
    }

    @objc private func showNote() {
        settingsWindow?.window?.performClose(nil)
        noteWindow?.showAndFocus()
    }

    @objc private func toggleNote() {
        if settingsWindow?.window?.isVisible == true {
            showNote()
        } else {
            noteWindow?.handleShortcut()
        }
    }

    @objc func newTabFromMenu() {
        guard let noteWindow else { return }
        _ = noteWindow.addTab()
        noteWindow.showAndFocus()
    }

    @objc private func systemThemeDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.themePreferences.mode == .system else { return }
            self.applyThemeMode(self.themePreferences.mode, save: false)
        }
    }

    private func applyThemeMode(_ mode: ThemeMode, save: Bool = true) {
        if save { themePreferences.mode = mode }
        NSApp.appearance = mode.windowAppearance
        noteWindow?.updateTheme(mode: mode)
        settingsWindow?.updateTheme(mode: mode)
        syncThemeMenuStates(mode)
    }

    @objc func selectThemeFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = ThemeMode(rawValue: raw) else { return }
        applyThemeMode(mode)
    }

    private func syncThemeMenuStates(_ mode: ThemeMode) {
        for item in themeMenuItems {
            item.state = item.representedObject as? String == mode.rawValue ? .on : .off
        }
    }

    func makeThemeMenu() -> NSMenu {
        let menu = NSMenu(title: "应用外观")
        for mode in ThemeMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectThemeFromMenu(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.target = self
            themeMenuItems.append(item)
            menu.addItem(item)
        }
        syncThemeMenuStates(themePreferences.mode)
        return menu
    }

    private func applyMarkdownThemes(_ configuration: MarkdownThemeConfiguration) {
        editorPreferences.markdownThemes = configuration
        noteWindow?.updateMarkdownThemes(configuration)
        settingsWindow?.updateMarkdownThemes(configuration)
        for menu in markdownThemeMenus.allObjects { populateMarkdownThemeMenu(menu, configuration: configuration) }
    }

    @objc func selectMarkdownThemeFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let choice = MarkdownThemeSelection(rawValue: raw) else { return }
        var configuration = editorPreferences.markdownThemes
        configuration.select(choice)
        applyMarkdownThemes(configuration)
    }

    private func populateMarkdownThemeMenu(_ menu: NSMenu, configuration: MarkdownThemeConfiguration) {
        MarkdownTheme.populateMenu(menu, configuration: configuration, target: self,
                                   action: #selector(selectMarkdownThemeFromMenu(_:)))
    }

    func makeMarkdownThemeMenu() -> NSMenu {
        let menu = NSMenu(title: "编辑器配色")
        populateMarkdownThemeMenu(menu, configuration: editorPreferences.markdownThemes)
        markdownThemeMenus.add(menu)
        return menu
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                themeMode: themePreferences.mode,
                markdownThemes: editorPreferences.markdownThemes,
                editorLayout: editorPreferences.layout,
                onRecordingChange: { [weak self] recording in
                    guard let self else { return }
                    if recording { self.hotKey?.suspend() }
                    else {
                        do { try self.hotKey?.resume() }
                        catch { self.settingsWindow?.showError(error) }
                    }
                },
                onSave: { [weak self] shortcut in try self?.applyShortcut(shortcut) },
                onThemeChange: { [weak self] mode in self?.applyThemeMode(mode) },
                onMarkdownThemesChange: { [weak self] configuration in self?.applyMarkdownThemes(configuration) },
                onEditorLayoutChange: { [weak self] layout in
                    self?.editorPreferences.layout = layout
                    self?.noteWindow?.updateEditorLayout(layout)
                },
                onTabStyleChange: { [weak self] style in
                    self?.themePreferences.tabStyle = style
                    self?.noteWindow?.updateTabStyle(style)
                },
                onBarColorModeChange: { [weak self] mode in
                    self?.themePreferences.barColorMode = mode
                    self?.noteWindow?.updateBarColorMode(mode)
                },
                onAlwaysOnTopChange: { [weak self] enabled in
                    self?.noteWindowPreferences.alwaysOnTop = enabled
                    self?.noteWindow?.updateAlwaysOnTop(enabled: enabled)
                    if !enabled { self?.showNote() }
                }
            )
        }
        settingsWindow?.show(shortcut: preferences.shortcut, themeMode: themePreferences.mode,
                             markdownThemes: editorPreferences.markdownThemes,
                             tabStyle: themePreferences.tabStyle, barColorMode: themePreferences.barColorMode,
                             alwaysOnTop: noteWindowPreferences.alwaysOnTop)
    }

    private func applyShortcut(_ shortcut: KeyboardShortcut) throws {
        if let hotKey { try hotKey.update(to: shortcut) }
        else {
            hotKey = try GlobalHotKey(shortcut: shortcut) { [weak self] in self?.toggleNote() }
        }
        try preferences.save(shortcut)
        noteWindow?.updateShortcut(shortcut)
        showMenuItem?.title = "显示笔记   \(shortcut.display)"
        statusItem?.button?.toolTip = "scratchpad · \(shortcut.display)"
    }

    func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        let show = NSMenuItem(title: "显示笔记   \(preferences.shortcut.display)", action: #selector(showNote), keyEquivalent: "")
        show.target = self
        showMenuItem = show
        menu.addItem(show)
        let theme = NSMenuItem(title: "应用外观", action: nil, keyEquivalent: "")
        theme.submenu = makeThemeMenu()
        menu.addItem(theme)
        let markdownTheme = NSMenuItem(title: "编辑器配色", action: nil, keyEquivalent: "")
        markdownTheme.submenu = makeMarkdownThemeMenu()
        menu.addItem(markdownTheme)
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 scratchpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "scratchpad")
        item.button?.toolTip = "scratchpad · \(preferences.shortcut.display)"
        item.menu = makeStatusMenu()
        statusItem = item
    }

    private func setupApplicationMenu() {
        NSApp.mainMenu = makeApplicationMenu()
    }

    func makeApplicationMenu() -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "scratchpad")
        appMenu.addItem(NSMenuItem(title: "退出 scratchpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        menu.addItem(appItem)

        let settingsItem = NSMenuItem()
        let settingsMenu = NSMenu(title: "设置")
        let themeItem = NSMenuItem(title: "应用外观", action: nil, keyEquivalent: "")
        themeItem.submenu = makeThemeMenu()
        settingsMenu.addItem(themeItem)
        let markdownThemeItem = NSMenuItem(title: "编辑器配色", action: nil, keyEquivalent: "")
        markdownThemeItem.submenu = makeMarkdownThemeMenu()
        settingsMenu.addItem(markdownThemeItem)
        settingsMenu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        settingsMenu.addItem(settings)
        settingsItem.submenu = settingsMenu
        menu.addItem(settingsItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let newTab = NSMenuItem(title: "新建标签页", action: #selector(newTabFromMenu), keyEquivalent: "t")
        newTab.keyEquivalentModifierMask = [.command]
        newTab.target = self
        fileMenu.addItem(newTab)
        fileMenu.addItem(NSMenuItem(title: "保存", action: #selector(NoteWindowController.saveDocument(_:)), keyEquivalent: "s"))
        fileMenu.addItem(NSMenuItem(title: "隐藏窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        let undo = NSMenuItem(title: "撤销", action: #selector(undoEditing(_:)), keyEquivalent: "z")
        undo.target = self
        editMenu.addItem(undo)
        let redo = NSMenuItem(title: "重做", action: #selector(redoEditing(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        redo.target = self
        editMenu.addItem(redo)
        for (title, action, key) in [
            ("剪切", #selector(NSText.cut(_:)), "x"),
            ("复制", #selector(NSText.copy(_:)), "c"),
            ("粘贴", #selector(NSText.paste(_:)), "v"),
            ("全选", #selector(NSText.selectAll(_:)), "a")
        ] {
            editMenu.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
        }
        editItem.submenu = editMenu
        menu.addItem(editItem)
        return menu
    }

    private var activeUndoManager: UndoManager? {
        NSApp.keyWindow?.firstResponder?.undoManager
    }

    @objc func undoEditing(_ sender: Any?) { activeUndoManager?.undo() }
    @objc func redoEditing(_ sender: Any?) { activeUndoManager?.redo() }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoEditing(_:)): return activeUndoManager?.canUndo == true
        case #selector(redoEditing(_:)): return activeUndoManager?.canRedo == true
        default: return true
        }
    }
}
