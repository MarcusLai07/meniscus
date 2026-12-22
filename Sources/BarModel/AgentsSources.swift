// What Xcode's list of build logs and the GitHub CLI say, for Developer and agents. Pure.

import Foundation

public struct BuildResult: Identifiable, Equatable, Sendable {
    public var id: String
    public var project: String
    public var failed: Bool
    public var errors: Int
    public var warnings: Int
    public var seconds: Int
    public var at: Date

    public init(id: String, project: String, failed: Bool, errors: Int, warnings: Int, seconds: Int, at: Date) {
        (self.id, self.project, self.failed, self.errors, self.warnings, self.seconds, self.at) = (id, project, failed, errors, warnings, seconds, at)
    }

    public var words: String {
        func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
        let start = failed ? "failed after \(AgentWords.took(seconds))" : "built in \(AgentWords.took(seconds))"
        let rest = [errors > 0 ? count(errors, "error") : nil, warnings > 0 ? count(warnings, "warning") : nil].compactMap { $0 }
        return ([start] + rest).joined(separator: ", ")
    }
}

public enum BuildLog {
    /// The builds in one `LogStoreManifest.plist`, newest last. `folder` is the name of the project's in DerivedData.
    public static func read(_ data: Data, folder: String) -> [BuildResult] {
        guard data.count <= 8 * 1_048_576, let all = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let logs = all["logs"] as? [String: Any] else { return [] }
        // "Lantern-abcdefgh…" without its hash.
        let dash = folder.lastIndex(of: "-")
        let fallback = String(folder[..<(dash ?? folder.endIndex)])
        return logs.compactMap { id, value -> BuildResult? in
            guard let log = value as? [String: Any], let start = log["timeStartedRecording"] as? Double, let stop = log["timeStoppedRecording"] as? Double,
                  start.isFinite, stop.isFinite, stop >= start, stop - start < 86400 else { return nil }
            if (log["title"] as? String)?.hasPrefix("Clean") == true { return nil }
            let found = log["primaryObservable"] as? [String: Any] ?? [:]
            func count(_ key: String) -> Int { min(max((found[key] as? NSNumber)?.intValue ?? 0, 0), 9999) }
            let errors = count("totalNumberOfErrors")
            let status = found["highLevelStatus"] as? String ?? log["highLevelStatus"] as? String
            let name = ["schemeIdentifier-containerName", "schemeIdentifier-schemeName"].compactMap { log[$0] as? String }.first ?? fallback
            let project = AgentText.name(String(name.prefix(80)).replacingOccurrences(of: " project", with: "").replacingOccurrences(of: " workspace", with: ""), 40)
            return BuildResult(id: String(id.prefix(80)), project: project, failed: status == "E" || errors > 0, errors: errors, warnings: count("totalNumberOfWarnings"),
                               seconds: Int((stop - start).rounded()), at: Date(timeIntervalSinceReferenceDate: stop))
        }
        .sorted { $0.at < $1.at }
    }
}

public struct PullRequest: Identifiable, Equatable, Sendable {
    public enum Checks: Equatable, Sendable { case none, pending, passed, failed }

    public var url: URL
    public var title: String
    public var repository: String
    /// Asks for the person's review, rather than being theirs.
    public var asksReview: Bool
    public var checks: Checks
    public var id: URL { url }

    public init(url: URL, title: String, repository: String, asksReview: Bool, checks: Checks) {
        (self.url, self.title, self.repository, self.asksReview, self.checks) = (url, title, repository, asksReview, checks)
    }

    public var words: String {
        let checked: String? = switch checks {
        case .none: nil
        case .pending: "checks running"
        case .passed: "checks pass"
        case .failed: "checks failed"
        }
        return "\(repository): " + [asksReview ? "review asked" : "yours", checked].compactMap { $0 }.joined(separator: ", ")
    }
}

public enum GitHubReading {
    public static let query = """
    query { review: search(query: "is:pr is:open archived:false review-requested:@me", type: ISSUE, first: 20) { nodes { ...p } }
      own: search(query: "is:pr is:open archived:false author:@me sort:updated-desc", type: ISSUE, first: 20) { nodes { ...p } } }
    fragment p on PullRequest { title url repository { name } commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }
    """

    /// Only a page of github.com itself is ever opened.
    public static func page(_ text: String) -> URL? {
        guard text.count <= 300, let parts = URLComponents(string: text), parts.scheme == "https", parts.host == "github.com",
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        return parts.url
    }

    /// Those that ask for a review, then the person's own whose checks failed, then those whose passed. Nil: not an answer.
    public static func pulls(_ data: Data) -> [PullRequest]? {
        guard data.count <= 2 * 1_048_576, let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let found = all["data"] as? [String: Any] else { return nil }
        func read(_ key: String, asksReview: Bool) -> [PullRequest] {
            ((found[key] as? [String: Any])?["nodes"] as? [Any] ?? []).prefix(20).compactMap { node in
                guard let node = node as? [String: Any], let url = (node["url"] as? String).flatMap(page), let title = node["title"] as? String else { return nil }
                let commit = ((node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]])?.first?["commit"] as? [String: Any]
                let state = (commit?["statusCheckRollup"] as? [String: Any])?["state"] as? String
                let checks: PullRequest.Checks = switch state {
                case "SUCCESS": .passed
                case "FAILURE", "ERROR": .failed
                case "PENDING", "EXPECTED": .pending
                default: .none
                }
                let repository = (node["repository"] as? [String: Any])?["name"] as? String ?? ""
                return PullRequest(url: url, title: AgentText.name(title, 80), repository: AgentText.name(repository, 40), asksReview: asksReview, checks: checks)
            }
        }
        let review = read("review", asksReview: true), asked = Set(review.map(\.url))
        let own = read("own", asksReview: false).filter { !asked.contains($0.url) && ($0.checks == .failed || $0.checks == .passed) }
        return review + own.filter { $0.checks == .failed } + own.filter { $0.checks == .passed }
    }

    /// The names of those signed in at github.com, from `gh auth status --json hosts`; the one in use first.
    public static func accounts(_ data: Data) -> [String] {
        guard data.count <= 262_144, let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = (all["hosts"] as? [String: Any])?["github.com"] as? [[String: Any]] else { return [] }
        return list.filter { $0["state"] as? String == "success" }.sorted { one, _ in one["active"] as? Bool == true }.compactMap { one in
            guard let login = one["login"] as? String, (1...39).contains(login.count), login.first != "-",
                  login.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
            return login
        }
    }
}
