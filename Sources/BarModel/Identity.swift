// Stable identities for items between scans (docs/ENGINE.md 4.1). Pure.

import CoreGraphics

public enum Identity {
    static let appleHost = "com.apple.MenuBarAgent"
    static let applePrefix = "com.apple.menuextra."
    static let overflowPrefix = "menu-bar-overflow-indicator"

    /// One ID per raw item, in the same order. The key is the Accessibility identifier when
    /// there is one; otherwise `#n`, the item's place among that owner's items without an
    /// identifier, counted from the left by distance from its own display's right edge, so
    /// that items read on different displays still count in bar order.
    public static func assign(_ raw: [RawItem], displays: [DisplayInfo]) -> [ItemID] {
        var ids = [ItemID?](repeating: nil, count: raw.count)
        var unnamed: [String: [(index: Int, fromRight: CGFloat)]] = [:]
        for (index, item) in raw.enumerated() {
            if let identifier = item.identifier, !identifier.isEmpty {
                ids[index] = ItemID(owner: item.owner, key: identifier)
            } else {
                let home = Layout.home(of: item.frame, in: displays)
                let fromRight = (home?.frame.maxX ?? 0) - item.frame.minX
                unnamed[item.owner, default: []].append((index, fromRight))
            }
        }
        for (owner, entries) in unnamed {
            for (ordinal, entry) in entries.sorted(by: { $0.fromRight > $1.fromRight }).enumerated() {
                ids[entry.index] = ItemID(owner: owner, key: "#\(ordinal)")
            }
        }
        return ids.map { $0! }
    }

    public static func kind(of id: ItemID) -> Kind {
        guard id.owner == appleHost else { return .thirdParty }
        if id.key.hasPrefix(applePrefix) { return .apple(String(id.key.dropFirst(applePrefix.count))) }
        if id.key.hasPrefix(overflowPrefix) { return .overflow(expanded: id.key.hasSuffix("expanded")) }
        return .thirdParty
    }
}
