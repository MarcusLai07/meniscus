// The Mail widget's card and its lines in Settings.

import AppKit
import BarModel
import SwiftUI

/// A sender's initial in a colour of the theme, the same for the same address.
struct MailMark: View {
    var detail: MailDetail?
    var size: CGFloat
    var theme: Theme

    var body: some View {
        let colour = theme.liquid[MailRules.colour(detail?.address ?? "", of: theme.liquid.count)]
        theme.disc.fill(Color(colour)).frame(width: size, height: size)
            .overlay { Text(detail.map { MailRules.initial($0.name) } ?? "").font(theme.font(size * 0.42, .bold)).foregroundStyle(Color(colour.ink)) }
            .accessibilityHidden(true)
    }
}

struct MailCard: View {
    @ObservedObject var widget: MailWidget
    var theme: Theme
    @Environment(\.moment) private var moment

    private var now: Date { moment ?? Date() }
    private var quiet: Color { Color(theme.secondaryText) }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if let reading = widget.reading {
                message(reading)
            } else {
                switch widget.access {
                case .allowed: inbox
                case let .some(access):
                    CardTitle("Mail", theme: theme)
                    AppGate(access: access, name: "Mail", symbol: "envelope", reads: "shows what is unread and moves what you click", theme: theme,
                            open: { OtherApp.open(MailScripts.app) }, ask: { widget.allow() })
                case nil:
                    CardTitle("Mail", theme: theme)
                    CardNote(symbol: "envelope", text: widget.trouble ?? "Looking…", theme: theme)
                }
            }
        }
    }

    // MARK: The list

    @ViewBuilder private var inbox: some View {
        CardTitle("Mail", note: widget.count > 0 ? "\(widget.count) unread" : "", theme: theme)
        if let accounts = widget.list?.accounts, accounts.count > 1, widget.count > 0 {
            ScrollView(.horizontal, showsIndicators: false) {
                DockChoice(label: "Account", selection: Binding(get: { widget.filter ?? "" }, set: { widget.choose(account: $0.isEmpty ? nil : $0) }),
                           options: [("", "All")] + accounts.map { ($0.id, "\(String($0.name.prefix(12))) \(widget.count(in: $0.id))") }, theme: theme)
            }
            .frame(height: 22)
        }
        if let trouble = widget.trouble { SettingsAlert(text: trouble, theme: theme).font(theme.font(12.5, .medium)) }
        let shown = widget.shown
        if shown.isEmpty {
            CardPool(theme: theme) {
                VStack(spacing: 6) {
                    Image(systemName: "envelope").font(.system(size: 26, weight: .semibold)).foregroundStyle(quiet).frame(height: 32)
                    Text("Nothing unread").font(theme.font(15, .bold))
                    if let looked = widget.looked { Text("Last looked \(Self.ago(now.timeIntervalSince(looked)))").font(theme.font(12.5, .medium)).foregroundStyle(quiet) }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 16)
            }
        }
        ForEach(shown.prefix(MailWidget.rows), id: \.key) { head in row(head) }
        if shown.count > MailWidget.rows {
            Text("and \(shown.count - MailWidget.rows) more in Mail").font(theme.font(12, .medium)).foregroundStyle(quiet).frame(maxWidth: .infinity)
        }
        if let pending = widget.pending {
            CardPool(theme: theme) {
                HStack {
                    Text(pending.move == .archive ? "Archived" : "Moved to the bin").font(theme.font(12.5, .semibold))
                    Spacer()
                    Button { widget.undo() } label: { Text("Undo").font(theme.font(12.5, .bold)).underline().contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
        }
        HStack(spacing: 8) {
            if !shown.isEmpty {
                CardButton(title: widget.isConfirming ? "Mark \(shown.count) as read?" : "Mark all read", strong: widget.isConfirming, wide: true, theme: theme) { widget.readAll() }
            }
            CardButton(title: "Open Mail", wide: true, theme: theme) {
                OtherApp.open(MailScripts.app)
                widget.host.closeCard()
            }
        }
    }

    private func row(_ head: MailHead) -> some View {
        let detail = widget.details[head.key], isOver = widget.hovered == head.key
        return Button { widget.open(head) } label: {
            HStack(alignment: .top, spacing: 10) {
                MailMark(detail: detail, size: 34, theme: theme)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(detail?.name ?? "Reading…").font(theme.font(13.5, .bold)).lineLimit(1)
                        theme.disc.fill(theme.filling).frame(width: 7, height: 7)
                        Spacer(minLength: 4)
                        if !isOver { Text(StampWords.stamp(head.date, now: now)).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(quiet).lineLimit(1).fixedSize() }
                    }
                    Text(detail?.subject ?? " ").font(theme.font(13, .semibold)).lineLimit(1)
                    if let preview = detail?.preview, !preview.isEmpty {
                        Text(preview).font(theme.font(12, .medium)).foregroundStyle(quiet).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, isOver ? 66 : 0)
            }
            .padding(.horizontal, theme.pool.padding).padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous)
                shape.fill(theme.tray)
                if isOver { shape.fill(Color(theme.text).opacity(0.05)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if isOver {
                HStack(spacing: 4) {
                    if widget.can(.archive, head.key) { CardIcon(symbol: "archivebox", name: "Archive", theme: theme) { widget.move(.archive, head.key) } }
                    if widget.can(.bin, head.key) { CardIcon(symbol: "trash", name: "Bin", theme: theme) { widget.move(.bin, head.key) } }
                }
                .padding(.trailing, 8)
            }
        }
        .onHover { over in
            if over { widget.hovered = head.key } else if widget.hovered == head.key { widget.hovered = nil }
        }
        .accessibilityAction(named: "Archive") { widget.move(.archive, head.key) }
        .accessibilityAction(named: "Bin") { widget.move(.bin, head.key) }
    }

    private static func ago(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes < 1 ? "just now" : minutes == 1 ? "a minute ago" : "\(minutes) minutes ago"
    }

    // MARK: One message

    @ViewBuilder private func message(_ reading: MailWidget.Reading) -> some View {
        HStack(spacing: 8) {
            CardIcon(symbol: "chevron.left", name: "Back", theme: theme) { widget.back() }
            Text(verbatim: reading.detail.subject).font(theme.font(15, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        // A subject is too long for a tab, and other headings hang over the panel's edge there.
        .padding(.top, theme.cut?.heading == .tab ? 14 : 0)
        HStack(spacing: 10) {
            MailMark(detail: reading.detail, size: 34, theme: theme)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: reading.detail.name).font(theme.font(13.5, .bold))
                let stamp = StampWords.stamp(reading.date, now: now)
                Text(widget.account(reading.key.account).map { "to \($0.name), \(stamp)" } ?? stamp).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(quiet)
            }
            .lineLimit(1)
        }
        CardPool(theme: theme) {
            let text = reading.text.map { $0.isEmpty ? "There is no text in this one." : $0 } ?? "Reading…"
            // Plain words only: nothing in them is followed or fetched.
            let words = Text(verbatim: text).font(theme.font(13, .medium)).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            // As high as its words, up to a limit, and scrolling from there.
            words.hidden().frame(maxHeight: 330, alignment: .top).clipped().overlay { ScrollView { words.textSelection(.enabled) } }
        }
        HStack(spacing: 8) {
            CardButton(title: "Reply in Mail", symbol: "arrowshape.turn.up.left", strong: true, wide: true, theme: theme) { widget.reply() }
            if widget.can(.archive, reading.key) { CardIcon(symbol: "archivebox", name: "Archive", size: 34, theme: theme) { widget.move(.archive, reading.key) } }
            if widget.can(.bin, reading.key) { CardIcon(symbol: "trash", name: "Bin", size: 34, theme: theme) { widget.move(.bin, reading.key) } }
            CardIcon(symbol: "envelope.badge", name: "Mark unread", size: 34, theme: theme) { widget.markUnread() }
        }
    }
}

struct MailSettings: View {
    @ObservedObject var widget: MailWidget
    var theme: Theme
    @State private var typed = ""

    var body: some View {
        if let accounts = widget.list?.accounts, accounts.count > 1, widget.face != "icon" {
            SettingsGroup(title: "Counted on the tile", theme: theme) {
                ForEach(accounts) { account in
                    SettingsSwitch(label: account.name, isOn: Binding(get: { !widget.uncounted.contains(account.id) }, set: { widget.set(account.id, counted: $0) }), theme: theme)
                }
            }
        }
        SettingsGroup(title: "New messages", note: "What was unread as this started isn’t new.", theme: theme) {
            SettingsChoice(label: "Open up for", selection: Binding(get: { widget.announce }, set: { widget.set(announce: $0) }),
                           options: [(.nobody, "Nobody"), (.people, "People chosen"), (.everyone, "Everyone")], kind: .few, theme: theme)
            if widget.announce == .people {
                HStack(spacing: 8) {
                    TextField("Their address", text: $typed).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(add)
                    SettingsButton(title: "Add", theme: theme, action: add)
                }
                if widget.people.isEmpty { SettingsRemark(text: "No one yet.", theme: theme) }
                ForEach(widget.people, id: \.self) { address in
                    SettingsLine(label: address, theme: theme) {
                        SettingsButton(title: "Remove", theme: theme) { widget.set(people: widget.people.filter { $0 != address }) }
                    }
                }
            }
        }
    }

    private func add() {
        widget.set(people: MailRules.addresses((widget.people + [typed]).joined(separator: " ")))
        typed = ""
    }
}
