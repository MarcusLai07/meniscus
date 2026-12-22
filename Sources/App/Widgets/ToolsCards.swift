// The Tools widget's card: the grid, a page for each tool, and its lines in Settings.

import AppKit
import BarModel
import Engine
import SwiftUI

struct ToolsCard: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if let page = widget.page {
                header(page)
                switch page {
                case .mic: MicPage(widget: widget, theme: theme)
                case .colour: ColourPage(widget: widget, theme: theme)
                case .shot: ShotPage(widget: widget, theme: theme)
                case .convert: ConvertPage(widget: widget, theme: theme)
                case .memo: MemoPage(widget: widget, theme: theme)
                case .sounds: SoundsPage(widget: widget, theme: theme)
                case .habits: HabitsPage(widget: widget, theme: theme)
                }
            } else {
                grid
            }
            if let trouble = widget.trouble { CardNote(symbol: "exclamationmark.triangle", text: trouble, theme: theme) }
        }
    }

    private func header(_ page: ToolKind) -> some View {
        HStack(spacing: 8) {
            CardIcon(symbol: "chevron.left", name: "Back", size: 24, theme: theme) { widget.page = nil }
            CardTitle(text: page == .shot ? "Screenshots" : page == .colour ? "Colour picker" : page == .convert ? "Converter" : page.title, theme: theme) {
                if page == .habits, !widget.habits.all.isEmpty {
                    Button(widget.editsHabits ? "Done" : "Edit") {
                        widget.keepHabitNames()
                        widget.editsHabits.toggle()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: The grid

    @ViewBuilder private var grid: some View {
        CardTitle("Tools", theme: theme)
        let tools = widget.shown
        if tools.isEmpty {
            CardNote(symbol: "square.grid.2x2", text: "Every tool is hidden. Settings brings them back.", theme: theme)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: theme.pool.gap), count: 3), spacing: theme.pool.gap) {
                ForEach(tools, id: \.self) { tool in cell(tool) }
            }
        }
        let colour = widget.colours.first, shot = widget.shots.first
        if colour != nil || shot != nil {
            CardPool(theme: theme) {
                if let colour {
                    last("Last colour", colour.hex, key: "last", dot: colour) { widget.copy(colour.hex, as: "last") }
                }
                if let shot {
                    last("Last screenshot", Self.when(shot.time, widget.now()), key: "shot", dot: nil) { widget.copyShot(shot) }
                }
            }
        }
    }

    private func cell(_ tool: ToolKind) -> some View {
        let on = tool == .mic && widget.muted == true || tool == .memo && widget.memo != .idle || tool == .sounds && widget.sound != nil
        let name = switch tool {
        case .mic: widget.muted == true ? "Mic off" : "Mic"
        case .memo: if case let .recording(time) = widget.memo { ToolsWords.clock(time) } else { tool.title }
        default: tool.title
        }
        let shape = RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous)
        return Button { widget.page = tool } label: {
            VStack(spacing: 8) {
                Image(systemName: tool == .mic && widget.muted == true ? "mic.slash" : tool.symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                Text(name).font(theme.font(13, .bold, digits: true)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color(on ? theme.onFilling : theme.text))
            .frame(maxWidth: .infinity).frame(height: 72)
            .background { if on { shape.fill(theme.filling) } else { shape.fill(theme.tray) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func last(_ name: String, _ value: String, key: String, dot: ToolColour?, copy: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(name).font(theme.font(13, .medium)).foregroundStyle(Color(theme.secondaryText))
            Spacer(minLength: 0)
            if let dot { Circle().fill(Color(rgb(dot))).frame(width: 14, height: 14).accessibilityHidden(true) }
            Text(value).font(theme.font(13, .bold, digits: true))
            CardButton(title: widget.copied == key ? "Copied" : "Copy", theme: theme, action: copy)
        }
    }

    /// The time, or the day for an older one.
    private static func when(_ time: Date, _ now: Date) -> String {
        Calendar.current.isDate(time, inSameDayAs: now) ? time.formatted(date: .omitted, time: .shortened) : time.formatted(.dateTime.day().month(.abbreviated))
    }
}

private func rgb(_ colour: ToolColour) -> RGBA { RGBA(UInt32(colour.red << 16 | colour.green << 8 | colour.blue)) }

private func words(_ text: String, _ theme: Theme) -> some View {
    Text(text).font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
}

/// Words and a symbol in the middle of a pool.
private struct BigPool<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        CardPool(theme: theme) { VStack(spacing: 8) { content }.frame(maxWidth: .infinity).padding(.vertical, 8).multilineTextAlignment(.center) }
    }
}

// MARK: Microphone

private struct MicPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        if let muted = widget.muted {
            BigPool(theme: theme) {
                Image(systemName: muted ? "mic.slash" : "mic").font(.system(size: 26, weight: .semibold)).frame(height: 32)
                Text(muted ? "Off everywhere" : "On").font(theme.font(15, .bold))
            }
            .accessibilityElement(children: .combine)
            CardButton(title: muted ? "Turn it on" : "Turn it off", strong: true, wide: true, theme: theme) { widget.setMuted(!muted) }
            words(muted ? "No app hears you. A call app still shows you as unmuted." : "Turning it off mutes it for every app.", theme)
        } else {
            BigPool(theme: theme) {
                Image(systemName: "mic").font(.system(size: 26, weight: .semibold)).frame(height: 32)
                Text("No mute switch").font(theme.font(15, .bold))
                words("This Mac’s microphone can’t be muted from here, or there is none.", theme)
            }
        }
    }
}

// MARK: Colour

private struct ColourPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        if let colour = widget.colours.first {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(rgb(colour))).frame(width: 68, height: 68)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(theme.text).opacity(0.15)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    value(colour.hex, "hex", theme.font(17, .bold, digits: true))
                    value(colour.rgb, "rgb", theme.font(12.5, .semibold, digits: true))
                    value(colour.hsl, "hsl", theme.font(12.5, .semibold, digits: true))
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(widget.colours.enumerated()), id: \.offset) { index, one in
                    if index > 0 { Spacer(minLength: 4) }
                    Button { widget.choose(one) } label: {
                        Circle().fill(Color(rgb(one))).frame(width: 26, height: 26).overlay(Circle().strokeBorder(Color(theme.text).opacity(0.15)))
                    }
                    .buttonStyle(.plain).help(one.hex).accessibilityLabel(one.hex)
                }
                // Fewer than seven stay at the left, as far apart as seven.
                ForEach(widget.colours.count ..< 7, id: \.self) { _ in
                    Spacer(minLength: 4)
                    Color.clear.frame(width: 26, height: 26)
                }
            }
        } else {
            words("Pick a colour from anywhere on the screen. The last seven are kept here.", theme)
        }
        CardButton(title: widget.colours.isEmpty ? "Pick a colour" : "Pick another", symbol: "eyedropper", strong: widget.colours.isEmpty, wide: true, theme: theme) { widget.pick() }
    }

    private func value(_ text: String, _ key: String, _ font: Font) -> some View {
        Button { widget.copy(key == "hex" ? text : css(text), as: key) } label: {
            Text(widget.copied == key ? "Copied" : text).font(font).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Copy").accessibilityLabel("Copy \(text)")
    }

    /// "rgb 62 123 250" as a style sheet writes it.
    private func css(_ text: String) -> String {
        let parts = text.split(separator: " ")
        guard parts.count == 4 else { return text }
        return parts[0] == "hsl" ? "hsl(\(parts[1]), \(parts[2])%, \(parts[3])%)" : "rgb(\(parts[1]), \(parts[2]), \(parts[3]))"
    }
}

// MARK: Screenshots

private struct ShotPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        if !widget.mayCapture {
            CardAsk(symbol: "camera.viewfinder", title: "Screen Recording", text: "A screenshot needs it. If macOS says so, quit and open Meniscus again after allowing it.",
                    button: "Allow", theme: theme) { widget.allowCapture() }
        } else {
            HStack(spacing: 8) {
                ForEach(ShotKind.allCases, id: \.self) { kind in
                    CardButton(title: kind.name, strong: kind == .area, wide: true, theme: theme) { widget.shoot(kind) }
                }
            }
        }
        if !widget.shots.isEmpty {
            HStack(spacing: 8) {
                ForEach(widget.shots) { shot in thumbnail(shot) }
                if widget.shots.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
            words(widget.copied == "shot" ? "Copied." : "Drag one out, or click to mark it up.", theme)
        } else if widget.mayCapture {
            words("The last ones taken here show up below.", theme)
        }
    }

    private func thumbnail(_ shot: ToolShot) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { widget.open(shot) } label: {
            Color(theme.text).opacity(0.08).frame(maxWidth: .infinity).frame(height: 84)
                .overlay { if let picture = shot.picture { Image(nsImage: picture).resizable().scaledToFill() } }
                .clipShape(shape).contentShape(shape)
        }
        .buttonStyle(.plain)
        .onDrag { NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
        .contextMenu { Button("Copy") { widget.copyShot(shot) } }
        .accessibilityLabel("Screenshot of \(shot.time.formatted(date: .omitted, time: .shortened))")
    }
}

// MARK: Converter

private struct ConvertPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        let quantity = widget.quantity
        DockChoice(label: "What", selection: Binding(get: { widget.quantity }, set: { widget.choose($0) }),
                   options: ToolQuantity.allCases.map { ($0, $0.name) }, theme: theme)
        row(0)
        row(1)
        if quantity == .money { money }
    }

    private func row(_ side: Int) -> some View {
        let quantity = widget.quantity
        let options: [(String, String)] = quantity == .money
            ? (widget.rates?.currencies ?? [widget.unit(side, of: quantity)]).map { ($0, $0) }
            : quantity.units.map { ($0.id, $0.name) }
        return HStack(spacing: 8) {
            TextField("", text: Binding(get: { widget.field(side) }, set: { widget.type($0, side: side) }),
                      prompt: Text("–").foregroundStyle(Color(theme.secondaryText)))
                .textFieldStyle(.plain).font(theme.font(22, .heavy, digits: true))
                .accessibilityLabel(side == 0 ? "First amount" : "Second amount")
            LiquidMenu(label: side == 0 ? "First unit" : "Second unit",
                       selection: Binding(get: { widget.unit(side, of: quantity) }, set: { widget.set(unit: $0, side: side) }), options: options, theme: theme)
                .fixedSize()
        }
        .padding(.leading, 12).padding(.trailing, 8).frame(height: 52)
        .background(RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous).fill(theme.tray))
    }

    @ViewBuilder private var money: some View {
        if let rates = widget.rates {
            words("European Central Bank rates of \(rates.dayWords(widget.now()))." + (widget.noRates ? " Newer ones couldn’t be reached." : ""), theme)
        } else if widget.isAsking {
            words("Getting rates…", theme)
        } else {
            CardNote(symbol: "wifi.slash", text: "Rates couldn’t be reached.", theme: theme)
            CardButton(title: "Try again", wide: true, theme: theme) { widget.askRates() }
        }
    }
}

// MARK: Voice memo

private struct MemoPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        if widget.micAccess == .denied {
            CardAsk(symbol: "mic", title: "Microphone", text: "A voice memo needs it. Allow Meniscus in System Settings, under Privacy & Security.",
                    button: "Open System Settings", theme: theme) {
                widget.host.closeCard()
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") { NSWorkspace.shared.open(url) }
            }
        } else {
            recorder
        }
    }

    @ViewBuilder private var recorder: some View {
        let time: TimeInterval? = if case let .recording(time) = widget.memo { time } else { nil }
        let levels = Array(repeating: 0, count: max(16 - widget.levels.count, 0)) + widget.levels
        BigPool(theme: theme) {
            HStack(alignment: .center, spacing: 5) {
                ForEach(levels.indices, id: \.self) { index in
                    Capsule().fill(Color(theme.liquid[index * theme.liquid.count / levels.count])).frame(width: 10, height: 10 + 34 * levels[index])
                }
            }
            .frame(height: 46).opacity(time == nil ? 0.35 : 1).accessibilityHidden(true)
            Text(time.map(ToolsWords.clock) ?? (widget.memo == .starting ? "Starting…" : "0:00")).font(theme.font(22, .heavy, digits: true))
        }
        HStack(spacing: 8) {
            if widget.memo == .idle {
                CardButton(title: "Record", symbol: "mic", strong: true, wide: true, theme: theme) { widget.record() }
            } else {
                CardButton(title: "Stop", strong: true, wide: true, theme: theme) { widget.stopMemo() }
            }
            if widget.lastMemo != nil {
                if widget.memo == .idle { CardIcon(symbol: "folder", name: "Show in Finder", size: 34, theme: theme) { widget.revealMemo() } }
                CardIcon(symbol: "trash", name: "Move to Trash", size: 34, theme: theme) { widget.binMemo() }
            }
        }
        if widget.muted == true {
            words("The microphone is off, so a memo would be silent.", theme)
        } else {
            words(widget.memo == .idle && widget.lastMemo != nil ? "Saved in Music, in the folder Meniscus." : "Memos are saved in Music, in the folder Meniscus.", theme)
        }
    }
}

// MARK: Sounds

private struct SoundsPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(NoiseSound.allCases, id: \.self) { sound in
                CardButton(title: sound.name, strong: widget.sound == sound, wide: true, theme: theme) { widget.play(sound) }
                    .accessibilityAddTraits(widget.sound == sound ? .isSelected : [])
            }
        }
        HStack(spacing: 10) {
            Image(systemName: "speaker.wave.2").font(.system(size: 13, weight: .semibold)).frame(width: 20).accessibilityHidden(true)
            let volume = Binding(get: { widget.volume }, set: { widget.set(volume: $0) })
            switch theme.kit {
            case .liquid: LiquidSlider(value: volume, width: 258, theme: theme).accessibilityRepresentation { Slider(value: volume, in: 0 ... 1) { Text("Volume") } }
            case .standard: Slider(value: volume, in: 0 ... 1).labelsHidden().accessibilityLabel("Volume")
            }
        }
        .frame(height: 26)
        HStack {
            Text("Stops in").font(theme.font(13, .medium)).foregroundStyle(Color(theme.secondaryText))
            Spacer()
            DockChoice(label: "Stops in", selection: Binding(get: { widget.stopsIn ?? 0 }, set: { widget.setTimer($0 == 0 ? nil : $0) }),
                       options: [(25, "25 min"), (60, "1 h"), (0, "Off")], theme: theme)
        }
    }
}

// MARK: Habits

private struct HabitsPage: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        let habits = widget.habits.all
        if !habits.isEmpty {
            let week = Habits.week(widget.now(), .current)
            CardPool(theme: theme, spacing: 8) {
                ForEach(habits) { habit in
                    if widget.editsHabits { editor(habit) } else { row(habit, week) }
                }
            }
        }
        if !widget.habits.isFull {
            CardField(prompt: habits.isEmpty ? "Name a habit, then Return" : "Add a habit", text: $widget.newHabit, symbol: "plus", theme: theme) { widget.addHabit() }
        }
        words(habits.isEmpty ? "A drop a day, for the last seven days. Up to five habits." : "Click today’s drop, the last one, to fill it.", theme)
    }

    private func row(_ habit: Habit, _ week: [String]) -> some View {
        HStack(spacing: 6) {
            Text(habit.name).font(theme.font(13.5, .bold)).lineLimit(1)
            Spacer(minLength: 4)
            ForEach(week.indices, id: \.self) { index in
                let full = habit.days.contains(week[index]), today = index == week.count - 1
                let drop = ZStack {
                    if full { Circle().fill(theme.filling) } else { Circle().fill(Color(theme.text).opacity(0.18)) }
                    if today { Circle().inset(by: -2.5).strokeBorder(Color(theme.text).opacity(0.6), lineWidth: 1.5) }
                }
                .frame(width: 14, height: 14).frame(width: 18, height: 22)
                if today {
                    Button { widget.toggle(habit: habit.id) } label: { drop.contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Today").accessibilityLabel("\(habit.name), today").accessibilityValue(full ? "done" : "not done")
                } else {
                    drop.accessibilityHidden(true)
                }
            }
        }
    }

    private func editor(_ habit: Habit) -> some View {
        HStack(spacing: 8) {
            CardField(prompt: habit.name, text: Binding(get: { widget.drafts[habit.id] ?? habit.name }, set: { widget.drafts[habit.id] = String($0.prefix(Habits.longestName)) }),
                      theme: theme) { widget.keepHabitNames() }
            CardIcon(symbol: "trash", name: "Remove \(habit.name)", theme: theme) { widget.remove(habit: habit.id) }
        }
    }
}

// MARK: Settings

struct ToolsSettings: View {
    @ObservedObject var widget: ToolsWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "Screenshots", theme: theme) {
            SettingsLine(label: "Saved where macOS puts them", theme: theme) {
                Text(widget.folderName ?? ToolsShots.folder().lastPathComponent).lineLimit(1)
            }
            SettingsSwitch(label: "Copy them to the clipboard too", isOn: Binding(get: { widget.copiesShots }, set: { widget.setCopiesShots($0) }), theme: theme)
        }
        SettingsGroup(title: "In the grid", dense: true, theme: theme) {
            ForEach(ToolKind.allCases, id: \.self) { tool in
                SettingsSwitch(label: tool.title, isOn: Binding(get: { !widget.hidden.contains(tool.rawValue) }, set: { widget.show(tool, $0) }), theme: theme)
            }
        }
    }
}
