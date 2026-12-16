// The link to an event's video call, found in its address, place or notes. Pure.

import Foundation

public struct MeetingLink: Hashable, Sendable {
    public var url: URL
    /// What the service calls itself, such as "Zoom".
    public var service: String

    public init(url: URL, service: String) {
        self.url = url
        self.service = service
    }

    /// The services, by host, with what the address of a call there has in it: their other pages, such
    /// as a download or a help page, are no call.
    private static let services: [(host: String, parts: [String], name: String)] = [
        ("zoom.us", ["/j/", "/my/", "/w/", "/s/", "/wc/"], "Zoom"),
        ("zoomgov.com", ["/j/", "/my/", "/w/", "/s/", "/wc/"], "Zoom"),
        ("meet.google.com", ["/"], "Google Meet"),
        ("teams.microsoft.com", ["/meetup-join/", "/meet/"], "Teams"),
        ("teams.live.com", ["/meet/"], "Teams"),
        ("webex.com", ["/meet/", "/join/", "/j.php", "/wbxmjs/"], "Webex"),
        ("facetime.apple.com", ["/join"], "FaceTime"),
        ("app.slack.com", ["/huddle/"], "Slack"),
        ("whereby.com", ["/"], "Whereby"),
        ("meet.jit.si", ["/"], "Jitsi"),
    ]

    /// The first call in `texts`, which are in the order they are trusted in.
    public static func find(in texts: [String?]) -> MeetingLink? {
        for text in texts.compactMap({ $0 }) {
            for match in text.matches(of: /https:\/\/[^\s<>"'\]\)]+/) {
                let address = String(match.output).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
                    .replacingOccurrences(of: "&amp;", with: "&")
                if let link = URL(string: address).flatMap(link) { return link }
            }
        }
        return nil
    }

    private static func link(_ url: URL) -> MeetingLink? {
        // Someone before the host, as in "zoom.us@elsewhere", would only be there to mislead.
        guard let host = url.host()?.lowercased(), url.user() == nil, url.path().count > 1 else { return nil }
        return services.first { service in
            (host == service.host || host.hasSuffix("." + service.host)) && service.parts.contains { url.path().contains($0) }
        }.map { MeetingLink(url: url, service: $0.name) }
    }
}
