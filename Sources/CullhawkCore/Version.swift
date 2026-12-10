/// The one place the version lives. scripts/build-app.sh reads it from here.
public enum CullhawkVersion {
    /// Major.minor.patch, as macOS wants it in the app bundle.
    public static let number = "0.0.2"
    /// "alpha", "beta"… or nil for a final release.
    public static let stage: String? = "alpha"
    public static let codename = "Elevate"

    public static var current: AppVersion { AppVersion(number + (stage.map { "-\($0)" } ?? ""))! }

    /// "Alpha 0.0.1 “Elevate”".
    public static var displayName: String {
        let stageName = stage.map { $0.prefix(1).uppercased() + $0.dropFirst() + " " } ?? ""
        return "\(stageName)\(number) “\(codename)”"
    }
}
