// The parts of the Timeline (docs/THEMES.md): the ruler with its marks and events, and the card beside it. Where each goes,
// the pointer and the time are the Timeline's own (`DayTimeline.swift`).

import BarModel
import SwiftUI

/// Sizes that go with how a theme draws the card.
struct CardMeasures {
    var padding: EdgeInsets
    /// From the ruler to the card, and how much of that is in the card's window.
    var away: CGFloat, reach: CGFloat
    /// How round the ruler's ends are.
    var ends: CGFloat
    var title: CGFloat, line: CGFloat
}

extension Theme {
    var card: CardMeasures {
        switch kit {
        case .standard: CardMeasures(padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12), away: 8, reach: 0, ends: 14, title: 13, line: 11)
        case .cut: CardMeasures(padding: EdgeInsets(top: 14, leading: 16, bottom: 14 + (cut?.shadow ?? 0), trailing: 16), away: 8, reach: 0, ends: corner(14), title: 14.5, line: 12)
        case .liquid:
            CardMeasures(padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16), away: Neck.length, reach: Neck.length + Neck.overlap, ends: DayRulerView.width / 2, title: 15, line: 12)
        }
    }
}

struct RulerBack: View {
    var theme: Theme
    /// Where the present moment is, from the top.
    var now: CGFloat
    /// Where the card hangs on it, while there is one.
    var holds: CGFloat?

    var body: some View {
        switch theme.kit {
        case .standard: Island(theme: theme, radius: 14, glass: true)
        case .cut: Island(theme: theme, radius: theme.cut?.control == nil ? 14 : theme.corner(14), glass: true)
        case .liquid: LiquidRuler(theme: theme, now: now, holds: holds)
        }
    }
}

struct RulerMarks: View {
    /// How far down each is, and which of three lengths it has.
    var places: [(y: CGFloat, long: Int)]
    /// On the screen's left edge.
    var leading: Bool
    var pointer: CGFloat?
    var height: CGFloat
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .liquid, .cut:
            let hours = marks(places.filter { $0.long == 2 }, [8, 8, 8]), parts = marks(places.filter { $0.long < 2 }, [4, 4, 4])
            ZStack {
                parts.stroke(Color(theme.text).opacity(0.4), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                hours.stroke(Color(theme.text).opacity(0.7), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
            .legible(theme)
        case .standard:
            let shape = marks(places)
            shape.stroke(Color(theme.isClear ? theme.text : theme.secondaryText).opacity(0.75), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                .overlay(shape.stroke(Neon.sweep(theme), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).mask(alignment: .top) {
                    // The theme's light goes along with the pointer.
                    RadialGradient(colors: [.black, .clear], center: .center, startRadius: 0, endRadius: 44)
                        .frame(width: 88, height: 88).offset(y: (pointer ?? 0) - 44).opacity(pointer == nil ? 0 : 1)
                })
                .legible(theme)
        }
    }

    private func marks(_ places: [(y: CGFloat, long: Int)], _ lengths: [CGFloat] = [2.5, 4.5, 7]) -> Marks {
        Marks(places: places, lengths: lengths, leading: leading, pointer: pointer ?? height / 2, strength: pointer == nil ? 0 : 1)
    }
}

/// The ruler's marks, longer near the pointer. One shape, so that it moves as one.
private struct Marks: Shape {
    var places: [(y: CGFloat, long: Int)]
    var lengths: [CGFloat]
    var leading: Bool
    var pointer: CGFloat
    var strength: CGFloat

    var animatableData: CGFloat {
        get { strength }
        set { strength = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for place in places {
                let length = lengths[place.long] + (13 - lengths.max()!) * DayRuler.swell(place.y - pointer) * strength
                path.move(to: CGPoint(x: leading ? rect.maxX : rect.minX, y: place.y))
                path.addLine(to: CGPoint(x: leading ? rect.maxX - length : rect.minX + length, y: place.y))
            }
        }
    }
}

/// An hour's number beside its mark.
struct RulerHour: View {
    var name: String
    var over: Bool
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .liquid, .cut:
            Text(name).font(theme.font(11, .bold, digits: true)).foregroundStyle(Color(over && !theme.isClear ? theme.secondaryText : theme.text)).opacity(over && theme.isClear ? 0.7 : 1)
                .fixedSize().legible(theme)
        case .standard:
            Text(name).font(theme.font(10, .medium, rounded: true, digits: true))
                .foregroundStyle(Color(theme.isClear ? theme.text : theme.secondaryText)).opacity(over ? (theme.isClear ? 0.7 : 0.55) : 1)
                .legible(theme)
        }
    }
}

/// As long as the event is, in its calendar's colour.
struct RulerEvent: View {
    var color: RGBA
    var on: Bool
    var over: Bool
    var pointed: Bool
    /// No other event is beside it, so there is room to grow.
    var alone: Bool
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: LiquidEvent(color: color, on: on, over: over, pointed: pointed, alone: alone, theme: theme)
        case .standard:
            Capsule().fill(Color(color))
                .scaleEffect(x: pointed && alone ? 1.25 : 1)
                .shadow(color: Color(color).opacity(on || pointed ? 0.95 : 0), radius: 5)
                .opacity(over && !pointed ? 0.35 : 1)
        }
    }
}

/// The present moment, across the ruler.
struct RulerNow: View {
    var leading: Bool
    var theme: Theme

    var body: some View {
        switch theme.kit {
        // The liquid's surface shows it already.
        case .liquid: EmptyView()
        case .cut:
            ZStack(alignment: leading ? .trailing : .leading) {
                Color(theme.liquid[0]).frame(height: 3)
                theme.disc.fill(Color(theme.liquid[0])).frame(width: 9, height: 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .standard:
            ZStack(alignment: leading ? .trailing : .leading) {
                Capsule().fill(Neon.sweep(theme)).frame(height: 2)
                Circle().fill(Color(theme.text)).frame(width: 7, height: 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .shadow(color: Color(theme.glow[1]).opacity(0.9), radius: 4)
        }
    }
}

/// An event's colour, beside its title on the card.
struct CardMark: View {
    var color: RGBA
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: Capsule().fill(Color(color)).frame(width: 3)
        case .liquid, .cut: Bead(color: color, theme: theme).frame(width: 10, height: 14).padding(.top, 2)
        }
    }
}

/// Behind the events the pointer is on.
struct CardBack: View {
    var theme: Theme
    /// The ruler is on its left.
    var leading: Bool
    /// How it hangs on the ruler.
    var neck: Neck

    var body: some View {
        switch theme.kit {
        case .cut: CutBack(theme: theme)
        case .liquid: LiquidCard(theme: theme, leading: leading, neck: neck)
        case .standard:
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            ZStack {
                shape.fill(Color(theme.panelFill))
                shape.strokeBorder(Neon.sweep(theme), lineWidth: 4).blur(radius: 6).opacity(0.6)
                shape.strokeBorder(Neon.sweep(theme), lineWidth: 1.2)
            }
            .clipShape(shape)
        }
    }
}
