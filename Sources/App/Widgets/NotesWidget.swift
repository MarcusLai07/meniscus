// Notes (docs/widgets/notes.md): one note pinned, the latest under it and a new one, asked of the Notes app by script while it
// is open. Its tile says nothing, so it reads only while the card is open.

import AppKit
import BarModel
import Engine
import SwiftUI

final class NotesWidget: Widget {
    @Published private(set) var access: AppAccess?
    @Published private(set) var notes: [NoteItem]?
    @Published private(set) var pinned: String?
    /// The pinned note's text, under its title.
    @Published private(set) var text: String?
    @Published private(set) var isWriting = false
    /// The card opens with a new note begun.
    @Published private(set) var startsNew = false
    @Published var draft = ""
    @Published private(set) var trouble: String?

    private var isSample = false
    /// Which note and which change of it `text` is of.
    private var textOf: (id: String, changed: Date)?
    private var isListing = false
    private var era = 0
    private var jobs: [ScriptJob] = []
    private var timer: Timer?
    private var watching: [NSObjectProtocol] = []

    init(_ host: WidgetHost) {
        super.init(.notes, host: host, symbol: "note.text")
        startsNew = host.defaults.bool(forKey: "notesStartsNew")
    }

    // MARK: Life

    override func start() {
        guard !isSample else { return }
        pinned = host.defaults.string(forKey: "notesPinned")
        watching = OtherApp.watch(NoteScripts.app) { [weak self] in
            if self?.isOpen == true { self?.refresh() }
        }
    }

    override func stop() {
        era += 1
        OtherApp.forget(watching)
        watching = []
        jobs.forEach { $0.cancel() }
        jobs = []
        timer?.invalidate()
        timer = nil
        (access, notes, text, textOf, isWriting, draft, trouble, isListing) = (nil, nil, nil, nil, false, "", nil, false)
    }

    override func opened() {
        guard isOn, !isSample else { return }
        isWriting = startsNew
        timer?.invalidate()
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    override func closed() {
        timer?.invalidate()
        timer = nil
        isWriting = false
    }

    private func run(_ script: String, _ arguments: [String] = [], then: @escaping @MainActor (NotesWidget, Result<String, ScriptFault>) -> Void) {
        guard isOn, !isSample else { return }
        let era = era
        let job = AppScripts.run(script, in: NoteScripts.app, arguments) { [weak self] answer in
            guard let self, era == self.era, self.isOn else { return }
            then(self, answer)
        }
        jobs = jobs.suffix(7) + [job]
    }

    // MARK: Reading

    private func refresh() {
        guard isOn, !isSample, !isListing else { return }
        isListing = true
        run(NoteScripts.list, NoteScripts.binNames) { widget, answer in
            widget.isListing = false
            switch answer {
            case let .success(rows):
                let notes = NoteRules.list(rows, now: Date())
                if widget.access != .allowed { widget.access = .allowed }
                // Times are counted back from now, so they differ by a little from one look to the next.
                if !Self.same(notes, widget.notes) { widget.notes = notes }
                if widget.trouble != nil { widget.trouble = nil }
                widget.readPinned()
            case let .failure(fault): widget.failed(fault)
            }
        }
    }

    private static func same(_ new: [NoteItem], _ old: [NoteItem]?) -> Bool {
        guard let old, new.count == old.count else { return false }
        return zip(new, old).allSatisfy { $0.id == $1.id && $0.name == $1.name && $0.locked == $1.locked && abs($0.changed.timeIntervalSince($1.changed)) < 3 }
    }

    private func failed(_ fault: ScriptFault) {
        if let access = fault.access {
            self.access = access
            (notes, text, textOf, isWriting, trouble) = (nil, nil, nil, false, nil)
        } else {
            trouble = fault.words("Notes")
        }
    }

    var pinnedNote: NoteItem? { notes?.first { $0.id == pinned } }

    private func readPinned() {
        guard isOpen, let note = pinnedNote, !note.locked else {
            (text, textOf) = (nil, nil)
            return
        }
        if let of = textOf, of.id == note.id, abs(of.changed.timeIntervalSince(note.changed)) < 3 { return }
        textOf = (note.id, note.changed)
        run(NoteScripts.body, [note.id]) { widget, answer in
            guard widget.pinned == note.id else { return }
            switch answer {
            case let .success(body): widget.text = NoteRules.under(NoteRules.plain(AppScripting.rows(body).first?.first ?? ""), name: note.name)
            case let .failure(fault):
                widget.textOf = nil
                widget.failed(fault)
            }
        }
    }

    // MARK: Doing

    func allow() {
        let era = era
        AppScripts.ask(NoteScripts.app) { [weak self] in
            if let self, era == self.era { self.refresh() }
        }
    }

    func pin(_ id: String?) {
        (pinned, text, textOf) = (id, nil, nil)
        host.defaults.set(id, forKey: "notesPinned")
        readPinned()
    }

    func write(_ on: Bool) { isWriting = on }

    func show(_ note: NoteItem) {
        run(NoteScripts.show, [note.id]) { widget, answer in
            if case let .failure(fault) = answer { widget.failed(fault) }
        }
        host.closeCard()
    }

    func add() {
        guard let body = NoteRules.html(draft) else { return isWriting = false }
        let typed = draft
        (draft, isWriting) = ("", false)
        run(NoteScripts.add, [body]) { widget, answer in
            if case let .failure(fault) = answer {
                widget.failed(fault)
                // What was typed isn't lost.
                (widget.draft, widget.isWriting) = (typed, fault.access == nil)
            }
            widget.refresh()
        }
    }

    func set(startsNew on: Bool) {
        host.defaults.set(on, forKey: "notesStartsNew")
        startsNew = on
    }

    override var cardTakesKeys: Bool { true }
    override func settings(_ theme: Theme) -> AnyView? { AnyView(NotesSettings(widget: self, theme: theme)) }
    override var note: String { "Asks the Notes app, only while it is open. It needs your yes under Automation. Nothing leaves this Mac." }
    override func card(_ theme: Theme) -> AnyView { AnyView(NotesCard(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now
        let made: [(String, Double, Bool)] = [("Packing list", 86400, false), ("Ideas for the shelf", 3600, false), ("Meeting with Nils", 2 * 86400, false),
                                              ("Books to read", 19 * 86400, false), ("Door codes", 40 * 86400, true), ("Soup", 90 * 86400, false)]
        let notes = made.enumerated().map { NoteItem(id: "\($0.offset)", name: $0.element.0, changed: now.addingTimeInterval(-$0.element.1), locked: $0.element.2) }
            .sorted { $0.changed > $1.changed }
        func sample(access: AppAccess = .allowed, pinned: String? = "0", change: (NotesWidget) -> Void = { _ in }) -> Widget {
            let widget = NotesWidget(host)
            widget.isSample = true
            widget.access = access
            if access == .allowed {
                (widget.notes, widget.pinned) = (notes, pinned)
                if pinned == "0" { widget.text = "Charger, passport, the blue jacket. Ask about the late check-in." }
            }
            change(widget)
            return widget
        }
        return [
            ("pinned", sample()),
            ("new", sample { ($0.isWriting, $0.draft) = (true, "Shopping\nBread and lemons") }),
            ("locked", sample(pinned: "4") { $0.trouble = "Notes is slow to answer." }),
            ("none", sample(pinned: nil) { $0.notes = [] }),
            ("closed", sample(access: .closed)),
            ("ask", sample(access: .ask)),
            ("denied", sample(access: .denied)),
        ]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        var (lines, allowed) = await OtherApp.check(NoteScripts.app)
        guard allowed else { return lines }
        switch await OtherApp.run(NoteScripts.list, in: NoteScripts.app, NoteScripts.binNames) {
        case let .success(rows):
            let notes = NoteRules.list(rows, now: Date())
            lines.append("\(notes.count) notes, \(notes.filter(\.locked).count) locked")
        case let .failure(fault): lines.append(fault.words("Notes"))
        }
        return lines
    }
}

private struct NotesCard: View {
    @ObservedObject var widget: NotesWidget
    var theme: Theme
    @Environment(\.moment) private var moment
    @FocusState private var isTyping: Bool

    private var quiet: Color { Color(theme.secondaryText) }
    private func stamp(_ date: Date) -> String { StampWords.stamp(date, now: moment ?? Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            CardTitle(text: "Notes", theme: theme) {
                if widget.access == .allowed {
                    CardIcon(symbol: widget.isWriting ? "xmark" : "plus", name: widget.isWriting ? "Cancel the new note" : "New note", size: 26, theme: theme) { widget.write(!widget.isWriting) }
                }
            }
            if let trouble = widget.trouble { SettingsAlert(text: trouble, theme: theme).font(theme.font(12.5, .medium)) }
            switch widget.access {
            case .allowed: list
            case let .some(access):
                AppGate(access: access, name: "Notes", symbol: "note.text", reads: "lists your notes and adds what you type", theme: theme,
                        open: { OtherApp.open(NoteScripts.app) }, ask: { widget.allow() })
            case nil: CardNote(symbol: "note.text", text: "Looking…", theme: theme)
            }
        }
    }

    @ViewBuilder private var list: some View {
        if widget.isWriting { composer }
        let notes = widget.notes ?? []
        pinned(notes)
        let latest = NoteRules.latest(notes, pinned: widget.pinned)
        if widget.notes == nil {
            CardNote(symbol: "note.text", text: "Looking…", theme: theme)
        } else if notes.isEmpty {
            CardNote(symbol: "note.text", text: "No notes yet.", theme: theme)
        }
        VStack(spacing: 2) {
            ForEach(latest) { note in
                Button { widget.show(note) } label: {
                    HStack(spacing: 6) {
                        if note.locked { Image(systemName: "lock.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(quiet).accessibilityLabel("Locked") }
                        Text(verbatim: note.name).font(theme.font(13, .semibold)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(stamp(note.changed)).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(quiet).lineLimit(1).fixedSize()
                    }
                    .padding(.horizontal, 4).frame(height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        CardButton(title: "Open Notes", wide: true, theme: theme) {
            OtherApp.open(NoteScripts.app)
            widget.host.closeCard()
        }
    }

    private var composer: some View {
        CardPool(theme: theme) {
            TextField("", text: $widget.draft, prompt: Text("Title, then the note").foregroundStyle(quiet), axis: .vertical)
                .textFieldStyle(.plain).font(theme.font(13, .medium)).lineLimit(3 ... 8).focused($isTyping).onSubmit { widget.add() }
                .onAppear { isTyping = widget.draft.isEmpty }.accessibilityLabel("New note")
            HStack {
                Text("⌥ Return for a new line").font(theme.font(11, .medium)).foregroundStyle(quiet)
                Spacer()
                CardButton(title: "Add", strong: true, theme: theme) { widget.add() }
            }
        }
    }

    @ViewBuilder private func pinned(_ notes: [NoteItem]) -> some View {
        if let note = widget.pinnedNote {
            CardPool(theme: theme, spacing: 5) {
                Button { widget.show(note) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: note.name).font(theme.font(13.5, .bold)).lineLimit(1)
                        if note.locked {
                            Label("Locked. Open it in Notes.", systemImage: "lock.fill").font(theme.font(12.5, .medium)).foregroundStyle(quiet)
                        } else if let text = widget.text, !text.isEmpty {
                            Text(verbatim: text).font(theme.font(13, .medium)).lineLimit(5).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack {
                    choice(notes, "pinned here")
                    Spacer()
                    Text(stamp(note.changed)).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(quiet)
                }
            }
        } else if !notes.isEmpty {
            choice(notes, "Pin a note here").padding(.horizontal, 4)
        }
    }

    /// Which note is pinned: one of the newest.
    private func choice(_ notes: [NoteItem], _ words: String) -> some View {
        Menu {
            ForEach(notes.prefix(30)) { note in
                Toggle(String(note.name.prefix(50)), isOn: Binding(get: { note.id == widget.pinned }, set: { widget.pin($0 ? note.id : nil) }))
            }
            if widget.pinned != nil {
                Divider()
                Button("Pin nothing") { widget.pin(nil) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(words).font(theme.font(11.5, .semibold))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(quiet).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Choose the pinned note")
    }
}

private struct NotesSettings: View {
    @ObservedObject var widget: NotesWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "On the card", theme: theme) {
            SettingsSwitch(label: "Begin a new note on opening", isOn: Binding(get: { widget.startsNew }, set: { widget.set(startsNew: $0) }), theme: theme)
        }
    }
}
