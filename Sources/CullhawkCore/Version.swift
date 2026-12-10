/// The one place the version lives. scripts/build-app.sh reads it from here.
public enum CullhawkVersion {
    /// Major.minor.patch, as macOS wants it in the app bundle.
    public static let number = "0.1.0"
    /// "alpha", "beta"… or nil for a final release.
    public static let stage: String? = "beta"
    public static let codename = "Dawn"

    public static var current: AppVersion { AppVersion(number + (stage.map { "-\($0)" } ?? ""))! }

    /// "Beta 0.1 “Dawn”": a trailing .0 is left off, as people say it.
    public static var displayName: String {
        let stageName = stage.map { $0.prefix(1).uppercased() + $0.dropFirst() + " " } ?? ""
        let shown = number.hasSuffix(".0") ? String(number.dropLast(2)) : number
        return "\(stageName)\(shown) “\(codename)”"
    }
}
