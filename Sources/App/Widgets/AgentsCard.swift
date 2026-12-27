// The card of Developer and agents: a question first, then what is running, the usage and what waits on the person.

import BarModel
import Engine
import SwiftUI

struct AgentsCard: View {
    @ObservedObject var widget: AgentsWidget
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            switch widget.page {
            case .connect: connect
            case .shell: shell
            default:
                if theme.cut == nil { tabs }
                switch shown {
                case .asks: asks
                case .usage: usage
                case .github: gitHub
                default: running
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { widget.isPointerOver = $0 }
    }

    // MARK: Pages

    private var pages: [(AgentsWidget.Page, String)] {
        var all: [(AgentsWidget.Page, String)] = []
        let count = widget.state.questions.count
        if count > 0 || widget.held != nil { all.append((.asks, count > 1 ? "Asks \(count)" : "Asks")) }
        all.append((.running, "Now"))
        if widget.shows(.usage) { all.append((.usage, "Usage")) }
        if widget.isGitHubOn { all.append((.github, "GitHub")) }
        return all
    }

    private var shown: AgentsWidget.Page { pages.contains { $0.0 == widget.page } ? widget.page : .running }

    @ViewBuilder private var tabs: some View {
        if pages.count > 1 {
            DockChoice(label: "Page", selection: Binding(get: { shown }, set: { widget.page = $0 }), options: pages, theme: theme)
        }
    }

    /// Under the heading in a cut style, where the heading is part of the panel's edge.
    @ViewBuilder private var under: some View { if theme.cut != nil { tabs } }

    private func quiet(_ text: String) -> some View {
        Text(text).font(theme.font(12, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
    }

    private func mono(_ text: String, _ size: CGFloat = 12) -> some View {
        Text(verbatim: text).font(.system(size: size, weight: theme.stepped(.regular), design: .monospaced)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
    }

    /// As high as its words up to `most`, and scrolls past that.
    private func box<Content: View>(long: Bool, most: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        let inside = VStack(alignment: .leading, spacing: 6) { content() }.padding(theme.pool.padding).frame(maxWidth: .infinity, alignment: .leading)
        return Group { if long { ScrollView { inside }.frame(height: most) } else { inside } }
            .background(CardGround(theme: theme, radius: theme.pool.radius))
    }

    private func back(_ title: String) -> some View {
        HStack(spacing: 8) {
            CardIcon(symbol: "chevron.left", name: "Back", size: 24, theme: theme) { widget.page = .running }
            CardTitle(title, theme: theme)
        }
    }

    // MARK: A question

    @ViewBuilder private var asks: some View {
        if let question = widget.held ?? widget.state.questions.first {
            let count = widget.state.questions.count, isGone = widget.held != nil
            CardTitle(text: "Claude Code asks", isName: true, theme: theme) {
                Text(question.project + (count > 1 && !isGone ? " · 1 of \(count)" : ""))
            }
            under
            HStack(alignment: .firstTextBaseline) {
                Text(question.asks).font(theme.font(13.5, .bold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                CardIcon(symbol: "doc.on.doc", name: "Copy", size: 24, theme: theme) { AgentsWidget.copy(question.parts.map(\.text).joined(separator: "\n")) }
            }
            let long = question.lines > 11
            box(long: long, most: 208) {
                ForEach(question.parts.indices, id: \.self) { index in
                    if let label = question.parts[index].label { Text(label).font(theme.font(11, .semibold)).foregroundStyle(Color(theme.secondaryText)) }
                    mono(question.parts[index].text)
                }
            }
            // Each question starts at its top.
            .id(question.id)
            if long { quiet("Longer than the box: scroll to read all of it.") }
            if let quoted = question.quoted, !quoted.isEmpty {
                // Claude's words, not a promise of what the command does.
                quiet("Claude says: “\(quoted.prefix(160))\(quoted.count > 160 ? "…" : "")”")
            }
            if isGone {
                quiet("This question has gone: it was answered or given up elsewhere.")
                CardButton(title: count > 0 ? "Show the next one" : "All right", wide: true, theme: theme) {
                    widget.held = nil
                    if count == 0 { widget.page = .running }
                }
            } else {
                let ready = widget.armed == question.id
                HStack(spacing: 8) {
                    CardButton(title: "Allow once", strong: true, wide: true, theme: theme) { widget.answer(question.id, allow: true) }
                    CardButton(title: "Deny", wide: true, theme: theme) { widget.answer(question.id, allow: false) }
                }
                .opacity(ready ? 1 : 0.45)
                .task(id: question.id) { await widget.show(question.id) }
                Button { widget.leave(question.id) } label: {
                    Text("Answer it in Claude Code").font(theme.font(12.5, .semibold)).foregroundStyle(Color(theme.secondaryText))
                        .frame(maxWidth: .infinity, minHeight: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            CardNote(symbol: "checkmark", text: "Nothing is asked.", theme: theme)
        }
    }

    // MARK: What is running

    private struct Row: Identifiable {
        enum Mark { case text(String), done, failed }
        var id: String
        var symbol: String
        var title: String
        var line: String
        var mark: Mark
    }

    private var rows: [Row] {
        var rows: [Row] = []
        if widget.shows(.sessions) {
            let order: [AgentSession.State] = [.waiting, .working, .finished, .open]
            let sessions = widget.state.sessions.sorted { (order.firstIndex(of: $0.state)!, $1.since) < (order.firstIndex(of: $1.state)!, $0.since) }
            rows += sessions.map { session in
                let word = switch session.state {
                case .open: "open"
                case .working: "working"
                case .waiting: "waiting for you"
                case .finished: "finished"
                }
                return Row(id: "s" + session.id, symbol: "terminal", title: "Claude Code", line: "\(session.project): \(word)",
                           mark: session.state == .finished ? .done : .text(AgentWords.since(session.since, now: widget.now)))
            }
        }
        if widget.shows(.builds) {
            rows += widget.builds.prefix(3).map { Row(id: "b" + $0.id, symbol: "hammer", title: "Xcode · \($0.project)", line: $0.words, mark: $0.failed ? .failed : .done) }
        }
        if widget.shows(.commands) {
            rows += widget.state.commands.prefix(3).enumerated().map { index, command in
                Row(id: "c\(index)", symbol: "apple.terminal", title: command.label, line: "\(command.failed ? "failed" : "done") after \(AgentWords.took(command.seconds))",
                    mark: command.failed ? .failed : .done)
            }
        }
        return rows
    }

    @ViewBuilder private var running: some View {
        let all = rows, isNew = widget.settingsFile.connection != .whole
        CardTitle("Now", theme: theme)
        under
        if let trouble = widget.trouble { CardNote(symbol: "exclamationmark.triangle", text: trouble, theme: theme) }
        if isNew, all.isEmpty {
            CardAsk(symbol: "terminal", title: "Connect Claude Code", text: "See its questions here and answer them, and how much is used.",
                    button: "See what it changes", theme: theme) { widget.page = .connect }
        } else {
            if all.isEmpty { CardNote(symbol: "moon.zzz", text: "Nothing has run lately.", theme: theme) }
            // Six of them keep the card within its height.
            ForEach(all.prefix(6)) { row in
                CardPool(theme: theme) { line(row) }.accessibilityElement(children: .combine)
            }
            if all.count > 6 { quiet("and \(all.count - 6) more") }
            if isNew { CardButton(title: "Connect Claude Code…", wide: true, theme: theme) { widget.page = .connect } }
        }
        if widget.shows(.commands) {
            Button { widget.page = .shell } label: {
                quiet("A command shows once it has finished, if it took 10 seconds. Set up your shell ›").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func line(_ row: Row) -> some View {
        HStack(spacing: 10) {
            Image(systemName: row.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(theme.font(13.5, .bold)).lineLimit(1)
                Text(row.line).font(theme.font(11.5, .medium)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
            }
            Spacer(minLength: 4)
            switch row.mark {
            case let .text(words): Text(words).font(theme.font(12, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText))
            case .done: Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).accessibilityLabel("done")
            case .failed: Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.filling).accessibilityLabel("failed")
            }
        }
    }

    // MARK: Usage

    @ViewBuilder private var usage: some View {
        let used = widget.state.usage
        CardTitle("Usage", theme: theme)
        under
        if used == AgentUsage() {
            CardNote(symbol: "gauge.with.dots.needle.33percent", text: "No reading yet. It comes from Claude Code in a terminal, after an answer, on a Claude subscription. Sessions in Claude’s own app don’t tell of it by themselves.", theme: theme)
        } else {
            CardPool(theme: theme, spacing: 10) {
                Text("Claude").font(theme.font(13.5, .bold))
                meter("5 hours", used.fiveHours)
                meter("This week", used.week)
            }
            quiet("As Claude Code last told it.")
        }
    }

    private func meter(_ name: String, _ window: AgentUsage.Window?) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(theme.font(12.5, .semibold))
                Spacer()
                Text(window.map { "\(Int($0.used.rounded()))%" } ?? "–").font(theme.font(13.5, .bold, digits: true))
                if let resets = window?.resets {
                    Text(AgentWords.until(resets, now: widget.now, calendar: .current)).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText))
                }
            }
            CardMeter(level: (window?.used ?? 0) / 100, theme: theme)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: GitHub

    @ViewBuilder private var gitHub: some View {
        CardTitle("Waiting on you", theme: theme)
        under
        if let trouble = widget.gitHubTrouble { CardNote(symbol: "exclamationmark.triangle", text: trouble, theme: theme) }
        if let pulls = widget.pulls {
            if pulls.isEmpty { CardNote(symbol: "checkmark", text: "Nothing waits on you.", theme: theme) }
            ForEach(pulls.prefix(5)) { pull in
                Button { widget.open(pull) } label: {
                    CardPool(theme: theme) {
                        line(Row(id: "", symbol: "arrow.triangle.branch", title: pull.title, line: pull.words, mark: pull.checks == .failed ? .failed : .text("›")))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Open on GitHub")
            }
            if pulls.count > 5 { quiet("and \(pulls.count - 5) more") }
            quiet("Checked every 5 minutes.")
        } else if widget.gitHubTrouble == nil {
            CardNote(symbol: "ellipsis", text: "Asking GitHub…", theme: theme)
        }
    }

    // MARK: Connecting

    @ViewBuilder private var connect: some View {
        let file = widget.settingsFile
        back("Connect Claude Code")
        if file.isMissing {
            CardNote(symbol: "questionmark.folder", text: "Claude Code hasn’t been set up on this Mac: there is no ~/.claude yet.", theme: theme)
        } else {
            quiet("These lines go into ~/.claude/settings.json. All else in it stays as it is.")
            box(long: true, most: 230) { mono(AgentSettings.preview(widget.paths), 10) }
            quiet("A status line you have goes on running. A copy of the file is kept. Meniscus never allows anything by itself.")
            if let problem = widget.trouble ?? file.trouble { CardNote(symbol: "exclamationmark.triangle", text: problem, theme: theme) }
            if file.hooksAreOff { CardNote(symbol: "exclamationmark.triangle", text: "The file turns all hooks off (disableAllHooks).", theme: theme) }
            if file.connection == .whole {
                CardNote(symbol: "checkmark", text: "Connected. Sessions started from now on are heard.", theme: theme)
                CardButton(title: "Disconnect", wide: true, theme: theme) { widget.connect(false) }
            } else {
                if file.trouble == nil { CardButton(title: "Write these lines", strong: true, wide: true, theme: theme) { widget.connect(true) } }
                if file.connection == .partly { CardButton(title: "Disconnect", wide: true, theme: theme) { widget.connect(false) } }
            }
        }
    }

    @ViewBuilder private var shell: some View {
        back("Long commands")
        quiet("To see commands that took 10 seconds or longer, add this line to your .zshrc yourself. Meniscus doesn’t touch that file.")
        box(long: false, most: 0) { mono(widget.paths.sourceLine, 11) }
        CardButton(title: "Copy", symbol: "doc.on.doc", strong: true, wide: true, theme: theme) { widget.copySourceLine() }
        quiet("It tells of the program and its subcommand, such as “swift test”: never the rest of the line, where a secret may be.")
    }
}

struct AgentsSettingsLines: View {
    @ObservedObject var widget: AgentsWidget
    var theme: Theme

    var body: some View {
        let file = widget.settingsFile
        SettingsGroup(title: "Claude Code", note: "Connecting shows what would be written before anything is.", theme: theme) {
            SettingsLine(label: file.connection == .whole ? "Connected" : file.connection == .partly ? "Partly connected" : "Not connected", theme: theme) {
                // Disconnecting is always possible; connecting needs the socket up.
                if widget.canConnect, file.connection != .whole { SettingsButton(title: file.connection == .none ? "Connect…" : "Repair…", theme: theme) { show(.connect) } }
                if file.connection != .none { SettingsButton(title: "Disconnect", theme: theme) { widget.connect(false) } }
            }
            if !widget.canConnect, file.connection == .none { SettingsNote(text: "Put the widget at the dock or on the bar to connect.", theme: theme) }
            if let trouble = widget.trouble { SettingsAlert(text: trouble, theme: theme) }
        }
        .task {
            widget.lookAtSettings()
            await widget.readAccounts()
        }
        SettingsGroup(title: "On the card", theme: theme) {
            ForEach(AgentsWidget.Part.allCases, id: \.self) { part in
                SettingsSwitch(label: part.label, isOn: Binding(get: { widget.shows(part) }, set: { widget.set(part, shown: $0) }), theme: theme)
            }
        }
        SettingsGroup(title: "GitHub", note: "Uses the GitHub CLI’s own sign-in, every 5 minutes. No key is kept.", theme: theme) {
            SettingsSwitch(label: "Pull requests that wait on you", isOn: Binding(get: { widget.isGitHubOn }, set: {
                widget.isGitHubOn = $0
                Task { await widget.readAccounts() }
            }), theme: theme)
            if widget.isGitHubOn, widget.accounts.count > 1 {
                SettingsChoice(label: "Account", selection: Binding(get: { widget.account }, set: { widget.account = $0 }),
                               options: [("", "gh’s own")] + widget.accounts.map { ($0, $0) }, theme: theme)
            }
        }
        SettingsGroup(title: "Long commands", note: "For your .zshrc: paste it there yourself.", theme: theme) {
            SettingsLine(label: "The shell’s line", theme: theme) {
                SettingsButton(title: "Copy", theme: theme) { widget.copySourceLine() }
            }
        }
    }

    private func show(_ page: AgentsWidget.Page) {
        widget.host.openCard(.agents)
        widget.page = page
    }
}
