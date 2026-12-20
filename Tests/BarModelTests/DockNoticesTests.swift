import BarModel
import Testing

@Suite("Notices above the dock")
struct DockNoticesTests {
    @Test("Each says what it is")
    func words() {
        #expect(DockNotice.volume(0.456, muted: false).text == "46%")
        #expect(DockNotice.volume(0.456, muted: true).text == "Muted")
        #expect(DockNotice.volume(0.456, muted: true).level == 0)
        #expect(DockNotice.volume(0.456, muted: false).level == 0.456)
        #expect(DockNotice.connected("Headphones").text == "Headphones connected")
        #expect(DockNotice.output("Speakers").text == "Sound goes to Speakers")
        #expect(DockNotice.capsLock(true).text == "Caps Lock on")
        #expect(DockNotice.capsLock(false).text == "Caps Lock off")
        #expect(DockNotice.input("Greek").text == "Greek")
        #expect(DockNotice.battery(20).text == "Battery at 20%")
        #expect(DockNotice.output("Speakers").level == nil)
    }

    @Test("It shows for two seconds, and one like it goes on from there")
    func lasts() {
        var notices = DockNotices()
        notices.show(.volume(0.4, muted: false), now: 0)
        #expect(notices.showing == .volume(0.4, muted: false))
        notices.show(.volume(0.5, muted: false), now: 1.5)
        notices.tick(now: 2.1)
        #expect(notices.showing == .volume(0.5, muted: false))
        notices.tick(now: 3.5)
        #expect(notices.showing == nil)
        #expect(notices.ends == nil)
    }

    @Test("Headphones that connect and take the sound say so once")
    func once() {
        var notices = DockNotices()
        notices.show(.connected("Headphones"), now: 0)
        notices.show(.output("Headphones"), now: 0.4)
        #expect(notices.showing == .connected("Headphones"))
        notices.show(.output("Speakers"), now: 1)
        #expect(notices.showing == .output("Speakers"))
        var other = DockNotices()
        other.show(.output("Headphones"), now: 0)
        other.show(.connected("Headphones"), now: 0.4)
        #expect(other.showing == .connected("Headphones"))
        // The volume of what has just come isn't a change of it.
        other.show(.volume(0.3, muted: false), now: 0.6)
        #expect(other.showing == .connected("Headphones"))
        other.show(.volume(0.4, muted: false), now: 1.5)
        #expect(other.showing == .volume(0.4, muted: false))
    }

    @Test("The battery is told of once on its way down past 20%, and not while it charges")
    func battery() {
        func told(_ from: Int?, _ to: Int, charging: Bool = false) -> Bool { DockNotice.batteryLow(from: from, to: to, charging: charging) }
        #expect(told(21, 20))
        #expect(told(23, 18))
        #expect(!told(20, 19))
        #expect(!told(nil, 15), "it was low when we came")
        #expect(!told(21, 20, charging: true))
        #expect(!told(19, 20))
    }

    @Test("Only a device with sound that wasn't there before has connected")
    func devices() {
        let before = [SoundDevice(id: 1, name: "Speakers")]
        let now = before + [SoundDevice(id: 7, name: "Headphones"), SoundDevice(id: 8, name: "Headphones"), SoundDevice(id: 9, name: "Tap", isOurs: true)]
        #expect(SoundDevice.connected(before: before, now: now) == ["Headphones"])
        #expect(SoundDevice.connected(before: now, now: before) == [])
        #expect(SoundDevice.connected(before: before, now: [SoundDevice(id: 5, name: "Speakers")]) == [], "the same one under a new number")
    }
}
