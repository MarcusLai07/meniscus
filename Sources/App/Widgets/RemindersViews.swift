// The Reminders widget's card and its lines in Settings (docs/widgets/reminders.md).

import AppKit
import BarModel
import Engine
import SwiftUI

struct RemindersCard: View {
    @ObservedObject var widget: RemindersWidget
    var theme: Theme
    /// As many as fit without the card growing tall.
    private static let most = 9

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            switch widget.access {
            case .allowed: allowed
            case .unasked:
                CardTitle("Reminders", theme: theme)
                CardAsk(symbol: "checklist", title: "Your reminders, here", text: "See what is due, tick it off and add more. macOS asks you first.",
                        button: "Show My Reminders", theme: theme) { widget.ask() }
            case .refused:
                CardTitle("Reminders", theme: theme)
                CardAsk(symbol: "lock", title: "Reminders is off", text: "Allow Meniscus under Privacy & Security, Reminders.",
                        button: "Privacy Settings…", theme: theme) {
                    widget.host.closeCard()
                    RemindersReader.openPrivacySettings()
                }
            case .borrowed:
                CardTitle("Reminders", theme: theme)
                CardNote(symbol: "app.badge", text: "Open the packed app to use Reminders.", theme: theme)
            }
        }
    }

    @ViewBuilder private var allowed: some View {
        CardTitle(text: "Reminders", theme: theme) {
            DockChoice(label: "Which", selection: Binding(get: { widget.showsAll }, set: { widget.showsAll = $0 }), options: [(false, "Today"), (true, "All")], theme: theme.beside(heading: "Reminders")).fixedSize()
        }
        CardField(prompt: "Add one, like “bank at 4”", text: $widget.typed, symbol: "plus", theme: theme) { widget.add() }
        if let text = widget.understood { preview(text) }
        if let problem = widget.problem { CardNote(symbol: "exclamationmark.triangle", text: problem, theme: theme) }
        list
        CardButton(title: "Open Reminders", wide: true, theme: theme) { widget.openApp() }
    }

    /// Before it is saved: what of the line was taken as the day and the time.
    private func preview(_ text: ReminderText) -> some View {
        var when = "No date"
        if let due = text.due {
            when = ReminderRules.day(due, at: widget.now, .current)
            if text.timed { when += " at \(due.formatted(date: .omitted, time: .shortened))" }
        }
        let list = widget.targetList.map { " · \($0.name)" } ?? ""
        return VStack(alignment: .leading, spacing: 1) {
            Text(text.title).font(theme.font(13, .bold)).lineLimit(1)
            Text("\(when)\(list) · Return adds it").font(theme.font(11.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
        }
        .padding(.horizontal, 12).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var list: some View {
        let rows = widget.rows
        if !widget.isRead {
            CardNote(symbol: "checklist", text: "Looking…", theme: theme)
        } else if !widget.lists.isEmpty, widget.lists.allSatisfy({ widget.off.contains($0.id) }) {
            CardNote(symbol: "checklist", text: "Every list is turned off in Settings.", theme: theme)
        } else if rows.isEmpty {
            CardNote(symbol: "checkmark.circle", text: widget.showsAll ? "Nothing left to do." : "Nothing due today. Enjoy it.", theme: theme)
        } else {
            CardPool(theme: theme, spacing: 4) {
                ForEach(rows.prefix(Self.most)) { row($0) }
                if rows.count > Self.most {
                    Button { widget.openApp() } label: {
                        Text("and \(rows.count - Self.most) more").font(theme.font(12, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText))
                            .padding(.leading, 30).frame(height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ item: ReminderItem) -> some View {
        let done = widget.ticked.contains(item.id), late = item.isOverdue(at: widget.moment, .current)
        let title = item.title.isEmpty ? "No title" : item.title
        return HStack(spacing: 10) {
            Button { widget.tick(item) } label: {
                ZStack {
                    if done {
                        theme.disc.fill(theme.filling)
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(theme.onFilling))
                    } else {
                        theme.disc.strokeBorder(Color(item.color), lineWidth: 2)
                    }
                }
                .frame(width: 20, height: 20).contentShape(Circle())
            }
            .buttonStyle(.plain).help(done ? "Not done after all" : "Done").accessibilityLabel(done ? "Not done after all: \(title)" : "Done: \(title)")
            Button { widget.openApp() } label: {
                Text(title).font(theme.font(13.5, .bold)).strikethrough(done).foregroundStyle(Color(done ? theme.secondaryText : theme.text))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Open Reminders")
            if done {
                Button { widget.tick(item) } label: { Text("Undo").font(theme.font(12, .bold)).underline().contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                Text(when(item)).font(theme.font(12, late ? .heavy : .semibold, digits: true))
                    .foregroundStyle(Color(late ? theme.marks.last ?? theme.mark : theme.secondaryText)).fixedSize()
                    .accessibilityLabel(late ? "Overdue, \(when(item))" : when(item))
            }
        }
        .frame(height: 28)
    }

    /// The time for today's, the day for the others.
    private func when(_ item: ReminderItem) -> String {
        guard let due = item.due else { return "" }
        if Calendar.current.isDate(due, inSameDayAs: widget.moment) {
            return item.timed ? due.formatted(date: .omitted, time: .shortened) : widget.showsAll ? "Today" : ""
        }
        return ReminderRules.day(due, at: widget.moment, .current)
    }
}

struct RemindersSettings: View {
    @ObservedObject var widget: RemindersWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "Lists", theme: theme) {
            switch widget.access {
            case .allowed:
                ForEach(widget.lists) { list in
                    SettingsSwitch(label: list.name, isOn: Binding(get: { !widget.off.contains(list.id) }, set: { widget.set(list.id, on: $0) }), tint: list.color, theme: theme)
                }
                if !widget.lists.isEmpty {
                    SettingsChoice(label: "New ones go to", selection: Binding(get: { widget.lists.contains { $0.id == widget.target } ? widget.target : "" }, set: { widget.set(target: $0) }),
                                   options: [("", "The default list")] + widget.lists.map { ($0.id, $0.name) }, theme: theme)
                }
            case .unasked: SettingsAlert(text: "Open the widget’s card to allow Reminders.", symbol: "checklist", theme: theme)
            case .refused:
                SettingsAlert(text: "Reminders is turned off for Meniscus.", theme: theme)
                SettingsButton(title: "Privacy Settings…", theme: theme, action: RemindersReader.openPrivacySettings)
            case .borrowed: SettingsAlert(text: "Only the packed app can read Reminders.", theme: theme)
            }
        }
        .onAppear {
            widget.load()
            widget.read()
        }
    }
}
