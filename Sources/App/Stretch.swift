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
            ZStack {
                Frost()
                // The glass darkens the bar by a tenth, and white titles melted into it wash it out. Taking a
                // little off every colour and then raising what is left gives the bar's own back (016 C).
                Color(.sRGB, white: 0.06).blendMode(.difference)
                Color(.sRGB, white: 0.23).blendMode(.colorDodge)
            }
            .mask {
                HStack(spacing: 0) {
                    end(.leading)
                    Color.black
                    end(.trailing)
                }
            }
            // The backdrop has a hole here: under the glass, its colour would come out too light.
            if let fill = theme.barFill { Color(fill) }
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
