// Calls (docs/widgets/calls.md): whether a call is on, how long it has run, mute, and what comes next. Who records is the
// Engine's `Microphone`, the events are the clock's, the rules are `CallWatch` and `CallMeetings`; the views are beside this.

import AppKit
import BarModel
import Combine
import Engine
import SwiftUI

final class CallsWidget: Widget {
    struct Running: Equatable {
        var app: CallApp
        var since: Date
    }

    @Published fileprivate(set) var running: Running?
    /// The calendar's meeting this call is.
    @Published fileprivate(set) var meeting: AgendaEvent?
    /// Today's meetings with a link.
    @Published fileprivate(set) var meetings: [AgendaEvent] = []
    @Published fileprivate(set) var access = CalendarReader.Access.allowed
    /// Of the Mac's microphone; nil: it has no switch.
    @Published fileprivate(set) var muted: Bool?
    @Published fileprivate(set) var mutedSince: Date?
    @Published fileprivate(set) var trouble: String?
    /// The person's own call apps, identifier and name.
    @Published private(set) var extra: [String: String]
    @Published private(set) var unmutes: Bool
    /// The apps that could be added. Pictures put made-up ones here.
    var openApps: () -> [(id: String, name: String)] = CallsWidget.regularApps

    private var watch = CallWatch()
    private var kept: String?
    private var mutedByUs = false
    private var timer: Timer?
    private var following: [AnyCancellable] = []

    init(_ host: WidgetHost) {
        let stored = host.defaults.dictionary(forKey: "callsApps") as? [String: String] ?? [:]
        extra = Dictionary(uniqueKeysWithValues: stored.sorted { $0.key < $1.key }.prefix(Self.most).map { ($0.key, String($0.value.prefix(60))) })
        unmutes = host.defaults.object(forKey: "callsUnmutes") as? Bool ?? true
        super.init(.calls, host: host, symbol: "mic.fill")
    }

    private static let most = 30

    // MARK: Running

    override func start() {
        let clock = host.clock
        clock.followsToday(true, for: "calls")
        clock.$today.sink { [weak self] events in MainActor.assumeIsolated { self?.take(events) } }.store(in: &following)
        clock.$access.sink { [weak self] access in MainActor.assumeIsolated { if self?.access != access { self?.access = access } } }.store(in: &following)
        let centre = NSWorkspace.shared.notificationCenter
        centre.publisher(for: NSWorkspace.willSleepNotification).sink { [weak self] _ in MainActor.assumeIsolated { self?.watch.sleep(at: Date()) } }.store(in: &following)
        centre.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in MainActor.assumeIsolated {
            self?.watch.wake(at: Date())
            self?.refresh()
        } }.store(in: &following)
        Microphone.shared.listen(self) { [weak self] in self?.refresh() }
        refresh()
    }

    override func stop() {
        unmute()
        following = []
        Microphone.shared.forget(self)
        host.clock.followsToday(false, for: "calls")
        timer?.invalidate()
        (timer, watch, kept, mutedByUs) = (nil, CallWatch(), nil, false)
        (running, meeting, meetings, muted, mutedSince, trouble) = (nil, nil, [], nil, nil, nil)
        glance = WidgetGlance(symbol: "mic.fill")
    }

    /// The calendar permission may have been given in System Settings meanwhile. This asks for nothing.
    override func opened() { host.clock.reload() }

    override func closed() {
        if trouble != nil { trouble = nil }
    }

    private func take(_ events: [AgendaEvent]) {
        let next = CallMeetings.meetings(events)
        guard next != meetings else { return }
        meetings = next
        refresh()
    }

    /// Looks at who records and what time it is, publishes what changed, and sets the timer for what changes next by itself.
    private func refresh() {
        guard isOn else { return }
        let now = Date(), microphone = Microphone.shared
        watch.update(CallApps.among(microphone.users, extra: extra), at: now)
        var event: AgendaEvent?
        if let call = watch.call {
            // A call that ended and another that began at once.
            if let running, running.app != call.app { kept = nil }
            let found = CallMeetings.follow(kept, app: call.app, since: call.since, resumed: call.resumed, events: meetings, now: now)
            if let restart = found.restart { watch.restart(at: restart) }
            (event, kept) = (found.event, found.event?.id)
        } else if running != nil {
            kept = nil
        }
        let next = watch.call.map { Running(app: $0.app, since: $0.since) }
        if next != running {
            let ended = running != nil
            // Set first: unmuting tells us at once, and this then runs again.
            running = next
            if ended {
                trouble = nil
                unmute()
            }
        }
        if event != meeting { meeting = event }
        hear(microphone.isMuted, now: now)
        say(now: now)
        schedule(now: now)
    }

    private func hear(_ isMuted: Bool?, now: Date) {
        if isMuted != true { mutedByUs = false }
        if isMuted != muted { muted = isMuted }
        let since = isMuted == true ? mutedSince ?? now : nil
        if since != mutedSince { mutedSince = since }
    }

    /// The bar's part and the open tile's width. The timer's digits are the tile's own to move.
    fileprivate func say(now: Date) {
        let symbol = muted == true ? "mic.slash.fill" : "mic.fill"
        let glance = WidgetGlance(symbol: symbol, text: running.map { "\(Int(max(now.timeIntervalSince($0.since), 0) / 60)) min" })
        if glance != self.glance { self.glance = glance }
        let width = running.map { call -> CGFloat in
            let digits = now.timeIntervalSince(call.since) < 3600 ? "00:00" : "0:00:00"
            let fitted = TileLine<EmptyView>.width(digits, muted == true ? "muted" : title, mark: 34, Theme(.named("meniscus"), style: .liquid))
            return max(fitted, 104)
        }
        if width != live { live = width }
    }

    private func schedule(now: Date) {
        timer?.invalidate()
        // In a call the bar counts its minutes, and a meeting may come on.
        let minute = running.map { $0.since.addingTimeInterval((max(now.timeIntervalSince($0.since), 0) / 60).rounded(.down) * 60 + 60) }
        guard let due = [watch.due, minute].compactMap({ $0 }).min() else { return timer = nil }
        timer = Timer.scheduledTimer(withTimeInterval: max(due.timeIntervalSince(now), 0) + 0.05, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 0.1
    }

    /// What the call is called.
    var title: String {
        if let name = meeting?.title, !name.isEmpty { return String(name.prefix(120)) }
        guard let app = running?.app else { return "Calls" }
        return app.isBrowser ? "Call in \(app.name)" : app.name
    }

    // MARK: What the buttons do

    func setMuted(_ on: Bool) {
        guard isOn else { return }
        let did = Microphone.shared.mute(on)
        mutedByUs = on && did
        let trouble = did ? nil : "macOS didn’t let the microphone be \(on ? "muted" : "unmuted")."
        if trouble != self.trouble { self.trouble = trouble }
        refresh()
    }

    /// Ours only, and only if the person wants that.
    private func unmute() {
        guard mutedByUs, unmutes else { return }
        mutedByUs = false
        Microphone.shared.mute(false)
    }

    func showApp() {
        guard let app = running?.app else { return }
        host.closeCard()
        guard let url = NSRunningApplication.runningApplications(withBundleIdentifier: app.id).first?.bundleURL else { return }
        // `activate` alone is ignored from an app that is never in front, as ours is.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    func join(_ event: AgendaEvent) {
        guard let link = event.link else { return }
        host.closeCard()
        NSWorkspace.shared.open(link.url)
        // In the same app the microphone may not pause, so the next meeting is taken at once.
        if let app = running?.app, app.isBrowser || app.service == link.service {
            watch.restart(at: Date())
            kept = event.id
            refresh()
        } else if running == nil {
            kept = event.id
        }
    }

    func openCalendar(_ event: AgendaEvent) {
        host.closeCard()
        CalendarReader.open(event)
    }

    // MARK: Settings

    func add(_ id: String) {
        guard !id.isEmpty, extra.count < Self.most, let app = openApps().first(where: { $0.id == id }) else { return }
        extra[id] = String(app.name.prefix(60))
        host.defaults.set(extra, forKey: "callsApps")
        refresh()
    }

    func remove(_ id: String) {
        extra[id] = nil
        host.defaults.set(extra, forKey: "callsApps")
        refresh()
    }

    func set(unmutes on: Bool) {
        unmutes = on
        host.defaults.set(on, forKey: "callsUnmutes")
    }

    /// Those with an icon at the dock that don't count yet.
    private static func regularApps() -> [(id: String, name: String)] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { app in
            app.bundleIdentifier.map { (id: $0, name: app.localizedName ?? $0) }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Drawing

    override var opensUp: String? { "Open up during a call" }
    override var note: String {
        "Sees which app uses the microphone, and takes the meeting’s name from the calendars under Clock. It hears nothing, and nothing leaves this Mac."
    }

    override func tile(_ look: TileLook) -> AnyView { AnyView(CallsTile(widget: self, look: look)) }
    override func liveTile(_ look: TileLook) -> AnyView { AnyView(CallsLiveTile(widget: self, look: look)) }
    override func card(_ theme: Theme) -> AnyView { AnyView(CallsCard(widget: self, theme: theme)) }
    override func settings(_ theme: Theme) -> AnyView? { AnyView(CallsSettings(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now, today = Calendar.current.startOfDay(for: now)
        func event(_ title: String, _ hour: Int, _ minute: Int, _ minutes: Int, _ link: String, _ colour: UInt32) -> AgendaEvent {
            let start = today.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
            return AgendaEvent(id: title, title: title, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)), color: RGBA(colour), link: MeetingLink.find(in: [link]))
        }
        let zoom = "https://zoom.us/j/0", meet = "https://meet.google.com/abc", teams = "https://teams.microsoft.com/meet/0"
        let standup = event("Standup", 10, 0, 20, zoom, 0xE0662F), review = event("Design review", 11, 0, 45, meet, 0x3E7BFA)
        let weekly = event("Weekly planning", 16, 0, 30, teams, 0x8A56D6), app = CallApps.app("us.zoom.xos")!
        func sample(_ meetings: [AgendaEvent], call: (CallApp, TimeInterval, AgendaEvent?)? = nil, muted: Bool? = false, access: CalendarReader.Access = .allowed) -> Widget {
            let widget = CallsWidget(host)
            widget.openApps = { [("example.lantern", "Lantern"), ("example.quill", "Quill")] }
            widget.extra = ["example.harbour": "Harbour"]
            (widget.meetings, widget.muted, widget.access) = (meetings, muted, access)
            if muted == true { widget.mutedSince = now.addingTimeInterval(-260) }
            if let (app, seconds, event) = call { (widget.running, widget.meeting) = (Running(app: app, since: now.addingTimeInterval(-seconds)), event) }
            widget.say(now: now)
            return widget
        }
        let soon = [event("Standup", 10, 18, 20, zoom, 0xE0662F), review, weekly]
        let late = event("Standup", 9, 45, 20, zoom, 0xE0662F), sync = event("Quick sync", 10, 7, 15, zoom, 0x3E7BFA)
        return [("between", sample(soon)),
                ("call", sample([standup, review, weekly], call: (app, 761, standup))),
                ("muted", sample([standup, review], call: (app, 761, standup), muted: true)),
                ("over", sample([late, sync], call: (app, 1450, late))),
                ("browser, no switch", sample([], call: (CallApps.app("com.apple.Safari")!, 95, nil), muted: nil)),
                ("later", sample([weekly])),
                ("nothing more", sample([])),
                ("not allowed", sample([], access: .unasked))]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let users = Microphone.recording(), extra = CallsWidget(host).extra
        // Listening fills in whether it is muted; we have muted nothing, so forgetting changes nothing.
        let asker = NSObject()
        Microphone.shared.listen(asker) {}
        let canMute = Microphone.shared.isMuted != nil
        Microphone.shared.forget(asker)
        var lines = ["\(users.count) apps record now, \(CallApps.among(users, extra: extra).count) of them count as calls",
                     "the microphone \(canMute ? "can" : "can’t") be muted"]
        let reader = CalendarReader()
        guard reader.access == .allowed else {
            return lines + [reader.access == .borrowed ? "events: not readable from a terminal" : "events: not allowed yet"]
        }
        let now = Date(), start = Calendar.current.startOfDay(for: now), off = Set(host.defaults.stringArray(forKey: "calendarsOff") ?? [])
        let events = await withCheckedContinuation { done in
            reader.events(from: start, to: start.addingTimeInterval(86400), without: off) { done.resume(returning: $0) }
        }
        lines.append("events readable, \(events.count) today, \(CallMeetings.meetings(events).count) of them with a link")
        return lines
    }
}
