import Auth
import Foundation
import Functions
import IOIBackend
import IOIWire
import PostgREST

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The real backend, for the schema in supabase/migrations.
/// Configure it with the project URL and its publishable key.
public struct SupabaseBackend: Backend {
    /// Every request goes through this one function.
    public typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// Ephemeral, so no answer or token is ever cached on disk.
    private static let session = URLSession(configuration: .ephemeral)

    private static let live: Fetch = { request in
        var request = request
        request.timeoutInterval = 15 // the default 60 s stalls the upload queue on dead Wi-Fi
        return try await session.data(for: request)
    }

    private let auth: AuthClient
    private let db: PostgrestClient
    private let functions: FunctionsClient

    #if os(iOS) || os(macOS)
        /// Keeps the session in the Keychain.
        public init(url: URL, publishableKey: String) {
            self.init(url: url, publishableKey: publishableKey,
                      storage: AuthClient.Configuration.defaultLocalStorage)
        }
    #endif

    public init(url: URL, publishableKey: String, storage: any AuthLocalStorage,
                fetch: Fetch? = nil) {
        let fetch = fetch ?? Self.live
        let headers = ["apikey": publishableKey]
        let auth = AuthClient(url: url.appendingPathComponent("auth/v1"), headers: headers,
                              flowType: .implicit, localStorage: storage, logger: nil, fetch: fetch)
        let signedIn: Fetch = { request in
            var request = request
            request.setValue("Bearer \(try await auth.session.accessToken)", forHTTPHeaderField: "Authorization")
            return try await fetch(request)
        }
        // A phone with a slow clock takes an expired token for a good one, so renew it once.
        let renewing: Fetch = { request in
            let answer = try await signedIn(request)
            guard (answer.1 as? HTTPURLResponse)?.statusCode == 401 else { return answer }
            _ = try await auth.refreshSession()
            return try await signedIn(request)
        }
        self.auth = auth
        // The app retries by itself, so the library does not.
        db = PostgrestClient(url: url.appendingPathComponent("rest/v1"), headers: headers,
                             fetch: renewing, retryEnabled: false)
        functions = FunctionsClient(url: url.appendingPathComponent("functions/v1"), headers: headers,
                                    fetch: signedIn)
    }

    // MARK: Errors

    /// The only codes with which the database refuses an entry for good.
    private static func refusesEntry(_ code: String) -> Bool {
        code == "PT422" || code == "42501"
    }

    /// Other calls also fail for good on bad data, a broken constraint or a raised refusal.
    private static func refusesCall(_ code: String) -> Bool {
        refusesEntry(code) || code == "P0001"
            || (code.count == 5 && (code.hasPrefix("22") || code.hasPrefix("23")))
    }

    /// The auth server names every error. A gateway or a sign-in page in between does not,
    /// and says nothing about the session or the code.
    private static func named(_ code: ErrorCode) -> Bool {
        code != .unknown && code != .unexpectedFailure
    }

    /// For calls made with a session: an auth failure means the session is gone,
    /// never that the data was refused, so queued entries are kept.
    private func run<T: Sendable>(refusal: (String) -> Bool = SupabaseBackend.refusesCall,
                                  _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as PostgrestError where refusal(error.code ?? "") {
            throw BackendError.rejected
        } catch let error as PostgrestError where error.code == "PT425" {
            throw BackendError.notYet
        } catch AuthError.sessionMissing {
            throw BackendError.signedOut
        } catch let AuthError.api(_, code, _, response)
            where [400, 401, 403, 404].contains(response.statusCode) && Self.named(code) {
            throw BackendError.signedOut
        } catch FunctionsError.httpError(code: 401, data: _) {
            throw BackendError.signedOut
        }
    }

    /// For the two sign-in calls, where a 4xx is a bad address or code.
    private func signingIn<T: Sendable>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let AuthError.api(_, code, _, _) where code == .userBanned {
            throw BackendError.accountClosed
        } catch let AuthError.api(_, code, _, response)
            where [400, 403, 422].contains(response.statusCode) && Self.named(code) {
            throw BackendError.rejected
        }
    }

    private func me() throws -> String {
        guard let user = auth.currentUser else { throw BackendError.signedOut }
        return user.id.uuidString.lowercased()
    }

    private func value<T: Decodable & Sendable>(_ query: () throws -> PostgrestBuilder) async throws -> T {
        try await run { try await query().execute().value }
    }

    private func write(refusal: (String) -> Bool = SupabaseBackend.refusesCall,
                       _ query: () throws -> PostgrestBuilder) async throws {
        try await run(refusal: refusal) { () -> Void in
            // A saved write answers with nothing. A body means something else answered, such as a sign-in page.
            guard try await query().execute().data.isEmpty else { throw URLError(.cannotParseResponse) }
        }
    }

    /// For functions that answer `false` instead of raising.
    private func require(_ query: () throws -> PostgrestBuilder) async throws {
        let done: Bool = try await value(query)
        guard done else { throw BackendError.rejected }
    }

    // MARK: Accounts

    public func currentUser() async -> UserID? {
        (try? me()).map { UserID(raw: $0) }
    }

    public func sendCode(email: String, creating: Bool) async throws {
        try await signingIn {
            do {
                try await auth.signInWithOTP(email: email, shouldCreateUser: creating)
            } catch let AuthError.api(_, code, _, _) where code == .otpDisabled && !creating {
                // No such account: answer as if the code had been sent.
            }
        }
    }

    public func verify(email: String, code: String) async throws -> UserID {
        // Pasted codes can come with spaces, and an Arabic or Hindi keyboard types its own digits.
        let code = code.compactMap(\.wholeNumberValue).map(String.init).joined()
        return try await signingIn {
            // A code is six digits. Longer is a password, which the database keeps for one
            // account only: the one set up for App Review.
            let id = code.count > 6
                ? try await auth.signIn(email: email, password: code).user.id
                : try await auth.verifyOTP(email: email, token: code, type: .email).user.id
            return UserID(raw: id.uuidString.lowercased())
        }
    }

    /// The local session is removed even when the server cannot be reached.
    public func signOut() async throws {
        try? await auth.signOut(scope: .local)
    }

    public func signOutOthers() async throws {
        _ = try me()
        try await run {
            // The library calls a refused token a success. This renews the token, or throws.
            _ = try await auth.user()
            try await auth.signOut(scope: .others)
        }
    }

    /// The session stays until `signOut`, so the app can record the deletion first.
    public func deleteAccount() async throws {
        _ = try me()
        try await run { () -> Void in
            try await functions.invoke("delete-account") { _, response -> Void in
                // The function answers 204. A sign-in page answers 200, and nothing was deleted.
                guard response.statusCode == 204 else { throw URLError(.cannotParseResponse) }
            }
        }
    }

    public func myProfile() async throws -> Profile? {
        let id = try me()
        let found: [Profile] = try await value { db.from("profiles").select("id,name").eq("id", value: id) }
        if found.isEmpty { try await requireAccount() }
        return found.first
    }

    /// A deleted account's token still reads, as nothing, for up to an hour. So ask the auth
    /// server before calling the account new, and drop the session of one that is gone.
    private func requireAccount() async throws {
        do {
            try await run { _ = try await auth.user() }
        } catch BackendError.signedOut {
            try await signOut()
            throw BackendError.signedOut
        }
    }

    public func myAgeBand() async throws -> AgeBand? {
        _ = try me()
        let band: String? = try await value { try db.rpc("my_band") }
        return switch band {
        case "14-17": .teen
        case "18+": .adult
        default: nil
        }
    }

    public func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile {
        _ = try me()
        let band: AnyJSON = systemBand.map(Self.json) ?? .null
        try await write {
            try db.rpc("create_profile", params: [
                "p_name": .string(name), "p_birth_date": .string(birthDate), "p_os_band": band,
            ] as [String: AnyJSON])
        }
        // The server trims the name, so read back what it stored.
        guard let profile = try await myProfile() else { throw BackendError.rejected }
        return profile
    }

    public func reportAgeBand(_ band: AgeBand) async throws -> Bool {
        _ = try me()
        return try await value { try db.rpc("report_age_band", params: ["p_os_band": Self.json(band)]) }
    }

    private static func json(_ band: AgeBand) -> AnyJSON {
        switch band {
        case .under14: .string("under14")
        case .teen: .string("14-17")
        case .adult: .string("18+")
        }
    }

    // MARK: Entries

    private struct Row: Decodable {
        let id: IOIID
        let owner: UserID
        let occurred_at, logged_at, utc_offset: Int
        let approached, posted: Bool

        var entry: SharedIOI {
            SharedIOI(id: id, occurredAt: occurred_at, loggedAt: logged_at, utcOffset: utc_offset,
                      approached: approached, posted: posted)
        }
    }

    private static let columns = "id,owner,occurred_at,logged_at,utc_offset,approached,posted"

    public func upsert(_ entry: SharedIOI) async throws {
        let owner = try me()
        try await write(refusal: Self.refusesEntry) {
            try db.from("iois").upsert([
                "id": .string(entry.id.raw),
                "owner": .string(owner),
                "occurred_at": .integer(entry.occurredAt),
                "logged_at": .integer(entry.loggedAt),
                "utc_offset": .integer(entry.utcOffset),
                "approached": .bool(entry.approached),
                "posted": .bool(entry.posted),
            ] as [String: AnyJSON], onConflict: "id", returning: .minimal)
        }
    }

    public func delete(_ id: IOIID) async throws {
        _ = try me()
        try await write { db.from("iois").delete(returning: .minimal).eq("id", value: id.raw) }
    }

    /// The server returns at most 1000 rows at a time, so read until a short page.
    /// The query must have a total order.
    private func pages<T: Decodable & Sendable>(_ query: () -> PostgrestTransformBuilder) async throws -> [T] {
        let size = 1000
        var all: [T] = []
        while true {
            let start = all.count
            let found: [T] = try await value { query().range(from: start, to: start + size - 1) }
            all += found
            if found.count < size { return all }
        }
    }

    public func myEntries(fromDay: Int) async throws -> [SharedIOI] {
        let id = try me()
        let found: [Row] = try await pages {
            db.from("iois").select(Self.columns).eq("owner", value: id).gte("day", value: fromDay)
                .order("occurred_at", ascending: true).order("id", ascending: true)
        }
        return found.map(\.entry)
    }

    // MARK: Friends

    public func createInvite() async throws -> String {
        _ = try me()
        return try await value { try db.rpc("create_invite") }
    }

    public func redeemInvite(code: String) async throws {
        _ = try me()
        try await require { try db.rpc("redeem_invite", params: ["p_code": code]) }
    }

    public func requests() async throws -> [Profile] {
        _ = try me()
        let found: [Profile] = try await value { try db.rpc("requests") }
        return found.sorted(by: Profile.inNameOrder)
    }

    public func answerRequest(from user: UserID, accept: Bool) async throws {
        _ = try me()
        try await require {
            try db.rpc("answer_request", params: [
                "p_from": .string(user.raw), "p_accept": .bool(accept),
            ] as [String: AnyJSON])
        }
    }

    /// The server shows a profile only to its owner and current friends.
    public func friends() async throws -> [Profile] {
        let id = try me()
        let found: [Profile] = try await value { db.from("profiles").select("id,name").neq("id", value: id) }
        return found.sorted(by: Profile.inNameOrder)
    }

    public func removeFriend(_ user: UserID) async throws {
        let id = try me()
        try await write {
            db.from("friendships").delete(returning: .minimal)
                .eq("user_low", value: min(id, user.raw)).eq("user_high", value: max(id, user.raw))
        }
    }

    // MARK: Feed, stats, reactions

    public func feed(fromDay: Int) async throws -> [FeedItem] {
        let id = try me()
        // Read oldest first, so an entry posted between two pages cannot shift a row onto both.
        let found: [Row] = try await pages {
            db.from("iois").select(Self.columns).neq("owner", value: id).eq("posted", value: true)
                .gte("day", value: fromDay)
                .order("occurred_at", ascending: true).order("id", ascending: true)
        }
        return found.reversed().map { FeedItem(owner: $0.owner, entry: $0.entry) }
    }

    private struct StatsRow: Decodable {
        let user_id: UserID
        let name: String
        let iois, approaches: Int
    }

    public func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats] {
        let id = UserID(raw: try me())
        let found: [StatsRow] = try await value {
            try db.rpc("stats", params: ["from_day": fromDay, "to_day": toDay])
        }
        let all = found.map {
            FriendStats(user: Profile(id: $0.user_id, name: $0.name), iois: $0.iois, approaches: $0.approaches)
        }
        // Mine first, then friends by name.
        return all.filter { $0.user.id == id }
            + all.filter { $0.user.id != id }.sorted { Profile.inNameOrder($0.user, $1.user) }
    }

    public func react(owner: UserID, day: Int, with reaction: Reaction?) async throws {
        let id = try me()
        try await write {
            guard let reaction else {
                return db.from("reactions").delete(returning: .minimal)
                    .eq("owner", value: owner.raw).eq("day", value: day).eq("from_user", value: id)
            }
            return try db.from("reactions").upsert([
                "owner": .string(owner.raw), "day": .integer(day),
                "from_user": .string(id), "kind": .string(reaction.rawValue),
            ] as [String: AnyJSON], onConflict: "owner,day,from_user", returning: .minimal)
        }
    }

    private struct ReactionRow: Decodable {
        let owner, from_user: UserID
        let day: Int
        let kind: String
    }

    public func reactions(fromDay: Int) async throws -> [RecapReaction] {
        _ = try me()
        let found: [ReactionRow] = try await pages {
            db.from("reactions").select("owner,day,from_user,kind").gte("day", value: fromDay)
                .order("day", ascending: true).order("owner", ascending: true)
                .order("from_user", ascending: true)
        }
        // A newer version of the app may have more kinds.
        return found.compactMap { row in
            Reaction(rawValue: row.kind).map {
                RecapReaction(owner: row.owner, day: row.day, from: row.from_user, kind: $0)
            }
        }
    }

    // MARK: Weekly card

    private struct TickRow: Decodable {
        let user_low, user_high, from_user: UserID
        let week, card: Int
    }

    public func cardTicks(week: Int) async throws -> [CardTick] {
        let id = try me()
        let found: [TickRow] = try await pages {
            db.from("card_ticks").select("user_low,user_high,from_user,week,card").eq("week", value: week)
                .order("user_low", ascending: true).order("user_high", ascending: true)
                .order("from_user", ascending: true)
        }
        return found.map {
            CardTick(friend: $0.user_low.raw == id ? $0.user_high : $0.user_low, week: $0.week,
                     from: $0.from_user, card: $0.card)
        }
        .sorted { ($0.friend.raw, $0.from.raw) < ($1.friend.raw, $1.from.raw) }
    }

    public func tickCard(with friend: UserID, week: Int, card: Int?) async throws {
        let id = try me()
        let low = min(id, friend.raw), high = max(id, friend.raw)
        try await write {
            guard let card else {
                return db.from("card_ticks").delete(returning: .minimal)
                    .eq("user_low", value: low).eq("user_high", value: high)
                    .eq("week", value: week).eq("from_user", value: id)
            }
            // The server fills in who ticked; a client may not send it. A resend changes nothing.
            return try db.from("card_ticks").upsert([
                "user_low": .string(low), "user_high": .string(high),
                "week": .integer(week), "card": .integer(card),
            ] as [String: AnyJSON], onConflict: "user_low,user_high,week,from_user", returning: .minimal,
                                                    ignoreDuplicates: true)
        }
    }

    // MARK: Safety

    public func block(_ user: UserID) async throws {
        _ = try me()
        // The server fills in the blocker; a client may not send it.
        try await write {
            try db.from("blocks").upsert(["blocked": user.raw], onConflict: "blocker,blocked",
                                         returning: .minimal, ignoreDuplicates: true)
        }
    }

    public func unblock(_ user: UserID) async throws {
        let id = try me()
        try await write {
            db.from("blocks").delete(returning: .minimal)
                .eq("blocker", value: id).eq("blocked", value: user.raw)
        }
    }

    public func blocked() async throws -> [Profile] {
        _ = try me()
        let found: [Profile] = try await value { try db.rpc("blocked_profiles") }
        return found.sorted(by: Profile.inNameOrder)
    }

    public func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws {
        _ = try me()
        try await write {
            try db.from("reports").insert([
                "target": .string(user.raw),
                "ioi_id": entry.map { AnyJSON.string($0.raw) } ?? .null,
                "reason": .string(reason.rawValue),
            ] as [String: AnyJSON], returning: .minimal)
        }
    }
}
