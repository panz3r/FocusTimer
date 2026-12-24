import Foundation

/// Downloads a file without doing any of the transfer work on the caller's
/// thread: URLSession writes it to disk and only reports how far it got.
enum FileDownload {
    /// The server answered with something other than the file.
    struct BadResponse: Error {}

    /// Saves `url` to `destination`, replacing what is there. `progress` gets
    /// values from 0 to 1, on a background queue.
    static func run(from url: URL, to destination: URL, session: URLSession = .shared,
                    progress: @escaping @Sendable (Double) -> Void) async throws {
        var observation: NSKeyValueObservation?
        defer { observation?.invalidate() }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let task = session.downloadTask(with: url) { file, response, error in
                // `file` is deleted when this handler returns: move it now.
                continuation.resume(with: Result {
                    if let error { throw error }
                    guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                        throw BadResponse()
                    }
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: file, to: destination)
                })
            }
            observation = task.progress.observe(\.fractionCompleted) { taskProgress, _ in
                progress(taskProgress.fractionCompleted)
            }
            task.resume()
        }
    }
}
