// What is known about each running app, so that not every reading has to ask again (research/019).

/// Answers by key. One that was given is kept; a "no" is asked again for the first seconds, since an app can
/// say what it is a moment after it starts, and then once a minute.
public struct Kept<Key: Hashable, Value> {
    private struct Entry {
        var value: Value?
        var first: Double
        var asked: Double
    }

    private var entries: [Key: Entry] = [:]
    private static var young: Double { 10 }
    private static var pause: Double { 60 }

    public init() {}

    /// `now` in seconds, from any clock that only goes forward.
    public mutating func value(for key: Key, now: Double, ask: () -> Value?) -> Value? {
        if let entry = entries[key], entry.value != nil || (now - entry.first > Self.young && now - entry.asked < Self.pause) {
            return entry.value
        }
        let value = ask()
        entries[key] = Entry(value: value, first: entries[key]?.first ?? now, asked: now)
        return value
    }

    /// To ask again at the next use.
    public mutating func forget(_ key: Key) { entries[key] = nil }

    /// Forgets every other key: a number can come back for another app.
    public mutating func keep(only keys: some Sequence<Key>) {
        let keys = Set(keys)
        guard entries.contains(where: { !keys.contains($0.key) }) else { return }
        entries = entries.filter { keys.contains($0.key) }
    }
}
