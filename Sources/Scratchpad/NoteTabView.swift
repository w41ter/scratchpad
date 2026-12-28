import AppKit

final class NoteTabView: NSView, NSTextFieldDelegate {
    let id: UUID
    let nameButton: NSButton
    let closeButton = NSButton()
    private let isSelected: Bool
    var theme: AppTheme {
        didSet { applyTheme() }
    }
    private let nameField = NSTextField()
    private let onSelect: () -> Bool
    private let onRename: (String) -> Bool
    private let onClose: () -> Void
    private let baseNameWidth: CGFloat
    private static let height: CGFloat = 26
    private static let sidePadding: CGFloat = 18
    private var nameWidthConstraint: NSLayoutConstraint!
    private var tabWidthConstraint: NSLayoutConstraint!
    var preferredWidth: CGFloat { tabWidthConstraint.constant }
    var onWidthChange: (() -> Void)?
    private var isRenaming = false
    private var tracking: NSTrackingArea?
    private var mouseDownPoint: NSPoint?
    private var isDragging = false
    private(set) var isHovered = false

    init(id: UUID, name: String, selected: Bool,
         theme: AppTheme = .light, onSelect: @escaping () -> Bool,
         onRename: @escaping (String) -> Bool, onClose: @escaping () -> Void) {
        self.id = id
        isSelected = selected
        self.theme = theme
        self.onSelect = onSelect
        self.onRename = onRename
        self.onClose = onClose
        nameButton = NSButton(title: name, target: nil, action: nil)
        let sizingFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        baseNameWidth = min(132, max(24, ceil((name as NSString).size(withAttributes: [.font: sizingFont]).width) + 4))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = selected ? Self.height / 2 : 7
        layer?.borderWidth = selected ? 1 : 0
        layer?.masksToBounds = false
        nameButton.target = self
        nameButton.action = #selector(editName)
        nameButton.isBordered = false
        nameButton.font = selected ? sizingFont : .systemFont(ofSize: 12, weight: .regular)
        nameButton.alignment = .center
        nameButton.cell?.lineBreakMode = .byTruncatingTail
        toolTip = selected ? "点击名称编辑，拖动调整顺序" : "点击切换，拖动调整顺序"
        nameButton.setAccessibilityLabel(selected ? "当前便签 \(name)" : "便签 \(name)")
        nameField.stringValue = name
        nameField.font = .systemFont(ofSize: 12)
        nameField.isBordered = false
        nameField.drawsBackground = true
        nameField.wantsLayer = true
        nameField.layer?.cornerRadius = 6
        nameField.layer?.masksToBounds = true
        nameField.delegate = self
        nameField.isHidden = true
        nameField.focusRingType = .none
        nameField.setAccessibilityLabel("编辑便签名称")
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "删除便签")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .regular))
        closeButton.isHidden = true
        closeButton.target = self
        closeButton.action = #selector(closeTab)
        closeButton.isBordered = false
        closeButton.toolTip = "删除 \(name)"
        for view in [nameButton, nameField, closeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        nameWidthConstraint = nameButton.widthAnchor.constraint(equalToConstant: baseNameWidth)
        tabWidthConstraint = widthAnchor.constraint(equalToConstant: baseNameWidth + 2 * Self.sidePadding)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            // Keep the title centered while reserving room to close the note.
            tabWidthConstraint,
            nameWidthConstraint,
            nameButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            nameButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameField.leadingAnchor.constraint(equalTo: nameButton.leadingAnchor),
            nameField.trailingAnchor.constraint(equalTo: nameButton.trailingAnchor),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 12),
            closeButton.heightAnchor.constraint(equalToConstant: 12)
        ])
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
        // Rebuilding the strip must preserve hover under a stationary pointer.
        if let window, window.isVisible {
            let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            updateHover(visibleRect.contains(point))
        } else {
            updateHover(false)
        }
    }

    override func mouseEntered(with event: NSEvent) { updateHover(true) }
    override func mouseExited(with event: NSEvent) { updateHover(false) }

    private func applyTheme() {
        nameButton.contentTintColor = isSelected ? theme.text : theme.secondary
        layer?.borderColor = theme.text.withAlphaComponent(theme.isDark ? 0.08 : 0.09).cgColor
        nameField.textColor = theme.text
        nameField.backgroundColor = theme.surface
        closeButton.contentTintColor = theme.secondary
        updateHover(isHovered)
    }

    private func updateHover(_ hovered: Bool) {
        isHovered = hovered
        if isSelected {
            layer?.backgroundColor = theme.tabSelection.cgColor
        } else {
            let background: NSColor = hovered ? theme.tabHover : .clear
            layer?.backgroundColor = background.cgColor
        }
        closeButton.isHidden = !hovered
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        // Keep the button action for keyboard and accessibility, and track mouse gestures on the whole tab.
        return hit === nameButton ? self : hit
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = event.locationInWindow
        guard isDragging || hypot(point.x - start.x, point.y - start.y) >= 5 else { return }
        isDragging = true
        (superview as? NoteTabStrip)?.updateDrag(from: self, at: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        mouseDownPoint = nil
        let point = event.locationInWindow
        if isDragging {
            isDragging = false
            (superview as? NoteTabStrip)?.finishDrag(from: self, at: point)
        } else if visibleRect.contains(convert(point, from: nil)) {
            if !nameButton.isHidden, nameButton.frame.contains(convert(start, from: nil)),
               nameButton.frame.contains(convert(point, from: nil)) {
                editName()
            } else {
                _ = onSelect()
            }
        }
    }

    @objc func editName() {
        guard onSelect(), isSelected else { return }
        beginRenaming()
    }

    func beginRenaming() {
        isRenaming = true
        nameButton.isHidden = true
        nameField.isHidden = false
        setRenameWidth(for: nameField.stringValue)
        window?.contentView?.layoutSubtreeIfNeeded()
        scrollToVisible(bounds)
        nameField.selectText(nil)
        updateHover(isHovered)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard isRenaming else { return }
        let text = (nameField.currentEditor() as? NSTextView)?.string ?? nameField.stringValue
        setRenameWidth(for: text)
        scrollToVisible(bounds)
    }

    private func setRenameWidth(for text: String) {
        let textWidth = ceil((text as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 12)
        ]).width)
        let width = min(240, max(48, textWidth + 24))
        nameWidthConstraint.constant = width
        tabWidthConstraint.constant = width + 2 * Self.sidePadding
        onWidthChange?()
        superview?.layoutSubtreeIfNeeded()
    }

    private func restoreNameWidth() {
        nameWidthConstraint.constant = baseNameWidth
        tabWidthConstraint.constant = baseNameWidth + 2 * Self.sidePadding
        onWidthChange?()
        superview?.layoutSubtreeIfNeeded()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard isRenaming else { return }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        finishRenaming()
        if !name.isEmpty, name != nameButton.title { _ = onRename(name) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        finishRenaming()
        window?.makeFirstResponder(nil)
        return true
    }

    private func finishRenaming() {
        isRenaming = false
        nameField.stringValue = nameButton.title
        nameField.isHidden = true
        nameButton.isHidden = false
        restoreNameWidth()
    }

    @objc private func closeTab() { onClose() }
}
