import Foundation

final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published var availableVersion: String? = nil
    @Published var downloadURL: String? = nil
    /// A newer release exists that this Mac cannot run: the banner
    /// informs — no install action is ever offered for it.
    @Published var incompatibleUpdate: (version: String, requires: String)? = nil

    private let current: String

    private init() {
        current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func check() {
        // Fork posture: update checks are opt-in — the upstream repo is
        // never queried. Point update.apiURL at a GitHub-releases-compatible
        // endpoint (e.g. your own repo) to enable:
        //   defaults write com.focustimer.app update.apiURL \
        //     "https://api.github.com/repos/YOUR/FocusTimer/releases/latest"
        // The releases LIST is fetched (normalized from a /releases/latest
        // config) so both release lines — v2.x and v3.x — are considered
        // for this Mac's OS.
        guard let apiString = UserDefaults.standard.string(forKey: UserDefaultsKeys.updateApiURL) else { return }
        let fetchString = UpdateCompatibility.releasesListURL(fromAPIURL: apiString)?.absoluteString ?? apiString
        guard let apiURL = URL(string: fetchString) else { return }
        Task {
            var req = URLRequest(url: apiURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let json = try? JSONSerialization.jsonObject(with: data) else { return }
            let releases = UpdateCompatibility.releases(fromJSON: json)
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let selection = UpdateCompatibility.select(
                from: releases,
                current: current,
                runningOS: (os.majorVersion, os.minorVersion)
            )
            await MainActor.run {
                // OS gate: a newer release this Mac can't run only
                // informs — no install action is ever offered for it.
                availableVersion = selection.offer?.version
                downloadURL = selection.offer?.assetURL
                if let incompatible = selection.incompatible, let required = incompatible.requiredMacOS {
                    incompatibleUpdate = (incompatible.version, "\(required.major).\(required.minor)")
                } else {
                    incompatibleUpdate = nil
                }
            }
        }
    }

    /// The human-facing releases page, derived from the configured API
    /// endpoint (update.apiURL) — no hard-coded repo anywhere: the
    /// fallback banner opens wherever updates are actually served from.
    /// `…/repos/OWNER/REPO/releases/latest` → `…/OWNER/REPO/releases/latest`.
    static func releasesPage(fromAPIURL apiString: String) -> URL? {
        guard let apiURL = URL(string: apiString),
              let range = apiString.range(of: "/repos/") else { return nil }
        let tail = apiString[range.upperBound...]                 // OWNER/REPO/…
        let ownerRepo = tail.split(separator: "/").prefix(2).joined(separator: "/")
        guard !ownerRepo.isEmpty else { return nil }
        let apiHost = apiURL.host ?? "github.com"
        let webHost = apiHost == "api.github.com" ? "github.com" : apiHost
        return URL(string: "https://\(webHost)/\(ownerRepo)/releases/latest")
    }

    var releasesPageURL: URL? {
        guard let apiString = UserDefaults.standard.string(forKey: UserDefaultsKeys.updateApiURL) else { return nil }
        return Self.releasesPage(fromAPIURL: apiString)
    }
}
