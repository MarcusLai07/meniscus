// Signing the YouTube Music widget in (docs/MUSIC.md §2): the person signs in to YouTube in
// their own browser, and the widget copies that sign-in when they say so. Where the browser is
// one we can't copy from, or they'd rather not, Google's page opens in the widget instead.

import AppKit
import BarModel
import Engine
import SwiftUI

/// What the panel over the site offers.
struct SignInOffer: Equatable {
    var browser: String
    var profiles: [SignInBrowser.Profile]
    /// macOS may be asking for the password meanwhile.
    var copying = false
    var trouble: String?
}

@MainActor
final class MusicSignIn {
    /// Which browser and profile the copy came from, to copy it again when it runs out.
    private struct Source: Codable, Equatable { var browser: String, profile: String }

    private let defaults: UserDefaults
    private let page: MusicPage
    private let model: MusicModel
    private var source: Source? {
        didSet {
            defaults.set(try? JSONEncoder().encode(source), forKey: "musicSignIn")
            model.copiedSignIn = source?.browser
        }
    }
    /// Kept while the app runs, never saved.
    private var key: [UInt8]?
    private var triedSilently = false
    private var copied: [BrowserCookie] = []
    /// They chose to sign in on Google's page in the widget.
    private var here = false
    private var address = MusicSite.signIn
    private var watch: Timer?
    private var file: DispatchSourceFileSystemObject?
    private var soon: DispatchWorkItem?
    /// The page came signed out: the browser may have renewed and not written it down yet.
    private var waiting: DispatchWorkItem?
    /// How often a renewal was taken over, for the check.
    private(set) var renewals = 0

    init(defaults: UserDefaults, page: MusicPage, model: MusicModel) {
        self.defaults = defaults
        self.page = page
        self.model = model
        source = defaults.data(forKey: "musicSignIn").flatMap { try? JSONDecoder().decode(Source.self, from: $0) }
        model.copiedSignIn = source?.browser
        page.prepare = { [weak self] in await self?.refresh() }
        page.onSignIn = { [weak self] in self?.offer(for: $0) ?? false }
        page.onSignOut = { [weak self] in self?.signOut() ?? false }
        page.onShown = { [weak self] in self?.look() }
    }

    func stop() {
        watch?.invalidate()
        waiting?.cancel()
        unfollow()
    }

    // MARK: Asking

    /// The site wants to go to Google's sign-in page. True if we take it from there.
    private func offer(for url: URL) -> Bool {
        guard !here, offer() else { return false }
        address = url
        return true
    }

    /// Shows the choice. False if the default browser isn't one we can copy from.
    @discardableResult func offer(trouble: String? = nil) -> Bool {
        guard let browser = SignInBrowser.standard else { return false }
        model.signIn = SignInOffer(browser: browser.name, profiles: [], trouble: trouble)
        func look() {
            Task {
                let found = await Task.detached { browser.signedIn() }.value
                if model.signIn?.profiles != found { model.signIn?.profiles = found }
            }
        }
        look()
        // They may be signing in over there right now.
        watch?.invalidate()
        watch = .scheduledTimer(withTimeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { look() } }
        return true
    }

    /// The copy ran out and nothing newer came.
    func askToRenew() {
        model.trouble = nil
        offer(trouble: "The sign-in ran out. Choose it again to renew it.")
    }

    func cancel() {
        guard model.signIn?.copying != true else { return }
        close()
    }

    private func close() {
        watch?.invalidate()
        watch = nil
        model.signIn = nil
    }

    func openBrowser() { NSWorkspace.shared.open(address) }

    func signInHere() {
        close()
        here = true
        Task {
            if source != nil { await forget() }
            page.open(address)
        }
    }

    // MARK: Copying

    func copy(from profile: String) {
        guard model.signIn?.copying == false, let browser = SignInBrowser.standard else { return }
        model.signIn?.copying = true
        model.signIn?.trouble = nil
        Task {
            do {
                let held = key
                let (key, cookies) = try await Task.detached {
                    let key = try held ?? browser.key()
                    return (key, try browser.cookies(of: profile, key: key))
                }.value
                guard await page.keepFromRenewing() else { throw SignInBrowser.Trouble.unreadable }
                self.key = key
                copied = cookies
                await page.take(cookies)
                here = false
                source = Source(browser: browser.name, profile: profile)
                page.openHome()
                let taken = await settled()
                print("music: copied the sign-in from \(browser.name), taken \(taken.map(String.init) ?? "unknown")")
                if taken == true { return close() }
                await forget()
                page.openHome()
                fail("YouTube didn’t accept the sign-in from \(browser.name).")
            } catch SignInBrowser.Trouble.refused {
                fail("macOS didn’t give out the key, so nothing was copied.")
            } catch SignInBrowser.Trouble.signedOut {
                fail("That profile isn’t signed in to YouTube any more.")
            } catch {
                fail("\(browser.name)’s sign-in couldn’t be read.")
            }
        }
    }

    private func fail(_ text: String) {
        model.signIn?.copying = false
        model.signIn?.trouble = text
    }

    /// Whether the page that is loading turns out to be signed in.
    private func settled() async -> Bool? {
        for _ in 0 ..< 100 {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if !page.isOnItsWay, let found = await page.isSignedIn() { return found }
        }
        return nil
    }

    /// Takes the browser's newest cookies: before a page loads, and whenever they change while it is open.
    /// Never makes macOS ask.
    private func refresh() async {
        guard let source else { return }
        guard let browser = SignInBrowser.named(source.browser), await page.keepFromRenewing() else { return await page.forgetSignIn() }
        if key == nil, !triedSilently {
            triedSilently = true
            key = browser.keyWithoutAsking()
        }
        guard let key else { return }
        let found = await Task.detached { try? browser.cookies(of: source.profile, key: key) }.value
        if let found, found != copied, self.source == source {
            if !copied.isEmpty { renewals += 1 }
            copied = found
            await page.take(found)
            if waiting != nil {
                waiting?.cancel()
                waiting = nil
                page.again()
            }
        }
        follow(browser, source)
    }

    /// The browser renews its sign-in every ten minutes or so while YouTube is open in it, and
    /// within a minute YouTube stops taking the copy from before. So take each renewal as it is written.
    private func follow(_ browser: SignInBrowser, _ source: Source) {
        guard file == nil else { return }
        file = browser.watch(source.profile) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.page.isLoaded, self.source == source else { return self.unfollow() }
                // The file was put in place of another: follow that one instead.
                if let data = self.file?.data, !data.isDisjoint(with: [.delete, .rename]) { self.unfollow() }
                // It is written in several steps.
                self.soon?.cancel()
                let work = DispatchWorkItem { Task { await self.refresh() } }
                self.soon = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            }
        }
    }

    private func unfollow() {
        file?.cancel()
        file = nil
        soon?.cancel()
        soon = nil
    }

    /// A page of the site is there. If it came signed out, a newer sign-in should be on its way.
    private func look() {
        guard source != nil, model.signIn == nil, waiting == nil else { return }
        Task {
            guard await page.isSignedIn() == false, source != nil, waiting == nil else { return }
            let giveUp = DispatchWorkItem { [self] in
                waiting = nil
                guard source != nil, page.isLoaded, model.signIn == nil else { return }
                if model.browsing {
                    askToRenew()
                } else {
                    model.trouble = .signedOut
                }
            }
            waiting = giveUp
            // Without the key nothing newer can come.
            DispatchQueue.main.asyncAfter(deadline: .now() + (key == nil ? 0 : 45), execute: giveUp)
        }
    }

    // MARK: Signing out

    /// True if the sign-in was a copy and is gone from here now. The site's own way out would
    /// end the browser's sign-in too: they are the same one.
    func signOut() -> Bool {
        guard source != nil else { return false }
        Task {
            await forget()
            print("music: signed out here")
            if page.isLoaded { page.openHome() }
        }
        return true
    }

    private func forget() async {
        source = nil
        key = nil
        triedSilently = false
        copied = []
        waiting?.cancel()
        waiting = nil
        unfollow()
        await page.forgetSignIn()
        page.allowRenewing()
    }
}

/// Over the site, in place of Google's page.
struct SignInView: View {
    @ObservedObject var model: MusicModel

    var body: some View {
        let theme = model.theme
        VStack(alignment: .leading, spacing: 12) {
            if let offer = model.signIn {
                HStack {
                    Text("Sign in with \(offer.browser)").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Button { model.act(.signInCancel) } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(HoverButtonStyle(theme: theme))
                    .accessibilityLabel("Cancel")
                }
                Text(offer.profiles.isEmpty
                    ? "\(offer.browser) isn’t signed in to YouTube. Sign in there, then come back here."
                    : "Choose a profile to copy its YouTube sign-in to this player. Your other cookies stay in \(offer.browser).")
                    .foregroundStyle(Color(theme.secondaryText))
                ForEach(offer.profiles) { profile in
                    row(profile.name, "person.crop.circle", .signInCopy(profile.id))
                }
                row(offer.profiles.isEmpty ? "Open \(offer.browser)" : "Use another account in \(offer.browser)", "arrow.up.forward.app", .signInBrowser)
                if offer.copying {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(Color(theme.text))
                        Text("macOS may ask for your Mac password, to let menubar-fluid read \(offer.browser)’s key.")
                    }
                } else if let trouble = offer.trouble {
                    Label(trouble, systemImage: "exclamationmark.triangle")
                }
                Button("Sign in on Google’s page here instead") { model.act(.signInHere) }
                    .buttonStyle(.plain)
                    .underline()
                    .foregroundStyle(Color(theme.secondaryText))
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .fixedSize(horizontal: false, vertical: false)
        .foregroundStyle(Color(theme.text))
        .disabled(model.signIn?.copying == true)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(theme.panelFill))
    }

    private func row(_ title: String, _ symbol: String, _ action: MusicAction) -> some View {
        Button { model.act(action) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 18)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: min(model.theme.radius, 10), style: .continuous).fill(Color(model.theme.text).opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
