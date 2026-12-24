import Testing
import Foundation
@testable import FocusTimer

/// The updater's safety net: what counts as an installable download, and
/// that a failed replace never costs the user their app.
/// Serialized: the signature check blocks its thread until another one does
/// the work. Run in parallel on a CI machine with few cores, these tests took
/// every thread and hung the whole run.
@Suite("App Bundle Replacement", .serialized)
struct AppBundleTests {
    private let sandbox = TestSandbox()

    /// A minimal, ad-hoc signed app. `marker` tells copies apart.
    private func makeApp(in folder: URL, marker: String) throws -> URL {
        let app = folder.appendingPathComponent("FocusTimer.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        let resources = app.appendingPathComponent("Contents/Resources")
        let fm = FileManager.default
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("FocusTimer"))
        let plist = ["CFBundleExecutable": "FocusTimer", "CFBundleIdentifier": "test.app", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data(marker.utf8).write(to: resources.appendingPathComponent("marker"))

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["-f", "-s", "-", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run()
        sign.waitUntilExit()
        try #require(sign.terminationStatus == 0)
        return app
    }

    private func marker(of app: URL) -> String? {
        try? String(contentsOf: app.appendingPathComponent("Contents/Resources/marker"), encoding: .utf8)
    }

    @Test func onlyACompleteUnalteredAppIsIntact() throws {
        let folder = try sandbox.makeFolder()
        #expect(!AppBundle.isIntact(folder.appendingPathComponent("FocusTimer.app")))   // missing

        let app = try makeApp(in: folder, marker: "new")
        #expect(AppBundle.isIntact(app))

        try Data("changed".utf8).write(to: app.appendingPathComponent("Contents/Resources/marker"))
        #expect(!AppBundle.isIntact(app))
    }

    @Test func replaceSwapsTheAppAndKeepsItIntact() throws {
        let installFolder = try sandbox.makeFolder()
        let installed = try makeApp(in: installFolder, marker: "old")
        let new = try makeApp(in: sandbox.makeFolder(), marker: "new")

        try AppBundle.replace(installed, with: new)
        #expect(marker(of: installed) == "new")
        #expect(AppBundle.isIntact(installed))
        #expect(try FileManager.default.contentsOfDirectory(atPath: installFolder.path) == ["FocusTimer.app"])
    }

    @Test func failedReplaceKeepsTheInstalledApp() throws {
        let installed = try makeApp(in: sandbox.makeFolder(), marker: "old")
        let missing = try sandbox.makeFolder().appendingPathComponent("FocusTimer.app")

        #expect(throws: (any Error).self) { try AppBundle.replace(installed, with: missing) }
        #expect(marker(of: installed) == "old")
        #expect(AppBundle.isIntact(installed))
    }
}
