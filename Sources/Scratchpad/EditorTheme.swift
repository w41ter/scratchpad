import AppKit
import ScratchpadCore

/// Colors for the editing surface and its Markdown and code tokens.
struct EditorTheme {
    let isDark: Bool
    var background: NSColor
    var codeBackground: NSColor
    var text: NSColor
    let secondary: NSColor
    let muted: NSColor
    let blue: NSColor
    let cyan: NSColor
    let green: NSColor
    let violet: NSColor
    let orange: NSColor
    private(set) var customColors: [MarkdownColorRole: UInt32] = [:]

    static let solarizedLight = EditorTheme(
        isDark: false,
        background: color(0xfdf6e3), codeBackground: color(0xeae0c7), text: color(0x344951),
        secondary: color(0x51636b), muted: color(0x53666e), blue: color(0x005ba9),
        cyan: color(0x006b61), green: color(0x4c6414), violet: color(0x6345a4),
        orange: color(0xa43617)
    )

    var selection: NSColor {
        background.blended(withFraction: isDark ? 0.34 : 0.23, of: blue) ?? codeBackground
    }

    var backgroundHex: String { background.htmlHex }

    func applying(_ colors: [MarkdownColorRole: UInt32]) -> Self {
        var result = self
        result.customColors = colors.filter { $0.value <= 0xffffff }
        result.background = result.markdownColor(.background)
        result.text = result.markdownColor(.text)
        result.codeBackground = result.markdownColor(.codeBackground)
        return result
    }

    func markdownColor(_ role: MarkdownColorRole) -> NSColor {
        if let value = customColors[role] { return color(value) }
        switch role {
        case .background: return background
        case .text: return text
        case .codeBackground: return codeBackground
        case .heading, .link: return blue
        case .bold: return orange
        case .italic: return violet
        case .quote: return secondary
        case .inlineCode: return cyan
        }
    }
}

extension NSColor {
    var htmlHex: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02x%02x%02x",
                      Int(round(rgb.redComponent * 255)),
                      Int(round(rgb.greenComponent * 255)),
                      Int(round(rgb.blueComponent * 255)))
    }
}
