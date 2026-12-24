import Foundation

/// SocialProvider implementation for a Supabase-compatible backend
/// (Upstream's hosted instance or any self-hosted one). URL and publishable
/// key come from SocialConfig — nothing is hardcoded.
///
/// Identity: an anonymous per-device account (generated email + UUID
/// password) created on first use, exactly like the upstream flow. The
/// display username is registered into the `profiles` table so friends
/// can find this user.
actor SupabaseProvider: SocialProvider {
    private let config: SocialConfig
    private let session: URLSession
    private let defaults: UserDefaults

    private var token: String?
    private var uid: String?

    init(config: SocialConfig, session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.config = config
        self.session = session
        self.defaults = defaults
        token = defaults.string(forKey: UserDefaultsKeys.supabaseToken)
        uid = defaults.string(forKey: UserDefaultsKeys.supabaseUserId)
    }

    nonisolated var isConfigured: Bool { config.baseURL != nil && config.anonKey != nil }

    nonisolated var displayName: String { "Supabase (\(config.baseURL?.host ?? "—"))" }

    private nonisolated var baseURL: String { config.baseURL?.absoluteString ?? "" }
    private nonisolated var anon: String { config.anonKey ?? "" }

    // MARK: - Identity

    func registerUsername(_ name: String) async throws {
        try await ensureAuthenticated()
        guard let id = uid else { throw SocialError.notConfigured }
        do {
            // Upsert keyed on our own id: re-registering under the same
            // account just renames; a conflict means someone else owns it.
            try await upsert("/rest/v1/profiles", body: ["id": id, "username": name])
        } catch let error as SupabaseError {
            if case .conflict = error { throw SocialError.usernameTaken }
            throw error
        }
    }

    // MARK: - Stats

    func postTodayStats(_ stats: TodayStats) async throws {
        try await ensureAuthenticated()
        guard let id = uid else { throw SocialError.notConfigured }
        try await upsert("/rest/v1/daily_stats", body: [
            "user_id": id, "date": stats.date,
            "sessions": stats.sessions, "focus_minutes": stats.focusMinutes, "streak": stats.streak
        ])
    }

    /// Resolves usernames through the `profiles` table, then reads those
    /// users' last-7-day `daily_stats` rows and reduces to today's numbers.
    func fetchFriendsStats(usernames: [String]) async throws -> [FriendStats] {
        try await ensureAuthenticated()
        guard !usernames.isEmpty else { return [] }
        let list = usernames.joined(separator: ",")
        let profiles = try await get("/rest/v1/profiles", query: [
            "username": "in.(\(list))", "select": "*"
        ])
        let ids = profiles.compactMap { $0["id"] as? String }
        guard !ids.isEmpty else { return [] }

        let since = DateFormatter.yyyyMMdd.string(
            from: Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
        )
        let rows = try await get("/rest/v1/daily_stats", query: [
            "user_id": "in.(\(ids.joined(separator: ",")))", "date": "gte.\(since)", "select": "*"
        ])
        let today = DateFormatter.yyyyMMdd.string(from: Date())

        return profiles.compactMap { p in
            guard let id = p["id"] as? String,
                  let username = p["username"] as? String else { return nil }
            let mine = rows.filter { ($0["user_id"] as? String) == id }
            let todayRow = mine.first(where: { ($0["date"] as? String) == today })
            return FriendStats(
                username: username,
                sessions: todayRow?["sessions"] as? Int ?? 0,
                focusMinutes: todayRow?["focus_minutes"] as? Int ?? 0,
                streak: todayRow?["streak"] as? Int ?? 0,
                lastUpdated: Date()
            )
        }
    }

    // MARK: - Auth (upstream-compatible anonymous device accounts)

    func ensureAuthenticated() async throws {
        if token != nil, uid != nil { return }
        do    { try await signIn()  }
        catch { try await signUp()  }
    }

    private func signUp() async throws {
        let body: [String: Any] = ["email": deviceEmail, "password": deviceId]
        let r = try await authPost("/auth/v1/signup", body: body)
        guard let tok = r["access_token"] as? String,
              let u   = (r["user"] as? [String: Any])?["id"] as? String
        else { throw SupabaseError.authFailed }
        store(token: tok, uid: u)
    }

    private func signIn() async throws {
        let body: [String: Any] = ["email": deviceEmail, "password": deviceId]
        let r = try await authPost("/auth/v1/token?grant_type=password", body: body)
        guard let tok = r["access_token"] as? String,
              let u   = (r["user"] as? [String: Any])?["id"] as? String
        else { throw SupabaseError.authFailed }
        store(token: tok, uid: u)
    }

    private func reAuth() async throws {
        token = nil; uid = nil
        try await signIn()
    }

    private var deviceId: String {
        if let id = defaults.string(forKey: UserDefaultsKeys.supabaseDeviceId) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: UserDefaultsKeys.supabaseDeviceId)
        return id
    }

    private var deviceEmail: String {
        let safe = deviceId.prefix(16).lowercased().filter(\.isHexDigit)
        return "d\(safe)@focustimer.local"
    }

    private func store(token t: String, uid u: String) {
        token = t; uid = u
        defaults.set(t, forKey: UserDefaultsKeys.supabaseToken)
        defaults.set(u, forKey: UserDefaultsKeys.supabaseUserId)
    }

    // MARK: - HTTP

    private func get(_ path: String, query: [String: String]) async throws -> [[String: Any]] {
        guard var comps = URLComponents(string: baseURL + path) else {
            throw SupabaseError.badURL
        }
        comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = comps.url else {
            throw SupabaseError.badURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let data = try await sendAuthorized(req)
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw SupabaseError.decodingError
        }
        return rows
    }

    private func upsert(_ path: String, body: [String: Any]) async throws {
        guard let url = URL(string: baseURL + path) else {
            throw SupabaseError.badURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try await sendAuthorized(req)
    }

    /// Sends a signed-in request and returns the body of a successful answer.
    /// A 401 gets one fresh sign-in and one retry: a server that still says no
    /// is an error, not a reason to go round again.
    private func sendAuthorized(_ request: URLRequest) async throws -> Data {
        var (data, status) = try await send(request)
        if status == 401 {
            try await reAuth()
            (data, status) = try await send(request)
        }
        switch status {
        case 200..<300: return data
        case 401:       throw SupabaseError.notAuthenticated
        case 409:       throw SupabaseError.conflict
        default:        throw SocialError.httpStatus(status)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        var req = request
        setBaseHeaders(&req)   // here, so a retry carries the new token
        let (data, resp) = try await session.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func authPost(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: baseURL + path) else {
            throw SupabaseError.badURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(anon, forHTTPHeaderField: "apikey")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SupabaseError.decodingError
        }
        if let msg = json["error_description"] as? String { throw SupabaseError.serverError(msg) }
        if let msg = json["msg"] as? String, json["access_token"] == nil { throw SupabaseError.serverError(msg) }
        return json
    }

    private func setBaseHeaders(_ req: inout URLRequest) {
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(anon, forHTTPHeaderField: "apikey")
        if let t = token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
    }
}

enum SupabaseError: LocalizedError {
    case authFailed, notAuthenticated, conflict, decodingError, serverError(String), badURL

    var errorDescription: String? {
        switch self {
        case .authFailed:          return String(localized: "Sign-in failed. Check your Supabase config and make sure email confirmation is disabled.")
        case .notAuthenticated:    return String(localized: "Not signed in.")
        case .conflict:            return String(localized: "Username already taken.")
        case .decodingError:       return String(localized: "Unexpected server response.")
        case .badURL:              return String(localized: "The Supabase URL is invalid.")
        case .serverError(let m):  return m
        }
    }
}
