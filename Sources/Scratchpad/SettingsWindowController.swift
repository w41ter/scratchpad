import AppKit
import ScratchpadCore

enum SettingsSection: String, CaseIterable {
    case general
    case appearance
    case editing

    var title: String {
        switch self {
        case .general: return "通用"
        case .appearance: return "应用外观"
        case .editing: return "编辑器"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .appearance: return "circle.lefthalf.filled"
        case .editing: return "pencil.line"
        }
    }
}

final class SettingsSidebarButton: NSButton {
    let section: SettingsSection
    var theme: AppTheme = .light {
        didSet { needsDisplay = true }
    }
    var isSelectedSection = false {
        didSet { needsDisplay = true }
    }
    private var isHovered = false
    private var tracking: NSTrackingArea?

    init(section: SettingsSection, theme: AppTheme) {
        self.section = section
        self.theme = theme
        super.init(frame: .zero)
        isBordered = false
        title = ""
        setAccessibilityLabel(section.title)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelectedSection || isHovered {
            let fill = isSelectedSection ? theme.text.withAlphaComponent(0.09) : theme.text.withAlphaComponent(0.04)
            fill.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 7, yRadius: 7).fill()
        }

        let tint = isSelectedSection ? theme.accent : theme.secondary
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        if let image = NSImage(systemSymbolName: section.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) {
            let size = image.size
            image.draw(in: NSRect(x: 18 - size.width / 2, y: (bounds.height - size.height) / 2,
                                  width: size.width, height: size.height))
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: isSelectedSection ? .semibold : .regular),
            .foregroundColor: isSelectedSection ? theme.text : theme.secondary
        ]
        let title = section.title as NSString
        let size = title.size(withAttributes: attributes)
        title.draw(at: NSPoint(x: 37, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
}

final class ShortcutRecorderButton: NSButton {
    var shortcut: KeyboardShortcut = .defaultValue { didSet { updateTitle() } }
    var onCapture: ((KeyboardShortcut) -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    var onError: ((Error) -> Void)?
    private(set) var isRecording = false
    private var monitor: Any?

    override var acceptsFirstResponder: Bool { true }

    init() {
        super.init(frame: .zero)
        bezelStyle = .push
        font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        target = self
        action = #selector(beginRecording)
        setAccessibilityLabel("全局快捷键")
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        updateTitle()
        window?.makeFirstResponder(self)
        onRecordingChange?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording, self.window?.isKeyWindow == true else { return event }
            self.capture(event)
            return nil
        }
    }

    func capture(_ event: NSEvent) {
        if event.keyCode == 53 { stopRecording(); return }
        do {
            let value = try KeyboardShortcut(event: event)
            shortcut = value
            stopRecording()
            onCapture?(value)
        } catch { onError?(error) }
    }

    func stopRecording() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        updateTitle()
        onRecordingChange?(false)
    }

    private func updateTitle() { title = isRecording ? "按下快捷键…" : shortcut.display }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

final class WindowAppearancePicker: NSView {
    private static let height: CGFloat = 36
    private static let inset: CGFloat = 3

    let buttons = ThemeMode.allCases.map { NSButton(title: $0.title, target: nil, action: nil) }
    var onChange: ((ThemeMode) -> Void)?

    override var intrinsicContentSize: NSSize { NSSize(width: 264, height: Self.height) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.borderWidth = 1
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("窗口主体")

        for (index, button) in buttons.enumerated() {
            button.tag = index
            button.target = self
            button.action = #selector(selectMode(_:))
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.cornerRadius = (Self.height - 2 * Self.inset) / 2
            button.layer?.borderWidth = 1
            button.setButtonType(.pushOnPushOff)
            button.setAccessibilityRole(.radioButton)
            button.setAccessibilityLabel(ThemeMode.allCases[index].title)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let area = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        let width = area.width / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: area.minX + CGFloat(index) * width, y: area.minY,
                                  width: width, height: area.height)
        }
    }

    func update(mode: ThemeMode, theme: AppTheme) {
        let stroke = theme.text.withAlphaComponent(theme.isDark ? 0.10 : 0.08)
        layer?.backgroundColor = theme.sidebar.cgColor
        layer?.borderColor = stroke.cgColor
        for (option, button) in zip(ThemeMode.allCases, buttons) {
            let selected = option == mode
            button.state = selected ? .on : .off
            button.setAccessibilityValue(NSNumber(value: selected))
            button.layer?.backgroundColor = selected ? theme.tabSelection.cgColor : NSColor.clear.cgColor
            button.layer?.borderColor = selected ? stroke.cgColor : NSColor.clear.cgColor
            button.attributedTitle = NSAttributedString(string: option.title, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: selected ? .semibold : .medium),
                .foregroundColor: selected ? theme.text : theme.secondary
            ])
        }
    }

    @objc private func selectMode(_ sender: NSButton) {
        onChange?(ThemeMode.allCases[sender.tag])
    }
}

private final class EditorSettingsPane: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let recorder = ShortcutRecorderButton()
    let themeTabs = WindowAppearancePicker()
    let tabStylePicker = NSPopUpButton()
    let barColorPicker = NSPopUpButton()
    let horizontalInsetPicker = NSPopUpButton()
    let editorFontPicker = NSPopUpButton()
    let editorFontSizePicker = NSPopUpButton()
    let editorLineSpacingPicker = NSPopUpButton()
    let alwaysOnTopSwitch = NSSwitch()
    private(set) var selectedSection: SettingsSection = .general

    private let sidebar = NSView()
    private let sidebarDivider = NSView()
    private var sidebarButtons: [SettingsSection: SettingsSidebarButton] = [:]
    private let contentContainer = NSView()
    private var panes: [SettingsSection: NSView] = [:]

    private let message = NSTextField(wrappingLabelWithString: "点击快捷键后录入新的组合，按 Esc 取消录入。")
    private let shortcutLabel = NSTextField(labelWithString: "全局快捷键")
    private let appearanceLabel = NSTextField(labelWithString: "窗口主体")
    private let tabStyleLabel = NSTextField(labelWithString: "Tab 样式")
    private let barColorLabel = NSTextField(labelWithString: "上下栏配色")
    private let alwaysOnTopLabel = NSTextField(labelWithString: "始终置顶")
    private(set) var themeCards: [MarkdownThemeID: MarkdownThemeCard] = [:]
    private let followAppearance = NSButton(checkboxWithTitle: "跟随应用外观", target: nil, action: nil)
    private let preferredThemeRows = NSStackView()
    private let lightThemePicker = NSPopUpButton()
    private let darkThemePicker = NSPopUpButton()
    private let customThemeRow = NSStackView()
    private let customThemePicker = NSPopUpButton()
    private let editCustomThemeButton = NSButton(title: "编辑…", target: nil, action: nil)
    private let deleteCustomThemeButton = NSButton(title: "删除…", target: nil, action: nil)
    private var customThemeEditor: CustomMarkdownThemeEditor?
    private let rootView = NSView()
    private var titleLabels: [NSTextField] = []
    private var subtitleLabels: [NSTextField] = []
    private var theme: AppTheme
    private var cards: [SurfaceView] = []
    private var mode: ThemeMode
    private var markdownThemes: MarkdownThemeConfiguration
    private var editorLayout: EditorLayout
    private let onSave: (KeyboardShortcut) throws -> Void
    private let onThemeChange: ((ThemeMode) -> Void)?
    private let onMarkdownThemesChange: ((MarkdownThemeConfiguration) -> Void)?
    private let onEditorLayoutChange: ((EditorLayout) -> Void)?
    private let onTabStyleChange: ((NoteTabStyle) -> Void)?
    private let onBarColorModeChange: ((NoteBarColorMode) -> Void)?
    private let onAlwaysOnTopChange: ((Bool) -> Void)?
    private let onRecordingChange: (Bool) -> Void
    private var savedShortcut: KeyboardShortcut = .defaultValue
    private var messageRole: MessageRole = .hint

    private enum MessageRole { case hint, error, success }

    init(themeMode: ThemeMode = .system,
         markdownThemes: MarkdownThemeConfiguration = .init(),
         editorLayout: EditorLayout = .defaultValue,
         onRecordingChange: @escaping (Bool) -> Void,
         onSave: @escaping (KeyboardShortcut) throws -> Void,
         onThemeChange: ((ThemeMode) -> Void)? = nil,
         onMarkdownThemesChange: ((MarkdownThemeConfiguration) -> Void)? = nil,
         onEditorLayoutChange: ((EditorLayout) -> Void)? = nil,
         onTabStyleChange: ((NoteTabStyle) -> Void)? = nil,
         onBarColorModeChange: ((NoteBarColorMode) -> Void)? = nil,
         onAlwaysOnTopChange: ((Bool) -> Void)? = nil) {
        mode = themeMode
        theme = AppTheme.resolve(mode: themeMode)
        self.markdownThemes = markdownThemes
        self.editorLayout = editorLayout
        self.onSave = onSave
        self.onThemeChange = onThemeChange
        self.onMarkdownThemesChange = onMarkdownThemesChange
        self.onEditorLayoutChange = onEditorLayoutChange
        self.onTabStyleChange = onTabStyleChange
        self.onBarColorModeChange = onBarColorModeChange
        self.onAlwaysOnTopChange = onAlwaysOnTopChange
        self.onRecordingChange = onRecordingChange
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 782, height: 640),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Scratchpad 设置"
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 660, height: 480)
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.appearance = themeMode.windowAppearance
        window.backgroundColor = theme.background
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.center()
        super.init(window: window)
        window.delegate = self
        buildContent(in: window)
        updateTheme(mode: themeMode)
        recorder.onCapture = { [weak self] _ in
            self?.setMessage("点击“保存快捷键”使新的组合生效。", role: .hint)
        }
        recorder.onRecordingChange = { [weak self] recording in self?.onRecordingChange(recording) }
        recorder.onError = { [weak self] error in self?.showError(error) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(shortcut: KeyboardShortcut, themeMode: ThemeMode? = nil, markdownThemes: MarkdownThemeConfiguration? = nil,
              tabStyle: NoteTabStyle? = nil, barColorMode: NoteBarColorMode? = nil, alwaysOnTop: Bool? = nil) {
        recorder.stopRecording()
        if let themeMode { updateTheme(mode: themeMode) }
        if let markdownThemes { updateMarkdownThemes(markdownThemes) }
        if let tabStyle { tabStylePicker.selectItem(withTitle: tabStyle.title) }
        if let barColorMode { barColorPicker.selectItem(withTitle: barColorMode.title) }
        if let alwaysOnTop { alwaysOnTopSwitch.state = alwaysOnTop ? .on : .off }
        savedShortcut = shortcut
        recorder.shortcut = shortcut
        setMessage("点击快捷键后录入新的组合，按 Esc 取消录入。", role: .hint)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func selectSection(_ section: SettingsSection) {
        selectedSection = section
        for (key, button) in sidebarButtons { button.isSelectedSection = key == section }
        for (key, pane) in panes { pane.isHidden = key != section }
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    func updateMarkdownThemes(_ configuration: MarkdownThemeConfiguration) {
        guard configuration != markdownThemes else { return }
        markdownThemes = configuration
        refreshMarkdownThemes()
    }

    func updateTheme(mode: ThemeMode) {
        self.mode = mode
        theme = AppTheme.resolve(mode: mode)
        window?.appearance = mode.windowAppearance
        window?.backgroundColor = theme.background
        rootView.layer?.backgroundColor = theme.background.cgColor
        sidebar.layer?.backgroundColor = theme.sidebar.cgColor
        sidebarDivider.layer?.backgroundColor = theme.text.withAlphaComponent(0.075).cgColor
        for label in titleLabels { label.textColor = theme.text }
        for label in subtitleLabels { label.textColor = theme.secondary }
        for button in sidebarButtons.values { button.theme = theme }
        for card in cards { card.apply(fill: theme.surface, border: theme.border) }
        message.textColor = color(for: messageRole)
        refreshMarkdownThemes()
        themeTabs.update(mode: mode, theme: theme)
    }

    private func refreshMarkdownThemes() {
        let followsAppearance = markdownThemes.selection == .automatic
        let selected = markdownThemes.effectiveTheme(isDark: theme.isDark)
        followAppearance.state = followsAppearance ? .on : .off
        preferredThemeRows.isHidden = !followsAppearance
        for (isDark, picker) in [(false, lightThemePicker), (true, darkThemePicker)] {
            updateThemePicker(picker, choices: markdownThemes.choices(isDark: isDark),
                              selection: markdownThemes.preferredTheme(isDark: isDark))
        }
        for card in themeCards.values {
            card.update(appTheme: theme, selected: selected == .preset(card.themeID))
        }
        customThemeRow.isHidden = markdownThemes.customThemes.isEmpty
        updateThemePicker(customThemePicker, choices: markdownThemes.customThemes.map { .custom($0.id) },
                          selection: selected, placeholder: "选择自定义主题")
        editCustomThemeButton.isEnabled = selectedCustomTheme != nil
        deleteCustomThemeButton.isEnabled = selectedCustomTheme != nil
    }

    private var selectedCustomTheme: CustomMarkdownTheme? {
        guard case .custom(let id) = markdownThemes.effectiveTheme(isDark: theme.isDark) else { return nil }
        return markdownThemes.customTheme(id)
    }

    private func updateThemePicker(_ picker: NSPopUpButton, choices: [MarkdownThemeSelection],
                                   selection: MarkdownThemeSelection, placeholder: String? = nil) {
        picker.removeAllItems()
        if let placeholder {
            picker.addItem(withTitle: placeholder)
            picker.item(at: 0)?.isEnabled = false
        }
        picker.menu?.autoenablesItems = false
        for choice in choices {
            let title: String
            switch choice {
            case .preset(let id): title = id.title
            case .custom(let id):
                guard let custom = markdownThemes.customTheme(id) else { continue }
                title = custom.name
            }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = choice.rawValue
            picker.menu?.addItem(item)
            if choice == selection { picker.select(item) }
        }
    }

    func showError(_ error: Error) {
        setMessage(error.localizedDescription, role: .error)
    }

    @objc func saveSettings() {
        recorder.stopRecording()
        do {
            try onSave(recorder.shortcut)
            savedShortcut = recorder.shortcut
            setMessage("已保存，新快捷键 \(savedShortcut.display) 已生效。", role: .success)
        } catch { showError(error) }
    }

    @objc private func restoreDefault() {
        recorder.stopRecording()
        recorder.shortcut = .defaultValue
        setMessage("默认快捷键为 ⇧⌘D，点击“保存快捷键”生效。", role: .hint)
    }

    @objc private func markdownThemeChanged(_ sender: MarkdownThemeCard) {
        selectMarkdownTheme(.preset(sender.themeID))
    }

    @objc private func followAppearanceChanged() {
        selectMarkdownTheme(followAppearance.state == .on ? .automatic : markdownThemes.effectiveTheme(isDark: theme.isDark))
    }

    private func selectMarkdownTheme(_ selection: MarkdownThemeSelection) {
        var configuration = markdownThemes
        configuration.select(selection)
        saveMarkdownThemes(configuration)
    }

    private func saveMarkdownThemes(_ configuration: MarkdownThemeConfiguration) {
        updateMarkdownThemes(configuration)
        onMarkdownThemesChange?(configuration)
    }

    @objc private func preferredThemeChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let choice = MarkdownThemeSelection(rawValue: raw) else { return }
        var configuration = markdownThemes
        configuration.setPreferredTheme(choice, isDark: sender === darkThemePicker)
        saveMarkdownThemes(configuration)
    }

    @objc private func customThemeChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let choice = MarkdownThemeSelection(rawValue: raw) else { return }
        selectMarkdownTheme(choice)
    }

    @objc private func copyMarkdownTheme() {
        let source = markdownThemes.effectiveTheme(isDark: theme.isDark)
        let copy: CustomMarkdownTheme
        switch source {
        case .preset(let id):
            copy = CustomMarkdownTheme(name: "\(id.title) 副本", base: id)
        case .custom(let id):
            guard let theme = markdownThemes.customTheme(id) else { return }
            copy = CustomMarkdownTheme(name: "\(theme.name) 副本", base: theme.base, colors: theme.colors)
        }
        showThemeEditor(copy, isNew: true)
    }

    @objc private func editMarkdownTheme() {
        guard let theme = selectedCustomTheme else { return }
        showThemeEditor(theme, isNew: false)
    }

    private func showThemeEditor(_ theme: CustomMarkdownTheme, isNew: Bool) {
        guard let window, window.attachedSheet == nil else { return }
        let editor = CustomMarkdownThemeEditor(theme: theme, layout: editorLayout, isNew: isNew)
        guard let sheet = editor.window else { return }
        customThemeEditor = editor
        window.beginSheet(sheet) { [weak self, weak editor] response in
            guard let self else { return }
            defer { self.customThemeEditor = nil }
            guard response == .OK, let draft = editor?.draft else { return }
            var configuration = self.markdownThemes
            configuration.save(draft)
            if isNew { configuration.select(.custom(draft.id)) }
            self.saveMarkdownThemes(configuration)
        }
    }

    @objc private func deleteMarkdownTheme() {
        guard let window, window.attachedSheet == nil, let theme = selectedCustomTheme else { return }
        let alert = NSAlert()
        alert.messageText = "删除「\(theme.name)」？"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            var configuration = self.markdownThemes
            configuration.remove(theme.id)
            self.saveMarkdownThemes(configuration)
        }
    }

    @objc private func editorLayoutChanged() {
        guard let inset = EditorLayout.HorizontalInset(rawValue: horizontalInsetPicker.selectedTag()),
              let spacing = EditorLayout.LineSpacing(rawValue: editorLineSpacingPicker.selectedTag()) else { return }
        editorLayout = EditorLayout(horizontalInset: inset, fontSize: editorFontSizePicker.selectedTag(),
                                    fontFamily: editorFontPicker.selectedItem?.representedObject as? String,
                                    lineSpacing: spacing)
        onEditorLayoutChange?(editorLayout)
    }

    @objc private func tabStyleChanged() {
        guard let raw = tabStylePicker.selectedItem?.representedObject as? String,
              let style = NoteTabStyle(rawValue: raw) else { return }
        onTabStyleChange?(style)
    }

    @objc private func barColorModeChanged() {
        guard let raw = barColorPicker.selectedItem?.representedObject as? String,
              let mode = NoteBarColorMode(rawValue: raw) else { return }
        onBarColorModeChange?(mode)
    }

    @objc private func alwaysOnTopChanged() {
        onAlwaysOnTopChange?(alwaysOnTopSwitch.state == .on)
    }

    @objc private func sidebarButtonClicked(_ sender: SettingsSidebarButton) {
        selectSection(sender.section)
    }

    private func setMessage(_ text: String, role: MessageRole) {
        message.stringValue = text
        messageRole = role
        message.textColor = color(for: role)
    }

    private func color(for role: MessageRole) -> NSColor {
        switch role {
        case .hint: return theme.secondary
        case .error: return theme.error
        case .success: return theme.success
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        recorder.stopRecording()
        recorder.shortcut = savedShortcut
        sender.orderOut(nil)
        return false
    }

    func windowDidResignKey(_ notification: Notification) { recorder.stopRecording() }

    private func buildContent(in window: NSWindow) {
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = theme.background.cgColor
        window.contentView = rootView

        sidebar.wantsLayer = true
        sidebarDivider.wantsLayer = true
        for view in [sidebar, sidebarDivider] {
            view.translatesAutoresizingMaskIntoConstraints = false
            rootView.addSubview(view)
        }
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: rootView.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 156),
            sidebarDivider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sidebarDivider.topAnchor.constraint(equalTo: rootView.topAnchor),
            sidebarDivider.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            sidebarDivider.widthAnchor.constraint(equalToConstant: 1)
        ])

        let buttonStack = NSStackView()
        buttonStack.orientation = .vertical
        buttonStack.alignment = .leading
        buttonStack.spacing = 7
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(buttonStack)
        for section in SettingsSection.allCases {
            let button = SettingsSidebarButton(section: section, theme: theme)
            button.target = self
            button.action = #selector(sidebarButtonClicked(_:))
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true
            buttonStack.addArrangedSubview(button)
            button.widthAnchor.constraint(equalTo: buttonStack.widthAnchor).isActive = true
            sidebarButtons[section] = button
        }
        NSLayoutConstraint.activate([
            buttonStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            buttonStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),
            buttonStack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 43)
        ])

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(contentContainer)
        NSLayoutConstraint.activate([
            contentContainer.leadingAnchor.constraint(equalTo: sidebarDivider.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: rootView.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: rootView.bottomAnchor)
        ])

        configureControls()

        panes[.general] = buildGeneralPane()
        panes[.appearance] = buildAppearancePane()
        panes[.editing] = buildEditingPane()
        for pane in panes.values {
            pane.translatesAutoresizingMaskIntoConstraints = false
            contentContainer.addSubview(pane)
            NSLayoutConstraint.activate([
                pane.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                pane.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                pane.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
            ])
        }
        selectSection(.general)
    }

    private func configureControls() {
        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 34).isActive = true

        themeTabs.onChange = { [weak self] selected in
            self?.updateTheme(mode: selected)
            self?.onThemeChange?(selected)
        }

        tabStylePicker.addItems(withTitles: NoteTabStyle.allCases.map(\.title))
        for (item, style) in zip(tabStylePicker.itemArray, NoteTabStyle.allCases) {
            item.representedObject = style.rawValue
        }
        tabStylePicker.selectItem(withTitle: NoteTabStyle.capsule.title)
        tabStylePicker.target = self
        tabStylePicker.action = #selector(tabStyleChanged)
        tabStylePicker.setAccessibilityLabel(tabStyleLabel.stringValue)

        barColorPicker.addItems(withTitles: NoteBarColorMode.allCases.map(\.title))
        for (item, mode) in zip(barColorPicker.itemArray, NoteBarColorMode.allCases) {
            item.representedObject = mode.rawValue
        }
        barColorPicker.selectItem(withTitle: NoteBarColorMode.application.title)
        barColorPicker.target = self
        barColorPicker.action = #selector(barColorModeChanged)
        barColorPicker.setAccessibilityLabel(barColorLabel.stringValue)
        barColorPicker.toolTip = "应用与编辑区明暗一致时，标题栏可跟随编辑器配色"

        followAppearance.font = .systemFont(ofSize: 14)
        followAppearance.target = self
        followAppearance.action = #selector(followAppearanceChanged)


        alwaysOnTopSwitch.state = .on
        alwaysOnTopSwitch.target = self
        alwaysOnTopSwitch.action = #selector(alwaysOnTopChanged)
        alwaysOnTopSwitch.setAccessibilityLabel(alwaysOnTopLabel.stringValue)
        alwaysOnTopSwitch.toolTip = "让便签窗口浮在其他应用的普通窗口上方"

        for label in [shortcutLabel, appearanceLabel, tabStyleLabel, barColorLabel, alwaysOnTopLabel] {
            label.font = .systemFont(ofSize: 15, weight: .medium)
            label.textColor = theme.text
            titleLabels.append(label)
        }
    }

    private func makePane(title: String, in pane: NSView = NSView()) -> (NSView, NSStackView) {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 25, weight: .semibold)
        titleLabel.textColor = theme.text
        titleLabels.append(titleLabel)

        let stack = NSStackView(views: [titleLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: pane.topAnchor, constant: 44),
            stack.leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -28)
        ])
        return (pane, stack)
    }

    private func sectionHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = theme.secondary
        subtitleLabels.append(label)
        return label
    }

    private func makeRow(_ label: NSTextField, control: NSView) -> NSStackView {
        let row = NSStackView(views: [label, NSView(), control])
        row.orientation = .horizontal
        row.alignment = .centerY
        return row
    }

    private func makeCard(_ row: NSStackView, height: CGFloat = 52) -> SurfaceView {
        let card = SurfaceView(cornerRadius: 12)
        cards.append(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: height).isActive = true
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ])
        return card
    }

    private func buildGeneralPane() -> NSView {
        let (pane, stack) = makePane(title: SettingsSection.general.title)
        let rowHeight: CGFloat = 56
        let shortcutCard = makeCard(makeRow(shortcutLabel, control: recorder), height: rowHeight)
        let windowCard = makeCard(makeRow(alwaysOnTopLabel, control: alwaysOnTopSwitch), height: rowHeight)

        message.font = .systemFont(ofSize: 14)
        message.textColor = color(for: messageRole)
        subtitleLabels.append(message)

        let reset = NSButton(title: "恢复默认快捷键", target: self, action: #selector(restoreDefault))
        reset.bezelStyle = .push
        reset.font = .systemFont(ofSize: 14)
        let save = NSButton(title: "保存快捷键", target: self, action: #selector(saveSettings))
        save.bezelStyle = .push
        save.font = .systemFont(ofSize: 14)
        save.keyEquivalent = "\r"
        let actions = NSStackView(views: [reset, NSView(), save])
        actions.orientation = .horizontal

        for view in [shortcutCard, message, actions, windowCard] {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.setCustomSpacing(20, after: message)
        stack.setCustomSpacing(24, after: actions)
        return pane
    }

    private func buildAppearancePane() -> NSView {
        let (pane, stack) = makePane(title: SettingsSection.appearance.title)
        let card = makeCard(makeRow(appearanceLabel, control: themeTabs), height: 56)
        let tabStyleCard = makeCard(makeRow(tabStyleLabel, control: tabStylePicker))
        let barColorCard = makeCard(makeRow(barColorLabel, control: barColorPicker))
        let description = NSTextField(wrappingLabelWithString: "使用系统、浅色或深色外观。编辑区配色可在「编辑器」中单独选择。")
        description.font = .systemFont(ofSize: 14)
        subtitleLabels.append(description)
        for view in [card, description, tabStyleCard, barColorCard] {
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return pane
    }

    private func buildEditingPane() -> NSView {
        let (pane, stack) = makePane(title: SettingsSection.editing.title, in: EditorSettingsPane())
        configureEditorLayoutPickers()
        stack.addArrangedSubview(sectionHeader("排版"))
        for (title, picker) in [
            ("左右留白", horizontalInsetPicker), ("字体", editorFontPicker),
            ("字号", editorFontSizePicker), ("行距", editorLineSpacingPicker)
        ] {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 15, weight: .medium)
            titleLabels.append(label)
            picker.setAccessibilityLabel(title)
            picker.target = self
            picker.action = #selector(editorLayoutChanged)
            let card = makeCard(makeRow(label, control: picker), height: 40)
            stack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        let paletteHeader = makeRow(sectionHeader("编辑区配色"), control: followAppearance)
        stack.addArrangedSubview(paletteHeader)
        paletteHeader.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        buildCustomThemeControls(in: stack)

        for (dark, title) in [(false, "浅色主题"), (true, "深色主题")] {
            let header = sectionHeader(title)
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(8, after: header)
            let cards = MarkdownThemeID.allCases.filter { $0.isDark == dark }.map { id in
                let card = MarkdownThemeCard(id: id)
                card.target = self
                card.action = #selector(markdownThemeChanged(_:))
                themeCards[id] = card
                return card
            }
            let row = NSStackView(views: cards)
            row.orientation = .horizontal
            row.alignment = .top
            row.distribution = .fillEqually
            row.spacing = 16
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            stack.setCustomSpacing(20, after: row)
        }
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        pane.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = pane
        NSLayoutConstraint.activate([
            pane.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            pane.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            pane.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -24)
        ])
        return scroll
    }

    private func buildCustomThemeControls(in stack: NSStackView) {
        preferredThemeRows.orientation = .vertical
        preferredThemeRows.alignment = .width
        preferredThemeRows.spacing = 6
        for (title, picker) in [("浅色时使用", lightThemePicker), ("深色时使用", darkThemePicker)] {
            picker.target = self
            picker.action = #selector(preferredThemeChanged(_:))
            picker.setAccessibilityLabel(title)
            preferredThemeRows.addArrangedSubview(makeRow(sectionHeader(title), control: picker))
        }

        let copy = NSButton(title: "复制并编辑…", target: self, action: #selector(copyMarkdownTheme))
        copy.toolTip = "复制当前正在使用的编辑器主题"
        let customHeader = makeRow(sectionHeader("自定义主题"), control: copy)
        customThemePicker.target = self
        customThemePicker.action = #selector(customThemeChanged(_:))
        customThemePicker.setAccessibilityLabel("自定义主题")
        editCustomThemeButton.target = self
        editCustomThemeButton.action = #selector(editMarkdownTheme)
        deleteCustomThemeButton.target = self
        deleteCustomThemeButton.action = #selector(deleteMarkdownTheme)
        customThemeRow.orientation = .horizontal
        for view in [customThemePicker, NSView(), editCustomThemeButton, deleteCustomThemeButton] {
            customThemeRow.addArrangedSubview(view)
        }

        for picker in [lightThemePicker, darkThemePicker, customThemePicker] {
            picker.widthAnchor.constraint(equalToConstant: 172).isActive = true
        }
        for row in [preferredThemeRows, customHeader, customThemeRow] {
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func configureEditorLayoutPickers() {
        for inset in EditorLayout.HorizontalInset.allCases {
            horizontalInsetPicker.addItem(withTitle: inset.title)
            horizontalInsetPicker.lastItem?.tag = inset.rawValue
        }
        horizontalInsetPicker.selectItem(withTag: editorLayout.horizontalInset.rawValue)
        editorFontPicker.addItem(withTitle: "系统字体")
        for family in NSFontManager.shared.availableFontFamilies.sorted(by: {
            $0.localizedStandardCompare($1) == .orderedAscending
        }) {
            editorFontPicker.addItem(withTitle: family)
            editorFontPicker.lastItem?.representedObject = family
        }
        editorFontPicker.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        if let family = editorLayout.fontFamily, editorFontPicker.item(withTitle: family) != nil {
            editorFontPicker.selectItem(withTitle: family)
        }
        for size in EditorLayout.fontSizes {
            editorFontSizePicker.addItem(withTitle: "\(size) pt")
            editorFontSizePicker.lastItem?.tag = size
        }
        editorFontSizePicker.selectItem(withTag: editorLayout.fontSize)
        for spacing in EditorLayout.LineSpacing.allCases {
            editorLineSpacingPicker.addItem(withTitle: spacing.title)
            editorLineSpacingPicker.lastItem?.tag = spacing.rawValue
        }
        editorLineSpacingPicker.selectItem(withTag: editorLayout.lineSpacing.rawValue)
    }
}
