// Photos (docs/widgets/photos.md): one album on the tile, turning, and large on the card. The library is read by the Engine's
// `PhotoShelf`; nothing is asked for but by the card's button.

import AppKit
import BarModel
import Engine
import SwiftUI

final class PhotosWidget: Widget {
    @Published private(set) var access = PhotoAccess.ask
    @Published private(set) var albums: [PhotoAlbum] = []
    @Published private(set) var album = PhotoAlbum.recents
    /// Nil until the album is read.
    @Published private(set) var count: Int?
    @Published private(set) var index = 0
    @Published private(set) var date: Date?
    @Published private(set) var small: NSImage?
    @Published private(set) var large: NSImage?
    /// The next few, by where they are in the album.
    @Published private(set) var thumbnails: [(index: Int, image: NSImage?)] = []
    @Published private(set) var minutes = 30

    private var isSample = false
    private let shelf = PhotoShelf()
    private var roll: PhotoRoll?
    private var shownID: String?
    private var era = 0
    private var timer: Timer?, settling: Timer?

    init(_ host: WidgetHost) { super.init(.photos, host: host, symbol: "photo") }

    // MARK: Life

    override func start() {
        guard !isSample else { return }
        minutes = PhotoTurns.interval(host.defaults.object(forKey: "photosEvery") as? Int)
        load()
    }

    override func stop() {
        era += 1
        for timer in [timer, settling] { timer?.invalidate() }
        (timer, settling) = (nil, nil)
        shelf.stop()
        roll = nil
        (albums, count, index, date, small, large, thumbnails, shownID) = ([], nil, 0, nil, nil, nil, [], nil)
    }

    override func opened() {
        guard isOn, !isSample else { return }
        turnEvery()
        if PhotoShelf.access != access || roll == nil { load() } else { picture() }
    }

    override func closed() {
        guard !isSample else { return }
        for name in ["large", "thumb0", "thumb1", "thumb2", "thumb3"] { shelf.cancel(name) }
        (large, thumbnails) = (nil, [])
        turnEvery()
    }

    private func load() {
        guard isOn, !isSample else { return }
        access = PhotoShelf.access
        guard access.reads else {
            shelf.stop()
            roll = nil
            (albums, count, small, large, thumbnails) = ([], nil, nil, nil, [])
            return
        }
        shelf.watch { [weak self] in self?.changed() }
        let era = era, chosen = host.defaults.string(forKey: "photosAlbum") ?? PhotoAlbum.recents.id
        PhotoShelf.load(chosen, keeping: shownID) { [weak self] albums, roll, kept in
            guard let self, era == self.era, self.isOn else { return }
            self.take(albums, roll, kept)
        }
    }

    /// The library changes in bursts, while it syncs.
    private func changed() {
        settling?.invalidate()
        settling = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.load() } }
    }

    private func take(_ albums: [PhotoAlbum], _ roll: PhotoRoll, _ found: Int?) {
        self.roll = roll
        if self.albums != albums { self.albums = albums }
        if album != roll.album { album = roll.album }
        if count != roll.count { count = roll.count }
        // The same photo, if it is still there.
        let kept = found ?? min(index, max(roll.count - 1, 0))
        if index != kept { index = kept }
        if roll.count == 0 { (date, small, large, thumbnails, shownID) = (nil, nil, nil, [], nil) }
        picture()
        turnEvery()
    }

    /// Turns by itself only while nobody is looking at the card.
    private func turnEvery() {
        timer?.invalidate()
        timer = nil
        guard isOn, !isSample, !isOpen, minutes > 0, (count ?? 0) > 1 else { return }
        let timer = Timer(timeInterval: Double(minutes) * 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.go(1) } }
        timer.tolerance = Double(minutes) * 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The pictures of where it is, at the sizes that show.
    private func picture() {
        guard isOn, !isSample, let roll, let item = roll.item(index) else { return }
        shownID = item.id
        if date != item.date { date = item.date }
        let era = era, open = isOpen
        // Fetched from iCloud only while the card is open.
        shelf.image(item, as: "small", pixels: CGSize(width: 128, height: 128), network: open) { [weak self] image in
            if let self, era == self.era { self.small = image }
        }
        guard open else { return }
        shelf.image(item, as: "large", pixels: CGSize(width: 600, height: 380), network: true) { [weak self] image in
            if let self, era == self.era, self.isOpen { self.large = image }
        }
        let next = PhotoTurns.after(index, of: roll.count)
        thumbnails = next.map { at in (at, thumbnails.first { $0.index == at }?.image) }
        for (slot, at) in next.enumerated() {
            guard let item = roll.item(at) else { continue }
            shelf.image(item, as: "thumb\(slot)", pixels: CGSize(width: 136, height: 96), network: true) { [weak self] image in
                guard let self, era == self.era, self.isOpen, let place = self.thumbnails.firstIndex(where: { $0.index == at }) else { return }
                self.thumbnails[place].image = image
            }
        }
    }

    // MARK: Doing

    func allow() {
        let era = era
        PhotoShelf.request { [weak self] in
            if let self, era == self.era { self.load() }
        }
    }

    func go(_ step: Int) { show(PhotoTurns.index(index, by: step, of: count ?? 0)) }

    func show(_ next: Int) {
        guard next != index, next >= 0, next < count ?? 0 else { return }
        // Its small one serves until the large one comes.
        large = thumbnails.first { $0.index == next }?.image
        index = next
        picture()
    }

    func choose(album id: String) {
        guard id != album.id else { return }
        if let chosen = albums.first(where: { $0.id == id }) { album = chosen }
        guard !isSample else { return }
        host.defaults.set(id, forKey: "photosAlbum")
        (index, shownID, large, thumbnails) = (0, nil, nil, [])
        load()
    }

    func set(minutes next: Int) {
        minutes = next
        host.defaults.set(next, forKey: "photosEvery")
        turnEvery()
    }

    func openPhotos() {
        OtherApp.open("com.apple.Photos")
        host.closeCard()
    }

    // MARK: Drawing

    override var note: String { "Shows photos from the Photos library, without videos and screenshots. It needs your yes for Photos, and changes nothing." }
    override func settings(_ theme: Theme) -> AnyView? { AnyView(PhotosSettings(widget: self, theme: theme)) }
    override func card(_ theme: Theme) -> AnyView { AnyView(PhotosCard(widget: self, theme: theme)) }

    override func tile(_ look: TileLook) -> AnyView { AnyView(PhotosTile(widget: self, look: look)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now
        func sample(access: PhotoAccess = .full, count: Int? = 64, change: (PhotosWidget) -> Void = { _ in }) -> Widget {
            let widget = PhotosWidget(host)
            widget.isSample = true
            widget.access = access
            if access.reads {
                widget.albums = [.recents, .favourites, PhotoAlbum(id: "s", name: "Summer")]
                widget.album = PhotoAlbum(id: "s", name: "Summer")
                widget.count = count
                if (count ?? 0) > 0 {
                    (widget.index, widget.date) = (7, now.addingTimeInterval(-86400 * 528))
                    (widget.small, widget.large) = (MadeUpPhoto.image(0), MadeUpPhoto.image(0))
                    widget.thumbnails = (1 ... 4).map { (7 + $0, MadeUpPhoto.image($0)) }
                }
            }
            change(widget)
            return widget
        }
        return [
            ("album", sample()),
            ("chosen only", sample(access: .limited, count: 3) {
                ($0.album, $0.index) = (.recents, 0)
                $0.thumbnails = Array($0.thumbnails.prefix(2))
            }),
            ("empty", sample(count: 0) { $0.album = .favourites }),
            ("reading", sample(count: nil)),
            ("ask", sample(access: .ask)),
            ("denied", sample(access: .denied)),
        ]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let access = PhotoShelf.access
        let permission = switch access {
        case .ask: "not asked yet"
        case .denied: "not allowed"
        case .limited: "allowed for the photos chosen"
        case .full: "allowed"
        }
        var lines = ["app open: \(AppScripts.isOpen("com.apple.Photos") ? "yes" : "no")", "permission: \(permission)"]
        guard access.reads else { return lines }
        let chosen = host.defaults.string(forKey: "photosAlbum") ?? PhotoAlbum.recents.id
        let found = await withCheckedContinuation { done in
            PhotoShelf.load(chosen, keeping: nil) { albums, roll, _ in done.resume(returning: (albums.count, roll.count)) }
        }
        lines.append("\(found.0) albums, \(found.1) photos in the one chosen")
        return lines
    }
}
