import AppKit
import ScratchpadCore

struct AppTheme {
    let isDark: Bool
    let background: NSColor
    let surface: NSColor
    let border: NSColor
    let text: NSColor
    let secondary: NSColor
    let accent: NSColor
    let error: NSColor
    let success: NSColor

    var sidebar: NSColor { isDark ? color(0x1e1e20) : color(0xededf0) }
    var tabSelection: NSColor { isDark ? color(0x39393d) : color(0xffffff) }
    var tabHover: NSColor { text.withAlphaComponent(0.055) }

    static let light = AppTheme(isDark: false,
        background: color(0xf5f5f7), surface: color(0xffffff), border: color(0xdcdce0),
        text: color(0x232327), secondary: color(0x62626b), accent: color(0x005ec4),
        error: color(0xa82029), success: color(0x246745))

    static let dark = AppTheme(isDark: true,
        background: color(0x242426), surface: color(0x2e2e30), border: color(0x434347),
        text: color(0xededf0), secondary: color(0xb3b3bc), accent: color(0x76baff),
        error: color(0xffa6a8), success: color(0x8bd4ac))

    static func resolve(mode: ThemeMode, effectiveAppearance: NSAppearance? = NSApp?.effectiveAppearance) -> AppTheme {
        switch mode {
        case .light: return .light
        case .dark: return .dark
        case .system:
            return effectiveAppearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }
}

extension ThemeMode {
    var windowAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
