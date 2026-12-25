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
        var disk = WatchState()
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
        check(log.state == WatchState() && fake.queued.isEmpty, "failed write changes and sends nothing")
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

        disk = WatchState()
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

        disk = WatchState()
        log = make()
        guard case .saved(let gone) = add(&log, "g", t) else { return check(false, "log saves") }
        log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: day), saved: [gone.id.raw])
        check(log.count(day: day) == 0, "deleted on the phone is not counted")

        disk = WatchState()
        log = make()
        log.receive(PhoneStatus(count: 9, lastLoggedAt: t - 100, day: day))
        _ = add(&log, "j", t)
        check(add(&log, "k", t + 60) == .dayFull, "11th of the day refused")

        heart()
        print("\(total) checks, \(failures) failures")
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

        var replay = HeartRules(startedAt: 1000)
        let asked = HeartRules.testSeries(until: 1000).filter {
            replay.ingest(bpm: $0.bpm, at: $0.at, motion: .stationary, now: 1000)
        }
        check(asked.count == 1 && replay.confirm(now: 1000) == asked.first?.at, "UI test series prompts once")
    }
}
#endif
