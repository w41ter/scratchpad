import AppKit
import ScratchpadCore

enum MarkdownTheme {
    static func resolve(_ configuration: MarkdownThemeConfiguration, isDarkApp: Bool) -> EditorTheme {
        switch configuration.effectiveTheme(isDark: isDarkApp) {
        case .preset(let id):
            return resolve(id, isDarkApp: isDarkApp)
        case .custom(let id):
            if let theme = configuration.customTheme(id) { return resolve(theme) }
            return resolve(.auto, isDarkApp: isDarkApp)
        }
    }

    static func resolve(_ theme: CustomMarkdownTheme) -> EditorTheme {
        resolve(theme.base, isDarkApp: theme.isDark).applying(theme.colors)
    }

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
        background: color(0xfcfcfb), codeBackground: color(0xe8edf3), text: color(0x1f2328),
        secondary: color(0x444d56), muted: color(0x59636e), blue: color(0x055fcb),
        cyan: color(0x00685e), green: color(0x116329), violet: color(0x6639ba), orange: color(0xb12c3b)
    )

    // GitHub's dark syntax colors on a neutral charcoal surface.
    private static let inkNight = EditorTheme(
        isDark: true,
        background: color(0x242528), codeBackground: color(0x31363e), text: color(0xe6e9ef),
        secondary: color(0xb8c0cc), muted: color(0x9da8b5), blue: color(0x79b8ff),
        cyan: color(0x67d8d0), green: color(0x90dca5), violet: color(0xd2a8ff), orange: color(0xffa68e)
    )

    // Tokyo Night Storm's cool blues and saturated syntax colors.
    private static let deepSea = EditorTheme(
        isDark: true,
        background: color(0x1b2030), codeBackground: color(0x2b3249), text: color(0xd5def6),
        secondary: color(0xa9b1d6), muted: color(0x9aa5c9), blue: color(0x8db1ff),
        cyan: color(0x62d9e2), green: color(0x9ece6a), violet: color(0xbb9af7), orange: color(0xff9e64)
    )
}

extension MarkdownTheme {
    static func populateMenu(_ menu: NSMenu, configuration: MarkdownThemeConfiguration,
                             target: AnyObject, action: Selector) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        func add(_ selection: MarkdownThemeSelection) {
            let title: String
            let palette: EditorTheme?
            switch selection {
            case .preset(let id):
                title = id.menuTitle
                palette = id.isDark.map { resolve(id, isDarkApp: $0) }
            case .custom(let id):
                guard let custom = configuration.customTheme(id) else { return }
                title = custom.name
                palette = resolve(custom)
            }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = selection.rawValue
            item.state = selection == configuration.selection ? .on : .off
            if let palette {
                item.image = NSImage(size: NSSize(width: 16, height: 14), flipped: false) { rect in
                    let swatch = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                    palette.background.setFill()
                    swatch.fill()
                    palette.muted.setStroke()
                    swatch.stroke()
                    palette.markdownColor(.heading).setFill()
                    NSBezierPath(ovalIn: NSRect(x: 6, y: 5, width: 4, height: 4)).fill()
                    return true
                }
            }
            menu.addItem(item)
        }

        add(.automatic)
        for (isDark, title) in [(false, "浅色"), (true, "深色")] {
            menu.addItem(.separator())
            if #available(macOS 14, *) {
                menu.addItem(.sectionHeader(title: title))
            } else {
                let heading = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                heading.isEnabled = false
                menu.addItem(heading)
            }
            for selection in configuration.choices(isDark: isDark) { add(selection) }
        }
    }
}
