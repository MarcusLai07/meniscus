// Mail (docs/widgets/mail.md): what is unread in the inboxes, asked of the Mail app by script while it is open. What it knows is
// `@Published` here; the card is in MailCard.swift, and the scripts and rules in BarModel.

import AppKit
import BarModel
import Engine
import SwiftUI

final class MailWidget: Widget {
    /// The message open in the card. Its text is nil until it is read.
    struct Reading: Equatable {
        var key: MailKey
        var detail: MailDetail
        var date: Date
        var text: String?
    }

    enum Move { case archive, bin }

    /// Rows on a card, and the newest whose sender and subject are read even while it is closed.
    static let rows = 4, known = 8

    @Published private(set) var access: AppAccess?
    @Published private(set) var list: MailList?
    @Published private(set) var details: [MailKey: MailDetail] = [:]
    /// The account whose messages show; nil for all.
    @Published private(set) var filter: String?
    @Published private(set) var reading: Reading?
    /// Archived or binned a moment ago, and not yet moved, so that it can be taken back.
    @Published private(set) var pending: (move: Move, key: MailKey)?
    @Published private(set) var isConfirming = false
    @Published private(set) var trouble: String?
    /// Not published: it moves at every look, and is only read as the card is drawn.
    private(set) var looked: Date?
    @Published var hovered: MailKey?
    /// The new message the tile is open for.
    @Published private(set) var news: MailDetail?
    @Published private(set) var announce = MailAnnounce.nobody
    @Published private(set) var people: [String] = []
    /// Accounts whose unread messages the tile leaves out.
    @Published private(set) var uncounted: Set<String> = []

    private var isSample = false
    private var found = MailNews()
    private var fresh: [MailKey] = []
    private var isListing = false, isDetailing = false
    /// How long the last look at the inboxes took.
    private var took: TimeInterval = 0
    private var tried: Set<MailKey> = []
    /// Moved here, and perhaps still in an answer that was asked for before.
    private var gone: Set<MailKey> = []
    /// Goes up at each stop, so that a late answer changes nothing.
    private var era = 0
    private var jobs: [ScriptJob] = []
    private var timer: Timer?, undoTimer: Timer?, newsTimer: Timer?
    private var watching: [NSObjectProtocol] = []

    init(_ host: WidgetHost) { super.init(.mail, host: host, symbol: "envelope") }

    // MARK: Life

    override func start() {
        readSettings()
        guard !isSample else { return }
        watching = OtherApp.watch(MailScripts.app) { [weak self] in self?.appChanged() }
        pace()
        refresh()
    }

    override func stop() {
        era += 1
        OtherApp.forget(watching)
        watching = []
        jobs.forEach { $0.cancel() }
        jobs = []
        for timer in [timer, undoTimer, newsTimer] { timer?.invalidate() }
        (timer, undoTimer, newsTimer) = (nil, nil, nil)
        // One not yet moved stays where it is.
        (pending, reading, list, details, looked, news, trouble, access) = (nil, nil, nil, [:], nil, nil, nil, nil)
        (found, fresh, tried, gone, filter, isListing, isDetailing, isConfirming) = (MailNews(), [], [], [], nil, false, false, false)
        glance = WidgetGlance(symbol: "envelope")
    }

    override func opened() {
        pace()
        refresh()
        fetchDetails()
    }

    override func closed() {
        commit()
        (reading, isConfirming, hovered) = (nil, false, nil)
        pace()
    }

    private func pace() {
        timer?.invalidate()
        guard isOn, !isSample else { return }
        // Mail is busy while it looks through a large inbox: at most a twentieth of its time goes to us.
        let timer = Timer(timeInterval: max(isOpen ? 20 : 60, took * 20), repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func appChanged() {
        guard isOn else { return }
        refresh()
        // Just opened, it has no inboxes yet.
        let era = era
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            MainActor.assumeIsolated { if let self, era == self.era { self.refresh() } }
        }
    }

    private func run(_ script: String, _ arguments: [String] = [], then: @escaping @MainActor (MailWidget, Result<String, ScriptFault>) -> Void) {
        guard isOn, !isSample else { return }
        let era = era
        let job = AppScripts.run(script, in: MailScripts.app, arguments) { [weak self] answer in
            guard let self, era == self.era, self.isOn else { return }
            then(self, answer)
        }
        jobs = jobs.suffix(7) + [job]
    }

    // MARK: Reading

    private func refresh() {
        guard isOn, !isSample, !isListing else { return }
        isListing = true
        let began = Date()
        run(MailScripts.list) { widget, answer in
            widget.isListing = false
            let took = Date().timeIntervalSince(began)
            if abs(took - widget.took) > 1 {
                widget.took = took
                widget.pace()
            }
            switch answer {
            case let .success(text): widget.take(MailRules.list(text, now: Date()), now: Date())
            case let .failure(fault): widget.failed(fault)
            }
        }
    }

    private func take(_ answer: MailList, now: Date) {
        var next = answer
        gone.formIntersection(next.heads.map(\.key))
        next.heads.removeAll { gone.contains($0.key) }
        // Times are counted back from now, so they differ by a little from one look to the next.
        let before = Dictionary((list?.heads ?? []).map { ($0.key, $0.date) }, uniquingKeysWith: { one, _ in one })
        next.heads = next.heads.map { head in before[head.key].map { abs($0.timeIntervalSince(head.date)) < 30 ? MailHead(head.key, $0) : head } ?? head }
        set(\.access, .allowed)
        set(\.list, next)
        looked = now
        set(\.trouble, next.failed > 0 ? "An account didn’t answer." : nil)
        if let filter, !next.accounts.contains(where: { $0.id == filter }) { self.filter = nil }
        let keys = Set(next.heads.map(\.key))
        set(\.details, details.filter { keys.contains($0.key) })
        fresh = found.take(next.heads, now: now).map(\.key)
        tried = []
        say()
        fetchDetails()
    }

    private func failed(_ fault: ScriptFault) {
        if let access = fault.access {
            // What can't be asked isn't guessed at.
            set(\.access, access)
            set(\.list, nil)
            set(\.details, [:])
            (reading, pending, isConfirming, trouble) = (nil, nil, false, nil)
        } else {
            set(\.trouble, fault.words("Mail"))
        }
        say()
    }

    /// Who and what, only for what will show: the newest, the new, and with the card open the first lines of its rows.
    private func fetchDetails() {
        guard isOn, !isSample, !isDetailing, let list else { return }
        var wanted: [(key: MailKey, preview: Bool)] = []
        if isOpen {
            wanted = shown.prefix(Self.rows).filter { details[$0.key]?.preview == nil }.map { ($0.key, true) }
        }
        let others = fresh.prefix(3) + list.heads.prefix(Self.known).map(\.key)
        for key in others where details[key] == nil && !wanted.contains(where: { $0.key == key }) { wanted.append((key, false)) }
        wanted.removeAll { tried.contains($0.key) }
        guard !wanted.isEmpty else { return announceNew() }
        tried.formUnion(wanted.map(\.key))
        isDetailing = true
        run(MailScripts.details, wanted.flatMap { [$0.key.account, "\($0.key.id)", $0.preview ? "1" : "0"] }) { widget, answer in
            widget.isDetailing = false
            switch answer {
            case let .success(text):
                var next = widget.details
                for (key, detail) in MailRules.details(text) {
                    var one = detail
                    one.preview = detail.preview ?? next[key]?.preview
                    next[key] = one
                }
                widget.set(\.details, next)
                widget.announceNew()
                // The card may have opened meanwhile.
                widget.fetchDetails()
            case let .failure(fault): widget.failed(fault)
            }
        }
    }

    private func announceNew() {
        guard let key = fresh.first(where: { details[$0].map { announce.wants($0.address, people: people) } == true }), let detail = details[key] else { return }
        fresh = []
        news = detail
        say()
        newsTimer?.invalidate()
        newsTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            self?.news = nil
            self?.say()
        } }
    }

    // MARK: What shows

    private var unread: [MailHead] { (list?.heads ?? []).filter { $0.key != pending?.key } }
    var shown: [MailHead] { unread.filter { filter == nil || $0.key.account == filter } }
    var count: Int { unread.count }
    func count(in account: String) -> Int { unread.filter { $0.key.account == account }.count }
    func account(_ id: String) -> MailAccount? { list?.accounts.first { $0.id == id } }

    override func faceChanged() { say() }

    private func say() {
        let badge = face == "icon" ? nil : MailRules.badge(unread.filter { !uncounted.contains($0.key.account) }.count)
        let text = news.map { String("\($0.name): \($0.subject)".prefix(28)) } ?? badge
        set(\.badge, badge)
        set(\.glance, WidgetGlance(symbol: "envelope", text: text))
        set(\.live, news.map { min(max((max(Theme.classic.width(of: $0.name, 13), Theme.classic.width(of: $0.subject, 11)) * 1.15 + 56).rounded(.up), 110), 170) })
    }

    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<MailWidget, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: Doing

    func allow() {
        let era = era
        AppScripts.ask(MailScripts.app) { [weak self] in
            if let self, era == self.era { self.refresh() }
        }
    }

    func choose(account: String?) {
        (filter, isConfirming) = (account, false)
        fetchDetails()
    }

    func open(_ head: MailHead) {
        guard let detail = details[head.key] else { return }
        (isConfirming, hovered) = (false, nil)
        reading = Reading(key: head.key, detail: detail, date: head.date)
        run(MailScripts.open, [head.key.account, "\(head.key.id)"]) { widget, answer in
            switch answer {
            case let .success(text):
                if widget.reading?.key == head.key { widget.reading?.text = MailRules.body(AppScripting.rows(text).first?.first ?? "") }
                // It is read now.
                widget.remove([head.key])
            case let .failure(fault):
                widget.failed(fault)
                if widget.reading?.key == head.key { widget.reading?.text = fault.words("Mail") }
            }
        }
    }

    func back() {
        reading = nil
        fetchDetails()
    }

    func reply() {
        guard let key = reading?.key else { return }
        run(MailScripts.reply, [key.account, "\(key.id)"]) { widget, answer in
            if case let .failure(fault) = answer { widget.failed(fault) }
        }
        host.closeCard()
    }

    func markUnread() {
        guard let key = reading?.key else { return }
        run(MailScripts.unread, [key.account, "\(key.id)"]) { widget, answer in
            if case let .failure(fault) = answer { widget.failed(fault) }
            widget.refresh()
        }
        // Opening it took it off the list; unread again, it belongs there.
        gone.remove(key)
        back()
    }

    func can(_ move: Move, _ key: MailKey) -> Bool {
        let account = account(key.account)
        return move == .archive ? account?.archive != nil : account?.bin != nil
    }

    /// Moves it in a few seconds, or as the card closes: until then Undo only has to forget it.
    func move(_ move: Move, _ key: MailKey) {
        guard can(move, key) else { return }
        commit()
        (pending, reading, hovered, isConfirming) = ((move, key), nil, nil, false)
        say()
        fetchDetails()
        undoTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.commit() } }
    }

    func undo() {
        undoTimer?.invalidate()
        pending = nil
        say()
    }

    private func commit() {
        undoTimer?.invalidate()
        guard let (move, key) = pending else { return }
        pending = nil
        guard let account = account(key.account) else { return }
        let id = [key.account, "\(key.id)"]
        let (script, arguments): (String, [String])
        switch move {
        case .archive:
            guard let box = account.archive else { return }
            (script, arguments) = (MailScripts.move, id + [box])
        case .bin:
            switch account.bin {
            case let .mailbox(box): (script, arguments) = (MailScripts.move, id + [box])
            case .delete: (script, arguments) = (MailScripts.delete, id)
            case nil: return
            }
        }
        remove([key])
        run(script, arguments) { widget, answer in
            guard case let .failure(fault) = answer else { return }
            widget.gone.remove(key)
            widget.failed(fault)
            // One that was slow may still have gone: the next look tells.
            if fault.access == nil, fault != .slow { widget.trouble = "Couldn’t move it. It is still in your inbox." }
            widget.refresh()
        }
    }

    private func remove(_ keys: [MailKey]) {
        gone.formUnion(keys)
        list?.heads.removeAll { keys.contains($0.key) }
        say()
    }

    /// The first click asks once more; the second does it, and leaves what came since.
    func readAll() {
        guard !shown.isEmpty else { return }
        guard isConfirming else { return isConfirming = true }
        isConfirming = false
        let marked = shown, accounts = Array(Set(marked.map(\.key.account))).sorted()
        let ago = max(Date().timeIntervalSince(marked[0].date), 0)
        run(MailScripts.readAll, ["\(Int(ago.rounded(.down)) - 1)"] + accounts) { widget, answer in
            if case let .failure(fault) = answer {
                widget.gone.subtract(marked.map(\.key))
                widget.failed(fault)
            }
            widget.refresh()
        }
        remove(marked.map(\.key))
    }

    // MARK: Settings

    private func readSettings() {
        set(\.uncounted, Set(host.defaults.stringArray(forKey: "mailUncounted") ?? []))
        set(\.people, Array((host.defaults.stringArray(forKey: "mailPeople") ?? []).prefix(50)))
        set(\.announce, MailAnnounce.chosen(host.defaults.string(forKey: "mailLive"), people: people))
    }

    func set(_ account: String, counted: Bool) {
        host.defaults.set((counted ? uncounted.subtracting([account]) : uncounted.union([account])).sorted(), forKey: "mailUncounted")
        readSettings()
        say()
    }

    func set(announce: MailAnnounce) {
        host.defaults.set(announce.rawValue, forKey: "mailLive")
        readSettings()
    }

    func set(people: [String]) {
        host.defaults.set(people, forKey: "mailPeople")
        readSettings()
    }

    override var opensUp: String? { "Open up for a new message" }
    override var note: String { "Asks the Mail app, only while it is open. It needs your yes under Automation. Nothing leaves this Mac." }
    override func settings(_ theme: Theme) -> AnyView? { AnyView(MailSettings(widget: self, theme: theme)) }

    // MARK: Drawing

    override func liveTile(_ look: TileLook) -> AnyView {
        guard let news else { return tile(look) }
        return AnyView(TileLine(title: news.name, line: news.subject, look: look) {
            MailMark(detail: news, size: look.size(28), theme: look.theme)
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(MailCard(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now
        let accounts = [MailAccount(id: "w", name: "Work", archive: "Archive", bin: .delete), MailAccount(id: "h", name: "Home", archive: "Archive", bin: .delete)]
        let made: [(String, String, String, String, Double)] = [
            ("w", "Vera Holm", "Contract, page 4", "Could you look at the second clause before we send it back? I think the date is still the old one.", 600),
            ("h", "Nils Arden", "Photos from Saturday", "Here are the ones that came out well, the rest are too dark to keep.", 4000),
            ("w", "Harbour Books", "Your order is on its way", "It should reach you on Thursday.", 7200),
            ("w", "Mira Stone", "Lunch next week?", "Tuesday or Wednesday suits me.", 90000),
            ("h", "The Garden Club", "Seed swap", "Bring what you have.", 200_000),
            ("w", "Otto Brandt", "Minutes", "Attached.", 300_000),
        ]
        func sample(access: AppAccess = .allowed, unread: Int = 6, change: (MailWidget) -> Void = { _ in }) -> Widget {
            let widget = MailWidget(host)
            widget.isSample = true
            widget.access = access
            if access == .allowed {
                var list = MailList()
                list.accounts = accounts
                for (index, one) in made.prefix(unread).enumerated() {
                    let head = MailHead(MailKey(one.0, index + 1), now.addingTimeInterval(-one.4))
                    list.heads.append(head)
                    widget.details[head.key] = MailDetail(name: one.1, address: "\(index)@example.org", subject: one.2, preview: one.3)
                }
                widget.list = list
                widget.looked = now.addingTimeInterval(-60)
            }
            change(widget)
            widget.say()
            return widget
        }
        let text = "Could you look at the second clause before we send it back? I think the date is still the old one.\n\nIf it is, change it to the 30th and I will sign today."
        func open(_ widget: MailWidget, _ text: String) {
            let head = widget.shown[0]
            widget.reading = Reading(key: head.key, detail: widget.details[head.key]!, date: head.date, text: text)
        }
        return [
            ("unread", sample { $0.hovered = MailKey("h", 2) }),
            ("message", sample { open($0, text) }),
            ("long", sample { open($0, Array(repeating: text, count: 8).joined(separator: "\n\n")) }),
            ("nothing", sample(unread: 0)),
            ("closed", sample(access: .closed)),
            ("ask", sample(access: .ask)),
            ("denied", sample(access: .denied)),
            ("slow", sample(unread: 3) {
                ($0.trouble, $0.isConfirming) = ("Mail is slow to answer.", true)
                $0.pending = (.archive, MailKey("w", 3))
            }),
            ("new", sample(unread: 3) {
                $0.news = $0.details[MailKey("w", 1)]
            }),
        ]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        var (lines, allowed) = await OtherApp.check(MailScripts.app)
        guard allowed else { return lines }
        switch await OtherApp.run(MailScripts.list, in: MailScripts.app) {
        case let .success(text):
            let list = MailRules.list(text, now: Date())
            lines.append("\(list.accounts.count) accounts, \(list.heads.count) unread, \(list.accounts.filter { $0.archive != nil }.count) with an archive, \(list.accounts.filter { $0.bin != nil }.count) with a bin, \(list.failed) didn’t answer")
        case let .failure(fault): lines.append(fault.words("Mail"))
        }
        return lines
    }
}
