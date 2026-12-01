import Foundation

/// Update OS-compatibility (2.2.0): release notes carry a machine-readable
/// marker — stamped by the release workflow from the built artifact's
/// actual LSMinimumSystemVersion — so OLD installed apps can learn a
/// NEWER release's floor before offering/installing it. Marker format:
///
///     <!-- minimum-system-version: X.Y -->
///
/// Releases without the marker (all of v2.x) are treated as compatible:
/// the gate activates only when the marker exists.
enum UpdateCompatibility {

    /// The `X.Y` macOS requirement parsed from the release notes, or nil
    /// when absent/malformed (tolerant: an unreadable marker never blocks).
    static func requiredMacOS(fromBody body: String) -> (major: Int, minor: Int)? {
        guard let match = body.firstMatch(of: /minimum-system-version:\s*(\d+)\.(\d+)/),
              let major = Int(match.1), let minor = Int(match.2) else { return nil }
        return (major, minor)
    }

    /// True when the RUNNING macOS meets the requirement.
    static func runningOSMeets(major: Int, minor: Int) -> Bool {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return meets((os.majorVersion, os.minorVersion), required: (major, minor))
    }

    /// Pure comparison — testable without touching the real OS version.
    static func meets(_ os: (major: Int, minor: Int), required: (major: Int, minor: Int)) -> Bool {
        if os.major != required.major { return os.major > required.major }
        return os.minor >= required.minor
    }

    /// The artifact to install, picked by name — `.dmg` first (legacy
    /// updater parity), then `.zip` — instead of trusting assets[0].
    static func preferredAssetURL(fromAssets assets: [[String: Any]]) -> String? {
        let urls = assets.compactMap { $0["browser_download_url"] as? String }
        for suffix in [".dmg", ".zip"] {
            if let hit = urls.first(where: { $0.lowercased().hasSuffix(suffix) }) {
                return hit
            }
        }
        return urls.first
    }
}
