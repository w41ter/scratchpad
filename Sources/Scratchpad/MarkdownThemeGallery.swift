import AppKit
import ScratchpadCore

final class MarkdownThemeCard: NSButton {
    let themeID: MarkdownThemeID
    private let swatch = MarkdownThemeSwatch()
    private let caption = NSTextField(labelWithString: "")
    private let check = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill",
                                                    accessibilityDescription: nil) ?? NSImage())

    init(id: MarkdownThemeID) {
        themeID = id
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.pushOnPushOff)
        setAccessibilityLabel(id.menuTitle)
        toolTip = id.menuTitle
        caption.stringValue = id.title
        caption.font = .systemFont(ofSize: 14, weight: .medium)
        caption.lineBreakMode = .byTruncatingTail
        caption.maximumNumberOfLines = 1
        check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        for view in [swatch, caption, check] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 126),
            swatch.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            swatch.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            swatch.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            swatch.heightAnchor.constraint(equalToConstant: 98),
            caption.topAnchor.constraint(equalTo: swatch.bottomAnchor, constant: 6),
            caption.leadingAnchor.constraint(equalTo: swatch.leadingAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: swatch.trailingAnchor),
            check.topAnchor.constraint(equalTo: swatch.topAnchor, constant: 6),
            check.trailingAnchor.constraint(equalTo: swatch.trailingAnchor, constant: -6)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    func update(appTheme: AppTheme, selected: Bool) {
        state = selected ? .on : .off
        check.isHidden = !selected
        check.contentTintColor = appTheme.accent
        caption.textColor = selected ? appTheme.accent : appTheme.text
        swatch.palette = MarkdownTheme.resolve(themeID, isDarkApp: appTheme.isDark)
        swatch.border = selected ? appTheme.accent : appTheme.border
        swatch.isSelected = selected
        swatch.needsDisplay = true
    }
}

private final class MarkdownThemeSwatch: NSView {
    var palette = EditorTheme.solarizedLight
    var border = NSColor.separatorColor
    var isSelected = false
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let frame = bounds.insetBy(dx: 1.5, dy: 1.5)
        let background = NSBezierPath(roundedRect: frame, xRadius: 8, yRadius: 8)
        palette.background.setFill()
        background.fill()

        NSGraphicsContext.saveGraphicsState()
        background.addClip()
        let gutter = bounds.width * 0.20
        palette.codeBackground.setFill()
        NSRect(x: 0, y: 0, width: gutter, height: bounds.height).fill()

        func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: NSColor) {
            guard width > 0 else { return }
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height),
                         xRadius: height / 2, yRadius: height / 2).fill()
        }

        let x = gutter + 14
        let width = max(0, bounds.width - x - 14)
        line(9, 21, max(0, gutter - 19), 2.5, palette.blue)
        line(9, 33, max(0, gutter - 16), 2, palette.muted.withAlphaComponent(0.45))
        line(9, 44, max(0, gutter - 22), 2, palette.muted.withAlphaComponent(0.45))
        line(x, 20, width * 0.56, 5, palette.text)
        line(x, 38, width, 3, palette.muted.withAlphaComponent(0.6))
        line(x, 49, width * 0.41, 3, palette.muted.withAlphaComponent(0.6))
        line(x + width * 0.47, 49, width * 0.29, 3, palette.blue)
        line(x, 62, width, 20, palette.codeBackground)
        for (index, token) in [palette.violet, palette.cyan, palette.green].enumerated() {
            line(x + width * 0.09 + CGFloat(index) * width * 0.25, 70, width * 0.18, 4, token)
        }
        NSGraphicsContext.restoreGraphicsState()

        border.setStroke()
        background.lineWidth = isSelected ? 2.5 : 1
        background.stroke()
    }
}
