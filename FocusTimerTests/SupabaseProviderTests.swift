import Testing
import Foundation
@testable import FocusTimer

/// How the Supabase provider treats a server that says no.
@Suite("Supabase Provider")
struct SupabaseProviderTests {
    private let sandbox = TestSandbox()

    private static let signIn = "/auth/v1/token"
    private static let profiles = "/rest/v1/profiles"
    private static let dailyStats = "/rest/v1/daily_stats"
    private static let session = #"{"access_token":"token","user":{"id":"me"}}"#

    private func makeProvider(_ server: StubServer) -> SupabaseProvider {
        var config = SocialConfig()
        config.provider = .supabase
        config.baseURL = server.baseURL
        config.anonKey = "anon"
        return SupabaseProvider(config: config, session: server.session, defaults: sandbox.makeDefaults())
    }

    /// Sign-in always works; every other request gets `status`.
    private func server(answering status: Int, body: String = "[]") -> StubServer {
        StubServer { path, _ in
            path == Self.signIn ? (200, Self.session) : (status, body)
        }
    }

    /// Rejects the data request however often the sign-in succeeds. Gives in
    /// after ten tries, so that a retry loop fails the test and not hangs it.
    private func rejectingServer() -> StubServer {
        StubServer { path, hit in
            if path == Self.signIn { return (200, Self.session) }
            return hit <= 10 ? (401, "{}") : (200, "[]")
        }
    }

    private var stats: TodayStats {
        TodayStats(username: "me", date: "2026-01-01", sessions: 1, focusMinutes: 25, streak: 1, exportedAt: Date())
    }

    @Test func aReadRejectedAfterAFreshSignInGivesUp() async {
        let server = rejectingServer()
        let provider = makeProvider(server)

        await #expect(throws: SupabaseError.self) { try await provider.fetchFriendsStats(usernames: ["a"]) }
        #expect(server.hits(Self.profiles) == 2)
        #expect(server.hits(Self.signIn) == 2)
    }

    @Test func aWriteRejectedAfterAFreshSignInGivesUp() async {
        let server = rejectingServer()
        let provider = makeProvider(server)

        await #expect(throws: SupabaseError.self) { try await provider.postTodayStats(stats) }
        #expect(server.hits(Self.dailyStats) == 2)
        #expect(server.hits(Self.signIn) == 2)
    }

    @Test func oneRejectionSignsInAgainAndRetries() async throws {
        let server = StubServer { path, hit in
            if path == Self.signIn { return (200, Self.session) }
            return hit == 1 ? (401, "{}") : (201, "")
        }
        try await makeProvider(server).postTodayStats(stats)

        #expect(server.hits(Self.dailyStats) == 2)
        #expect(server.hits(Self.signIn) == 2)
    }

    @Test(arguments: [400, 403, 404, 500, 503])
    func aFailedWriteThrows(status: Int) async {
        let provider = makeProvider(server(answering: status, body: #"{"message":"no"}"#))

        await #expect(throws: (any Error).self) { try await provider.postTodayStats(stats) }
        await #expect(throws: (any Error).self) { try await provider.registerUsername("me") }
    }

    @Test(arguments: [400, 403, 404, 500, 503])
    func aFailedReadThrowsInsteadOfReturningNoFriends(status: Int) async {
        let provider = makeProvider(server(answering: status, body: #"{"message":"no"}"#))

        await #expect(throws: (any Error).self) { try await provider.fetchFriendsStats(usernames: ["a"]) }
    }

    @Test func anUnreadableReadThrows() async {
        let provider = makeProvider(server(answering: 200, body: "<html>captive portal</html>"))

        await #expect(throws: (any Error).self) { try await provider.fetchFriendsStats(usernames: ["a"]) }
    }

    @Test func aTakenUsernameIsStillReportedAsTaken() async {
        let provider = makeProvider(server(answering: 409, body: "{}"))

        await #expect {
            try await provider.registerUsername("me")
        } throws: { error in
            if case SocialError.usernameTaken = error { true } else { false }
        }
    }
}
