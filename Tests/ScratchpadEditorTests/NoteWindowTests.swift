import AppKit
import ScratchpadCore
import WebKit
import XCTest
@testable import Scratchpad

final class NoteWindowTests: XCTestCase {
    func testAlwaysOnTopIsEnabledByDefaultAndTogglesWithoutReopening() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let frameName = "ScratchpadAlwaysOnTop-\(UUID().uuidString)"
        let notes = NoteWindowController(store: NoteStore(directory: directory), frameAutosaveName: frameName)
        let window = try XCTUnwrap(notes.window as? NSPanel)
        defer {
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: frameName)
        }

        let settings = SettingsWindowController(onRecordingChange: { _ in }, onSave: { _ in },
                                               onAlwaysOnTopChange: notes.updateAlwaysOnTop)
        let toggle = settings.alwaysOnTopSwitch
        XCTAssertEqual(toggle.state, .on)
        XCTAssertEqual(toggle.accessibilityLabel(), "始终置顶")
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(window.isFloatingPanel)

        toggle.state = .off
        toggle.sendAction(toggle.action, to: toggle.target)
        XCTAssertEqual(window.level, .normal)
        XCTAssertFalse(window.isFloatingPanel)

        let restored = NoteWindowController(store: NoteStore(directory: directory), alwaysOnTop: false,
                                            frameAutosaveName: frameName + "-restored")
        XCTAssertEqual(restored.window?.level, .normal)

        toggle.state = .on
        toggle.sendAction(toggle.action, to: toggle.target)
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(window.isFloatingPanel)
    }

    func testCommandZAndRedoAfterTypingClosingParenthesis() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let frameName = "ScratchpadUndo-\(UUID().uuidString)"
        let controller = NoteWindowController(store: NoteStore(directory: directory), frameAutosaveName: frameName)
        let window = try XCTUnwrap(controller.window)
        defer {
            controller.hide()
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: frameName)
        }
        controller.showAndFocus()
        let root = try XCTUnwrap(window.contentView)
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        let before = "# 标题 😀\n[链接](https://example.com/path"
        editor.string = before
        editor.normalizeTextStyle()
        editor.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
        XCTAssertFalse(descendants(of: root).contains { $0 is NSSplitView || $0 is MarkdownPreviewView })
        XCTAssertTrue(window.firstResponder === editor)
        editor.insertText(")", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        editor.refreshHighlighting()
        XCTAssertEqual(editor.string, before + ")")

        XCTAssertTrue(editor.undoManager?.canUndo == true)
        func press(_ modifiers: NSEvent.ModifierFlags, character: String) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: character, charactersIgnoringModifiers: "z",
                isARepeat: false, keyCode: 6))
            XCTAssertTrue(window.performKeyEquivalent(with: event))
        }
        try press([.command], character: "z")
        XCTAssertEqual(editor.string, before)
        XCTAssertTrue(editor.undoManager?.canRedo == true)
        try press([.command, .shift], character: "Z")
        XCTAssertEqual(editor.string, before + ")")
        XCTAssertEqual(editor.contentForSaving()?.string, before + ")")
    }

    func testThemedWindowRestoresAndDisplaysMarkdownAndImage() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = NoteStore(directory: directory)
        let image = NSImage(size: NSSize(width: 360, height: 120), flipped: false) { rect in
            EditorTheme.solarizedLight.codeBackground.setFill()
            rect.fill()
            NSAttributedString(string: "image paste works", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                .foregroundColor: EditorTheme.solarizedLight.blue
            ]).draw(at: NSPoint(x: 24, y: 50))
            return true
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let wrapper = FileWrapper(regularFileWithContents: png)
        wrapper.preferredFilename = "preview.png"
        let note = NSMutableAttributedString(string: "# scratchpad\n\n**Markdown** _highlighting_\n\n- [ ] Write a note\n- [x] Paste an image\n\n`inline code` and [a link](https://example.com)\n\n```swift\nlet theme = \"solarized light\"\n```\n\n")
        note.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
        try store.save(note)
        let frameName = "ScratchpadPreview-\(UUID().uuidString)"
        let controller = NoteWindowController(store: store, frameAutosaveName: frameName)
        let window = try XCTUnwrap(controller.window)
        defer {
            controller.hide()
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: frameName)
        }
        controller.showAndFocus()
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTextView }.first)
        XCTAssertEqual(editor.string, note.string)
        XCTAssertTrue(editor.importsGraphics)
        XCTAssertEqual(editor.backgroundColor, MarkdownTheme.resolve(.auto, isDarkApp: false).background)
        XCTAssertEqual(window.title, "Scratchpad")
        XCTAssertGreaterThan(editor.frame.width, 400)
        XCTAssertEqual(editor.textContainerInset, NSSize(width: 28, height: 18))
        XCTAssertEqual(editor.textContainer?.lineFragmentPadding, 0)
        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertTrue(window.titlebarAppearsTransparent)
        let attachment = try XCTUnwrap(editor.textStorage?.attribute(.attachment, at: note.length - 1, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, png)
        let rep = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(
            to: URL(fileURLWithPath: "/private/tmp/scratchpad-v032-preview.png")
        )
        let tab = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NoteTabView }.first)
        let point = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
        let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: point,
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 0, pressure: 0))
        window.sendEvent(moved)
        root.cacheDisplay(in: root.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(
            to: URL(fileURLWithPath: "/private/tmp/scratchpad-tabs-hover.png")
        )
    }

    func testMermaidPreviewStaysOnItsBlockUntilExplicitlyRetargeted() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let frameName = "ScratchpadMermaid-\(UUID().uuidString)"
        let controller = NoteWindowController(store: NoteStore(directory: directory), frameAutosaveName: frameName)
        let window = try XCTUnwrap(controller.window)
        defer {
            controller.hide()
            window.setFrameAutosaveName("")
            NSWindow.removeFrame(usingName: frameName)
        }
        controller.showAndFocus()
        let root = try XCTUnwrap(window.contentView)
        let controls = descendants(of: root)
        let editor = try XCTUnwrap(controls.compactMap { $0 as? NoteTextView }.first)
        let button = try XCTUnwrap(controls.compactMap { $0 as? NSButton }.first { $0.title == "预览当前图" })
        editor.string = "正文\n\n```mermaid\nflowchart LR\nA[First] --> B\n```\n\n```mermaid\nflowchart LR\nA[Second] --> B\n```"
        func range(of text: String) -> NSRange { (editor.string as NSString).range(of: text) }
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertFalse(button.isEnabled)
        let cursor = range(of: "First").location
        editor.setSelectedRange(NSRange(location: cursor, length: 0))
        XCTAssertTrue(button.isEnabled)
        let shortcut = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.option, .command], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "µ", charactersIgnoringModifiers: "m", isARepeat: false, keyCode: 46))
        XCTAssertTrue(window.performKeyEquivalent(with: shortcut))
        XCTAssertNil(window.attachedSheet)
        let preview = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title == "Mermaid 预览" })
        defer { if preview.isVisible { preview.close() } }
        let close = try XCTUnwrap(preview.standardWindowButton(.closeButton))
        XCTAssertEqual(preview.level, .normal)
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(preview.isMovable)
        XCTAssertTrue(preview.styleMask.contains(.resizable))
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.selectedRange().location, cursor)
        let content = try XCTUnwrap(preview.contentView)
        let webView = try XCTUnwrap(content.subviews.compactMap { $0 as? WKWebView }.first)
        let status = try XCTUnwrap(content.subviews.compactMap { $0 as? NSTextField }.first)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in status.isHidden }, object: nil)
        wait(for: [ready], timeout: 10)
        let zoomed = try XCTUnwrap(evaluateString("""
            document.querySelector("#viewport").dispatchEvent(new WheelEvent("wheel", {
                deltaY: -150, clientX: 100, clientY: 100, cancelable: true
            }));
            getComputedStyle(document.querySelector("#diagram")).transform;
            """, in: webView))
        XCTAssertNotEqual(zoomed, "none")

        let hideButton = try XCTUnwrap(controls.compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("隐藏 ") })
        hideButton.performClick(nil)
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(preview.isVisible)
        controller.showAndFocus()

        window.performClose(nil)
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(preview.isVisible)
        controller.showAndFocus()

        editor.insertText("新增一行 😀\n", replacementRange: NSRange(location: 0, length: 0))
        editor.insertText("Updated First", replacementRange: range(of: "First"))
        editor.setSelectedRange(NSRange(location: range(of: "Second").location, length: 0))
        waitForDiagram("Updated First", in: webView)
        let transform = "getComputedStyle(document.querySelector('#diagram')).transform"
        XCTAssertEqual(evaluateString(transform, in: webView), zoomed)

        editor.insertText("invalid diagram", replacementRange: range(of: "flowchart LR"))
        let error = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !status.isHidden && status.stringValue.contains("无法渲染")
        }, object: nil)
        wait(for: [error], timeout: 10)
        waitForDiagram("Updated First", in: webView)

        preview.setFrameOrigin(NSPoint(x: preview.frame.minX + 16, y: preview.frame.minY))
        let movedOrigin = preview.frame.origin
        editor.setSelectedRange(NSRange(location: range(of: "Second").location, length: 0))
        button.performClick(nil)
        XCTAssertEqual(preview.frame.origin, movedOrigin)
        XCTAssertTrue(preview.isVisible)
        waitForDiagram("Second", in: webView)
        XCTAssertEqual(evaluateString(transform, in: webView), "none")
        close.performClick(nil)
        XCTAssertFalse(preview.isVisible)
        XCTAssertTrue(window.isVisible)
    }

    private func evaluateString(_ script: String, in webView: WKWebView) -> String? {
        let evaluated = expectation(description: "Read preview state")
        var value: String?
        webView.evaluateJavaScript(script) { result, error in
            XCTAssertNil(error)
            value = result as? String
            evaluated.fulfill()
        }
        wait(for: [evaluated], timeout: 5)
        return value
    }

    private func waitForDiagram(_ text: String, in webView: WKWebView) {
        let shown = expectation(description: "Preview renders \(text)")
        webView.callAsyncJavaScript("""
            const diagram = document.querySelector("#diagram");
            if (diagram.textContent.includes(text)) return true;
            return await new Promise(resolve => {
                const observer = new MutationObserver(() => {
                    if (!diagram.textContent.includes(text)) return;
                    observer.disconnect();
                    resolve(true);
                });
                observer.observe(diagram, { childList: true, subtree: true });
            });
            """, arguments: ["text": text], in: nil, in: .page) { result in
                XCTAssertEqual(try? result.get() as? Bool, true)
                shown.fulfill()
            }
        wait(for: [shown], timeout: 10)
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
