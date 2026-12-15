// The one YouTube Music page (docs/MUSIC.md §1): it plays, and it is what you browse. Loaded
// only when asked for, and dropped again after a quiet spell.
//
// It is followed through standard web features: media events, the media session and the
// <video> element. Only three things depend on the site's own markup, all in `Script`.

import AppKit
import BarModel
import WebKit

/// Takes the first click. Our windows are rarely the ones with the keyboard, and a web view
/// would otherwise use the first click on a song only to get it.
private final class ClickableWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class MusicPage: NSObject {
    /// Holds the web view, and moves between the window and the parking place as one piece.
    /// Keeps its size while parked, so the site doesn't lay itself out again.
    let holder = NSView()
    var onReport: (Playback) -> Void = { _ in }
    /// Something the person should know; nil once it is over.
    var onTrouble: (String?) -> Void = { _ in }
    /// The page's process ended by itself.
    var onCrash: () -> Void = {}

    /// For checks: a silent page in a session that is thrown away.
    let trial: Bool
    private(set) var web: WKWebView?
    /// A song has been loaded, so Play can simply play.
    private(set) var hasMedia = false
    /// Where to go once the song asked for starts.
    private var pending: Resume?
    private var wantsSearch = false
    private var theme: Theme = .classic

    var isLoaded: Bool { web != nil }

    init(trial: Bool) {
        self.trial = trial
        super.init()
        holder.wantsLayer = true
    }

    // MARK: Loading

    func openHome() {
        onTrouble(nil)
        loadedWeb().load(URLRequest(url: MusicSite.home))
    }

    /// Loads a remembered song; it starts by itself, and then goes to where it was.
    func open(_ resume: Resume) {
        onTrouble(nil)
        pending = resume
        loadedWeb().load(URLRequest(url: MusicSite.watch(video: resume.video, list: resume.list)))
    }

    /// Ends the page's process and frees its memory. The sign-in stays in the web data store.
    func unload() {
        guard let web else { return }
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.stopLoading()
        web.removeFromSuperview()
        self.web = nil
        hasMedia = false
        pending = nil
        wantsSearch = false
    }

    private func loadedWeb() -> WKWebView {
        if let web { return web }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = trial ? .nonPersistent() : .default()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The usual way for an app to say its web view is Safari's engine; without it the site
        // serves a page for unknown browsers.
        configuration.applicationNameForUserAgent = "Version/27.0 Safari/605.1.15"
        let content = configuration.userContentController
        if trial {
            content.addUserScript(WKUserScript(source: Script.silence, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        content.addUserScript(WKUserScript(source: Script.noPasskeys, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        // In a world of its own: the site can't see the script or reach its handler.
        content.addUserScript(WKUserScript(source: Script.listen, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        content.add(self, contentWorld: .defaultClient, name: "music")

        let web = ClickableWebView(frame: holder.bounds, configuration: configuration)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.underPageBackgroundColor = NSColor(theme.panelFill)
        holder.addSubview(web)
        self.web = web
        return web
    }

    // MARK: Commands

    func play() { run("document.querySelector('video')?.play()") }
    func pause() { run("document.querySelector('video')?.pause()") }
    /// Another song: there is nothing to return to any more.
    func next() { pending = nil; run(Script.press("next-button")) }
    func previous() { pending = nil; run(Script.press("previous-button")) }

    func seek(to seconds: TimeInterval) {
        // Not there yet, as while an ad plays first: start from the new place instead.
        if pending != nil { pending?.position = seconds; return }
        run("const v = document.querySelector('video'); if (v) v.currentTime = seconds", ["seconds": seconds])
    }

    /// Opens the site's search box with the cursor in it, now or once the page has loaded.
    func search() {
        wantsSearch = true
        if let web, !web.isLoading { openSearch() }
    }

    private func openSearch() {
        guard wantsSearch else { return }
        wantsSearch = false
        run(Script.search)
    }

    func apply(_ theme: Theme) {
        guard theme != self.theme || web != nil else { return }
        self.theme = theme
        web?.underPageBackgroundColor = NSColor(theme.panelFill)
        restyle()
    }

    private func restyle() {
        guard MusicSite.isMusic(web?.url) else { return }
        run(Script.style, ["css": MusicStyle.css(theme)])
    }

    /// The playing song's ids, from the player the site puts on the page.
    func identity() async -> (video: String, list: String?)? {
        guard MusicSite.isMusic(web?.url),
              let found = await value(Script.identity, in: .page) as? [String: Any],
              let video = found["video"] as? String, !video.isEmpty else { return nil }
        let list = found["list"] as? String
        return (video, list?.isEmpty == false ? list : nil)
    }

    private func run(_ source: String, _ arguments: [String: Any] = [:]) {
        Task { _ = await value(source, arguments) }
    }

    func value(_ source: String, _ arguments: [String: Any] = [:], in world: WKContentWorld? = nil) async -> Any? {
        try? await web?.callAsyncJavaScript(source, arguments: arguments, in: nil, contentWorld: world ?? .defaultClient)
    }
}

// MARK: What the page says

extension MusicPage: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === web, message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host == "music.youtube.com",
              let body = message.body as? [String: Any] else { return }
        func number(_ key: String) -> Double {
            let value = (body[key] as? NSNumber)?.doubleValue ?? 0
            return value.isFinite ? max(value, 0) : 0
        }
        func text(_ key: String) -> String { String((body[key] as? String ?? "").prefix(300)) }
        let length = number("length")
        var report = Playback(playing: body["playing"] as? Bool ?? false, ad: body["ad"] as? Bool ?? false,
                              position: number("at"), at: Date())
        // During an ad the page describes the ad. The song it belongs to stays shown.
        if !report.ad, !text("title").isEmpty {
            let cover = URL(string: body["cover"] as? String ?? "")
            report.song = Song(title: text("title"), artist: text("artist"), cover: cover?.scheme == "https" ? cover : nil,
                               length: length)
        }
        if length > 0 { hasMedia = true }
        if let resume = pending {
            if report.playing, !report.ad, length > 0 {
                pending = nil
                // Only if it is that song: something else may have been picked meanwhile.
                Task {
                    guard resume.start > 0, await identity()?.video == resume.video else { return }
                    seek(to: resume.start)
                }
            }
            report.position = resume.start
        } else if report.ad {
            report.position = 0
        }
        onReport(report)
    }
}

// MARK: Where it may go

extension MusicPage: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // A frame inside the page is the site's business, and a new window is asked for below.
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url else { return decisionHandler(.allow) }
        if MusicSite.staysInside(url) { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        if action.navigationType == .linkActivated { openOutside(url) } else { print("music: a page on \(url.host() ?? "?") was not opened") }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView?
    {
        if let url = action.request.url {
            if MusicSite.staysInside(url) { webView.load(action.request) } else { openOutside(url) }
        }
        return nil
    }

    private func openOutside(_ url: URL) {
        guard url.scheme == "https" || url.scheme == "http" else { return }
        NSWorkspace.shared.open(url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasMedia = false
        restyle()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        restyle()
        openSearch()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        let error = error as NSError
        // Replaced by another address, or cancelled by the rule above: nothing went wrong.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }
        print("music: \(error.localizedDescription)")
        onTrouble(error.code == NSURLErrorNotConnectedToInternet ? "No internet connection" : "Couldn’t load YouTube Music")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onCrash() }
}

// MARK: Scripts

private enum Script {
    /// Reports on every media event, and every five seconds in between.
    static let listen = """
    (() => {
      let last = 0;
      const tell = () => {
        last = Date.now();
        const v = document.querySelector('video'), m = navigator.mediaSession?.metadata, art = m?.artwork ?? [];
        window.webkit.messageHandlers.music.postMessage({
          playing: !!v && !v.paused && !v.ended, at: v?.currentTime ?? 0, length: v && isFinite(v.duration) ? v.duration : 0,
          title: m?.title ?? '', artist: m?.artist ?? '', cover: art.length ? art[art.length - 1].src : '',
          ad: !!document.querySelector('#movie_player.ad-showing') });
      };
      for (const name of ['playing', 'pause', 'ended', 'seeked', 'loadedmetadata', 'durationchange', 'emptied'])
        document.addEventListener(name, (e) => { if (e.target instanceof HTMLMediaElement) tell(); }, true);
      document.addEventListener('timeupdate', () => { if (Date.now() - last > 5000) tell(); }, true);
    })();
    """

    /// The app can't use passkeys, so Google should offer the password instead.
    static let noPasskeys = """
    if (/^accounts\\.google\\./.test(location.hostname)) {
      try { Object.defineProperty(window, 'PublicKeyCredential', { value: undefined }); } catch {}
    }
    """

    /// Keeps every media element silent, whatever the page sets.
    static let silence = """
    (() => {
      const p = HTMLMediaElement.prototype, d = Object.getOwnPropertyDescriptor(p, 'volume');
      Object.defineProperty(p, 'volume', { configurable: true, get() { return this.__wanted ?? 1; },
        set(v) { this.__wanted = v; d.set.call(this, 0); } });
      for (const name of ['loadstart', 'loadedmetadata', 'play', 'playing'])
        document.addEventListener(name, (e) => { if (e.target instanceof HTMLMediaElement) d.set.call(e.target, 0); }, true);
    })();
    """

    static let style = """
    let s = document.getElementById('fluid-theme');
    if (!s) { s = document.createElement('style'); s.id = 'fluid-theme'; document.documentElement.append(s); }
    s.textContent = css;
    """

    // The site's own markup from here on.

    /// The site has the button in several places, some hidden, and now and then leaves its bar
    /// empty, so the one on its player page is the only one. Press one that shows.
    static func press(_ name: String) -> String {
        "const all = [...document.querySelectorAll('ytmusic-app .\(name)')]; (all.find((b) => b.offsetWidth > 0) ?? all[0])?.click();"
    }

    static let search = """
    const box = document.querySelector('ytmusic-search-box');
    box?.querySelector('button, yt-icon-button, .search-icon')?.click();
    box?.querySelector('input')?.focus();
    """

    static let identity = """
    const d = document.getElementById('movie_player')?.getVideoData?.();
    return d ? { video: d.video_id ?? '', list: d.list ?? '' } : null;
    """
}

/// The theme, laid over the site's own colour variables.
enum MusicStyle {
    static func css(_ theme: Theme) -> String {
        func css(_ c: RGBA, _ alpha: Double = 1) -> String {
            "rgba(\(Int((c.red * 255).rounded())), \(Int((c.green * 255).rounded())), \(Int((c.blue * 255).rounded())), \(String(format: "%.3f", c.alpha * alpha)))"
        }
        let fill = css(theme.panelFill), raised = css(theme.pillFill), text = css(theme.text), second = css(theme.secondaryText)
        let colours = [
            "--ytmusic-background": fill, "--ytmusic-general-background": fill, "--ytmusic-color-black1": fill,
            "--ytmusic-nav-bar": fill, "--yt-spec-base-background": fill, "--ytmusic-player-bar-background": raised,
            "--yt-spec-menu-background": raised, "--yt-spec-raised-background": raised,
            "--ytmusic-text-primary": text, "--yt-spec-text-primary": text, "--ytmusic-color-white1": text,
            "--ytmusic-text-secondary": second, "--yt-spec-text-secondary": second,
        ]
        let list = colours.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value) !important;" }.joined(separator: " ")
        return """
        html { \(list) }
        html, body, #nav-bar-background { background: \(fill) !important; }
        .immersive-background { background: none !important; }
        .background-gradient { background: linear-gradient(\(css(theme.panelFill, 0.55)), \(fill) 74vw) !important; }
        """
    }
}

extension NSColor {
    convenience init(_ c: RGBA) { self.init(srgbRed: c.red, green: c.green, blue: c.blue, alpha: c.alpha) }
}
