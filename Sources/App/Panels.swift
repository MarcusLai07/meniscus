// The panels that open under the pill (SPEC §2b): what they share, and the battery's consumption
// curve. The clock's is in `ClockPanel.swift`.

import AppKit
import BarModel
import SwiftUI

/// One panel at a time, under the pill that opened it. A click anywhere else closes it.
final class DropPanel {
    let tile = Tile(level: 26, clickThrough: false)
    private(set) var kind: PanelKind?
    private(set) var owner: UInt32?
    var onClose: () -> Void = {}
    private var monitor: Any?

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
        if monitor == nil {
            // Global monitors only see clicks that go to other apps, never ours.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.close()
            }
        }
    }

    func replace(_ content: AnyView) {
        (tile.contentView as? HostingView<AnyView>)?.rootView = content
    }

    func close() {
        guard kind != nil else { return }
        kind = nil
        owner = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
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

struct PanelChrome<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(theme.text))
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), sweep = Neon.sweep(theme)
                ZStack {
                    shape.fill(Color(theme.panelFill))
                    shape.fill(RadialGradient(colors: [Color(theme.glow[0]).opacity(0.2), .clear], center: .topLeading, startRadius: 0, endRadius: 260))
                    shape.fill(RadialGradient(colors: [Color(theme.glow[2]).opacity(0.18), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 300))
                    // The edge, and its light on the inside.
                    shape.strokeBorder(sweep, lineWidth: 5).blur(radius: 7).opacity(0.75)
                    shape.strokeBorder(sweep, lineWidth: 1.2)
                }
                .clipShape(shape)
            }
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
