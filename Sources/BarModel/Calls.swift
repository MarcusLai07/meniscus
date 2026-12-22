// What the Calls widget works out from who uses the microphone and what the calendar says (docs/widgets/calls.md): which apps
// make a call, when one begins and ends, which meeting it is, and the words for it. Pure: the time is passed in.

import Foundation

/// An app whose recording is a call.
public struct CallApp: Hashable, Sendable {
    /// Its bundle identifier, to bring it forward: a helper's is its app's.
    public var id: String
    public var name: String
    /// What the links to its meetings call themselves.
    public var service: String?
    public var isBrowser: Bool

    public init(id: String, name: String, service: String? = nil, isBrowser: Bool = false) {
        (self.id, self.name, self.service, self.isBrowser) = (id, name, service, isBrowser)
    }
}

public enum CallApps {
    /// Each with the identifiers it records under, which also cover what begins with one and a dot.
    private static let known: [(records: [String], app: CallApp)] = [
        (["us.zoom"], CallApp(id: "us.zoom.xos", name: "Zoom", service: "Zoom")),
        (["com.microsoft.teams2"], CallApp(id: "com.microsoft.teams2", name: "Teams", service: "Teams")),
        (["com.microsoft.teams"], CallApp(id: "com.microsoft.teams", name: "Teams", service: "Teams")),
        (["Cisco-Systems.Spark", "com.cisco.webexmeetingsapp", "com.webex.meetingmanager"], CallApp(id: "Cisco-Systems.Spark", name: "Webex", service: "Webex")),
        // Its sound runs in processes of macOS's own, which phone calls taken on the Mac use too.
        (["com.apple.FaceTime", "com.apple.avconferenced", "com.apple.TelephonyUtilities"], CallApp(id: "com.apple.FaceTime", name: "FaceTime", service: "FaceTime")),
        (["com.tinyspeck.slackmacgap"], CallApp(id: "com.tinyspeck.slackmacgap", name: "Slack", service: "Slack")),
        (["com.hnc.Discord"], CallApp(id: "com.hnc.Discord", name: "Discord")),
        (["com.hnc.DiscordPTB"], CallApp(id: "com.hnc.DiscordPTB", name: "Discord")),
        (["com.hnc.DiscordCanary"], CallApp(id: "com.hnc.DiscordCanary", name: "Discord")),
        (["net.whatsapp.WhatsApp"], CallApp(id: "net.whatsapp.WhatsApp", name: "WhatsApp")),
        (["org.whispersystems.signal-desktop"], CallApp(id: "org.whispersystems.signal-desktop", name: "Signal")),
        (["ru.keepcoder.Telegram"], CallApp(id: "ru.keepcoder.Telegram", name: "Telegram")),
        (["org.telegram.desktop"], CallApp(id: "org.telegram.desktop", name: "Telegram")),
        (["com.skype.skype"], CallApp(id: "com.skype.skype", name: "Skype")),
        (["com.logmein.GoToMeeting"], CallApp(id: "com.logmein.GoToMeeting", name: "GoToMeeting")),
        (["org.jitsi.jitsi-meet"], CallApp(id: "org.jitsi.jitsi-meet", name: "Jitsi", service: "Jitsi")),
    ] + browsers.map { ($0.records, CallApp(id: $0.id, name: $0.name, isBrowser: true)) }

    private static let browsers: [(records: [String], id: String, name: String)] = [
        // WebKit's own process records for Safari, and for any app that shows a web page with it.
        (["com.apple.Safari", "com.apple.WebKit.GPU"], "com.apple.Safari", "Safari"),
        (["com.apple.SafariTechnologyPreview"], "com.apple.SafariTechnologyPreview", "Safari"),
        (["com.google.Chrome"], "com.google.Chrome", "Chrome"),
        (["org.chromium.Chromium"], "org.chromium.Chromium", "Chromium"),
        (["company.thebrowser.Browser"], "company.thebrowser.Browser", "Arc"),
        (["company.thebrowser.dia"], "company.thebrowser.dia", "Dia"),
        (["com.microsoft.edgemac"], "com.microsoft.edgemac", "Edge"),
        (["com.brave.Browser"], "com.brave.Browser", "Brave"),
        (["org.mozilla.firefox", "org.mozilla.plugincontainer"], "org.mozilla.firefox", "Firefox"),
        (["app.zen-browser.zen"], "app.zen-browser.zen", "Zen"),
        (["com.operasoftware.Opera"], "com.operasoftware.Opera", "Opera"),
        (["com.vivaldi.Vivaldi"], "com.vivaldi.Vivaldi", "Vivaldi"),
        (["com.kagi.kagimacOS"], "com.kagi.kagimacOS", "Orion"),
    ]

    private static func covers(_ one: String, _ bundle: String) -> Bool { bundle == one || bundle.hasPrefix(one + ".") }

    /// Nil: its recording is no call. `extra` are the person's own, identifier and name.
    public static func app(_ bundle: String, extra: [String: String] = [:]) -> CallApp? {
        if let found = known.first(where: { $0.records.contains { covers($0, bundle) } }) { return found.app }
        return extra.keys.sorted().first { covers($0, bundle) }.map { CallApp(id: $0, name: extra[$0] ?? $0) }
    }

    /// The call apps among those that record, each once, a browser after the others.
    public static func among(_ users: Set<String>, extra: [String: String] = [:]) -> [CallApp] {
        Set(users.compactMap { app($0, extra: extra) }).sorted { ($0.isBrowser ? 1 : 0, $0.id) < ($1.isBrowser ? 1 : 0, $1.id) }
    }
}

/// When a call begins and ends: apps let go of the microphone for a moment.
public struct CallWatch: Sendable {
    public static let begins: TimeInterval = 3, ends: TimeInterval = 10

    public struct Call: Equatable, Sendable {
        public var app: CallApp
        public var since: Date
        /// Since when it hasn't recorded.
        public var quiet: Date?
        /// When it last came back after letting go.
        public var resumed: Date?
    }

    public private(set) var call: Call?
    private var starting: [CallApp: Date] = [:]
    private var slept: Date?

    public init() {}

    /// `apps` are those that record now, the preferred first.
    public mutating func update(_ apps: [CallApp], at now: Date) {
        starting = starting.filter { apps.contains($0.key) }
        if var current = call {
            let over = current.quiet.map { now.timeIntervalSince($0) >= Self.ends } ?? false
            if over {
                call = nil
            } else if apps.contains(current.app) {
                if current.quiet != nil { (current.quiet, current.resumed) = (nil, now) }
                call = current
            } else if current.quiet == nil {
                current.quiet = now
                call = current
            }
        }
        for app in apps where app != call?.app && starting[app] == nil { starting[app] = now }
        guard call == nil else { return }
        // The first of the preferred that has recorded long enough.
        let ready = apps.compactMap { app in starting[app].map { (app: app, since: $0) } }.filter { now.timeIntervalSince($0.since) >= Self.begins }
        if let first = ready.min(by: { ($0.app.isBrowser ? 1 : 0, $0.since) < ($1.app.isBrowser ? 1 : 0, $1.since) }) {
            call = Call(app: first.app, since: first.since)
            starting[first.app] = nil
        }
    }

    /// When `update` would change something though the same apps record.
    public var due: Date? {
        if let call { return call.quiet.map { $0.addingTimeInterval(Self.ends) } }
        return starting.values.min().map { $0.addingTimeInterval(Self.begins) }
    }

    /// Another meeting in the same app: the timer starts again.
    public mutating func restart(at now: Date) {
        call?.since = now
        call?.resumed = nil
    }

    public mutating func sleep(at now: Date) { slept = now }

    /// A call doesn't outlast a sleep longer than a pause may be.
    public mutating func wake(at now: Date) {
        if let slept, now.timeIntervalSince(slept) >= Self.ends { (call, starting) = (nil, [:]) }
        slept = nil
    }
}

public enum CallMeetings {
    /// How early one can be in a meeting.
    static let early: TimeInterval = 300

    /// Its meetings have a time and a link.
    public static func meetings(_ events: [AgendaEvent]) -> [AgendaEvent] {
        events.filter { !$0.allDay && $0.link != nil }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    static func fits(_ event: AgendaEvent, _ app: CallApp) -> Bool {
        guard !event.allDay, let link = event.link else { return false }
        return app.isBrowser || link.service == app.service
    }

    /// The meeting that is on: one that has time left, or else one about to begin, or else one about to end.
    public static func pick(for app: CallApp, events: [AgendaEvent], now: Date) -> AgendaEvent? {
        func rank(_ event: AgendaEvent) -> (Int, TimeInterval) {
            if event.start > now { return (1, event.start.timeIntervalSince(now)) }
            return (event.end.timeIntervalSince(now) > early ? 0 : 2, now.timeIntervalSince(event.start))
        }
        return events.filter { fits($0, app) && $0.start.timeIntervalSince(now) <= early && $0.end > now }.min { rank($0) < rank($1) }
    }

    /// The meeting a call keeps, also while it runs over. It moves on only where it paused after its meeting ended and a later
    /// one is on; `restart` says so, for the timer.
    public static func follow(_ kept: String?, app: CallApp, since: Date, resumed: Date?, events: [AgendaEvent], now: Date) -> (event: AgendaEvent?, restart: Date?) {
        guard let old = events.first(where: { $0.id == kept && fits($0, app) && $0.end > since }) else { return (pick(for: app, events: events, now: now), nil) }
        if let resumed, old.end <= resumed, let next = pick(for: app, events: events, now: now), next.start > old.start { return (next, resumed) }
        return (old, nil)
    }
}

public enum CallWords {
    /// "12:41", or "1:02:03".
    public static func timer(_ seconds: TimeInterval) -> String {
        let all = Int(max(seconds, 0)), minutes = all / 60 % 60, rest = String(format: "%02d", all % 60)
        return all < 3600 ? "\(minutes):\(rest)" : "\(all / 3600):\(String(format: "%02d", minutes)):\(rest)"
    }

    /// "20 min", "1 h", "1 h 30 min".
    public static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(seconds, 0) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// "of 20 min", or by how much it is over.
    public static func scheduled(start: Date, end: Date, now: Date) -> String {
        let over = Int(now.timeIntervalSince(end) / 60)
        return over >= 1 ? "\(length(TimeInterval(over * 60))) over" : "of \(length(end.timeIntervalSince(start)))"
    }

    /// How much of the scheduled time is gone, 0 to 1.
    public static func gone(start: Date, end: Date, now: Date) -> Double {
        let all = end.timeIntervalSince(start)
        guard all > 0 else { return now >= end ? 1 : 0 }
        return min(max(now.timeIntervalSince(start) / all, 0), 1)
    }

    public static func clock(_ date: Date, locale: Locale = .current, zone: TimeZone = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: zone).hour().minute())
    }

    /// "10:00, in 9 min", "10:00, started 2 min ago", "11:00 to 11:45".
    public static func row(start: Date, end: Date, now: Date, locale: Locale = .current, zone: TimeZone = .current) -> String {
        let from = clock(start, locale: locale, zone: zone), to = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if start <= now {
            let ago = Int(now.timeIntervalSince(start) / 60)
            return ago < 1 ? "\(from), starting now" : "\(from), started \(length(TimeInterval(ago * 60))) ago"
        }
        return to <= 60 ? "\(from), in \(to) min" : "\(from) to \(clock(end, locale: locale, zone: zone))"
    }

    /// Join is there from ten minutes before until the end.
    public static func canJoin(start: Date, end: Date, now: Date) -> Bool { start.timeIntervalSince(now) <= 600 && end > now }

    public enum Next: Equatable, Sendable {
        case minutes(Int)
        /// It began a moment ago.
        case now(Date)
        /// More than an hour off.
        case at(Date)
        case none
    }

    /// For the quiet tile: the next meeting today.
    public static func next(_ meetings: [AgendaEvent], now: Date, calendar: Calendar = .current) -> Next {
        if let begun = meetings.last(where: { $0.start <= now && now.timeIntervalSince($0.start) < 600 && $0.end > now }) { return .now(begun.start) }
        guard let next = meetings.first(where: { $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }) else { return .none }
        let minutes = Int((next.start.timeIntervalSince(now) / 60).rounded(.up))
        return minutes <= 60 ? .minutes(minutes) : .at(next.start)
    }

    /// Those of today that aren't over.
    public static func coming(_ meetings: [AgendaEvent], now: Date, calendar: Calendar = .current) -> [AgendaEvent] {
        guard let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [] }
        return meetings.filter { $0.end > now && $0.start < midnight }
    }

    /// The service as a row's end says it.
    public static func short(_ service: String) -> String { service == "Google Meet" ? "Meet" : service }
}
