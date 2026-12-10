import Foundation

/// A version like 0.0.1, 1.2 or v0.1.0-alpha.
public struct AppVersion: Sendable, Comparable, CustomStringConvertible {
    public var numbers: [Int]
    /// "alpha", "beta.2" and so on; nil for a final release.
    public var prerelease: String?

    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasPrefix("v") { text.removeFirst() }
        let parts = text.split(separator: "-", maxSplits: 1).map(String.init)
        let numbers = parts.first?.split(separator: ".").map { Int($0) } ?? []
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { return nil }
        self.numbers = numbers.compactMap { $0 }
        self.prerelease = parts.count > 1 ? parts[1] : nil
    }

    public var description: String {
        numbers.map(String.init).joined(separator: ".") + (prerelease.map { "-\($0)" } ?? "")
    }

    /// Numbers compare first (missing ones count as 0). For equal numbers a
    /// prerelease comes before the final release, and prereleases compare by name.
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.numbers.count, b.numbers.count) {
            let x = i < a.numbers.count ? a.numbers[i] : 0
            let y = i < b.numbers.count ? b.numbers[i] : 0
            if x != y { return x < y }
        }
        switch (a.prerelease, b.prerelease) {
        case let (x?, y?): return x.compare(y, options: .numeric) == .orderedAscending
        case (_?, nil): return true
        default: return false
        }
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

/// A published release on GitHub.
public struct Release: Sendable, Equatable {
    public var version: AppVersion
    public var name: String
    public var notes: String
    public var page: URL
    public var isPrerelease: Bool

    public static func == (a: Release, b: Release) -> Bool { a.page == b.page }
}

/// Asks GitHub's public API whether a newer release exists. Sends nothing but
/// the request itself: no identifiers, no usage data.
public enum UpdateCheck {
    public static let repository = "Larika-Dev/cullhawk"

    /// The newest release newer than `current`, if any. Prereleases count only
    /// when the running version is itself a prerelease or `includePrereleases`
    /// is set, so people on stable builds aren't nudged onto test versions.
    public static func newerRelease(than current: AppVersion, includePrereleases: Bool = false) async throws -> Release? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=20")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return newest(in: try releases(from: data), newerThan: current, includePrereleases: includePrereleases || current.prerelease != nil)
    }

    struct GitHubRelease: Decodable {
        var tag_name: String
        var name: String?
        var body: String?
        var html_url: URL
        var draft: Bool
        var prerelease: Bool
    }

    static func releases(from data: Data) throws -> [Release] {
        try JSONDecoder().decode([GitHubRelease].self, from: data).compactMap { r in
            guard !r.draft, let version = AppVersion(r.tag_name) else { return nil }
            return Release(
                version: version,
                name: r.name?.isEmpty == false ? r.name! : r.tag_name,
                notes: r.body ?? "",
                page: releasePage(r.html_url),
                isPrerelease: r.prerelease || version.prerelease != nil
            )
        }
    }

    /// The page to open for a release. Only Cullhawk's own release pages on
    /// github.com are trusted; anything else (file:, smb:, other hosts or app
    /// schemes) falls back to the releases list.
    static func releasePage(_ url: URL) -> URL {
        let fallback = URL(string: "https://github.com/\(repository)/releases")!
        // Only the exact shape of one of our release pages, /<owner>/<repo>/releases/tag/<tag>.
        // A prefix check isn't enough: browsers resolve "..", including encoded as
        // %2e%2e, so "/Larika-Dev/cullhawk/releases/../../../evil" would leave the repo.
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath,
              !path.contains("%")
        else { return fallback }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map { $0.lowercased() }
        let expected = ["", ] + repository.lowercased().split(separator: "/").map(String.init) + ["releases", "tag"]
        guard parts.count == expected.count + 1, Array(parts.dropLast()) == expected,
              let tag = parts.last, !tag.isEmpty, tag.contains(where: { $0.isLetter || $0.isNumber }),
              tag.allSatisfy({ $0.isLetter || $0.isNumber || "-._".contains($0) })
        else { return fallback }
        return url
    }

    static func newest(in releases: [Release], newerThan current: AppVersion, includePrereleases: Bool) -> Release? {
        releases
            .filter { $0.version > current && (includePrereleases || !$0.isPrerelease) }
            .max { $0.version < $1.version }
    }
}
