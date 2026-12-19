import BarModel
import Foundation
import Testing

@Suite("The real Dock's settings, saved and put back")
struct DockSettingsTests {
    let hide: [DockWrite] = [.bool("autohide", true), .number("autohide-delay", 1000)]
    func system(_ autohide: Bool?, _ delay: Double?) -> DockSystem { DockSystem(autohide: autohide, delay: delay, saved: 0) }

    @Test("A Dock that can be used is taken, and how it was is kept")
    func takesADockThatCanBeUsedAndKeepsHowItWas() {
        #expect(DockSettings.turningOn(found: system(nil, nil), kept: nil) == .take(keep: system(nil, nil), write: hide))
        #expect(DockSettings.turningOn(found: system(true, 0.2), kept: nil) == .take(keep: system(true, 0.2), write: hide))
    }

    @Test("A Dock hidden already, by another dock app or one that has quit, is used as it is")
    func usesADockHiddenAlreadyAsItIs() {
        #expect(DockSettings.turningOn(found: system(true, 1000), kept: nil) == .asItIs)
        #expect(DockSettings.turningOn(found: system(true, 60), kept: nil) == .asItIs)
        #expect(DockSettings.turningOn(found: system(false, 1000), kept: nil) == .take(keep: system(false, 1000), write: hide))
    }

    @Test("After a crash, what was kept stays")
    func afterACrashWhatWasKeptStays() {
        #expect(DockSettings.turningOn(found: system(true, 1000), kept: system(false, nil)) == .carryOn)
        // Something put the Dock back meanwhile: hide it again, and the older record stays.
        #expect(DockSettings.turningOn(found: system(nil, nil), kept: system(true, 0.2)) == .take(keep: system(true, 0.2), write: hide))
    }

    @Test("It is put back exactly, what was never set included")
    func putsBackExactlyUnsetIncluded() {
        #expect(DockSettings.puttingBack(system(nil, nil)) == [.remove("autohide"), .remove("autohide-delay")])
        #expect(DockSettings.puttingBack(system(true, 0.2)) == [.bool("autohide", true), .number("autohide-delay", 0.2)])
        #expect(DockSettings.puttingBack(system(false, nil)) == [.bool("autohide", false), .remove("autohide-delay")])
    }

    @Test("What was kept is stored and read back")
    func isStoredAndReadBack() throws {
        let kept = system(true, nil)
        #expect(try JSONDecoder().decode(DockSystem.self, from: JSONEncoder().encode(kept)) == kept)
    }

    @Test("A switch written as text, as `defaults write` without -bool leaves it, is read as macOS reads it")
    func textSwitches() {
        for text in ["1", "YES", "yes", "true", "TRUE"] { #expect(DockSettings.flag(text) == true) }
        for text in ["0", "NO", "no", "false"] { #expect(DockSettings.flag(text) == false) }
        #expect(DockSettings.flag("maybe") == nil)
        #expect(DockSettings.flag("") == nil)
    }
}
