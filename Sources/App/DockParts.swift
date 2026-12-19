// The dock's parts (docs/DOCK.md): the capsule, its tiles, the marks of a running app and of the one in front, and the name
// above the tile under the pointer. Their sizes come from the icon's, so that the size setting scales them as one; the kit
// decides the capsule's corners and the name's words, and `Island` draws the rest as each kit does.

import AppKit
import BarModel
import SwiftUI

/// A tile as it is drawn. `icon` nil: an app that isn't on this Mac any more.
struct DockShown: Identifiable {
    var tile: DockTile
    var icon: NSImage?
    var name: String
    var id: String { tile.id }
}

/// A tile being dragged: where its middle is, in the capsule's coordinates from its top left, and where the others make room for it.
/// Nil `slot`: off the dock, drawn at half strength, with its room kept where it was.
struct DockDrag: Equatable {
    var id: String
    var at: CGPoint
    var slot: Int?
}

/// Sizes from the icon's, as `PanelMeasures` are from the kit.
struct DockMeasures {
    /// The capsule's corners.
    var radius: CGFloat
    /// How wide the running dot is, and its glow.
    var dot: CGFloat, glow: CGFloat
    /// The front app's line.
    var line: CGSize
    /// How far the tile under the pointer rises, and the room it and its name need above the capsule.
    var lift: CGFloat, above: CGFloat
}

extension Theme {
    func dock(icon: CGFloat, height: CGFloat) -> DockMeasures {
        let radius = switch kit {
        case .liquid: height / 2
        // The bar's corners grown with the height: Outline stays nearly square, and Islands round.
        case .standard: min(self.radius * height / 24, height / 2)
        }
        let lift = icon / 6
        return DockMeasures(radius: radius, dot: icon / 10, glow: icon / 5, line: CGSize(width: icon * 3 / 8, height: icon / 14),
                            lift: lift, above: lift + DockName.gap + DockName.height)
    }
}

/// The capsule and its tiles, in a frame the capsule's size. A lifted tile and its name reach `above` out of its top.
struct DockView: View {
    var theme: Theme
    var layout: DockLayout
    var shown: [DockShown]
    var lifted: String? = nil
    /// How far the tiles are moved along, from 0 to `layout.overflow`.
    var scroll: CGFloat = 0
    var drag: DockDrag? = nil

    var body: some View {
        let measures = theme.dock(icon: layout.icon, height: layout.capsule.height)
        ZStack(alignment: .topLeading) {
            Island(theme: theme, radius: measures.radius, glass: true)
            if layout.overflow > 0 {
                // Moved along by hand rather than in a scroll view, so that `Dock.tile` finds what is drawn. Clipped to the
                // capsule, and above it for the lifted tile and its name.
                tiles(measures).offset(x: -scroll)
                    .frame(width: layout.capsule.width, height: layout.capsule.height, alignment: .topLeading)
                    .mask(alignment: .bottom) {
                        VStack(spacing: 0) {
                            Rectangle().frame(height: measures.above)
                            RoundedRectangle(cornerRadius: measures.radius, style: .continuous).frame(height: layout.capsule.height)
                        }
                        .frame(width: layout.capsule.width)
                    }
            } else {
                tiles(measures)
            }
            if let drag, let one = shown.first(where: { $0.id == drag.id }) {
                // Over the rest, outside the tiles' moving along and their clipping, so that it shows off the dock too.
                DockIcon(theme: theme, icon: one.icon, size: layout.icon)
                    .opacity(drag.slot == nil ? 0.5 : 1)
                    .position(x: drag.at.x, y: drag.at.y)
            }
        }
        .frame(width: layout.capsule.width, height: layout.capsule.height)
        .animation(Motion.spring, value: shown.map(\.id))
        .animation(Motion.spring, value: lifted)
        .animation(Motion.spring, value: drag?.slot)
    }

    /// Which square each tile sits in: while one is held, the others leave its room, at `slot` or where it was.
    private func square(_ index: Int, held from: Int?) -> CGRect {
        guard let from, let drag else { return layout.tiles[index] }
        let room = drag.slot.map { $0 > from ? $0 - 1 : $0 } ?? from, other = index < from ? index : index - 1
        return layout.tiles[min(other < room ? other : other + 1, layout.tiles.count - 1)]
    }

    /// Each where the layout puts it, with its mark under it in the padding.
    private func tiles(_ measures: DockMeasures) -> some View {
        ZStack(alignment: .topLeading) {
            let held = drag.flatMap { drag in shown.firstIndex { $0.id == drag.id } }
            ForEach(Array(shown.prefix(layout.tiles.count).enumerated()), id: \.element.id) { index, one in
                let square = square(index, held: held), up = one.id == lifted ? measures.lift : 0
                Group {
                    // The held tile is drawn over the rest, in `body`.
                    if index != held {
                        DockIcon(theme: theme, icon: one.icon, size: square.width)
                            .modifier(Bob(on: one.tile.opening, height: measures.lift))
                            .position(x: square.midX, y: square.midY - up)
                        DockMark(theme: theme, tile: one.tile, measures: measures)
                            .position(x: square.midX, y: square.maxY + square.minY / 2)
                        if up > 0 {
                            DockName(theme: theme, name: one.name)
                                .position(x: square.midX, y: square.minY - up - DockName.gap - DockName.height / 2)
                        }
                    }
                }
                .transition(.opacity.combined(with: .scale))
            }
        }
    }
}

/// An app that is opening rises and falls until it is ready, with `Motion.bob`. Still in pictures and on stand-ins.
private struct Bob: ViewModifier {
    var on: Bool
    var height: CGFloat
    @State private var up = false
    @Environment(\.moment) private var moment
    @Environment(\.isStandIn) private var isStandIn

    func body(content: Content) -> some View {
        content.offset(y: up ? -height : 0)
            .onAppear(perform: follow)
            .onChange(of: on) { follow() }
    }

    private func follow() {
        if on, moment == nil, !isStandIn, let bob = Motion.bob {
            withAnimation(bob) { up = true }
        } else {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { up = false }
        }
    }
}

/// An app's icon, or the place of one that isn't there any more.
private struct DockIcon: View {
    var theme: Theme
    var icon: NSImage?
    var size: CGFloat

    var body: some View {
        if let icon {
            Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: size, height: size)
        } else {
            let faint = Color(theme.secondaryText).opacity(0.5)
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.18, style: .continuous).inset(by: size * 0.1)
                    .stroke(faint, style: StrokeStyle(lineWidth: max(1, size / 32), dash: [size / 12, size / 16]))
                Image(systemName: "questionmark").font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(faint)
            }
            .frame(width: size, height: size)
        }
    }
}

/// A glowing dot under a running app, and a short line under the one in front, both in the accent.
private struct DockMark: View {
    var theme: Theme
    var tile: DockTile
    var measures: DockMeasures

    var body: some View {
        let accent = Color(theme.accent)
        if tile.front {
            Capsule().fill(accent).frame(width: measures.line.width, height: measures.line.height)
        } else if tile.running {
            ZStack {
                Circle().fill(accent.opacity(0.25)).frame(width: measures.glow, height: measures.glow)
                Circle().fill(accent).frame(width: measures.dot, height: measures.dot)
            }
        }
    }
}

/// The name above the tile under the pointer, on one line, cut in the middle when it is long.
struct DockName: View {
    static let height: CGFloat = 24, gap: CGFloat = 12, widest: CGFloat = 220
    var theme: Theme
    var name: String

    var body: some View {
        let (size, weight): (CGFloat, Font.Weight) = switch theme.kit {
        case .liquid: (12.5, .heavy)
        case .standard: (12, .medium)
        }
        Text(name).font(theme.font(size, weight)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color(theme.text))
            .padding(.horizontal, 12)
            .frame(height: Self.height)
            .background(Island(theme: theme, glass: true))
            .frame(maxWidth: Self.widest)
    }
}
