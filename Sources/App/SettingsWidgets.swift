// The parts of the Widgets and General pages (docs/THEMES.md).

import BarModel
import SwiftUI

/// One widget: what it is, and how it shows. A kit may draw what is chosen beside it.
struct SettingsWidget<Lines: View>: View {
    var title: String
    var note: String
    var picture: WidgetPicture.Widget
    var theme: Theme
    /// For one that is only on or off, with the words that say so.
    var toggle: (label: String, isOn: Binding<Bool>)?
    var lines: Lines

    init(title: String, note: String, picture: WidgetPicture.Widget, theme: Theme, toggle: (label: String, isOn: Binding<Bool>)? = nil, @ViewBuilder lines: () -> Lines = { EmptyView() }) {
        (self.title, self.note, self.picture, self.theme, self.toggle, self.lines) = (title, note, picture, theme, toggle, lines())
    }

    var body: some View {
        switch theme.kit {
        case .standard:
            SettingsGroup(title: title, note: note, theme: theme) {
                if let toggle { SettingsSwitch(label: toggle.label, isOn: toggle.isOn, theme: theme) }
                lines
            }
        case .liquid:
            HStack(spacing: 16) {
                WidgetPicture(widget: picture, theme: theme)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 10) {
                        SettingsTitle(text: title, theme: theme)
                        Spacer(minLength: 6)
                        if let toggle { Toggle(toggle.label, isOn: toggle.isOn).toggleStyle(LiquidSwitch(theme: theme)).accessibilityRepresentation { Toggle(toggle.label, isOn: toggle.isOn).toggleStyle(.switch) } }
                    }
                    SettingsNote(text: note, theme: theme)
                    lines
                }
            }
            .padding(EdgeInsets(top: 13, leading: 13, bottom: 13, trailing: 16))
            .background(SettingsCard(theme: theme))
        }
    }
}

/// A widget as it is chosen, on a small desktop. Without it, only the desktop.
struct WidgetPicture: View {
    enum Widget: Equatable {
        case music(MusicLook), workspaces(WorkspacesPlace), timeline(TimelineEdge), visualizer(VisualizerLook)

        var isOff: Bool { [.music(.off), .workspaces(.off), .timeline(.off), .visualizer(.off)].contains(self) }
    }

    static let size = CGSize(width: 104, height: 72)

    var widget: Widget
    var theme: Theme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(RGBA(0x5F7CA6))
            switch widget {
            case .music(.card): card.offset(x: 12, y: 21)
            case .music(.pill): pill
            case .workspaces(.bar): desktops
            case .music(.dock): atDock(x: 8) { piece(30) { HStack(spacing: 3) { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(pour).frame(width: 9, height: 9); line(13, 2.4) } } }
            case .workspaces(.dock): atDock(x: 34) { piece(26) { HStack(spacing: 2) { app(0x3E7BFA).frame(width: 7, height: 7).background(RoundedRectangle(cornerRadius: 3).strokeBorder(pour, lineWidth: 1).frame(width: 10, height: 10)); app(0x8A56D6).frame(width: 7, height: 7).opacity(0.75) } } }
            case .timeline(.dock): timelineAtDock
            case .timeline(.left): day
            // The same on the other side, though its lines still start at the left.
            case .timeline(.right): day.scaleEffect(x: -1)
            case .visualizer(.aurora): aurora
            case .visualizer(.curtain): curtain
            case .visualizer(.tide): tide
            case .music(.off), .workspaces(.off), .timeline(.off), .visualizer(.off): EmptyView()
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(widget.isOff ? 0.4 : 1)
        .accessibilityHidden(true)
    }

    private var pour: LinearGradient { LinearGradient(colors: theme.liquid.map { Color($0) }, startPoint: .leading, endPoint: .trailing) }
    private func line(_ width: CGFloat, _ height: CGFloat = 3) -> some View { Capsule().fill(Color(theme.text)).frame(width: width, height: height) }

    private var card: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(pour).frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 6) {
                line(30)
                ZStack(alignment: .leading) {
                    line(38, 4).opacity(0.25)
                    Capsule().fill(Color(theme.liquid[0])).frame(width: 17, height: 4)
                }
            }
        }
        .padding(.horizontal, 5).frame(width: 80, height: 30, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(theme.panelFill)))
    }

    /// Something that hangs from the top, as on the bar.
    private func hanging(_ width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        let scale = 1.4
        return ZStack {
            Island(theme: theme, fill: theme.panelFill, sides: Sides(left: .flare, right: .flare)).frame(width: width / scale, height: 15).scaleEffect(scale)
            content()
        }
        .frame(width: width, height: 15 * scale).position(x: Self.size.width / 2, y: 15 * scale / 2)
    }

    private var pill: some View {
        hanging(58) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(pour).frame(width: 11, height: 11)
                line(27)
            }
        }
    }

    /// Two apps on the one that is in front, with its light, one on the next, and one that is empty.
    private var desktops: some View {
        hanging(80) {
            HStack(spacing: 9) {
                HStack(spacing: 3) { app(0x3E7BFA); app(0xE0662F) }
                    .padding(.horizontal, 3).frame(height: 15)
                    .background {
                        let light = RoundedRectangle(cornerRadius: 5, style: .continuous)
                        light.fill(pour).opacity(0.3)
                        light.strokeBorder(pour, lineWidth: 1.2)
                    }
                app(0x8A56D6).opacity(0.75)
                Circle().fill(Color(theme.quiet)).frame(width: 4, height: 4)
            }
        }
    }

    /// The dock at the bottom, `x` from the left, and a capsule of a widget beside it: on its right when `x` is small.
    private func atDock(x: CGFloat, lift: CGFloat = 0, @ViewBuilder beside: () -> some View) -> some View {
        let y = Self.size.height - 7 - 16 - lift
        return ZStack(alignment: .topLeading) {
            Color.clear
            dock.offset(x: x, y: y)
            beside().offset(x: x < 20 ? x + 54 : x - 30, y: y)
        }
    }

    private var dock: some View {
        HStack(spacing: 3) { ForEach([0x3E7BFA, 0xE0662F, 0x8A56D6, 0x37A85B] as [UInt32], id: \.self) { app($0).frame(width: 8, height: 8) } }
            .frame(width: 50, height: 16)
            .background(Capsule().fill(Color(theme.panelFill)))
    }

    private func piece(_ width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: width, height: 16).background(Capsule().fill(Color(theme.panelFill)))
    }

    /// The dock lifted over a tube with what is left of the day as liquid.
    private var timelineAtDock: some View {
        ZStack(alignment: .topLeading) {
            atDock(x: 27, lift: 10) { EmptyView() }
            Capsule().fill(Color(theme.panelFill))
                .overlay(alignment: .trailing) { Capsule().fill(pour).opacity(0.85).frame(width: 34) }
                .clipShape(Capsule())
                .frame(width: 64, height: 7).offset(x: 20, y: Self.size.height - 5 - 7)
        }
    }

    private func app(_ colour: UInt32) -> some View { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(RGBA(colour))).frame(width: 10, height: 10) }

    /// What is left of the day as liquid, with the event that is next.
    private var day: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            let tube = Capsule().fill(Color(theme.panelFill))
            tube.overlay { LinearGradient(colors: theme.liquid.map { Color($0) }, startPoint: .top, endPoint: .bottom).opacity(0.85).mask { Level(level: 0.64, climb: 1.4).fill() } }
                .clipShape(Capsule())
                .frame(width: 17, height: 58).offset(x: 10, y: 7)
            Path { path in
                path.move(to: CGPoint(x: 26, y: 40))
                path.addQuadCurve(to: CGPoint(x: 38, y: 45), control: CGPoint(x: 29, y: 45))
                path.addLine(to: CGPoint(x: 38, y: 49))
                path.addQuadCurve(to: CGPoint(x: 26, y: 54), control: CGPoint(x: 29, y: 49))
                path.closeSubpath()
            }
            .fill(Color(theme.panelFill))
            VStack(alignment: .leading, spacing: 4) { line(26, 2.6); line(16, 2.6) }
                .scaleEffect(x: widget == .timeline(.right) ? -1 : 1)
                .frame(width: 54, height: 22)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(theme.panelFill)))
                .offset(x: 36, y: 36)
        }
    }

    private var aurora: some View {
        ZStack {
            ForEach(Array([CGPoint(x: 18, y: 18), CGPoint(x: 54, y: 52), CGPoint(x: 90, y: 16)].enumerated()), id: \.offset) { index, place in
                EllipticalGradient(colors: [Color(theme.liquid[min(index, theme.liquid.count - 1)]), .clear]).frame(width: 100, height: 84).position(place)
            }
        }
    }

    /// Light that hangs from the top in folds.
    private var curtain: some View {
        pour.mask {
            HStack(alignment: .top, spacing: 0) {
                ForEach(0 ..< 52, id: \.self) { fold in
                    let long = 44 + 14 * sin(Double(fold) * 0.55) * cos(Double(fold) * 0.13)
                    LinearGradient(colors: [.black, .black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(width: 2, height: long)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// The far water and the near, each with its pale line.
    private var tide: some View {
        ZStack {
            ForEach([(40.0, 1.6, 0.3), (48, 2.7, 0.5)], id: \.0) { top, waves, strength in
                let surface = Path { path in
                    for x in stride(from: -2.0, through: Self.size.width + 2, by: 2) {
                        let place = CGPoint(x: x, y: top + 4 * sin(x / Self.size.width * waves * 2 * .pi + top))
                        if x < 0 { path.move(to: place) } else { path.addLine(to: place) }
                    }
                }
                pour.opacity(strength).mask {
                    Path { path in
                        path.addPath(surface)
                        path.addLine(to: CGPoint(x: Self.size.width + 2, y: Self.size.height))
                        path.addLine(to: CGPoint(x: -2, y: Self.size.height))
                        path.closeSubpath()
                    }
                }
                surface.stroke(.white.opacity(0.6), lineWidth: 1)
            }
        }
    }
}

// MARK: General

/// The app's name in what it is named after. It stands still: there is nothing to tell.
struct SettingsTank: View {
    var version: Version?
    var theme: Theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        ZStack(alignment: .bottom) {
            shape.fill(theme.vessel)
            Rectangle().fill(theme.pour).mask { Level(level: 0.58, climb: 10).fill() }
            VStack(spacing: 0) {
                Text("Meniscus").font(theme.font(34, .heavy)).tracking(-0.5)
                if let version { Text(verbatim: "\(version)").font(theme.font(14, .bold, digits: true)) }
            }
            .foregroundStyle(Color(theme.onLiquid)).padding(.bottom, version == nil ? 28 : 18)
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(theme.rim, lineWidth: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: version.map { "This is Meniscus \($0)" } ?? "Meniscus"))
        .accessibilityAddTraits(.isStaticText)
    }
}

/// What is new in a release. They are Markdown: bold and links are drawn, and a list keeps its lines.
struct SettingsNews: View {
    var notes: String
    var theme: Theme

    var body: some View {
        Group {
            switch theme.kit {
            case .standard: Text(Self.plain(notes)).font(.callout)
            case .liquid: Text(coloured).font(theme.font(13.5, .regular)).lineSpacing(4).tint(Color(theme.link)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
    }

    private static func plain(_ notes: String) -> AttributedString {
        let lines = notes.replacing("\r\n", with: "\n").replacing(#/(?m)^[-*] /#, with: "• ").replacing(#/(?m)^\#+ /#, with: "")
        return (try? AttributedString(markdown: lines, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(lines)
    }

    /// Each point of a list in the next of the liquid's colours, as a mark that can be seen on the card. Strong words need a font of
    /// their own, as a weight that is set for all of them wins over Markdown's.
    private var coloured: AttributedString {
        var text = Self.plain(notes), count = 0
        let marks = theme.marks
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { text[run.range].font = theme.font(14.5, .bold) }
        var from = text.startIndex
        while let point = text[from...].range(of: "• ") {
            text[point].foregroundColor = Color(marks[count % marks.count])
            (from, count) = (point.upperBound, count + 1)
        }
        return text
    }
}
