// How Chromium browsers keep cookies on a Mac, for copying one sign-in out of the person's own
// browser (docs/MUSIC.md §2). From Chromium's public source: values are AES-128-CBC under a key
// made from a password in the Keychain, after a "v10" mark. Pure: reads nothing by itself.

import CommonCrypto
import Foundation

/// A cookie as the browser's database has it, with its value opened.
public struct BrowserCookie: Equatable, Sendable {
    public var host: String
    public var name: String
    public var value: String
    public var path: String
    public var expires: Date?
    public var secure: Bool
    public var httpOnly: Bool
    /// Chromium's number: 1 is lax, 2 strict, anything else has no rule.
    public var sameSite: Int

    public init(host: String, name: String, value: String, path: String = "/", expires: Date? = nil,
                secure: Bool = true, httpOnly: Bool = false, sameSite: Int = -1) {
        self.host = host
        self.name = name
        self.value = value
        self.path = path
        self.expires = expires
        self.secure = secure
        self.httpOnly = httpOnly
        self.sameSite = sameSite
    }

    public var http: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [.domain: host, .name: name, .value: value, .path: path]
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let expires { properties[.expires] = expires }
        if sameSite == 1 { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax }
        if sameSite == 2 { properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict }
        return HTTPCookie(properties: properties)
    }
}

public enum BrowserCookies {
    /// The only site whose cookies are read: none of Google's own, which open the whole account.
    public static let host = ".youtube.com"

    /// Whether a YouTube cookie is part of being signed in. The rest, such as settings and
    /// visitor numbers, stays where it is.
    public static func isSignIn(_ name: String) -> Bool {
        name == "LOGIN_INFO" || names.contains(name)
    }

    /// Without these YouTube takes nobody as signed in.
    public static func areSignedIn(_ names: some Sequence<String>) -> Bool {
        Set(names).isSuperset(of: ["SID", "SAPISID", "LOGIN_INFO"])
    }

    private static let names: Set = [
        "SID", "HSID", "SSID", "APISID", "SAPISID", "SIDCC",
        "__Secure-1PSID", "__Secure-3PSID", "__Secure-1PAPISID", "__Secure-3PAPISID",
        "__Secure-1PSIDCC", "__Secure-3PSIDCC", "__Secure-1PSIDTS", "__Secure-3PSIDTS",
    ]

    public static func key(password: String, rounds: UInt32 = 1003) -> [UInt8]? {
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        let salt = Array("saltysalt".utf8)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salt, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), rounds, &key, key.count)
        return status == kCCSuccess ? key : nil
    }

    /// Opens one value. From version 24 of the database it starts with a hash of the cookie's
    /// host, which also shows that the key was right. Nil for anything that doesn't add up.
    public static func open(_ sealed: Data, key: [UInt8], host: String, version: Int) -> String? {
        guard sealed.prefix(3) == Data("v10".utf8), key.count == kCCKeySizeAES128 else { return nil }
        guard sealed.count > 3, (sealed.count - 3) % kCCBlockSizeAES128 == 0 else { return nil }
        let input = [UInt8](sealed.dropFirst(3)), start = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var output = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128), count = 0
        let status = CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                             key, key.count, start, input, input.count, &output, output.count, &count)
        guard status == kCCSuccess else { return nil }
        var plain = output.prefix(count)
        if version >= 24 {
            var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
            let name = Array(host.utf8)
            CC_SHA256(name, CC_LONG(name.count), &hash)
            guard plain.starts(with: hash) else { return nil }
            plain = plain.dropFirst(hash.count)
        }
        return String(bytes: plain, encoding: .utf8)
    }

    /// Chromium counts microseconds from 1601; zero means until the browser closes.
    public static func date(_ stamp: Int64) -> Date? {
        stamp > 0 ? Date(timeIntervalSince1970: Double(stamp) / 1_000_000 - 11_644_473_600) : nil
    }
}
