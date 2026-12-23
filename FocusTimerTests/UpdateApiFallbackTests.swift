import Testing
import Foundation
@testable import FocusTimer

/// The releases-page fallback derives from the configured
/// update.apiURL — no hard-coded repo anywhere.
@Suite("Update API Fallback")
struct UpdateApiFallbackTests {

    @Test func githubAPIURLDerivesTheWebPage() {
        let page = UpdateChecker.releasesPage(fromAPIURL: "https://api.github.com/repos/panz3r/FocusTimer/releases/latest")
        #expect(page?.absoluteString == "https://github.com/panz3r/FocusTimer/releases/latest")
    }

    @Test func ghesStyleURLStripsTheAPIPrefix() {
        let page = UpdateChecker.releasesPage(fromAPIURL: "https://ghes.example.com/api/v3/repos/acme/FocusTimer/releases/latest")
        #expect(page?.absoluteString == "https://ghes.example.com/acme/FocusTimer/releases/latest")
    }

    @Test func deeperPathsTruncateToOwnerRepo() {
        let page = UpdateChecker.releasesPage(fromAPIURL: "https://api.github.com/repos/panz3r/FocusTimer/releases/tags/v9.9.9")
        #expect(page?.absoluteString == "https://github.com/panz3r/FocusTimer/releases/latest")
    }

    @Test func nonRepoEndpointsYieldNil() {
        #expect(UpdateChecker.releasesPage(fromAPIURL: "https://updates.example.com/feed.json") == nil)
        #expect(UpdateChecker.releasesPage(fromAPIURL: "") == nil)
    }

    @Test func listEndpointURLStillDerivesTheWebPage() {
        let page = UpdateChecker.releasesPage(fromAPIURL: "https://api.github.com/repos/panz3r/FocusTimer/releases?per_page=30")
        #expect(page?.absoluteString == "https://github.com/panz3r/FocusTimer/releases/latest")
    }

    // MARK: - Feed URL normalization

    @Test func releasesLatestNormalizesToTheListEndpoint() {
        #expect(UpdateCompatibility.releasesListURL(fromAPIURL: "https://api.github.com/repos/panz3r/FocusTimer/releases/latest")?
            .absoluteString == "https://api.github.com/repos/panz3r/FocusTimer/releases?per_page=30")
        #expect(UpdateCompatibility.releasesListURL(fromAPIURL: "https://ghes.example.com/api/v3/repos/acme/FocusTimer/releases/latest")?
            .absoluteString == "https://ghes.example.com/api/v3/repos/acme/FocusTimer/releases?per_page=30")
    }

    @Test func releasesEndpointGetsTheListQuery() {
        #expect(UpdateCompatibility.releasesListURL(fromAPIURL: "https://api.github.com/repos/panz3r/FocusTimer/releases")?
            .absoluteString == "https://api.github.com/repos/panz3r/FocusTimer/releases?per_page=30")
    }

    @Test func nonReleasesFeedURLsAreLeftAsConfigured() {
        #expect(UpdateCompatibility.releasesListURL(fromAPIURL: "https://updates.example.com/feed.json") == nil)
    }
}
