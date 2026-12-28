import AppKit

final class NoteTabStrip: NSStackView {
    var onMove: ((UUID, Int) -> Void)?
    var theme: AppTheme = .light {
        didSet { insertionMarker.backgroundColor = theme.accent.cgColor }
    }
    private var pointerLocation: NSPoint?
    private weak var hoveredTab: NoteTabView?
    private weak var draggedTab: NoteTabView?
    private var dragPoint = NSPoint.zero
    private var scrollTimer: Timer?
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

    deinit { scrollTimer?.invalidate() }

    override func layout() {
        super.layout()
        refreshHover()
    }

    func updatePointerLocation(_ point: NSPoint?) {
        pointerLocation = point
        refreshHover()
    }

    func refreshHover() {
        let tab = pointerLocation.flatMap(tab(at:))
        guard tab !== hoveredTab else { return }
        hoveredTab?.updateHover(false)
        hoveredTab = tab
        tab?.updateHover(true)
    }

    private func tab(at point: NSPoint) -> NoteTabView? {
        guard let viewport = enclosingScrollView?.contentView,
              viewport.bounds.contains(viewport.convert(point, from: nil)) else { return nil }
        let local = convert(point, from: nil)
        return arrangedSubviews.first(where: { $0.frame.contains(local) }) as? NoteTabView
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
