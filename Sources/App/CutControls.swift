// The controls of the six cut styles (docs/THEMES.md): buttons, switches, sliders and choices. Liquid's parts choose these; what
// VoiceOver is told, the keyboard and the pointer are theirs.

import BarModel
import SwiftUI

/// What a button shows.
struct CutButtonFace: View {
    var title: String
    var symbol: String?
    var height: CGFloat
    var full: Bool
    var wide: Bool
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            // Where a soft button is only words, they say that it is one.
            let words = !full && (cut.meter == .cells || cut.meter == .rule), falls = cut.shadow
            // The one at a panel's foot has a colour where the style has several.
            let field = !full && wide && (cut.meter == .field || cut.meter == .bar) ? theme.fields[2] : nil
            HStack(spacing: 5) {
                if words, cut.meter == .cells { Text("[") }
                if let symbol { Image(systemName: symbol).font(.system(size: height * 0.38, weight: .semibold)) }
                Text(title).textCase(cut.meter == .cells ? .lowercase : nil).underline(words && cut.meter == .rule).italic(words && cut.meter == .rule)
                if words, cut.meter == .cells { Text("]") }
            }
            .font(theme.font(height * 0.2 + 6.5, full ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(Color(full ? theme.onLiquid : field?.ink ?? (words ? theme.link : theme.text)))
            .padding(.horizontal, words ? 0 : height * 0.36).padding(EdgeInsets(top: 0, leading: 0, bottom: falls, trailing: falls))
            .frame(maxWidth: wide ? .infinity : nil, alignment: words ? .leading : .center).frame(height: height)
            .background {
                if !words {
                    Ground(theme: theme, shape: theme.tablet, fill: full ? theme.liquid[0] : field?.fill ?? theme.soft, shadow: true)
                    if cut.meter == .scale { theme.tablet.strokeBorder(Color(theme.hair), lineWidth: 1) }
                }
            }
            .contentShape(Rectangle())
        }
    }
}

/// One of a few, side by side.
struct CutSegment: View {
    var name: String
    var chosen: Bool
    var size: CGFloat, height: CGFloat
    var wide: Bool
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            let ruled = cut.meter == .rule
            Text(name).font(theme.font(size, chosen ? .bold : .medium)).textCase(cut.meter == .cells ? .lowercase : nil).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Color(chosen ? ruled ? theme.text : theme.onLiquid : theme.quiet))
                .padding(.horizontal, wide ? 3 : cut.meter == .cells || ruled ? 7 : 12)
                .frame(maxWidth: wide ? .infinity : nil).frame(height: height)
                .background { if chosen { if ruled { Color(theme.text).frame(height: 2).frame(maxHeight: .infinity, alignment: .bottom).padding(.horizontal, 5) } else { Ground(theme: theme, shape: theme.tablet, fill: theme.liquid[0]) } } }
                .contentShape(Rectangle())
        }
    }
}

/// What they lie in.
struct CutRail: ViewModifier {
    var theme: Theme

    func body(content: Content) -> some View {
        switch theme.cut?.meter {
        case .cells, .rule, nil: content
        case .field: content.background(Color(theme.soft))
        case .scale, .dots, .bar: content.padding(2).background { Ground(theme: theme, shape: Tablet(radius: theme.cut?.control.map { $0 + 2 }), fill: theme.soft) }
        }
    }
}

/// On or off: words where the style has words for it, else a knob.
struct CutSwitchFace: View {
    var isOn: Bool
    var tint: RGBA?
    var small: Bool
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            let fill = tint ?? theme.liquid[0], high: CGFloat = small ? 20 : 24
            switch cut.meter {
            case .cells, .field, .rule:
                HStack(spacing: 0) {
                    word("on", isOn, fill, cut, high)
                    word("off", !isOn, theme.soft, cut, high)
                }
                .background { if cut.meter == .field { Color(theme.soft) } }
            case .scale, .dots, .bar:
                let square = cut.meter == .bar, knob = square ? high - 2 * cut.line : high - 6
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Ground(theme: theme, shape: theme.tablet, fill: isOn && cut.meter != .scale ? fill : theme.soft)
                    if cut.meter == .scale { theme.tablet.strokeBorder(Color(theme.hair), lineWidth: 1) }
                    if square {
                        Rectangle().fill(.white).frame(width: knob, height: knob)
                            .overlay(alignment: isOn ? .leading : .trailing) { Color(theme.outline).frame(width: cut.line) }.clipShape(theme.tablet.inset(by: cut.line)).padding(cut.line)
                    } else {
                        // A knob on its own ground has to show there.
                        theme.tablet.fill(Color(cut.meter == .scale ? isOn ? fill : theme.quiet : isOn ? RGBA.ink(on: [fill]) : theme.text)).frame(width: knob, height: knob).padding(3)
                    }
                }
                .frame(width: small ? 36 : 44, height: high)
            }
        }
    }

    private func word(_ text: String, _ lit: Bool, _ fill: RGBA, _ cut: Cut, _ high: CGFloat) -> some View {
        let ruled = cut.meter == .rule, ink: RGBA = !lit ? theme.quiet : ruled ? theme.text : .ink(on: [fill])
        return Text(text).font(theme.font(small ? 11 : 12.5, lit ? .bold : .medium)).lineLimit(1).fixedSize().foregroundStyle(Color(ink))
            .frame(minWidth: small ? 24 : 30).padding(.horizontal, 2).frame(height: high)
            .background { if lit { if ruled { Color(tint ?? theme.text).frame(height: 2).frame(maxHeight: .infinity, alignment: .bottom).padding(.horizontal, 4) } else { Color(fill) } } }
    }
}

/// From nothing to all, with what is pulled.
struct CutSliderFace: View {
    var value: Double
    var width: CGFloat, height: CGFloat
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            let level = min(max(value, 0), 1), x = (width - height) * level, middle = x + height / 2
            ZStack(alignment: .leading) {
                CutMeter(level: middle / width, theme: theme).frame(height: cut.meter == .field ? height : cut.meter == .scale ? 20 : cut.meter == .dots ? 7 : 12)
                switch cut.meter {
                case .cells, .field, .scale: EmptyView()
                case .dots: Circle().fill(Color(theme.liquid[0])).frame(width: 16, height: 16).offset(x: middle - 8)
                case .bar: Ground(theme: theme, shape: Tablet(radius: 7), fill: theme.text.contrast(with: theme.outline) > 3 ? theme.text : theme.panelFill, shadow: true).frame(width: height, height: height).offset(x: x)
                case .rule: Rectangle().fill(Color(theme.text)).frame(width: 3, height: 18).offset(x: middle - 1.5)
                }
            }
            .frame(width: width, height: height)
        }
    }
}
