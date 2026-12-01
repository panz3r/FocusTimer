import Foundation

final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published var availableVersion: String? = nil
    @Published var downloadURL: String? = nil
    /// A newer release exists that this Mac cannot run (2.2.0): the banner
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
        guard let apiString = UserDefaults.standard.string(forKey: UserDefaultsKeys.updateApiURL),
              let apiURL = URL(string: apiString) else { return }
        Task {
            var req = URLRequest(url: apiURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag  = json["tag_name"] as? String,
                  let body = json["body"] as? String else { return }
            let remote = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard isNewer(remote, than: current) else { return }
            await MainActor.run {
                // OS gate (2.2.0): a newer release may require a newer
                // macOS than this Mac runs — inform, don't offer (the
                // installer would otherwise brick the install).
                if let required = UpdateCompatibility.requiredMacOS(fromBody: body),
                   !UpdateCompatibility.runningOSMeets(major: required.major, minor: required.minor) {
                    incompatibleUpdate = (remote, "\(required.major).\(required.minor)")
                    availableVersion = nil
                    downloadURL = nil
                    return
                }
                incompatibleUpdate = nil
                availableVersion = remote
                downloadURL = UpdateCompatibility.preferredAssetURL(
                    fromAssets: (json["assets"] as? [[String: Any]]) ?? []
                )
            }
        }
    }

    private func isNewer(_ remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator:  ".").compactMap { Int($0) }
        for i in 0..<max(r.count, l.count) {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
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
