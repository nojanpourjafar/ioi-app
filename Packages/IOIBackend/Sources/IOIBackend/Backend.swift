import IOIWire

/// The age group reported by the system, when the user shares it.
public enum AgeBand: String, Codable, Sendable { case under14, teen, adult }

public struct FeedItem: Equatable, Sendable {
    public let owner: UserID
    public let entry: SharedIOI
    public init(owner: UserID, entry: SharedIOI) {
        self.owner = owner
        self.entry = entry
    }
}

/// One person's reaction to one day's recap.
public struct RecapReaction: Equatable, Sendable {
    public let owner: UserID
    public let day: Int
    public let from: UserID
    public let kind: Reaction
    public init(owner: UserID, day: Int, from: UserID, kind: Reaction) {
        self.owner = owner
        self.day = day
        self.from = from
        self.kind = kind
    }
}

/// One person's tick of the card they share with a friend, for one week.
public struct CardTick: Equatable, Codable, Sendable {
    /// The other person in the pair, seen from the signed-in user.
    public let friend: UserID
    /// The day number of the Monday.
    public let week: Int
    public let from: UserID
    public let card: Int
    public init(friend: UserID, week: Int, from: UserID, card: Int) {
        self.friend = friend
        self.week = week
        self.from = from
        self.card = card
    }
}

extension Profile {
    /// The one order for lists of people. The database's collation differs from Swift's,
    /// and its functions promise no order at all.
    package static func inNameOrder(_ a: Profile, _ b: Profile) -> Bool {
        (a.name.lowercased(), a.id.raw) < (b.name.lowercased(), b.id.raw)
    }
}

public enum BackendError: Error, Equatable, Sendable {
    /// The server refused this for good. Retrying cannot help; any other error can be retried.
    case rejected
    case signedOut
    /// An entry timed after the server's clock. It is accepted once that time has come.
    case notYet
    /// We closed this account: it cannot sign in.
    case accountClosed
}

/// Everything the app can ask of the server. Days are `dayNumber` values.
public protocol Backend: Sendable {
    func currentUser() async -> UserID?
    /// `creating: false` signs in an existing account only. An unknown email is not an error,
    /// so the answer does not reveal who has an account.
    func sendCode(email: String, creating: Bool) async throws
    func verify(email: String, code: String) async throws -> UserID
    func signOut() async throws
    /// Ends this account's other sessions. One already open elsewhere can last up to an hour.
    func signOutOthers() async throws
    func deleteAccount() async throws

    /// Throws `signedOut` for an account that was deleted elsewhere, so nil always means "not set up yet".
    func myProfile() async throws -> Profile?
    /// The signed-in user's own age group, by the birth date the server holds. nil without a profile.
    func myAgeBand() async throws -> AgeBand?
    /// `birthDate` is `yyyy-MM-dd`, so no time zone can move it.
    func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile
    /// The system's range, asked again later. False when it disagrees with the account's birth date:
    /// until a later answer agrees, the account is connected with nobody.
    func reportAgeBand(_ band: AgeBand) async throws -> Bool

    func upsert(_ entry: SharedIOI) async throws
    func delete(_ id: IOIID) async throws
    func myEntries(fromDay: Int) async throws -> [SharedIOI]

    func createInvite() async throws -> String
    func redeemInvite(code: String) async throws
    func requests() async throws -> [Profile]
    func answerRequest(from user: UserID, accept: Bool) async throws
    func friends() async throws -> [Profile]
    func removeFriend(_ user: UserID) async throws

    func feed(fromDay: Int) async throws -> [FeedItem]
    /// Includes the signed-in user and friends with no entries.
    func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats]
    /// `nil` removes the reaction.
    func react(owner: UserID, day: Int, with reaction: Reaction?) async throws
    func reactions(fromDay: Int) async throws -> [RecapReaction]

    /// Mine, and a friend's only for a pair and week I have ticked too.
    func cardTicks(week: Int) async throws -> [CardTick]
    /// `nil` takes my tick back. Only the current week can be ticked.
    func tickCard(with friend: UserID, week: Int, card: Int?) async throws

    func block(_ user: UserID) async throws
    func unblock(_ user: UserID) async throws
    func blocked() async throws -> [Profile]
    /// Without an entry, the report is about the person and hides everything of theirs.
    func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws
}
