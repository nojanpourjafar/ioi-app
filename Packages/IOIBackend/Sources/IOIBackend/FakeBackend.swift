import IOIWire

/// One signed-in device talking to a `FakeServer`.
public actor FakeBackend: Backend {
    public enum Mode: Sendable {
        case online
        /// Calls that need the server fail with `Unavailable`.
        case offline
        /// Calls that need the server fail with `BackendError.rejected`.
        case refusing
    }

    /// Any failure worth retrying.
    public struct Unavailable: Error, Equatable {
        public init() {}
    }

    private let server: FakeServer
    private var user: UserID?
    private var mode = Mode.online

    public init(server: FakeServer) {
        self.server = server
    }

    public func setMode(_ mode: Mode) {
        self.mode = mode
    }

    private func reach() throws {
        switch mode {
        case .online: return
        case .offline: throw Unavailable()
        case .refusing: throw BackendError.rejected
        }
    }

    private func me() throws -> UserID {
        guard let user else { throw BackendError.signedOut }
        try reach()
        return user
    }

    public func currentUser() -> UserID? { user }

    /// `creating` is ignored: the demo forgets its accounts on restart, so every email may sign in.
    public func sendCode(email: String, creating: Bool) async throws {
        try reach()
        try await server.sendCode(email)
    }

    public func verify(email: String, code: String) async throws -> UserID {
        try reach()
        let id = try await server.verify(email, code)
        user = id
        return id
    }

    /// Works offline: it only forgets the session on this device.
    public func signOut() { user = nil }

    /// The demo's server keeps no sessions to end.
    public func signOutOthers() throws { _ = try me() }

    /// The session stays until `signOut`, as with the real server.
    public func deleteAccount() async throws {
        try await server.deleteAccount(me())
    }

    public func myProfile() async throws -> Profile? {
        do {
            return try await server.myProfile(me())
        } catch BackendError.signedOut {
            // Deleted from another device: the session is dropped.
            user = nil
            throw BackendError.signedOut
        }
    }

    public func myAgeBand() async throws -> AgeBand? {
        try await server.myAgeBand(me())
    }

    public func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile {
        try await server.createProfile(me(), name: name, birthDate: birthDate, systemBand: systemBand)
    }

    public func reportAgeBand(_ band: AgeBand) async throws -> Bool {
        try await server.reportAgeBand(me(), band)
    }

    public func upsert(_ entry: SharedIOI) async throws {
        try await server.upsert(me(), entry)
    }

    public func delete(_ id: IOIID) async throws {
        try await server.delete(me(), id)
    }

    public func myEntries(fromDay: Int) async throws -> [SharedIOI] {
        try await server.myEntries(me(), fromDay: fromDay)
    }

    public func createInvite() async throws -> String {
        try await server.createInvite(me())
    }

    public func redeemInvite(code: String) async throws {
        try await server.redeemInvite(me(), code: code)
    }

    public func requests() async throws -> [Profile] {
        try await server.requests(me())
    }

    public func answerRequest(from user: UserID, accept: Bool) async throws {
        try await server.answerRequest(me(), from: user, accept: accept)
    }

    public func friends() async throws -> [Profile] {
        try await server.friends(me())
    }

    public func removeFriend(_ user: UserID) async throws {
        try await server.removeFriend(me(), user)
    }

    public func feed(fromDay: Int) async throws -> [FeedItem] {
        try await server.feed(me(), fromDay: fromDay)
    }

    public func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats] {
        try await server.stats(me(), fromDay: fromDay, toDay: toDay)
    }

    public func react(owner: UserID, day: Int, with reaction: Reaction?) async throws {
        try await server.react(me(), owner: owner, day: day, with: reaction)
    }

    public func reactions(fromDay: Int) async throws -> [RecapReaction] {
        try await server.reactions(me(), fromDay: fromDay)
    }

    public func cardTicks(week: Int) async throws -> [CardTick] {
        try await server.cardTicks(me(), week: week)
    }

    public func tickCard(with friend: UserID, week: Int, card: Int?) async throws {
        try await server.tickCard(me(), with: friend, week: week, card: card)
    }

    public func block(_ user: UserID) async throws {
        try await server.block(me(), user)
    }

    public func unblock(_ user: UserID) async throws {
        try await server.unblock(me(), user)
    }

    public func blocked() async throws -> [Profile] {
        try await server.blocked(me())
    }

    public func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws {
        try await server.report(me(), user, entry: entry, reason: reason)
    }
}
