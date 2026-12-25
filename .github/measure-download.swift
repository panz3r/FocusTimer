// Temporary: how much main-thread time each way of downloading costs.
import Foundation

@main
struct Measure {
    @MainActor
    static func main() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("measure.bin")
        try Data(count: 4_000_000).write(to: file)

        try await report("byte by byte (current updater)") {
            let (bytes, _) = try await URLSession.shared.bytes(from: file)
            var buffer = Data()
            buffer.reserveCapacity(4_000_000)
            for try await byte in bytes { buffer.append(byte) }
        }
        try await report("download task") {
            _ = try await URLSession.shared.download(from: file)
        }
    }

    @MainActor
    static func report(_ name: String, _ work: @MainActor () async throws -> Void) async throws {
        let clock = ContinuousClock()
        var longest = Duration.zero
        let heartbeat = Task { @MainActor in
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                longest = max(longest, clock.now - last)
                last = clock.now
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let start = clock.now
        try await work()
        let wall = clock.now - start
        let used = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1_000_000
        try await Task.sleep(for: .milliseconds(20))
        heartbeat.cancel()
        print("MEASURE \(name): wall \(wall), main-thread CPU \(used) ms, longest main-thread stall \(longest)")
    }
}
