// Settings for one run of `--panels` or the showcase, kept in memory: what the person chose doesn't show in the pictures, and
// nothing is written over it.

import Foundation

/// Every typed read and write of `UserDefaults` goes through these three (tried 2026-12-28). With a suite for each run instead,
/// macOS keeps an empty file for each, also once it is emptied.
final class PassingDefaults: UserDefaults {
    private var kept: [String: Any] = [:]
    private let lock = NSLock()

    /// The suite has no settings. It is only there so that a write that got past these wouldn't reach the app's own.
    init() { super.init(suiteName: "com.marcuslai.Meniscus.pictures")! }

    override func object(forKey key: String) -> Any? { lock.withLock { kept[key] } }
    override func set(_ value: Any?, forKey key: String) { lock.withLock { kept[key] = value } }
    override func removeObject(forKey key: String) { lock.withLock { kept[key] = nil } }
}
