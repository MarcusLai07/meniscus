// Follows what the dock shows (docs/DOCK.md): the running apps, and the apps the macOS Dock has pinned, from its settings file
// (research/023 C). It only reads.

import AppKit
import BarModel

public final class DockWatch {
    /// On the main thread, when either changes.
    public var onChange: (_ pinned: [String], _ running: [RunningApp]) -> Void = { _, _ in }
    public private(set) var pinned: [String] = []
    public private(set) var running: [RunningApp] = []

    private var apps: NSKeyValueObservation?
    private var front: NSObjectProtocol?
    /// An app that has finished launching. Not a watch on each app's `isFinishedLaunching`: an app that quit before it was
    /// ready, as Quick Look making a thumbnail does within 50 ms, was freed with the watch still on it, and that crashed us
    /// (2026-12-25).
    private var ready: NSObjectProtocol?
    private var told = false
    /// When each process was first seen, by `systemUptime`. Those already there at the start count as old.
    private var came: [pid_t: TimeInterval] = [:]

    public init() {}

    public func start() {
        guard apps == nil else { return }
        // Changes only on the main run loop, and tells of each app as it appears, before it is ready.
        apps = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.read(all: true) }
        }
        let centre = NSWorkspace.shared.notificationCenter
        front = centre.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.read(all: false)
        }
        // Comes as the app's `isFinishedLaunching` turns true (tried 2026-12-25), and was once seen 23 ms before it (research
        // 023 C), so it is read again a moment later.
        ready = centre.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.read(all: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.read(all: false) }
        }
    }

    public func stop() {
        apps = nil
        for observer in [front, ready].compactMap({ $0 }) { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        (front, ready) = (nil, nil)
        (pinned, running, told, came) = ([], [], false, [:])
    }

    /// Its name and icon; nil when it isn't on this Mac.
    public static func look(_ app: String) -> (name: String, icon: NSImage)? {
        guard let url = url(app) else { return nil }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }

    /// The app's bundle, from its bundle identifier or its path; nil when it isn't on this Mac.
    public static func url(_ app: String) -> URL? {
        let url = app.hasPrefix("/") ? URL(fileURLWithPath: app) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Whether Finder's Empty Trash can be chosen; nil when Finder's menus can't be read. Asks nothing of the person, where
    /// Finder by Apple event would (research/023 C). Off the main thread: an app's menus can take 0.65 s to read.
    public static func trashFull() -> Bool? {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return nil }
        let titles = MenuReader.titles(pid: finder.processIdentifier)
        // The Apple menu, then Finder's own.
        guard titles.count > 1 else { return nil }
        let entries = MenuReader.entries(under: titles[1].element).map(\.entry)
        return DockMenu.emptyTrash(in: entries).map { entries[$0].enabled }
    }

    /// The apps the macOS Dock has pinned, read now from its settings.
    public static func macOSApps() -> [String] {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return DockList.macOSApps(CFPreferencesCopyAppValue("persistent-apps" as CFString, domain))
    }

    /// `all`: the running apps changed, so the pinned list is read again too.
    private func read(all: Bool) {
        let everything = NSWorkspace.shared.runningApplications, uptime = ProcessInfo.processInfo.systemUptime
        came = Dictionary(everything.map { ($0.processIdentifier, came[$0.processIdentifier] ?? (told ? uptime : -.infinity)) }, uniquingKeysWith: min)
        // In front once, it has its tile, and keeps it.
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontmost { came[frontmost] = -.infinity }
        let apps = everything.filter { $0.activationPolicy == .regular }
        let pinned = all ? Self.macOSApps() : self.pinned
        let now = Date()
        let running = apps.compactMap { app -> RunningApp? in
            guard let id = app.bundleIdentifier ?? app.bundleURL?.path else { return nil }
            let opening = Dock.opening(finished: app.isFinishedLaunching, launched: app.launchDate, now: now)
            return RunningApp(id, front: app.processIdentifier == frontmost, opening: opening, isNew: uptime - (came[app.processIdentifier] ?? uptime) < Dock.newFor)
        }
        // An app that never says it has finished stops opening after a while, with nothing else to tell us.
        let unfinished = apps.filter { !$0.isFinishedLaunching }.compactMap(\.launchDate)
        if let after = Dock.openingEnds(launched: unfinished, now: now) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.1) { [weak self] in self?.read(all: false) }
        }
        // Nothing else tells us that one has stayed.
        if let after = apps.compactMap({ came[$0.processIdentifier] }).map({ $0 + Dock.newFor - uptime }).filter({ $0 > 0 }).min() {
            DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.05) { [weak self] in self?.read(all: false) }
        }
        guard !told || pinned != self.pinned || running != self.running else { return }
        (self.pinned, self.running, told) = (pinned, running, true)
        onChange(pinned, running)
    }
}
