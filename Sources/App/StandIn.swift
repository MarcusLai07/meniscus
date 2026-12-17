// Our bar on a desktop that isn't showing (research 024). macOS takes windows that are on every desktop away with the one that
// slides out, and the next desktop came in with macOS's own bar, every menu and icon of it, until ours were put back (seen
// live 2026-12-17). These windows belong to one desktop and come in with it. Once the bar itself is there they show nothing.

import AppKit
import BarModel
import Engine

final class StandIn {
    /// What lies behind the real items, and everything over them.
    private let back = Tile(level: 24, clickThrough: true, onOneDesktop: true), front = Tile(level: Tile.covers, clickThrough: true, onOneDesktop: true)
    private var twins: [(of: Tile, view: NSView)] = []

    /// On the desktop that shows now on the display `bar` is on.
    init(_ bar: CGRect) {
        for window in [back, front] {
            window.contentView = Ground()
            window.alphaValue = 0
            window.move(to: bar, animated: false)
            window.show()
        }
    }

    /// Whether its desktop is the one that shows, as macOS says it: some 50 ms after a slide has landed.
    var isSaidHere: Bool { front.isOnActiveSpace }
    var number: Int { front.windowNumber }

    var shows = false {
        didSet {
            guard shows != oldValue else { return }
            for window in [back, front] { window.alphaValue = shows ? 1 : 0 }
            // On the desktop that shows, drawing everything twice would be for nothing.
            if !shows {
                for twin in twins { twin.view.removeFromSuperview() }
                twins = []
            }
        }
    }

    /// Has the same in it as `tiles`, which are in order from back to front, at the same places. `dy`: how far their own bar has
    /// slid away.
    func follow(_ tiles: [Tile], on bar: CGRect, dy: CGFloat) {
        guard shows else { return }
        // What hangs below the bar is drawn too.
        let depth = tiles.filter(\.isPlaced).map { $0.target.maxY - dy }.max() ?? bar.maxY
        let room = CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: max(depth, bar.maxY) - bar.minY)
        back.move(to: bar, animated: false)
        front.move(to: room, animated: false)
        var below: [NSView] = []
        for tile in tiles {
            guard tile.isPlaced, let make = tile.twin else {
                twins.first { $0.of === tile }?.view.isHidden = true
                continue
            }
            let view: NSView, ground = (tile.level.rawValue < Tile.covers ? back : front).contentView
            if let twin = twins.first(where: { $0.of === tile }) {
                view = twin.view
            } else {
                view = make()
                // One that comes later still lies under what comes after it.
                let under = below.last { $0.superview === ground }
                ground?.addSubview(view, positioned: under == nil ? .below : .above, relativeTo: under)
                twins.append((tile, view))
            }
            below.append(view)
            view.isHidden = false
            view.frame = tile.target.offsetBy(dx: -bar.minX, dy: -bar.minY - dy)
        }
    }

    func close() {
        shows = false
        for window in [back, front] { window.hide() }
    }

    /// From the top down, as the tiles' places are. VoiceOver has the bar itself.
    private final class Ground: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func accessibilityChildren() -> [Any]? { [] }
        override func isAccessibilityElement() -> Bool { false }
    }
}

/// The stand-ins of one display's bar.
final class StandIns {
    private var all: [StandIn] = []

    /// The desktop that shows is at rest. `stays`: whether its bar is always there.
    func landed(_ tiles: [Tile], on bar: CGRect, dy: CGFloat, stays: Bool) {
        // On screen and in its place: at once, or the bar would be drawn twice, its covers one over the other.
        let places = WindowWatch.places(of: all.map(\.number)), here = all.map { places[$0.number].map { abs($0.minX - bar.minX) < 1 } ?? false }
        guard let landing = Landing(here: here, said: all.map(\.isSaidHere), stays: stays) else { return }
        let wasOver = zip(all, landing.shows).contains { $0.shows && $1 != true }
        for (standIn, shows) in zip(all, landing.shows) { if let shows { standIn.shows = shows } else { standIn.close() } }
        // A window's alpha goes to the screen with everything else that is to be drawn, and drawing the copy for the desktop that
        // was left takes a tenth of a second. Until then the bar here would be drawn twice.
        if wasOver { CATransaction.flush() }
        all = zip(all, landing.shows).filter { $1 != nil }.map(\.0)
        if landing.needsOne {
            let new = StandIn(bar)
            // Where macOS puts it elsewhere, there would be another one at every landing.
            if new.isSaidHere { all.append(new) } else { new.close() }
        }
        for standIn in all { standIn.follow(tiles, on: bar, dy: dy) }
    }

    /// Nothing of theirs shows until the next landing.
    func rest() {
        for standIn in all { standIn.shows = false }
    }

    func close() {
        for standIn in all { standIn.close() }
        all = []
    }
}
