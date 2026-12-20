import BarModel
import CoreGraphics
import Testing

/// A 1470 × 956 display with a 33 pt bar, and a dock of twelve tiles whose capsule starts 78 pt above the bottom.
private let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33)
private let dock = Dock.layout(tiles: 12, size: 48, on: display)
private let floor = dock.capsule.minY - 8
private let rooms = [DockRoom(display: display, layout: dock)]

@Suite("Where a window under the dock goes")
struct DockClearedTests {
    @Test("One that ends above it stays")
    func above() {
        #expect(DockClearing.cleared(CGRect(x: 400, y: 100, width: 600, height: floor - 100), resized: false, rooms: rooms) == nil)
    }

    @Test("One beside the capsule stays, down to the edge")
    func beside() {
        #expect(DockClearing.cleared(CGRect(x: 0, y: 500, width: dock.capsule.minX - 1, height: 456), resized: false, rooms: rooms) == nil)
    }

    @Test("Dragged there, it moves up as it is")
    func dragged() {
        let window = CGRect(x: 400, y: 500, width: 600, height: 440)
        #expect(DockClearing.cleared(window, resized: false, rooms: rooms) == CGRect(x: 400, y: floor - 440, width: 600, height: 440))
    }

    @Test("Resized there, it is shortened from where its top is")
    func resized() {
        let window = CGRect(x: 400, y: 100, width: 600, height: 840)
        #expect(DockClearing.cleared(window, resized: true, rooms: rooms) == CGRect(x: 400, y: 100, width: 600, height: floor - 100))
    }

    @Test("Zoomed to the whole display, it ends above the dock")
    func zoomed() {
        #expect(DockClearing.cleared(CGRect(x: 0, y: 33, width: 1470, height: 923), resized: true, rooms: rooms) == CGRect(x: 0, y: 33, width: 1470, height: floor - 33))
    }

    @Test("Dragged there and too tall to fit, it goes to the top and is shortened")
    func tooTall() {
        #expect(DockClearing.cleared(CGRect(x: 400, y: 120, width: 600, height: 900), resized: false, rooms: rooms) == CGRect(x: 400, y: 33, width: 600, height: floor - 33))
    }

    @Test("Resized so low that little would be left, it moves up instead")
    func resizedLow() {
        let window = CGRect(x: 400, y: floor - 40, width: 600, height: 120)
        #expect(DockClearing.cleared(window, resized: true, rooms: rooms) == CGRect(x: 400, y: floor - 120, width: 600, height: 120))
    }

    @Test("It counts for the display most of it is on, and not where no dock is always up")
    func displays() {
        let right = DisplayInfo(id: 2, frame: CGRect(x: 1470, y: 0, width: 1470, height: 956), barHeight: 24)
        let window = CGRect(x: 1300, y: 500, width: 900, height: 456)
        #expect(DockClearing.cleared(window, resized: false, rooms: rooms + [DockRoom(display: right, layout: nil)]) == nil)
        let both = rooms + [DockRoom(display: right, layout: Dock.layout(tiles: 12, size: 48, on: right))]
        #expect(DockClearing.cleared(window, resized: false, rooms: both)?.maxY == floor)
    }

    @Test("One that goes on onto a display below is left")
    func below() {
        let under = DisplayInfo(id: 2, frame: CGRect(x: 0, y: 956, width: 1470, height: 956), barHeight: 24)
        let window = CGRect(x: 400, y: 500, width: 600, height: 700)
        #expect(DockClearing.cleared(window, resized: false, rooms: rooms + [DockRoom(display: under, layout: nil)]) == nil)
    }
}

@Suite("Following windows around the dock")
struct DockClearingTests {
    private let under = CGRect(x: 400, y: 100, width: 600, height: 840)
    private var short: CGRect { CGRect(x: 400, y: 100, width: 600, height: floor - 100) }

    @Test("Nothing is settled while the button is down, nor before the window has been still")
    func waits() {
        var clearing = DockClearing<Int>()
        clearing.changed(1, resized: false, now: 0)
        #expect(clearing.due(now: 1, pressed: true) == [:])
        clearing.changed(1, resized: false, now: 1)
        #expect(clearing.due(now: 1.1, pressed: false) == [:])
        #expect(clearing.due(now: 1.3, pressed: false) == [1: false])
        #expect(clearing.due(now: 2, pressed: false) == [:], "told once")
    }

    @Test("A window resized and moved in one go counts as resized")
    func both() {
        var clearing = DockClearing<Int>()
        clearing.changed(1, resized: true, now: 0)
        clearing.changed(1, resized: false, now: 0.1)
        #expect(clearing.due(now: 1, pressed: false) == [1: true])
    }

    @Test("One that won't go is tried once, until it is somewhere else")
    func resists() {
        var clearing = DockClearing<Int>()
        #expect(clearing.settle(1, at: under, resized: true, rooms: rooms, now: 0) == short)
        clearing.went(1, from: under, to: under, now: 0)
        #expect(clearing.settle(1, at: under, resized: true, rooms: rooms, now: 0) == nil)
        let next = under.offsetBy(dx: 30, dy: 0)
        #expect(clearing.settle(1, at: next, resized: true, rooms: rooms, now: 0) != nil)
    }

    @Test("One that its app puts back a moment later is left there, and not pushed for ever")
    func putBack() {
        var clearing = DockClearing<Int>()
        #expect(clearing.settle(1, at: under, resized: true, rooms: rooms, now: 5) == short)
        clearing.went(1, from: under, to: short, now: 5)
        #expect(clearing.settle(1, at: under, resized: true, rooms: rooms, now: 6) == nil)
        #expect(clearing.settle(1, at: under, resized: true, rooms: rooms, now: 60) == nil, "nor later, while it stays there")
        clearing.went(2, from: under, to: short, now: 5)
        #expect(clearing.settle(2, at: under, resized: true, rooms: rooms, now: 30) == short, "dragged there again by the person")
    }

    @Test("One whose app doesn't answer is looked at again, a few times; what it is owed stays")
    func silent() {
        var clearing = DockClearing<Int>(), now = 0.0, looks = 0
        clearing.went(1, from: under, to: short, now: 0)
        clearing.changed(1, resized: true, now: now)
        while clearing.isWaiting, looks < 50 {
            now += 1
            for (id, resized) in clearing.due(now: now, pressed: false) {
                #expect(resized)
                looks += 1
                clearing.silent(id, resized: resized, now: now)
            }
        }
        #expect(looks == 6)
        #expect(clearing.shortened == [1])
        clearing.changed(1, resized: false, now: now)
        #expect(clearing.due(now: now + 1, pressed: false) == [1: false], "it moved: as from the start")
    }

    @Test("A shortened one gets its height back, as far as the display goes")
    func givesBack() {
        var clearing = DockClearing<Int>()
        _ = clearing.settle(1, at: under, resized: true, rooms: rooms, now: 0)
        clearing.went(1, from: under, to: short, now: 0)
        #expect(clearing.shortened == [1])
        #expect(clearing.givingBack(1, at: short, on: display) == under)
        let tall = CGRect(x: 400, y: 120, width: 600, height: 900), fitted = CGRect(x: 400, y: 33, width: 600, height: floor - 33)
        clearing.went(2, from: tall, to: fitted, now: 0)
        #expect(clearing.givingBack(2, at: fitted, on: display) == CGRect(x: 400, y: 33, width: 600, height: 900))
        #expect(clearing.givingBack(2, at: fitted, on: display) == nil, "once")
    }

    @Test("Not one that was moved or resized since, nor one that only moved")
    func keepsHands() {
        var clearing = DockClearing<Int>()
        clearing.went(1, from: under, to: short, now: 0)
        #expect(clearing.givingBack(1, at: short.offsetBy(dx: 50, dy: 0), on: display) == nil)
        clearing.went(2, from: CGRect(x: 400, y: 500, width: 600, height: 440), to: CGRect(x: 400, y: floor - 440, width: 600, height: 440), now: 0)
        #expect(clearing.shortened == [])
    }

    @Test("Shortened twice, it gets back the height from before the first")
    func twice() {
        var clearing = DockClearing<Int>()
        clearing.went(1, from: under, to: short, now: 0)
        let lower = short.offsetBy(dx: 0, dy: 60), shorter = CGRect(x: 400, y: 160, width: 600, height: floor - 160)
        clearing.went(1, from: lower, to: shorter, now: 0)
        let back = clearing.givingBack(1, at: shorter, on: display)
        #expect(back?.height == 796, "840, as far as the display goes")
    }

    @Test("A closed window is forgotten")
    func forgets() {
        var clearing = DockClearing<Int>()
        clearing.went(1, from: under, to: short, now: 0)
        clearing.changed(1, resized: false, now: 0)
        clearing.closed(1)
        #expect(clearing.shortened == [])
        #expect(clearing.due(now: 5, pressed: false) == [:])
    }
}
