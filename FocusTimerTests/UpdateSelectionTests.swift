import Testing
import Foundation
@testable import FocusTimer

/// The multi-line updater: version comparison, feed decoding rules,
/// and pure selection across the v2.x/v3.x release lines.
@Suite("Update Selection")
struct UpdateSelectionTests {

    private func release(_ version: String, marker: String? = nil, asset: String? = nil) -> UpdateCompatibility.Release {
        UpdateCompatibility.Release(
            version: version,
            requiredMacOS: marker.flatMap {
                UpdateCompatibility.requiredMacOS(fromBody: "<!-- minimum-system-version: \($0) -->")
            },
            assetURL: asset
        )
    }

    // MARK: - Version comparison

    @Test func isNewerMatrix() {
        #expect(UpdateCompatibility.isNewer("3.0.1", than: "3.0.0"))
        #expect(!UpdateCompatibility.isNewer("3.0.0", than: "3.0.0"))
        #expect(!UpdateCompatibility.isNewer("2.4.1", than: "3.0.0"))
        // Numeric, not lexical: "2.10.0" > "2.9.1".
        #expect(UpdateCompatibility.isNewer("2.10.0", than: "2.9.1"))
        // Missing components default to 0.
        #expect(UpdateCompatibility.isNewer("3.1", than: "3.0.9"))
    }

    // MARK: - Selection across the release lines

    @Test func oldMacGetsTheV2LineOfferAndIncompatibleInfo() {
        let selection = UpdateCompatibility.select(
            from: [release("3.0.0", marker: "26.0"), release("2.4.1", marker: "14.0")],
            current: "2.4.0", runningOS: (15, 7)
        )
        #expect(selection.offer?.version == "2.4.1")
        #expect(selection.incompatible?.version == "3.0.0")
    }

    @Test func modernMacGetsTheHighestCompatibleAcrossLines() {
        let selection = UpdateCompatibility.select(
            from: [release("3.0.0", marker: "26.0"), release("2.4.1", marker: "14.0")],
            current: "2.4.0", runningOS: (26, 2)
        )
        #expect(selection.offer?.version == "3.0.0")
        #expect(selection.incompatible == nil)
    }

    @Test func publishOrderDoesNotShadowPendingV3Update() {
        // A v2.x release published AFTER v3.0.1 sits first in the list —
        // the semver max among compatible releases still wins.
        let selection = UpdateCompatibility.select(
            from: [release("2.4.1", marker: "14.0"), release("3.0.1", marker: "26.0")],
            current: "3.0.0", runningOS: (26, 2)
        )
        #expect(selection.offer?.version == "3.0.1")
        #expect(selection.incompatible == nil)
    }

    @Test func v3UserIsNotDowngradedByAV2Release() {
        let selection = UpdateCompatibility.select(
            from: [release("2.4.1", marker: "14.0")],
            current: "3.0.0", runningOS: (26, 2)
        )
        #expect(selection.offer == nil)
        #expect(selection.incompatible == nil)
    }

    @Test func legacyMarkerlessReleasesAreCompatible() {
        let selection = UpdateCompatibility.select(
            from: [release("3.0.0", marker: "26.0"), release("2.2.0")],
            current: "2.1.1", runningOS: (15, 0)
        )
        #expect(selection.offer?.version == "2.2.0")
        #expect(selection.incompatible?.version == "3.0.0")
    }

    @Test func nothingNewerYieldsNothing() {
        let selection = UpdateCompatibility.select(
            from: [release("3.0.0", marker: "26.0")],
            current: "3.0.0", runningOS: (26, 0)
        )
        #expect(selection.offer == nil)
        #expect(selection.incompatible == nil)
    }

    @Test func incompatibleOnlyShowsInfoWithoutOffer() {
        let selection = UpdateCompatibility.select(
            from: [release("3.0.0", marker: "26.0")],
            current: "2.4.0", runningOS: (15, 0)
        )
        #expect(selection.offer == nil)
        #expect(selection.incompatible?.version == "3.0.0")
    }

    // MARK: - Feed decoding

    @Test func decodeSkipsDraftsAndPrereleases() {
        let json: [[String: Any]] = [
            ["tag_name": "v3.0.1-rc1", "prerelease": true, "body": ""],
            ["tag_name": "v3.0.1", "draft": true, "body": ""],
            ["tag_name": "v3.0.0", "body": "<!-- minimum-system-version: 26.0 -->"],
            ["junk": 1],
        ]
        let releases = UpdateCompatibility.releases(fromJSON: json)
        #expect(releases.map(\.version) == ["3.0.0"])
    }

    @Test func decodeToleratesMissingBodyAsCompatible() {
        let json: [[String: Any]] = [["tag_name": "2.2.1"]]
        let releases = UpdateCompatibility.releases(fromJSON: json)
        #expect(releases.count == 1)
        #expect(releases[0].requiredMacOS == nil)
    }

    @Test func decodeAcceptsSingleReleaseObject() {
        let json: [String: Any] = ["tag_name": "v2.4.1", "body": "<!-- minimum-system-version: 14.0 -->"]
        let releases = UpdateCompatibility.releases(fromJSON: json)
        #expect(releases.map(\.version) == ["2.4.1"])
        #expect(releases[0].requiredMacOS?.major == 14)
    }

    @Test func decodePicksThePreferredAssetByName() {
        let json: [String: Any] = [
            "tag_name": "v3.0.1",
            "body": "",
            "assets": [
                ["browser_download_url": "https://example.com/FocusTimer-v3.0.1.zip"],
                ["browser_download_url": "https://example.com/FocusTimer-v3.0.1.dmg"],
            ],
        ]
        #expect(UpdateCompatibility.releases(fromJSON: json)[0].assetURL?.hasSuffix(".dmg") == true)
    }
}
