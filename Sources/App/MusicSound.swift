// The YouTube Music widget's volume and equalizer (docs/MUSIC.md §2). The volume is the site's
// own; the equalizer is ours, and only takes the sound over while it has something to change.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
final class MusicSound {
    let shaper: SoundShaper
    private let defaults: UserDefaults
    private let page: MusicPage
    private let model: MusicModel
    /// Set by the person here; until then the site's own volume stays.
    private var chosen: Double?
    /// What unmuting goes back to: the last volume that stayed for a second, so not one on the way down to nothing.
    private var loud = 0.5
    private var settled: DispatchWorkItem?
    private var rest: DispatchWorkItem?

    init(defaults: UserDefaults, page: MusicPage, model: MusicModel) {
        self.defaults = defaults
        self.page = page
        self.model = model
        shaper = SoundShaper(silent: page.trial)
        chosen = (defaults.object(forKey: "musicVolume") as? Double).map { min(max($0, 0), 1) }
        model.volume = chosen ?? 1
        if model.volume > 0 { loud = model.volume }
        model.equalizer = defaults.data(forKey: "musicEqualizer").flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        shaper.apply(model.equalizer)
        shaper.onState = { [weak model] state in MainActor.assumeIsolated { model?.shaping = state } }
    }

    func set(volume: Double) {
        model.volume = min(max(volume, 0), 1)
        chosen = model.volume
        settled?.cancel()
        if model.volume > 0 {
            let work = DispatchWorkItem { [weak self] in self.map { $0.loud = $0.model.volume } }
            settled = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
        defaults.set(model.volume, forKey: "musicVolume")
        page.setVolume(model.volume)
    }

    /// Silent, or back to how loud it was.
    func mute() {
        guard model.volume > 0 else { return set(volume: loud) }
        loud = model.volume
        set(volume: 0)
    }

    func set(_ equalizer: Equalizer) {
        model.equalizer = equalizer
        defaults.set(try? JSONEncoder().encode(equalizer), forKey: "musicEqualizer")
        shaper.apply(equalizer)
        follow()
    }

    /// Another song, or the first: the site may have put its own volume back.
    func songChanged() {
        if let chosen { return page.setVolume(chosen) }
        Task { if let volume = await page.volume(), chosen == nil { model.volume = volume } }
    }

    /// Takes the sound over while music plays, and for a moment after, so that a short pause
    /// doesn't switch it off and on.
    func follow() {
        rest?.cancel()
        rest = nil
        guard model.equalizer.shapes else { return shaper.run(false) }
        if model.playback.playing { return shaper.run(true) }
        let work = DispatchWorkItem { [weak self] in self?.shaper.run(false) }
        rest = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    func stop() {
        rest?.cancel()
        shaper.run(false)
    }
}

/// Over the site, or under the strip by itself.
struct SoundView: View {
    @ObservedObject var model: MusicModel

    var body: some View {
        let theme = model.theme
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Sound").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { model.act(.soundClose) } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(HoverButtonStyle(theme: theme))
                .accessibilityLabel("Close")
            }
            HStack(spacing: 10) {
                Button { model.act(.mute) } label: {
                    Image(systemName: model.volume == 0 ? "speaker.slash.fill" : "speaker.fill").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(HoverButtonStyle(theme: theme))
                .help(model.volume == 0 ? "Unmute" : "Mute")
                .accessibilityLabel(model.volume == 0 ? "Unmute" : "Mute")
                LevelBar(value: model.volume, theme: theme, name: "Volume") { model.act(.volume($0)) }
                Text("\(Int((model.volume * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
            }
            Divider().overlay(Color(theme.text).opacity(0.1))
            HStack {
                Text("Equalizer").font(.system(size: 14, weight: .medium))
                Spacer()
                Toggle("Equalizer", isOn: Binding(get: { model.equalizer.on }, set: { on in change { $0.on = on } }))
                    .toggleStyle(SoundSwitch(theme: theme))
            }
            HStack(spacing: 6) {
                ForEach(Equalizer.presets) { preset in
                    let chosen = model.equalizer.preset?.name == preset.name
                    Button { model.act(.equalizer(Equalizer(on: true, gains: preset.gains))) } label: {
                        Text(preset.name).font(.system(size: 12)).frame(maxWidth: .infinity).frame(height: 26)
                            .background(Capsule().fill(chosen ? Color(theme.accent).opacity(0.35) : Color(theme.text).opacity(0.08)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            HStack(spacing: 0) {
                ForEach(Equalizer.bands.indices, id: \.self) { band in
                    BandBar(gain: model.equalizer[band], theme: theme, name: Self.name(band)) { gain in
                        change { $0[band] = gain; $0.on = true }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 138)
            .opacity(model.equalizer.on ? 1 : 0.5)
            if let note {
                HStack(spacing: 8) {
                    Text(note).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if [.listening, .unheard].contains(model.shaping) {
                        Button("Open Settings") { model.act(.soundPermission) }.buttonStyle(.plain).underline()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Color(theme.secondaryText))
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(theme.text))
        .padding(EdgeInsets(top: 14, leading: 20, bottom: 12, trailing: 20))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(theme.panelFill))
        .task(id: model.shaping) {
            waited = false
            guard model.shaping == .listening, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            waited = true
        }
    }

    /// Music that is heard takes a moment to come through. Only after that is there something to say.
    @State private var waited = false

    private var note: String? {
        // Muted, nothing comes through either.
        guard model.equalizer.on, model.volume > 0 else { return nil }
        if !SoundShaper.isPossible { return "The equalizer works in the packed app only: scripts/app.sh makes it." }
        switch model.shaping {
        case .listening where !waited: return nil
        case .listening, .unheard: return "macOS has to allow “System Audio Recording” for menubar-fluid. Until then the music plays as it is."
        case .failed: return "This output can’t be shaped. The music plays as it is."
        case .off, .shaping: return nil
        }
    }

    private func change(_ body: (inout Equalizer) -> Void) {
        var next = model.equalizer
        body(&next)
        model.act(.equalizer(next))
    }

    private static func name(_ band: Int) -> String {
        let hertz = Equalizer.bands[band]
        return hertz >= 1000 ? "\(Int(hertz / 1000))k" : "\(Int(hertz))"
    }
}

private struct SoundSwitch: ToggleStyle {
    var theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Color(theme.accent) : Color(theme.text).opacity(0.18))
                .frame(width: 36, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(Motion.spring, value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Drag or click anywhere along it.
private struct LevelBar: View {
    var value: Double
    var theme: Theme
    var name: String
    var set: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(theme.text).opacity(0.18)).frame(height: 4)
                Capsule().fill(Color(theme.accent)).frame(width: width * value, height: 4)
                Circle().fill(Color(theme.text)).frame(width: 12, height: 12).offset(x: (width - 12) * value)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max(($0.location.x - 6) / max(width - 12, 1), 0), 1)) })
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.05 : -0.05)) }
    }
}

/// One band. Double-click puts it back in the middle.
private struct BandBar: View {
    var gain: Double
    var theme: Theme
    var name: String
    var set: (Double) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(gain == 0 ? "0" : String(format: "%+.0f", gain)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Color(theme.secondaryText))
            GeometryReader { proxy in
                let height = proxy.size.height, middle = height / 2, y = middle - gain / Equalizer.limit * (height / 2 - 6)
                ZStack(alignment: .top) {
                    Capsule().fill(Color(theme.text).opacity(0.18)).frame(width: 4)
                    Capsule().fill(Color(theme.accent)).frame(width: 4, height: abs(y - middle)).offset(y: min(y, middle))
                    Circle().fill(Color(theme.text)).frame(width: 12, height: 12).offset(y: y - 6)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                    let gain = (middle - drag.location.y) / (height / 2 - 6) * Equalizer.limit
                    // Half steps, and the middle is easy to find again.
                    set(abs(gain) < 0.6 ? 0 : (gain * 2).rounded() / 2)
                })
                .onTapGesture(count: 2) { set(0) }
            }
            Text(name).font(.system(size: 10)).foregroundStyle(Color(theme.secondaryText))
        }
        .accessibilityElement()
        .accessibilityLabel("\(name) hertz")
        .accessibilityValue("\(String(format: "%+.1f", gain)) decibels")
        .accessibilityAdjustableAction { set(gain + ($0 == .increment ? 1 : -1)) }
    }
}
