import BarModel
import Foundation
import Testing

@Suite("The dock's stored list")
struct DockListTests {
    let folder = DockItem(kind: .folder, place: Data([1, 2]), colour: "accent")

    @Test("What is written is read back")
    func readsWhatItWrote() {
        let items = [DockItem.app("a.one"), folder, DockItem(kind: .appFolder, name: "Tools", holds: [.app("a.two")])]
        #expect(DockList.read(DockList.data(items)) == items)
    }

    @Test("An item that can't be read is left out, and the rest kept in order")
    func keepsTheRestWhenOneItemCannotBeRead() {
        let json = #"[{"kind":"app","app":"a.one"},{"kind":"widget"},{"kind":"app","app":"a.two"}]"#
        #expect(DockList.read(Data(json.utf8)) == [.app("a.one"), .app("a.two")])
        #expect(DockList.read(nil) == [])
        #expect(DockList.read(Data("x".utf8)) == [])
    }

    @Test("Copying the apps again only adds what is missing, after the last app")
    func addingOnlyAddsWhatIsMissing() {
        #expect(DockList.adding(["a.one", "a.three", "a.two", "a.four"], to: [.app("a.two"), folder, .app("a.one")])
            == [.app("a.two"), folder, .app("a.one"), .app("a.three"), .app("a.four")])
    }

    @Test("An app is pinned once, where it is put, and unpinned")
    func pinsOnceAndUnpins() {
        let items = [DockItem.app("a.one"), .app("a.two"), folder]
        #expect(DockList.pinning("a.three", at: nil, in: items) == [.app("a.one"), .app("a.two"), .app("a.three"), folder])
        #expect(DockList.pinning("a.two", at: 0, in: items) == [.app("a.two"), .app("a.one"), folder])
        #expect(DockList.unpinning("a.one", in: items) == [.app("a.two"), folder])
    }

    @Test("The macOS Dock's apps: Finder first, then its list, each once")
    func readsTheMacOSDocksApps() {
        func entry(_ bundle: String) -> [String: Any] { ["tile-data": ["bundle-identifier": bundle]] }
        let list: [Any] = [entry("a.one"), ["tile-data": [String: Any]()], "x", entry("a.two"), entry("a.one"), entry("com.apple.finder")]
        #expect(DockList.macOSApps(list) == ["com.apple.finder", "a.one", "a.two"])
        #expect(DockList.macOSApps(nil) == ["com.apple.finder"])
    }

    @Test("Changing an icon leaves the app where it is")
    func icons() {
        let items: [DockItem] = [.app("a"), .app("b")]
        let b = DockItem(kind: .app, app: "b", icon: Data([1]))
        #expect(DockList.settingIcon(Data([1]), for: "b", in: items) == [.app("a"), b])
        #expect(DockList.settingIcon(nil, for: "b", in: [.app("a"), b]) == items)
        #expect(DockList.settingIcon(Data([1]), for: "c", in: items) == items)
    }

    @Test("A pinned app that moves keeps its picture")
    func movingKeepsTheItem() {
        let a = DockItem(kind: .app, app: "a", icon: Data([1]))
        #expect(DockList.pinning("a", at: 1, in: [a, .app("b")]) == [.app("b"), a])
    }
}
