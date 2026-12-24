import Foundation

enum BuildInfo {
    static let version = value("CFBundleShortVersionString")
    static let build = value("CFBundleVersion")

    private static func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

extension BuildInfo {
    /// Saved with every workout: "1.0.0 (5.1)"
    static var label: String { "\(version) (\(build))" }
}
