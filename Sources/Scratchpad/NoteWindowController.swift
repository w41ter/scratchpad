import AppKit
import ScratchpadCore

private final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    private let store: NotebookStore
    private(set) var notebook = Notebook()
    private var sessions: [UUID: NoteEditorSession] = [:]
    private var activeSession: NoteEditorSession { sessions[notebook.selectedID]! }
    private var editor: NoteTextView { activeSession.editor }
    private let editorHost = NSView()
    private let tabStrip = NoteTabStrip(frame: .zero)
    private let tabScroll = OverlayScrollView(orientation: .horizontal)
    private let addButton = NSButton(title: "+", target: nil, action: nil)
    private let saveLabel = NSTextField(labelWithString: "已保存")
    private let hideButton = NSButton()
    private let previewButton = NSButton(title: "预览当前图", target: nil, action: nil)
    private var diagramPreview: MermaidPreview?
    private let theme = EditorTheme.solarizedLight
    private let frameAutosaveName: NSWindow.FrameAutosaveName
    private var shortcut: KeyboardShortcut
    private var saveTimer: Timer?
    private var isDirty = false
    private var loadError: Error?
    private var canEdit = true

    init(store: NoteStore, shortcut: KeyboardShortcut = .defaultValue,
         frameAutosaveName: NSWindow.FrameAutosaveName = "ScratchpadNoteWindow") {
        self.store = NotebookStore(legacyStore: store)
        self.shortcut = shortcut
        self.frameAutosaveName = frameAutosaveName
        let panel = NotePanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 700),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        panel.title = "scratchpad"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 480, height: 300)
        panel.appearance = NSAppearance(named: .aqua)
        panel.backgroundColor = theme.background
        panel.titlebarAppearsTransparent = true
        if !panel.setFrameUsingName(frameAutosaveName, force: true) { panel.center() }
        panel.setFrameAutosaveName(frameAutosaveName)
        super.init(window: panel)
        panel.delegate = self
        loadNotebook()
        buildEditor(in: panel)
        rebuildTabs()
        displaySelectedTab()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateShortcut(_ shortcut: KeyboardShortcut) {
        self.shortcut = shortcut
        hideButton.title = "隐藏 \(shortcut.display)"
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
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
        editor.fitImagesToWidth()
        if let loadError {
            self.loadError = nil
            showError("笔记读取失败", error: loadError)
        }
    }

    @objc func hide() {
        tabStrip.cancelDrag()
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
        if sessions[notebook.selectedID] != nil { editor.fitImagesToWidth() }
        saveWindowFrame()
    }

    func textDidChange(_ notification: Notification) {
        updatePreviewButton()
        guard canEdit else { return }
        isDirty = true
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
        previewButton.contentTintColor = canPreview ? theme.blue : theme.muted
    }

    @objc private func previewMermaid() {
        guard let window, window.attachedSheet == nil, let block = currentMermaidBlock(),
              let storage = editor.textStorage else { return }
        let preview = diagramPreview ?? MermaidPreview()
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
        guard canEdit, let storage = editor.textStorage,
              let index = notebook.tabs.firstIndex(where: { $0.id == notebook.selectedID }) else { return false }
        var updated = notebook
        updated.tabs[index].content = NSAttributedString(attributedString: storage)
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
        alert.messageText = "关闭“\(tab.name)”？"
        alert.informativeText = "确认后会删除这个 tab 及其内容。"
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
            saveLabel.stringValue = "读取失败 · 原文件已保留"
            saveLabel.textColor = theme.red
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
            saveLabel.stringValue = "已保存"
            saveLabel.textColor = theme.secondary
            saveLabel.toolTip = store.fileURL.path
            return true
        } catch {
            saveLabel.stringValue = "保存失败 · ⌘S 重试"
            saveLabel.textColor = theme.red
            saveLabel.toolTip = error.localizedDescription
            return false
        }
    }

    private func displaySelectedTab() {
        if sessions[notebook.selectedID] == nil {
            let tab = notebook.tabs.first { $0.id == notebook.selectedID }!
            let session = NoteEditorSession(content: tab.content, delegate: self) { [weak self] error in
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
        if let tabView = tabStrip.arrangedSubviews.compactMap({ $0 as? NoteTabView }).first(where: { $0.id == notebook.selectedID }) {
            tabStrip.scrollToVisible(tabView.frame)
        }
    }

    private func rebuildTabs() {
        tabStrip.cancelDrag()
        tabStrip.arrangedSubviews.forEach {
            tabStrip.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for (index, tab) in notebook.tabs.enumerated() {
            let view = NoteTabView(id: tab.id, name: tab.name, selected: tab.id == notebook.selectedID,
                showsSeparator: index > 0,
                onSelect: { [weak self] in self?.selectTab(tab.id) ?? false },
                onRename: { [weak self] name in self?.renameTab(tab.id, to: name) ?? false },
                onClose: { [weak self] in self?.requestCloseTab(tab.id) })
            tabStrip.addArrangedSubview(view)
        }
        addButton.isEnabled = canEdit
    }

    private func buildEditor(in panel: NSPanel) {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = theme.background.cgColor
        panel.contentView = root

        tabStrip.orientation = .horizontal
        tabStrip.alignment = .centerY
        tabStrip.spacing = 0
        tabStrip.translatesAutoresizingMaskIntoConstraints = false
        tabStrip.onMove = { [weak self] id, index in self?.moveTab(id, to: index) }
        tabScroll.documentView = tabStrip
        tabScroll.drawsBackground = false
        addButton.target = self
        addButton.action = #selector(addTab)
        addButton.isBordered = false
        addButton.title = ""
        addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "创建新 tab")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        addButton.contentTintColor = theme.blue
        addButton.toolTip = "创建新 tab"
        addButton.setAccessibilityLabel("创建新 tab")
        let tabBar = NSView()
        for view in [tabScroll, addButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            tabBar.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tabStrip.heightAnchor.constraint(equalToConstant: 26),
            tabScroll.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            tabScroll.topAnchor.constraint(equalTo: tabBar.topAnchor),
            tabScroll.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor),
            tabScroll.trailingAnchor.constraint(equalTo: addButton.leadingAnchor, constant: -4),
            addButton.topAnchor.constraint(equalTo: tabBar.topAnchor),
            addButton.trailingAnchor.constraint(equalTo: tabBar.trailingAnchor),
            addButton.widthAnchor.constraint(equalToConstant: 24),
            addButton.heightAnchor.constraint(equalToConstant: 26)
        ])

        hideButton.title = "隐藏 \(shortcut.display)"
        hideButton.target = self
        hideButton.action = #selector(hide)
        hideButton.bezelStyle = .inline
        hideButton.isBordered = false
        hideButton.font = .systemFont(ofSize: 11)
        hideButton.contentTintColor = theme.secondary
        hideButton.toolTip = "隐藏窗口，笔记会自动保存"
        previewButton.target = self
        previewButton.action = #selector(previewMermaid)
        previewButton.bezelStyle = .inline
        previewButton.isBordered = false
        previewButton.font = .systemFont(ofSize: 11)
        previewButton.toolTip = "将光标放在 Mermaid 代码块里 · ⌥⌘M"
        previewButton.keyEquivalent = "m"
        previewButton.keyEquivalentModifierMask = [.option, .command]
        previewButton.isEnabled = false
        saveLabel.font = .systemFont(ofSize: 11)
        if canEdit { saveLabel.textColor = theme.secondary }
        let hint = NSTextField(labelWithString: "⌘V 贴图 · 始终置顶")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = theme.secondary
        let dot = NSTextField(labelWithString: "·")
        dot.textColor = theme.muted
        let footer = NSStackView(views: [saveLabel, NSView(), previewButton, hideButton, dot, hint])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = theme.chrome.cgColor
        let tabDivider = NSView()
        tabDivider.wantsLayer = true
        tabDivider.layer?.backgroundColor = theme.chrome.cgColor
        for view in [tabBar, tabDivider, editorHost, divider, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 2),
            tabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 4),
            tabBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            tabBar.heightAnchor.constraint(equalToConstant: 32),
            tabDivider.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            tabDivider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tabDivider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            tabDivider.heightAnchor.constraint(equalToConstant: 1),
            editorHost.topAnchor.constraint(equalTo: tabDivider.bottomAnchor),
            editorHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            editorHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            editorHost.bottomAnchor.constraint(equalTo: divider.topAnchor),
            divider.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            divider.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -6),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            footer.heightAnchor.constraint(equalToConstant: 16)
        ])
    }

    private func showError(_ title: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "\(error.localizedDescription)\n\n笔记路径：\(store.fileURL.path)"
        alert.addButton(withTitle: "知道了")
        if let window { alert.beginSheetModal(for: window) }
    }
}
