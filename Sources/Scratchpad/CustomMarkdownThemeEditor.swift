import AppKit
import ScratchpadCore

final class CustomMarkdownThemeEditor: NSWindowController, NSTextFieldDelegate {
    private static let sample = """
    # Markdown 配色

    正文 · **粗体** · _斜体_ · [链接](https://ex.com)
    > 引用内容
    - [x] 列表项与 `行内代码`

    ```swift
    let count = 42 // 注释
    print("Scratchpad")
    ```
    """

    private struct ColorControls {
        let well: NSColorWell
        let hex: NSTextField
    }

    private(set) var draft: CustomMarkdownTheme
    private let basePalette: EditorTheme
    private let preview: NoteEditorSession
    private let nameField = NSTextField()
    private let status = NSTextField(labelWithString: "")
    private let saveButton = NSButton(title: "保存", target: nil, action: nil)
    private var controls: [MarkdownColorRole: ColorControls] = [:]
    private var invalidColors: Set<MarkdownColorRole> = []

    init(theme: CustomMarkdownTheme, layout: EditorLayout, isNew: Bool) {
        draft = theme
        basePalette = MarkdownTheme.resolve(theme.base, isDarkApp: theme.isDark)
        preview = NoteEditorSession(content: NSAttributedString(string: Self.sample),
                                    theme: MarkdownTheme.resolve(theme), layout: layout,
                                    delegate: nil, onPasteError: { _ in })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 724, height: 422),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = isNew ? "复制并编辑主题" : "编辑主题"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent(in: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildContent(in window: NSWindow) {
        let content = NSView()
        window.contentView = content

        let nameLabel = NSTextField(labelWithString: "主题名称")
        nameField.stringValue = draft.name
        nameField.delegate = self
        nameField.setAccessibilityLabel(nameLabel.stringValue)
        let appearance = NSTextField(labelWithString: draft.isDark ? "深色主题" : "浅色主题")
        appearance.textColor = .secondaryLabelColor
        let nameRow = NSStackView(views: [nameLabel, nameField, appearance])
        nameRow.alignment = .centerY
        nameRow.spacing = 10

        let palette = MarkdownTheme.resolve(draft)
        let form = NSStackView(views: MarkdownColorRole.allCases.map { colorRow($0, palette: palette) })
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 5
        form.setHuggingPriority(.required, for: .horizontal)

        preview.editor.isEditable = false
        preview.editor.isSelectable = false
        preview.scroll.setAccessibilityLabel("Markdown 配色样例")
        preview.scroll.wantsLayer = true
        preview.scroll.layer?.cornerRadius = 8
        preview.scroll.layer?.borderColor = NSColor.separatorColor.cgColor
        preview.scroll.layer?.borderWidth = 1
        let columns = NSView()
        for view in [form, preview.scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            columns.addSubview(view)
        }
        NSLayoutConstraint.activate([
            form.leadingAnchor.constraint(equalTo: columns.leadingAnchor),
            form.topAnchor.constraint(equalTo: columns.topAnchor),
            form.bottomAnchor.constraint(lessThanOrEqualTo: columns.bottomAnchor),
            preview.scroll.leadingAnchor.constraint(equalTo: form.trailingAnchor, constant: 20),
            preview.scroll.trailingAnchor.constraint(equalTo: columns.trailingAnchor),
            preview.scroll.topAnchor.constraint(equalTo: columns.topAnchor),
            preview.scroll.bottomAnchor.constraint(equalTo: columns.bottomAnchor)
        ])

        status.font = .systemFont(ofSize: 12)
        status.textColor = .systemRed
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelEditing))
        cancel.keyEquivalent = "\u{1b}"
        saveButton.target = self
        saveButton.action = #selector(saveEditing)
        saveButton.keyEquivalent = "\r"
        let actions = NSStackView(views: [status, NSView(), cancel, saveButton])
        actions.alignment = .centerY

        let stack = NSStackView(views: [nameRow, columns, actions])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18)
        ])
        window.initialFirstResponder = nameField
        updateValidation()
    }

    private func colorRow(_ role: MarkdownColorRole, palette: EditorTheme) -> NSView {
        let label = NSTextField(labelWithString: role.title)
        let current = palette.markdownColor(role)
        let well = NSColorWell()
        well.colorWellStyle = .minimal
        well.isContinuous = true
        well.color = current
        well.target = self
        well.action = #selector(colorWellChanged(_:))
        well.setAccessibilityLabel("\(role.title)颜色")
        let hex = NSTextField(string: current.htmlHex.uppercased())
        hex.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        hex.delegate = self
        hex.setAccessibilityLabel("\(role.title)十六进制颜色")
        controls[role] = ColorControls(well: well, hex: hex)
        let row = NSStackView(views: [label, well, hex])
        row.alignment = .centerY
        row.spacing = 8
        label.widthAnchor.constraint(equalToConstant: 58).isActive = true
        well.widthAnchor.constraint(equalToConstant: 32).isActive = true
        well.heightAnchor.constraint(equalToConstant: 25).isActive = true
        hex.widthAnchor.constraint(equalToConstant: 88).isActive = true
        return row
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let value = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
        if field === nameField {
            updateValidation(name: value)
            return
        }
        guard let (role, control) = controls.first(where: { $0.value.hex === field }) else { return }
        let rgb = MarkdownColorRole.rgb(from: value)
        if let rgb {
            control.well.color = color(rgb)
            updateColor(rgb, for: role)
            invalidColors.remove(role)
        } else {
            invalidColors.insert(role)
        }
        control.hex.textColor = rgb == nil ? .systemRed : .controlTextColor
        updateValidation()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field !== nameField,
              let rgb = MarkdownColorRole.rgb(from: field.stringValue) else { return }
        field.stringValue = color(rgb).htmlHex.uppercased()
    }

    @objc private func colorWellChanged(_ sender: NSColorWell) {
        guard let (role, control) = controls.first(where: { $0.value.well === sender }),
              let rgb = MarkdownColorRole.rgb(from: sender.color.htmlHex) else { return }
        control.hex.stringValue = color(rgb).htmlHex.uppercased()
        control.hex.textColor = .controlTextColor
        invalidColors.remove(role)
        updateColor(rgb, for: role)
        updateValidation()
    }

    private func updateColor(_ rgb: UInt32, for role: MarkdownColorRole) {
        let chosen = color(rgb)
        guard preview.editor.theme.markdownColor(role) != chosen else { return }
        draft.colors[role] = chosen == basePalette.markdownColor(role) ? nil : rgb
        preview.apply(theme: MarkdownTheme.resolve(draft))
    }

    private func updateValidation(name: String? = nil) {
        let hasName = !(name ?? nameField.stringValue).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        saveButton.isEnabled = hasName && invalidColors.isEmpty
        if !hasName {
            status.stringValue = "请输入主题名称"
        } else {
            status.stringValue = invalidColors.isEmpty ? "" : "颜色格式为 #RRGGBB"
        }
    }

    @objc private func saveEditing() {
        window?.makeFirstResponder(nil)
        updateValidation()
        guard saveButton.isEnabled else { return }
        draft.name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(.OK)
    }

    @objc private func cancelEditing() { finish(.cancel) }

    private func finish(_ response: NSApplication.ModalResponse) {
        guard let window, let parent = window.sheetParent else { return }
        for control in controls.values { control.well.deactivate() }
        parent.endSheet(window, returnCode: response)
    }
}

private extension MarkdownColorRole {
    var title: String {
        switch self {
        case .background: return "背景"
        case .text: return "正文"
        case .heading: return "标题"
        case .link: return "链接"
        case .bold: return "粗体"
        case .italic: return "斜体"
        case .quote: return "引用"
        case .inlineCode: return "行内代码"
        case .codeBackground: return "代码底色"
        }
    }
}
