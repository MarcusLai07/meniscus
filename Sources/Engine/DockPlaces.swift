// Folders and files on this Mac, for the dock (docs/DOCK.md, "Folders" and "Drops"): kept as bookmarks, which follow one that is
// moved or renamed, read for a folder's panel, and moved into a folder. macOS asks the person about Downloads, Documents and the
// Desktop the first time one is read.

import AppKit
import BarModel
import UniformTypeIdentifiers

public enum DockPlaces {
    public static func item(_ url: URL) -> DockItem? {
        guard let place = try? url.bookmarkData() else { return nil }
        return DockItem(kind: isFolder(url) ? .folder : .file, place: place)
    }

    /// A folder, and not an app or a document that is one inside.
    public static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    /// Where it is now, and what it is called. No place: it is gone, or on a disk that isn't connected. Off the main thread.
    public static func find(_ place: Data) -> (url: URL?, name: String) {
        var stale = false
        let url = try? URL(resolvingBookmarkData: place, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale)
        if let url, (try? url.checkResourceIsReachable()) == true { return (url, FileManager.default.displayName(atPath: url.path)) }
        let name = URL.resourceValues(forKeys: [.localizedNameKey, .nameKey], fromBookmarkData: place).flatMap { $0.localizedName ?? $0.name }
        return (nil, name ?? url?.lastPathComponent ?? "Folder")
    }

    /// What is in a folder, without what Finder hides. Off the main thread. Throws when it may not be read.
    public static func entries(in folder: URL) throws -> [DockEntry] {
        let keys: [URLResourceKey] = [.localizedNameKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .contentTypeKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]).map { url in
            let values = try? url.resourceValues(forKeys: Set(keys)), folder = values?.isDirectory == true && values?.isPackage != true
            return DockEntry(id: url.path, name: values?.localizedName ?? url.lastPathComponent, kind: folder ? .folder : kind(values?.contentType),
                             size: folder ? nil : values?.fileSize, date: values?.contentModificationDate)
        }
    }

    /// An app folder's app. Nil when it isn't on this Mac.
    public static func entry(app: String) -> DockEntry? {
        guard let url = DockWatch.url(app), let name = DockWatch.look(app)?.name else { return nil }
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return DockEntry(id: app, name: name, kind: .app, date: values?.contentModificationDate)
    }

    private static func kind(_ type: UTType?) -> DockEntry.Kind {
        guard let type else { return .other }
        if type.conforms(to: .application) { return .app }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .sound }
        if type.conforms(to: .audiovisualContent) { return .video }
        return type.conforms(to: .content) || type.conforms(to: .text) ? .document : .other
    }

    /// Whether files let go on a folder would be moved there, as on the same disk, or copied, as Finder does from another one.
    public static func copies(_ files: [URL], into folder: URL) -> Bool {
        func disk(_ url: URL) -> NSObject? { (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject }
        guard let there = disk(folder) else { return false }
        return files.contains { disk($0) != there }
    }

    /// Into the folder, never in place of what is there: a name that is taken gets a number. What is in it already stays as it is.
    /// Then, on the main thread, how many went and how many couldn't.
    public static func move(_ files: [URL], into folder: URL, done: @escaping (_ went: Int, _ failed: Int) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let manager = FileManager.default, home = folder.standardizedFileURL.resolvingSymlinksInPath()
            var went = 0, failed = 0
            for file in files {
                // Itself, if it is a link, and not what it points to.
                let from = file.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(file.lastPathComponent)
                if from.deletingLastPathComponent().path == home.path { continue }
                do {
                    // A folder can't go into itself.
                    if home.path == from.path || home.path.hasPrefix(from.path + "/") { throw CocoaError(.fileWriteInvalidFileName) }
                    let taken = Set(try manager.contentsOfDirectory(atPath: home.path))
                    let target = home.appendingPathComponent(DockFolder.free(file.lastPathComponent, taken: taken))
                    // Both fail rather than replace what is there.
                    if copies([file], into: folder) {
                        // Under another name until it is whole: a copy that fails halfway would look like all of it.
                        let part = home.appendingPathComponent(".meniscus-\(UUID().uuidString)")
                        do {
                            try manager.copyItem(at: file, to: part)
                            try manager.moveItem(at: part, to: target)
                        } catch {
                            try? manager.removeItem(at: part)
                            throw error
                        }
                    } else {
                        try manager.moveItem(at: file, to: target)
                    }
                    went += 1
                } catch {
                    failed += 1
                }
            }
            DispatchQueue.main.async { done(went, failed) }
        }
    }

    public static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    /// A folder's own window in Finder, or the window a file is in with it chosen.
    public static func showInFinder(_ url: URL) {
        if isFolder(url) { NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration()) }
        else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}
