// What the six cut styles are drawn with (docs/THEMES.md): their shapes and grounds, what they measure with, and the panel's back
// with its heading. Which style has what is said in `Cut`.

import BarModel
import SwiftUI

// MARK: Shapes

/// Round at its ends, or with the style's own corners. In Liquid and Classic it is a capsule.
struct Tablet: InsettableShape {
    /// Nil for as round as it gets.
    var radius: CGFloat?
    /// As a circle, where it is as wide as high.
    var isDisc = false
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        guard let radius else { return isDisc ? Circle().path(in: rect) : Capsule().path(in: rect) }
        return RoundedRectangle(cornerRadius: max(min(radius, rect.height / 2) - inset, 0), style: .continuous).path(in: rect)
    }

    func inset(by amount: CGFloat) -> Tablet {
        var shape = self
        shape.inset += amount
        return shape
    }
}

extension Theme {
    var tablet: Tablet { Tablet(radius: cut.flatMap(\.control)) }
    var disc: Tablet { Tablet(radius: cut.flatMap(\.control), isDisc: true) }
    /// A corner that Liquid draws as round as `radius`.
    func corner(_ radius: CGFloat) -> CGFloat { cut.map { min(radius, $0.card) } ?? radius }
    func block(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: corner(radius), style: .continuous) }

    /// The room beside what lies in a row: none where rows have no ground.
    func beside(_ room: CGFloat) -> CGFloat { cut?.hasCards == false ? 0 : room }

    /// What a soft button or the empty part of something is filled with, solid.
    var soft: RGBA { panelFill.mixed(with: text, 0.13) }
}

/// A shape with the style's line round it, and its shadow. The shadow falls within the frame, as a window ends there.
struct Ground: View {
    var theme: Theme
    var shape: Tablet
    var fill: RGBA
    var shadow = false

    var body: some View {
        let line = theme.cut?.line ?? 0, falls = shadow ? theme.cut?.shadow ?? 0 : 0
        ZStack {
            if falls > 0 { Cast(shape: shape, by: falls).fill(Color(theme.outline)) }
            ZStack {
                shape.fill(Color(fill))
                if line > 0 { shape.strokeBorder(Color(theme.outline), lineWidth: line) }
            }
            .padding(EdgeInsets(top: 0, leading: 0, bottom: falls, trailing: falls))
        }
    }
}

/// What shows of a shape's shadow: none under the shape, which can be see-through.
struct Cast: Shape {
    var shape: Tablet
    var by: CGFloat

    func path(in rect: CGRect) -> Path {
        let front = CGRect(x: rect.minX, y: rect.minY, width: rect.width - by, height: rect.height - by)
        return shape.path(in: front.offsetBy(dx: by, dy: by)).subtracting(shape.path(in: front))
    }
}

/// What a row, or what belongs together on a panel, lies on.
struct CardGround: View {
    var theme: Theme
    var radius: CGFloat

    var body: some View {
        if let cut = theme.cut {
            switch cut.meter {
            case .cells: EmptyView()
            case .scale, .rule: Color(theme.hair).frame(height: 1).frame(maxHeight: .infinity, alignment: .top)
            case .dots, .field, .bar: Ground(theme: theme, shape: Tablet(radius: cut.card), fill: theme.panelFill.mixed(with: theme.text, 0.1))
            }
        } else {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(theme.tray)
        }
    }
}

/// A small mark in a colour of its own, as a calendar's. In Liquid it is a drop.
struct Bead: View {
    var color: RGBA
    var theme: Theme

    var body: some View {
        switch theme.cut?.meter {
        case nil: Drop().fill(Color(color))
        case .dots: Circle().fill(Color(color)).aspectRatio(1, contentMode: .fit)
        case .cells, .field: Rectangle().fill(Color(color)).aspectRatio(1, contentMode: .fit)
        case .bar: Circle().fill(Color(color)).overlay(Circle().strokeBorder(Color(theme.outline), lineWidth: 1.5)).aspectRatio(1, contentMode: .fit)
        case .scale, .rule: Rectangle().fill(Color(color)).frame(width: 3)
        }
    }
}

// MARK: Words

/// Small words that name something, as each style sets them.
private struct Named: ViewModifier {
    var cut: Cut?

    func body(content: Content) -> some View {
        switch cut?.heading {
        case .inLine: content.textCase(.lowercase)
        case .engraved: content.textCase(.uppercase).tracking(0.5)
        case .ruled: content.italic()
        case .band, .tab, nil: content
        }
    }
}

extension Theme {
    /// For what stands beside a panel's heading, which has a ground of its own in one style.
    func beside(heading name: String) -> Theme { cut?.heading == .band ? onField(Self.field(of: name)) : self }
}

extension View {
    /// A folder's name, on a tab at the panel's edge where the style has those.
    @ViewBuilder func folderTab(_ theme: Theme) -> some View {
        if theme.cut?.heading == .tab {
            padding(.horizontal, 12).frame(height: 28).padding(EdgeInsets(top: 0, leading: 0, bottom: 2, trailing: 2))
                .background(Ground(theme: theme, shape: Tablet(radius: 9), fill: theme.fields[0].fill, shadow: true)).heads()
        } else { self }
    }

    func named(_ theme: Theme) -> some View { modifier(Named(cut: theme.cut)) }
    /// For a heading that is larger than those: only its case.
    func titled(_ theme: Theme) -> some View { textCase(theme.cut?.heading == .inLine ? .lowercase : nil) }

    /// The app in front, or the time, on the bar: on a field where the style has them, or on a tab.
    @ViewBuilder func barField(_ index: Int, _ theme: Theme) -> some View {
        switch theme.cut?.meter {
        case .field: foregroundStyle(Color(theme.fields[index].ink)).frame(maxHeight: .infinity).background(Color(theme.fields[index].fill))
        case .bar:
            foregroundStyle(Color(theme.fields[index].ink)).frame(maxHeight: 17)
                .background { Tablet(radius: 5).fill(Color(theme.fields[index].fill)) }
        default: self
        }
    }
}

extension View {
    /// Pressed, pointed at or open, where the label has a ground of its own that would cover a tint behind it.
    func tinted(_ strength: Double, _ theme: Theme) -> some View {
        overlay { if theme.cut?.meter == .field { Color(theme.text).opacity(strength).allowsHitTesting(false) } }
    }
}

/// A figure that stands out: of dots where the style has them.
struct Figure: View {
    /// `size`, or as large as a figure of dots can be in `width`.
    static func size(_ text: String, _ size: CGFloat, in width: CGFloat, _ theme: Theme) -> CGFloat {
        let parts = DotFigures.split(text)
        guard theme.cut?.meter == .dots, let drawn = DotFigures.dots(parts.figures), drawn.width > 0 else { return size }
        let room = width - (parts.rest.isEmpty ? 0 : theme.width(of: parts.rest, 10) + 4)
        return min(size, max(room, width / 2) / (CGFloat(drawn.width) * step) / (theme.textLook.size(100) / 100))
    }

    /// From one dot to the next, for each point of its size.
    private static let step: CGFloat = 0.118

    var text: String
    var size: CGFloat
    var weight = Font.Weight.bold
    /// With the dots that aren't lit, faint.
    var unlit = false
    var theme: Theme

    var body: some View {
        let parts = DotFigures.split(text)
        if theme.cut?.meter == .dots, let drawn = DotFigures.dots(parts.figures) {
            let step = theme.textLook.size(size) * Self.step
            Canvas { context, _ in
                func dot(_ x: Int, _ y: Int, _ color: Color) {
                    // Too small to be round, they would only be faint.
                    if step < 1.9 { return context.fill(Path(CGRect(x: CGFloat(x) * step, y: CGFloat(y) * step, width: step, height: step)), with: .color(color)) }
                    context.fill(Path(ellipseIn: CGRect(x: (CGFloat(x) + 0.06) * step, y: (CGFloat(y) + 0.06) * step, width: step * 0.88, height: step * 0.88)), with: .color(color))
                }
                if unlit { for x in drawn.columns { for y in 0 ..< 7 { dot(x, y, Color(theme.text).opacity(0.13)) } } }
                for place in drawn.lit { dot(place.x, place.y, Color(theme.text)) }
            }
            .frame(width: CGFloat(drawn.width) * step, height: 7 * step)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }.alignmentGuide(.lastTextBaseline) { $0[.bottom] }
            .padding(.trailing, parts.rest.isEmpty ? 0 : theme.width(of: parts.rest, max(size * 0.55, 10)) + 4)
            .overlay(alignment: .bottomTrailing) {
                if !parts.rest.isEmpty { Text(parts.rest).font(theme.font(max(size * 0.55, 10), .semibold)).lineLimit(1).fixedSize().alignmentGuide(.bottom) { $0[.firstTextBaseline] } }
            }
            .accessibilityElement().accessibilityLabel(text)
        } else {
            Text(text).font(theme.font(size, theme.cut?.meter == .rule && size > 24 ? .light : weight, digits: true)).tracking(theme.cut != nil && theme.cut?.face != .mono && size > 24 ? -size * 0.02 : 0)
        }
    }
}

// MARK: How much there is

/// How much of something there is, 0 to 1, from left to right.
struct CutMeter: View {
    var level: Double
    var theme: Theme
    /// Nil for the style's own.
    var colour: RGBA?
    /// From the foot up.
    var upright = false

    var body: some View {
        if let cut = theme.cut {
            Canvas { context, size in
                var context = context, size = size
                if upright {
                    context.translateBy(x: 0, y: size.height)
                    context.rotate(by: .degrees(-90))
                    size = CGSize(width: size.height, height: size.width)
                }
                draw(cut, in: context, size)
            }
            .accessibilityHidden(true)
        }
    }

    private func draw(_ cut: Cut, in context: GraphicsContext, _ size: CGSize) {
        let level = min(max(level, 0), 1), width = size.width, height = size.height, end = width * level
        guard width > 0, height > 0 else { return }
        let lit = GraphicsContext.Shading.color(Color(colour ?? theme.liquid[0])), dim = GraphicsContext.Shading.color(Color(theme.text).opacity(0.16))
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path { Path(CGRect(x: x, y: y, width: width, height: height)) }
        /// So many in a row; one at least, where there is some.
        func full(_ count: Int) -> Int { level > 0 ? max(Int((level * Double(count)).rounded()), 1) : 0 }
        switch cut.meter {
        case .cells:
            let gap: CGFloat = height > 9 ? 2 : 1, count = max(Int((width + gap) / (min(max(height * 0.6, 3), 8) + gap)), 1), each = (width + gap) / CGFloat(count) - gap
            for index in 0 ..< count { context.fill(box(CGFloat(index) * (each + gap), 0, each, height), with: index < full(count) ? lit : dim) }
        case .dots:
            let across = min(height, 9), count = max(Int(width / (across * 1.45)), 1), step = count > 1 ? (width - across) / CGFloat(count - 1) : 0
            for index in 0 ..< count { context.fill(Path(ellipseIn: CGRect(x: CGFloat(index) * step, y: (height - across) / 2, width: across, height: across)), with: index < full(count) ? lit : dim) }
        case .scale:
            // With room for them, its marks stand over it.
            let marked = height >= 20, foot = marked ? height * 0.36 : max(height * 0.55, 3), y = marked ? height - foot : (height - foot) / 2
            if marked { for mark in 0 ... 20 { context.fill(box(min(width * CGFloat(mark) / 20, width - 1), mark % 5 == 0 ? 0 : height * 0.25, 1, y - (mark % 5 == 0 ? 0 : height * 0.25)), with: .color(Color(theme.hair))) } }
            context.fill(box(0, y, width, foot), with: dim)
            context.fill(box(0, y, end, foot), with: lit)
            if level > 0 { context.fill(box(min(max(end - 1, 0), width - 2), 0, marked ? 3 : 2, height), with: .color(Color(colour == nil ? theme.text : theme.accent))) }
        case .field:
            context.fill(box(0, 0, width, height), with: dim)
            context.fill(box(0, 0, end, height), with: lit)
        case .bar:
            let line: CGFloat = height > 7 ? 1.5 : 1, shape = RoundedRectangle(cornerRadius: min(height / 2, 6), style: .continuous).path(in: CGRect(origin: .zero, size: size))
            var inside = context
            inside.clip(to: shape)
            inside.fill(shape, with: .color(Color(theme.soft)))
            inside.fill(box(0, 0, end, height), with: lit)
            if level > 0, level < 1 { inside.fill(box(end, 0, line, height), with: .color(Color(theme.outline))) }
            inside.stroke(shape, with: .color(Color(theme.outline)), lineWidth: line * 2)
        case .rule:
            let thick = min(max(height * 0.5, 2), 4)
            context.fill(box(0, height / 2 - 0.5, width, 1), with: .color(Color(theme.hair)))
            context.fill(box(0, (height - thick) / 2, end, thick), with: lit)
        }
    }
}

/// How something went over the last while, each moment in the colour of its value.
struct CutGraph: View {
    /// How high it is in each of so many columns.
    var columns: (Int) -> [(height: Double, known: Bool)]
    /// The value at its top.
    var top = 1.0
    var scale: LevelScale?
    var theme: Theme

    init(past: Past, top: Double, scale: LevelScale?, theme: Theme) { (columns, self.top, self.scale, self.theme) = ({ past.columns($0) }, top, scale, theme) }

    /// Values from left to right, each from 0 to 1.
    init(values: [Double], theme: Theme) {
        self.theme = theme
        columns = { Cut.columns(values, $0).map { ($0, true) } }
    }

    var body: some View {
        if let cut = theme.cut {
            Canvas { context, size in draw(cut, in: context, size) }.accessibilityHidden(true)
        }
    }

    private func colour(_ height: Double, _ known: Bool) -> Color {
        let colour = scale.flatMap { theme.level($0.strain(height * top)) } ?? theme.liquid[0]
        return Color(colour).opacity(known ? 1 : 0.35)
    }

    private func draw(_ cut: Cut, in context: GraphicsContext, _ size: CGSize) {
        func columns(_ width: CGFloat) -> (all: [(height: Double, known: Bool)], each: CGFloat) {
            let count = max(Int(size.width / width), 1)
            return (self.columns(count), size.width / CGFloat(count))
        }
        switch cut.meter {
        case .cells, .dots:
            let dots = cut.meter == .dots, (all, each) = columns(dots ? 9 : 10), rows = max(Int(size.height / (dots ? 9 : 8)), 1), high = size.height / CGFloat(rows), gap: CGFloat = dots ? 3 : 2
            for (index, column) in all.enumerated() {
                let lit = max(Int((column.height * Double(rows)).rounded()), 1), color = colour(column.height, column.known)
                for row in 0 ..< rows {
                    let box = CGRect(x: CGFloat(index) * each, y: size.height - CGFloat(row + 1) * high + gap, width: each - gap, height: high - gap)
                    context.fill(dots ? Path(ellipseIn: box) : Path(box), with: .color(row < lit ? color : Color(theme.text).opacity(0.09)))
                }
            }
        case .field, .bar:
            let outlined = cut.meter == .bar, (all, each) = columns(outlined ? 22 : 11)
            for (index, column) in all.enumerated() {
                let high = max(size.height * column.height, 3), gap: CGFloat = outlined ? 3 : 0
                let box = CGRect(x: CGFloat(index) * each, y: size.height - high, width: each - gap + (outlined ? 0 : 0.5), height: high)
                guard outlined else { context.fill(Path(box), with: .color(colour(column.height, column.known))); continue }
                // Its foot is out of sight.
                var inside = context
                inside.clip(to: Path(box))
                let shape = RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height + 6))
                inside.fill(shape, with: .color(colour(column.height, column.known)))
                inside.stroke(shape, with: .color(Color(theme.outline)), lineWidth: 3)
            }
            if outlined { context.fill(Path(CGRect(x: 0, y: size.height - 1.5, width: size.width, height: 1.5)), with: .color(Color(theme.outline))) }
        case .scale, .rule:
            let hair = Color(theme.hair)
            if cut.meter == .scale {
                for line in 0 ... 4 { context.fill(Path(CGRect(x: 0, y: (size.height - 1) * CGFloat(line) / 4, width: size.width, height: 1)), with: .color(hair.opacity(0.6))) }
                for line in 0 ... 12 { context.fill(Path(CGRect(x: (size.width - 1) * CGFloat(line) / 12, y: 0, width: 1, height: size.height)), with: .color(hair.opacity(0.6))) }
            } else {
                context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(hair))
            }
            let (all, _) = columns(6), room = size.height - 9, wide = size.width - 8
            let points = all.enumerated().map { CGPoint(x: wide * CGFloat($0.offset) / CGFloat(max(all.count - 1, 1)), y: 4.5 + room * (1 - $0.element.height)) }
            for index in points.indices.dropFirst() {
                context.stroke(Path { $0.move(to: points[index - 1]); $0.addLine(to: points[index]) }, with: .color(colour(all[index].height, all[index].known)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            if let last = points.last { context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)), with: .color(Color(cut.meter == .scale ? theme.accent : theme.text))) }
        }
    }
}

/// As far along as something is, straight across: for words that change their colour where it ends.
struct Along: Shape {
    var level: Double
    var upright = false
    var animatableData: Double { get { level } set { level = newValue } }

    func path(in rect: CGRect) -> Path {
        let level = min(max(level, 0), 1)
        return Path(upright ? CGRect(x: rect.minX, y: rect.maxY - rect.height * level, width: rect.width, height: rect.height * level)
            : CGRect(x: rect.minX, y: rect.minY, width: rect.width * level, height: rect.height))
    }
}

// MARK: A panel

/// Where a panel's heading is: its back is drawn round it.
private struct HeadingPlace: PreferenceKey {
    struct Place {
        var bounds: Anchor<CGRect>
        /// Which of the theme's fields it is on.
        var field: Int
    }

    static let defaultValue: Place? = nil
    static func reduce(value: inout Place?, nextValue: () -> Place?) { value = value ?? nextValue() }
}

extension View {
    /// The heading of the panel it is on. Only the first counts.
    @ViewBuilder func heads(_ isHeading: Bool = true, field: Int = 0) -> some View {
        if isHeading { anchorPreference(key: HeadingPlace.self, value: .bounds) { HeadingPlace.Place(bounds: $0, field: field) } } else { self }
    }

    /// Lays it on a panel's back.
    func panelBack(_ theme: Theme, glow: CGFloat = 5) -> some View {
        backgroundPreferenceValue(HeadingPlace.self) { place in
            if theme.cut != nil { GeometryReader { proxy in CutBack(theme: theme, heading: place.map { proxy[$0.bounds] }, field: place?.field ?? 0) } } else { PanelBack(theme: theme, glow: glow) }
        }
    }
}

struct CutBack: View {
    var theme: Theme
    var heading: CGRect?
    var field = 0

    var body: some View {
        if let cut = theme.cut {
            let shape = RoundedRectangle(cornerRadius: cut.panel, style: .continuous), fill = Color(theme.panelFill)
            switch cut.heading {
            case .inLine:
                ZStack {
                    fill
                    Rectangle().strokeBorder(Color(theme.panelFill.mixed(with: theme.text, 0.4)), lineWidth: 1).padding(EdgeInsets(top: heading.map { $0.midY.rounded() } ?? 7, leading: 7, bottom: 7, trailing: 7))
                }
            case .engraved:
                ZStack {
                    shape.fill(fill)
                    shape.strokeBorder(Color(theme.text).opacity(0.14), lineWidth: 1)
                }
            case .band:
                ZStack(alignment: .top) {
                    fill
                    if let heading { Color(theme.fields[field].fill).frame(height: heading.maxY + 7) }
                }
            case .tab:
                let falls: CGFloat = 5
                ZStack {
                    shape.fill(Color(theme.outline)).padding(EdgeInsets(top: falls, leading: falls, bottom: 0, trailing: 0))
                    ZStack {
                        shape.fill(fill)
                        shape.strokeBorder(Color(theme.outline), lineWidth: 2)
                    }
                    .padding(EdgeInsets(top: 0, leading: 0, bottom: falls, trailing: falls))
                }
                .padding(.top, heading.map { $0.midY.rounded() } ?? 0)
            case .ruled:
                ZStack(alignment: .top) {
                    fill
                    Rectangle().strokeBorder(Color(theme.text).opacity(0.14), lineWidth: 1)
                    if let heading {
                        VStack(spacing: 2) {
                            Color(theme.text).frame(height: 3)
                            Color(theme.text).frame(height: 1)
                        }
                        .padding(.leading, theme.room.leading).padding(.trailing, theme.room.trailing).padding(.top, max(heading.minY - 9, 8))
                    }
                }
            }
        }
    }
}

/// A panel's name, and a word on the right.
struct CutHeading<Trailing: View>: View {
    var text: String
    /// The word on the right is somebody's name for something, which keeps its case.
    var isName = false
    var theme: Theme
    @ViewBuilder var trailing: Trailing

    var body: some View {
        if let cut = theme.cut {
            let index = Theme.field(of: text), field = theme.fields[index]
            switch cut.heading {
            case .inLine:
                HStack(spacing: 0) {
                    Text(text).font(theme.font(13, .bold)).foregroundStyle(Color(theme.link)).textCase(.lowercase).lineLimit(1).accessibilityAddTraits(.isHeader).padding(.horizontal, 6).background(Color(theme.panelFill))
                    Spacer(minLength: 8)
                    trailing.font(theme.font(12, digits: true)).foregroundStyle(Color(theme.secondaryText)).textCase(isName ? nil : .lowercase).lineLimit(1).padding(.horizontal, 6).background(Color(theme.panelFill))
                }
                .frame(minHeight: 20).heads()
            case .engraved:
                HStack(spacing: 8) {
                    Text(text).font(theme.font(11.5, .bold)).named(theme).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    trailing.font(theme.font(11.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText)).textCase(isName ? nil : .uppercase).tracking(isName ? 0 : 0.5).lineLimit(1)
                }
                .frame(minHeight: 20).heads()
            case .band:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(text).font(theme.font(17, .heavy)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    trailing.font(theme.font(13, .semibold, digits: true)).lineLimit(1)
                }
                .foregroundStyle(Color(field.ink)).frame(minHeight: 22).padding(.bottom, 6).heads(field: index)
            case .tab:
                HStack(alignment: .bottom, spacing: 8) {
                    Text(text).font(theme.font(14, .black)).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
                        .foregroundStyle(Color(field.ink)).padding(.horizontal, 12).frame(height: 28)
                        .padding(EdgeInsets(top: 0, leading: 0, bottom: 2, trailing: 2)).background(Ground(theme: theme, shape: Tablet(radius: 9), fill: field.fill, shadow: true))
                        .heads().padding(.bottom, 6)
                    Spacer(minLength: 0)
                    trailing.font(theme.font(12.5, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
                }
            case .ruled:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(text).font(theme.font(17, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    trailing.font(theme.font(13.5, digits: true)).italic().foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
                }
                .frame(minHeight: 22).heads()
            }
        }
    }
}
