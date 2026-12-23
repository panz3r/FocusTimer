import Foundation

/// Throwaway storage for one test: isolated defaults suites and temp
/// folders, removed when the sandbox goes away. Hold it in a suite's stored
/// property — Swift Testing creates a fresh suite instance per test.
final class TestSandbox {
    private var suites: [(name: String, defaults: UserDefaults)] = []
    private var folders: [URL] = []

    func makeDefaults() -> UserDefaults {
        let name = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        suites.append((name, defaults))
        return defaults
    }

    func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("focustimer-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        folders.append(folder)
        return folder
    }

    deinit {
        let preferences = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences")
        for suite in suites {
            suite.defaults.removePersistentDomain(forName: suite.name)
            // Flush first: removing the domain can leave an empty plist.
            suite.defaults.synchronize()
            try? FileManager.default.removeItem(
                at: preferences.appendingPathComponent("\(suite.name).plist")
            )
        }
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
    }
}
