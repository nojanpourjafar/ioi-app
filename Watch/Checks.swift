// Scenario checks for the pure files. Never part of an app build.
//   swiftc -D WATCH_CHECKS -D HEART_CATCH <IOIWire, IOICore, SpikeDetector as modules> \
//     Watch/WatchLog.swift Watch/HeartRules.swift Watch/Checks.swift
#if WATCH_CHECKS
import IOICore
import IOIWire

@MainActor
private final class Fake: Transport {
    var isReady = true
    var isReachable = false
    var queued: [Entry] = []
    var sent: [Entry] = []
    func queue(_ entry: Entry) { queued.append(entry) }
    func sendNow(_ entry: Entry) { sent.append(entry) }
}

private struct Full: Error {}

/// A watch the phone has spoken to, on a day no check uses.
private let synced = WatchState(phone: PhoneStatus(count: 0, lastLoggedAt: 0, day: 0))

@main
@MainActor
struct Checks {
    static var failures = 0
    static var total = 0

    static func check(_ ok: Bool, _ name: String) {
        total += 1
        if !ok { failures += 1 }
        print(ok ? "PASS" : "FAIL", name)
    }

    static func main() {
        let t = 1_798_146_840
        let day = dayNumber(at: t, utcOffset: 0)
        let fake = Fake()
        var disk = synced
        var full = false
        func make() -> WatchLog {
            WatchLog(state: disk, transport: fake) { state in
                if full { throw Full() }
                disk = state
            }
        }
        func add(_ log: inout WatchLog, _ id: String, _ at: Int) -> LogResult {
            log.log(id: id, at: at, now: at, utcOffset: 0, source: .watch)
        }

        var log = make()
        full = true
        check(add(&log, "a", t) == .notSaved, "failed write is reported")
        check(log.state == synced && fake.queued.isEmpty, "failed write changes and sends nothing")
        full = false

        guard case .saved(let a) = add(&log, "a", t) else { return check(false, "log saves") }
        check(disk.pending == [a], "saved before returning")
        check(a.occurredAt == t && fake.queued == [a] && fake.sent.isEmpty, "offline: queued with original time only")
        check(add(&log, "b", t + 29) == .alreadyLogged, "second tap within 30 s")
        check(log.count(day: day) == 1, "count 1")

        log = make()
        check(log.state.pending == [a], "outbox survives relaunch")
        log.flush()
        check(fake.queued == [a], "outstanding transfer is not queued twice")
        fake.isReachable = true
        log.flush()
        check(fake.sent == [a] && log.state.pending == [a], "immediate message does not clear the outbox")
        fake.queued = []
        log.flush()
        check(fake.queued == [a], "lost transfer is queued again")

        check(!log.undo(a.id, now: t + 11), "no undo after 10 s")
        full = true
        check(!log.undo(a.id, now: t + 5) && log.state.pending == [a], "failed undo keeps the entry")
        full = false
        var slow = WatchLog(state: log.state, transport: Fake()) { _ in }
        check(slow.undo(a.id, now: t + 30, window: 30), "a longer window for VoiceOver")
        check(log.undo(a.id, now: t + 10), "undo at 10 s")
        let tombstone = log.state.pending.first
        check(tombstone?.deleted == true && tombstone?.occurredAt == t && fake.queued.last == tombstone, "tombstone queued")
        log.receive(saved: [a.id.raw])
        check(log.state.pending.count == 1, "confirmed original leaves the tombstone")
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day))
        check(log.state.pending.count == 1, "no confirmation keeps the entry")
        log.receive(saved: ["\(a.id.raw)!"])
        check(log.state.pending.isEmpty && disk.pending.isEmpty, "confirmed tombstone removed")
        check(log.count(day: day) == 0, "count 0 after undo")
        guard case .saved = add(&log, "c", t + 20) else { return check(false, "log again straight after undo") }
        check(true, "log again straight after undo")

        disk = synced
        log = make()
        log.receive(PhoneStatus(count: 3, lastLoggedAt: t - 100, day: day))
        check(log.count(day: day) == 3, "phone count shown")
        check(add(&log, "p", t - 80) == .alreadyLogged, "30 s rule covers a phone log")
        _ = add(&log, "d", t)
        check(log.count(day: day) == 4, "unseen watch entry added")
        log.receive(PhoneStatus(count: 4, lastLoggedAt: t, day: day))
        check(log.count(day: day) == 4, "not counted twice once the phone has it")
        _ = log.undo(IOIID(raw: "d"), now: t + 1)
        check(log.count(day: day) == 3, "undo the phone hasn't heard of is subtracted")
        check(add(&log, "e", t + 2) != .alreadyLogged, "undone latest phone entry doesn't block")
        check(log.count(day: day + 1) == 0, "yesterday's phone status ignored")

        disk = synced
        log = make()
        guard case .saved(let gone) = add(&log, "g", t) else { return check(false, "log saves") }
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day), saved: [gone.id.raw])
        check(log.count(day: day) == 0, "deleted on the phone is not counted")

        disk = synced
        log = make()
        log.receive(PhoneStatus(count: 9, lastLoggedAt: t - 100, day: day))
        _ = add(&log, "j", t)
        check(add(&log, "k", t + 60) == .dayFull, "11th of the day refused")

        disk = synced
        log = make()
        guard case .saved(let h) = add(&log, "h", t) else { return check(false, "log saves") }
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day, times: []))
        check(!log.isUncounted(h), "not called uncounted before the phone confirms it")
        log.receive(PhoneStatus(count: 1, lastLoggedAt: t, day: day, times: [t]), saved: ["h"])
        check(!log.isUncounted(h), "counted by the phone")
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day, times: []))
        check(log.isUncounted(h), "confirmed but not listed: refused there, or signed out")
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day + 1, times: []))
        check(!log.isUncounted(h), "another day's list says nothing")

        refusals()
        dayLine()
        heart()
        print("\(total) checks, \(failures) failures")
    }

    static func refusals() {
        let t = 1_798_146_840
        let day = dayNumber(at: t, utcOffset: 0)
        let fake = Fake()
        var log = WatchLog(state: WatchState(), transport: fake) { _ in }
        func add(_ id: String, _ at: Int) -> LogResult {
            log.log(id: id, at: at, now: at, utcOffset: 0, source: .watch)
        }
        func phone(signedIn: Bool?, under14: Bool? = nil) {
            log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day, under14: under14, signedIn: signedIn))
        }
        check(add("a", t) == .refused(.notSynced) && log.state.pending.isEmpty, "nothing before the phone is heard")
        phone(signedIn: nil)
        guard case .saved(let a) = add("a", t) else { return check(false, "a phone that doesn't say") }
        check(true, "a phone that doesn't say")
        phone(signedIn: false)
        check(add("b", t + 60) == .refused(.signedOut) && log.state.pending == [a], "signed out: waiting entry kept")
        fake.queued = []
        log.flush()
        check(fake.queued == [a], "and still sent")
        phone(signedIn: nil)
        check(add("b", t + 60) == .refused(.signedOut), "not saying keeps the last answer")
        phone(signedIn: false, under14: true)
        check(add("b", t + 60) == .refused(.underAge), "age is said before signing in")
        phone(signedIn: true)
        check(log.refusal == nil, "signed in again")
        fake.isReady = false
        check(!log.mustWaitForPhone, "nothing to wait for when logging is allowed")
        phone(signedIn: false)
        check(log.mustWaitForPhone, "a refusal waits until the link has been read")
        fake.isReady = true
        check(!log.mustWaitForPhone, "and stands once it has")
    }

    static func dayLine() {
        let t = 1_798_146_840
        let day = dayNumber(at: t, utcOffset: 0)
        var log = WatchLog(state: synced, transport: Fake()) { _ in }
        func add(_ id: String, _ at: Int) {
            _ = log.log(id: id, at: at, now: at, utcOffset: 0, source: .watch)
        }
        func phone(_ times: [Int], day: Int, saved: [String] = []) {
            log.receive(PhoneStatus(count: times.count, lastLoggedAt: times.max() ?? 0, day: day, times: times),
                        saved: saved)
        }
        func line() -> [String]? { log.dayLine(day: day)?.map(\.id.raw) }

        add("a", t)
        check(line() == ["a"], "day line before any phone status")
        phone([], day: day - 1)
        check(line() == ["a"], "yesterday's status arriving late changes nothing")
        phone([t], day: day, saved: ["a"])
        check(line() == ["a"], "confirmed entry the phone has")
        // Deleted on the phone, then another logged there.
        phone([t + 100], day: day)
        check(line() == nil && log.count(day: day) == 1, "phone-only entry: no line")
        add("b", t + 200)
        check(line() == nil && log.count(day: day) == 2, "still no line with a watch entry after it")
        phone([t + 200], day: day, saved: ["b"])
        check(line() == ["b"], "the deleted mark is gone")
        add("c", t + 300)
        check(line() == ["b", "c"] && log.count(day: day) == 2, "unsent entry drawn")
        phone([t + 200, t + 300], day: day)
        check(line() == ["b", "c"] && log.count(day: day) == 2, "counted by the phone, not yet confirmed")
        _ = log.undo(IOIID(raw: "c"), now: t + 301)
        check(line() == ["b"] && log.count(day: day) == 1, "undo the phone hasn't heard of")
        check(log.dayLine(day: day + 1) == [] && log.count(day: day + 1) == 0, "empty after the day rolls over")
        // Deleted there and one backdated: same count, same latest.
        phone([t + 50, t + 200], day: day, saved: ["c!"])
        add("d", t + 400)
        phone([t + 10, t + 50, t + 400], day: day, saved: ["d"])
        check(line() == nil, "delete plus backdate: no line")

        // A phone that sends no times.
        log = WatchLog(state: synced, transport: Fake()) { _ in }
        add("e", t)
        log.receive(PhoneStatus(count: 1, lastLoggedAt: t, day: day), saved: ["e"])
        check(line() == ["e"], "without times: the only entry is certain")
        add("f", t + 100)
        check(line() == ["e", "f"], "without times: plus unsent ones")
        log.receive(PhoneStatus(count: 2, lastLoggedAt: t + 100, day: day), saved: ["f"])
        check(line() == nil, "without times: two confirmed are not certain")

        check(WatchLog.isSecondTap(after: .milliseconds(200)), "double tap neither undoes nor closes")
        check(!WatchLog.isSecondTap(after: .milliseconds(400)), "a later tap is")
    }

    static func heart() {
        var rules = HeartRules(startedAt: 0)
        var prompts: [Double] = []
        for second in stride(from: 0.0, through: 400, by: 5) {
            let bpm: Double = second < 300 ? 65 : 95
            if rules.ingest(bpm: bpm, at: second, motion: .stationary, now: second) { prompts.append(second) }
        }
        check(prompts.count == 1 && rules.promptAt == prompts.first, "one prompt on a rise at rest")
        guard let at = prompts.first else { return }
        var copy = rules
        check(copy.confirm(now: at + 119) == at && copy.promptAt == nil, "confirm gives the spike time once")
        copy = rules
        check(copy.confirm(now: at + 120) == nil, "expired after 2 min")
        copy = rules
        copy.dismiss()
        check(copy.confirm(now: at + 1) == nil, "dismissed leaves nothing")
        check(!rules.isOver(now: 5399) && rules.isOver(now: 5400), "ends at 90 min")

        var quiet = HeartRules(startedAt: 0)
        quiet.expire(now: 59)
        check(!quiet.silent, "a new session is not silent yet")
        quiet.expire(now: 60)
        check(quiet.silent, "a minute without a reading is said")
        _ = quiet.ingest(bpm: 70, at: 61, motion: .stationary, now: 61)
        quiet.expire(now: 62)
        check(!quiet.silent, "a reading ends the silence")

        var replay = HeartRules(startedAt: 1000)
        let asked = HeartRules.testSeries(until: 1000).filter {
            replay.ingest(bpm: $0.bpm, at: $0.at, motion: .stationary, now: 1000)
        }
        check(asked.count == 1 && replay.confirm(now: 1000) == asked.first?.at, "UI test series prompts once")
    }
}
#endif
