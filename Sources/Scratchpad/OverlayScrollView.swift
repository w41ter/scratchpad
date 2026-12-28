import AppKit

/// Keep AppKit's clip view, but draw our own indicator so system scrollbar
/// preferences cannot keep it visible or change the editor/tab layout.
final class OverlayScrollView: NSScrollView {
    let orientation: NSLayoutConstraint.Orientation
    let indicator: ScrollIndicator
    var onScroll: (() -> Void)?
    var fadeDelay: TimeInterval = 0.8
    var indicatorColor = EditorTheme.solarizedLight.secondary {
        didSet { indicator.needsDisplay = true }
    }
    private var hideTimer: Timer?
    private var boundsObserver: NSObjectProtocol?
    private var lastOrigin = NSPoint.zero
    private var isHoveringIndicator = false
    private var isDraggingIndicator = false

    init(orientation: NSLayoutConstraint.Orientation) {
        self.orientation = orientation
        indicator = ScrollIndicator(orientation: orientation)
        super.init(frame: .zero)
        hasVerticalScroller = false
        hasHorizontalScroller = false
        borderType = .noBorder
        indicator.scrollView = self
        indicator.alphaValue = 0
        addSubview(indicator)
        contentView.postsBoundsChangedNotifications = true
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.indicator.needsDisplay = true
            if self.lastOrigin != self.contentView.bounds.origin {
                self.lastOrigin = self.contentView.bounds.origin
                self.flashIndicator()
                self.onScroll?()
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // AppKit skips clip-view hit testing inside the titlebar area of a
        // full-size-content window; forward tab-bar clicks to the document view.
        if orientation == .horizontal, let documentView {
            let local = convert(point, from: superview)
            let clipPoint = contentView.convert(local, from: self)
            if contentView.bounds.contains(clipPoint),
               let hit = documentView.hitTest(clipPoint) {
                return hit
            }
        }
        return super.hitTest(point)
    }

    deinit {
        hideTimer?.invalidate()
        if let boundsObserver { NotificationCenter.default.removeObserver(boundsObserver) }
    }

    override func tile() {
        super.tile()
        guard indicator.superview != nil else { return }
        if orientation == .horizontal {
            // A compact six-point gutter sits below the tab/button row.
            contentView.frame = NSRect(x: 0, y: isFlipped ? 0 : 6, width: bounds.width, height: max(0, bounds.height - 6))
            indicator.frame = NSRect(x: 3, y: isFlipped ? max(0, bounds.height - 5) : 1,
                                     width: max(0, bounds.width - 6), height: 4)
        } else {
            indicator.frame = NSRect(x: max(0, bounds.width - 10), y: 3, width: 8, height: max(0, bounds.height - 6))
        }
        indicator.needsDisplay = true
        if scrollableDistance <= 0 { indicator.alphaValue = 0 }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = orientation == .horizontal && abs(event.scrollingDeltaX) > 0.01
            ? event.scrollingDeltaX : event.scrollingDeltaY
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        let direction: CGFloat = orientation == .vertical && documentView?.isFlipped == false ? -1 : 1
        // Wheel and trackpad momentum events use the same bounded clip origin.
        scroll(to: offset - delta * scale * direction)
        flashIndicator()
    }

    var viewportLength: CGFloat {
        orientation == .horizontal ? contentView.bounds.width : contentView.bounds.height
    }

    var documentLength: CGFloat {
        guard let documentView else { return 0 }
        return orientation == .horizontal ? documentView.frame.width : documentView.frame.height
    }

    var scrollableDistance: CGFloat { max(0, documentLength - viewportLength) }

    var offset: CGFloat {
        orientation == .horizontal ? contentView.bounds.origin.x : contentView.bounds.origin.y
    }

    func scroll(to offset: CGFloat) {
        var origin = contentView.bounds.origin
        let value = min(scrollableDistance, max(0, offset))
        if orientation == .horizontal { origin.x = value } else { origin.y = value }
        contentView.scroll(to: origin)
        reflectScrolledClipView(contentView)
    }

    func setIndicatorHovered(_ hovered: Bool) {
        isHoveringIndicator = hovered
        if hovered { flashIndicator() } else { scheduleFade() }
    }

    func setIndicatorDragging(_ dragging: Bool) {
        isDraggingIndicator = dragging
        if dragging { flashIndicator() } else { scheduleFade() }
    }

    private func flashIndicator() {
        hideTimer?.invalidate()
        guard scrollableDistance > 0 else { indicator.alphaValue = 0; return }
        indicator.alphaValue = 1
        scheduleFade()
    }

    private func scheduleFade() {
        hideTimer?.invalidate()
        guard !isHoveringIndicator, !isDraggingIndicator else { return }
        let timer = Timer(timeInterval: fadeDelay, repeats: false) { [weak self] _ in
            guard let self, !self.isHoveringIndicator, !self.isDraggingIndicator else { return }
            self.indicator.alphaValue = 0
        }
        hideTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

final class ScrollIndicator: NSView {
    weak var scrollView: OverlayScrollView?
    private let orientation: NSLayoutConstraint.Orientation
    private var tracking: NSTrackingArea?
    private var dragOffset: CGFloat = 0
    override var isFlipped: Bool { true }

    init(orientation: NSLayoutConstraint.Orientation) {
        self.orientation = orientation
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.scrollBar)
        setAccessibilityLabel(orientation == .horizontal ? "Tab 横向滚动条" : "笔记垂直滚动条")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { scrollView?.setIndicatorHovered(true) }
    override func mouseExited(with event: NSEvent) { scrollView?.setIndicatorHovered(false) }

    var knobRect: NSRect {
        guard let scrollView, scrollView.scrollableDistance > 0 else { return .zero }
        let trackLength = orientation == .horizontal ? bounds.width : bounds.height
        let length = min(trackLength, max(24, trackLength * scrollView.viewportLength / max(1, scrollView.documentLength)))
        var fraction = min(1, max(0, scrollView.offset / scrollView.scrollableDistance))
        if orientation == .vertical, scrollView.documentView?.isFlipped == false { fraction = 1 - fraction }
        let position = (trackLength - length) * fraction
        return orientation == .horizontal
            ? NSRect(x: position, y: (bounds.height - 3) / 2, width: length, height: 3)
            : NSRect(x: (bounds.width - 4) / 2, y: position, width: 4, height: length)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = knobRect
        guard !rect.isEmpty else { return }
        (scrollView?.indicatorColor ?? .secondaryLabelColor).withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard let scrollView, scrollView.scrollableDistance > 0 else { return }
        scrollView.setIndicatorDragging(true)
        let point = convert(event.locationInWindow, from: nil)
        let rect = knobRect
        let position = orientation == .horizontal ? point.x : point.y
        let start = orientation == .horizontal ? rect.minX : rect.minY
        let length = orientation == .horizontal ? rect.width : rect.height
        dragOffset = rect.contains(point) ? position - start : length / 2
        moveKnob(to: position - dragOffset)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        moveKnob(to: (orientation == .horizontal ? point.x : point.y) - dragOffset)
    }

    override func mouseUp(with event: NSEvent) { scrollView?.setIndicatorDragging(false) }

    private func moveKnob(to position: CGFloat) {
        guard let scrollView else { return }
        let trackLength = orientation == .horizontal ? bounds.width : bounds.height
        let knobLength = orientation == .horizontal ? knobRect.width : knobRect.height
        var fraction = min(1, max(0, position / max(1, trackLength - knobLength)))
        if orientation == .vertical, scrollView.documentView?.isFlipped == false { fraction = 1 - fraction }
        scrollView.scroll(to: fraction * scrollView.scrollableDistance)
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard let scrollView else { return false }
        scrollView.scroll(to: scrollView.offset + scrollView.viewportLength * 0.8)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard let scrollView else { return false }
        scrollView.scroll(to: scrollView.offset - scrollView.viewportLength * 0.8)
        return true
    }
}
