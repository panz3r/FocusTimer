import Testing
import Foundation
@testable import FocusTimer

/// The updater's download: what lands on disk, and what counts as failure.
@Suite("File Download")
struct FileDownloadTests {
    private let sandbox = TestSandbox()

    @Test func savesTheFileOverAnOldOne() async throws {
        let server = StubServer { _, _ in (200, "new contents") }
        let destination = try sandbox.makeFolder().appendingPathComponent("update.zip")
        try Data("old".utf8).write(to: destination)

        try await FileDownload.run(from: server.baseURL.appendingPathComponent("update.zip"),
                                   to: destination, session: server.session) { _ in }

        #expect(try String(contentsOf: destination, encoding: .utf8) == "new contents")
    }

    @Test(arguments: [404, 500])
    func anErrorPageIsNotSavedAsTheDownload(status: Int) async throws {
        let server = StubServer { _, _ in (status, "error page") }
        let destination = try sandbox.makeFolder().appendingPathComponent("update.zip")

        await #expect(throws: FileDownload.BadResponse.self) {
            try await FileDownload.run(from: server.baseURL.appendingPathComponent("update.zip"),
                                       to: destination, session: server.session) { _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }
}
