import Testing
import Foundation
@testable import FocusTimer

/// 2.2.0: the update OS-compatibility gates — marker parsing, OS
/// comparison, and the name-based asset pick.
@Suite("Update Compatibility")
struct UpdateCompatibilityTests {

    private func req(_ body: String) -> String? {
        UpdateCompatibility.requiredMacOS(fromBody: body).map { "\($0.major).\($0.minor)" }
    }

    // MARK: - Marker parsing

    @Test func markerParsedFromHTMLComment() {
        let body = "Release notes...\n<!-- minimum-system-version: 26.0 -->\nMore notes."
        #expect(req(body) == "26.0")
    }

    @Test func markerWithoutCommentWrappersAlsoParses() {
        // The workflow stamps the full HTML comment, but a bare line
        // parses too (hand-written notes, copied markers).
        #expect(req("min: minimum-system-version: 14.2") == "14.2")
    }

    @Test func markerToleratesWhitespace() {
        #expect(req("<!-- minimum-system-version:   26.0  -->") == "26.0")
    }

    @Test func absentOrMalformedMarkerYieldsNil() {
        #expect(req("Plain notes, no marker.") == nil)
        #expect(req("<!-- minimum-system-version: banana -->") == nil)
        #expect(req("") == nil)
        #expect(req("<!-- minimum-system-version: 26 -->") == nil)
    }

    // MARK: - OS comparison

    @Test func osComparisonMatrix() {
        // Same major: minor decides (>=).
        #expect(UpdateCompatibility.meets((26, 0), required: (26, 0)))
        #expect(UpdateCompatibility.meets((26, 5), required: (26, 0)))
        #expect(!UpdateCompatibility.meets((26, 0), required: (26, 7)))
        // Lower major never meets, even with a huge minor.
        #expect(!UpdateCompatibility.meets((15, 99), required: (26, 0)))
        // Higher major always meets.
        #expect(UpdateCompatibility.meets((27, 0), required: (26, 7)))
    }

    @Test func runningOSMeetsSanity() {
        // Against the REAL running OS: trivial floors pass, absurd ones
        // don't.
        #expect(UpdateCompatibility.runningOSMeets(major: 10, minor: 0))
        #expect(!UpdateCompatibility.runningOSMeets(major: 99, minor: 0))
    }

    // MARK: - Asset pick

    private func asset(_ name: String) -> [[String: Any]] {
        [["browser_download_url": "https://example.com/\(name)"]]
    }

    @Test func assetPickPrefersDMGThenZip() {
        #expect(UpdateCompatibility.preferredAssetURL(fromAssets: asset("FocusTimer-v2.zip") + asset("FocusTimer-v2.dmg"))?
            .hasSuffix(".dmg") == true)
        #expect(UpdateCompatibility.preferredAssetURL(fromAssets: asset("FocusTimer-v2.zip"))?
            .hasSuffix(".zip") == true)
    }

    @Test func assetPickFallsBackToFirst() {
        #expect(UpdateCompatibility.preferredAssetURL(fromAssets: asset("readme.txt") + asset("FocusTimer-v2.dmg"))?
            .hasSuffix(".txt") == false)
        #expect(UpdateCompatibility.preferredAssetURL(fromAssets: []) == nil)
    }
}
