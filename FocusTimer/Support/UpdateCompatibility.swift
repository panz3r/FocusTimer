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

    // MARK: - Version comparison

    /// Numeric per-component comparison — "2.10.0" > "2.9.1".
    static func isNewer(_ remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator:  ".").compactMap { Int($0) }
        for i in 0..<max(r.count, l.count) {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    // MARK: - Multi-line release selection

    /// One feed release, decoded to the fields selection needs.
    struct Release {
        let version: String
        let requiredMacOS: (major: Int, minor: Int)?
        let assetURL: String?
    }

    /// The chosen updates for this machine: the offer (highest compatible
    /// newer release) and the incompatible info (highest newer release
    /// this Mac can't run), independently.
    struct Selection {
        let offer: Release?
        let incompatible: Release?
    }

    /// Decodes a releases-list JSON array (or a single-release JSON object,
    /// the legacy `/releases/latest` shape) — drafts and prereleases are
    /// skipped, malformed entries are tolerated, and a missing body counts
    /// as marker-less (compatible).
    static func releases(fromJSON json: Any) -> [Release] {
        let dicts: [[String: Any]]
        if let list = json as? [[String: Any]] {
            dicts = list
        } else if let single = json as? [String: Any] {
            dicts = [single]
        } else {
            return []
        }
        return dicts.compactMap { dict in
            guard (dict["draft"] as? Bool) != true,
                  (dict["prerelease"] as? Bool) != true,
                  let tag = dict["tag_name"] as? String else { return nil }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let body = dict["body"] as? String ?? ""
            return Release(
                version: version,
                requiredMacOS: requiredMacOS(fromBody: body),
                assetURL: preferredAssetURL(fromAssets: (dict["assets"] as? [[String: Any]]) ?? [])
            )
        }
    }

    /// Picks the updates for this machine across the release lines: the
    /// offer is the highest-versioned compatible release newer than
    /// `current` (semver — order-independent, immune to publish order);
    /// the incompatible info is the highest-versioned newer release the
    /// running OS can't run.
    static func select(from releases: [Release], current: String,
                       runningOS: (major: Int, minor: Int)) -> Selection {
        var offer: Release?
        var incompatible: Release?
        for release in releases where isNewer(release.version, than: current) {
            let compatible = release.requiredMacOS.map { meets(runningOS, required: $0) } ?? true
            if compatible {
                if let existing = offer, !isNewer(release.version, than: existing.version) { continue }
                offer = release
            } else {
                if let existing = incompatible, !isNewer(release.version, than: existing.version) { continue }
                incompatible = release
            }
        }
        return Selection(offer: offer, incompatible: incompatible)
    }

    /// The releases-LIST endpoint derived from the configured
    /// update.apiURL: `…/releases/latest` and `…/releases` normalize to
    /// `…/releases?per_page=30`; nil for any other URL (callers fetch the
    /// configured URL as-is — a single-release JSON object still works).
    static func releasesListURL(fromAPIURL apiString: String) -> URL? {
        let base: String
        if apiString.hasSuffix("/releases/latest") {
            base = String(apiString.dropLast("/latest".count))
        } else if apiString.hasSuffix("/releases") {
            base = apiString
        } else {
            return nil
        }
        let separator = base.contains("?") ? "&" : "?"
        return URL(string: base + separator + "per_page=30")
    }
}
