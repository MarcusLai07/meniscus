// `--music [card|pill]`: only the YouTube Music widget, with nothing drawn on the menu bar, to
// use or try it beside another menu bar manager. The pill then sits just below the bar.
//
// `--music check DIR`: walks through both looks by itself, silent, signed out, in a session and
// with preferences that are thrown away. Prints what it saw and saves pictures of our own window.
// `--music check-sign-in [minutes]`: copies the sign-in from the default browser into a session that
// is thrown away, asks the site every half minute whether it still takes it, then signs out again.
//
// `--music check-sound DIR`, in the packed app (scripts/app.sh): plays a song at a fiftieth of its
// loudness until the equalizer takes over, which then plays nothing, and compares what goes in
// with what would come out. Then the volume.
//
// `--music check-keys [minutes] [sleep] [play]`: starts with a remembered song, sleeps after that many quiet seconds
// (12) and prints what changes, while something else presses the media keys. Plays too quietly to hear; with `play` it
// starts by itself after 10 seconds, and pauses a little into the song.
//
// MENISCUS_MUSIC_TRIAL=1 gives the other modes the same silent, throwaway session to click around in.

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
        let checking = arguments.first == "check", signingIn = arguments.first == "check-sign-in", sounding = arguments.first == "check-sound"
        let keying = arguments.first == "check-keys"
        let name = "com.marcuslai.Meniscus.check"
        let trial = checking || signingIn || sounding || keying || ProcessInfo.processInfo.environment["MENISCUS_MUSIC_TRIAL"] == "1"
        let store = trial ? UserDefaults(suiteName: name) ?? defaults : defaults
        if trial { store.removePersistentDomain(forName: name) }
        if keying {
            let song = Song(title: "Never Gonna Give You Up", artist: "Rick Astley", length: 213)
            store.set(try? JSONEncoder().encode(Resume(song: song, video: "dQw4w9WgXcQ", list: "RDAMVMdQw4w9WgXcQ", position: 60)), forKey: "musicLast")
        }
        let music = Music(defaults: store, trial: trial, trialLevel: sounding ? 0.02 : keying ? 0.0001 : 0,
                          sleepAfter: checking ? 6 : keying ? arguments.dropFirst(2).first.flatMap(Double.init) ?? 12 : signingIn ? 1e6 : 600)
        self.music = music
        preferences = defaults
        music.model.hasSettings = false
        music.theme = defaults.theme
        music.onPill = { placePill(music) }
        music.onOpen = {
            guard let tile = pill, let display = mainDisplay() else { return }
            music.toggle(under: tile.target, on: display)
        }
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
        if sounding {
            Task {
                await checkSound(music, folder: URL(fileURLWithPath: arguments.dropFirst().first ?? "."))
                NSApp.terminate(nil)
            }
            return
        }
        if keying {
            Task {
                await checkKeys(music, minutes: arguments.dropFirst().first.flatMap(Double.init) ?? 3, play: arguments.last == "play")
                NSApp.terminate(nil)
            }
            return
        }
        if signingIn {
            Task {
                await checkSignIn(music, minutes: arguments.dropFirst().first.flatMap(Double.init) ?? 0)
                NSApp.terminate(nil)
            }
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { music.theme = preferences.theme }
        }
        let saved = store.string(forKey: "musicLook").flatMap(MusicLook.init)
        let look = arguments.first.flatMap(MusicLook.init) ?? saved ?? .card
        // Without a dock of ours, the dock's song is the card.
        music.look = look == .off || look == .dock ? .card : look
        music.onLook = { if music.look == .dock { music.look = .card } }
        print("YouTube Music alone: \(music.look.rawValue). Right-click it to change or quit, or press Ctrl-C.")
    }

    private static func mainDisplay() -> DisplayInfo? {
        Geometry.displays(barWindows: WindowWatch.read().state.bars, previous: []).first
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
        tile.move(to: CGRect(x: display.frame.minX + 40, y: display.barRect.maxY + 6, width: MusicPillView.widths(music.model.line, music.model.theme)[0],
                             height: display.barHeight - 6), animated: tile.isVisible)
        tile.show()
    }

    // MARK: The checks

    private static func checkSound(_ music: Music, folder: URL) async {
        let begin = Date(), shaper = music.sound.shaper
        func log(_ text: String) { print(String(format: "%5.1f s  ", Date().timeIntervalSince(begin)) + text) }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        func picture(_ name: String) {
            guard let view = music.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        func set(_ gains: [Double], on: Bool = true) { music.model.act(.equalizer(Equalizer(on: on, gains: gains))) }
        log("possible: \(SoundShaper.isPossible)")
        music.look = .card
        await wait(0.5)
        picture("card")
        music.model.act(.sound)
        set(Equalizer.presets[1].gains)
        await wait(1)
        log("sound panel: frame \(music.window.frame.size), page loaded \(music.page.isLoaded), nothing plays, so: \(shaper.state)")
        picture("sound")
        music.theme = .phosphor
        await wait(0.5)
        picture("sound-phosphor")
        music.model.act(.fold)
        await wait(1)
        log("closed: frame \(music.window.frame.size)")
        music.window.orderOut(nil)
        music.page.open(Resume(song: Song(title: "", artist: "", length: 0), video: "dQw4w9WgXcQ", list: "RDAMVMdQw4w9WgXcQ", position: 60))
        var last = shaper.state
        func until(_ seconds: Double, _ done: () -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if shaper.state != last { last = shaper.state; log("  now \(last)") }
                if done() { return true }
                await wait(0.1)
            }
            return false
        }
        log("plays: \(await until(30) { music.model.playback.playing })")
        guard await until(300, { shaper.state == .shaping }) else { return log("the equalizer never took over: \(shaper.state)") }
        _ = await until(90) { !music.model.playback.ad && music.model.playback.song != nil }
        func compare(_ name: String) async {
            await wait(1.5)
            _ = shaper.levels()
            await wait(4)
            guard let (heard, played, rate) = shaper.levels() else { return log("\(name): nothing") }
            log(String(format: "%@: loudest in %.5f, out %.5f, %+.1f dB, at %.0f Hz", name, heard, played, 20 * log10(played / heard), rate))
        }
        set([-0.2])
        await compare("next to nothing changed")
        set(Array(repeating: -12, count: 10))
        await compare("every band at -12")
        set([-12, -12, -12, -12, -12, -12, 0, 0, 0, 0])
        await compare("low half at -12")
        set(Equalizer.presets[1].gains)
        await compare("Bass")
        music.model.act(.toggle)
        log("paused: gives the sound back \(await until(15) { shaper.state == .off })")
        music.model.act(.toggle)
        log("plays again: takes over \(await until(15) { shaper.state == .shaping })")
        set(Equalizer.presets[1].gains, on: false)
        log("equalizer off: \(shaper.state)")
        music.model.act(.volume(0.3))
        await wait(1)
        log("volume 30%: the site's is \(await music.page.volume() ?? -1)")
        let title = music.model.playback.song?.title
        music.model.act(.next)
        _ = await until(60) { music.model.playback.song?.title != title && music.model.playback.playing && !music.model.playback.ad }
        await wait(2)
        log("another song \(music.model.playback.song?.title != title): the site's is \(await music.page.volume() ?? -1)")
        log("done")
    }

    private static func checkKeys(_ music: Music, minutes: Double, play: Bool) async {
        let begin = Date()
        let clock = Date.FormatStyle(date: .omitted, time: .standard)
        music.look = .card
        music.window.orderOut(nil)
        var songs: [String] = [], before = "", play = play, pauseAt = play ? 68.0 : .infinity
        while Date().timeIntervalSince(begin) < minutes * 60 {
            if play, Date().timeIntervalSince(begin) > 10 { play = false; music.model.act(.toggle) }
            let playback = music.model.playback
            if playback.playing, !playback.ad, playback.position(now: Date()) > pauseAt { pauseAt = .infinity; music.model.act(.toggle) }
            if let title = playback.song?.title, !songs.contains(title) { songs.append(title) }
            let song = playback.song.flatMap { songs.firstIndex(of: $0.title) }.map { "song \($0 + 1)" } ?? "no song"
            let now = "\(song), \(playback.playing ? "playing" : "paused"), ad \(playback.ad), page \(music.page.hasMedia ? "there" : "gone"), keys with \(music.keys.isShown ? "us" : "WebKit")"
            if now != before { print("\(Date().formatted(clock))  \(now), at \(Int(playback.position(now: Date())))") }
            before = now
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static func checkSignIn(_ music: Music, minutes: Double) async {
        let begin = Date()
        func log(_ text: String) {
            print(Date().formatted(date: .omitted, time: .standard) + String(format: "  %5.1f min  ", Date().timeIntervalSince(begin) / 60) + text)
        }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        guard let browser = SignInBrowser.standard else { return log("the default browser isn't one we can copy from") }
        music.look = .card
        music.model.act(.browse)
        await wait(5)
        music.model.act(.signIn)
        await wait(2)
        let offered = music.model.signIn?.profiles ?? []
        log("\(browser.name): \(offered.count) profiles signed in to YouTube, the page signed in: \(await music.page.isSignedIn() ?? false)")
        guard let profile = offered.first(where: { $0.id == "Default" }) ?? offered.first else { return }
        log("macOS gives the key without asking: \(browser.keyWithoutAsking() != nil)")
        music.model.act(.signInCopy(profile.id))
        while music.model.signIn?.copying == true { await wait(0.5) }
        log("copied, signed in: \(await music.page.isSignedIn() ?? false), \(music.model.signIn?.trouble ?? "no trouble")")
        guard music.model.signIn == nil else { return }
        music.model.act(.fold)
        await wait(1)
        music.window.orderOut(nil)
        var asked = 0, yes = 0, before: Bool?, seen = 0
        while Date().timeIntervalSince(begin) < minutes * 60 {
            await wait(30)
            let now = await music.page.isStillSignedIn(), renewals = music.account.renewals
            asked += 1
            if now == true { yes += 1 }
            if now != before || renewals != seen || asked % 60 == 0 {
                log("signed in: \(now.map(String.init) ?? "no answer"), renewals taken over \(renewals), yes \(yes) of \(asked) times")
            }
            before = now
            seen = renewals
        }
        let names = Set(await music.page.cookies().map(\.name))
        music.model.act(.signOut)
        await wait(6)
        log("signed out here: page signed in \(await music.page.isSignedIn() ?? false), cookies left \(await music.page.cookies().count) of \(names.count), "
            + "\(browser.name) still signed in \(browser.signedIn().contains(profile))")
        log("done: yes \(yes) of \(asked) times, renewals \(music.account.renewals)")
    }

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
                + "cover \(music.model.cover != nil), awake \(music.model.awake), trouble \(music.model.trouble?.title ?? "none")"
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
        for theme in [Theme.nord, .named("gruvbox"), .phosphor] {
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
