// The panels that open under the pill (SPEC §2b): what they share, and the battery's consumption
// curve. The clock's is in `ClockPanel.swift`.

import AppKit
import BarModel
import SwiftUI

/// Says when the person is done with an open panel: a click elsewhere, or Escape. Our own pieces on the bar
/// don't count, since what they do decides about the panel.
final class Dismissal {
    private var monitors: [Any] = []

    func watch(_ panel: NSWindow, _ done: @escaping () -> Void) {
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
                if event.window !== panel, (event.window?.level.rawValue ?? 0) < Tile.covers { done() }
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
    let tile = Tile(level: 26, clickThrough: false)
    private(set) var kind: PanelKind? { didSet { if kind != oldValue { onKind(kind) } } }
    private(set) var owner: UInt32?
    var onClose: () -> Void = {}
    /// Another panel opened in its place, or none is open any more.
    var onKind: (PanelKind?) -> Void = { _ in }
    private let dismissal = Dismissal()

    /// As tall as what is in it: in a shorter window its edge would be cut off above and below (seen live 2026-12-16).
    static func size<Content: View>(_ content: Content, width: CGFloat) -> CGSize {
        CGSize(width: width, height: NSHostingView(rootView: content.frame(width: width)).fittingSize.height.rounded(.up))
    }

    func show(_ kind: PanelKind, owner: UInt32, frame: CGRect, content: AnyView) {
        self.kind = kind
        self.owner = owner
        let host = HostingView(rootView: content)
        // The frame is ours to give: a view that would like more room must not grow the window.
        host.sizingOptions = []
        tile.contentView = host
        tile.move(to: frame, animated: false)
        if !tile.isVisible {
            tile.alphaValue = 0
            tile.show()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            tile.animator().alphaValue = 1
        }
        dismissal.watch(tile) { [weak self] in self?.close() }
    }

    func replace(_ content: AnyView) {
        (tile.contentView as? HostingView<AnyView>)?.rootView = content
    }

    func close() {
        guard kind != nil else { return }
        kind = nil
        owner = nil
        dismissal.stop()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            tile.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.kind == nil else { return }
            self.tile.hide()
            // Its clock would go on ticking.
            self.tile.contentView = nil
        })
        onClose()
    }
}

/// What every panel under the bar is drawn on.
struct PanelBack: View {
    var theme: Theme
    /// How thick the edge's light on the inside is.
    var glow: CGFloat = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), sweep = Neon.sweep(theme)
        ZStack {
            shape.fill(Color(theme.panelFill))
            shape.fill(RadialGradient(colors: [Color(theme.glow[0]).opacity(0.2), .clear], center: .topLeading, startRadius: 0, endRadius: 260))
            shape.fill(RadialGradient(colors: [Color(theme.glow[2]).opacity(0.18), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 300))
            // The edge, and its light on the inside.
            shape.strokeBorder(sweep, lineWidth: glow).blur(radius: glow + 2).opacity(0.75)
            shape.strokeBorder(sweep, lineWidth: 1.2)
        }
        .clipShape(shape)
    }
}

struct PanelChrome<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(theme.text))
            .background(PanelBack(theme: theme))
    }
}

struct PanelButton: View {
    var title: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(theme.text).opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
