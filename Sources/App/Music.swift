// Runs the YouTube Music widget (docs/MUSIC.md): one page, one window, and two looks. The card
// sits on the desktop and unfolds in place; from the pill in the menu bar the same window opens
// below the bar.

import AppKit
import BarModel
import Combine
import Engine
import SwiftUI

/// The card, and the panel under the pill. It takes the keyboard only when something in it
/// that needs typing is clicked, and never makes us the front app.
final class MusicWindow: NSPanel {
    private let box = FlippedView()
    private let header: HostingView<MusicView>
    private let site = FlippedView()
    private let over: HostingView<MusicOverView>

    init(model: MusicModel) {
        header = HostingView(rootView: MusicView(model: model))
        over = HostingView(rootView: MusicOverView(model: model))
        super.init(contentRect: CGRect(origin: .zero, size: Theme.classic.player.card), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        allowsToolTipsWhenApplicationIsInactive = true
        box.wantsLayer = true
        box.layer?.masksToBounds = true
        box.layer?.cornerCurve = .continuous
        box.layer?.borderWidth = 1
        contentView = box
        header.sizingOptions = []
        header.autoresizingMask = [.width]
        box.addSubview(header)
        box.addSubview(site)
        over.sizingOptions = []
        over.isHidden = true
        box.addSubview(over)
        split(browsing: false)
    }

    /// Escape where the site has no use for it, or ⌘W.
    var onDone: () -> Void = {}
    override func cancelOperation(_: Any?) { onDone() }
    override func performClose(_: Any?) { onDone() }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    /// `browse` and `showCard` put it on every desktop again.
    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        leaveDesktops()
    }

    /// Our controls fill the card, and are a strip above the site while browsing.
    func split(browsing: Bool) {
        let height = browsing ? MusicSize.strip : card
        header.frame = CGRect(x: 0, y: 0, width: box.bounds.width, height: height)
        site.frame = CGRect(x: 0, y: height, width: MusicSize.open.width, height: MusicSize.open.height)
        over.frame = site.frame
    }

    /// Signing in, or the sound, over the site: nothing on it can be clicked meanwhile.
    func cover(_ shown: Bool) { over.isHidden = !shown }

    func take(_ page: NSView) { site.addSubview(page) }

    /// How high the card is in the theme.
    private var card = Theme.classic.player.card.height

    func apply(_ theme: Theme) {
        card = theme.player.card.height
        box.layer?.cornerRadius = theme.player.corner
        box.layer?.backgroundColor = NSColor(theme.panelFill).cgColor
        box.layer?.borderColor = NSColor(theme.playerEdge?.colour ?? theme.pillStroke ?? RGBA(0xFFFFFF, alpha: 0.1)).cgColor
        box.layer?.borderWidth = theme.playerEdge?.width ?? 1
        // Which goes by the corners.
        invalidateShadow()
    }
}

struct MusicOverView: View {
    @ObservedObject var model: MusicModel

    var body: some View {
        if model.signIn != nil { SignInView(model: model) } else if model.soundShown { SoundView(model: model) }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class Music {
    let model = MusicModel()
    var onSettings: () -> Void = {}
    /// The song, its cover or the look changed: the bar lays the pill out again.
    var onPill: () -> Void = {}
    /// Open the panel under the pill, wherever that is.
    var onOpen: () -> Void = {}
    /// The look was chosen in one of its menus: what it is stored as, which may not be where it can show now.
    var onLook: () -> Void = {}

    private let defaults: UserDefaults
    let page: MusicPage
    let window: MusicWindow
    let account: MusicSignIn
    let sound: MusicSound
    let keys = MusicKeys()
    private var covering: AnyCancellable?, troubled: AnyCancellable?
    /// Opened for the sound alone: smaller, and without loading the site.
    private var soundOnly = false
    /// Holds the page while nobody browses: on screen, so it isn't slowed down, but 1×1 and clear.
    private let parking = Tile(level: Int(CGWindowLevelForKey(.desktopWindow)), clickThrough: true)
    private var last: Resume? { didSet { save() } }
    private var place: CardPlace? { didSet { defaults.set(try? JSONEncoder().encode(place), forKey: "musicPlace") } }
    private var sleep: MusicSleep
    private var sleepTimer: Timer?
    private var loadingTimeout: DispatchWorkItem?
    private var coverTask: Task<Void, Never>?
    private let dismissal = Dismissal()
    private var grabbed: (pointer: NSPoint, origin: NSPoint)?
    /// Where the pill is, while its panel is open.
    private var anchor: (pill: CGRect, display: DisplayInfo)?
    private var observers: [NSObjectProtocol] = []

    init(defaults: UserDefaults, trial: Bool = false, trialLevel: Double = 0, sleepAfter: TimeInterval = 600) {
        self.defaults = defaults
        page = MusicPage(trial: trial, trialLevel: trialLevel)
        window = MusicWindow(model: model)
        account = MusicSignIn(defaults: defaults, page: page, model: model)
        sound = MusicSound(defaults: defaults, page: page, model: model)
        sleep = MusicSleep(after: sleepAfter)
        func read<T: Decodable>(_ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        place = read("musicPlace")
        last = read("musicLast")
        model.act = { [weak self] in self?.handle($0) }
        page.holder.frame = CGRect(x: 0, y: 0, width: MusicSize.open.width, height: MusicSize.open.height - MusicSize.strip)
        parking.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        parking.alphaValue = 0
        covering = model.$signIn.combineLatest(model.$soundShown).map { $0 != nil || $1 }.removeDuplicates()
            .sink { [weak self] shown in self?.window.cover(shown) }
        window.onDone = { [weak self] in self?.fold() }
        page.onReport = { [weak self] in self?.heard($0) }
        page.onTrouble = { [weak self] trouble in
            self?.model.trouble = trouble
            if trouble != nil { self?.stopLoading() }
        }
        // It is told before the model has it.
        troubled = model.$trouble.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.onPill() } }
        keys.onPlay = { [weak self] in
            guard let self, !self.model.playback.playing, !self.model.loading else { return }
            self.toggle()
        }
        page.onCrash = { [weak self] in
            guard let self else { return }
            self.rest()
            if self.model.browsing { self.page.openHome() }
        }
        if let last {
            model.playback = Playback(song: last.song, position: last.position)
            loadCover(last.song.cover)
        }
        let centre = NotificationCenter.default
        observers.append(centre.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self.map { $0.model.visible = $0.window.occlusionState.contains(.visible) } }
        })
        observers.append(centre.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settle(animated: false) }
        })
    }

    // MARK: Look and theme

    var look: MusicLook {
        get { model.look }
        set {
            guard newValue != model.look else { return }
            fold(animated: false)
            model.look = newValue
            if newValue == .off {
                rest()
                window.orderOut(nil)
            } else if newValue == .card {
                showCard()
            } else {
                window.orderOut(nil)
            }
            onPill()
            lendKeys()
        }
    }

    var theme: Theme {
        get { model.theme }
        set {
            guard newValue != model.theme || !themed else { return }
            themed = true
            let other = newValue.kit != model.theme.kit
            model.theme = newValue
            window.apply(newValue)
            page.apply(newValue)
            // The card and its cover have another size in the new one.
            guard other else { return }
            if let cover = model.playback.song?.cover { loadCover(cover, again: true) }
            // So has the sound by itself, and the site hasn't.
            guard !model.browsing || soundOnly else { return }
            if look == .card {
                window.split(browsing: model.browsing)
                settle(animated: false)
            } else if anchor != nil {
                hang()
            }
        }
    }

    private var themed = false

    /// Saves where the song is. Called when the app quits.
    func stop() {
        remember()
        sleepTimer?.invalidate()
        account.stop()
        sound.stop()
        keys.stop()
        dismissal.stop()
        page.unload()
    }

    // MARK: What was pressed

    private func handle(_ action: MusicAction) {
        switch action {
        case .toggle: toggle()
        case .next: page.next()
        case .previous: page.previous()
        case let .seek(fraction):
            guard let length = model.playback.song?.length, length > 0 else { return }
            model.playback.position = length * fraction
            model.playback.at = Date()
            page.seek(to: length * fraction)
        case .search:
            browse()
            page.search()
            // Asked for to type in, so the keyboard comes along; the app in front stays in front.
            window.makeKey()
            window.makeFirstResponder(page.web)
        case .browse: model.browsing && look.hangs ? fold() : browse()
        case .fold: fold()
        case let .drag(moved): drag(moved)
        case .drop: drop()
        case let .look(look):
            defaults.set(look.rawValue, forKey: "musicLook")
            self.look = look
            onLook()
        case .reload:
            remember()
            page.unload()
            model.awake = false
            lendKeys()
            page.openHome()
        case .sound: model.soundShown ? closeSound() : openSound()
        case .soundClose: closeSound()
        case let .volume(volume): sound.set(volume: volume)
        case .mute: sound.mute()
        case let .equalizer(equalizer): sound.set(equalizer)
        case .soundPermission:
            if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(pane) }
        case .signIn:
            if soundOnly { fold(animated: false) }
            if look.hangs, !model.browsing { onOpen() } else { browse() }
            if model.browsing { account.offer() }
        case let .signInCopy(profile): account.copy(from: profile)
        case .signInBrowser: account.openBrowser()
        case .signInHere: account.signInHere()
        case .signInCancel: account.cancel()
        case .signOut: _ = account.signOut()
        case .settings: onSettings()
        case .quit: NSApp.terminate(nil)
        }
    }

    private func toggle() {
        model.trouble = nil
        if model.playback.playing {
            page.pause()
            model.playback = model.playback.switched(playing: false, now: Date())
        } else if page.hasMedia {
            page.play()
            model.playback = model.playback.switched(playing: true, now: Date())
        } else if let last {
            park()
            model.loading = true
            let timeout = DispatchWorkItem { [weak self] in
                self?.stopLoading()
                self?.model.trouble = .stuck
            }
            loadingTimeout?.cancel()
            loadingTimeout = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: timeout)
            page.open(last)
        } else if model.browsing, page.hasFailed {
            page.openHome()
        } else {
            browse()
        }
        noteIdle()
    }

    private func stopLoading() {
        loadingTimeout?.cancel()
        loadingTimeout = nil
        model.loading = false
    }

    // MARK: What the page said

    private func heard(_ report: Playback) {
        let before = model.playback
        var next = report
        // A page opened to browse has nothing loaded yet; the last song stays shown.
        if next.song == nil { next.song = before.song }
        if !page.hasMedia, !report.playing { return }
        model.playback = next
        model.awake = page.hasMedia
        if report.playing { stopLoading(); model.trouble = nil }
        if next.song?.cover != before.song?.cover { loadCover(next.song?.cover) }
        if next.song?.title != before.song?.title { onPill() }
        if next.song?.title != before.song?.title || !before.playing, report.playing { sound.songChanged() }
        sound.follow()
        if !report.ad, next.song?.title != last?.song.title || before.playing != report.playing { remember() }
        lendKeys()
        noteIdle()
    }

    /// WebKit answers the media keys for a page with a song in it. Without one, we do.
    private func lendKeys() {
        if page.hasMedia { return keys.step(aside: model.playback.playing) }
        guard look != .off, let last else { return keys.stop() }
        keys.show(Playback(song: last.song, position: last.start), cover: model.cover)
    }

    /// Keeps what plays and where, to come back to it.
    private func remember() {
        guard page.hasMedia, let song = model.playback.song, !model.playback.ad else { return }
        let position = model.playback.position(now: Date())
        if var kept = last, kept.song.title == song.title, kept.song.artist == song.artist {
            kept.song = song
            kept.position = position
            last = kept
        }
        Task {
            guard let found = await page.identity(), model.playback.song?.title == song.title else { return }
            last = Resume(song: song, video: found.video, list: found.list, position: model.playback.position(now: Date()))
        }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(last), forKey: "musicLast") }

    /// `again`: the same one in another size, so the one there is stays if that fails.
    private func loadCover(_ url: URL?, again: Bool = false) {
        coverTask?.cancel()
        guard let url else { return model.cover = nil }
        coverTask = Task {
            let image = await Self.cover(url, pixels: Int(model.theme.player.cover) * 2)
            guard !Task.isCancelled, image != nil || !again else { return }
            model.cover = image
            lendKeys()
        }
    }

    private static let covers = URLSession(configuration: .ephemeral)

    /// Decoded at the size it is drawn, so a large cover doesn't stay in memory.
    private nonisolated static func cover(_ url: URL, pixels: Int) async -> CGImage? {
        guard let (data, _) = try? await covers.data(from: url), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    // MARK: Sleep

    private func noteIdle() {
        sleep.note(busy: !page.isLoaded || model.playback.playing || model.browsing || model.loading, now: Date())
        guard sleepTimer?.fireDate != sleep.due else { return }
        sleepTimer?.invalidate()
        sleepTimer = sleep.due.map { due in
            let timer = Timer(fire: due, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.rest() } }
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    }

    /// Drops the page; the song and its place stay.
    private func rest() {
        let now = model.playback.switched(playing: false, now: Date())
        if var kept = last, page.hasMedia, kept.song.title == now.song?.title {
            kept.position = now.position
            last = kept
        }
        page.unload()
        sound.stop()
        parking.hide()
        stopLoading()
        model.playback = now
        model.awake = false
        lendKeys()
        noteIdle()
    }

    // MARK: Browsing

    /// Opens the panel under the pill, or above the capsule at the dock, or closes it.
    func toggle(under pill: CGRect, on display: DisplayInfo) {
        if model.browsing { return fold() }
        anchor = (pill, display)
        browse()
    }

    /// The pill made way for something while its panel is open: the panel goes along.
    func follow(_ pill: CGRect, on display: DisplayInfo) {
        guard look.hangs, model.browsing, let old = anchor, old.display.id == display.id, old.pill != pill else { return }
        anchor = (pill, display)
        hang()
    }

    /// Under the pill, wherever that is now, and as large as the theme has it.
    private func hang() {
        let frame = Geometry.appKit(panelFrame())
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.duration
            context.timingFunction = Motion.curve
            window.animator().setFrame(frame, display: true)
        }
    }

    private func openSound() {
        if model.browsing { return model.soundShown = true }
        guard look != .off else { return }
        soundOnly = true
        model.soundShown = true
        if look.hangs, anchor == nil { onOpen() } else { browse() }
        if !model.browsing { (soundOnly, model.soundShown) = (false, false) }
    }

    private func closeSound() {
        if soundOnly { return fold() }
        model.soundShown = false
    }

    private func browse() {
        // From the sound alone to the whole site.
        if model.browsing, soundOnly { fold(animated: false) }
        guard !model.browsing, look != .off else { return }
        if look.hangs, anchor == nil { return }
        // Opening the page forgets what was wrong.
        let signedOut = model.trouble == .signedOut
        if !page.isLoaded || page.hasFailed, !soundOnly { page.openHome() }
        model.browsing = true
        window.split(browsing: true)
        window.take(page.holder)
        window.hasShadow = true
        // An ordinary window while it is open, so others can be put in front of it.
        window.level = look == .card ? .normal : NSWindow.Level(rawValue: 26)
        if look.hangs {
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            let frame = panelFrame()
            fit(frame.height)
            window.setFrame(Geometry.appKit(frame), display: true)
            window.split(browsing: true)
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                window.animator().alphaValue = 1
            }
            dismissal.watch(window) { [weak self] in
                MainActor.assumeIsolated {
                    // Signing in happens elsewhere: in the browser, and in macOS's question.
                    guard let self, self.model.signIn == nil else { return }
                    self.fold()
                }
            }
        } else {
            window.orderFrontRegardless()
            settle(animated: true)
        }
        if signedOut, !soundOnly { account.askToRenew() }
        noteIdle()
    }

    func fold(animated: Bool = true) {
        guard model.browsing else { return }
        account.cancel()
        model.browsing = false
        model.soundShown = false
        soundOnly = false
        dismissal.stop()
        window.hasShadow = false
        let wasKey = window.isKeyWindow
        if look == .card {
            window.split(browsing: false)
            settle(animated: animated) { [weak self] in
                guard let self, !self.model.browsing else { return }
                if self.page.isLoaded { self.park() }
                self.lower()
                // Ordering out is what gives the keyboard back to the app in front.
                if wasKey {
                    self.window.orderOut(nil)
                    self.window.joinDesktops()
                    self.window.orderFrontRegardless()
                }
            }
        } else {
            anchor = nil
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = animated ? 0.14 : 0
                window.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.model.browsing else { return }
                    if self.page.isLoaded { self.park() }
                    if self.look != .card { self.window.orderOut(nil) }
                    self.window.alphaValue = 1
                }
            })
        }
        noteIdle()
    }

    private func park() {
        parking.contentView?.addSubview(page.holder)
        page.holder.setFrameOrigin(.zero)
        let corner = NSScreen.screens.first.map { Geometry.global($0.frame) } ?? .zero
        parking.move(to: CGRect(x: corner.minX, y: corner.maxY - 1, width: 1, height: 1), animated: false)
        parking.show()
    }

    // MARK: Where the window goes

    private func showCard() {
        window.alphaValue = 1
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.split(browsing: false)
        settle(animated: false)
        lower()
        window.orderFrontRegardless()
    }

    /// On the desktop: above its icons, below every window.
    private func lower() {
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    /// The dock that is up on a display, which the card keeps above (docs/DOCK.md).
    var dockRoom: (UInt32) -> DockLayout? = { _ in nil }

    /// The dock came, went or changed.
    func dockMoved() { settle(animated: true) }

    private func settle(animated: Bool, done: @escaping () -> Void = {}) {
        guard look == .card, let (screen, place) = home() else { return done() }
        let usable = Dock.clear(Geometry.global(screen.visibleFrame), of: dockRoom(Geometry.id(of: screen)))
        var size = model.browsing ? openSize : model.theme.player.card
        size.height = min(size.height, usable.height - 16)
        if model.browsing { fit(size.height) }
        let frame = Geometry.appKit(CardPlace.frame(x: place.x, y: place.y, size: size, display: Geometry.global(screen.frame), usable: usable))
        guard animated else {
            window.setFrame(frame, display: true)
            return done()
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Motion.duration
            context.timingFunction = Motion.curve
            window.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.window.invalidateShadow()
                done()
            }
        })
    }

    /// The page fills the window under our strip, so its own bar at the bottom stays in view.
    private func fit(_ height: CGFloat) {
        guard !soundOnly else { return }
        page.holder.frame = CGRect(x: 0, y: 0, width: MusicSize.open.width, height: height - MusicSize.strip)
    }

    /// The display the card belongs to, or the main one while that isn't connected.
    private func home() -> (NSScreen, CardPlace)? {
        if let place, let screen = NSScreen.screens.first(where: { $0.uuid == place.display }) { return (screen, place) }
        guard let main = NSScreen.screens.first else { return nil }
        let top = Geometry.global(main.visibleFrame).minY - Geometry.global(main.frame).minY
        return (main, CardPlace(display: main.uuid, x: place?.x ?? 24, y: place?.y ?? top + 24))
    }

    private var openSize: CGSize { soundOnly ? model.theme.player.sound : MusicSize.open }

    private func panelFrame() -> CGRect {
        guard let anchor else { return .zero }
        let display = anchor.display.frame
        let top = anchor.display.barRect.maxY + 6
        if look == .dock {
            // Above the capsule, from its middle, up to the bar at most.
            let bottom = anchor.pill.minY - 8, size = CGSize(width: openSize.width, height: min(openSize.height, bottom - top))
            let x = min(max(anchor.pill.midX - size.width / 2, display.minX + 6), display.maxX - size.width - 6)
            return CGRect(x: x.rounded(), y: (bottom - size.height).rounded(), width: size.width, height: size.height)
        }
        let size = CGSize(width: openSize.width, height: min(openSize.height, display.maxY - top - 16))
        let x = min(max(anchor.pill.minX, display.minX + 6), display.maxX - size.width - 6)
        return CGRect(x: x.rounded(), y: max(top, anchor.pill.maxY + 4), width: size.width, height: size.height)
    }

    /// `moved` counts only at the first call: after that the window, and with it the gesture's
    /// own measure, moves too.
    private func drag(_ moved: CGSize) {
        guard look == .card else { return }
        let pointer = NSEvent.mouseLocation
        if grabbed == nil { grabbed = (NSPoint(x: pointer.x - moved.width, y: pointer.y + moved.height), window.frame.origin) }
        guard let grabbed else { return }
        window.setFrameOrigin(NSPoint(x: grabbed.origin.x + pointer.x - grabbed.pointer.x, y: grabbed.origin.y + pointer.y - grabbed.pointer.y))
    }

    private func drop() {
        guard grabbed != nil else { return }
        grabbed = nil
        let frame = Geometry.global(window.frame)
        guard let screen = NSScreen.screens.first(where: { Geometry.global($0.frame).contains(CGPoint(x: frame.midX, y: frame.minY + 10)) })
            ?? window.screen ?? NSScreen.screens.first else { return }
        let display = Geometry.global(screen.frame)
        place = CardPlace(display: screen.uuid, x: frame.minX - display.minX, y: frame.minY - display.minY)
        settle(animated: true)
    }
}
