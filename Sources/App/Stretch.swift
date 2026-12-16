// What a cover shows where there is nothing on it: the bar itself. On a bar of one colour that is
// the colour. Where the real bar shows, it is macOS's clear glass, two sheets of it, which takes on
// the bar's own colour and melts the titles and icons under it into a faint haze (research 016).
// The window server draws it live: nothing is captured, so the recording dot stays off.

import AppKit
import BarModel
import SwiftUI

struct Stretch: View {
    var theme: Theme
    /// The ends that meet bare bar, which fade instead of stopping at an edge.
    var fades: Edge.Set = []

    /// Within the room every title and icon keeps around itself, so nothing shows through it.
    private static let fade: CGFloat = 8

    var body: some View {
        if theme.opaqueBar, let fill = theme.barFill {
            Color(fill)
        } else {
            clearing.mask {
                HStack(spacing: 0) {
                    end(.leading)
                    Color.black
                    end(.trailing)
                }
            }
            // No title reaches the bar's first row, and on some displays the wallpaper has a dark line there, which
            // the glass would smear downwards.
            .padding(.top, 1)
            // The backdrop has a hole here: under the glass, its colour would come out too light.
            if let fill = theme.barFill { Color(fill) }
        }
    }

    /// Two sheets of glass treat every colour alike: they squeeze its brightness and lift it, and nearly keep how
    /// strong it is. So it can be taken back, on any wallpaper (research 020).
    private static let lift = 42.0 / 255, slope = 0.518, strength = 0.91
    /// How much of what comes through is the white of the titles or icons under it. A row of them leaves about this
    /// much, and the blur spreads it evenly.
    private static let haze = 0.07, smoothing: CGFloat = 16

    @ViewBuilder private var clearing: some View {
        if #available(macOS 26.0, *) {
            // The colour is made as weak as the brightness, then both are raised. Contrast turns around the middle.
            let gain = 1 / (Self.slope * (1 - Self.haze)), middle = (0.5 + Self.haze / (1 - Self.haze)) / gain
            Frost().blur(radius: Self.smoothing, opaque: true)
                .saturation(Self.slope / Self.strength).brightness(0.5 - Self.lift - middle).contrast(gain)
        } else {
            Frost()
        }
    }

    @ViewBuilder private func end(_ edge: Edge) -> some View {
        if fades.contains(Edge.Set(edge)) {
            LinearGradient(colors: edge == .leading ? [.clear, .black] : [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.fade)
        }
    }
}

private struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = FrostView()
        view.wantsLayer = true
        // The light kind brightens the bar; the dark one hardly changes it.
        view.appearance = NSAppearance(named: .darkAqua)
        for _ in 0 ..< 2 {
            let sheet: NSView
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView()
                glass.style = .clear
                glass.cornerRadius = 0
                sheet = glass
            } else {
                let blur = NSVisualEffectView()
                blur.material = .fullScreenUI
                blur.blendingMode = .behindWindow
                blur.state = .active
                sheet = blur
            }
            sheet.autoresizingMask = [.width, .height]
            view.addSubview(sheet)
        }
        return view
    }

    func updateNSView(_: NSView, context: Context) {}
}

private final class FrostView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
