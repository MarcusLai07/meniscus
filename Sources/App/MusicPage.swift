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
    var onTrouble: (MusicTrouble?) -> Void = { _ in }
    /// The page's process ended by itself.
    var onCrash: () -> Void = {}

    /// Runs before every page we ask for.
    var prepare: () async -> Void = {}
    /// The site is going to Google's sign-in, or signing out. True stops it there.
    var onSignIn: (URL) -> Bool = { _ in false }
    var onSignOut: () -> Bool = { false }
    /// A page of the site has loaded.
    var onShown: () -> Void = {}

    /// For checks: a silent page in a session that is thrown away.
    let trial: Bool
    /// How loud that silent page really is, 0 to 1: the equalizer's check needs a trace of sound.
    private let trialLevel: Double
    private(set) var web: WKWebView?
    /// A song has been loaded, so Play can simply play.
    private(set) var hasMedia = false
    /// Where to go once the song asked for starts.
    private var pending: Resume?
    private var wantsSearch = false
    /// The song the page was opened for, and how far it got.
    private var opened: Resume?
    private var theme: Theme = .classic
    private lazy var trialStore = WKWebsiteDataStore.nonPersistent()

    private var loading: Task<Void, Never>?

    var isLoaded: Bool { web != nil }
    /// The last page asked for didn't come, so there is nothing to see.
    private(set) var hasFailed = false
    var isOnItsWay: Bool { loading != nil || web?.isLoading == true }

    init(trial: Bool, trialLevel: Double = 0) {
        self.trial = trial
        self.trialLevel = trialLevel
        super.init()
        holder.wantsLayer = true
    }

    // MARK: Loading

    func openHome() {
        onTrouble(nil)
        opened = nil
        open(MusicSite.home)
    }

    func open(_ url: URL) {
        let web = loadedWeb()
        hasFailed = false
        loading?.cancel()
        loading = Task {
            await prepare()
            guard !Task.isCancelled, self.web === web else { return }
            loading = nil
            web.load(URLRequest(url: url))
        }
    }

    /// Loads a remembered song; it starts by itself, and then goes to where it was.
    func open(_ resume: Resume) {
        onTrouble(nil)
        pending = resume
        opened = resume
        open(MusicSite.watch(video: resume.video, list: resume.list))
    }

    /// Loads the same thing once more, as after the sign-in was renewed.
    func again() {
        if let opened { open(opened) } else { openHome() }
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
        hasFailed = false
        loading?.cancel()
        loading = nil
        hasMedia = false
        pending = nil
        wantsSearch = false
    }

    private func loadedWeb() -> WKWebView {
        if let web { return web }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = trial ? trialStore : .default()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The usual way for an app to say its web view is Safari's engine; without it the site
        // serves a page for unknown browsers.
        configuration.applicationNameForUserAgent = "Version/27.0 Safari/605.1.15"
        let content = configuration.userContentController
        if trial {
            content.addUserScript(WKUserScript(source: Script.silence(trialLevel), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        content.addUserScript(WKUserScript(source: Script.noPasskeys, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        // In a world of its own: the site can't see the script or reach its handler.
        content.addUserScript(WKUserScript(source: Script.listen, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        content.add(self, contentWorld: .defaultClient, name: "music")
        if let noRenewing { content.add(noRenewing) }

        let web = ClickableWebView(frame: holder.bounds, configuration: configuration)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.underPageBackgroundColor = NSColor(theme.panelFill)
        holder.addSubview(web)
        self.web = web
        return web
    }

    // MARK: Volume

    /// The player's own volume, 0 to 1. The site keeps every song about as loud as the next within it.
    func volume() async -> Double? {
        (await value(Script.volume, in: .page) as? NSNumber).map { min(max($0.doubleValue / 100, 0), 1) }
    }

    func setVolume(_ volume: Double) {
        Task { _ = await value(Script.setVolume, ["to": (volume * 100).rounded()], in: .page) }
    }

    // MARK: Signing in

    private var store: WKWebsiteDataStore { web?.configuration.websiteDataStore ?? (trial ? trialStore : .default()) }

    /// A copied sign-in is the browser's: only the browser may renew or end it. Were we to renew it,
    /// YouTube could take the browser's own for an old one and sign it out.
    private var noRenewing: WKContentRuleList?

    /// Call before the page loads with a copied sign-in. False if renewing couldn't be blocked.
    func keepFromRenewing() async -> Bool {
        guard noRenewing == nil else { return true }
        let blocked = [#"accounts\\.youtube\\.com/RotateCookies"#, #"accounts\\.google\\.com/RotateCookies"#,
                       #"[a-z]+\\.youtube\\.com/logout"#, #"accounts\\.google\\.com/Logout"#]
        let rule = "[" + blocked.map { #"{"trigger":{"url-filter":"^https://\#($0)"},"action":{"type":"block"}}"# }.joined(separator: ",") + "]"
        noRenewing = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "no-renewing", encodedContentRuleList: rule)
        guard let noRenewing else { return false }
        web?.configuration.userContentController.add(noRenewing)
        return true
    }

    /// For a sign-in of our own.
    func allowRenewing() {
        if let noRenewing { web?.configuration.userContentController.remove(noRenewing) }
        noRenewing = nil
    }

    func cookies() async -> [HTTPCookie] {
        await store.httpCookieStore.allCookies().filter { $0.domain == BrowserCookies.host && BrowserCookies.isSignIn($0.name) }
    }

    /// Puts a copied sign-in in place of the one there is, without a moment between.
    func take(_ cookies: [BrowserCookie]) async {
        let names = Set(cookies.map(\.name))
        for cookie in cookies.compactMap(\.http) { await store.httpCookieStore.setCookie(cookie) }
        for old in await self.cookies() where !names.contains(old.name) { await store.httpCookieStore.deleteCookie(old) }
    }

    func forgetSignIn() async {
        for cookie in await cookies() { await store.httpCookieStore.deleteCookie(cookie) }
    }

    /// Whether the site takes us as signed in. Nil while no page of its own is there.
    func isSignedIn() async -> Bool? {
        guard MusicSite.isMusic(web?.url) else { return nil }
        return await value(Script.signedIn, in: .page) as? Bool
    }

    /// The same, asked again without loading the page anew.
    func isStillSignedIn() async -> Bool? {
        guard MusicSite.isMusic(web?.url) else { return nil }
        return await value(Script.stillSignedIn) as? Bool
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
        if isLoaded, !isOnItsWay { openSearch() }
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
        if pending == nil, !report.ad, length > 0 { opened?.position = report.position }
        onReport(report)
    }
}

// MARK: Where it may go

extension MusicPage: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, MusicSite.isSignOut(url), onSignOut() { return decisionHandler(.cancel) }
        // A frame inside the page is the site's business, and a new window is asked for below.
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url else { return decisionHandler(.allow) }
        if MusicSite.isSignIn(url), onSignIn(url) { return decisionHandler(.cancel) }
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
        if MusicSite.isMusic(webView.url) { onShown() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        let error = error as NSError
        // Replaced by another address, or cancelled by the rule above: nothing went wrong.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }
        print("music: \(error.localizedDescription)")
        hasFailed = true
        onTrouble(error.code == NSURLErrorNotConnectedToInternet ? .offline : .unreachable)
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

    /// Keeps every media element at one level, zero for silence, whatever the page sets.
    static func silence(_ level: Double) -> String {
    """
    (() => {
      const p = HTMLMediaElement.prototype, d = Object.getOwnPropertyDescriptor(p, 'volume');
      Object.defineProperty(p, 'volume', { configurable: true, get() { return this.__wanted ?? 1; },
        set(v) { this.__wanted = v; d.set.call(this, \(level)); } });
      for (const name of ['loadstart', 'loadedmetadata', 'play', 'playing'])
        document.addEventListener(name, (e) => { if (e.target instanceof HTMLMediaElement) d.set.call(e.target, \(level)); }, true);
    })();
    """
    }

    static let style = """
    let s = document.getElementById('meniscus-theme');
    if (!s) { s = document.createElement('style'); s.id = 'meniscus-theme'; document.documentElement.append(s); }
    s.textContent = css;
    """

    // The site's own markup from here on.

    /// The site has the button in several places, some hidden, and now and then leaves its bar
    /// empty, so the one on its player page is the only one. Press one that shows.
    static func press(_ name: String) -> String {
        "const all = [...document.querySelectorAll('ytmusic-app .\(name)')]; (all.find((b) => b.offsetWidth > 0) ?? all[0])?.click();"
    }

    /// Asks the site afresh, as the next page would.
    static let stillSignedIn = """
    const page = await (await fetch('https://music.youtube.com/', { credentials: 'include', cache: 'no-store' })).text();
    return /"LOGGED_IN":\\s*(true|false)/.exec(page)?.[1] === 'true';
    """

    static let signedIn = "return window.ytcfg?.get?.('LOGGED_IN') ?? null;"

    static let search = """
    const box = document.querySelector('ytmusic-search-box');
    box?.querySelector('button, yt-icon-button, .search-icon')?.click();
    box?.querySelector('input')?.focus();
    """

    static let volume = "return document.getElementById('movie_player')?.getVolume?.() ?? null;"
    static let setVolume = "const p = document.getElementById('movie_player'); if (to > 0) p?.unMute?.(); p?.setVolume?.(to);"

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
