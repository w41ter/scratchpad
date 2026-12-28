import AppKit

/// Colors for the editing surface and its Markdown and code tokens.
struct EditorTheme {
    let isDark: Bool
    let background: NSColor
    let codeBackground: NSColor
    let text: NSColor
    let secondary: NSColor
    let muted: NSColor
    let blue: NSColor
    let cyan: NSColor
    let green: NSColor
    let violet: NSColor
    let orange: NSColor

    static let solarizedLight = EditorTheme(
        isDark: false,
        background: color(0xfdf6e3), codeBackground: color(0xeee8d5), text: color(0x435f68),
        secondary: color(0x435f68), muted: color(0x50666c), blue: color(0x125e90),
        cyan: color(0x106c65), green: color(0x536500), violet: color(0x55569c),
        orange: color(0x9e390f)
    )

    var selection: NSColor {
        background.blended(withFraction: isDark ? 0.34 : 0.23, of: blue) ?? codeBackground
    }

    var backgroundHex: String { background.htmlHex }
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
