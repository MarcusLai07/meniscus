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
    /// Whether the sound can be shaped at all. Pictures say so themselves.
    var isPossible = SoundShaper.isPossible

    var body: some View {
        let theme = model.theme.overTheSite
        PlayerPanel(theme: theme, gap: 14, edges: EdgeInsets(top: 14, leading: 20, bottom: 12, trailing: 20)) {
            PlayerTitle(text: "Sound", close: "Close", theme: theme) { model.act(.soundClose) }
            SoundVolume(value: model.volume, theme: theme, set: { model.act(.volume($0)) }, mute: { model.act(.mute) })
            PlayerSeam(theme: theme)
            HStack {
                EqualizerTitle(theme: theme)
                Spacer()
                Toggle("Equalizer", isOn: Binding(get: { model.equalizer.on }, set: { on in change { $0.on = on } }))
                    .toggleStyle(SoundSwitch(theme: theme))
            }
            EqualizerPresets(chosen: model.equalizer.preset?.name, theme: theme) { model.act(.equalizer(Equalizer(on: true, gains: $0.gains))) }
            EqualizerBands(gains: model.equalizer.gains, on: model.equalizer.on, last: note == nil, theme: theme) { band, gain in
                change { $0[band] = gain; $0.on = true }
            }
            if let note {
                SoundRemark(text: note, settings: [.listening, .unheard].contains(model.shaping) ? { model.act(.soundPermission) } : nil, theme: theme)
            }
        }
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
        if !isPossible { return "The equalizer works in the packed app only: scripts/app.sh makes it." }
        switch model.shaping {
        case .listening where !waited: return nil
        case .listening, .unheard: return "macOS has to allow “System Audio Recording” for Meniscus. Until then the music plays as it is."
        case .failed: return "This output can’t be shaped. The music plays as it is."
        case .off, .shaping: return nil
        }
    }

    private func change(_ body: (inout Equalizer) -> Void) {
        var next = model.equalizer
        body(&next)
        model.act(.equalizer(next))
    }
}
