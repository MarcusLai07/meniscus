// The ⌥Tab switcher (docs/widgets/windows.md). ⌥Tab is a hotkey; while the panel is open it is a key panel that doesn't make us
// the front app, which is the least that hears the other keys: no event tap, and no new permission.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A window as the switcher shows it.
struct SwitcherItem: Identifiable {
    var id: Int
    var app: String
    var title: String
    var icon: NSImage?
    var isAway = false
    /// For a made-up one, in place of its picture and icon.
    var colour: RGBA?
}

struct SwitcherView: View {
    static let picture = CGSize(width: 156, height: 100), cell = CGSize(width: 176, height: 160), gap: CGFloat = 8, padding: CGFloat = 16, foot: CGFloat = 26

    static func size(columns: Int, rows: Int) -> CGSize {
        let width = CGFloat(columns) * cell.width + CGFloat(columns - 1) * gap + 2 * padding
        // The words underneath need their room.
        return CGSize(width: max(width, 500), height: CGFloat(rows) * cell.height + CGFloat(rows - 1) * gap + foot + 2 * padding)
    }

    var theme: Theme
    var items: [SwitcherItem]
    var chosen: Int?
    var columns: Int
    var rows: Int
    var pictures: [Int: CGImage] = [:]
    /// Still being read.
    var isWaiting = false
    var over: (Int) -> Void = { _ in }
    var go: (Int) -> Void = { _ in }

    var body: some View {
        let size = Self.size(columns: columns, rows: rows)
        let shown = SwitcherGrid.shown(items.count, chosen: chosen ?? 0, columns: columns, rows: rows)
        let lines = stride(from: shown.lowerBound, to: shown.upperBound, by: max(columns, 1)).map { $0 ..< min($0 + columns, shown.upperBound) }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(lines, id: \.lowerBound) { line in
                    HStack(spacing: Self.gap) { ForEach(line, id: \.self) { card(items[$0], lit: $0 == chosen) } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { if items.isEmpty { Text(isWaiting ? "Looking…" : "No windows").font(theme.font(14, .semibold)).foregroundStyle(Color(theme.secondaryText)) } }
            HStack(spacing: 8) {
                Text("Hold ⌥, press Tab to move on")
                Spacer(minLength: 0)
                Text(shown.count < items.count ? "\((chosen ?? 0) + 1) of \(items.count) · W closes, M hides" : "W closes it, M hides its app, arrows move")
            }
            .font(theme.font(11.5, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(height: Self.foot, alignment: .bottom).padding(.horizontal, 6)
        }
        .padding(Self.padding)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(Color(theme.text))
        .background(PanelBack(theme: theme))
    }

    private func card(_ item: SwitcherItem, lit: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.kit == .liquid ? 18 : 9, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            picture(item).frame(width: Self.picture.width, height: Self.picture.height)
            HStack(spacing: 7) {
                mark(item, 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.app).font(theme.font(12, .bold))
                    Text(item.title.isEmpty ? item.app : item.title).font(theme.font(11, .medium)).foregroundStyle(Color(theme.secondaryText))
                }
                .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if item.isAway { Image(systemName: "minus.circle").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(theme.secondaryText)) }
            }
            .frame(width: Self.picture.width, height: 32)
        }
        .frame(width: Self.cell.width, height: Self.cell.height)
        .background { if lit { shape.fill(theme.filling).opacity(0.32) } }
        .overlay { if lit { shape.strokeBorder(theme.filling, lineWidth: 2) } }
        .contentShape(shape)
        .onContinuousHover { phase in if case .active = phase { over(item.id) } }
        .onTapGesture { go(item.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.app), \(item.title)").accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default) { go(item.id) }
    }

    @ViewBuilder private func mark(_ item: SwitcherItem, _ side: CGFloat) -> some View {
        if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: side, height: side)
        } else {
            RoundedRectangle(cornerRadius: side / 4, style: .continuous).fill(Color(item.colour ?? theme.accent)).frame(width: side, height: side)
        }
    }

    /// Its picture; without one the app's icon; a made-up window for a made-up item.
    @ViewBuilder private func picture(_ item: SwitcherItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if let image = pictures[item.id] {
            Image(decorative: image, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fit).clipShape(shape)
        } else if let colour = item.colour {
            MadeUpWindow(colour: colour).clipShape(shape)
        } else {
            shape.fill(Color(theme.text).opacity(0.08)).overlay { mark(item, 48) }
        }
    }
}

/// A window that is nobody's, for pictures.
struct MadeUpWindow: View {
    var colour: RGBA

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color(RGBA(0xDDDDE8)).frame(height: 12)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(Color(colour)).frame(height: 34)
                Capsule().fill(Color(RGBA(0xC4C8D6))).frame(width: 90, height: 5)
                Capsule().fill(Color(RGBA(0xC4C8D6))).frame(width: 66, height: 5)
            }
            .padding(9)
            Spacer(minLength: 0)
        }
        .background(Color(RGBA(0xF1F2F6)))
    }
}

private final class SwitcherModel: ObservableObject {
    @Published var theme = Theme.classic
    @Published var items: [SwitcherItem] = []
    @Published var pick = SwitcherPick()
    @Published var pictures: [Int: CGImage] = [:]
    @Published var columns = 1
    @Published var rows = 1
    @Published var isWaiting = true
}

private struct SwitcherHost: View {
    @ObservedObject var model: SwitcherModel
    var over: (Int) -> Void
    var go: (Int) -> Void

    var body: some View {
        SwitcherView(theme: model.theme, items: model.items, chosen: model.pick.index, columns: model.columns, rows: model.rows,
                     pictures: model.pictures, isWaiting: model.isWaiting, over: over, go: go)
    }
}

/// While it is on: ⌥Tab, the order of use, and the panel.
@MainActor
final class WindowSwitcher {
    /// How long the panel waits for every app to answer before it shows with those that have.
    private static let patience = 0.06
    private static let queue = DispatchQueue(label: "meniscus.switcher", qos: .userInteractive)

    private let theme: () -> Theme
    private let showsAway: () -> Bool
    private var hotkey: Hotkey?
    private var observers: [NSObjectProtocol] = []
    private var order = SwitcherOrder()

    // While it is open.
    private var session: Int?
    private var count = 0
    private var model = SwitcherModel()
    private var windows: [Int: OpenWindow] = [:]
    private var icons: [pid_t: NSImage] = [:]
    private var front: pid_t?
    private var screen: NSScreen?
    private var tile: Tile?
    private var monitors: [Any] = []
    private var check: Timer?
    private var taking: [Task<Void, Never>] = []
    private var asked: Set<Int> = []
    /// Closed or hidden from here.
    private var gone: Set<Int> = []
    /// ⌥ was let go before there was a list to go in.
    private var released = false
    private var pointerAt = CGPoint.zero
    private var spaces: NSObjectProtocol?

    init(theme: @escaping () -> Theme, showsAway: @escaping () -> Bool) { (self.theme, self.showsAway) = (theme, showsAway) }

    /// False when macOS won't give us ⌥Tab.
    func start() -> Bool {
        // 48 is Tab, 2048 Carbon's ⌥.
        hotkey = Hotkey(key: 48, modifiers: 2048) { [weak self] in MainActor.assumeIsolated { self?.pressed() } }
        guard hotkey != nil else { return false }
        let centre = NSWorkspace.shared.notificationCenter
        // The one left has its front window used, and a moment later so has the one come to.
        for (name, wait) in [(NSWorkspace.didDeactivateApplicationNotification, 0.0), (NSWorkspace.didActivateApplicationNotification, 0.2)] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let process = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { if let process { self?.noteUse(of: process, after: wait) } }
            })
        }
        return true
    }

    func stop() {
        close()
        hotkey = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        order = SwitcherOrder()
    }

    private func noteUse(of process: pid_t, after wait: Double) {
        Self.queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            let number = WindowsReader.listed().front(of: process)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let self, self.hotkey != nil, let number { self.order.used(number) }
            } }
        }
    }

    // MARK: Opening

    private func pressed() {
        guard session == nil else {
            // Held again before the list was there.
            released = false
            return model.pick.step(1)
        }
        guard AXIsProcessTrusted() else { return }
        count += 1
        let number = count
        session = number
        (windows, icons, asked, gone, released) = ([:], [:], [], [], false)
        model = SwitcherModel()
        model.theme = theme().solid
        front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let pointer = NSEvent.mouseLocation
        pointerAt = pointer
        screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        watch()
        let apps = WindowsReader.apps()
        for app in apps { icons[app.process] = NSRunningApplication(processIdentifier: app.process)?.icon }
        WindowsReader.gather(apps, WindowsReader.listed()) { [weak self] found, done in self?.take(found, done: done, number) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in MainActor.assumeIsolated { self?.show(number) } }
        // An app that hangs doesn't keep a quick ⌥Tab waiting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated { if let self, self.session == number, self.released { self.go() } }
        }
    }

    private func take(_ found: [OpenWindow], done: Bool, _ number: Int) {
        guard session == number else { return }
        let away = showsAway()
        let kept = found.filter { !gone.contains($0.key) && (away || !$0.isMinimised && !$0.isHidden) }
        windows = Dictionary(kept.map { ($0.key, $0) }, uniquingKeysWith: { one, _ in one })
        // Apps answer in no order, so that equals don't change places from one answer to the next.
        let all = windows.values.sorted { ($0.depth ?? .max, $0.process, $0.key) < ($1.depth ?? .max, $1.process, $1.key) }
        let current = all.first { $0.process == front && $0.depth != nil && !$0.isMinimised }?.key
        if done, let current { order.used(current) }
        let keys = order.ordered(all.map { SwitcherEntry(key: $0.key, depth: $0.depth, isAway: $0.isMinimised || $0.isHidden) }, front: current)
        model.items = keys.compactMap { windows[$0] }.map {
            SwitcherItem(id: $0.key, app: $0.app, title: $0.title, icon: icons[$0.process], isAway: $0.isMinimised || $0.isHidden)
        }
        model.pick.list(keys, hasFront: current != nil)
        model.isWaiting = !done
        if done {
            if released { return go() }
            show(number)
        }
        if tile != nil { layout() }
    }

    private func show(_ number: Int) {
        guard session == number, tile == nil, !released else { return }
        let panel = Tile(level: NSWindow.Level.popUpMenu.rawValue, clickThrough: false)
        panel.takesKeys = true
        let host = HostingView(rootView: SwitcherHost(model: model, over: { [weak self] in self?.over($0) }, go: { [weak self] in
            self?.model.pick.point(at: $0)
            self?.go()
        }))
        host.sizingOptions = []
        panel.contentView = host
        tile = panel
        layout()
        panel.show()
        panel.orderFrontRegardless()
        // The keys come here while the app in front stays in front.
        panel.makeKey()
        if !NSEvent.modifierFlags.contains(.option) { release() }
    }

    private func layout() {
        guard let tile, let screen else { return }
        let area = Geometry.global(screen.visibleFrame), padding = 2 * SwitcherView.padding
        let columns = SwitcherGrid.columns(model.items.count, width: area.width * 0.94 - padding, cell: SwitcherView.cell.width, gap: SwitcherView.gap)
        let most = max(1, Int((area.height * 0.86 - padding - SwitcherView.foot + SwitcherView.gap) / (SwitcherView.cell.height + SwitcherView.gap)))
        let rows = max(1, min(most, (model.items.count + columns - 1) / columns))
        (model.columns, model.rows) = (columns, rows)
        let size = SwitcherView.size(columns: columns, rows: rows)
        tile.move(to: CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height), animated: false)
        pictures()
    }

    /// For those that have none yet, as they come.
    private func pictures() {
        guard Capture.allowed, let number = session else { return }
        var keys: [Int: Int] = [:]
        for window in windows.values where !window.isMinimised && !window.isHidden {
            if let id = window.number, !asked.contains(id) { keys[id] = window.key }
        }
        guard !keys.isEmpty else { return }
        asked.formUnion(keys.keys)
        taking.append(Capture.windows(Array(keys.keys), within: SwitcherView.picture) { [weak self] id, image in
            guard let self, self.session == number, let key = keys[id] else { return }
            self.model.pictures[key] = image
        })
    }

    // MARK: Keys and pointer

    private func watch() {
        let local: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addLocalMonitorForEvents(matching: local) { [weak self] event in
                var taken = false
                MainActor.assumeIsolated { taken = self?.heard(event) ?? false }
                return taken ? nil : event
            },
            // Should the panel not have the keyboard, and for a click elsewhere.
            NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    switch event.type {
                    case .flagsChanged: if !event.modifierFlags.contains(.option) { self?.release() }
                    case .keyDown: if event.keyCode == 53 { self?.close() }
                    default: self?.close()
                    }
                }
            },
        ].compactMap { $0 }
        // In case its release was never told.
        let check = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if !NSEvent.modifierFlags.contains(.option) { self?.release() } }
        }
        RunLoop.main.add(check, forMode: .common)
        self.check = check
        spaces = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// Whether the event is used up here.
    private func heard(_ event: NSEvent) -> Bool {
        switch event.type {
        case .flagsChanged:
            if !event.modifierFlags.contains(.option) { release() }
        case .keyDown:
            act(SwitcherKey.read(code: Int(event.keyCode), letter: event.charactersIgnoringModifiers, shift: event.modifierFlags.contains(.shift)), repeated: event.isARepeat)
            // Nothing is typed anywhere.
            return true
        default:
            if event.window !== tile { close() }
        }
        return false
    }

    private func act(_ key: SwitcherKey, repeated: Bool) {
        switch key {
        case .next: model.pick.step(1)
        case .previous: model.pick.step(-1)
        case .up: model.pick.row(-1, columns: model.columns)
        case .down: model.pick.row(1, columns: model.columns)
        case .go: go()
        case .cancel: close()
        case .close where !repeated:
            guard let id = model.pick.key, let window = windows[id] else { return }
            Self.queue.async { WindowsActions.close(window.ref) }
            drop([id])
        case .hideApp where !repeated:
            guard let id = model.pick.key, let process = windows[id]?.process else { return }
            WindowsActions.hide(process)
            drop(Set(windows.values.filter { $0.process == process }.map(\.key)))
        case .close, .hideApp, .nothing: break
        }
    }

    private func drop(_ keys: Set<Int>) {
        gone.formUnion(keys)
        keys.forEach { windows[$0] = nil }
        model.pick.remove(keys)
        model.items.removeAll { keys.contains($0.id) }
        layout()
    }

    /// Only once the pointer has moved: one that rests where the panel opens chooses nothing.
    private func over(_ key: Int) {
        let now = NSEvent.mouseLocation
        if hypot(now.x - pointerAt.x, now.y - pointerAt.y) > 3, model.pick.key != key { model.pick.point(at: key) }
    }

    private func release() {
        guard session != nil else { return }
        if model.isWaiting, tile == nil { released = true } else { go() }
    }

    private func go() {
        let chosen = model.pick.key.flatMap { windows[$0] }
        close()
        guard let chosen else { return }
        order.used(chosen.key)
        Self.queue.async { WindowsActions.bring(chosen.ref, of: chosen.process, minimised: chosen.isMinimised) }
    }

    private func close() {
        guard session != nil else { return }
        session = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        check?.invalidate()
        check = nil
        if let spaces { NSWorkspace.shared.notificationCenter.removeObserver(spaces) }
        spaces = nil
        taking.forEach { $0.cancel() }
        taking = []
        tile?.hide()
        tile?.contentView = nil
        tile = nil
        (windows, icons) = ([:], [:])
        model = SwitcherModel()
    }
}
