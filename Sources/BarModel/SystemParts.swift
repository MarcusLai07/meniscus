// What System's tile can show side by side (docs/WIDGETS.md, "What a tile shows"). Pure.

import CoreGraphics

public enum SystemPart: String, CaseIterable, Sendable {
    /// In the order they stand in.
    case cpu, heat, graphics, memory, disk, network

    public var name: String {
        switch self {
        case .cpu: "CPU"
        case .heat: "Heat"
        case .graphics: "Graphics"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        }
    }

    public static let usual: [SystemPart] = [.cpu, .heat, .graphics, .memory]

    /// Those chosen, in their own order; the usual ones when none is.
    public static func chosen(stored: [String]?) -> [SystemPart] {
        let chosen = allCases.filter { stored?.contains($0.rawValue) == true }
        return chosen.isEmpty ? usual : chosen
    }

    /// With one more, or one less. The last one stays.
    public static func changed(_ parts: [SystemPart], _ part: SystemPart, on: Bool) -> [SystemPart] {
        let next = allCases.filter { $0 == part ? on : parts.contains($0) }
        return next.isEmpty ? parts : next
    }

    /// How wide the tile is for so many, with icons of 48 points. One has a tile like any other.
    public static func width(_ count: Int) -> CGFloat? { count > 1 ? CGFloat(count) * 38 + 10 : nil }
}
