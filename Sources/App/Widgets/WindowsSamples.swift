// Made-up states of the Windows widget for `--panels`: the switcher and the drag's pool shown in a card.

import BarModel
import SwiftUI

enum WindowsSample {
    case switcher, drag

    static let switcherWidth = SwitcherView.size(columns: 3, rows: 2).width + 32

    static var sets: [WindowSet] {
        let area = CGRect(x: 0, y: 0, width: 100, height: 100)
        func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> WindowSet.Place {
            .init(app: "example.app", screen: 0, frame: CGRect(x: x, y: y, width: width, height: height), in: area)
        }
        return [WindowSet(id: 1, name: "Writing", windows: [place(0, 0, 68, 100), place(68, 0, 32, 100)]),
                WindowSet(id: 2, name: "Design", windows: [place(0, 0, 50, 100), place(50, 0, 50, 50), place(50, 50, 50, 50)])]
    }

    @MainActor @ViewBuilder func view(_ theme: Theme) -> some View {
        switch self {
        case .switcher:
            let made: [(String, String, UInt32)] = [("Lantern", "Autumn draft", 0x3E7BFA), ("Harbour", "Inbox", 0x8A56D6), ("Quill", "Notes for Monday", 0xE0662F),
                                                    ("Tally", "December", 0x2FB46E), ("Lantern", "Cover page", 0x3E7BFA)]
            SwitcherView(theme: theme, items: made.indices.map { SwitcherItem(id: $0, app: made[$0].0, title: made[$0].1, isAway: $0 == 4, colour: RGBA(made[$0].2)) },
                         chosen: 1, columns: 3, rows: 2)
        case .drag:
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Drag to an edge", theme: theme)
                ZStack(alignment: .topLeading) {
                    theme.block(12).fill(theme.tray)
                    WindowPool(theme: theme).frame(width: 137, height: 154).offset(x: 6, y: 8)
                    MadeUpWindow(colour: RGBA(0x8A56D6)).frame(width: 130, height: 90).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).offset(x: 40, y: 45)
                    Image(systemName: "cursorarrow").font(.system(size: 20, weight: .bold)).offset(x: 16, y: 78)
                }
                .frame(height: 170)
                Text("\(theme.cut == nil ? "The liquid" : "The colour") shows where it will land. Let go to put it there, clear of the dock.")
                    .font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
