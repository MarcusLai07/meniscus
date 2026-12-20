// The dock's own panel (docs/DOCK.md, "Folders"): it opens above a tile, and is none of the bar's. A folder's takes the keyboard,
// for its search; a preview's never does. What is in them is in `DockPreviews.swift` and `DockFolderPanel.swift`.

import AppKit
import BarModel
import Engine
import SwiftUI

/// Where a tile is, for what opens above it. Global, from the top left.
struct DockAnchor: Equatable {
    var display: DisplayInfo
    var layout: DockLayout
    /// The tile's middle.
    var x: CGFloat
    /// Between the capsule and the panel: the lifted tile has room there.
    var gap: CGFloat

    func frame(_ size: CGSize) -> CGRect { Dock.panel(size, over: x, above: layout, gap: gap, on: display) }

    /// How large a panel can be.
    var room: CGSize { CGSize(width: display.frame.width - 24, height: layout.capsule.minY - gap - display.barRect.maxY - 8) }
}

@MainActor
final class DockPanel {
    private let tile: Tile
    private let dismissal = Dismissal()
    private var keys: Any?
    private(set) var isOpen = false
    /// A click elsewhere, or Escape pressed in it.
    var onDismiss: (_ escaped: Bool) -> Void = { _ in }

    /// `takesKeys`: opens with the keyboard, while the app in front stays in front.
    init(takesKeys: Bool) {
        tile = Tile(level: Tile.dock, clickThrough: false)
        tile.takesKeys = takesKeys
    }

    /// As high as it needs to be in that width, and no higher than there is room for.
    static func size<Content: View>(_ content: Content, width: CGFloat, in room: CGSize) -> CGSize {
        let size = DropPanel.size(content, width: min(width, room.width))
        return CGSize(width: size.width, height: min(size.height, room.height))
    }

    /// `onOver`: the pointer came onto it, or left.
    func open<Content: View>(_ content: Content, at frame: CGRect, onOver: @escaping (Bool) -> Void = { _ in }) {
        let host = HostingView(rootView: content)
        host.sizingOptions = []
        tile.contentView = PointerOver(host, onOver)
        tile.move(to: frame, animated: isOpen)
        if !isOpen {
            isOpen = true
            tile.alphaValue = 0
            tile.show()
        }
        // The dock's windows are at the same level.
        tile.orderFrontRegardless()
        fade(to: 1, 0.16)
        dismissal.watch(tile) { [weak self] in MainActor.assumeIsolated { self?.onDismiss(false) } }
        guard tile.takesKeys else { return }
        tile.makeKey()
        if keys == nil {
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === tile, event.keyCode == 53 else { return event }
                // Escape is the input method's first, while a word is being put together.
                if (tile.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
                MainActor.assumeIsolated { self.onDismiss(true) }
                return nil
            }
        }
    }

    func move(to frame: CGRect) { if isOpen { tile.move(to: frame, animated: true) } }

    /// Its place, while it is open.
    var frame: CGRect? { isOpen ? tile.target : nil }

    func close() {
        guard isOpen else { return }
        isOpen = false
        dismissal.stop()
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        fade(to: 0, 0.12) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isOpen else { return }
                // The keyboard goes back to the app in front.
                self.tile.hide()
                self.tile.contentView = nil
            }
        }
    }

    private func fade(to alpha: CGFloat, _ lasts: Double, _ done: (@Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = lasts
            tile.animator().alphaValue = alpha
        }, completionHandler: done)
    }
}

/// Tells when the pointer comes onto what it holds, and leaves it, also while another app is in front.
private final class PointerOver: NSView {
    private let onOver: (Bool) -> Void

    init(_ content: NSView, _ onOver: @escaping (Bool) -> Void) {
        self.onOver = onOver
        super.init(frame: content.frame)
        content.autoresizingMask = [.width, .height]
        content.frame = bounds
        addSubview(content)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { onOver(true) }
    override func mouseExited(with event: NSEvent) { onOver(false) }
}

/// One of a few, side by side in a panel.
struct DockChoice<Value: Hashable>: View {
    var label: String
    @Binding var selection: Value
    var options: [(Value, String)]
    var theme: Theme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                let chosen = value == selection
                Button { selection = value } label: {
                    Text(name).font(theme.font(11.5, .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(Color(chosen ? ink : theme.secondaryText))
                        .padding(.horizontal, 9).frame(height: 22)
                        .background { if chosen { shape.fill(fill) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }

    private var ink: RGBA { theme.kit == .liquid ? theme.onLiquid : theme.onGlow }
    private var fill: LinearGradient { theme.kit == .liquid ? theme.dip : Neon.sweep(theme) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: theme.kit == .liquid ? 11 : 6, style: .continuous) }
}
