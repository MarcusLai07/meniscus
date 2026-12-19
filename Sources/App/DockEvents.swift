// Everything the pointer does on a dock's window (docs/DOCK.md, "Tiles"), heard by AppKit, since ours is never the front app
// (research/023 B). SwiftUI only draws: every press comes here, and `Dock.tile` says which tile it was on.

import AppKit

/// Takes every pointer event on a dock's window, also while another app is in front, and gives points in the capsule's
/// coordinates, from its top left.
final class DockEvents: NSView {
    /// Where the capsule is in the window, from its top left.
    var capsule: CGRect = .zero
    /// Nil: the pointer left.
    var onMove: (CGPoint?) -> Void = { _ in }
    var onClick: (CGPoint) -> Void = { _ in }
    /// How far along, in points.
    var onScroll: (CGFloat) -> Void = { _ in }
    /// How far one line of a mouse wheel goes, in points: a wheel counts lines, a trackpad points.
    var line: CGFloat = 1
    /// A right press.
    var onMenu: (CGPoint) -> Void = { _ in }
    /// A press that moved 4 pt or more: where it began, and where the pointer is now, outside the window too.
    var onDrag: (_ from: CGPoint, _ at: CGPoint) -> Void = { _, _ in }
    var onLetGo: (_ from: CGPoint, _ at: CGPoint) -> Void = { _, _ in }
    /// Files dragged from elsewhere: what they would do where they are, or nil as they leave.
    var onFilesOver: (_ files: [URL], _ at: CGPoint?) -> NSDragOperation = { _, _ in [] }
    var onFiles: (_ files: [URL], _ at: CGPoint) -> Bool = { _, _ in false }

    /// Where a press began, until it ends, and whether it has become a drag.
    private var pressed: CGPoint?
    private var dragging = false

    init(_ content: NSView) {
        super.init(frame: content.frame)
        content.autoresizingMask = [.width, .height]
        content.frame = bounds
        addSubview(content)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { onMove(place(event)) }
    override func mouseMoved(with event: NSEvent) { onMove(place(event)) }
    override func mouseExited(with event: NSEvent) { onMove(nil) }

    override func mouseDown(with event: NSEvent) {
        // Control-click is a right click, as on the macOS Dock.
        if event.modifierFlags.contains(.control) { return onMenu(place(event)) }
        pressed = place(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let point = place(event)
        if !dragging, hypot(point.x - pressed.x, point.y - pressed.y) >= 4 { dragging = true }
        if dragging { onDrag(pressed, point) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let pressed else { return }
        let point = place(event), dragged = dragging
        (self.pressed, dragging) = (nil, false)
        if dragged { onLetGo(pressed, point) } else if hypot(point.x - pressed.x, point.y - pressed.y) < 4 { onClick(pressed) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { over(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { over(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { _ = onFilesOver([], nil) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onFiles(files(sender), place(sender.draggingLocation))
    }

    private func over(_ sender: NSDraggingInfo) -> NSDragOperation {
        onFilesOver(files(sender), place(sender.draggingLocation))
    }

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func rightMouseDown(with event: NSEvent) { onMenu(place(event)) }

    override func scrollWheel(with event: NSEvent) {
        // Along the dock: sideways on a trackpad, or a wheel's turn.
        let along = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        if along != 0 { onScroll(-along * (event.hasPreciseScrollingDeltas ? 1 : line)) }
    }

    private func place(_ event: NSEvent) -> CGPoint { place(event.locationInWindow) }

    /// From the window's coordinates.
    private func place(_ inWindow: NSPoint) -> CGPoint {
        let point = convert(inWindow, from: nil)
        return CGPoint(x: point.x - capsule.minX, y: bounds.height - point.y - capsule.minY)
    }
}
