// A small borderless window on the bar (docs/ENGINE.md 4.2) that stays where it belongs.

import AppKit
import BarModel
import Engine
import SwiftUI

final class Tile: NSPanel {
    /// The level of the covers, just above macOS's bar. What lies on them and the panels are one higher, and
    /// everything of ours on the desktop is below.
    static let covers = WindowWatch.covers
    /// The dock's: the real Dock's level, over ordinary windows and under the bar's (research/023 B).
    static let dock = 20

    /// Where the tile belongs, in global top-left coordinates.
    private(set) var target: CGRect = .zero
    /// Where a move under way ends, and which of them it is.
    private var flight: (to: NSRect, number: Int)?
    private var flights = 0
    /// How the piece in it lies there.
    private var seat = Seat()
    /// It stays on the desktop it first shows on, where the others are on every one.
    private let onOneDesktop: Bool

    /// Makes what is in it once more, for a stand-in, which gives it its size.
    private(set) var twin: (() -> NSView)?

    func fill<Content: View>(_ content: @escaping () -> Content) {
        contentView = HostingView(rootView: content())
        twin = {
            let view = HostingView(rootView: content().environment(\.isStandIn, true))
            view.sizingOptions = []
            return view
        }
    }

    /// `clickThrough`: nil for a window that takes the clicks only where something is drawn. macOS sees to that as long as it is
    /// never told otherwise. `onOneDesktop`: it stays on the desktop it first shows on.
    init(level: Int, clickThrough: Bool?, onOneDesktop: Bool = false) {
        self.onOneDesktop = onOneDesktop
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = NSWindow.Level(rawValue: level)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        if let clickThrough { ignoresMouseEvents = clickThrough }
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // Panels fade in and out by default, which would lag behind the bar.
        animationBehavior = .none
        // We are never the front app, and tooltips are off then.
        allowsToolTipsWhenApplicationIsInactive = true
        collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        if !onOneDesktop { collectionBehavior.insert(.canJoinAllSpaces) }
        // Every Space change moves our windows; putting each back from its own screen
        // notification holds (research 005 D).
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged), name: NSWindow.didChangeScreenNotification, object: self
        )
    }

    /// For a panel with something to type in: the keyboard comes to it while the app in front stays there.
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    // The system would push a window below the menu bar; ours belong on it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    @objc private func screenChanged() {
        place(animated: false)
    }

    func move(to rect: CGRect, animated: Bool) {
        target = rect
        place(animated: animated)
    }

    /// Moves the piece in it there. When the room around the piece changes, the window has it at once, without the piece
    /// stirring, and only then they move.
    func move(piece: CGRect, in seat: Seat, animated: Bool) {
        if animated, isVisible, !seat.hasSameRoom(as: self.seat) {
            move(to: seat.window(self.seat.piece(in: Geometry.global(frame))), animated: false)
        }
        self.seat = seat
        move(to: seat.window(piece), animated: animated)
    }

    private func place(animated: Bool) {
        let frame = Geometry.appKit(target)
        // There, or on its way there.
        guard frame != (flight?.to ?? self.frame) else { return }
        if animated, isVisible, !Motion.isReduced {
            flights += 1
            let number = flights
            flight = (frame, number)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration
                context.timingFunction = Motion.curve
                animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                guard let self, flight?.number == number else { return }
                flight = nil
                // A change of Space may have moved it meanwhile.
                place(animated: false)
            }
        } else {
            if flight != nil {
                flight = nil
                // Else the move goes on, and the window ends up where that went.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    animator().setFrame(frame, display: true)
                }
            }
            setFrame(frame, display: true)
        }
    }

    /// Kept off screen while its bar is hidden, with its contents up to date, so it comes
    /// back drawn.
    var held = false {
        didSet { if held, isVisible { orderOut(nil) } }
    }
    /// Whether it is on its bar, which may be hidden itself.
    private(set) var isPlaced = false
    /// The other app's window it was put under last.
    private var island: Int?

    func show() {
        isPlaced = true
        guard !isVisible, !held else { return }
        if !onOneDesktop { joinDesktops() }
        orderFrontRegardless()
        island = nil
    }

    /// Right under another window of ours, which is there already.
    func show(under other: NSWindow) {
        isPlaced = true
        guard !isVisible, !held else { return }
        if !onOneDesktop { joinDesktops() }
        order(.below, relativeTo: other.windowNumber)
    }

    /// Under another app's island at the same level, where there is one: before it ever lies over it, and again should it.
    func show(under island: FloatingIsland?) {
        guard let island else {
            // It may have been put under something that is no island, such as an icon macOS was just moving.
            if isVisible, self.island != nil { orderFrontRegardless() }
            self.island = nil
            return show()
        }
        isPlaced = true
        guard !held else { return }
        if !isVisible { if !onOneDesktop { joinDesktops() } } else if !island.covered, self.island == island.window { return }
        order(.below, relativeTo: island.window)
        self.island = island.window
    }

    func hide() {
        isPlaced = false
        if isVisible { orderOut(nil) }
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        if !onOneDesktop { leaveDesktops() }
    }
}

/// A window of ours is on every desktop only while it shows. macOS can leave a hidden one on a single desktop, and both it and AppKit
/// may go on saying that it is on all of them. Then only a real change brings it back, and off and on again at once is none: it has
/// to be off for a while, as it is while it is hidden (research/026).
extension NSWindow {
    /// Right before it shows.
    func joinDesktops() { collectionBehavior.insert(.canJoinAllSpaces) }
    /// Once it is hidden.
    func leaveDesktops() { collectionBehavior.remove(.canJoinAllSpaces) }
}

/// A hosting view that takes the first click, since our windows never become key.
final class HostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension Color {
    init(_ rgba: RGBA) {
        self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}
