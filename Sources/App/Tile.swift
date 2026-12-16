// A small borderless window on the bar (docs/ENGINE.md 4.2) that stays where it belongs.

import AppKit
import BarModel
import Engine
import SwiftUI

final class Tile: NSPanel {
    /// The level of the covers, just above macOS's bar. What lies on them and the panels are one higher, and
    /// everything of ours on the desktop is below.
    static let covers = 25

    /// Where the tile belongs, in global top-left coordinates.
    private(set) var target: CGRect = .zero

    init(level: Int, clickThrough: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = NSWindow.Level(rawValue: level)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = clickThrough
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // Panels fade in and out by default, which would lag behind the bar.
        animationBehavior = .none
        // We are never the front app, and tooltips are off then.
        allowsToolTipsWhenApplicationIsInactive = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // Every Space change moves our windows; putting each back from its own screen
        // notification holds (research 005 D).
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged), name: NSWindow.didChangeScreenNotification, object: self
        )
    }

    override var canBecomeKey: Bool { false }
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

    private func place(animated: Bool) {
        let frame = Geometry.appKit(target)
        guard frame != self.frame else { return }
        if animated, isVisible, !Motion.isReduced {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration
                context.timingFunction = Motion.curve
                animator().setFrame(frame, display: true)
            }
        } else {
            setFrame(frame, display: true)
        }
    }

    /// Kept off screen while its bar is hidden, with its contents up to date, so it comes
    /// back drawn.
    var held = false {
        didSet { if held { hide() } }
    }

    func show() {
        if !isVisible, !held { orderFrontRegardless() }
    }

    func hide() {
        if isVisible { orderOut(nil) }
    }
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
