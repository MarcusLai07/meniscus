import BarModel
import Foundation
import Testing

@Suite("The app's own releases")
struct ReleaseTests {
    private static let digest = String(repeating: "0a", count: 32)

    private func answer(tag: String = "v0.3.0", name: String = "Meniscus-0.3.0.zip", url: String = "https://api.github.com/assets/1", size: Int = 5,
                        digest: String? = "sha256:" + Self.digest, draft: Bool = false, pre: Bool = false) -> Data {
        let digest = digest.map { "\"\($0)\"" } ?? "null"
        return Data("""
        {"tag_name": "\(tag)", "body": "- One\\n- Two", "draft": \(draft), "prerelease": \(pre), "other": 1,
         "assets": [{"name": "notes.txt", "url": "https://api.github.com/assets/0", "size": 1, "digest": null},
                    {"name": "\(name)", "url": "\(url)", "size": \(size), "digest": \(digest)}]}
        """.utf8)
    }

    private func release(_ version: String) -> Release {
        Release(version: Version(version)!, notes: "", zip: URL(string: "https://api.github.com/assets/1")!, size: 5, digest: Self.digest)
    }

    @Test("Versions go by number, not by letter")
    func order() {
        #expect(Version("0.10.0")! > Version("0.9.2")!)
        #expect(Version("1.0")! == Version("1.0.0")!)
        #expect(Version("0.2.0")! < Version("0.2.1")!)
        #expect(!(Version("0.2.0")! < Version("0.2.0")!))
        #expect(Version("0.2.0")!.description == "0.2.0")
    }

    @Test("What isn't a version is none", arguments: ["", "v1", "1..2", "1.2-beta", "1.2.", "-1.2", "1.2.3.4.5", "٣.1", "99999999999999999999"])
    func noVersion(_ text: String) { #expect(Version(text) == nil) }

    @Test("GitHub's answer is read")
    func reads() throws {
        let release = try #require(Release(github: answer()))
        #expect(release.version == Version("0.3.0"))
        #expect(release.notes == "- One\n- Two")
        #expect(release.zip.absoluteString == "https://api.github.com/assets/1")
        #expect(release.size == 5)
        #expect(release.digest == Self.digest)
    }

    @Test("A release that can't be checked or isn't meant for everyone is none")
    func refuses() {
        #expect(Release(github: answer(draft: true)) == nil)
        #expect(Release(github: answer(pre: true)) == nil)
        #expect(Release(github: answer(tag: "0.3.0")) == nil)
        #expect(Release(github: answer(name: "Meniscus-0.2.0.zip")) == nil)
        #expect(Release(github: answer(digest: nil)) == nil)
        #expect(Release(github: answer(digest: "sha256:12")) == nil)
        #expect(Release(github: answer(digest: "md5:" + Self.digest)) == nil)
        #expect(Release(github: answer(size: 0)) == nil)
        #expect(Release(github: Data("Not found".utf8)) == nil)
    }

    @Test("The sign-in goes to GitHub alone", arguments: ["http://api.github.com/assets/1", "https://example.com/assets/1", "https://api.github.com.example.com/1"])
    func host(_ url: String) { #expect(Release(github: answer(url: url)) == nil) }

    @Test("It looks once a day, and again when the clock was set back")
    func due() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(Release.isDue(last: nil, now: now))
        #expect(!Release.isDue(last: now - 3600, now: now))
        #expect(Release.isDue(last: now - 86400, now: now))
        #expect(Release.isDue(last: now + 60, now: now))
    }

    private struct Trouble: LocalizedError { var errorDescription: String? { "No network." } }

    @Test("Only a higher version is offered")
    func offers() {
        let now = Date(timeIntervalSince1970: 0), running = Version("0.3.0")!
        func after(_ release: Release) -> UpdateState { UpdateState.checking.after(.success(release), running: running, byHand: true, now: now) }
        #expect(after(release("0.4.0")).offer == release("0.4.0"))
        #expect(after(release("0.3.0")) == .latest(now))
        #expect(after(release("0.2.0")) == .latest(now))
    }

    @Test("A look that fails by itself is kept quiet, one by hand isn't")
    func fails() {
        let now = Date(), running = Version("0.3.0")!, offered = UpdateState.offered(release("0.4.0"))
        #expect(offered.after(.failure(Trouble()), running: running, byHand: false, now: now) == offered)
        let failed = offered.after(.failure(Trouble()), running: running, byHand: true, now: now)
        #expect(failed == .failed("No network.", release("0.4.0")))
        #expect(failed.offer == release("0.4.0"))
        #expect(UpdateState.installing(release("0.4.0")).offer == nil)
        #expect(UpdateState.installing(release("0.4.0")).isBusy)
    }
}
