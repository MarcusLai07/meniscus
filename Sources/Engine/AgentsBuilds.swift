// Today's Xcode builds, from the list each project keeps in DerivedData (docs/widgets/agents.md). Read only. A list is read
// again only when it has changed.

import BarModel
import Foundation

public final class BuildWatch: @unchecked Sendable {
    private let folder: String
    private let queue = DispatchQueue(label: "agents.builds", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pace: TimeInterval = 0
    private var read: [String: (changed: Date, builds: [BuildResult])] = [:]
    private var told: [BuildResult] = []
    private let tell: @MainActor ([BuildResult]) -> Void

    public init(folder: String, _ tell: @escaping @MainActor ([BuildResult]) -> Void) { (self.folder, self.tell) = (folder, tell) }

    public func start(every: TimeInterval) {
        queue.async { [self] in
            guard every != pace else { return }
            pace = every
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: every, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
        }
    }

    public func stop() {
        queue.async { [self] in
            timer?.cancel()
            (timer, pace, read, told) = (nil, 0, [:], [])
        }
    }

    private func look() {
        let builds = today(Date())
        guard builds != told else { return }
        told = builds
        DispatchQueue.main.async { [tell] in MainActor.assumeIsolated { tell(builds) } }
    }

    /// Newest first.
    private func today(_ now: Date) -> [BuildResult] {
        let midnight = Calendar.current.startOfDay(for: now)
        var all: [BuildResult] = []
        for name in manifests().prefix(500) {
            let path = "\(folder)/\(name)/Logs/Build/LogStoreManifest.plist"
            guard let changed = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, changed >= midnight else { continue }
            if read[name]?.changed != changed {
                let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int ?? 0
                guard size <= 8 * 1_048_576, let data = FileManager.default.contents(atPath: path) else { continue }
                read[name] = (changed, BuildLog.read(data, folder: name))
            }
            all += read[name]?.builds.filter { $0.at >= midnight } ?? []
        }
        return Array(all.sorted { $0.at > $1.at }.prefix(8))
    }

    private func manifests() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] }

    /// For the check: how many lists there are, and how many can be read.
    public static func count(folder: String) -> (found: Int, read: Int) {
        let paths = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).map { "\(folder)/\($0)/Logs/Build/LogStoreManifest.plist" }
            .filter { FileManager.default.fileExists(atPath: $0) }
        let readable = paths.filter { path in
            FileManager.default.contents(atPath: path).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }?["logs"] is [String: Any]
        }
        return (paths.count, readable.count)
    }
}
