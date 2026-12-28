import AppKit
import ScratchpadCore

private final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let editor = firstResponder as? NoteTextView,
           event.charactersIgnoringModifiers?.lowercased() == "z",
           let undoManager = editor.undoManager {
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if modifiers == .command {
                if undoManager.canUndo { undoManager.undo() }
                return true
            }
            if modifiers == [.command, .shift] {
                if undoManager.canRedo { undoManager.redo() }
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    private let store: NotebookStore
    private(set) var notebook = Notebook()
    private var sessions: [UUID: NoteEditorSession] = [:]
    private var activeSession: NoteEditorSession { sessions[notebook.selectedID]! }
    private var editor: NoteTextView { activeSession.editor }
    private let editorHost = NSView()
    private var markdownPreview: MarkdownPreviewView?
    private var previewPopover: NSPopover?
    private let documentPreviewButton = NSButton.symbolButton("doc.text", label: "文档预览")
    private let settingsButton = NSButton.symbolButton("gearshape", label: "设置")
    private let headerActions = SurfaceView(cornerRadius: 13)
    private enum Header {
        static let tabsLeading: CGFloat = 79
        static let addGap: CGFloat = 4
        static let addWidth: CGFloat = 24
        static let actionsGap: CGFloat = 12
        static let actionsWidth: CGFloat = 58
        static let trailing: CGFloat = 11

        static var reservedWidth: CGFloat {
            tabsLeading + addGap + addWidth + actionsGap + actionsWidth + trailing
        }
    }

    private let headerDivider = NSView()
    private let rootView = NSView()
    private let tabStrip = NoteTabStrip(frame: .zero)
    private let tabScroll = OverlayScrollView(orientation: .horizontal)
    private lazy var tabViewportWidth = tabScroll.widthAnchor.constraint(equalToConstant: 0)
    private let addButton = NSButton.symbolButton("plus", label: "新建便签")
    private let saveLabel = NSTextField(labelWithString: "已保存")
    private let hideButton = NSButton()
    private let previewButton = NSButton(title: "预览当前图", target: nil, action: nil)
    var onOpenSettings: (() -> Void)?
    private var diagramPreview: MermaidPreview?
    private var theme: AppTheme
    private var themeMode: ThemeMode
    private var markdownThemeID: MarkdownThemeID
    private var editorTheme: EditorTheme {
        MarkdownTheme.resolve(markdownThemeID, isDarkApp: theme.isDark)
    }
    private let frameAutosaveName: NSWindow.FrameAutosaveName
    private var shortcut: KeyboardShortcut
    private var saveTimer: Timer?
    private var isDirty = false
    private var loadError: Error?
    private var canEdit = true
    private var saveLabelIsError = false

    init(store: NoteStore, shortcut: KeyboardShortcut = .defaultValue, themeMode: ThemeMode = .light,
         markdownThemeID: MarkdownThemeID = .auto,
         alwaysOnTop: Bool = true,
         frameAutosaveName: NSWindow.FrameAutosaveName = "ScratchpadNoteWindow") {
        self.store = NotebookStore(legacyStore: store)
        self.shortcut = shortcut
        self.themeMode = themeMode
        self.markdownThemeID = markdownThemeID
        theme = AppTheme.resolve(mode: themeMode)
        self.frameAutosaveName = frameAutosaveName
        let panel = NotePanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 720),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        panel.title = "Scratchpad"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.titlebarSeparatorStyle = .none
        panel.hidesOnDeactivate = false
        panel.tabbingMode = .disallowed
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 480, height: 300)
        panel.isMovableByWindowBackground = true
        if !panel.setFrameUsingName(frameAutosaveName, force: true) { panel.center() }
        panel.setFrameAutosaveName(frameAutosaveName)
        super.init(window: panel)
        updateAlwaysOnTop(enabled: alwaysOnTop)
        panel.delegate = self
        loadNotebook()
        buildEditor(in: panel)
        applyTheme(theme)
        rebuildTabs()
        displaySelectedTab()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateShortcut(_ shortcut: KeyboardShortcut) {
        self.shortcut = shortcut
        hideButton.title = "隐藏 \(shortcut.display)"
    }

    func updateAlwaysOnTop(enabled: Bool) {
        guard let panel = window as? NSPanel else { return }
        panel.isFloatingPanel = enabled
        panel.level = enabled ? .floating : .normal
    }

    func updateTheme(mode: ThemeMode) {
        themeMode = mode
        applyTheme(AppTheme.resolve(mode: mode))
    }

    func updateMarkdownTheme(_ id: MarkdownThemeID) {
        markdownThemeID = id
        applyEditorTheme()
    }

    private func applyTheme(_ newTheme: AppTheme) {
        theme = newTheme
        guard let window else { return }
        window.appearance = themeMode.windowAppearance
        window.backgroundColor = theme.background
        rootView.layer?.backgroundColor = theme.background.cgColor
        headerDivider.layer?.backgroundColor = theme.text.withAlphaComponent(0.085).cgColor
        headerActions.apply(fill: theme.text.withAlphaComponent(0.035), border: theme.text.withAlphaComponent(0.09))
        addButton.contentTintColor = theme.secondary
        settingsButton.contentTintColor = theme.secondary
        documentPreviewButton.contentTintColor = theme.secondary
        hideButton.contentTintColor = theme.secondary
        saveLabel.textColor = saveLabelIsError ? theme.error : theme.secondary
        tabStrip.theme = theme
        tabScroll.indicatorColor = theme.secondary
        for case let tab as NoteTabView in tabStrip.arrangedSubviews { tab.theme = theme }
        applyEditorTheme()
        updatePreviewButton()
    }

    private func applyEditorTheme() {
        let palette = editorTheme
        editorHost.layer?.backgroundColor = palette.background.cgColor
        for session in sessions.values { session.apply(theme: palette) }
        diagramPreview?.applyTheme(palette, mode: themeMode)
        refreshMarkdownPreview()
    }

    func handleShortcut() {
        guard let window else { return }
        let isFocused = NSApp.isActive && (window.isKeyWindow || diagramPreview?.window.isKeyWindow == true)
        switch WindowAction.forShortcut(isVisible: window.isVisible, isKeyWindow: isFocused) {
        case .hide: hide()
        case .showAndFocus: showAndFocus()
        }
    }

    func showAndFocus() {
        guard let window else { return }
        let screens = NSScreen.screens
        if !screens.isEmpty && !screens.contains(where: {
            let visible = $0.visibleFrame.intersection(window.frame)
            return visible.width >= 120 && visible.height >= 80
        }) {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        revealSelectedTab()
        window.makeFirstResponder(editor)
        editor.fitImagesToWidth()
        if let loadError {
            self.loadError = nil
            showError("笔记读取失败", error: loadError)
        }
    }

    @objc func hide() {
        tabStrip.cancelDrag()
        previewPopover?.close()
        window?.makeFirstResponder(editor) // Finish any inline rename before saving.
        flushSave()
        window?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func windowDidMove(_ notification: Notification) { saveWindowFrame() }
    func windowDidResize(_ notification: Notification) {
        updateTabViewportWidth()
        if sessions[notebook.selectedID] != nil {
            editor.fitImagesToWidth()
            revealSelectedTab()
        }
        saveWindowFrame()
    }

    func textDidChange(_ notification: Notification) {
        updatePreviewButton()
        refreshMarkdownPreview()
        guard canEdit else { return }
        isDirty = true
        saveLabelIsError = false
        saveLabel.stringValue = "保存中…"
        saveLabel.textColor = theme.secondary
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.flushSave()
        }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updatePreviewButton()
    }

    private func currentMermaidBlock() -> MarkdownHighlighter.FencedBlock? {
        guard let editor = sessions[notebook.selectedID]?.editor else { return nil }
        return MarkdownHighlighter.mermaidBlock(in: editor.string as NSString, at: editor.selectedRange().location)
    }

    private func updatePreviewButton() {
        let canPreview = currentMermaidBlock() != nil
        previewButton.isEnabled = canPreview
        previewButton.contentTintColor = canPreview ? theme.accent : theme.secondary
    }

    @objc private func previewMermaid() {
        guard let window, window.attachedSheet == nil, let block = currentMermaidBlock(),
              let storage = editor.textStorage else { return }
        let preview = diagramPreview ?? MermaidPreview(theme: editorTheme, themeMode: themeMode)
        diagramPreview = preview
        preview.follow(block, in: storage)
        preview.show(beside: window)
        window.makeFirstResponder(editor)
    }

    @discardableResult
    func flushSave() -> Bool {
        saveWindowFrame()
        saveTimer?.invalidate()
        saveTimer = nil
        guard isDirty else { return true }
        guard canEdit, let content = editor.contentForSaving(),
              let index = notebook.tabs.firstIndex(where: { $0.id == notebook.selectedID }) else { return false }
        var updated = notebook
        updated.tabs[index].content = content
        return persist(updated)
    }

    @objc func saveDocument(_ sender: Any?) { flushSave() }

    func confirmQuit() -> Bool {
        window?.makeFirstResponder(editor)
        guard !flushSave() else { return true }
        showAndFocus()
        let alert = NSAlert()
        alert.messageText = "笔记尚未保存"
        alert.informativeText = "本机写入失败。你可以返回笔记复制内容，或者放弃未保存的修改并退出。"
        alert.addButton(withTitle: "返回笔记")
        alert.addButton(withTitle: "放弃修改并退出")
        return alert.runModal() == .alertSecondButtonReturn
    }

    @discardableResult
    func selectTab(_ id: UUID) -> Bool {
        guard canEdit, notebook.tabs.contains(where: { $0.id == id }) else { return false }
        window?.makeFirstResponder(editor)
        guard notebook.selectedID != id else { return true }
        guard flushSave() else { return false }
        var updated = notebook
        updated.selectedID = id
        guard persist(updated) else { return false }
        rebuildTabs()
        displaySelectedTab()
        return true
    }

    @objc @discardableResult
    func addTab() -> Bool {
        window?.makeFirstResponder(editor)
        guard canEdit, flushSave() else { return false }
        var updated = notebook
        updated.addTab()
        guard persist(updated) else { return false }
        rebuildTabs()
        displaySelectedTab()
        return true
    }

    @discardableResult
    func renameTab(_ id: UUID, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canEdit, !trimmed.isEmpty, flushSave(),
              let index = notebook.tabs.firstIndex(where: { $0.id == id }) else { return false }
        var updated = notebook
        updated.tabs[index].name = trimmed
        guard persist(updated) else { return false }
        rebuildTabs()
        return true
    }

    @discardableResult
    func moveTab(_ id: UUID, to index: Int) -> Bool {
        guard canEdit, notebook.tabs.indices.contains(index),
              let previous = notebook.tabs.firstIndex(where: { $0.id == id }), previous != index else { return false }
        window?.makeFirstResponder(editor)
        guard flushSave() else { return false }
        var updated = notebook
        let tab = updated.tabs.remove(at: previous)
        updated.tabs.insert(tab, at: index)
        guard persist(updated) else { return false }
        let offset = tabScroll.offset
        rebuildTabs()
        window?.contentView?.layoutSubtreeIfNeeded()
        tabScroll.scroll(to: offset)
        return true
    }

    func requestCloseTab(_ id: UUID) {
        guard canEdit, let tab = notebook.tabs.first(where: { $0.id == id }), let window else { return }
        window.makeFirstResponder(editor)
        let alert = NSAlert()
        alert.messageText = "删除“\(tab.name)”？"
        alert.informativeText = "这条便签及其内容将被删除。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "确认")
        alert.beginSheetModal(for: window) { [weak self] response in
            self?.closeTab(id, confirmed: response == .alertSecondButtonReturn)
        }
    }

    @discardableResult
    func closeTab(_ id: UUID, confirmed: Bool) -> Bool {
        guard confirmed, canEdit, notebook.tabs.contains(where: { $0.id == id }), flushSave() else { return false }
        var updated = notebook
        updated.removeTab(id: id)
        guard persist(updated) else { return false }
        if let storage = sessions[id]?.editor.textStorage, diagramPreview?.isFollowing(storage) == true {
            diagramPreview?.window.close()
        }
        sessions.removeValue(forKey: id)
        rebuildTabs()
        displaySelectedTab()
        return true
    }

    private func saveWindowFrame() { window?.saveFrame(usingName: frameAutosaveName) }

    private func loadNotebook() {
        do {
            notebook = try store.load()
            saveLabel.toolTip = store.fileURL.path
        } catch {
            canEdit = false
            saveLabelIsError = true
            saveLabel.stringValue = "读取失败 · 原文件已保留"
            saveLabel.textColor = theme.error
            loadError = error
        }
    }

    private func persist(_ updated: Notebook) -> Bool {
        do {
            try store.save(updated)
            if updated.selectedID != notebook.selectedID {
                sessions[notebook.selectedID]?.savedScrollOrigin = sessions[notebook.selectedID]?.scroll.contentView.bounds.origin
            }
            notebook = updated
            isDirty = false
            saveLabelIsError = false
            saveLabel.stringValue = "已保存"
            saveLabel.textColor = theme.secondary
            saveLabel.toolTip = store.fileURL.path
            return true
        } catch {
            saveLabelIsError = true
            saveLabel.stringValue = "保存失败 · ⌘S 重试"
            saveLabel.textColor = theme.error
            saveLabel.toolTip = error.localizedDescription
            return false
        }
    }

    private func displaySelectedTab() {
        if sessions[notebook.selectedID] == nil {
            let tab = notebook.tabs.first { $0.id == notebook.selectedID }!
            let session = NoteEditorSession(content: tab.content, theme: editorTheme,
                                             delegate: self) { [weak self] error in
                self?.showError("粘贴图片失败", error: error)
            }
            session.editor.isEditable = canEdit
            sessions[tab.id] = session
        }
        let scrollOrigin = editorHost.subviews.first === activeSession.scroll
            ? activeSession.scroll.contentView.bounds.origin : activeSession.savedScrollOrigin
        if editorHost.subviews.first !== activeSession.scroll {
            editorHost.subviews.forEach { $0.removeFromSuperview() }
            let scroll = activeSession.scroll
            scroll.translatesAutoresizingMaskIntoConstraints = false
            editorHost.addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: editorHost.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: editorHost.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: editorHost.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: editorHost.trailingAnchor)
            ])
        }
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.makeFirstResponder(editor)
        editor.fitImagesToWidth()
        updatePreviewButton()
        if let scrollOrigin, let container = editor.textContainer {
            editor.layoutManager?.ensureLayout(for: container)
            activeSession.scroll.contentView.scroll(to: scrollOrigin)
            activeSession.scroll.reflectScrolledClipView(activeSession.scroll.contentView)
        }
        revealSelectedTab()
        refreshMarkdownPreview(resetScroll: true)
    }

    private func refreshMarkdownPreview(resetScroll: Bool = false) {
        guard previewPopover?.isShown == true, let markdownPreview,
              let storage = sessions[notebook.selectedID]?.editor.textStorage else { return }
        markdownPreview.update(NSAttributedString(attributedString: storage), theme: editorTheme, resetScroll: resetScroll)
    }

    @objc private func showDocumentPreview() {
        guard let content = window?.contentView else { return }
        if previewPopover?.isShown == true {
            previewPopover?.close()
            return
        }
        let preview = markdownPreview ?? MarkdownPreviewView(theme: editorTheme)
        markdownPreview = preview
        let popover = previewPopover ?? NSPopover()
        previewPopover = popover
        if popover.contentViewController == nil {
            let controller = NSViewController()
            controller.view = preview
            popover.contentViewController = controller
            popover.behavior = .semitransient
        }
        popover.appearance = NSAppearance(named: editorTheme.isDark ? .darkAqua : .aqua)
        popover.contentSize = NSSize(width: min(620, max(400, content.bounds.width - 32)), height: 500)
        popover.show(relativeTo: documentPreviewButton.bounds, of: documentPreviewButton, preferredEdge: .minY)
        refreshMarkdownPreview(resetScroll: true)
    }

    private func revealSelectedTab() {
        window?.contentView?.layoutSubtreeIfNeeded()
        guard let tab = tabStrip.arrangedSubviews.compactMap({ $0 as? NoteTabView })
            .first(where: { $0.id == notebook.selectedID }) else { return }
        let viewport = tabScroll.contentView
        let frame = viewport.convert(tab.bounds, from: tab)
        if frame.maxX > viewport.bounds.maxX {
            tabScroll.scroll(to: frame.maxX - viewport.bounds.width)
        } else if frame.minX < viewport.bounds.minX {
            tabScroll.scroll(to: frame.minX)
        }
    }

    private func rebuildTabs() {
        tabStrip.cancelDrag()
        tabStrip.arrangedSubviews.forEach {
            tabStrip.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for tab in notebook.tabs {
            let view = NoteTabView(id: tab.id, name: tab.name, selected: tab.id == notebook.selectedID,
                theme: theme,
                onSelect: { [weak self] in self?.selectTab(tab.id) ?? false },
                onRename: { [weak self] name in self?.renameTab(tab.id, to: name) ?? false },
                onClose: { [weak self] in self?.requestCloseTab(tab.id) })
            view.onWidthChange = { [weak self] in self?.updateTabViewportWidth() }
            tabStrip.addArrangedSubview(view)
        }
        addButton.isEnabled = canEdit
        updateTabViewportWidth()
    }

    private func updateTabViewportWidth() {
        let tabs = tabStrip.arrangedSubviews.compactMap { $0 as? NoteTabView }
        let preferredWidth = tabs.reduce(0) { $0 + $1.preferredWidth }
            + CGFloat(max(0, tabs.count - 1)) * tabStrip.spacing
        let availableWidth = rootView.bounds.width - Header.reservedWidth
        tabViewportWidth.constant = min(preferredWidth, max(0, availableWidth))
    }

    private func buildEditor(in panel: NSPanel) {
        let root = rootView
        root.wantsLayer = true
        panel.contentView = root

        editorHost.wantsLayer = true
        tabStrip.orientation = .horizontal
        tabStrip.alignment = .centerY
        tabStrip.spacing = 4
        tabStrip.translatesAutoresizingMaskIntoConstraints = false
        tabStrip.onMove = { [weak self] id, index in self?.moveTab(id, to: index) }
        tabScroll.documentView = tabStrip
        tabScroll.drawsBackground = false
        addButton.target = self
        addButton.action = #selector(addTab)
        addButton.toolTip = "新建便签 · ⌘T"

        documentPreviewButton.target = self
        documentPreviewButton.action = #selector(showDocumentPreview)
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        headerDivider.wantsLayer = true
        let actions = [documentPreviewButton, settingsButton]
        for (index, button) in actions.enumerated() {
            button.translatesAutoresizingMaskIntoConstraints = false
            headerActions.addSubview(button)
            NSLayoutConstraint.activate([
                button.leadingAnchor.constraint(equalTo: headerActions.leadingAnchor, constant: 3 + CGFloat(index) * 27),
                button.centerYAnchor.constraint(equalTo: headerActions.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: 25),
                button.heightAnchor.constraint(equalToConstant: 24)
            ])
        }

        hideButton.title = "隐藏 \(shortcut.display)"
        hideButton.target = self
        hideButton.action = #selector(hide)
        hideButton.bezelStyle = .inline
        hideButton.isBordered = false
        hideButton.font = .systemFont(ofSize: 11)
        hideButton.toolTip = "隐藏窗口，笔记会自动保存"
        previewButton.target = self
        previewButton.action = #selector(previewMermaid)
        previewButton.image = NSImage(systemSymbolName: "point.3.connected.trianglepath.dotted",
                                      accessibilityDescription: "Mermaid")
        previewButton.imagePosition = .imageLeading
        previewButton.bezelStyle = .inline
        previewButton.isBordered = false
        previewButton.font = .systemFont(ofSize: 11)
        previewButton.toolTip = "将光标放在 Mermaid 代码块里 · ⌥⌘M"
        previewButton.keyEquivalent = "m"
        previewButton.keyEquivalentModifierMask = [.option, .command]
        saveLabel.font = .systemFont(ofSize: 11)

        let footer = NSStackView(views: [saveLabel, NSView(), previewButton, hideButton])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 12
        for view in [tabScroll, addButton, headerActions, headerDivider, editorHost, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        tabViewportWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            tabStrip.heightAnchor.constraint(equalToConstant: 26),
            tabScroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 7),
            tabScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Header.tabsLeading),
            tabScroll.heightAnchor.constraint(equalToConstant: 32),
            tabViewportWidth,
            addButton.leadingAnchor.constraint(equalTo: tabScroll.trailingAnchor, constant: Header.addGap),
            addButton.trailingAnchor.constraint(lessThanOrEqualTo: headerActions.leadingAnchor, constant: -Header.actionsGap),
            addButton.topAnchor.constraint(equalTo: tabScroll.topAnchor),
            addButton.widthAnchor.constraint(equalToConstant: Header.addWidth),
            addButton.heightAnchor.constraint(equalToConstant: 26),

            headerActions.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Header.trailing),
            headerActions.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            headerActions.widthAnchor.constraint(equalToConstant: Header.actionsWidth),
            headerActions.heightAnchor.constraint(equalToConstant: 26),

            headerDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            headerDivider.topAnchor.constraint(equalTo: tabScroll.bottomAnchor),
            headerDivider.heightAnchor.constraint(equalToConstant: 1),
            editorHost.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
            editorHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            editorHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            editorHost.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -6),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 15),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -15),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            footer.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    @objc private func openSettings() { onOpenSettings?() }

    private func showError(_ title: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "\(error.localizedDescription)\n\n笔记路径：\(store.fileURL.path)"
        alert.addButton(withTitle: "知道了")
        if let window { alert.beginSheetModal(for: window) }
    }
}
