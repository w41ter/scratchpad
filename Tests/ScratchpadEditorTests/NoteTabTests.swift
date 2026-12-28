import AppKit
import ScratchpadCore
import XCTest
@testable import Scratchpad

final class NoteTabTests: XCTestCase {
    private var directory: URL!
    private var store: NoteStore!
    private var controllers: [NoteWindowController] = []
    private var frameNames: Set<String> = []

    override func setUpWithError() throws {
        _ = NSApplication.shared
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = NoteStore(directory: directory)
    }

    override func tearDownWithError() throws {
        for controller in controllers {
            controller.hide()
            controller.window?.setFrameAutosaveName("")
        }
        controllers.removeAll()
        frameNames.forEach { NSWindow.removeFrame(usingName: $0) }
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testSwitchingTabsPreservesContentCursorAndIndependentUndo() throws {
        let controller = makeController()
        let firstID = controller.notebook.selectedID
        let first = try editor(in: controller)
        first.insertText("第一页", replacementRange: first.selectedRange())
        first.setSelectedRange(NSRange(location: 1, length: 0))
        XCTAssertTrue(controller.addTab())
        let secondID = controller.notebook.selectedID
        let second = try editor(in: controller)
        XCTAssertEqual(second.string, "")
        XCTAssertFalse(first.undoManager === second.undoManager)
        second.insertText("第二页", replacementRange: second.selectedRange())
        XCTAssertTrue(controller.selectTab(firstID))
        XCTAssertTrue(try editor(in: controller) === first)
        XCTAssertEqual(first.string, "第一页")
        XCTAssertEqual(first.selectedRange(), NSRange(location: 1, length: 0))
        first.undoManager?.undo()
        XCTAssertEqual(first.string, "")
        XCTAssertEqual(second.string, "第二页")
        XCTAssertTrue(controller.selectTab(secondID))
        XCTAssertEqual(try editor(in: controller).string, "第二页")
    }

    func testClickingInactiveNameSelectsBeforeASecondClickRenames() throws {
        let controller = makeController()
        controller.showAndFocus()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let inactive = try XCTUnwrap(tabViews(in: controller).first { $0.id == first })
        try clickName(of: inactive)
        XCTAssertEqual(controller.notebook.selectedID, first)
        let selected = try XCTUnwrap(tabViews(in: controller).first { $0.id == first })
        let field = try XCTUnwrap(descendants(of: selected).compactMap { $0 as? NSTextField }.first { $0.isEditable })
        XCTAssertTrue(field.isHidden)
        XCTAssertTrue(controller.window?.firstResponder === (try editor(in: controller)))
        try clickName(of: selected)
        XCTAssertFalse(field.isHidden)
        let fieldEditor = try XCTUnwrap(field.currentEditor())
        fieldEditor.string = "工作笔记"
        controller.window?.makeFirstResponder(try editor(in: controller))
        XCTAssertEqual(controller.notebook.tabs[0].name, "工作笔记")
        let restored = makeController()
        XCTAssertEqual(restored.notebook.tabs[0].name, "工作笔记")
        XCTAssertEqual(restored.notebook.selectedID, first)
    }

    func testDraggingTabByNameReordersAndPreservesCurrentEditorAcrossRestart() throws {
        let controller = makeController()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let second = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let third = controller.notebook.selectedID
        controller.showAndFocus()
        let currentEditor = try editor(in: controller)
        currentEditor.insertText("当前内容", replacementRange: currentEditor.selectedRange())
        currentEditor.setSelectedRange(NSRange(location: 1, length: 0))

        let tabs = tabViews(in: controller)
        let source = try XCTUnwrap(tabs.first { $0.id == first })
        let viewport = try XCTUnwrap(source.enclosingScrollView?.contentView)
        let end = viewport.convert(NSPoint(x: viewport.bounds.maxX - 10, y: viewport.bounds.midY), to: nil)
        try dragName(of: source, to: end)

        XCTAssertEqual(controller.notebook.tabs.map(\.id), [second, third, first])
        XCTAssertEqual(tabViews(in: controller).map(\.id), [second, third, first])
        XCTAssertEqual(controller.notebook.selectedID, third)
        XCTAssertTrue(try editor(in: controller) === currentEditor)
        XCTAssertEqual(currentEditor.selectedRange().location, 1)
        XCTAssertTrue(currentEditor.undoManager?.canUndo == true)

        let restored = makeController()
        XCTAssertEqual(restored.notebook.tabs.map(\.id), [second, third, first])
        XCTAssertEqual(restored.notebook.selectedID, third)
        XCTAssertEqual(try editor(in: restored).string, "当前内容")
    }

    func testDraggingAtTabBarEdgeScrollsAndDroppingOutsideCancels() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        var frame = window.frame
        frame.size.width = 520
        window.setFrame(frame, display: false)
        let first = controller.notebook.selectedID
        for _ in 0..<12 { XCTAssertTrue(controller.addTab()) }
        XCTAssertTrue(controller.selectTab(first))
        controller.showAndFocus()
        let tabs = tabViews(in: controller)
        let source = try XCTUnwrap(tabs.first)
        let scroll = try XCTUnwrap(source.enclosingScrollView as? OverlayScrollView)
        let viewport = scroll.contentView
        let edge = viewport.convert(NSPoint(x: viewport.bounds.maxX - 2, y: viewport.bounds.midY), to: nil)
        let start = nameCenter(of: source)
        try sendMouse(.leftMouseDown, at: start, in: source)
        try sendMouse(.leftMouseDragged, at: edge, in: source)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        XCTAssertGreaterThan(scroll.offset, 0)
        try sendMouse(.leftMouseUp, at: NSPoint(x: edge.x, y: edge.y - 60), in: source)
        XCTAssertEqual(controller.notebook.tabs.map(\.id), tabs.map(\.id))
        XCTAssertEqual(source.alphaValue, 1)
        XCTAssertFalse(source.nameButton.isHidden)
    }

    func testDeleteWaitsForConfirmationAndCancelPreservesContent() throws {
        let controller = makeController()
        controller.showAndFocus()
        let id = controller.notebook.selectedID
        try editor(in: controller).insertText("保留这段内容", replacementRange: NSRange(location: 0, length: 0))
        controller.requestCloseTab(id)
        let window = try XCTUnwrap(controller.window)
        let sheet = try XCTUnwrap(window.attachedSheet)
        let buttons = descendants(of: try XCTUnwrap(sheet.contentView)).compactMap { $0 as? NSButton }
        XCTAssertTrue(buttons.contains { $0.title == "取消" })
        XCTAssertTrue(buttons.contains { $0.title == "确认" })
        XCTAssertEqual(controller.notebook.selectedID, id)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(try editor(in: controller).string, "保留这段内容")
        XCTAssertEqual(controller.notebook.selectedID, id)
        controller.requestCloseTab(id)
        window.endSheet(try XCTUnwrap(window.attachedSheet), returnCode: .alertSecondButtonReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        XCTAssertNotEqual(controller.notebook.selectedID, id)
        XCTAssertEqual(controller.notebook.tabs.count, 1)
        XCTAssertEqual(controller.notebook.tabs[0].name, "default")
        XCTAssertEqual(try editor(in: controller).string, "")
        XCTAssertEqual(makeController().notebook.tabs[0].content.string, "")
    }

    func testClosingInactiveTabKeepsCurrentContentAndSelection() throws {
        let controller = makeController()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let second = controller.notebook.selectedID
        try editor(in: controller).insertText("当前内容", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertFalse(controller.closeTab(first, confirmed: false))
        XCTAssertEqual(controller.notebook.tabs.count, 2)
        XCTAssertTrue(controller.closeTab(first, confirmed: true))
        XCTAssertEqual(controller.notebook.selectedID, second)
        XCTAssertEqual(try editor(in: controller).string, "当前内容")
    }

    func testWindowRestoresSizeAndPositionWithoutCenteringAgain() throws {
        let frameName = "ScratchpadTests-\(UUID().uuidString)"
        let controller = makeController(frameName: frameName)
        let window = try XCTUnwrap(controller.window)
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let frame = NSRect(x: screen.minX + 40, y: screen.minY + 50, width: 550, height: 480)
        window.setFrame(frame, display: false)
        controller.hide()
        let saved = window.frame
        window.setFrameAutosaveName("")
        let restored = try XCTUnwrap(makeController(frameName: frameName).window)
        XCTAssertEqual(restored.frame.origin.x, saved.origin.x, accuracy: 1)
        XCTAssertEqual(restored.frame.origin.y, saved.origin.y, accuracy: 1)
        XCTAssertEqual(restored.frame.width, saved.width, accuracy: 1)
        XCTAssertEqual(restored.frame.height, saved.height, accuracy: 1)
    }

    func testEditorUsesThinIndicatorWithLongContent() throws {
        try store.save(NSAttributedString(string: String(repeating: "scroll line\n", count: 200)))
        let controller = makeController()
        controller.showAndFocus()
        let scroll = try XCTUnwrap(try editor(in: controller).enclosingScrollView as? OverlayScrollView)
        XCTAssertFalse(scroll.hasVerticalScroller)
        XCTAssertEqual(scroll.indicator.knobRect.width, 4)
        XCTAssertGreaterThan(try editor(in: controller).frame.height, scroll.contentView.bounds.height)
        let first = controller.notebook.selectedID
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 220))
        scroll.reflectScrolledClipView(scroll.contentView)
        let position = scroll.contentView.bounds.origin
        XCTAssertTrue(controller.addTab())
        XCTAssertTrue(controller.selectTab(first))
        XCTAssertEqual(scroll.contentView.bounds.origin, position)
    }

    func testOverflowKeepsTabsFullHeightAndSeparatesThinIndicator() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        var frame = window.frame
        frame.size.width = 520
        window.setFrame(frame, display: false)
        for _ in 0..<12 { XCTAssertTrue(controller.addTab()) }
        controller.showAndFocus()
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let scroll = try XCTUnwrap(descendants(of: root).compactMap { $0 as? OverlayScrollView }
            .first { $0.orientation == .horizontal })
        XCTAssertGreaterThan(scroll.scrollableDistance, 0,
                             "window: \(window.frame.width), root: \(root.bounds.width), strip: \(scroll.documentLength), viewport: \(scroll.viewportLength)")
        XCTAssertFalse(scroll.hasHorizontalScroller)
        XCTAssertEqual(scroll.contentView.frame.height, 26, accuracy: 0.5)
        let gap = scroll.isFlipped ? scroll.indicator.frame.minY - scroll.contentView.frame.maxY
            : scroll.contentView.frame.minY - scroll.indicator.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 1)
        XCTAssertEqual(scroll.indicator.knobRect.height, 3)
        let tabs = tabViews(in: controller)
        XCTAssertTrue(tabs.allSatisfy { abs($0.frame.height - 26) < 0.5 })
        let last = try XCTUnwrap(tabs.last)
        XCTAssertEqual(try XCTUnwrap(last.layer).cornerRadius, last.bounds.height / 2, accuracy: 0.5)
        XCTAssertTrue(scroll.contentView.bounds.intersects(last.frame),
                      "Visible: \(scroll.contentView.bounds), last: \(last.frame), strip: \(String(describing: scroll.documentView?.frame))")
        for (previous, next) in zip(tabs, tabs.dropFirst()) {
            XCTAssertEqual(next.frame.minX - previous.frame.maxX, 4, accuracy: 0.5)
        }
        scroll.scroll(to: 0)
        let first = tabs[0]
        let second = tabs[1]
        try sendMouse(.mouseMoved, at: nameCenter(of: first), in: first)
        XCTAssertFalse(first.closeButton.isHidden)
        XCTAssertTrue(second.closeButton.isHidden)
        scroll.scroll(to: second.frame.minX - first.frame.minX)
        XCTAssertTrue(first.closeButton.isHidden)
        XCTAssertFalse(second.closeButton.isHidden)
        scroll.scroll(to: scroll.scrollableDistance)

        let plus = try XCTUnwrap(descendants(of: root).compactMap { $0 as? NSButton }
            .first { $0.accessibilityLabel() == "新建便签" })
        let nameRect = root.convert(last.nameButton.bounds, from: last.nameButton)
        let plusRect = root.convert(plus.bounds, from: plus)
        XCTAssertEqual(nameRect.midY, plusRect.midY, accuracy: 0.5)
        let rep = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
        root.cacheDisplay(in: root.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(
            to: URL(fileURLWithPath: "/private/tmp/scratchpad-tabs-compact.png")
        )
    }

    func testTabsKeepSelectionVisibleAndOnlyShowCloseOnHover() throws {
        let controller = makeController()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        controller.showAndFocus()
        let tabs = tabViews(in: controller)
        let selected = try XCTUnwrap(tabs.first { $0.id == controller.notebook.selectedID })
        let inactive = try XCTUnwrap(tabs.first { $0.id == first })
        let theme = AppTheme.light
        let editorPoint = NSPoint(x: nameCenter(of: inactive).x, y: nameCenter(of: inactive).y - 60)
        try sendMouse(.mouseMoved, at: editorPoint, in: inactive)
        XCTAssertEqual(selected.nameButton.contentTintColor, theme.text)
        XCTAssertEqual(inactive.nameButton.contentTintColor, theme.secondary)
        XCTAssertEqual(selected.nameButton.font, .systemFont(ofSize: 12, weight: .semibold))
        XCTAssertEqual(inactive.nameButton.font, .systemFont(ofSize: 12, weight: .regular))
        for tab in tabs {
            let frame = tab.frame
            let nameFrame = tab.nameButton.frame
            XCTAssertTrue(tab.closeButton.isHidden)
            XCTAssertEqual(tab.nameButton.frame.midX, tab.bounds.midX, accuracy: 0.5)
            let idle: NSColor = tab === selected ? theme.tabSelection : .clear
            XCTAssertEqual(tab.layer?.backgroundColor, idle.cgColor)
            try sendMouse(.mouseMoved, at: nameCenter(of: tab), in: tab)
            XCTAssertFalse(tab.closeButton.isHidden)
            let hovered: NSColor = tab === selected ? theme.tabSelection : theme.tabHover
            XCTAssertEqual(tab.layer?.backgroundColor, hovered.cgColor)
            XCTAssertEqual(tab.frame, frame)
            XCTAssertEqual(tab.nameButton.frame, nameFrame)
            XCTAssertEqual(tab.closeButton.frame.minX - tab.nameButton.frame.maxX, 2, accuracy: 0.5)
            try sendMouse(.mouseMoved, at: editorPoint, in: tab)
            XCTAssertTrue(tab.closeButton.isHidden)
            XCTAssertEqual(tab.nameButton.frame, nameFrame)
        }

        controller.updateTabStyle(.text)
        XCTAssertEqual(tabViews(in: controller).map(ObjectIdentifier.init), tabs.map(ObjectIdentifier.init))
        XCTAssertEqual(inactive.nameButton.font, .systemFont(ofSize: 12, weight: .light))
        for tab in tabs {
            XCTAssertEqual(tab.layer?.cornerRadius, 0)
            XCTAssertEqual(tab.layer?.borderWidth, 0)
            XCTAssertEqual(tab.layer?.backgroundColor, NSColor.clear.cgColor)
            try sendMouse(.mouseMoved, at: nameCenter(of: tab), in: tab)
            XCTAssertEqual(tab.layer?.backgroundColor, NSColor.clear.cgColor)
            XCTAssertEqual(tab.nameButton.contentTintColor, theme.text)
            XCTAssertFalse(tab.closeButton.isHidden)
            try sendMouse(.mouseMoved, at: editorPoint, in: tab)
            XCTAssertTrue(tab.closeButton.isHidden)
        }
        XCTAssertEqual(inactive.nameButton.contentTintColor, theme.secondary)
        controller.updateTabStyle(.capsule)
        XCTAssertEqual(selected.layer?.cornerRadius, 13)
        XCTAssertEqual(selected.layer?.borderWidth, 1)
        XCTAssertEqual(selected.layer?.backgroundColor, theme.tabSelection.cgColor)
    }

    func testPointerStaysWithHoveredTabWhenSelectionChanges() throws {
        let controller = makeController()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let second = controller.notebook.selectedID
        controller.updateTabStyle(.text)
        controller.showAndFocus()
        let original = try XCTUnwrap(tabViews(in: controller).first { $0.id == first })
        let point = nameCenter(of: original)
        try sendMouse(.mouseMoved, at: point, in: original)
        try clickName(of: original)
        XCTAssertEqual(controller.notebook.selectedID, first)

        let tabs = tabViews(in: controller)
        let selected = try XCTUnwrap(tabs.first { $0.id == first })
        let inactive = try XCTUnwrap(tabs.first { $0.id == second })
        XCTAssertFalse(selected.closeButton.isHidden)
        XCTAssertTrue(inactive.closeButton.isHidden)
        XCTAssertEqual(inactive.nameButton.contentTintColor, AppTheme.light.secondary)

        try sendMouse(.mouseMoved, at: nameCenter(of: inactive), in: inactive)
        XCTAssertTrue(selected.closeButton.isHidden)
        XCTAssertFalse(inactive.closeButton.isHidden)
        XCTAssertEqual(inactive.nameButton.contentTintColor, AppTheme.light.text)
        try sendMouse(.mouseMoved, at: NSPoint(x: point.x, y: point.y - 60), in: inactive)
        XCTAssertTrue(inactive.closeButton.isHidden)
        XCTAssertEqual(inactive.nameButton.contentTintColor, AppTheme.light.secondary)
    }

    func testRenameFieldExpandsAndRestoresWidthOnCancel() throws {
        let controller = makeController()
        controller.showAndFocus()
        let id = controller.notebook.selectedID
        let tab = try XCTUnwrap(tabViews(in: controller).first)
        let restingTabWidth = tab.frame.width
        let restingNameWidth = tab.nameButton.frame.width
        tab.nameButton.performClick(nil)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(descendants(of: tab).compactMap { $0 as? NSTextField }.first { $0.isEditable })
        XCTAssertFalse(field.isHidden)
        XCTAssertGreaterThanOrEqual(field.frame.width, 48)
        XCTAssertLessThan(field.frame.width, 120)
        XCTAssertGreaterThan(field.frame.width, restingNameWidth)
        XCTAssertGreaterThan(tab.frame.width, restingTabWidth)
        let fieldEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let initialFieldWidth = field.frame.width
        let longName = "这是一个会持续变宽的标签名称"
        fieldEditor.selectAll(nil)
        fieldEditor.insertText(longName, replacementRange: fieldEditor.selectedRange())
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let expectedWidth = min(240, ceil((longName as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 12)
        ]).width) + 24)
        XCTAssertGreaterThan(field.frame.width, initialFieldWidth)
        XCTAssertEqual(field.frame.width, expectedWidth, accuracy: 1)
        XCTAssertGreaterThan(tab.frame.width, restingTabWidth)
        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(field.isHidden)
        XCTAssertEqual(tab.frame.width, restingTabWidth, accuracy: 0.5)
        XCTAssertEqual(tab.nameButton.frame.width, restingNameWidth, accuracy: 0.5)
        XCTAssertEqual(controller.notebook.selectedID, id)
    }

    func testReturnSavesNameAndEscapeCancelsRename() throws {
        let controller = makeController()
        controller.showAndFocus()
        let id = controller.notebook.selectedID
        var tab = try XCTUnwrap(tabViews(in: controller).first)
        tab.nameButton.performClick(nil)
        var field = try XCTUnwrap(descendants(of: tab).compactMap { $0 as? NSTextField }.first { $0.isEditable })
        var fieldEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        fieldEditor.string = "回车保存"
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(controller.notebook.tabs[0].name, "回车保存")
        tab = try XCTUnwrap(tabViews(in: controller).first)
        tab.nameButton.performClick(nil)
        field = try XCTUnwrap(descendants(of: tab).compactMap { $0 as? NSTextField }.first { $0.isEditable })
        fieldEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        fieldEditor.string = "取消这个名称"
        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(controller.notebook.tabs[0].name, "回车保存")
        XCTAssertEqual(controller.notebook.selectedID, id)
        XCTAssertTrue(field.isHidden)
    }

    func testWriteFailureKeepsUnsavedContentAndPreventsSwitchingOrDeleting() throws {
        let controller = makeController()
        let first = controller.notebook.selectedID
        XCTAssertTrue(controller.addTab())
        let current = controller.notebook.selectedID
        let backup = directory.appendingPathExtension("backup")
        try FileManager.default.moveItem(at: directory, to: backup)
        try Data("block writes".utf8).write(to: directory)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.moveItem(at: backup, to: directory)
        }
        try editor(in: controller).insertText("尚未保存的文本", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertFalse(controller.selectTab(first))
        XCTAssertFalse(controller.addTab())
        XCTAssertFalse(controller.moveTab(first, to: 1))
        XCTAssertFalse(controller.closeTab(current, confirmed: true))
        XCTAssertEqual(controller.notebook.selectedID, current)
        XCTAssertEqual(controller.notebook.tabs.map(\.id), [first, current])
        XCTAssertEqual(try editor(in: controller).string, "尚未保存的文本")
    }

    func testCorruptNotebookDisablesEditingAndCannotBeOverwritten() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let notebookStore = NotebookStore(legacyStore: store)
        let corrupt = Data("broken tabs".utf8)
        try corrupt.write(to: notebookStore.fileURL)
        let controller = makeController()
        XCTAssertFalse(try editor(in: controller).isEditable)
        XCTAssertFalse(controller.addTab())
        XCTAssertFalse(controller.renameTab(controller.notebook.selectedID, to: "new"))
        XCTAssertTrue(controller.flushSave())
        XCTAssertEqual(try Data(contentsOf: notebookStore.fileURL), corrupt)
    }

    private func nameCenter(of tab: NoteTabView) -> NSPoint {
        tab.convert(NSPoint(x: tab.nameButton.frame.midX, y: tab.nameButton.frame.midY), to: nil)
    }

    private func clickName(of tab: NoteTabView) throws {
        let point = nameCenter(of: tab)
        try sendMouse(.leftMouseDown, at: point, in: tab)
        try sendMouse(.leftMouseUp, at: point, in: tab)
    }

    private func dragName(of tab: NoteTabView, to point: NSPoint) throws {
        try sendMouse(.leftMouseDown, at: nameCenter(of: tab), in: tab)
        try sendMouse(.leftMouseDragged, at: point, in: tab)
        try sendMouse(.leftMouseUp, at: point, in: tab)
    }

    private func sendMouse(_ type: NSEvent.EventType, at point: NSPoint, in tab: NoteTabView) throws {
        let window = try XCTUnwrap(tab.window)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        if type == .leftMouseDown {
            let root = try XCTUnwrap(window.contentView)
            let hit = root.hitTest(try XCTUnwrap(root.superview).convert(point, from: nil))
            XCTAssertTrue(hit === tab, "Expected the tab at \(point), got \(String(describing: hit))")
        }
        window.sendEvent(event)
    }

    private func makeController(frameName: String = "ScratchpadTests-\(UUID().uuidString)") -> NoteWindowController {
        frameNames.insert(frameName)
        let controller = NoteWindowController(store: store, frameAutosaveName: frameName)
        controllers.append(controller)
        return controller
    }

    private func editor(in controller: NoteWindowController) throws -> NoteTextView {
        try XCTUnwrap(descendants(of: try XCTUnwrap(controller.window?.contentView)).compactMap { $0 as? NoteTextView }.first)
    }

    private func tabViews(in controller: NoteWindowController) -> [NoteTabView] {
        descendants(of: controller.window!.contentView!).compactMap { $0 as? NoteTabView }
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
