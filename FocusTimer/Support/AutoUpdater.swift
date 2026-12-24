import Foundation
import AppKit

@MainActor
final class AutoUpdater: ObservableObject {
    static let shared = AutoUpdater()

    enum Phase: Equatable {
        case idle
        case downloading(Double)   // 0…1
        case installing
        case failed(String)
    }

    @Published var phase: Phase = .idle

    private init() {}

    func startUpdate(from urlString: String) {
        guard case .idle = phase, let url = URL(string: urlString) else { return }
        phase = .downloading(0)
        Task { await download(url: url) }
    }

    private func download(url: URL) async {
        // Name the download by its extension: release assets are zips;
        // legacy upstream assets were DMGs. install() branches on it.
        let ext = url.pathExtension.lowercased()
        let name = (ext == "dmg") ? "FocusTimer-update.dmg" : "FocusTimer-update.zip"
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try? FileManager.default.removeItem(at: tmp)

        do {
            let (asyncBytes, response) = try await URLSession.shared.bytes(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                phase = .failed("Download failed"); return
            }

            let total = response.expectedContentLength
            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(total > 0 ? Int(total) : 4_000_000)

            for try await byte in asyncBytes {
                buffer.append(byte)
                received += 1
                if total > 0, received % 32_768 == 0 {
                    phase = .downloading(Double(received) / Double(total))
                }
            }

            try buffer.write(to: tmp)
        } catch {
            phase = .failed(String(localized: "Download failed: \(error.localizedDescription)"))
            return
        }

        phase = .installing
        await install(download: tmp)
    }

    // MARK: - Install

    private func install(download: URL) async {
        switch download.pathExtension.lowercased() {
        case "dmg":  await installDmg(download)
        default:     await installZip(download)
        }
    }

    /// Zip assets (the release pipeline's format): extract, then the
    /// shared identity-aware replace.
    private func installZip(_ zip: URL) async {
        let extractDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTimer-update-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        // ditto preserves the .app bundle's structure and metadata.
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, extractDir.path]) == 0 else {
            phase = .failed(String(localized: "Could not extract update")); return
        }
        installApp(from: extractDir)
        try? FileManager.default.removeItem(at: extractDir)
    }

    /// Legacy DMG assets: mount, then the shared identity-aware replace.
    private func installDmg(_ dmg: URL) async {
        let mountPoint = URL(fileURLWithPath: "/tmp/FocusTimer-update-mnt")
        try? FileManager.default.removeItem(at: mountPoint)
        try? FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        guard run("/usr/bin/hdiutil", ["attach", dmg.path, "-readonly", "-nobrowse",
                                       "-noautoopen", "-mountpoint", mountPoint.path]) == 0 else {
            phase = .failed(String(localized: "Could not mount update")); return
        }

        let installed = installApp(from: mountPoint)
        _ = run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"])
        if !installed { return }
    }

    /// Identity-aware: install next to the RUNNING app, so a fork under a
    /// personal bundle id (or a non-/Applications install) updates itself
    /// instead of clobbering whatever FocusTimer.app sits in /Applications.
    /// Returns false (after surfacing the failure) if the replace failed.
    @discardableResult
    private func installApp(from dir: URL) -> Bool {
        let src = dir.appendingPathComponent("FocusTimer.app")
        let runningApp = Bundle.main.bundleURL                     // …/<dir>/FocusTimer.app
        let installDir = runningApp.deletingLastPathComponent()    // …/<dir>/
        let dst = installDir.appendingPathComponent("FocusTimer.app")

        guard AppBundle.isIntact(src) else {
            phase = .failed(String(localized: "The download is damaged or isn't FocusTimer — the current app was left untouched."))
            return false
        }

        // Last line of defense (2.2.0): verify the incoming bundle runs on
        // THIS macOS before removing the running app — the feed gate can
        // miss (no marker, hand-edited notes); the artifact's own plist
        // cannot lie.
        let plistPath = src.appendingPathComponent("Contents/Info.plist").path
        if let raw = runCapture("/usr/bin/plutil", ["-extract", "LSMinimumSystemVersion",
                                                    "raw", "-expect", "string", plistPath])?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let required = UpdateCompatibility.requiredMacOS(fromBody: "minimum-system-version: \(raw)"),
           !UpdateCompatibility.runningOSMeets(major: required.major, minor: required.minor) {
            phase = .failed(String(localized: "This update requires macOS \(required.major).\(required.minor) — the current app was left untouched."))
            return false
        }

        do {
            try AppBundle.replace(dst, with: src)
            _ = run("/usr/bin/xattr", ["-cr", dst.path])
        } catch {
            phase = .failed(String(localized: "Could not replace app — try dragging manually"))
            return false
        }

        // Relaunch updated app then quit this instance
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        relaunch.arguments = ["-n", dst.path]
        try? relaunch.run()
        NSApplication.shared.terminate(nil)
        return true
    }

    @discardableResult
    private func run(_ exe: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError  = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Runs a tool, capturing stdout (nil on a non-zero exit). Output is
    /// expected to be tiny (a plist value) — safe against pipe deadlock.
    private func runCapture(_ exe: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError  = FileHandle.nullDevice
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
