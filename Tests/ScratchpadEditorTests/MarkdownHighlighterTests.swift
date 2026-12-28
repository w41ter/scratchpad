import AppKit
import XCTest
@testable import Scratchpad

final class MarkdownHighlighterTests: XCTestCase {
    private var editor: NoteTextView!
    private let theme = EditorTheme.solarizedLight

    override func setUp() {
        _ = NSApplication.shared
        editor = NoteTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
    }

    func testHighlighterColorsMarkdownAndKeepsTextAndSelection() throws {
        let source = "# 标题 🙂\n**bold** _emphasis_ [link](https://example.com)\n- [ ] todo"
        editor.string = source
        editor.normalizeTextStyle()
        editor.setSelectedRange(NSRange(location: 5, length: 2))
        let before = try XCTUnwrap(editor.contentForSaving())
        editor.refreshHighlighting()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 5, length: 2))
        XCTAssertEqual(editor.contentForSaving(), before)
        XCTAssertEqual(color(of: "标题"), theme.text)
        XCTAssertEqual(font(of: "标题")?.pointSize, MarkdownHighlighter.sourceHeadingFont(level: 1).pointSize)
        XCTAssertEqual(color(of: "# "), theme.muted)
        XCTAssertEqual(color(of: "bold"), theme.orange)
        XCTAssertEqual(font(of: "bold"), MarkdownHighlighter.boldFont())
        XCTAssertEqual(color(of: "emphasis"), theme.violet)
        XCTAssertTrue(try XCTUnwrap(font(of: "emphasis")).fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertEqual(color(of: "link"), theme.blue)
        XCTAssertEqual(attrs(of: "link")[.underlineStyle] as? Int, NSUnderlineStyle.single.rawValue)
        XCTAssertEqual(color(of: "- [ ]"), theme.blue)
    }

    func testCodePreventsMarkdownTokensInsideItFromBeingHighlighted() {
        let source = "`**inline**`\n```markdown\n# literal\n**literal**\n```\n# heading"
        editor.string = source
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(color(of: "**inline**"), theme.cyan)
        XCTAssertEqual(attrs(of: "**inline**")[.backgroundColor] as? NSColor, theme.codeBackground)
        XCTAssertEqual(font(of: "**inline**"),
                       NSFont.monospacedSystemFont(ofSize: MarkdownHighlighter.codeSize, weight: .regular))
        XCTAssertEqual(color(of: "# literal"), theme.text)
        XCTAssertEqual(font(of: "# literal"),
                       NSFont.monospacedSystemFont(ofSize: MarkdownHighlighter.codeSize, weight: .regular))
        XCTAssertEqual(color(of: "**literal**"), theme.text)
        XCTAssertEqual(color(of: "heading"), theme.text)
        XCTAssertEqual(font(of: "heading"), MarkdownHighlighter.sourceHeadingFont(level: 1))

        let literalLocation = (source as NSString).range(of: "# literal").location
        editor.setSelectedRange(NSRange(location: literalLocation, length: 0))
        XCTAssertEqual(color(of: "```markdown"), theme.cyan)
    }

    func testFencedBackgroundHasPaddingAroundWrappedLines() throws {
        editor.textContainerInset = NSSize(width: 12, height: 8)
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.containerSize = NSSize(width: 188, height: 400)
        editor.setFrameSize(NSSize(width: 212, height: 400))
        let block = "```swift\n" + String(repeating: "line wraps ", count: 12) + "\n```"
        editor.string = "before\n" + block + "\nafter"
        editor.normalizeTextStyle()
        let layout = try XCTUnwrap(editor.layoutManager)
        let container = try XCTUnwrap(editor.textContainer)
        let text = editor.string as NSString
        func rect(of token: String) -> NSRect {
            let glyphs = layout.glyphRange(forCharacterRange: text.range(of: token), actualCharacterRange: nil)
            return layout.boundingRect(forGlyphRange: glyphs, in: container)
                .offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
        }
        let tight = rect(of: block)
        let padded = try XCTUnwrap(editor.codeBlockBackgroundRects().first)
        XCTAssertEqual(editor.codeBlockBackgroundRects().count, 1)
        XCTAssertEqual(padded.minX, editor.bounds.minX + 2)
        XCTAssertEqual(padded.maxX, editor.bounds.maxX - 2)
        XCTAssertEqual(padded.minY, tight.minY - 2, accuracy: 0.5)
        XCTAssertEqual(padded.maxY, tight.maxY + 2, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(padded.minY - rect(of: "before").maxY, 4)
        XCTAssertGreaterThanOrEqual(rect(of: "after").minY - padded.maxY, 4)
        XCTAssertNil(layout.temporaryAttributes(atCharacterIndex: text.range(of: block).location, effectiveRange: nil)[.backgroundColor])
    }

    func testUnfinishedFenceHighlightsToEndAndRemovalClearsOldColor() throws {
        editor.string = "~~~\n**literal**"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(color(of: "**literal**"), theme.text)
        XCTAssertEqual(font(of: "**literal**"),
                       NSFont.monospacedSystemFont(ofSize: MarkdownHighlighter.codeSize, weight: .regular))
        editor.string = "plain text"
        editor.refreshHighlighting()
        let layout = try XCTUnwrap(editor.layoutManager)
        XCTAssertNil(layout.temporaryAttributes(atCharacterIndex: 0, effectiveRange: nil)[.foregroundColor])
        editor.string = #"\**escaped**"#
        editor.refreshHighlighting()
        XCTAssertNil(editor.layoutManager?.temporaryAttributes(atCharacterIndex: 3, effectiveRange: nil)[.foregroundColor])
    }

    func testHighlightingKeepsImageAttachmentAndUndoHistory() throws {
        let note = NSMutableAttributedString(string: "# title\n")
        let attachment = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: Data()))
        note.append(NSAttributedString(attachment: attachment))
        editor.textStorage?.setAttributedString(note)
        let window = NSWindow(contentRect: editor.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        editor.allowsUndo = true
        editor.normalizeTextStyle()
        editor.refreshHighlighting()
        XCTAssertTrue(editor.textStorage?.attribute(.attachment, at: 8, effectiveRange: nil) as? NSTextAttachment === attachment)
        XCTAssertFalse(try XCTUnwrap(editor.undoManager).canUndo)
        window.contentView = nil
    }

    func testCppFenceRecognizesCodeSyntaxAndKeepsSource() {
        let source = "# C++ 🙂\n```c++\n#include <iostream>\nint main() {\n  const char* url = \"https://example.com\";\n  /* multiline\n     return 99; **text** */\n  return 42; // comment\n}\n```\n"
        editor.string = source
        editor.setSelectedRange(NSRange(location: (source as NSString).range(of: "#include").location, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(color(of: "#include"), theme.orange)
        XCTAssertEqual(color(of: "int main"), theme.violet)
        XCTAssertEqual(color(of: "const char"), theme.blue)
        XCTAssertEqual(color(of: "\"https://example.com\""), theme.green)
        XCTAssertEqual(color(of: "return 99"), theme.muted)
        XCTAssertEqual(color(of: "return 42"), theme.blue)
        XCTAssertEqual(color(of: "42"), theme.orange)
        XCTAssertEqual(color(of: "// comment"), theme.muted)
        XCTAssertEqual(color(of: "```c++"), theme.cyan)
    }

    func testUnclosedCppFenceSupportsMultilineRawStrings() {
        editor.string = "~~~cpp\nauto message = R\"tag(first line\n// literal, not a comment\nreturn 10;)tag\";\nreturn 1;"
        editor.refreshHighlighting()
        XCTAssertEqual(color(of: "auto message"), theme.blue)
        XCTAssertEqual(color(of: "// literal"), theme.green)
        XCTAssertEqual(color(of: "return 10"), theme.green)
        XCTAssertEqual(color(of: "return 1;"), theme.blue)
    }

    func testChangingFenceLanguageRefreshesCodeColors() {
        editor.string = "```c++\nreturn 12;\n```"
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(color(of: "return"), theme.blue)
        editor.string = "```unknown\nreturn 12;\n```"
        editor.setSelectedRange(NSRange(location: 11, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(color(of: "return"), theme.text)
    }

    func testSourceModeHighlightsSyntaxWithoutHidingMarkers() {
        editor.theme = MarkdownTheme.resolve(.xuanPaper, isDarkApp: false)
        let theme = editor.theme
        let source = "# 标题\n**粗体** _斜体_ ~~删除~~ [链接](https://example.com) `code`\n> 引用\n- 列表\n\n```swift\nlet value = 42 // 注释\n```"
        editor.string = source
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.refreshHighlighting()
        XCTAssertEqual(editor.string, source)
        XCTAssertEqual(color(of: "# "), theme.muted)
        XCTAssertEqual(color(of: "标题"), theme.text)
        XCTAssertEqual(font(of: "标题")?.pointSize, MarkdownHighlighter.sourceHeadingFont(level: 1).pointSize)
        XCTAssertEqual(color(of: "**粗体**"), theme.muted)
        XCTAssertEqual(color(of: "粗体"), theme.orange)
        XCTAssertEqual(font(of: "粗体")?.pointSize, MarkdownHighlighter.boldFont().pointSize)
        XCTAssertEqual(color(of: "斜体"), theme.violet)
        XCTAssertEqual(color(of: "删除"), theme.secondary)
        XCTAssertEqual(color(of: "链接"), theme.blue)
        XCTAssertEqual(color(of: "code"), theme.cyan)
        XCTAssertEqual(color(of: ">"), theme.blue)
        XCTAssertEqual(color(of: "引用"), theme.secondary)
        XCTAssertEqual(color(of: "- "), theme.blue)
        XCTAssertEqual(color(of: "```swift"), theme.cyan)
        XCTAssertEqual(color(of: "let value"), theme.blue)
        XCTAssertEqual(color(of: "42"), theme.orange)
        XCTAssertEqual(color(of: "// 注释"), theme.muted)
        XCTAssertEqual(font(of: "let value"),
                       NSFont.monospacedSystemFont(ofSize: MarkdownHighlighter.codeSize, weight: .regular))
    }

    func testNestedFormattingKeepsHeadingSizeAndProtectsCodeAndLinkDestinations() throws {
        editor.string = "开头 😀\n# ***both*** 与 **重点 `a*b`** ###\n[`file`](https://example.com/a_(b)) and https://example.net."
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.refreshHighlighting()
        let mixed = try XCTUnwrap(font(of: "both"))
        XCTAssertEqual(mixed.pointSize, MarkdownHighlighter.sourceHeadingFont(level: 1).pointSize)
        XCTAssertTrue(mixed.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertEqual(font(of: "重点")?.pointSize, mixed.pointSize)
        XCTAssertEqual(color(of: "a*b"), theme.cyan)
        XCTAssertEqual(color(of: "file"), theme.cyan)
        XCTAssertEqual(color(of: "https://example.com/a_(b)"), theme.muted)
        XCTAssertNil(attrs(of: "https://example.com/a_(b)")[.underlineStyle])
        XCTAssertEqual(color(of: "###"), theme.muted)
        XCTAssertNotNil(attrs(of: "https://example.net")[.underlineStyle])
        let period = editor.string.utf16.count - 1
        XCTAssertNil(editor.layoutManager?.temporaryAttributes(atCharacterIndex: period, effectiveRange: nil)[.underlineStyle])
    }

    private func attrs(of token: String) -> [NSAttributedString.Key: Any] {
        guard let location = location(of: token) else { return [:] }
        return editor.layoutManager?.temporaryAttributes(atCharacterIndex: location, effectiveRange: nil) ?? [:]
    }

    private func color(of token: String) -> NSColor? {
        attrs(of: token)[.foregroundColor] as? NSColor
    }

    private func font(of token: String) -> NSFont? {
        guard let location = location(of: token) else { return nil }
        return editor.textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont
    }

    private func location(of token: String) -> Int? {
        let range = (editor.string as NSString).range(of: token)
        guard range.location != NSNotFound else { XCTFail("Token not present: \(token)"); return nil }
        return range.location
    }
}
