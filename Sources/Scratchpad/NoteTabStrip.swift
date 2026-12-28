import AppKit

final class NoteTabStrip: NSStackView {
    var onMove: ((UUID, Int) -> Void)?
    var theme: AppTheme = .light {
        didSet { insertionMarker.backgroundColor = theme.accent.cgColor }
    }
    private weak var draggedTab: NoteTabView?
    private var dragPoint = NSPoint.zero
    private var scrollTimer: Timer?
    private var hoverTimer: Timer?
    private let insertionMarker = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        insertionMarker.backgroundColor = AppTheme.light.accent.cgColor
        insertionMarker.cornerRadius = 1
        insertionMarker.zPosition = 1
        insertionMarker.isHidden = true
        layer?.addSublayer(insertionMarker)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        scrollTimer?.invalidate()
        hoverTimer?.invalidate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopHoverTracking()
        } else {
            startHoverTracking()
        }
    }

    private func startHoverTracking() {
        guard hoverTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.refreshHover()
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func stopHoverTracking() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    /// Hover is derived from the real pointer location instead of tracking-area
    /// enter/exit events: those get synthesized or dropped around subview buttons
    /// and while sliding quickly between sibling tabs, leaving a tab stuck in the
    /// wrong hover state. Polling the pointer keeps the highlight on whichever tab
    /// the cursor is actually resting on.
    private func refreshHover() {
        guard let window, window.isVisible, window.isKeyWindow else {
            for case let tab as NoteTabView in arrangedSubviews where tab.isHovered {
                tab.setHovered(false)
            }
            return
        }
        let pointInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let tabs = arrangedSubviews.compactMap { $0 as? NoteTabView }
        let hoveredTab = tabs.first { tab in
            tab.visibleRect.contains(tab.convert(pointInWindow, from: nil))
        }
        for tab in tabs {
            let hovered = tab === hoveredTab
            if tab.isHovered != hovered { tab.setHovered(hovered) }
        }
    }

    func updateDrag(from tab: NoteTabView, at point: NSPoint) {
        if draggedTab == nil {
            guard arrangedSubviews.contains(tab) else { return }
            draggedTab = tab
            tab.alphaValue = 0.45
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                self?.scrollTowardDragPoint()
            }
            scrollTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        dragPoint = point
        updateInsertionMarker()
    }

    func finishDrag(from tab: NoteTabView, at point: NSPoint) {
        guard draggedTab === tab else { return }
        let index = destination(for: tab, at: point)?.index
        cancelDrag()
        if let index { onMove?(tab.id, index) }
    }

    func cancelDrag() {
        scrollTimer?.invalidate()
        scrollTimer = nil
        draggedTab?.alphaValue = 1
        draggedTab = nil
        insertionMarker.isHidden = true
    }

    private func destination(for tab: NoteTabView, at point: NSPoint) -> (index: Int, x: CGFloat)? {
        guard let viewport = enclosingScrollView?.contentView,
              viewport.bounds.contains(viewport.convert(point, from: nil)) else { return nil }
        let local = convert(point, from: nil)
        let others = arrangedSubviews.filter { $0 !== tab }
        guard let last = others.last else { return nil }
        if let index = others.firstIndex(where: { local.x < $0.frame.midX }) {
            return (index, others[index].frame.minX)
        }
        return (others.count, last.frame.maxX)
    }

    private func updateInsertionMarker() {
        guard let tab = draggedTab, let target = destination(for: tab, at: dragPoint),
              arrangedSubviews.firstIndex(of: tab) != target.index else {
            insertionMarker.isHidden = true
            return
        }
        let x = min(max(target.x, visibleRect.minX + 1), visibleRect.maxX - 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        insertionMarker.frame = NSRect(x: x - 1, y: 3, width: 2, height: bounds.height - 6)
        insertionMarker.isHidden = false
        CATransaction.commit()
    }

    private func scrollTowardDragPoint() {
        guard let scroll = enclosingScrollView as? OverlayScrollView else { return }
        let viewport = scroll.contentView
        let point = viewport.convert(dragPoint, from: nil)
        guard viewport.bounds.contains(point) else { return }
        let edge: CGFloat = 24
        let left = point.x - viewport.bounds.minX
        let right = viewport.bounds.maxX - point.x
        let delta = (max(0, edge - right) - max(0, edge - left)) / 3
        guard delta != 0 else { return }
        let previous = scroll.offset
        scroll.scroll(to: previous + delta)
        if scroll.offset != previous { updateInsertionMarker() }
    }
}
