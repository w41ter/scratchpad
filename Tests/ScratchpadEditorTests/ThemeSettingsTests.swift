import AppKit
import ScratchpadCore
import XCTest
@testable import Scratchpad

final class ThemeSettingsTests: XCTestCase {
    private var directory: URL!
    private var store: NoteStore!
    private var frameNames: Set<String> = []

    override func setUpWithError() throws {
        _ = NSApplication.shared
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = NoteStore(directory: directory)
    }

    override func tearDownWithError() throws {
        frameNames.forEach { NSWindow.removeFrame(usingName: $0) }
        if let directory, FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testDarkModeColorsEditorChromeAndSwitchesLive() throws {
        let controller = makeController(themeMode: .dark)
        controller.showAndFocus()
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let darkMarkdown = MarkdownTheme.resolve(.auto, isDarkApp: true)
        XCTAssertEqual(window.appearance?.name, .darkAqua)
        XCTAssertEqual(window.backgroundColor, AppTheme.dark.background)
        XCTAssertEqual(editor.backgroundColor, darkMarkdown.background)
        XCTAssertEqual(editor.textColor, darkMarkdown.text)
        XCTAssertEqual(root.layer?.backgroundColor, AppTheme.dark.background.cgColor)

        editor.string = "# 标题"
        editor.normalizeTextStyle()
        editor.refreshHighlighting()
        func color(_ index: Int) -> NSColor? {
            editor.layoutManager?.temporaryAttributes(
                atCharacterIndex: index, effectiveRange: nil)[.foregroundColor] as? NSColor
        }
        XCTAssertEqual(color(0), darkMarkdown.muted)
        XCTAssertEqual(color(2), darkMarkdown.text)

        controller.updateTheme(mode: .light)
        root.layoutSubtreeIfNeeded()
        let updated = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let lightMarkdown = MarkdownTheme.resolve(.auto, isDarkApp: false)
        XCTAssertTrue(updated === editor)
        XCTAssertEqual(window.appearance?.name, .aqua)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        XCTAssertEqual(updated.backgroundColor, lightMarkdown.background)
        XCTAssertEqual(updated.textColor, lightMarkdown.text)
        XCTAssertEqual(root.layer?.backgroundColor, AppTheme.light.background.cgColor)
        XCTAssertEqual(color(0), lightMarkdown.muted)
        XCTAssertEqual(color(2), lightMarkdown.text)
    }

    func testSettingsThemeTabsAndMarkdownCardsNotifyAndRefresh() throws {
        var selectedModes: [ThemeMode] = []
        var selectedMarkdown: [MarkdownThemeID] = []
        let controller = SettingsWindowController(
            themeMode: .light,
            markdownTheme: .xuanPaper,
            onRecordingChange: { _ in },
            onSave: { _ in },
            onThemeChange: { selectedModes.append($0) },
            onMarkdownThemeChange: { selectedMarkdown.append($0) }
        )
        let window = try XCTUnwrap(controller.window)
        let appearanceButtons = controller.themeTabs.buttons
        XCTAssertEqual(appearanceButtons.map(\.title), ["深色", "浅色", "跟随系统"])
        XCTAssertEqual(appearanceButtons.map(\.state), [.off, .on, .off])
        appearanceButtons[0].performClick(nil)
        XCTAssertEqual(selectedModes, [.dark])
        XCTAssertEqual(appearanceButtons.map(\.state), [.on, .off, .off])
        XCTAssertEqual(window.appearance?.name, .darkAqua)
        XCTAssertEqual(window.backgroundColor, AppTheme.dark.background)
        appearanceButtons[2].performClick(nil)
        XCTAssertEqual(selectedModes, [.dark, .system])
        XCTAssertNil(window.appearance)
        XCTAssertEqual(window.backgroundColor, AppTheme.resolve(mode: .system).background)

        XCTAssertEqual(controller.themeCards.count, MarkdownThemeID.allCases.count - 1)
        XCTAssertEqual(controller.themeCards[.xuanPaper]?.state, .on)
        let deepSea = try XCTUnwrap(controller.themeCards[.deepSea])
        deepSea.performClick(nil)
        XCTAssertEqual(selectedMarkdown, [.deepSea])
        controller.updateMarkdownTheme(.xuanPaper)
        XCTAssertEqual(controller.themeCards[.xuanPaper]?.state, .on)
        XCTAssertEqual(deepSea.state, .off)
        controller.updateTheme(mode: .light)
        XCTAssertEqual(window.appearance?.name, .aqua)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        controller.updateTheme(mode: .dark)
        XCTAssertEqual(window.appearance?.name, .darkAqua)
    }

    func testSettingsAndStatusMenusProvideThreeModesAndInkoraMarkdownThemes() throws {
        let delegate = AppDelegate()
        let appMenu = delegate.makeApplicationMenu()
        let settingsMenu = try XCTUnwrap(appMenu.items.compactMap(\.submenu).first { $0.title == "设置" })
        let themeItem = try XCTUnwrap(settingsMenu.items.first { $0.title == "应用外观" })
        let appThemeItems = try XCTUnwrap(themeItem.submenu?.items)
        XCTAssertEqual(appThemeItems.map(\.title), ["深色", "浅色", "跟随系统"])
        XCTAssertTrue(appThemeItems.allSatisfy { $0.target === delegate })
        XCTAssertEqual(appThemeItems.filter { $0.state == .on }.count, 1)

        let markdownItem = try XCTUnwrap(settingsMenu.items.first { $0.title == "编辑器配色" })
        let appMarkdownItems = try XCTUnwrap(markdownItem.submenu?.items).filter { $0.representedObject != nil }
        XCTAssertEqual(appMarkdownItems.count, MarkdownThemeID.allCases.count)
        XCTAssertEqual(Array(appMarkdownItems.prefix(3).map(\.title)), ["跟随外观", "经典浅色 · Solarized Light", "宣纸 · Xuan Paper"])
        XCTAssertEqual(appMarkdownItems.last?.title, "沧海 · Deep Sea")
        XCTAssertTrue(appMarkdownItems.allSatisfy { $0.target === delegate })
        XCTAssertEqual(appMarkdownItems.filter { $0.state == .on }.count, 1)

        let statusMenu = delegate.makeStatusMenu()
        let statusTheme = try XCTUnwrap(statusMenu.items.first { $0.title == "应用外观" })
        XCTAssertEqual(statusTheme.submenu?.items.map(\.title), ["深色", "浅色", "跟随系统"])
        let darkItem = try XCTUnwrap(statusTheme.submenu?.items.first { $0.title == "深色" })
        delegate.selectThemeFromMenu(darkItem)
        XCTAssertEqual(statusTheme.submenu?.items.filter { $0.state == .on }.map(\.title), ["深色"])

        let statusMarkdown = try XCTUnwrap(statusMenu.items.first { $0.title == "编辑器配色" })
        let deepSea = try XCTUnwrap(statusMarkdown.submenu?.items.last)
        delegate.selectMarkdownThemeFromMenu(deepSea)
        XCTAssertEqual(statusMarkdown.submenu?.items.filter { $0.state == .on }.map(\.title), ["沧海 · Deep Sea"])
    }

    func testSystemThemeFollowsAppearance() {
        XCTAssertNil(ThemeMode.system.windowAppearance)
        let light = AppTheme.resolve(mode: .system, effectiveAppearance: NSAppearance(named: .aqua))
        let dark = AppTheme.resolve(mode: .system, effectiveAppearance: NSAppearance(named: .darkAqua))
        XCTAssertEqual(light.background, AppTheme.light.background)
        XCTAssertEqual(dark.background, AppTheme.dark.background)
    }

    func testMarkdownThemesResolveAutoAndExplicitPalettes() {
        XCTAssertEqual(MarkdownTheme.resolve(.auto, isDarkApp: false).backgroundHex, "#fcfcfb")
        XCTAssertEqual(MarkdownTheme.resolve(.auto, isDarkApp: true).backgroundHex,
                       MarkdownTheme.resolve(.inkNight, isDarkApp: true).backgroundHex)
        XCTAssertEqual(MarkdownTheme.resolve(.solarizedLight, isDarkApp: true).backgroundHex, "#fdf6e3")
        XCTAssertEqual(MarkdownTheme.resolve(.solarizedLight, isDarkApp: false).blue, EditorTheme.solarizedLight.blue)
        XCTAssertEqual(MarkdownTheme.resolve(.xuanPaper, isDarkApp: true).backgroundHex, "#fcfcfb")
    }

    func testEditorSyntaxColorsContrastWithPaperAndCode() {
        func luminance(_ color: NSColor) -> CGFloat {
            let rgb = color.usingColorSpace(.sRGB)!
            let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
                $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        }

        for id in MarkdownThemeID.allCases {
            for dark in id.isDark.map({ [$0] }) ?? [false, true] {
                let theme = MarkdownTheme.resolve(id, isDarkApp: dark)
                for background in [theme.background, theme.codeBackground] {
                    for token in [theme.text, theme.secondary, theme.muted, theme.blue, theme.cyan,
                                  theme.green, theme.violet, theme.orange] {
                        let a = luminance(background)
                        let b = luminance(token)
                        XCTAssertGreaterThanOrEqual((max(a, b) + 0.05) / (min(a, b) + 0.05), 4.5, id.rawValue)
                    }
                }
            }
        }
    }

    func testNoteWindowFooterHasNoSettingsEntryAndAppliesMarkdownTheme() throws {
        let controller = makeController(themeMode: .light)
        controller.showAndFocus()
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let settingsTitles = descendants(of: root).compactMap { $0 as? NSButton }
            .filter { $0.title == "设置" }
        XCTAssertTrue(settingsTitles.isEmpty)

        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        controller.updateMarkdownTheme(.deepSea)
        let deepSea = MarkdownTheme.resolve(.deepSea, isDarkApp: false)
        XCTAssertEqual(editor.backgroundColor, deepSea.background)
        XCTAssertEqual(editor.textColor, deepSea.text)
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        XCTAssertEqual(scroll.backgroundColor, deepSea.background)
        XCTAssertEqual(scroll.appearance?.name, .darkAqua)
        XCTAssertEqual(controller.window?.backgroundColor, AppTheme.light.background)
        controller.updateTheme(mode: .dark)
        controller.updateMarkdownTheme(.solarizedLight)
        XCTAssertEqual(controller.window?.backgroundColor, AppTheme.dark.background)
        XCTAssertEqual(editor.backgroundColor, EditorTheme.solarizedLight.background)
        XCTAssertEqual(scroll.appearance?.name, .aqua)
    }

    func testNoteWindowTopBarProvidesSettingsIconEntry() throws {
        let controller = makeController(themeMode: .light)
        controller.showAndFocus()
        var opened = 0
        controller.onOpenSettings = { opened += 1 }
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let buttons = descendants(of: root).compactMap { $0 as? NSButton }
        let icon = try XCTUnwrap(buttons.first { $0.accessibilityLabel() == "设置" })
        let document = try XCTUnwrap(buttons.first { $0.accessibilityLabel() == "文档预览" })
        XCTAssertNotNil(icon.image)
        let iconAlignment = icon.alignmentRect(forFrame: icon.frame)
        let documentAlignment = document.alignmentRect(forFrame: document.frame)
        XCTAssertEqual(iconAlignment.size, documentAlignment.size)
        XCTAssertEqual(iconAlignment.midY, documentAlignment.midY, accuracy: 0.5)
        let point = root.convert(NSPoint(x: icon.bounds.midX, y: icon.bounds.midY), from: icon)
        XCTAssertTrue(root.hitTest(try XCTUnwrap(root.superview).convert(point, from: root)) === icon)
        icon.performClick(nil)
        XCTAssertEqual(opened, 1)
    }

    func testSettingsSidebarSectionsAndHeaders() throws {
        let controller = SettingsWindowController(themeMode: .light,
                                                  onRecordingChange: { _ in }, onSave: { _ in })
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.selectedSection, .general)
        XCTAssertEqual(SettingsSection.allCases.map(\.title), ["通用", "应用外观", "编辑器"])
        let buttons = descendants(of: root).compactMap { $0 as? SettingsSidebarButton }
        XCTAssertEqual(buttons.count, SettingsSection.allCases.count)
        let appearance = try XCTUnwrap(buttons.first { $0.section == .appearance })
        appearance.performClick(nil)
        XCTAssertEqual(controller.selectedSection, .appearance)
        let labels = descendants(of: root).compactMap { $0 as? NSTextField }.map(\.stringValue)
        XCTAssertTrue(labels.contains("窗口主体"))
        XCTAssertTrue(labels.contains("编辑区配色"))
        XCTAssertTrue(labels.contains("浅色主题"))
        XCTAssertTrue(labels.contains("深色主题"))
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        controller.selectSection(.editing)
        let solarized = try XCTUnwrap(controller.themeCards[.solarizedLight])
        controller.updateMarkdownTheme(.solarizedLight)
        XCTAssertEqual(solarized.state, .on)
        XCTAssertGreaterThan(solarized.frame.width, 85)
        XCTAssertEqual(solarized.accessibilityLabel(), "经典浅色 · Solarized Light")
    }

    func testSettingsControlsHaveRoomForShortcutAndAppearanceLabels() throws {
        let controller = SettingsWindowController(themeMode: .light, onRecordingChange: { _ in }, onSave: { _ in })
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        XCTAssertLessThan(controller.recorder.frame.width, 145)
        let shortcutCard = try XCTUnwrap(controller.recorder.superview?.superview as? SurfaceView)
        let alwaysOnTopCard = try XCTUnwrap(controller.alwaysOnTopSwitch.superview?.superview as? SurfaceView)
        XCTAssertEqual(shortcutCard.frame.height, alwaysOnTopCard.frame.height, accuracy: 0.5)
        controller.selectSection(.appearance)
        let picker = controller.themeTabs
        let appearanceCard = try XCTUnwrap(picker.superview?.superview as? SurfaceView)
        XCTAssertEqual(appearanceCard.bounds.height, 56, accuracy: 0.5)
        XCTAssertEqual(picker.bounds.height, 36, accuracy: 0.5)
        XCTAssertEqual(picker.layer?.cornerRadius, 18)
        let selected = try XCTUnwrap(picker.buttons.first { $0.state == .on })
        XCTAssertEqual(selected.bounds.height, 30, accuracy: 0.5)
        XCTAssertEqual(selected.layer?.cornerRadius, 15)
        XCTAssertEqual(selected.layer?.backgroundColor, AppTheme.light.tabSelection.cgColor)
    }

    func testSourceSyntaxHighlightingKeepsMarkdownMarkersVisible() throws {
        let controller = makeController(themeMode: .light)
        controller.showAndFocus()
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let palette = MarkdownTheme.resolve(.auto, isDarkApp: false)
        let layout = try XCTUnwrap(editor.layoutManager)

        editor.string = "# 标题\n**粗体**"
        editor.normalizeTextStyle()
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).range(of: "粗体").location, length: 0))
        editor.refreshHighlighting()
        func attrs(_ index: Int) -> [NSAttributedString.Key: Any] {
            layout.temporaryAttributes(atCharacterIndex: index, effectiveRange: nil)
        }
        func font(_ index: Int) -> NSFont? {
            editor.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
        }
        XCTAssertEqual(attrs(0)[.foregroundColor] as? NSColor, palette.muted)
        XCTAssertEqual(font(0), NoteTextView.bodyFont)
        XCTAssertEqual(attrs(2)[.foregroundColor] as? NSColor, palette.text)
        XCTAssertEqual(font(2)?.pointSize, MarkdownHighlighter.sourceHeadingFont(level: 1).pointSize)
        let boldLocation = (editor.string as NSString).range(of: "粗体").location
        XCTAssertEqual(attrs(boldLocation)[.foregroundColor] as? NSColor, palette.orange)
        XCTAssertEqual(font(boldLocation)?.pointSize, MarkdownHighlighter.boldFont().pointSize)

        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: 0, length: 1), actualCharacterRange: nil)
        XCTAssertFalse(layout.propertyForGlyph(at: glyphs.location).contains(.null))
    }

    func testNoteWindowStartsWithConfiguredEditorTheme() throws {
        let frameName = "ScratchpadThemeTests-\(UUID().uuidString)"
        frameNames.insert(frameName)
        let controller = NoteWindowController(store: store, themeMode: .light,
                                               markdownThemeID: .solarizedLight, frameAutosaveName: frameName)
        controller.showAndFocus()
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let paper = MarkdownTheme.resolve(.solarizedLight, isDarkApp: false)
        XCTAssertEqual(editor.backgroundColor, paper.background)
        XCTAssertEqual(editor.textColor, paper.text)
    }

    func testFileMenuProvidesCommandTNewTabShortcut() throws {
        let delegate = AppDelegate()
        let menu = delegate.makeApplicationMenu()
        let fileMenu = try XCTUnwrap(menu.items.compactMap(\.submenu).first { $0.title == "文件" })
        let item = try XCTUnwrap(fileMenu.items.first { $0.title == "新建标签页" })
        XCTAssertEqual(item.keyEquivalent, "t")
        XCTAssertEqual(item.keyEquivalentModifierMask, [.command])
        XCTAssertTrue(item.target === delegate)
        XCTAssertEqual(item.action, #selector(AppDelegate.newTabFromMenu))
    }

    private func makeController(themeMode: ThemeMode) -> NoteWindowController {
        let frameName = "ScratchpadThemeTests-\(UUID().uuidString)"
        frameNames.insert(frameName)
        return NoteWindowController(store: store, themeMode: themeMode, frameAutosaveName: frameName)
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
