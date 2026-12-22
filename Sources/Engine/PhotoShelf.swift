// The photo library, for the Photos widget: which albums there are, one album's photos without videos and screenshots, and
// their pictures at the size asked for. Reads only. Nothing here asks for permission but `request`.

import AppKit
import Photos

public enum PhotoAccess: Sendable {
    case ask, denied, limited, full
    public var reads: Bool { self == .limited || self == .full }
}

public struct PhotoAlbum: Identifiable, Equatable, Sendable {
    public static let recents = PhotoAlbum(id: "recents", name: "Recents"), favourites = PhotoAlbum(id: "favourites", name: "Favourites")
    public var id: String
    public var name: String
    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

public struct PhotoItem: @unchecked Sendable {
    public var id: String
    public var date: Date?
    fileprivate var asset: PHAsset?
    public init(id: String, date: Date?) { (self.id, self.date) = (id, date) }
}

/// One album's photos, newest first. A photo is fetched only when it is asked for.
public struct PhotoRoll: @unchecked Sendable {
    public var album: PhotoAlbum
    fileprivate var photos: PHFetchResult<PHAsset>?

    public var count: Int { photos?.count ?? 0 }

    public func item(_ index: Int) -> PhotoItem? {
        guard let photos, index >= 0, index < photos.count else { return nil }
        let asset = photos.object(at: index)
        var item = PhotoItem(id: asset.localIdentifier, date: asset.creationDate)
        item.asset = asset
        return item
    }

    public func index(of id: String) -> Int? {
        guard let photos, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let index = photos.index(of: asset)
        return index == NSNotFound ? nil : index
    }
}

@MainActor
public final class PhotoShelf: NSObject {
    private static let queue = DispatchQueue(label: "photos", qos: .utility)
    private var manager: PHCachingImageManager?
    /// The request under each name, so that a newer one ends the older.
    private var requests: [String: PHImageRequestID] = [:]
    private var watcher: Watcher?

    public nonisolated static var access: PhotoAccess {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: .ask
        case .authorized: .full
        case .limited: .limited
        default: .denied
        }
    }

    /// Puts macOS's question. Only for a click on the card's button.
    public static func request(then: @escaping @MainActor () -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { @Sendable _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
        }
    }

    /// The albums, and the photos of one; Recents if that one is gone. Only while access is given.
    public static func load(_ id: String, keeping shown: String?, then: @escaping @MainActor ([PhotoAlbum], PhotoRoll, Int?) -> Void) {
        queue.async {
            guard access.reads else { return }
            let (albums, roll) = read(id)
            // Where the photo that was shown is now.
            let kept = shown.flatMap(roll.index(of:))
            DispatchQueue.main.async { MainActor.assumeIsolated { then(albums, roll, kept) } }
        }
    }

    private nonisolated static func read(_ id: String) -> ([PhotoAlbum], PhotoRoll) {
        var collections: [String: PHAssetCollection] = [:], own: [PhotoAlbum] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { collection, index, stop in
            let name = String((collection.localizedTitle ?? "").prefix(40))
            guard !name.isEmpty else { return }
            collections[collection.localIdentifier] = collection
            own.append(PhotoAlbum(id: collection.localIdentifier, name: name))
            if own.count >= 200 { stop.pointee = true }
        }
        own.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let albums = [PhotoAlbum.recents, .favourites] + own
        let album = albums.first { $0.id == id } ?? .recents
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d && !((mediaSubtypes & %d) != 0)", PHAssetMediaType.image.rawValue, PHAssetMediaSubtype.photoScreenshot.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let smart: PHAssetCollectionSubtype? = album.id == PhotoAlbum.recents.id ? .smartAlbumUserLibrary : album.id == PhotoAlbum.favourites.id ? .smartAlbumFavorites : nil
        let collection = smart.flatMap { PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: $0, options: nil).firstObject } ?? collections[album.id]
        return (albums, PhotoRoll(album: album, photos: collection.map { PHAsset.fetchAssets(in: $0, options: options) }))
    }

    /// A picture that fills `pixels`. A rough one may come first. From iCloud only if `network`.
    public func image(_ item: PhotoItem, as name: String, pixels: CGSize, network: Bool, then: @escaping @MainActor (NSImage) -> Void) {
        guard let asset = item.asset else { return }
        let manager = manager ?? PHCachingImageManager()
        self.manager = manager
        cancel(name)
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = network
        requests[name] = manager.requestImage(for: asset, targetSize: pixels, contentMode: .aspectFill, options: options) { @Sendable image, _ in
            guard let image else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { then(image) } }
        }
    }

    public func cancel(_ name: String) {
        if let request = requests.removeValue(forKey: name) { manager?.cancelImageRequest(request) }
    }

    /// Tells when the library changes. Only while access is given.
    public func watch(_ changed: @escaping @MainActor () -> Void) {
        guard watcher == nil, Self.access.reads else { return }
        let watcher = Watcher(changed)
        PHPhotoLibrary.shared().register(watcher)
        self.watcher = watcher
    }

    public func stop() {
        requests.keys.map { $0 }.forEach(cancel)
        manager?.stopCachingImagesForAllAssets()
        manager = nil
        if let watcher { PHPhotoLibrary.shared().unregisterChangeObserver(watcher) }
        watcher = nil
    }

    private final class Watcher: NSObject, PHPhotoLibraryChangeObserver {
        private let changed: @MainActor () -> Void
        init(_ changed: @escaping @MainActor () -> Void) { self.changed = changed }

        func photoLibraryDidChange(_ change: PHChange) {
            DispatchQueue.main.async { [changed] in MainActor.assumeIsolated { changed() } }
        }
    }
}
