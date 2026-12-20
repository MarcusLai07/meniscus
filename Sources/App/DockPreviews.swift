// An app's windows above its tile, while the pointer rests there (docs/DOCK.md, "Previews"): each with its picture, its name and
// the places it can be put. A picture is taken only when a preview opens, as each lights macOS's recording dot.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A window as it is shown.
struct PreviewWindow: Identifiable {
    var window: AppWindow
    var process: pid_t
    var id: Int { window.id }
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var theme: Theme
    let name: String
    let icon: NSImage?
    @Published var windows: [PreviewWindow]
    @Published var pictures: [Int: CGImage] = [:]
    /// Without Screen Recording: names only, and a button that asks for it.
    let pictured: Bool
    let columns: Int
    /// For a picture of it: the window under the pointer.
    var over: Int?

    init(theme: Theme, name: String, icon: NSImage?, windows: [PreviewWindow], pictured: Bool, columns: Int) {
        (self.theme, self.name, self.icon, self.windows, self.pictured, self.columns) = (theme, name, icon, windows, pictured, columns)
    }
}

struct PreviewView: View {
    static let picture = CGSize(width: 192, height: 120), gap: CGFloat = 8, padding: CGFloat = 12
    @ObservedObject var model: PreviewModel
    /// It is higher than there is room for.
    var scrolls = false
    var go: (PreviewWindow) -> Void = { _ in }
    var put: (PreviewWindow, DockPlace) -> Void = { _, _ in }
    var allow: () -> Void = {}

    private static var card: CGFloat { picture.width + 16 }
    static func width(_ columns: Int) -> CGFloat { CGFloat(columns) * card + CGFloat(columns - 1) * gap + 2 * padding }
    /// Six at most, or the eye has to travel.
    static func columns(_ count: Int, pictured: Bool, in room: CGFloat) -> Int {
        pictured ? max(1, min(count, 6, Int((room - 2 * padding + gap) / (card + gap)))) : 1
    }

    var body: some View {
        Group { if scrolls { ScrollView(.vertical, showsIndicators: false) { content } } else { content } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(model.theme.text))
            .background(PanelBack(theme: model.theme))
    }

    private var content: some View {
        let rows = stride(from: 0, to: model.windows.count, by: model.columns).map { Array(model.windows[$0 ..< min($0 + model.columns, model.windows.count)]) }
        return VStack(spacing: Self.gap) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: Self.gap) { ForEach(rows[row]) { one in PreviewCard(model: model, one: one, go: { go(one) }, put: { put(one, $0) }) } }
            }
            if !model.pictured {
                HStack(spacing: 8) {
                    Text("Pictures need Screen Recording").font(model.theme.font(11)).foregroundStyle(Color(model.theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    SmallButton(title: "Allow…", theme: model.theme, action: allow).fixedSize()
                }
                .frame(width: Self.picture.width).padding(.top, 2)
            }
        }
        .padding(Self.padding)
    }
}

private struct PreviewCard: View {
    @ObservedObject var model: PreviewModel
    var one: PreviewWindow
    var go: () -> Void
    var put: (DockPlace) -> Void
    @State private var isOver = false

    var body: some View {
        let theme = model.theme, title = one.window.title.flatMap { $0.isEmpty ? nil : $0 } ?? model.name, lit = isOver || model.over == one.id
        VStack(spacing: 6) {
            Button(action: go) {
                VStack(spacing: 6) {
                    if model.pictured { picture.frame(width: PreviewView.picture.width, height: PreviewView.picture.height) }
                    Text(title).font(theme.font(11.5, .semibold)).lineLimit(1).truncationMode(.middle).frame(width: PreviewView.picture.width)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            HStack(spacing: 3) { ForEach(DockPlace.allCases, id: \.self) { place in PlaceButton(place: place, theme: theme) { put(place) } } }
                .opacity(lit ? 1 : 0.5)
        }
        .padding(8)
        .background { RoundedRectangle(cornerRadius: theme.kit == .liquid ? 18 : 8, style: .continuous).fill(Color(theme.text).opacity(lit ? 0.12 : Theme.trayTint * 0.6)) }
        .onHover { isOver = $0 }
        .animation(Motion.spring, value: isOver)
    }

    /// Until it is there, and for a window that opened seconds ago, the app's icon.
    @ViewBuilder private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        if let image = model.pictures[one.id] {
            Image(decorative: image, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fit).clipShape(shape)
        } else {
            let frame = one.window.frame, scale = min(PreviewView.picture.width / max(frame.width, 1), PreviewView.picture.height / max(frame.height, 1), 1)
            shape.fill(Color(model.theme.text).opacity(0.08)).frame(width: frame.width * scale, height: frame.height * scale)
                .overlay { if let icon = model.icon { Image(nsImage: icon).resizable().frame(width: 36, height: 36) } }
        }
    }
}

/// A screen, with the part filled that the window would take.
private struct PlaceButton: View {
    static let size = CGSize(width: 18, height: 13)
    var place: DockPlace
    var theme: Theme
    var action: () -> Void
    @State private var isOver = false

    var body: some View {
        let inner = CGSize(width: Self.size.width - 4, height: Self.size.height - 4), part = place.part, ink = Color(isOver ? theme.accent : theme.text)
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(ink.opacity(0.6), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.2).fill(ink).frame(width: inner.width * part.width, height: inner.height * part.height)
                    .offset(x: 2 + inner.width * part.minX, y: 2 + inner.height * part.minY)
            }
            .frame(width: Self.size.width, height: Self.size.height).contentShape(Rectangle().inset(by: -2))
        }
        .buttonStyle(.plain)
        .onHover { isOver = $0 }
        .help(place.name)
        .accessibilityLabel(place.name)
    }
}

/// Opens and closes them, and does what is clicked.
@MainActor
final class DockPreviews {
    /// Of a tile whose app runs: the app, how it is shown, and where. Nil: nothing to show.
    var tile: (String) -> (app: String, name: String, icon: NSImage?, anchor: DockAnchor)? = { _ in nil }
    /// What the bar and the dock leave of the display a window is on.
    var room: (CGRect) -> CGRect? = { _ in nil }
    var goToDesktop: (Int) -> Void = { _ in }
    /// A window couldn't be reached to be put somewhere.
    var onFixed: () -> Void = {}
    /// A window comes to the front.
    var onGo: () -> Void = {}
    /// Opened or closed.
    var onChange: () -> Void = {}
    var theme = Theme.classic { didSet { model?.theme = theme } }

    private var resting = DockResting()
    private var due: DispatchWorkItem?
    private let panel = DockPanel(takesKeys: false)
    private var model: PreviewModel?
    private var shown: String?
    private var taking: Task<Void, Never>?
    private var reaching = 0
    /// The pointer is on the panel: that it left the dock, told late, doesn't count.
    private var isOver = false

    var isOpen: Bool { panel.isOpen }
    /// The tile whose windows show.
    var open: String? { panel.isOpen ? shown : nil }
    var frame: CGRect? { panel.frame }

    init() { panel.onDismiss = { [weak self] _ in self?.stop() } }

    func pointer(_ at: DockResting.At) {
        if isOver, at == .away { return }
        resting.pointer(at, now: Self.now)
        follow()
    }

    /// A click, a drag, a menu, or the dock gone.
    func stop() {
        resting.stop()
        follow()
    }

    /// The dock's tiles have moved, or one is gone.
    func tilesChanged() {
        guard let shown, panel.isOpen else { return }
        guard let tile = tile(shown) else { return stop() }
        if let size = panel.frame?.size { panel.move(to: tile.anchor.frame(size)) }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    private func follow() {
        due?.cancel()
        due = nil
        if let next = resting.due {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.resting.tick(now: Self.now)
                    self.follow()
                }
            }
            due = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(next - Self.now, 0), execute: work)
        }
        guard resting.showing != shown else { return }
        shown = resting.showing
        taking?.cancel()
        taking = nil
        guard let id = shown, let tile = tile(id) else { return close() }
        // Asked off the main thread: an app may take its time.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let windows = AppWindows.shown(of: tile.app).map { PreviewWindow(window: $0.window, process: $0.process) }
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.shown == id { self?.show(windows, of: id) } } }
        }
    }

    private func close() {
        guard panel.isOpen else { return }
        panel.close()
        isOver = false
        model = nil
        onChange()
    }

    private func show(_ windows: [PreviewWindow], of id: String) {
        guard !windows.isEmpty, let tile = tile(id) else { return close() }
        let pictured = Capture.allowed, columns = PreviewView.columns(windows.count, pictured: pictured, in: tile.anchor.room.width)
        let model = PreviewModel(theme: theme, name: tile.name, icon: tile.icon, windows: windows, pictured: pictured, columns: columns)
        func view(_ scrolls: Bool) -> PreviewView {
            PreviewView(model: model, scrolls: scrolls, go: { [weak self] in self?.go($0) }, put: { [weak self] in self?.put($0, $1) }, allow: { [weak self] in
                self?.stop()
                Capture.requestAccess()
            })
        }
        let whole = DropPanel.size(view(false), width: PreviewView.width(columns)), size = CGSize(width: whole.width, height: min(whole.height, tile.anchor.room.height))
        self.model = model
        panel.open(view(whole.height > size.height), at: tile.anchor.frame(size)) { [weak self] over in
            // Not while it fades away.
            guard let self, panel.isOpen else { return }
            isOver = over
            pointer(over ? .panel : .away)
        }
        onChange()
        if pictured { taking = take(windows.map(\.id), model) }
    }

    private func take(_ ids: [Int], _ model: PreviewModel) -> Task<Void, Never> {
        Capture.windows(ids, within: PreviewView.picture) { [weak model] id, image in model?.pictures[id] = image }
    }

    private func go(_ one: PreviewWindow) {
        stop()
        onGo()
        reach(one) { _ in }
    }

    private func put(_ one: PreviewWindow, _ place: DockPlace) {
        let model = model
        onGo()
        reach(one, missed: { [weak self] in self?.onFixed() }) { [weak self] window in
            guard let self, let room = self.room(one.window.frame) else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                AppWindows.put(window, at: place.frame(in: room))
                // As it looks there.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { if let model, self.model === model, model.pictured { self.taking = self.take([one.id], model) } } }
            }
        }
    }

    /// Brings it to the front, from a hidden app and from another desktop too, for at most 3 s; then `then`, on the main thread.
    /// When it can't be told from another, only its app comes forward, and `missed` is told.
    private func reach(_ one: PreviewWindow, missed: @escaping @MainActor () -> Void = {}, then: @escaping @MainActor (AppWindowRef) -> Void) {
        reaching += 1
        let app = NSRunningApplication(processIdentifier: one.process)
        // One that is there to be seen is found at once or not at all.
        let number = reaching, until = Self.now + (one.window.onScreen && app?.isHidden != true ? 0.3 : 3)
        if app?.isHidden == true { app?.unhide() }
        func look(_ first: Bool) {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let window = AppWindows.find(one.window, of: one.process)
                if let window { AppWindows.raise(window, of: one.process) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.reaching == number else { return }
                        if let window { return then(window) }
                        if Self.now > until {
                            app?.activate(options: [])
                            return missed()
                        }
                        if first, !one.window.onScreen, let desktop = one.window.desktop { self.goToDesktop(desktop) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { look(false) }
                    }
                }
            }
        }
        look(true)
    }
}
