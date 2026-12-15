// `lab music DIR`: can one music.youtube.com page both play and be browsed from a
// background-only process (docs/MUSIC.md)? Signed out, in a session that is thrown away, and
// with the sound held at zero. Shows a small panel for about a minute.

import AppKit
import WebKit

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

var musicLab: MusicLab?

final class MusicLab: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private let folder: URL
    private let panel: NSPanel
    private let web: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    /// Keeps every media element silent, whatever the page sets.
    private static let silence = """
    (() => {
      const p = HTMLMediaElement.prototype, d = Object.getOwnPropertyDescriptor(p, 'volume');
      Object.defineProperty(p, 'volume', { configurable: true, get() { return this.__wanted ?? 1; },
        set(v) { this.__wanted = v; d.set.call(this, 0); } });
      for (const name of ['loadstart', 'loadedmetadata', 'play', 'playing'])
        document.addEventListener(name, (e) => { if (e.target instanceof HTMLMediaElement) d.set.call(e.target, 0); }, true);
    })();
    """

    /// What the pill would need, told by standard media events only.
    private static let bridge = """
    (() => {
      let last = 0;
      const tell = (name) => {
        const v = document.querySelector('video'), m = navigator.mediaSession && navigator.mediaSession.metadata;
        window.webkit.messageHandlers.lab.postMessage({ name, playing: !!v && !v.paused, at: v ? v.currentTime : -1,
          length: v && isFinite(v.duration) ? v.duration : -1, title: m ? m.title : '', artist: m ? m.artist : '', covers: m ? m.artwork.length : 0 });
      };
      for (const name of ['play', 'playing', 'pause', 'ended', 'loadedmetadata']) document.addEventListener(name, () => tell(name), true);
      document.addEventListener('timeupdate', () => { if (Date.now() - last > 5000) { last = Date.now(); tell('time'); } }, true);
    })();
    """

    init(folder: URL) {
        self.folder = folder
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The usual way for an app to say its web view is Safari's engine.
        configuration.applicationNameForUserAgent = "Version/27.0 Safari/605.1.15"
        for script in [Self.silence, Self.bridge] {
            configuration.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 640), configuration: configuration)
        panel = KeyPanel(contentRect: NSRect(x: 60, y: 60, width: 420, height: 640),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        configuration.userContentController.add(self, name: "lab")
        web.navigationDelegate = self
        panel.level = .init(rawValue: 26)
        panel.hidesOnDeactivate = false
        panel.contentView = web
        panel.orderFrontRegardless()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        log("event \(body["name"] ?? "") playing \(body["playing"] ?? "") at \(number(body["at"])) of \(number(body["length"])), "
            + "title \((body["title"] as? String)?.isEmpty == false), artist \((body["artist"] as? String)?.isEmpty == false), covers \(body["covers"] ?? 0)")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { log("failed: \(error.localizedDescription)"); loaded?.resume(); loaded = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { log("failed: \(error.localizedDescription)"); loaded?.resume(); loaded = nil }

    private let start = Date()
    private func log(_ text: String) { print(String(format: "%5.1f s  ", Date().timeIntervalSince(start)) + text) }
    private func number(_ value: Any?) -> String { String(format: "%.1f", (value as? NSNumber)?.doubleValue ?? -1) }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    @MainActor private func js(_ source: String) async -> Any? {
        do { return try await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page) } catch { log("script: \(error)"); return nil }
    }

    @MainActor private func load(_ address: String) async {
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.load(URLRequest(url: URL(string: address)!))
        }
    }

    @MainActor private func picture(_ name: String) async {
        guard let image = try? await web.takeSnapshot(configuration: nil), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return log("no picture \(name)") }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }

    @MainActor private func progress(_ what: String, _ seconds: Double) async {
        let from = await js("return document.querySelector('video')?.currentTime ?? -1") as? Double ?? -1
        await pause(seconds)
        let to = await js("return document.querySelector('video')?.currentTime ?? -1") as? Double ?? -1
        log(String(format: "%@: played %.1f s in %.0f s", what, to - from, seconds))
    }

    /// Search typed with key events given to our own window, the theme's colours laid over the
    /// page, and what the page's process takes.
    @MainActor func look() async {
        await load("https://music.youtube.com/")
        await pause(5)
        // What the gradient's element holds: hiding it whole took the songs with it.
        log("gradient holds: \(await js("return [...document.querySelectorAll('.background-gradient, .immersive-background')].map(e => e.tagName + ' shelves ' + e.querySelectorAll('ytmusic-carousel-shelf-renderer').length).join(', ')") ?? "nil")")
        let css = """
        html { --ytmusic-background: #2E3440 !important; --yt-spec-base-background: #2E3440 !important; --ytmusic-color-black1: #2E3440 !important; --ytmusic-general-background: #2E3440 !important; --ytmusic-nav-bar: #2E3440 !important; --ytmusic-player-bar-background: #3B4252 !important; }
        html, body, #nav-bar-background { background: #2E3440 !important; }
        .background-gradient, .immersive-background { background: none !important; }
        """
        log("styled: \(await js("const s = document.createElement('style'); s.textContent = `\(css)`; document.head.append(s); return true") ?? "nil")")
        await pause(1)
        await picture("4-nord-home")
        log("search opened: \(await js("const b = document.querySelector('ytmusic-search-box'); const i = b && b.querySelector('input'); const t = b && b.querySelector('button, yt-icon-button, .search-icon'); if (t) t.click(); if (i) i.focus(); return [!!b, !!i, !!t].join(' ')") ?? "nil")")
        if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) > 15 {
            panel.makeKey()
            panel.makeFirstResponder(web)
            for (letter, code) in [("j", 38), ("a", 0), ("z", 6), ("z", 6)] as [(String, UInt16)] {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: panel.windowNumber, context: nil, characters: letter,
                                                    charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code) { panel.sendEvent(event) }
                }
                await pause(0.05)
            }
            await pause(2)
            let typed = await js("const i = document.querySelector('ytmusic-search-box input'); return [i ? i.value : 'none', document.activeElement && document.activeElement.tagName].join(' ')")
            log("typed: \(typed ?? "nil")")
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        } else { log("somebody is typing: not tried") }
        await picture("5-search")
        if let pid = web.value(forKey: "_webProcessIdentifier") as? pid_t { print("web process \(pid)"); await pause(6) }
        NSApp.terminate(nil)
    }

    @MainActor func run(video: String) async {
        log("policy prohibited: \(NSApp.activationPolicy() == .prohibited)")
        await load("https://music.youtube.com/")
        await pause(5)
        log("at \(web.url?.host ?? "?")\(web.url?.path ?? "")")
        await picture("1-home-420")
        for width in [520.0, 720.0] {
            panel.setContentSize(NSSize(width: width, height: 640))
            await pause(2)
            await picture("1-home-\(Int(width))")
        }
        panel.setContentSize(NSSize(width: 420, height: 640))

        // Typing: does the panel get the keyboard without taking the app in front's place?
        // Only while nobody is typing.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) > 15 {
            panel.makeKey()
            panel.makeFirstResponder(web)
        }
        await pause(0.3)
        log("key window \(panel.isKeyWindow), our app active \(NSApp.isActive), same app in front \(front == NSWorkspace.shared.frontmostApplication?.processIdentifier)")
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        await pause(0.3)
        log("after showing it again: key window \(panel.isKeyWindow)")

        await load("https://music.youtube.com/watch?v=\(video)")
        await pause(8)
        await picture("2-watch-420")
        log("media session: \(await js("const m = navigator.mediaSession.metadata; return m ? [m.title.length > 0, m.artist.length > 0, m.album.length > 0, m.artwork.length].join(' ') : 'none'") ?? "nil")")
        await progress("panel showing", 6)
        panel.orderOut(nil)
        await progress("panel taken off the screen", 15)
        panel.alphaValue = 0
        panel.setContentSize(NSSize(width: 1, height: 1))
        panel.orderFrontRegardless()
        await progress("panel 1×1 and clear", 10)
        log("pause by script: \(await js("document.querySelector('video').pause(); return document.querySelector('video').paused") ?? "nil")")
        panel.alphaValue = 1
        panel.setContentSize(NSSize(width: 420, height: 640))
        await pause(2)
        await picture("3-back-420")
        log("done")
        NSApp.terminate(nil)
    }
}
