// `--music [card|pill]`: only the YouTube Music widget, with nothing drawn on the menu bar, to
// use or try it beside another menu bar manager. The pill then sits just below the bar.
//
// `--music check DIR`: walks through both looks by itself, silent, signed out, in a session and
// with preferences that are thrown away. Prints what it saw and saves pictures of our own window.
// FLUID_MUSIC_TRIAL=1 gives the other modes the same silent, throwaway session to click around in.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
enum MusicAlone {
    private static var music: Music?
    private static var pill: Tile?
    private static var timer: Timer?
    private static var preferences: UserDefaults = .standard

    static func start(_ arguments: [String], defaults: UserDefaults) {
        let checking = arguments.first == "check"
        let name = "com.marcuslai.menubar-fluid.check"
        let trial = checking || ProcessInfo.processInfo.environment["FLUID_MUSIC_TRIAL"] == "1"
        let store = trial ? UserDefaults(suiteName: name) ?? defaults : defaults
        if trial { store.removePersistentDomain(forName: name) }
        let music = Music(defaults: store, trial: trial, sleepAfter: checking ? 6 : 600)
        self.music = music
        preferences = defaults
        music.model.hasSettings = false
        music.theme = Theme.named(defaults.string(forKey: "theme"))
        music.onPill = { placePill(music) }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                music.stop()
                if trial { UserDefaults.standard.removePersistentDomain(forName: name) }
            }
        }
        if checking {
            Task {
                await check(music, folder: URL(fileURLWithPath: arguments.dropFirst().first ?? "."))
                NSApp.terminate(nil)
            }
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { music.theme = Theme.named(preferences.string(forKey: "theme")) }
        }
        let saved = store.string(forKey: "musicLook").flatMap(MusicLook.init)
        let look = arguments.first.flatMap(MusicLook.init) ?? saved ?? .card
        music.look = look == .off ? .card : look
        print("YouTube Music alone: \(music.look.rawValue). Right-click it to change or quit, or press Ctrl-C.")
    }

    private static func mainDisplay() -> DisplayInfo? {
        Geometry.displays(barWindows: WindowWatch.read().bars, previous: []).first
    }

    private static func placePill(_ music: Music) {
        guard music.look == .pill, let display = mainDisplay() else { return pill?.hide() ?? () }
        let tile = pill ?? Tile(level: 26, clickThrough: false)
        if pill == nil {
            tile.contentView = HostingView(rootView: MusicPillView(model: music.model) {
                guard let display = mainDisplay() else { return }
                music.toggle(under: tile.target, on: display)
            })
            pill = tile
        }
        tile.move(to: CGRect(x: display.frame.minX + 40, y: display.barRect.maxY + 6, width: MusicPillView.widths(music.model.playback.song)[0],
                             height: display.barHeight - 6), animated: tile.isVisible)
        tile.show()
    }

    // MARK: The check

    private static func check(_ music: Music, folder: URL) async {
        let begin = Date()
        func log(_ text: String) { print(String(format: "%5.1f s  ", Date().timeIntervalSince(begin)) + text) }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func wait(upTo seconds: Double, _ done: () async -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if await done() { return true }
                await wait(0.2)
            }
            return false
        }
        func number(_ source: String) async -> Double { (await music.page.value(source) as? NSNumber)?.doubleValue ?? -1 }
        let time = "return document.querySelector('video')?.currentTime ?? -1"
        /// Our drawing and the site's are pictured apart: a web view isn't part of a window's own drawing.
        func picture(_ name: String, _ view: NSView?) async {
            func save(_ rep: NSBitmapImageRep?, _ name: String) {
                try? rep?.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
            }
            if let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                save(rep, name)
            }
            if music.model.browsing, let image = try? await music.page.web?.takeSnapshot(configuration: nil), let tiff = image.tiffRepresentation {
                save(NSBitmapImageRep(data: tiff), name + "-site")
            }
        }
        func say() -> String {
            let p = music.model.playback
            return "playing \(p.playing), at \(String(format: "%.1f", p.position(now: Date()))) of \(Int(p.song?.length ?? 0)), title \(p.song != nil), ad \(p.ad), "
                + "cover \(music.model.cover != nil), awake \(music.model.awake), trouble \(music.model.trouble ?? "none")"
        }

        music.look = .card
        await wait(0.5)
        log("card, nothing played yet: page loaded \(music.page.isLoaded), frame \(music.window.frame)")
        await picture("1-card-empty", music.window.contentView)

        music.model.act(.browse)
        let ready = "return document.querySelectorAll('ytmusic-carousel-shelf-renderer').length"
        log("browse: shelves came \(await wait(upTo: 20) { await number(ready) > 0 }), frame \(music.window.frame)")
        await wait(1)
        await picture("2-card-open", music.window.contentView)
        for theme in [Theme.nord, .gruvbox, .phosphor] {
            music.theme = theme
            await wait(0.6)
            await picture("2-card-open-\(theme.id)", music.window.contentView)
        }
        music.theme = .classic
        music.model.act(.search)
        await wait(1)
        log("search box has the cursor: \(await music.page.value("return document.activeElement?.tagName ?? 'none'") as? String ?? "?"), keyboard with us \(music.window.isKeyWindow)")
        music.model.act(.fold)
        await wait(1)
        log("folded: frame \(music.window.frame), page kept \(music.page.isLoaded), keyboard with us \(music.window.isKeyWindow)")

        // A song with a list, the way the remembered one is opened.
        music.page.open(Resume(song: Song(title: "", artist: "", length: 0), video: "dQw4w9WgXcQ", list: "RDAMVMdQw4w9WgXcQ", position: 60))
        func inSong() async -> Bool { music.model.playback.playing && !music.model.playback.ad && music.model.playback.song != nil }
        log("a song from its address: started \(await wait(upTo: 25) { music.model.playback.playing }), with an ad first \(music.model.playback.ad)")
        if music.model.playback.ad { await picture("3-card-ad", music.window.contentView) }
        log("the song itself: \(await wait(upTo: 90, inSong))")
        await wait(3)
        log(say() + String(format: ", page at %.1f", await number(time)))
        await picture("3-card-playing", music.window.contentView)
        let first = music.model.playback.song?.title
        let before = await number(time)
        await wait(5)
        log(String(format: "parked for 5 s: played %.1f s", await number(time) - before))

        music.model.act(.toggle)
        await wait(1)
        log("pause: " + say())
        music.model.act(.toggle)
        await wait(1.5)
        log("play: " + say())
        music.model.act(.seek(0.5))
        await wait(1)
        log(String(format: "seek to the middle: page at %.1f, ", await number(time)) + say())
        music.model.act(.next)
        log("next: another song \(await wait(upTo: 90) { await inSong() && music.model.playback.song?.title != first })")
        await wait(2)
        log(say())

        music.model.act(.browse)
        await wait(2)
        await picture("4-card-open-playing", music.window.contentView)
        music.look = .pill
        await wait(1)
        log("pill: the card is gone \(!music.window.isVisible), still playing \(music.model.playback.playing)")
        await picture("5-pill", pill?.contentView)
        if let tile = pill, let display = mainDisplay() {
            music.toggle(under: tile.target, on: display)
            await wait(2)
            log("pill panel: visible \(music.window.isVisible), frame \(music.window.frame), front app unchanged \(NSWorkspace.shared.frontmostApplication != .current)")
            await picture("6-pill-open", music.window.contentView)
            await picture("6-pill-lit", tile.contentView)
            music.fold()
            await wait(1)
            log("pill panel closed: \(!music.window.isVisible)")
        }

        music.model.act(.toggle)
        await wait(1)
        let kept = music.model.playback
        log("paused before sleep: " + say())
        log("asleep after 6 quiet seconds: \(await wait(upTo: 12) { !music.page.isLoaded })")
        log("asleep: " + say())
        music.model.act(.toggle)
        log("play wakes it: \(await wait(upTo: 25) { music.model.playback.playing && music.page.hasMedia }), with an ad first \(music.model.playback.ad)")
        log("waiting or not, still shows the song: " + say())
        _ = await wait(upTo: 90, inSong)
        await wait(3)
        log(String(format: "same song \(music.model.playback.song?.title == kept.song?.title), was at %.1f, page now at %.1f", kept.position, await number(time)))
        music.look = .off
        await wait(0.5)
        log("off: page loaded \(music.page.isLoaded), windows gone \(!music.window.isVisible && pill?.isVisible == false)")
        log("done")
    }
}
