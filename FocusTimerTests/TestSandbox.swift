import Foundation

/// Throwaway storage for one test: in-memory defaults, and temp folders
/// removed when the sandbox goes away. Hold it in a suite's stored
/// property — Swift Testing creates a fresh suite instance per test.
final class TestSandbox {
    private var folders: [URL] = []

    func makeDefaults() -> UserDefaults { InMemoryDefaults() }

    func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("focustimer-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        folders.append(folder)
        return folder
    }

    deinit {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
    }
}

/// UserDefaults that never reaches disk. A real suite can't be cleaned up
/// reliably: cfprefsd writes an empty plist back seconds after its removal.
/// An accessor not overridden here falls through to an empty, unique suite,
/// never to the developer's settings.
private final class InMemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    init() { super.init(suiteName: "test-\(UUID().uuidString)")! }

    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }

    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}
