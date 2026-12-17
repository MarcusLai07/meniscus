// Windows on every desktop leave with the one that slides away, and the next one's bar comes in without them (research 024). So
// each desktop keeps a stand-in of our bar, which comes in with it.

/// What to do with the stand-ins of one display once a slide has landed.
public struct Landing: Equatable, Sendable {
    /// For each, whether it shows from now on; nil for one too many.
    public var shows: [Bool?]
    /// The desktop that shows has none yet.
    public var needsOne: Bool

    public init(shows: [Bool?], needsOne: Bool) { (self.shows, self.needsOne) = (shows, needsOne) }

    /// `here`: for each stand-in, whether it is on screen at its bar's place. `said`: whether macOS says that its desktop is the one
    /// that shows, which is right some 50 ms later. While they differ and none is here, nothing can be told yet: nil.
    /// `stays`: whether the bar is always there on that desktop. Over a full-screen app it comes and goes, and a stand-in
    /// would lie on the app.
    public init?(here: [Bool], said: [Bool]? = nil, stays: Bool = true) {
        if !here.contains(true), said?.contains(true) == true { return nil }
        let first = stays ? here.firstIndex(of: true) : nil
        self.init(shows: here.enumerated().map { index, isHere in isHere ? (index == first ? false : nil) : true }, needsOne: stays && first == nil)
    }
}
