import IOIBackend
import IOICore
import IOIWire

enum AccountStatus: Equatable {
    case loading, signedOut, needsProfile
    case ready(Profile)
}

enum AccountError: Error, Equatable { case underAge }

enum LogResult: Equatable {
    case logged(Entry)
    /// Within 30 s of another entry.
    case tooSoon
    case dayFull
    /// In the future, or more than 48 h back.
    case outOfRange
    /// Signed out, or storage can't be read right now.
    case unavailable
}

enum UnpostResult: Equatable {
    /// The server has it: friends no longer get the day.
    case done
    /// Saved on this phone, still to be sent.
    case waiting
    case unsaved
}

enum ContactResult: Equatable { case saved, invalid, unavailable }

struct SyncStatus: Equatable {
    /// Entries the server doesn't have the latest of.
    var waiting: Set<IOIID>
    var pending: Int { waiting.count }
    /// Entries the server refused for good; they stay on this phone.
    var refused: [IOIID]
    var isSyncing, offline, saveFailed: Bool
    var lastSynced: Int?
}

struct FriendRecap: Equatable {
    let owner: Profile
    let day: Int
    let entries: [SharedIOI]
    let reactions: [Reaction]
    /// My own reaction to this recap.
    let mine: Reaction?
}

struct WeekCard: Equatable {
    /// The day number of the Monday.
    let week: Int
    /// The index in `weekCards`.
    let number: Int
    let mine: Bool
    /// Mine and theirs. Theirs alone is never known.
    let both: Bool
}

struct ReceivedReaction: Equatable {
    let from: Profile
    let kind: Reaction
}

/// Kept in `index`, shared by all accounts on the phone.
struct PhoneIndex: Codable {
    var last: UserID?
    var signedIn = false
    var underAge = false
    /// Someone under 14 signed in by email and the server still has that sign-in.
    var underAgeAccount: Bool?
    /// The system's latest age range was under 14. Unlike `underAge`, a later answer lifts it.
    var ageHeld: Bool?
    /// The system's latest age range was not an adult's.
    var systemMinor: Bool?
    /// The account whose birth date the system's age range disagrees with.
    var ageDisputed: UserID?
    /// When an account was last deleted; older watch entries are dropped.
    var wipedAt: Int?
    /// Watch entries that are saved or refused for good, newest last.
    var confirmed: [String]?
    /// Each change from one account to another, oldest first.
    var switches: [Switch]?
    /// The Keychain session must be ended before anything uses it.
    var endSession: Bool?
    /// The account whose deletion was last asked for.
    var deleting: UserID?
    /// This phone's copy of the account still has to be erased.
    var deleted: Bool?
    /// Erased here without the server ever confirming the account is gone.
    // shortcut: one at a time, the latest wins; make it a set if shared phones ever need more.
    var unconfirmed: UserID?
    /// An invite link that was opened and not yet dealt with, so it lasts through sign-up.
    var invite: Invite?

    struct Invite: Codable {
        /// Empty when the link held no usable code.
        let code: String
        let at: Int
    }

    struct Switch: Codable {
        let at: Int
        let from: UserID
    }
}

/// One account's `state` file, with `social` in a file beside it.
struct AccountState: Codable {
    struct Item: Codable {
        let owner: UserID
        let entry: SharedIOI
    }
    struct Reacted: Codable {
        let owner: UserID
        let day: Int
        let from: UserID
        let kind: Reaction
    }
    /// What was last fetched, for showing offline.
    struct Social: Codable {
        var friends: [Profile] = []
        var week: [FriendStats] = []
        var allTime: [FriendStats] = []
        var feed: [Item] = []
        var reactions: [Reacted] = []
        /// Optional, so a file saved before cards still reads.
        var ticks: [CardTick]?
        var weekStart = 0
        var updatedAt: Int?

        mutating func hide(_ user: UserID) {
            week.removeAll { $0.user.id == user }
            allTime.removeAll { $0.user.id == user }
            feed.removeAll { $0.owner == user }
            reactions.removeAll { $0.from == user || $0.owner == user }
            ticks?.removeAll { $0.friend == user }
        }
    }

    var entries: [Entry] = []
    /// Ids whose current version the server doesn't have yet.
    var dirty: Set<IOIID> = []
    var refused: Set<IOIID> = []
    var needsRestore = false
    var profile: Profile?
    /// The server has said, at least once, that this account is an adult's.
    var adult: Bool?
    var social = Social()
    /// The last code a request was sent with: it is used up, so a second try would look refused.
    var sentInvite: String?
    /// They asked for the evening note.
    var evening: Bool?
    /// Friends reported from this phone: no card is offered with them.
    var reported: [UserID]?

    /// Not `social`: it is saved on its own.
    enum CodingKeys: String, CodingKey { case entries, dirty, refused, needsRestore, profile, adult, sentInvite, evening, reported }
}
