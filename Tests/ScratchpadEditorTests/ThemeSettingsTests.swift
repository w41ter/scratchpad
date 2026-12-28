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
        XCTAssertEqual(color(2), darkMarkdown.blue)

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
        XCTAssertEqual(color(2), lightMarkdown.blue)
    }

    func testSettingsThemeTabsAndMarkdownCardsNotifyAndRefresh() throws {
        var selectedModes: [ThemeMode] = []
        var selectedMarkdown: [MarkdownThemeSelection] = []
        let controller = SettingsWindowController(
            themeMode: .light,
            markdownThemes: .init(selection: .preset(.xuanPaper)),
            onRecordingChange: { _ in },
            onSave: { _ in },
            onThemeChange: { selectedModes.append($0) },
            onMarkdownThemesChange: { selectedMarkdown.append($0.selection) }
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
        XCTAssertEqual(selectedMarkdown, [.preset(.deepSea)])
        controller.updateMarkdownThemes(.init(selection: .preset(.xuanPaper)))
        XCTAssertEqual(controller.themeCards[.xuanPaper]?.state, .on)
        XCTAssertEqual(deepSea.state, .off)
        controller.updateTheme(mode: .light)
        XCTAssertEqual(window.appearance?.name, .aqua)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        controller.updateTheme(mode: .dark)
        XCTAssertEqual(window.appearance?.name, .darkAqua)
    }

    func testCustomThemeSheetPreviewsValidDraftAndPublishesOnlyOnSave() throws {
        var changes: [MarkdownThemeConfiguration] = []
        let controller = SettingsWindowController(
            themeMode: .light, onRecordingChange: { _ in }, onSave: { _ in },
            onMarkdownThemesChange: { changes.append($0) }
        )
        controller.show(shortcut: .defaultValue)
        defer { controller.close() }
        controller.selectSection(.editing)
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        let copy = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NSButton }
            .first { $0.title == "复制并编辑…" })

        func openDraft() throws -> (sheet: NSWindow, preview: NoteTextView, heading: NSTextField,
                                    well: NSColorWell, save: NSButton, cancel: NSButton) {
            copy.performClick(nil)
            let sheet = try XCTUnwrap(window.attachedSheet)
            let content = try XCTUnwrap(sheet.contentView)
            content.layoutSubtreeIfNeeded()
            let views = descendants(of: content)
            let preview = try XCTUnwrap(views.compactMap { $0 as? NoteTextView }.first)
            let field = try XCTUnwrap(views.compactMap { $0 as? NSTextField }
                .first { $0.accessibilityLabel() == "标题十六进制颜色" })
            let well = try XCTUnwrap(views.compactMap { $0 as? NSColorWell }
                .first { $0.accessibilityLabel() == "标题颜色" })
            let save = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == "保存" })
            let cancel = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == "取消" })
            XCTAssertGreaterThan(preview.visibleRect.width, 200)
            XCTAssertFalse(content.hasAmbiguousLayout)
            return (sheet, preview, field, well, save, cancel)
        }

        func edit(_ field: NSTextField, text: String) {
            field.stringValue = text
            field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
        }

        let first = try openDraft()
        edit(first.heading, text: "#bad")
        XCTAssertFalse(first.save.isEnabled)
        first.well.color = color(0x654321)
        XCTAssertTrue(first.well.sendAction(first.well.action, to: first.well.target))
        XCTAssertEqual(first.heading.stringValue, "#654321")
        XCTAssertTrue(first.save.isEnabled)
        let layout = try XCTUnwrap(first.preview.layoutManager)
        XCTAssertEqual(layout.temporaryAttributes(atCharacterIndex: 2, effectiveRange: nil)[.foregroundColor] as? NSColor,
                       color(0x654321))
        XCTAssertTrue(changes.isEmpty)
        first.cancel.performClick(nil)
        XCTAssertNil(window.attachedSheet)
        XCTAssertTrue(changes.isEmpty)

        let second = try openDraft()
        XCTAssertNotEqual(second.sheet, first.sheet)
        edit(second.heading, text: "123456")
        XCTAssertEqual(second.well.color, color(0x123456))
        second.save.performClick(nil)
        let configuration = try XCTUnwrap(changes.last)
        let saved = try XCTUnwrap(configuration.customThemes.first)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(configuration.selection, .custom(saved.id))
        XCTAssertEqual(saved.colors, [.heading: 0x123456])
        XCTAssertEqual(saved.base, .xuanPaper)

        let follow = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NSButton }
            .first { $0.title == "跟随应用外观" })
        follow.performClick(nil)
        let light = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NSPopUpButton }
            .first { $0.accessibilityLabel() == "浅色时使用" })
        light.selectItem(withTitle: saved.name)
        XCTAssertTrue(light.sendAction(light.action, to: light.target))
        XCTAssertEqual(changes.last?.selection, .automatic)
        XCTAssertEqual(changes.last?.effectiveTheme(isDark: false), .custom(saved.id))
        XCTAssertEqual(changes.last?.effectiveTheme(isDark: true), .preset(.inkNight))
    }

    func testAppearanceSettingsShowSavedChoicesAndSendIndependentChanges() throws {
        var tabStyles: [NoteTabStyle] = []
        var barColorModes: [NoteBarColorMode] = []
        let controller = SettingsWindowController(
            onRecordingChange: { _ in }, onSave: { _ in },
            onTabStyleChange: { tabStyles.append($0) },
            onBarColorModeChange: { barColorModes.append($0) }
        )
        let tabs = controller.tabStylePicker
        let colors = controller.barColorPicker
        XCTAssertEqual(tabs.itemTitles, ["文字", "胶囊"])
        XCTAssertEqual(colors.itemTitles, ["跟随应用", "仅底栏跟随编辑器", "上下栏跟随编辑器"])
        XCTAssertEqual(tabs.titleOfSelectedItem, "胶囊")
        XCTAssertEqual(colors.titleOfSelectedItem, "跟随应用")

        controller.show(shortcut: .defaultValue, tabStyle: .text, barColorMode: .footerFollowsEditor)
        defer { controller.close() }
        controller.selectSection(.appearance)
        XCTAssertEqual(tabs.titleOfSelectedItem, "文字")
        XCTAssertEqual(colors.titleOfSelectedItem, "仅底栏跟随编辑器")
        XCTAssertTrue(tabStyles.isEmpty)
        XCTAssertTrue(barColorModes.isEmpty)

        tabs.selectItem(withTitle: "胶囊")
        XCTAssertTrue(tabs.sendAction(tabs.action, to: tabs.target))
        XCTAssertEqual(tabStyles, [.capsule])
        XCTAssertTrue(barColorModes.isEmpty)
        colors.selectItem(withTitle: "上下栏跟随编辑器")
        XCTAssertTrue(colors.sendAction(colors.action, to: colors.target))
        XCTAssertEqual(barColorModes, [.barsFollowEditor])
        XCTAssertEqual(tabStyles, [.capsule])
    }

    func testEditorSettingsRestoreAndApplyLayoutInScrollablePane() throws {
        let initial = EditorLayout(horizontalInset: .medium, fontSize: 18, fontFamily: "Menlo", lineSpacing: .relaxed)
        var changes: [EditorLayout] = []
        let controller = SettingsWindowController(editorLayout: initial, onRecordingChange: { _ in },
                                                  onSave: { _ in }, onEditorLayoutChange: { changes.append($0) })
        let window = try XCTUnwrap(controller.window)
        window.setContentSize(window.minSize)
        controller.selectSection(.editing)
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        let pane = try XCTUnwrap(controller.editorFontPicker.enclosingScrollView)
        let document = try XCTUnwrap(pane.documentView)
        XCTAssertGreaterThan(document.bounds.height, pane.contentView.bounds.height)
        XCTAssertEqual(pane.contentView.bounds.minY, 0, accuracy: 0.5)
        XCTAssertEqual(controller.horizontalInsetPicker.selectedTag(), 20)
        XCTAssertEqual(controller.editorFontSizePicker.selectedTag(), 18)
        XCTAssertEqual(controller.editorFontPicker.titleOfSelectedItem, "Menlo")
        XCTAssertEqual(controller.editorLineSpacingPicker.selectedTag(), 9)

        let inset = controller.horizontalInsetPicker
        inset.selectItem(withTag: 12)
        XCTAssertTrue(inset.sendAction(inset.action, to: inset.target))
        XCTAssertEqual(changes, [EditorLayout(horizontalInset: .compact, fontSize: 18, fontFamily: "Menlo", lineSpacing: .relaxed)])
        pane.contentView.scroll(to: NSPoint(x: 0, y: 100))
        XCTAssertGreaterThan(pane.contentView.bounds.minY, 0)
    }

    func testSettingsAndStatusMenusProvideThreeModesAndInkoraMarkdownThemes() throws {
        let suite = "ThemeMenuTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let delegate = AppDelegate(editorPreferences: EditorPreferences(defaults: defaults))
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

    func testCustomThemeAppearsAndCanBeSelectedFromBothMenus() throws {
        let suite = "ThemeMenuTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = EditorPreferences(defaults: defaults)
        let theme = CustomMarkdownTheme(name: "我的配色", base: .deepSea, colors: [.background: 0x171522])
        preferences.markdownThemes.save(theme)
        let delegate = AppDelegate(editorPreferences: preferences)
        let appMenu = delegate.makeMarkdownThemeMenu()
        let statusMenu = delegate.makeMarkdownThemeMenu()
        let item = try XCTUnwrap(statusMenu.items.first { $0.title == theme.name })
        XCTAssertNotNil(item.image)
        delegate.selectMarkdownThemeFromMenu(item)
        XCTAssertEqual(preferences.markdownThemes.selection, .custom(theme.id))
        for menu in [appMenu, statusMenu] {
            XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), [theme.name])
        }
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
        controller.updateMarkdownThemes(.init(selection: .preset(.deepSea)))
        let deepSea = MarkdownTheme.resolve(.deepSea, isDarkApp: false)
        XCTAssertEqual(editor.backgroundColor, deepSea.background)
        XCTAssertEqual(editor.textColor, deepSea.text)
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        XCTAssertEqual(scroll.backgroundColor, deepSea.background)
        XCTAssertEqual(scroll.appearance?.name, .darkAqua)
        XCTAssertEqual(controller.window?.backgroundColor, AppTheme.light.background)
        controller.updateTheme(mode: .dark)
        controller.updateMarkdownThemes(.init(selection: .preset(.solarizedLight)))
        XCTAssertEqual(controller.window?.backgroundColor, AppTheme.dark.background)
        XCTAssertEqual(editor.backgroundColor, EditorTheme.solarizedLight.background)
        XCTAssertEqual(scroll.appearance?.name, .aqua)
    }

    func testNoteBarColorsFollowEditorAcrossAppearanceChanges() throws {
        let controller = makeController(themeMode: .light)
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        let views = descendants(of: root)
        let editor = try XCTUnwrap(views.compactMap { $0 as? NoteTextView }.first)
        let editorHost = try XCTUnwrap(editor.enclosingScrollView?.superview)
        let saveLabel = try XCTUnwrap(views.compactMap { $0 as? NSTextField }
            .first { $0.stringValue == "已保存" })
        let footer = try XCTUnwrap(saveLabel.superview?.superview)
        let headerDivider = try XCTUnwrap(root.subviews.first { $0.frame.height == 1 })
        let tab = try XCTUnwrap(views.compactMap { $0 as? NoteTabView }.first)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        XCTAssertEqual(tab.layer?.backgroundColor, AppTheme.light.tabSelection.cgColor)
        XCTAssertNil(footer.layer?.backgroundColor)
        XCTAssertEqual(saveLabel.textColor, AppTheme.light.secondary)
        XCTAssertEqual(footer.frame.width, root.bounds.width)
        XCTAssertEqual(footer.frame.minY, root.bounds.minY)
        XCTAssertEqual(footer.frame.maxY, editorHost.frame.minY)

        controller.updateMarkdownThemes(.init(selection: .preset(.solarizedLight)))
        controller.updateBarColorMode(.footerFollowsEditor)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        XCTAssertEqual(footer.layer?.backgroundColor, EditorTheme.solarizedLight.background.cgColor)
        XCTAssertEqual(saveLabel.textColor, EditorTheme.solarizedLight.secondary)

        controller.updateBarColorMode(.barsFollowEditor)
        XCTAssertEqual(window.backgroundColor, EditorTheme.solarizedLight.background)
        XCTAssertEqual(headerDivider.layer?.backgroundColor, NSColor.clear.cgColor)
        XCTAssertEqual(tab.layer?.backgroundColor, NSColor.clear.cgColor)
        XCTAssertEqual(tab.layer?.borderWidth, 1)
        controller.updateMarkdownThemes(.init(selection: .preset(.deepSea)))
        let deepSea = MarkdownTheme.resolve(.deepSea, isDarkApp: false)
        XCTAssertEqual(window.backgroundColor, AppTheme.light.background)
        XCTAssertEqual(tab.layer?.backgroundColor, AppTheme.light.tabSelection.cgColor)
        XCTAssertEqual(headerDivider.layer?.backgroundColor, AppTheme.light.text.withAlphaComponent(0.085).cgColor)
        XCTAssertEqual(footer.layer?.backgroundColor, deepSea.background.cgColor)
        XCTAssertEqual(footer.appearance?.name, .darkAqua)
        XCTAssertEqual(saveLabel.textColor, deepSea.secondary)

        controller.updateTheme(mode: .dark)
        XCTAssertEqual(window.backgroundColor, deepSea.background)
        XCTAssertEqual(headerDivider.layer?.backgroundColor, NSColor.clear.cgColor)
        controller.updateBarColorMode(.application)
        XCTAssertEqual(window.backgroundColor, AppTheme.dark.background)
        XCTAssertEqual(tab.layer?.backgroundColor, AppTheme.dark.tabSelection.cgColor)
        XCTAssertNil(footer.layer?.backgroundColor)
        XCTAssertNil(footer.appearance)
        XCTAssertEqual(saveLabel.textColor, AppTheme.dark.secondary)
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
        controller.updateMarkdownThemes(.init(selection: .preset(.solarizedLight)))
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
        XCTAssertEqual(attrs(2)[.foregroundColor] as? NSColor, palette.blue)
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
                                               markdownThemes: .init(selection: .preset(.solarizedLight)),
                                               frameAutosaveName: frameName)
        controller.showAndFocus()
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let paper = MarkdownTheme.resolve(.solarizedLight, isDarkApp: false)
        XCTAssertEqual(editor.backgroundColor, paper.background)
        XCTAssertEqual(editor.textColor, paper.text)
    }

    func testEditorLayoutUpdatesLiveAndAppliesToNewTabs() throws {
        let sample = "# Heading\n\nBody **bold** and `code`"
        try store.save(NSAttributedString(string: sample))
        let controller = makeController(themeMode: .light)
        let root = try XCTUnwrap(controller.window?.contentView)
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let originalID = controller.notebook.selectedID
        let cursor = NSRange(location: 2, length: 0)
        editor.setSelectedRange(cursor)
        let layout = EditorLayout(horizontalInset: .compact, fontSize: 20, fontFamily: "Menlo", lineSpacing: .relaxed)
        controller.updateEditorLayout(layout)
        XCTAssertEqual(editor.selectedRange(), cursor)
        XCTAssertEqual(editor.string, sample)
        XCTAssertEqual(editor.textContainerInset, NSSize(width: 12, height: 18))
        let storage = try XCTUnwrap(editor.textStorage)
        for token in ["Heading", "Body", "bold"] {
            let index = (sample as NSString).range(of: token).location
            let font = try XCTUnwrap(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
            XCTAssertEqual(font.familyName, "Menlo")
            XCTAssertEqual(font.pointSize, 20)
        }
        let codeIndex = (sample as NSString).range(of: "code").location
        let codeFont = try XCTUnwrap(storage.attribute(.font, at: codeIndex, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(codeFont.isFixedPitch)
        XCTAssertEqual(codeFont.pointSize, 18, accuracy: 0.01)
        let paragraph = storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(paragraph?.lineSpacing, 9)
        let saved = try XCTUnwrap(editor.contentForSaving())
        XCTAssertEqual((saved.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 15)

        XCTAssertTrue(controller.addTab())
        let newEditor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        XCTAssertEqual(newEditor.textContainerInset.width, 12)
        XCTAssertEqual((newEditor.typingAttributes[.font] as? NSFont)?.familyName, "Menlo")
        controller.updateEditorLayout(.defaultValue)
        XCTAssertTrue(controller.selectTab(originalID))
        XCTAssertEqual(editor.textContainerInset.width, 28)
        XCTAssertEqual(editor.selectedRange(), cursor)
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
