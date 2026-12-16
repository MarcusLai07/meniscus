// Tests for the YouTube Music widget's rules (docs/MUSIC.md).

import CoreGraphics
import Foundation
import Testing
@testable import BarModel

private let start = Date(timeIntervalSince1970: 1_000_000)
private let song = Song(title: "Song", artist: "Artist", length: 200)

@Suite struct SignInAddressTests {
    @Test func knowsGooglesPagesAndTheWaysOut() {
        func url(_ text: String) -> URL { URL(string: text)! }
        #expect(MusicSite.isSignIn(MusicSite.signIn) && MusicSite.staysInside(MusicSite.signIn))
        // The way back survives as one value inside the other.
        let back = URLComponents(url: MusicSite.signIn, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "continue" }?.value
        #expect(back.flatMap { URLComponents(string: $0)?.queryItems?.last?.value } == "https://music.youtube.com/")
        #expect(MusicSite.isSignIn(url("https://accounts.google.com.my/ServiceLogin")))
        #expect(!MusicSite.isSignIn(url("https://accounts.google.example.com/ServiceLogin")))
        #expect(!MusicSite.isSignIn(url("http://accounts.google.com/ServiceLogin")) && !MusicSite.isSignIn(MusicSite.home))
        #expect(MusicSite.isSignOut(url("https://music.youtube.com/logout?next=x")))
        #expect(MusicSite.isSignOut(url("https://www.youtube.com/logout")) && MusicSite.isSignOut(url("https://accounts.google.com/Logout")))
        #expect(!MusicSite.isSignIn(url("https://accounts.google.com/Logout")))
        #expect(!MusicSite.isSignOut(MusicSite.home) && !MusicSite.isSignOut(url("https://example.com/logout")))
    }
}

@Suite struct PlaybackTests {
    @Test func movesOnlyWhilePlayingAndStopsAtTheEnd() {
        let playing = Playback(song: song, playing: true, position: 10, at: start)
        #expect(playing.position(now: start.addingTimeInterval(5)) == 15)
        #expect(playing.position(now: start.addingTimeInterval(500)) == 200)
        // A clock set back must not run the song backwards.
        #expect(playing.position(now: start.addingTimeInterval(-5)) == 10)
        let paused = playing.switched(playing: false, now: start.addingTimeInterval(5))
        #expect(paused.position(now: start.addingTimeInterval(60)) == 15)
        #expect(paused.fraction(now: start) == 0.075)
    }

    @Test func anAdDoesNotMoveTheSong() {
        let ad = Playback(song: song, playing: true, ad: true, position: 40, at: start)
        #expect(ad.position(now: start.addingTimeInterval(15)) == 40)
    }

    @Test func unknownLengthGivesNoFraction() {
        let live = Playback(song: Song(title: "Live", artist: ""), playing: true, position: 10, at: start)
        #expect(live.position(now: start.addingTimeInterval(1000)) == 1010)
        #expect(live.fraction(now: start) == 0)
        #expect(Playback().fraction(now: start) == 0)
    }

    @Test func resumesWhereItWasUnlessItWasEnding() {
        #expect(Resume(song: song, video: "a", position: 42).start == 42)
        #expect(Resume(song: song, video: "a", position: 198).start == 0)
        #expect(Resume(song: Song(title: "", artist: ""), video: "a", position: 42).start == 42)
    }

    @Test func sleepsOnlyAfterAQuietSpell() {
        var sleep = MusicSleep(after: 600)
        #expect(sleep.due == nil)
        sleep.note(busy: false, now: start)
        // More reports while idle don't push it back.
        sleep.note(busy: false, now: start.addingTimeInterval(300))
        #expect(sleep.due == start.addingTimeInterval(600))
        sleep.note(busy: true, now: start.addingTimeInterval(400))
        #expect(sleep.due == nil)
        sleep.note(busy: false, now: start.addingTimeInterval(500))
        #expect(sleep.due == start.addingTimeInterval(1100))
    }
}

@Suite struct MusicSiteTests {
    @Test func buildsAWatchAddress() {
        #expect(MusicSite.watch(video: "a-_1", list: nil).absoluteString == "https://music.youtube.com/watch?v=a-_1")
        #expect(MusicSite.watch(video: "a&b", list: "L").absoluteString == "https://music.youtube.com/watch?v=a%26b&list=L")
    }

    @Test(arguments: [
        "https://music.youtube.com/library", "https://accounts.google.com/signin", "https://accounts.google.com.my/accounts/SetSID",
        "https://accounts.google.de/accounts/SetSID", "https://accounts.google.co.uk/x", "https://www.youtube.com/signin?next=x", "about:blank",
    ]) func keepsTheMusicAndSignIn(_ address: String) throws {
        #expect(MusicSite.staysInside(try #require(URL(string: address))))
    }

    @Test(arguments: [
        "https://accounts.google.evil.com/", "https://accounts.google.xyz/", "https://music.youtube.com.evil.com/", "http://music.youtube.com/",
        "https://www.youtube.com/watch?v=a", "https://policies.google.com/terms", "file:///etc/hosts", "https://accounts.google.evil.de/",
    ]) func sendsTheRestToTheBrowser(_ address: String) throws {
        #expect(!MusicSite.staysInside(try #require(URL(string: address))))
    }
}

@Suite struct MusicPlaceTests {
    private let display = CGRect(x: -1470, y: 163, width: 1470, height: 956)
    private let usable = CGRect(x: -1470, y: 196, width: 1470, height: 850)

    @Test func staysWhereItWasPutAndOnTheDisplay() {
        let size = CGSize(width: 300, height: 120)
        #expect(CardPlace.frame(x: 100, y: 200, size: size, display: display, usable: usable) == CGRect(x: -1370, y: 363, width: 300, height: 120))
        // Unfolding near the bottom right moves it up and left as far as needed.
        let open = CardPlace.frame(x: 1300, y: 800, size: CGSize(width: 420, height: 640), display: display, usable: usable)
        #expect(open == CGRect(x: -428, y: 398, width: 420, height: 640))
        // Taller than the room: the top stays reachable.
        let tall = CardPlace.frame(x: 0, y: 0, size: CGSize(width: 420, height: 2000), display: display, usable: usable)
        #expect(tall.minY == 204)
    }

    @Test func widgetsShareTheRoomLeft() throws {
        let snapshot = try #require(snapshots(externalBar).first { $0.display.id == external.id })
        func xs(_ widgets: [[CGFloat]], _ spans: [ClosedRange<CGFloat>]) -> [CGFloat?] {
            Arrange.place(widgets: widgets, in: spans, snapshot: snapshot, theme: .classic).map { $0?.minX }
        }
        // Side by side with the theme's gap between them.
        #expect(xs([[30], [200, 60]], [100...400]) == [100, 134])
        // The second falls back to its small size, then to nothing.
        #expect(xs([[30], [200, 60]], [100...200]) == [100, 134])
        #expect(xs([[30], [200, 60]], [100...150]) == [100, nil])
        // One that fits nowhere leaves its room to the next.
        #expect(xs([[500], [40]], [100...200]) == [nil, 100])
        // The first gap can be too small for one and right for the other.
        #expect(xs([[30], [200, 60]], [100...140, 300...600]) == [100, 300])
    }

    @Test func widgetsHaveAHome() throws {
        let snapshot = try #require(snapshots(externalBar).first { $0.display.id == external.id })
        func rects(_ widgets: [[CGFloat]], _ spans: [ClosedRange<CGFloat>], _ homes: [CGFloat?], start: CGFloat? = nil) -> [CGRect?] {
            Arrange.place(widgets: widgets, homes: homes, start: start, in: spans, snapshot: snapshot, theme: .classic)
        }
        func xs(_ widgets: [[CGFloat]], _ spans: [ClosedRange<CGFloat>], _ homes: [CGFloat?], start: CGFloat? = nil) -> [CGFloat?] {
            rects(widgets, spans, homes, start: start).map { $0?.minX }
        }
        // Shorter menus don't pull it back; longer ones push it.
        #expect(xs([[], [76]], [102...900], [nil, 643]) == [nil, 643])
        #expect(xs([[], [76]], [700...900], [nil, 643]) == [nil, 700])
        // Something now sits in its place: the nearest room.
        #expect(xs([[], [76]], [102...650, 690...900], [nil, 643]) == [nil, 690])
        #expect(xs([[], [76]], [102...680, 790...900], [nil, 643]) == [nil, 604])
        // Without a home: after the row's start, or else before it.
        #expect(xs([[], [76], [200, 48]], [102...900], [nil, 300, nil], start: 300) == [nil, 300, 380])
        #expect(xs([[35]], [102...280], [nil], start: 300) == [245])
        // One that comes in later doesn't move it, though it is more wanted.
        #expect(xs([[35], [76]], [102...900], [nil, 643], start: 643) == [723, 643])
        // Unless there is room for only one.
        #expect(xs([[35], [76]], [643...720], [nil, 643], start: 643) == [643, nil])
        // Fewer icons at home are better than all of them elsewhere, but only dots aren't.
        #expect(rects([[84, 44, 16]], [102...250, 600...650], [600]) == [CGRect(x: 600, y: 3, width: 44, height: 24)])
        #expect(xs([[84, 44, 16]], [102...250, 600...620], [600]) == [166])
        #expect(xs([[200, 48]], [102...250, 600...700], [610]) == [610])
        // Nor may it keep a place past the end of the bar's room.
        #expect(xs([[76]], [102...700], [650]) == [624])
    }

    @Test func theRowStandsStill() {
        var homes = Arrange.Homes()
        let tiles: [CGFloat] = [76], lights: [CGFloat] = [35], music: [CGFloat] = [200, 48]
        func at(_ x: CGFloat) -> CGRect { CGRect(x: x, y: 3, width: 1, height: 24) }
        // Room for the longest name from the start, so shorter and equal ones don't move it.
        homes.settle(edge: 180, longer: 60)
        #expect(homes.start == 240)
        homes.settle(edge: 170, longer: 60)
        homes.settle(edge: 238, longer: 60)
        #expect(homes.homes(of: [[], tiles, []], first: 1) == [nil, 240, nil])
        // Another gets its home once the row is in order, and loses it when it is gone.
        homes.learn([[], tiles, music], at: [nil, at(500), at(580)], first: 1)
        #expect(homes.each == [nil, 240, nil])
        homes.learn([[], tiles, music], at: [nil, at(240), at(320)], first: 1)
        #expect(homes.each == [nil, 240, 320])
        homes.learn([lights, tiles, music], at: [at(524), at(240), at(320)], first: 1)
        #expect(homes.each == [524, 240, 320])
        homes.learn([[], tiles, music], at: [nil, at(240), nil], first: 1)
        #expect(homes.each == [nil, 240, 320])
        // An app that reaches further moves the start, and what was before it.
        homes.settle(edge: 330, longer: 60)
        #expect(homes.start == 330)
        #expect(homes.homes(of: [[], tiles, music], first: 1) == [nil, 330, nil])
    }
}
