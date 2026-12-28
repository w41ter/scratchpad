import AppKit
import ScratchpadCore

enum MarkdownTheme {
    static func resolve(_ id: MarkdownThemeID, isDarkApp: Bool) -> EditorTheme {
        switch id {
        case .auto: return isDarkApp ? inkNight : xuanPaper
        case .solarizedLight: return .solarizedLight
        case .xuanPaper: return xuanPaper
        case .inkNight: return inkNight
        case .deepSea: return deepSea
        }
    }

    // GitHub Markdown's light palette with a slightly warm paper tone.
    private static let xuanPaper = EditorTheme(
        isDark: false,
        background: color(0xfcfcfb), codeBackground: color(0xf0f2f5), text: color(0x1f2328),
        secondary: color(0x444d56), muted: color(0x59636e), blue: color(0x055fcb),
        cyan: color(0x0550ae), green: color(0x116329), violet: color(0x6639ba), orange: color(0xb12c3b)
    )

    // GitHub's dark syntax colors on a neutral charcoal surface.
    private static let inkNight = EditorTheme(
        isDark: true,
        background: color(0x242528), codeBackground: color(0x2e3035), text: color(0xe6e9ef),
        secondary: color(0xb8c0cc), muted: color(0x9da8b5), blue: color(0x79b8ff),
        cyan: color(0xa5d6ff), green: color(0x90dca5), violet: color(0xd2a8ff), orange: color(0xffa68e)
    )

    // Tokyo Night Storm's cool blues and saturated syntax colors.
    private static let deepSea = EditorTheme(
        isDark: true,
        background: color(0x1b2030), codeBackground: color(0x24283b), text: color(0xd5def6),
        secondary: color(0xa9b1d6), muted: color(0x9aa5c9), blue: color(0x8db1ff),
        cyan: color(0x7dcfff), green: color(0x9ece6a), violet: color(0xbb9af7), orange: color(0xff9e64)
    )
}

extension MarkdownTheme {
    static func makeMenu(target: AnyObject? = nil, action: Selector? = nil) -> NSMenu {
        let menu = NSMenu(title: "编辑器配色")
        menu.autoenablesItems = false

        func add(_ id: MarkdownThemeID) {
            let item = NSMenuItem(title: id.menuTitle, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = id.rawValue
            if let isDark = id.isDark {
                let palette = resolve(id, isDarkApp: isDark)
                item.image = NSImage(size: NSSize(width: 16, height: 14), flipped: false) { rect in
                    let swatch = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                    palette.background.setFill()
                    swatch.fill()
                    palette.muted.setStroke()
                    swatch.stroke()
                    palette.blue.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 6, y: 5, width: 4, height: 4)).fill()
                    return true
                }
            }
            menu.addItem(item)
        }

        add(.auto)
        for (isDark, title) in [(false, "浅色"), (true, "深色")] {
            menu.addItem(.separator())
            if #available(macOS 14, *) {
                menu.addItem(.sectionHeader(title: title))
            } else {
                let heading = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                heading.isEnabled = false
                menu.addItem(heading)
            }
            for id in MarkdownThemeID.allCases where id.isDark == isDark { add(id) }
        }
        return menu
    }
}
