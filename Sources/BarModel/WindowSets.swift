// The Windows widget's saved sets (docs/widgets/windows.md): which app's windows stood where, as shares of their screen, and which
// of the open ones goes to each place. Never a window's title. Pure.

import CoreGraphics
import Foundation

public struct WindowSet: Codable, Hashable, Sendable, Identifiable {
    public struct Place: Codable, Hashable, Sendable {
        /// The app's bundle identifier.
        public var app: String
        /// Which screen: 0 is the main one.
        public var screen: Int
        /// Where, in shares of the screen's free area.
        public var x, y, width, height: Double

        public init(app: String, screen: Int, frame: CGRect, in area: CGRect) {
            (self.app, self.screen) = (app, screen)
            let across = max(area.width, 1), down = max(area.height, 1)
            (x, y, width, height) = ((frame.minX - area.minX) / across, (frame.minY - area.minY) / down, frame.width / across, frame.height / down)
        }

        public func frame(in area: CGRect) -> CGRect {
            CGRect(x: (area.minX + x * area.width).rounded(), y: (area.minY + y * area.height).rounded(),
                   width: (width * area.width).rounded(), height: (height * area.height).rounded())
        }

        var isSound: Bool {
            !app.isEmpty && app.count <= 200 && (0 ..< 16).contains(screen)
                && [x, y, width, height].allSatisfy { $0.isFinite && abs($0) <= 4 } && width > 0 && height > 0
        }
    }

    public var id: Int
    public var name: String
    /// From front to back, as they were saved.
    public var windows: [Place]

    public init(id: Int, name: String, windows: [Place]) { (self.id, self.name, self.windows) = (id, name, windows) }
}

public enum WindowSets {
    public static let most = 8, windows = 24, letters = 30

    /// A typed name as it is kept; nil when there is nothing to it.
    public static func name(_ typed: String) -> String? {
        let name = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(letters))
        return name.isEmpty ? nil : name
    }

    /// As stored under `windowsSets`: what is unreadable or odd is left out.
    public static func read(_ data: Data?) -> [WindowSet] {
        guard let data, data.count < 1_000_000, let stored = try? JSONDecoder().decode([WindowSet].self, from: data) else { return [] }
        var seen = Set<Int>()
        return Array(stored.compactMap { set -> WindowSet? in
            var set = set
            set.windows = Array(set.windows.filter(\.isSound).prefix(windows))
            guard let name = name(set.name), !set.windows.isEmpty, seen.insert(set.id).inserted else { return nil }
            set.name = name
            return set
        }.prefix(most))
    }

    public static func data(_ sets: [WindowSet]) -> Data? { try? JSONEncoder().encode(sets) }

    /// Nil when there are eight already, no name, or no window.
    public static func adding(_ typed: String, _ places: [WindowSet.Place], to sets: [WindowSet]) -> [WindowSet]? {
        let places = Array(places.filter(\.isSound).prefix(windows))
        guard sets.count < most, let name = name(typed), !places.isEmpty else { return nil }
        return sets + [WindowSet(id: (sets.map(\.id).max() ?? 0) + 1, name: name, windows: places)]
    }

    public static func renaming(_ id: Int, _ typed: String, in sets: [WindowSet]) -> [WindowSet] {
        guard let name = name(typed) else { return sets }
        return sets.map { $0.id == id ? WindowSet(id: id, name: name, windows: $0.windows) : $0 }
    }

    public static func removing(_ id: Int, from sets: [WindowSet]) -> [WindowSet] { sets.filter { $0.id != id } }

    /// Which open window goes to each saved place: several of one app in their order. `open`: each window's app, front to back.
    public static func match(_ places: [WindowSet.Place], open: [String]) -> [(place: Int, window: Int)] {
        var free: [String: [Int]] = [:]
        for (index, app) in open.enumerated() { free[app, default: []].append(index) }
        return places.indices.compactMap { place in
            guard var mine = free[places[place].app], !mine.isEmpty else { return nil }
            let window = mine.removeFirst()
            free[places[place].app] = mine
            return (place, window)
        }
    }

    /// What is said after a set was put back.
    public static func said(moved: Int, of all: Int) -> String {
        if moved == 0 { return "None of its apps are open." }
        if moved < all { return "Moved \(moved) of \(all). The others aren’t open or won’t move." }
        return moved == 1 ? "Moved 1 window." : "Moved \(moved) windows."
    }
}
