import AppKit
import ScratchpadCore
import XCTest
@testable import Scratchpad

final class NoteTextViewTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var editor: NoteTextView!

    override func setUp() {
        _ = NSApplication.shared
        pasteboard = NSPasteboard.withUniqueName()
        editor = NoteTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        editor.isRichText = true
        editor.importsGraphics = true
        editor.allowsUndo = true
        editor.normalizeTextStyle()
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        editor = nil
    }

    func testReturnContinuesBareNumberThenExitsEmptyItem() {
        editor.string = "1."
        pressReturn(at: 2)
        XCTAssertEqual(editor.string, "1.\n2. ")
        XCTAssertEqual(editor.selectedRange().location, 6)
        editor.insertNewline(nil)
        XCTAssertEqual(editor.string, "1.\n\n")
        XCTAssertEqual(editor.selectedRange().location, 4)
    }

    func testRepeatedReturnExitsNumberedListAndKeepsInsertingBlankLines() {
        let item = "8. 正文"
        editor.string = item
        pressReturn(at: (item as NSString).length)
        XCTAssertEqual(editor.string, item + "\n9. ")

        for count in 2...4 {
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            let expected = item + String(repeating: "\n", count: count)
            XCTAssertEqual(editor.string, expected)
            XCTAssertEqual(editor.selectedRange(), NSRange(location: (expected as NSString).length, length: 0))
        }
    }

    func testReturnAfterBareNumberPreservesCRLFWhenExitingList() {
        editor.string = "8. 正文\r\n9."
        pressReturn(at: (editor.string as NSString).length)
        let expected = "8. 正文\r\n\r\n"
        XCTAssertEqual(editor.string, expected)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: (expected as NSString).length, length: 0))
    }

    func testReturnSplitsItemAndRenumbersOnlyTheContinuousRun() {
        editor.string = "8. 排查😀日志\n9. 验证\n   - 子项\n\n10. 收尾\n15. 手写跳号\n16. 后续\n\n1. 另一段"
        pressReturn(at: ("8. 排查😀" as NSString).length)
        XCTAssertEqual(editor.string, "8. 排查😀\n9. 日志\n10. 验证\n    - 子项\n\n11. 收尾\n15. 手写跳号\n16. 后续\n\n1. 另一段")
        XCTAssertEqual(editor.selectedRange().location, ("8. 排查😀\n9. " as NSString).length)
    }

    func testReturnContinuesIndentedListAtItsOwnLevel() {
        editor.string = "1. outer\n    1. child\n    2. sibling\n2. outer sibling"
        pressReturn(at: ("1. outer\n    1. child" as NSString).length)
        XCTAssertEqual(editor.string, "1. outer\n    1. child\n    2. \n    3. sibling\n2. outer sibling")
    }

    func testReturnOnEmptyMiddleItemInsertsANewNumberButEmptyTailExits() {
        editor.string = "1. 父项\n   2. \n   3. 后续\n2. 下一项"
        pressReturn(at: ("1. 父项\n   2. " as NSString).length)
        XCTAssertEqual(editor.string, "1. 父项\n   2. \n   3. \n   4. 后续\n2. 下一项")
        XCTAssertEqual(editor.selectedRange().location, ("1. 父项\n   2. \n   3. " as NSString).length)

        editor.string = "1. 父项\n   1. 子项\n   2.\n2. 下一项"
        pressReturn(at: ("1. 父项\n   1. 子项\n   2." as NSString).length)
        XCTAssertEqual(editor.string, "1. 父项\n   1. 子项\n\n\n2. 下一项")
        XCTAssertEqual(editor.selectedRange().location, ("1. 父项\n   1. 子项\n\n" as NSString).length)
    }

    func testDeleteEmptyOrderedItemCompactsOnlyContinuousSiblings() {
        editor.string = "2. 上一项\n3. \n4. xxx\n5. 后续\n8. 手写跳号\n9. 保留"
        let cursor = ("2. 上一项\n3. " as NSString).length
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(editor.string, "2. 上一项\n3. xxx\n4. 后续\n8. 手写跳号\n9. 保留")
        XCTAssertEqual(editor.selectedRange().location, ("2. 上一项\n" as NSString).length)

        editor.string = "3. \n4. xxx"
        editor.setSelectedRange(NSRange(location: 1, length: 1))
        editor.deleteBackward(nil)
        XCTAssertEqual(editor.string, "3 \n4. xxx")

        editor.string = "3. \n4. xxx"
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        editor.deleteForward(nil)
        XCTAssertEqual(editor.string, "3. xxx")
    }

    func testTabAndShiftTabMoveItemBetweenNumberingLevels() {
        editor.string = "2. 父项\n3. \n4. 后续"
        let cursor = ("2. 父项\n3. " as NSString).length
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(editor.string, "2. 父项\n   1. \n3. 后续")
        XCTAssertEqual(editor.selectedRange().location, cursor + 3)
        editor.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
        XCTAssertEqual(editor.string, "2. 父项\n3. \n4. 后续")
        XCTAssertEqual(editor.selectedRange().location, cursor)
    }

    func testTabUsesExistingChildNumberAndMovesOwnChildren() {
        editor.string = "1. 父项\n   1. 子项\n      1. 孙项\n   2. 子项\n2. 移动😀\n   - 附注\n3. 后续"
        let cursor = (editor.string as NSString).range(of: "😀").location
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        editor.insertTab(nil)
        XCTAssertEqual(editor.string, "1. 父项\n   1. 子项\n      1. 孙项\n   2. 子项\n   3. 移动😀\n      - 附注\n2. 后续")
        XCTAssertEqual(editor.selectedRange().location, cursor + 3)
    }

    func testOutdentingMiddleChildPreservesOtherChildrenAttachmentsAndUndo() throws {
        let window = NSWindow(contentRect: editor.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        let attachment = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: try makePNG()))
        let note = NSMutableAttributedString(string: "1. parent\r\n   1. ")
        note.append(NSAttributedString(attachment: attachment))
        note.append(NSAttributedString(string: "\r\n   2. sibling"))
        editor.textStorage?.setAttributedString(note)
        let original = editor.string
        let imageIndex = (original as NSString).range(of: "\u{FFFC}").location
        editor.setSelectedRange(NSRange(location: imageIndex, length: 0))
        editor.insertBacktab(nil)
        let expected = "1. parent\r\n   1. sibling\r\n2. \u{FFFC}"
        let movedIndex = (expected as NSString).range(of: "\u{FFFC}").location
        XCTAssertEqual(editor.string, expected)
        XCTAssertEqual(editor.selectedRange().location, movedIndex)
        XCTAssertTrue(editor.textStorage?.attribute(.attachment, at: movedIndex, effectiveRange: nil) as? NSTextAttachment === attachment)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.undo()
        XCTAssertEqual(editor.string, original)
        undo.redo()
        XCTAssertEqual(editor.string, expected)
        window.contentView = nil
    }

    func testListIndentShortcutsIgnoreFencedCode() {
        let source = "1. outer\n    ```swift\n    1. literal\n    2. literal\n    ```" as NSString
        let location = source.range(of: "2. literal").location
        XCTAssertNil(MarkdownListEdit.forIndent(in: source, at: location))
        XCTAssertNil(MarkdownListEdit.forOutdent(in: source, at: location))
    }

    func testReturnAndRenumberUndoTogetherWithAttachmentsIntact() throws {
        let window = NSWindow(contentRect: editor.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        let attachment = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: try makePNG()))
        let original = NSMutableAttributedString(string: "1. first\n2. ")
        original.append(NSAttributedString(attachment: attachment))
        original.append(NSAttributedString(string: "\n3. last"))
        try XCTUnwrap(editor.textStorage).setAttributedString(original)
        let undo = try XCTUnwrap(editor.undoManager)
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        pressReturn(at: 9)
        let after = "1. first!\n2. \n3. \u{FFFC}\n4. last"
        XCTAssertEqual(editor.string, after)
        let afterImageIndex = (after as NSString).range(of: "\u{FFFC}").location
        XCTAssertNotNil(editor.textStorage?.attribute(.attachment, at: afterImageIndex, effectiveRange: nil))
        undo.undo()
        let before = "1. first!\n2. \u{FFFC}\n3. last"
        XCTAssertEqual(editor.string, before)
        let beforeImageIndex = (before as NSString).range(of: "\u{FFFC}").location
        XCTAssertNotNil(editor.textStorage?.attribute(.attachment, at: beforeImageIndex, effectiveRange: nil))
        undo.redo()
        XCTAssertEqual(editor.string, after)
        XCTAssertNotNil(editor.textStorage?.attribute(.attachment, at: afterImageIndex, effectiveRange: nil))
        window.contentView = nil
    }

    func testReturnContinuesUnorderedAndTaskItems() {
        for (item, prefix) in [("- note", "- "), ("* detail", "* "), ("+ detail", "+ "),
                               ("- [x] done", "- [ ] "), ("4) [ ] next", "5) [ ] ")] {
            editor.string = item
            pressReturn(at: (item as NSString).length)
            XCTAssertEqual(editor.string, item + "\n" + prefix)
            editor.insertNewline(nil)
            XCTAssertEqual(editor.string, item + "\n")
        }
    }

    func testReturnInsideCodeOrPlainTextKeepsNativeNewline() {
        for item in ["```swift\n1. literal", "~~~\n1. literal\n~~~", "1. outer\n    ```sh\n    1. literal",
                     "    1. indented", "1.25"] {
            editor.string = item
            let cursor = item.hasSuffix("\n~~~") ? (item as NSString).length - 4 : (item as NSString).length
            pressReturn(at: cursor)
            let expected = (item as NSString).replacingCharacters(in: NSRange(location: cursor, length: 0), with: "\n")
            XCTAssertEqual(editor.string, expected)
        }
    }

    func testFormattedMarkdownPasteBecomesLiteralMonospacedText() throws {
        let markdown = "# 标题\n**bold**\n```swift\nlet x = \"hi\"\n```"
        let rich = NSAttributedString(string: markdown, attributes: [.font: NSFont.boldSystemFont(ofSize: 30)])
        let rtf = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setString(markdown, forType: .string)
        editor.pasteContent(from: pasteboard)

        XCTAssertEqual(editor.string, markdown)
        let font = try XCTUnwrap(editor.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(font, NoteTextView.bodyFont)
    }

    func testPNGIsInsertedAtSelectionAndKeepsOriginalBytes() throws {
        let png = try makePNG()
        editor.string = "before after"
        editor.setSelectedRange(NSRange(location: 7, length: 0))
        pasteboard.setData(png, forType: .png)
        editor.pasteContent(from: pasteboard)

        XCTAssertEqual(editor.string, "before \u{FFFC}after")
        let attachment = try XCTUnwrap(editor.textStorage?.attribute(.attachment, at: 7, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, png)
        XCTAssertEqual(editor.selectedRange().location, 8)
    }

    func testPasteActionDrawsImageInNoteWindowAndRestoresItAfterSave() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = NoteStore(directory: directory)
        let frameName = "ScratchpadPaste-\(UUID().uuidString)"
        let controller = NoteWindowController(store: store, themeMode: .dark, frameAutosaveName: frameName)
        let window = try XCTUnwrap(controller.window)
        defer {
            controller.hide()
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: frameName)
            try? FileManager.default.removeItem(at: directory)
        }
        controller.showAndFocus()
        let editor = try XCTUnwrap(window.firstResponder as? NoteTextView)

        let general = NSPasteboard.general
        let snapshot = (general.pasteboardItems ?? []).map { original -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        let png = try makeRedPNG()
        general.clearContents()
        general.setData(png, forType: .png)
        let changeCount = general.changeCount
        defer {
            if general.changeCount == changeCount {
                general.clearContents()
                if !snapshot.isEmpty { general.writeObjects(snapshot) }
            }
        }
        let paste = NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        XCTAssertTrue(editor.validateUserInterfaceItem(paste))
        XCTAssertTrue(NSApp.sendAction(#selector(NSText.paste(_:)), to: editor, from: paste))
        XCTAssertEqual(editor.string, "\u{FFFC}")
        try assertImageIsVisible(in: editor)
        XCTAssertTrue(controller.flushSave())

        controller.hide()
        let restored = NoteWindowController(store: store, themeMode: .dark, frameAutosaveName: frameName)
        defer {
            restored.hide()
            restored.window?.setFrameAutosaveName("")
        }
        restored.showAndFocus()
        let restoredEditor = try XCTUnwrap(restored.window?.firstResponder as? NoteTextView)
        XCTAssertEqual(restoredEditor.string, editor.string)
        try assertImageIsVisible(in: restoredEditor)
    }

    func testCopiedTextAndImagePasteRetainsBoth() throws {
        let wrapper = FileWrapper(regularFileWithContents: try makePNG())
        wrapper.preferredFilename = "copied.png"
        let source = NSMutableAttributedString(string: "**before**")
        source.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
        source.append(NSAttributedString(string: " after"))
        let rtfd = try source.data(from: NSRange(location: 0, length: source.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        pasteboard.setData(rtfd, forType: NSPasteboard.PasteboardType("NeXT RTFD pasteboard type"))
        pasteboard.setString(source.string, forType: .string)
        editor.pasteContent(from: pasteboard)

        XCTAssertEqual(editor.string, source.string)
        XCTAssertNotNil(editor.textStorage?.attribute(.attachment, at: 10, effectiveRange: nil))
    }

    func testImagePasteCanBeUndoneWithoutLosingSurroundingText() throws {
        let window = NSWindow(contentRect: editor.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        editor.string = "keep me"
        editor.setSelectedRange(NSRange(location: 7, length: 0))
        pasteboard.setData(try makePNG(), forType: .png)
        editor.pasteContent(from: pasteboard)
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(editor.string, "keep me")
        window.contentView = nil
    }

    func testFinderImageFileCanBePasted() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("scratchpad-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try makePNG()
        try data.write(to: file)
        let item = NSPasteboardItem()
        item.setString(file.absoluteString, forType: .fileURL)
        item.setString(file.path, forType: .string)
        // Finder also advertises a TIFF representation of the file's icon.
        let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.gray.setFill()
            rect.fill()
            return true
        }
        item.setData(try XCTUnwrap(icon.tiffRepresentation), forType: .tiff)
        XCTAssertTrue(pasteboard.writeObjects([item]))
        editor.pasteContent(from: pasteboard)
        XCTAssertEqual(editor.string, "\u{FFFC}")
        let attachment = try XCTUnwrap(editor.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, data)
    }

    func testLargeImageFitsTextLayoutAfterWindowWidthChanges() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 400,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4800, bitsPerPixel: 32
        ))
        bitmap.bitmapData?.initialize(repeating: 255, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let container = try XCTUnwrap(editor.textContainer)
        container.widthTracksTextView = false
        container.containerSize = NSSize(width: 300, height: 10000)
        pasteboard.setData(png, forType: .png)
        editor.pasteContent(from: pasteboard)
        container.containerSize = NSSize(width: 180, height: 10000)
        editor.fitImagesToWidth()

        let layout = try XCTUnwrap(editor.layoutManager)
        layout.ensureLayout(for: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
        XCTAssertLessThanOrEqual(rect.width, 180)
        XCTAssertGreaterThan(rect.height, 0)
        let attachment = try XCTUnwrap(editor.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, png)
        let cell = try XCTUnwrap(attachment.attachmentCell)
        XCTAssertEqual(cell.cellSize().width, 170, accuracy: 1)
    }

    func testPastedImageDrawsPixelsBeforeAndAfterReload() throws {
        pasteboard.setData(try makeRedPNG(), forType: .png)
        editor.pasteContent(from: pasteboard)
        try assertImageIsVisible(in: editor)

        let content = try XCTUnwrap(editor.contentForSaving())
        let archive = try content.data(from: NSRange(location: 0, length: content.length),
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        let restored = try NSAttributedString(data: archive,
                                             options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                             documentAttributes: nil)
        let session = NoteEditorSession(content: restored, delegate: nil) { _ in }
        session.editor.setFrameSize(NSSize(width: 400, height: 200))
        session.editor.fitImagesToWidth()
        try assertImageIsVisible(in: session.editor)
    }

    private func assertImageIsVisible(in editor: NoteTextView, file: StaticString = #filePath, line: UInt = #line) throws {
        let capture = try XCTUnwrap(editor.bitmapImageRepForCachingDisplay(in: editor.bounds), file: file, line: line)
        editor.cacheDisplay(in: editor.bounds, to: capture)
        let image = try XCTUnwrap(capture.cgImage, file: file, line: line)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB), file: file, line: line)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ), file: file, line: line)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try XCTUnwrap(context.data, file: file, line: line).assumingMemoryBound(to: UInt8.self)
        let hasRed = stride(from: 0, to: context.bytesPerRow * image.height, by: 4).contains { index in
            Int(pixels[index]) - Int(pixels[index + 1]) > 100 && Int(pixels[index]) - Int(pixels[index + 2]) > 100
        }
        XCTAssertTrue(hasRed, "Expected the pasted image to be drawn", file: file, line: line)
    }

    private func pressReturn(at cursor: Int) {
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }

    private func makePNG() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 8, bitsPerPixel: 32
        ))
        for x in 0..<2 {
            for y in 0..<2 { bitmap.setColor(NSColor(deviceRed: 0.2, green: 0.4, blue: 0.8, alpha: 1), atX: x, y: y) }
        }
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func makeRedPNG() throws -> Data {
        let image = NSImage(size: NSSize(width: 64, height: 32), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
