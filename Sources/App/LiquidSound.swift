// The equalizer in Liquid (docs/THEMES.md): one surface in a tank, with a float on it for each band. Where the surface is, and
// what a pull means, is worked out in `Equalizer`.

import BarModel
import SwiftUI

struct LiquidEqualizer: View {
    var gains: [Double]
    var on: Bool
    /// It has the room of a remark too. What it is in doesn't tell: the window cuts that off at its foot.
    var tall: Bool
    var theme: Theme
    var set: (Int, Double) -> Void
    /// The band that is pulled, with how high the tank was then: pulling may bring up a remark, and the float stays under the pointer.
    @GestureState private var pull: (band: Int, tall: Bool)?
    /// The band the pointer is over.
    @State private var over: Int?

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { proxy in
                tank.overlay { if let band = pull?.band ?? over { figure(band, in: proxy.size) } }
                    .contentShape(Rectangle())
                    // A pull stays with the band it began on.
                    .gesture(DragGesture(minimumDistance: 2)
                        .updating($pull) { drag, pull, _ in pull = (Equalizer.band(at: drag.startLocation.x, in: proxy.size), pull?.tall ?? tall) }
                        .onChanged { set(Equalizer.band(at: $0.startLocation.x, in: proxy.size), Equalizer.gain(at: $0.location.y, in: proxy.size)) })
                    .onTapGesture(count: 2, coordinateSpace: .local) { set(Equalizer.band(at: $0.x, in: proxy.size), 0) }
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point): over = Equalizer.band(at: point.x, in: proxy.size)
                        case .ended: over = nil
                        }
                    }
            }
            .frame(height: (pull?.tall ?? tall ? 194 : 150) - (theme.cut?.face == .compressed ? 8 : 0))
            HStack(spacing: 0) {
                ForEach(gains.indices, id: \.self) { band in
                    Text(EqualizerBands.name(band)).font(theme.font(11.5, .semibold)).lineLimit(1).frame(maxWidth: .infinity)
                        .foregroundStyle(Color(band == pull?.band ?? over ? theme.text : theme.quiet))
                }
            }
        }
    }

    private var tank: some View {
        let glass = theme.block(26), level = Array(repeating: 0.0, count: gains.count)
        return ZStack {
            glass.fill(theme.vessel)
            if let cut = theme.cut, cut.meter != .scale, cut.meter != .rule { Columns(gains: Gains(on ? gains : level), theme: theme).opacity(on ? 1 : 0.4) } else {
                theme.pour.opacity(on ? 1 : 0.4).mask(Curve(gains: Gains(on ? gains : level)))
            }
            Ways().stroke(Color(theme.text).opacity(0.12), lineWidth: 1.5)
            Middle().stroke(Color(theme.text).opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
            glass.strokeBorder(theme.rim, lineWidth: 1)
            Floats(gains: Gains(gains), shape: theme.disc).fill(.white).shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5).opacity(on ? 1 : 0.5)
        }
        .clipShape(glass)
        // From one preset to the next. What is pulled stays under the pointer.
        .animation(pull == nil ? Motion.spring : nil, value: gains)
        .animation(Motion.spring, value: on)
    }

    /// How far it is up or down, by its float.
    private func figure(_ band: Int, in size: CGSize) -> some View {
        let gain = gains[band], float = Equalizer.float(band, gain: gain, in: size), width: CGFloat = 38
        return Text(gain == 0 ? "0" : String(format: "%+g", gain)).font(theme.font(11, .bold, digits: true)).foregroundStyle(Color(theme.text))
            .frame(width: width, height: 18).background(theme.tablet.fill(Color(theme.panelFill)))
            .position(x: min(max(float.x, width / 2 + 4), size.width - width / 2 - 4), y: float.y + (float.y > 36 ? -21 : 21))
            .allowsHitTesting(false)
    }
}

/// One for each band, which can be on their way.
private struct Gains: VectorArithmetic {
    var each: [Double]

    init(_ each: [Double]) { self.each = each }

    static var zero: Gains { Gains(Equalizer.bands.map { _ in 0 }) }
    static func + (one: Gains, other: Gains) -> Gains { Gains(zip(one.each, other.each).map { $0 + $1 }) }
    static func - (one: Gains, other: Gains) -> Gains { Gains(zip(one.each, other.each).map { $0 - $1 }) }
    mutating func scale(by factor: Double) { each = each.map { $0 * factor } }
    var magnitudeSquared: Double { each.reduce(0) { $0 + $1 * $1 } }
}

private struct Curve: Shape {
    var gains: Gains
    var animatableData: Gains { get { gains } set { gains = newValue } }

    func path(in rect: CGRect) -> Path {
        Path(Equalizer(gains: gains.each).surface(in: rect.size)).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// One of the style's meters for each band, from the foot up to its float.
private struct Columns: View, Animatable {
    var gains: Gains
    var theme: Theme
    var animatableData: Gains { get { gains } set { gains = newValue } }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, touch = theme.cut?.meter == .field, width = touch ? size.width / CGFloat(max(gains.each.count, 1)) : theme.cut?.meter == .dots ? 8 : 18
            ForEach(gains.each.indices, id: \.self) { band in
                let float = Equalizer.float(band, gain: gains.each[band], in: size), level: Double = 1 - Double(float.y / size.height)
                CutMeter(level: level, theme: theme, upright: true).frame(width: width, height: size.height).position(x: float.x, y: size.height / 2)
            }
        }
    }
}

private struct Floats: Shape {
    var gains: Gains
    var shape: Tablet
    var animatableData: Gains { get { gains } set { gains = newValue } }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for (band, gain) in gains.each.enumerated() {
                let middle = Equalizer.float(band, gain: gain, in: rect.size)
                path.addPath(shape.path(in: CGRect(x: rect.minX + middle.x - 7, y: rect.minY + middle.y - 7, width: 14, height: 14)))
            }
        }
    }
}

/// The line each float goes up and down on.
private struct Ways: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for band in Equalizer.bands.indices {
                let x = rect.minX + Equalizer.float(band, gain: 0, in: rect.size).x
                path.move(to: CGPoint(x: x, y: rect.minY + 11))
                path.addLine(to: CGPoint(x: x, y: rect.maxY - 11))
            }
        }
    }
}

/// Where nothing is changed.
private struct Middle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + 14, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - 14, y: rect.midY))
        }
    }
}
