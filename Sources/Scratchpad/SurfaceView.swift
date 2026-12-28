import AppKit

final class SurfaceView: NSView {
    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.borderWidth = 1
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func apply(fill: NSColor, border: NSColor) {
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = border.cgColor
    }
}

extension NSButton {
    static func symbolButton(_ symbol: String, label: String) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .inline
        button.isBordered = false
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)) {
            image.alignmentRect = NSRect(origin: .zero, size: image.size)
            button.image = image
        }
        button.imagePosition = .imageOnly
        button.title = ""
        button.setAccessibilityLabel(label)
        button.toolTip = label
        return button
    }
}
