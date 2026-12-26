// Developer and agents (docs/widgets/agents.md): Claude Code's questions, answered here or left to it, what is running, how
// much of Claude is used, and what waits on the person. Its card is in `AgentsCard.swift`.

import AppKit
import BarModel
import Engine
import SwiftUI

final class AgentsWidget: Widget {
    enum Page: Hashable { case asks, running, usage, github, connect, shell }

    /// The parts that can be left off the card.
    enum Part: String, CaseIterable {
        case sessions = "agentsHideSessions", builds = "agentsHideBuilds", commands = "agentsHideCommands", usage = "agentsHideUsage"

        var label: String {
            switch self {
            case .sessions: "Claude Code’s sessions"
            case .builds: "Xcode’s builds"
            case .commands: "Long commands"
            case .usage: "Usage"
            }
        }
    }

    @Published fileprivate(set) var state = AgentState()
    @Published fileprivate(set) var builds: [BuildResult] = []
    /// Nil until GitHub has answered.
    @Published fileprivate(set) var pulls: [PullRequest]?
    @Published fileprivate(set) var accounts: [String] = []
    @Published fileprivate(set) var gitHubTrouble: String?
    @Published private(set) var settingsFile = AgentFiles.Settings(connection: .none, hooksAreOff: false, isMissing: false)
    /// What went wrong with the socket or with a click.
    @Published private(set) var trouble: String?
    @Published var page = Page.running { didSet { if page != oldValue { disarm() } } }
    /// A question that went while the pointer was on it stays in sight, so that the next one doesn't slip under a click.
    @Published var held: AgentQuestion?
    /// The question whose buttons work by now.
    @Published fileprivate(set) var armed: Int?
    /// Turns with every switch of its own settings.
    @Published private var changes = 0
    @Published fileprivate(set) var now = Date()

    fileprivate(set) var paths = AgentPaths(home: NSHomeDirectory())
    /// Made up, for a picture: nothing is read or written.
    fileprivate var isSample = false
    var isPointerOver = false { didSet { if !isPointerOver, held != nil { held = nil } } }

    private var bridge: AgentBridge?
    private var watch: BuildWatch?
    private var gitHub: GitHubCLI?
    private var ticking: Task<Void, Never>?
    private var asking: Task<Void, Never>?
    private var guardian = AnswerGuard()
    /// What the file last said. Only a change in it counts, as the status line may have said something newer since.
    private var filed: AgentUsage?

    init(_ host: WidgetHost) { super.init(.agents, host: host, symbol: "terminal") }

    // MARK: Its own settings

    /// Its socket is up, so what connecting writes would be heard.
    var canConnect: Bool { isOn || isSample }

    func shows(_ part: Part) -> Bool { !host.defaults.bool(forKey: part.rawValue) }

    func set(_ part: Part, shown: Bool) {
        host.defaults.set(!shown, forKey: part.rawValue)
        changes += 1
        follow()
        say()
    }

    var isGitHubOn: Bool {
        get { host.defaults.bool(forKey: "agentsGitHub") }
        set {
            host.defaults.set(newValue, forKey: "agentsGitHub")
            changes += 1
            askGitHub()
            say()
        }
    }

    /// Empty: whichever `gh` itself uses.
    var account: String {
        get { host.defaults.string(forKey: "agentsGitHubAccount") ?? "" }
        set {
            host.defaults.set(newValue, forKey: "agentsGitHubAccount")
            changes += 1
            askGitHub()
        }
    }

    // MARK: Running

    override func start() {
        guard !isSample else { return }
        do {
            try AgentFiles.prepare(paths)
            let bridge = AgentBridge(path: paths.socket, hear: { [weak self] in self?.hear($0) }, gone: { [weak self] id in self?.change { $0.answered(id, now: Date()) } })
            try bridge.start()
            self.bridge = bridge
            trouble = nil
        } catch {
            trouble = error.localizedDescription
        }
        lookAtSettings()
        readUsage()
        follow()
        askGitHub()
        tick()
    }

    override func stop() {
        // Closed without a word: Claude Code asks by itself.
        bridge?.stop()
        watch?.stop()
        gitHub?.cancel()
        ticking?.cancel()
        asking?.cancel()
        (bridge, watch, gitHub, ticking, asking) = (nil, nil, nil, nil, nil)
        (state, builds, pulls, accounts, gitHubTrouble, held, armed, trouble, filed) = (AgentState(), [], nil, [], nil, nil, nil, nil, nil)
        guardian.hide()
    }

    override func opened() {
        now = Date()
        lookAtSettings()
        readUsage()
        page = !state.questions.isEmpty ? .asks : .running
        follow()
        tick()
    }

    override func closed() {
        (held, isPointerOver) = (nil, false)
        disarm()
        follow()
        tick()
    }

    /// Xcode's lists are watched only while a part asks for them.
    private func follow() {
        guard isOn, !isSample else { return }
        if !shows(.builds) {
            watch?.stop()
            (watch, builds) = (nil, [])
            return
        }
        if watch == nil {
            watch = BuildWatch(folder: paths.derivedData) { [weak self] builds in
                guard let self, isOn else { return }
                self.builds = builds
            }
        }
        watch?.start(every: isOpen ? 4 : 20)
    }

    /// Lets old things go, and keeps "4 min" true while it is looked at.
    private func tick() {
        ticking?.cancel()
        guard isOn, !isSample else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                let open = self?.isOpen ?? false
                try? await Task.sleep(for: .seconds(open ? 5 : 30))
                guard !Task.isCancelled, let self, isOn else { return }
                change { state in
                    let gone = state.expire(now: Date())
                    gone.forEach { self.bridge?.drop($0) }
                }
                readUsage()
                let today = builds.filter { Calendar.current.isDateInToday($0.at) }
                if today != builds { builds = today }
                if isOpen { now = Date() }
            }
        }
    }

    private func readUsage() {
        guard isOn, !isSample, settingsFile.connection != .none, let found = AgentFiles.usage(paths, now: Date()), found != filed else { return }
        filed = found
        change { $0.take(found) }
    }

    private func hear(_ message: AgentMessage) {
        guard isOn else { return }
        now = Date()
        switch message {
        case let .question(question):
            var next = state
            guard next.ask(question) else {
                bridge?.drop(question.id)
                return
            }
            // Never under the pointer: it waits behind its tab.
            if next.questions.count == 1, !isPointerOver { page = .asks }
            change { $0 = next }
        case let .event(event):
            change { state in state.take(event, now: now).forEach { self.bridge?.drop($0) } }
        case let .usage(usage): change { $0.take(usage) }
        case let .command(command): change { $0.take(command) }
        case .ping, .ignored: break
        }
    }

    /// Every change that the person didn't make goes through here.
    private func change(_ what: (inout AgentState) -> Void) {
        guard isOn else { return }
        let shown = state.questions.first
        var next = state
        what(&next)
        if let shown, held == nil, isOpen, isPointerOver, page == .asks, !next.questions.contains(where: { $0.id == shown.id }) { held = shown }
        if next != state { state = next }
        say()
    }

    override func faceChanged() { say() }

    /// How much of the chosen time is used, 0 to 100.
    private var used: Double? {
        switch face {
        case "icon": nil
        case "week": state.usage.week?.used
        default: state.usage.fiveHours?.used
        }
    }

    /// What the open tile says: a question to answer here, or else a session that waits for its answer in Claude Code.
    private var asks: (title: String, line: String)? {
        if let question = state.questions.first { return ("Claude asks", question.short) }
        guard shows(.sessions), let session = state.waiting(now: clock).first else { return nil }
        return ("Claude waits", session.project)
    }

    private var clock: Date { isSample ? now : Date() }

    private func say() {
        let count = state.questions.count, asks = asks
        let used = used
        let glance = WidgetGlance(symbol: "terminal", text: asks?.title ?? used.map { "\(Int($0.rounded()))%" })
        if glance != self.glance { self.glance = glance }
        let waits = shows(.sessions) ? state.waits(now: clock) : Set(state.questions.map { "question \($0.id)" })
        if waits != self.waits { self.waits = waits }
        let width = asks.map { TileLine<EmptyView>.width($0.title, $0.line, mark: 18, Theme.classic) }
        // Wider than the words need by the plain measure, as the rounded letters are.
        let live = width.map { max(min($0 + 14, 170), 104) }
        if live != self.live { self.live = live }
        let badge = count > 0 ? String(count) : nil
        if badge != self.badge { self.badge = badge }
    }

    // MARK: Answering

    private func disarm() {
        guard !isSample else { return }
        if armed != nil { armed = nil }
        guardian.hide()
    }

    /// The card has its buttons on screen. Each time they come, the half second starts over.
    func show(_ id: Int) async {
        guard !isSample else { return }
        disarm()
        guardian.show(id, uptime: ProcessInfo.processInfo.systemUptime)
        try? await Task.sleep(for: .seconds(AnswerGuard.wait + 0.02))
        if !Task.isCancelled, guardian.allows(id, uptime: ProcessInfo.processInfo.systemUptime) { armed = id }
    }

    /// `id` is of the question the button was drawn for.
    func answer(_ id: Int, allow: Bool) {
        guard isOn, held == nil, armed == id, state.questions.first?.id == id, guardian.allows(id, uptime: ProcessInfo.processInfo.systemUptime) else { return }
        bridge?.answer(id, allow: allow)
        remove(id) { $0.answered(id, now: Date()) }
    }

    /// Takes it off the card, and leaves it to Claude Code.
    func leave(_ id: Int) {
        guard isOn, state.questions.contains(where: { $0.id == id }) else { return }
        bridge?.drop(id)
        remove(id) { $0.remove(question: id) }
    }

    private func remove(_ id: Int, _ how: (inout AgentState) -> Void) {
        var next = state
        how(&next)
        (state, armed) = (next, nil)
        say()
        if next.questions.isEmpty { host.closeCard() }
    }

    // MARK: Connecting

    func lookAtSettings() {
        guard !isSample else { return }
        let found = AgentFiles.look(paths)
        if (found.connection, found.hooksAreOff, found.isMissing, found.trouble) != (settingsFile.connection, settingsFile.hooksAreOff, settingsFile.isMissing, settingsFile.trouble) {
            settingsFile = found
        }
    }

    /// Only ever by the person's click.
    func connect(_ on: Bool) {
        guard !isSample else { return }
        do {
            if on { try AgentFiles.connect(paths) } else { try AgentFiles.disconnect(paths) }
            trouble = nil
        } catch {
            trouble = error.localizedDescription
        }
        lookAtSettings()
    }

    func copySourceLine() {
        guard !isSample else { return }
        do { try AgentFiles.prepare(paths) } catch { trouble = error.localizedDescription }
        Self.copy(paths.sourceLine)
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func open(_ pull: PullRequest) {
        guard let url = GitHubReading.page(pull.url.absoluteString) else { return }
        host.closeCard()
        NSWorkspace.shared.open(url)
    }

    // MARK: GitHub

    private func askGitHub() {
        asking?.cancel()
        gitHub?.cancel()
        (asking, gitHub) = (nil, nil)
        guard isOn, !isSample, isGitHubOn else {
            if !isSample { (pulls, gitHubTrouble) = (nil, nil) }
            return
        }
        let tool = GitHubCLI(), account = account
        (gitHub, pulls) = (tool, nil)
        asking = Task { [weak self] in
            while !Task.isCancelled {
                let answer = await Task.detached(priority: .utility) { Result { try tool.pulls(account: account.isEmpty ? nil : account) } }.value
                guard !Task.isCancelled, let self, isOn else { return }
                switch answer {
                case let .success(found):
                    if found != pulls { pulls = found }
                    gitHubTrouble = nil
                case let .failure(error): gitHubTrouble = error.localizedDescription
                }
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    /// For the choice in Settings.
    func readAccounts() async {
        guard !isSample, isGitHubOn else { return }
        let tool = GitHubCLI()
        let wasOn = isOn
        let found = await Task.detached(priority: .utility) { (try? tool.accounts()) ?? [] }.value
        // One that comes after it was turned off changes nothing.
        guard isOn == wasOn else { return }
        if found != accounts { accounts = found }
    }

    // MARK: Drawing

    override var opensUp: String? { "Open up when Claude Code asks" }
    override var note: String { "Hears Claude Code, your shell and Xcode on this Mac. Only GitHub is asked over the internet, once you switch it on." }

    override func tile(_ look: TileLook) -> AnyView {
        guard let used else { return AnyView(TileSymbol(name: "terminal", look: look)) }
        return AnyView(TileRing(level: used / 100, symbol: "terminal", look: look))
    }

    override func liveTile(_ look: TileLook) -> AnyView {
        AnyView(TileLine(title: asks?.title ?? "Claude", line: asks?.line ?? "", look: look) {
            Image(systemName: "terminal").font(.system(size: look.size(17), weight: .semibold)).frame(width: look.size(18))
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(AgentsCard(widget: self, theme: theme)) }

    override func settings(_ theme: Theme) -> AnyView? { AnyView(AgentsSettingsLines(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now
        func sample(_ page: Page, asks: [(String, [String: Any])] = [], connection: AgentSettings.Connection = .whole, empty: Bool = false, gone: Bool = false, pulled: Bool = false, waits: Bool = false) -> Widget {
            let widget = AgentsWidget(host)
            (widget.isSample, widget.now, widget.paths) = (true, now, AgentPaths(home: "/Users/you"))
            widget.settingsFile = AgentFiles.Settings(connection: connection, hooksAreOff: false, isMissing: false)
            var state = AgentState()
            if !empty {
                _ = state.take(AgentEvent(.prompted, session: "a", project: "lantern"), now: now - 250)
                _ = state.take(AgentEvent(.prompted, session: "b", project: "harbour"), now: now - 900)
                _ = state.take(AgentEvent(.stopped, session: "b", project: "harbour"), now: now - 120)
                state.take(AgentUsage(fiveHours: .init(used: 62, resets: now + 4400), week: .init(used: 31, resets: now + 3 * 86400)))
                state.take(LongCommand(label: "swift test", seconds: 72, failed: false, at: now - 60))
                widget.builds = [BuildResult(id: "1", project: "Lantern", failed: false, errors: 0, warnings: 0, seconds: 41, at: now - 300),
                                 BuildResult(id: "2", project: "Quill", failed: true, errors: 2, warnings: 1, seconds: 12, at: now - 900)]
            }
            if waits { _ = state.take(AgentEvent(.waiting, session: "a", project: "lantern"), now: now - 40) }
            for (index, ask) in asks.enumerated() {
                let data = try? JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "a", "cwd": "/made/up/lantern", "tool_name": ask.0, "tool_input": ask.1])
                if case var .question(question) = AgentMessage.read(data ?? Data(), now: now) {
                    question.id = index + 1
                    _ = state.ask(question)
                }
            }
            widget.state = state
            widget.page = page
            widget.armed = 1
            if gone { widget.held = state.questions.first }
            if pulled {
                widget.host.defaults.set(true, forKey: "agentsGitHub")
                widget.pulls = [("Fix the badge count", true, PullRequest.Checks.passed), ("Move to the new toolchain", false, .failed), ("Empty state for search", false, .passed)].enumerated().map {
                    PullRequest(url: URL(string: "https://github.com/someone/lantern/pull/\($0.offset + 1)")!, title: $0.element.0, repository: "lantern", asksReview: $0.element.1, checks: $0.element.2)
                }
            }
            widget.say()
            return widget
        }
        let test: (String, [String: Any]) = ("Bash", ["command": "swift test --filter DockShelf", "description": "Checking that the row still fits."])
        let long: (String, [String: Any]) = ("Edit", ["file_path": "/made/up/lantern/Sources/Row.swift", "replace_all": false,
            "old_string": (1...9).map { "let width\($0) = measure(row, \($0))" }.joined(separator: "\n"), "new_string": "let widths = rows.map(measure)\n// a turned\u{202E} word"])
        return [("asks", sample(.asks, asks: [test])), ("long", sample(.asks, asks: [long, test, test])), ("gone", sample(.asks, asks: [test, long], gone: true)),
                ("running", sample(.running)), ("waits", sample(.running, waits: true)), ("usage", sample(.usage)), ("github", sample(.github, pulled: true)), ("empty", sample(.running, empty: true)),
                ("connect", sample(.connect, connection: .none, empty: true)), ("new", sample(.running, connection: .none, empty: true)), ("shell", sample(.shell)), ("calm", sample(.usage, empty: true))]
    }

    /// Counts only. With `MENISCUS_AGENTS_HOME` it looks at a made-up home in place of this one.
    override class func check(_ host: WidgetHost) async -> [String] {
        let home = ProcessInfo.processInfo.environment["MENISCUS_AGENTS_HOME"]
        let paths = AgentPaths(home: home ?? NSHomeDirectory())
        let connection = AgentFiles.look(paths).connection
        var lines = ["connected: \(connection == .whole ? "yes" : connection == .partly ? "partly" : "no")"]
        lines.append("usage kept by a mod: \(AgentFiles.usage(paths, now: Date()) == nil ? "none" : "can be read")")
        lines += await AgentsCheck.run()
        let builds = BuildWatch.count(folder: paths.derivedData)
        lines.append("Xcode: \(builds.found) lists of builds, \(builds.read) can be read")
        if GitHubCLI.tool == nil {
            lines.append("gh: not installed")
        } else {
            let tool = GitHubCLI(home: home)
            let count = await Task.detached { try? tool.accounts().count }.value
            lines.append(count.map { "gh: there, accounts signed in: \($0)" } ?? "gh: there, didn’t say who is signed in")
        }
        return lines
    }
}
