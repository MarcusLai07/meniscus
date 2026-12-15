// Tests for opening a Chromium browser's cookies. The key and values are made up; what they
// should give was worked out with Python and OpenSSL.

import Foundation
import Testing
@testable import BarModel

private func bytes(_ hex: String) -> [UInt8] {
    stride(from: 0, to: hex.count, by: 2).map { at in
        let start = hex.index(hex.startIndex, offsetBy: at)
        return UInt8(hex[start ..< hex.index(start, offsetBy: 2)], radix: 16)!
    }
}

@Suite struct BrowserCookiesTests {
    let key = bytes("2453fa6451a591b079c2a0354caa2efe")
    let sealed = Data("v10".utf8) + Data(bytes("6e59bee82f6eb4a80ed6305454258042a82788396105043f190cf31dcf1f1d621755250ef6fb7b9c970508418c46ebd2"))

    @Test func makesTheKeyFromThePassword() {
        #expect(BrowserCookies.key(password: "test password") == key)
        #expect(BrowserCookies.key(password: "peanuts", rounds: 1) == bytes("fd621fe5a2b402539dfa147ca9272778"))
    }

    @Test func opensAValueOnlyWithTheRightKeyAndHost() {
        #expect(BrowserCookies.open(sealed, key: key, host: ".youtube.com", version: 24) == "a value")
        #expect(BrowserCookies.open(sealed, key: key, host: ".example.com", version: 24) == nil)
        #expect(BrowserCookies.open(sealed, key: BrowserCookies.key(password: "another")!, host: ".youtube.com", version: 24) == nil)
        // Not locked this way, cut off, or nothing at all.
        #expect(BrowserCookies.open(Data("v20".utf8) + sealed.dropFirst(3), key: key, host: ".youtube.com", version: 24) == nil)
        #expect(BrowserCookies.open(sealed.dropLast(5), key: key, host: ".youtube.com", version: 24) == nil)
        #expect(BrowserCookies.open(Data(), key: key, host: ".youtube.com", version: 24) == nil)
    }

    @Test func olderDatabasesHaveNoHostInTheValue() {
        let older = Data("v10".utf8) + Data(bytes("d4ef4ecb0ceef99b390f2503141deeb9"))
        #expect(BrowserCookies.open(older, key: key, host: ".youtube.com", version: 23) == "an older value")
    }

    @Test func takesOnlyTheSignIn() {
        #expect(BrowserCookies.isSignIn("SAPISID") && BrowserCookies.isSignIn("__Secure-3PSIDTS") && BrowserCookies.isSignIn("LOGIN_INFO"))
        #expect(!BrowserCookies.isSignIn("PREF") && !BrowserCookies.isSignIn("VISITOR_INFO1_LIVE") && !BrowserCookies.isSignIn("ST-SIDE"))
        #expect(BrowserCookies.areSignedIn(["SID", "SAPISID", "LOGIN_INFO", "PREF"]))
        #expect(!BrowserCookies.areSignedIn(["PREF", "SID"]))
    }

    @Test func keepsTheCookiesRules() throws {
        #expect(BrowserCookies.date(13_500_000_000_000_000) == Date(timeIntervalSince1970: 1_855_526_400))
        #expect(BrowserCookies.date(0) == nil)
        // macOS itself cuts anything past 400 days.
        let expires = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 30 * 86400).rounded())
        let cookie = try #require(BrowserCookie(host: ".youtube.com", name: "SID", value: "x", expires: expires, httpOnly: true, sameSite: 1).http)
        #expect(cookie.domain == ".youtube.com" && cookie.isSecure && cookie.isHTTPOnly && cookie.sameSitePolicy == .sameSiteLax)
        #expect(cookie.expiresDate == expires)
        let plain = try #require(BrowserCookie(host: ".youtube.com", name: "SID", value: "x", secure: false).http)
        #expect(!plain.isSecure && !plain.isHTTPOnly && plain.sameSitePolicy == nil && plain.isSessionOnly)
    }
}
