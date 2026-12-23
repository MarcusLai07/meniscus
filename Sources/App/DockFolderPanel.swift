// A folder's panel above its tile (docs/DOCK.md, "Folders"): an app folder's apps, or what is in a Finder folder, as a grid with
// search, sorting and a filter by kind. A Finder folder can be walked into, with the way back shown, and opened in Finder.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
final class FolderModel: ObservableObject {
    enum State: Equatable { case reading, read, refused, gone }
    /// One step of the way to what shows: the pinned folder first.
    struct Step: Equatable {
        var name: String
        var url: URL?
    }

    @Published var theme: Theme
    @Published var isGroup: Bool
    @Published var steps: [Step]
    @Published var state = State.reading
    @Published var entries: [DockEntry] = []
    @Published var search = ""
    /// An app folder's, as it is being typed.
    @Published var name: String
    @Published var kind: DockEntry.Kind?
    @Published var sort: DockSort { didSet { Self.lastSort = sort } }
    /// Rows of the grid, the same while it is open, so that it doesn't jump as the person types.
    @Published var rows = 2
    /// For a picture of it: the entry under the pointer.
    var over: String?
    /// Typing goes to the name first, after Rename.
    var naming = false
    var icon: (DockEntry) -> NSImage? = { entry in NSWorkspace.shared.icon(forFile: entry.id.hasPrefix("/") ? entry.id : DockWatch.url(entry.id)?.path ?? "") }

    /// Kept until Meniscus quits.
    private static var lastSort = DockSort.name

    init(theme: Theme, isGroup: Bool, name: String, url: URL? = nil) {
        (self.theme, self.isGroup, self.name, steps, sort) = (theme, isGroup, name, [Step(name: name, url: url)], Self.lastSort)
    }

    var shown: [DockEntry] { DockFolder.shown(entries, search: search, kind: kind, sort: sort) }
}

struct FolderView: View {
    static let columns = 5, cell = CGSize(width: 74, height: 84), gap: CGFloat = 4
    static func width(_ theme: Theme) -> CGFloat { CGFloat(columns) * cell.width + CGFloat(columns - 1) * gap + theme.panel.padding.leading + theme.panel.padding.trailing }

    @ObservedObject var model: FolderModel
    var open: (DockEntry) -> Void = { _ in }
    /// Back to one of the steps.
    var back: (Int) -> Void = { _ in }
    var openInFinder: (URL) -> Void = { _ in }
    /// The name is as it should be.
    var rename: () -> Void = {}
    var takeOut: (DockEntry) -> Void = { _ in }
    private enum Field { case name, search }
    @FocusState private var field: Field?

    var body: some View {
        let theme = model.theme, shown = model.shown, kinds = DockFolder.kinds(in: model.entries)
        PanelChrome(theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                header
                search
                HStack(spacing: 6) {
                    Text("Sort").font(theme.font(11.5)).foregroundStyle(Color(theme.secondaryText))
                    DockChoice(label: "Sort by", selection: $model.sort, options: (model.isGroup ? [.name, .date] : DockSort.allCases).map { ($0, $0.title) }, theme: theme)
                    Spacer(minLength: 0)
                    Text(model.state == .read ? "\(shown.count)" : "").font(theme.font(11.5, digits: true)).foregroundStyle(Color(theme.secondaryText)).accessibilityLabel("\(shown.count) shown")
                }
                if kinds.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        DockChoice(label: "Show", selection: $model.kind, options: [(nil, "All")] + kinds.map { ($0, $0.name) }, theme: theme)
                    }
                    .frame(height: 22)
                }
                content(shown).frame(height: CGFloat(model.rows) * (Self.cell.height + Self.gap) - Self.gap)
            }
        }
        .onAppear {
            field = model.naming ? .name : .search
        }
    }

    @ViewBuilder private var header: some View {
        let own = model.theme, heading = own.cut?.heading, theme = heading == .band || heading == .tab ? own.onField(0) : own
        HStack(spacing: 8) {
            Group { if model.isGroup {
                TextField("Name", text: $model.name).textFieldStyle(.plain).font(theme.font(theme.panel.title, .bold)).focused($field, equals: .name)
                    .onSubmit { rename(); field = .search }
                    .onChange(of: field) { old, _ in if old == .name { rename() } }
                    .accessibilityLabel("Folder's name")
            } else {
                // The way there: the pinned folder, the one before and this one. What is between is a click back at a time.
                HStack(spacing: 4) {
                    let count = model.steps.count
                    ForEach(Array(model.steps.enumerated()).filter { $0.offset == 0 || $0.offset >= count - 2 }, id: \.offset) { index, step in
                        if index > 1, index == count - 2 { Text("…").font(theme.font(12, .medium)).foregroundStyle(Color(theme.secondaryText)) }
                        if index > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(theme.secondaryText)) }
                        let last = index == model.steps.count - 1
                        Button { back(index) } label: {
                            Text(step.name).font(theme.font(last ? theme.panel.title : 12, last ? .bold : .medium)).lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(Color(last ? theme.text : theme.secondaryText)).contentShape(Rectangle())
                        }
                        // Not `disabled`, which would dim the title.
                        .buttonStyle(.plain).allowsHitTesting(!last).layoutPriority(last ? 1 : 0)
                    }
                }
            } }
            .foregroundStyle(Color(theme.text)).fixedSize(horizontal: heading == .tab && model.isGroup, vertical: false).folderTab(own)
            Spacer(minLength: 0)
            if let url = model.steps.last?.url { SmallButton(title: "Open in Finder", theme: heading == .tab ? own : theme) { openInFinder(url) }.fixedSize() }
        }
        .frame(height: heading == .tab ? 30 : 24).padding(.bottom, heading == .band ? 10 : 0).heads(heading == .band || heading == .ruled)
    }

    private var search: some View {
        let theme = model.theme
        return HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(theme.secondaryText))
            TextField("", text: $model.search, prompt: Text("Search").foregroundStyle(Color(theme.secondaryText))).textFieldStyle(.plain).font(theme.font(13)).focused($field, equals: .search)
                // Return opens the first that is left.
                .onSubmit { if !model.search.isEmpty, let first = model.shown.first { open(first) } }
                .accessibilityLabel("Search")
            if !model.search.isEmpty {
                Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color(theme.secondaryText)).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(theme.block(theme.kit == .standard ? 7 : 15).fill(theme.tray))
    }

    @ViewBuilder private func content(_ shown: [DockEntry]) -> some View {
        let theme = model.theme
        switch model.state {
        case .reading: Color.clear
        case .gone: note("questionmark.folder", "This folder can't be found. It may be on a disk that isn't connected.")
        case .refused: note("lock", "Meniscus may not look into this folder. It still opens in Finder, and can be allowed in System Settings › Privacy & Security › Files & Folders.")
        case .read where model.entries.isEmpty: note("folder", "Nothing in here.")
        case .read where shown.isEmpty: note("magnifyingglass", "Nothing like that.")
        case .read:
            ScrollView(.vertical) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell.width), spacing: Self.gap), count: Self.columns), alignment: .leading, spacing: Self.gap) {
                    ForEach(shown) { entry in
                        FolderCell(entry: entry, icon: model.icon, lit: model.over == entry.id, theme: theme) { open(entry) }
                            .contextMenu {
                                Button("Open") { open(entry) }
                                if model.isGroup { Button("Take Out of Folder") { takeOut(entry) } } else { Button("Show in Finder") { openInFinder(URL(fileURLWithPath: entry.id)) } }
                            }
                    }
                }
            }
            .scrollIndicators(.automatic)
        }
    }

    private func note(_ symbol: String, _ text: String) -> some View { VStack { PanelNote(symbol: symbol, text: text, theme: model.theme); Spacer(minLength: 0) } }
}

private struct FolderCell: View {
    var entry: DockEntry
    var icon: (DockEntry) -> NSImage?
    var lit: Bool
    var theme: Theme
    var open: () -> Void
    @State private var isOver = false
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 4) {
            Group { if let image = image ?? (lit ? icon(entry) : nil) { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit) } else { Color.clear } }
                .frame(width: 44, height: 44)
            // One long word is cut in the middle, not broken over two lines.
            Text(entry.name).font(theme.font(10.5, .medium)).lineLimit(entry.name.contains(" ") ? 2 : 1).truncationMode(.middle).multilineTextAlignment(.center).frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.top, 6).padding(.horizontal, 3)
        .frame(width: FolderView.cell.width, height: FolderView.cell.height)
        .background(theme.block(theme.kit == .standard ? 7 : 14).fill(Color(theme.text).opacity(isOver || lit ? 0.12 : 0)))
        .contentShape(Rectangle())
        // Read when it comes into view.
        .onAppear { if image == nil { image = icon(entry) } }
        .onHover { isOver = $0 }
        .onTapGesture(perform: open)
        .onDrag { NSItemProvider(object: (entry.id.hasPrefix("/") ? URL(fileURLWithPath: entry.id) : DockWatch.url(entry.id) ?? URL(fileURLWithPath: "/")) as NSURL) }
        .help(entry.name)
        .accessibilityElement(children: .ignore).accessibilityLabel(entry.name).accessibilityAddTraits(.isButton).accessibilityAction(.default, open)
    }
}

/// Opens one at a time, and does what is clicked in it.
@MainActor
final class DockFolderPanels {
    /// Where an item's tile is; nil when it has none any more.
    var anchor: (DockItem) -> DockAnchor? = { _ in nil }
    /// The same folder with another name; or without an app, which goes back on the dock.
    var onRename: (DockItem, String) -> DockItem = { item, _ in item }
    var onTakeOut: (DockItem, String) -> DockItem? = { item, _ in item }
    /// Something in it opened an app.
    var onBringsForward: () -> Void = {}
    var onChange: () -> Void = {}
    var theme = Theme.classic { didSet { model?.theme = theme } }

    private let panel = DockPanel(takesKeys: true)
    private var model: FolderModel?
    private(set) var item: DockItem?
    /// Which reading is the last asked for.
    private var reading = 0

    var isOpen: Bool { panel.isOpen }
    var frame: CGRect? { panel.frame }

    init() {
        panel.onDismiss = { [weak self] escaped in
            guard let self else { return }
            // macOS may be asking whether the folder may be read: a click on its answer isn't one elsewhere.
            if !escaped, self.model?.state == .reading { return }
            // Escape leaves the name as it was.
            if escaped { self.model?.name = self.model?.steps.first?.name ?? "" }
            self.close()
        }
    }

    /// A second click on its tile closes it.
    func toggle(_ item: DockItem, name: String, url: URL?) {
        if isOpen, self.item == item { close() } else { open(item, name: name, url: url) }
    }

    func open(_ item: DockItem, name: String, url: URL?, naming: Bool = false) {
        guard anchor(item) != nil else { return }
        let model = FolderModel(theme: theme, isGroup: item.kind == .appFolder, name: name, url: url)
        model.naming = naming
        (self.item, self.model) = (item, model)
        read(first: true)
        // A folder that takes long to read, or that macOS asks about, opens meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in MainActor.assumeIsolated { if self?.model === model, model.state == .reading { self?.show() } } }
    }

    func close() {
        guard model != nil else { return }
        rename()
        (model, item) = (nil, nil)
        reading += 1
        guard panel.isOpen else { return }
        panel.close()
        onChange()
    }

    /// The dock's tiles have moved, or its own is gone.
    func tilesChanged() {
        guard let item, panel.isOpen else { return }
        guard let anchor = anchor(item) else { return close() }
        if let size = panel.frame?.size { panel.move(to: anchor.frame(size)) }
    }

    private func view(_ model: FolderModel) -> FolderView {
        FolderView(model: model, open: { [weak self] in self?.opened($0) }, back: { [weak self] index in
            guard let model = self?.model, model.steps.indices.contains(index) else { return }
            model.steps.removeLast(model.steps.count - 1 - index)
            self?.walked()
        }, openInFinder: { [weak self] url in
            DockPlaces.showInFinder(url)
            self?.left()
        }, rename: { [weak self] in self?.rename() }, takeOut: { [weak self] entry in
            guard let self, let item = self.item else { return }
            guard let next = self.onTakeOut(item, entry.id) else { return self.close() }
            self.item = next
            self.read(first: false)
        })
    }

    private func rename() {
        guard let model, let item, model.isGroup else { return }
        let name = model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != model.steps[0].name else { return }
        self.item = onRename(item, name)
        model.steps[0].name = name
    }

    private func show() {
        guard let model, let item, let anchor = anchor(item) else { return close() }
        let view = view(model)
        panel.open(view, at: anchor.frame(DockPanel.size(view, width: FolderView.width(theme), in: anchor.room)))
        onChange()
    }

    private func walked() {
        guard let model else { return }
        (model.search, model.kind, model.entries, model.state) = ("", nil, [], .reading)
        read(first: false)
    }

    private func read(first: Bool) {
        guard let model, let item else { return }
        reading += 1
        let number = reading, url = model.steps.last?.url, apps = item.kind == .appFolder ? (item.holds ?? []).compactMap(\.app) : nil
        func done(_ entries: [DockEntry], _ state: FolderModel.State) {
            guard self.reading == number, self.model === model else { return }
            let alone = DockFolder.kinds(in: model.entries).count > 1
            (model.entries, model.state) = (entries, state)
            if let kind = model.kind, !entries.contains(where: { $0.kind == kind }) { model.kind = nil }
            if first { model.rows = min(max((entries.count + FolderView.columns - 1) / FolderView.columns, 2), 4) }
            // As high as it is now, with the row of kinds or without.
            if first || !panel.isOpen || alone != (DockFolder.kinds(in: entries).count > 1) { show() }
        }
        if let apps { return done(apps.compactMap(DockPlaces.entry), .read) }
        guard let url else { return done([], .gone) }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DockPlaces.entries(in: url) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch result {
                    case let .success(entries): done(entries, .read)
                    case let .failure(error): done([], (error as? CocoaError)?.code == .fileReadNoSuchFile ? .gone : .refused)
                    }
                }
            }
        }
    }

    private func opened(_ entry: DockEntry) {
        guard let model else { return }
        if model.isGroup {
            DockActions.open(entry.id)
        } else if entry.kind == .folder {
            model.steps.append(.init(name: entry.name, url: URL(fileURLWithPath: entry.id)))
            return walked()
        } else {
            DockPlaces.open(URL(fileURLWithPath: entry.id))
        }
        left()
    }

    private func left() {
        close()
        onBringsForward()
    }
}
