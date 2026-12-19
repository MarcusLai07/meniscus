// How a panel opens under the pill, and closes (SPEC §2b). What it is drawn with is in `PanelParts.swift`.

import AppKit
import BarModel
import Engine
import SwiftUI

/// Says when the person is done with an open panel: a click elsewhere, or Escape. Our own pieces on the bar
/// don't count, since what they do decides about the panel.
final class Dismissal {
    private var monitors: [Any] = []

    /// `within`: the panel's own place, where its window is larger.
    func watch(_ panel: NSWindow, within: @escaping () -> CGRect? = { nil }, _ done: @escaping () -> Void) {
        stop()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // A global monitor only sees what goes to other apps, a local one only what goes to us.
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { _ in done() },
            NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { if $0.keyCode == 53 { done() } },
            // While Settings or the player has the keyboard. The panel's own window sees to its keys itself.
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak panel] event in
                if event.keyCode == 53, event.window !== panel { done() }
                return event
            },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak panel] event in
                // Not the dock's: it is no part of the bar, and is used while a panel is open.
                let level = event.window?.level.rawValue ?? 0
                if event.window !== panel, level < Tile.covers, level != Tile.dock { done() }
                if event.window === panel, let within = within(), !within.contains(Geometry.global(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin) { done() }
                return event
            },
        ].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }
}

/// One panel at a time, under the pill that opened it.
final class DropPanel {
    private(set) var tile: Tile
    private(set) var kind: PanelKind? { didSet { if kind != oldValue { onKind(kind) } } }
    private(set) var owner: UInt32?
    var onClose: () -> Void = {}
    /// Another panel opened in its place, or none is open any more.
    var onKind: (PanelKind?) -> Void = { _ in }
    /// The liquid of one that closed is back in the bar.
    var onDry: () -> Void = {}
    private let dismissal = Dismissal()
    /// The window of every panel that fades in. One that pours has a new one each time.
    private let box = Tile(level: 26, clickThrough: false)
    private var liquid: PourModel?
    /// What it hangs from, and what is still running back.
    private var source: BarPieces.ID?
    private var drying: [ObjectIdentifier: (on: UInt32, from: BarPieces.ID)] = [:]

    init() { tile = box }

    /// As tall as what is in it: in a shorter window its edge would be cut off above and below (seen live 2026-12-16).
    static func size<Content: View>(_ content: Content, width: CGFloat) -> CGSize {
        CGSize(width: width, height: NSHostingView(rootView: content.frame(width: width)).fittingSize.height.rounded(.up))
    }

    func show(_ kind: PanelKind, owner: UInt32, frame: CGRect, content: AnyView) {
        runBack()
        tile = box
        self.kind = kind
        self.owner = owner
        tile.contentView = host(content)
        tile.move(to: frame, animated: false)
        if !tile.isVisible {
            tile.alphaValue = 0
            tile.show()
        }
        fade(tile, to: 1, 0.18)
        dismissal.watch(tile) { [weak self] in self?.close() }
    }

    /// Lets it run down out of a piece of the bar, behind the window that piece is in. `solid`: that piece isn't see-through any
    /// more, as another panel still hangs from it.
    func pour(_ kind: PanelKind, owner: UInt32, _ pour: Pour, from source: BarPieces.ID?, solid: Bool, behind piece: NSWindow, theme: Theme, content: AnyView) {
        let window = pour.window, local = pour.offsetBy(dx: -window.minX, dy: -window.minY)
        if self.kind == kind, self.owner == owner, let liquid {
            (liquid.pour, liquid.content, self.source) = (local, content, source)
            return tile.move(to: window, animated: false)
        }
        runBack()
        let liquid = PourModel(local, content, solid: solid || Motion.isReduced ? 1 : 0)
        (self.liquid, self.source) = (liquid, source)
        self.kind = kind
        self.owner = owner
        tile = Tile(level: 26, clickThrough: nil)
        tile.contentView = host(PouredPanel(theme: theme, model: liquid))
        tile.move(to: window, animated: false)
        if Motion.isReduced {
            liquid.by = 1
            tile.alphaValue = 0
            fade(tile, to: 1, 0.18)
        } else {
            // Once it has been drawn as it starts.
            DispatchQueue.main.async { [weak self] in
                if self?.liquid === liquid { withAnimation(Motion.spring) { (liquid.by, liquid.solid) = (1, 1) } }
            }
        }
        if piece.isVisible { tile.show(under: piece) } else { tile.show() }
        dismissal.watch(tile, within: { [weak liquid, weak tile] in
            guard let liquid, let tile else { return nil }
            return liquid.pour.into.offsetBy(dx: tile.target.minX, dy: tile.target.minY)
        }) { [weak self] in self?.close() }
    }

    /// What it hangs from has moved, or is gone with its bar: then it closes over at the top.
    func follow(_ mouth: Pour.Mouth?, from source: BarPieces.ID?) {
        guard let liquid else { return }
        guard let mouth else {
            if liquid.loose == 0, liquid.pour.mouth != nil { withAnimation(Motion.spring) { liquid.loose = 1 } }
            return
        }
        var next = liquid.pour.offsetBy(dx: tile.target.minX, dy: tile.target.minY)
        let took = next.mouth == nil
        next.mouth = mouth
        self.source = source
        // Its window has to reach as far as the neck does.
        let window = next.window
        next = next.offsetBy(dx: -window.minX, dy: -window.minY)
        if next != liquid.pour {
            liquid.pour = next
            if took { liquid.loose = 1 }
            tile.move(to: window, animated: false)
        }
        if liquid.loose != 0 { withAnimation(Motion.spring) { liquid.loose = 0 } }
    }

    /// The pieces of a bar that a panel hangs from, or runs back into.
    func sources(on display: UInt32) -> Set<BarPieces.ID> {
        Set(drying.values.filter { $0.on == display }.map(\.from) + (owner == display && liquid != nil ? [source].compactMap { $0 } : []))
    }

    func replace(_ content: AnyView) {
        if let liquid { liquid.content = content } else { (tile.contentView as? HostingView<AnyView>)?.rootView = content }
    }

    func close() {
        guard kind != nil else { return }
        let poured = liquid != nil
        runBack()
        kind = nil
        owner = nil
        dismissal.stop()
        if !poured {
            fade(tile, to: 0, 0.14) { [weak self] in
                guard let self, self.kind == nil || self.tile !== self.box else { return }
                self.box.hide()
                // Its clock would go on ticking.
                self.box.contentView = nil
            }
        }
        onClose()
    }

    /// Quicker than it came, and without a swing.
    private func runBack() {
        guard let liquid else { return }
        self.liquid = nil
        let tile = tile, lasts = 0.16
        if let owner, let source { drying[ObjectIdentifier(liquid)] = (owner, source) }
        if Motion.isReduced { fade(tile, to: 0, lasts) } else { withAnimation(.easeIn(duration: lasts)) { liquid.by = 0 } }
        DispatchQueue.main.asyncAfter(deadline: .now() + lasts + 0.03) { [weak self] in
            tile.hide()
            tile.contentView = nil
            if self?.drying.removeValue(forKey: ObjectIdentifier(liquid)) != nil { self?.onDry() }
        }
    }

    private func host<Content: View>(_ content: Content) -> NSView {
        let host = HostingView(rootView: content)
        // The frame is ours to give: a view that would like more room must not grow the window.
        host.sizingOptions = []
        return host
    }

    private func fade(_ tile: Tile, to alpha: CGFloat, _ lasts: Double, _ done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = lasts
            tile.animator().alphaValue = alpha
        }, completionHandler: done)
    }
}
