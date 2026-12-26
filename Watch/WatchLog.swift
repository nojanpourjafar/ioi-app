// What the watch keeps and decides. Only the pure packages are imported, so it can be run without a device.
import IOICore
import IOIWire

/// The phone's view of one day. `lastLoggedAt` is the time of its latest live entry, 0 if none.
struct PhoneStatus: Codable, Equatable, Sendable {
    var count, lastLoggedAt, day: Int
    /// When each of that day's live entries occurred. Nil from a phone that doesn't send it.
    var times: [Int]? = nil
    /// The phone has nothing to finish for someone under 14. Nil from a phone that doesn't send it.
    var under14: Bool? = nil
    /// Someone is signed in on the iPhone. Nil from a phone that doesn't send it.
    var signedIn: Bool? = nil
}

struct WatchState: Codable, Equatable, Sendable {
    /// Entries and undo tombstones the phone has not confirmed.
    var pending: [Entry] = []
    /// What was logged on this watch in the last two days.
    var recent: [Entry] = []
    var phone: PhoneStatus?
}

@MainActor
protocol Transport: AnyObject {
    var isReady: Bool { get }
    var isReachable: Bool { get }
    /// Queued transfers that have not finished yet.
    var queued: [Entry] { get }
    func queue(_ entry: Entry)
    func sendNow(_ entry: Entry)
}

/// Why nothing can be logged on this watch.
enum Refusal: Equatable {
    case notSynced, signedOut, underAge
}

enum LogResult: Equatable {
    case saved(Entry), alreadyLogged, dayFull, notSaved, refused(Refusal)
}

@MainActor
struct WatchLog {
    nonisolated static let undoWindow = 10

    private(set) var state: WatchState
    private let save: (WatchState) throws -> Void
    private let transport: any Transport

    init(state: WatchState, transport: any Transport, save: @escaping (WatchState) throws -> Void) {
        self.state = state
        self.transport = transport
        self.save = save
    }

    /// A tap this soon after a screen appears is the end of a double tap, not someone asking to undo or close it.
    static func isSecondTap(after shown: Duration) -> Bool {
        shown < .milliseconds(400)
    }

    /// Only for someone the iPhone has spoken of. A phone that doesn't say who is signed in is taken at its word.
    var refusal: Refusal? {
        guard let phone = state.phone else { return .notSynced }
        if phone.under14 == true { return .underAge }
        return phone.signedIn == false ? .signedOut : nil
    }

    /// What the phone said while the app was closed is read only once the link is up, so a refusal before then
    /// may be out of date.
    var mustWaitForPhone: Bool { refusal != nil && !transport.isReady }

    func count(day: Int) -> Int {
        let today = entries(day: day)
        guard let phone = state.phone, phone.day == day else { return today.filter { !$0.deleted }.count }
        if let times = phone.times {
            var all = Set(times)
            for entry in today where isPending(entry) {
                if entry.deleted { all.remove(entry.occurredAt) } else { all.insert(entry.occurredAt) }
            }
            return all.count
        }
        // Add what the phone hasn't counted yet, take away undos it hasn't heard of.
        // A confirmed entry the phone doesn't count was deleted or refused there.
        let unseen = today.filter { !$0.deleted && $0.occurredAt > phone.lastLoggedAt && isPending($0) }.count
        let undoing = today.filter { $0.deleted && $0.occurredAt <= phone.lastLoggedAt && isPending($0) }.count
        return max(0, phone.count + unseen - undoing)
    }

    /// The day's entries for the day line, or nil when this watch can't know all of them.
    func dayLine(day: Int) -> [Entry]? {
        var marks = entries(day: day).filter { !$0.deleted }
        if let phone = state.phone, phone.day == day {
            // A confirmed entry is drawn only if the phone still has it.
            marks = marks.filter {
                isPending($0) || phone.times?.contains($0.occurredAt) ?? ($0.occurredAt == phone.lastLoggedAt)
            }
            // Without the times, at most one entry of the phone's can be placed for certain.
            if phone.times == nil && phone.count > 0
                && !(phone.count == 1 && marks.contains { $0.occurredAt == phone.lastLoggedAt }) { return nil }
        }
        return marks.count == count(day: day) ? marks : nil
    }

    /// The phone has answered and doesn't list it: refused or deleted there, or signed out.
    func isUncounted(_ entry: Entry) -> Bool {
        guard !isPending(entry), let phone = state.phone, let times = phone.times,
              phone.day == dayNumber(at: entry.occurredAt, utcOffset: entry.utcOffset) else { return false }
        return !times.contains(entry.occurredAt)
    }

    private func entries(day: Int) -> [Entry] {
        state.recent.filter { dayNumber(at: $0.occurredAt, utcOffset: $0.utcOffset) == day }
    }

    private func isPending(_ entry: Entry) -> Bool {
        state.pending.contains { $0.id == entry.id }
    }

    /// Saved before this returns `.saved`, so a confirmation is never shown for an entry that could be lost.
    mutating func log(id: String, at: Int, now: Int, utcOffset: Int, source: Source) -> LogResult {
        if let refusal { return .refused(refusal) }
        if isTooSoon(at: at, utcOffset: utcOffset) { return .alreadyLogged }
        if count(day: dayNumber(at: at, utcOffset: utcOffset)) >= dailyLimit { return .dayFull }
        let entry = Entry(id: IOIID(raw: id), occurredAt: at, loggedAt: now, utcOffset: utcOffset, source: source)
        var next = state
        next.recent.removeAll { now - $0.occurredAt > editWindow }
        next.recent.append(entry)
        next.pending.append(entry)
        guard commit(next) else { return .notSaved }
        return .saved(entry)
    }

    /// False if nothing was changed.
    mutating func undo(_ id: IOIID, now: Int, window: Int = Self.undoWindow) -> Bool {
        var next = state
        guard let index = next.recent.firstIndex(where: { $0.id == id && !$0.deleted }),
              now - next.recent[index].loggedAt <= window else { return false }
        next.recent[index].deleted = true
        // Sent even if the original looks unsent: it may already be on its way.
        next.pending.removeAll { $0.id == id }
        next.pending.append(next.recent[index])
        return commit(next)
    }

    /// Sends whatever is unconfirmed. Safe to repeat: the phone merges by id.
    /// Never called in answer to the phone, so an entry it can't save doesn't bounce back and forth.
    func flush() {
        guard transport.isReady else { return }
        let queued = transport.queued
        for entry in state.pending {
            if !queued.contains(where: { $0.id == entry.id && $0.deleted == entry.deleted }) {
                transport.queue(entry)
            }
            if transport.isReachable { transport.sendNow(entry) }
        }
    }

    /// From the phone. Only `saved` clears the outbox, because delivery doesn't mean the phone could store it.
    /// A saved key is the entry's id, with "!" added for an undo, so a confirmed original leaves its tombstone.
    mutating func receive(_ status: PhoneStatus? = nil, saved: [String] = []) {
        if var status {
            status.signedIn = status.signedIn ?? state.phone?.signedIn
            state.phone = status
        }
        state.pending.removeAll { saved.contains($0.deleted ? "\($0.id.raw)!" : $0.id.raw) }
        // If this write fails the entry is only sent again after a relaunch.
        try? save(state)
    }

    private func isTooSoon(at: Int, utcOffset: Int) -> Bool {
        if canLog(at: at, utcOffset: utcOffset, existing: state.recent) == .tooSoon { return true }
        guard let last = state.phone?.lastLoggedAt, abs(at - last) < 30 else { return false }
        // Unless the phone's latest is one that was just undone here.
        return !state.recent.contains { $0.deleted && $0.occurredAt == last }
    }

    private mutating func commit(_ next: WatchState) -> Bool {
        do { try save(next) } catch { return false }
        state = next
        flush()
        return true
    }
}
