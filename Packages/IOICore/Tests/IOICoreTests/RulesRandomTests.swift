import XCTest
import IOIWire
import IOICore

// Seeded SplitMix64: the same cases on every run and platform.
private struct Random {
    var state: UInt64
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return range.lowerBound + Int((z ^ (z >> 31)) % UInt64(range.count))
    }
    /// -12h to +14h in quarter hours, so half and quarter zones are included.
    mutating func offset() -> Int { int(-48...56) * 900 }
    /// Around December 2026.
    mutating func time() -> Int { 1_798_070_400 + int(-3_000_000...3_000_000) }
}

private func entry(_ id: Int, at: Int, offset: Int, deleted: Bool = false) -> Entry {
    Entry(id: IOIID(raw: "\(id)"), occurredAt: at, loggedAt: at, utcOffset: offset, source: .phone, deleted: deleted)
}

private func referenceDay(_ at: Int, _ offset: Int) -> Int {
    Int((Double(at + offset - 4 * 3600) / 86400).rounded(.down))
}

final class RulesRandomTests: XCTestCase {
    func testDayNumberAndRollover() {
        var random = Random(state: 1)
        for _ in 0..<5000 {
            let at = random.time(), offset = random.offset()
            let day = dayNumber(at: at, utcOffset: offset)
            XCTAssertEqual(day, referenceDay(at, offset))
            // The SQL column `day` truncates; same result for any time after 1970-01-02.
            XCTAssertEqual(day, (at + offset - 14400) / 86400)
            let start = day * 86400 + 4 * 3600 - offset // 04:00 local
            XCTAssertEqual(dayNumber(at: start, utcOffset: offset), day)
            XCTAssertEqual(dayNumber(at: start - 1, utcOffset: offset), day - 1)
            XCTAssertEqual(dayNumber(at: start + 86399, utcOffset: offset), day)
        }
    }

    func testWeekStartAndPoints() {
        var random = Random(state: 2)
        for _ in 0..<5000 {
            let day = random.int(-30000...30000)
            let start = weekStart(ofDay: day)
            XCTAssertTrue(start <= day && day < start + 7, "day \(day)")
            XCTAssertEqual((start - 4) % 7, 0) // day 4 was a Monday
            XCTAssertEqual(weekStart(ofDay: start), start)
            XCTAssertEqual(weekStart(ofDay: start - 1), start - 7)
            let iois = random.int(0...1000), approaches = random.int(0...iois)
            XCTAssertEqual(points(iois: iois, approaches: approaches), iois + approaches * 3)
        }
    }

    // Offsets are stored per entry, so a clock change (or a flight) never moves older entries.
    func testThirtySecondsAndDailyCapWithChangingOffsets() {
        var random = Random(state: 3)
        var seen = (ok: 0, tooSoon: 0, dayFull: 0)
        for _ in 0..<3000 {
            let base = random.time(), before = random.offset()
            let after = before + [-3600, -1800, 0, 1800, 3600][random.int(0...4)]
            let change = base + random.int(0...40000)
            let existing = (0..<random.int(0...25)).map { id -> Entry in
                let at = base + random.int(0...2000) * 20
                return entry(id, at: at, offset: at < change ? before : after, deleted: random.int(0...5) == 0)
            }
            let near = existing.isEmpty || random.int(0...1) == 0
            let at = near ? base + random.int(0...40000) : existing[0].occurredAt + random.int(-31...31)
            let offset = at < change ? before : after
            let live = existing.filter { !$0.deleted }
            let day = referenceDay(at, offset)
            let expected: LogCheck
            if live.contains(where: { $0.occurredAt > at - 30 && $0.occurredAt < at + 30 }) {
                expected = .tooSoon
                seen.tooSoon += 1
            } else if live.filter({ referenceDay($0.occurredAt, $0.utcOffset) == day }).count >= 10 {
                expected = .dayFull
                seen.dayFull += 1
            } else {
                expected = .ok
                seen.ok += 1
            }
            XCTAssertEqual(canLog(at: at, utcOffset: offset, existing: existing), expected)
            if let known = existing.last {
                XCTAssertEqual(canLog(at: at, utcOffset: offset, existing: existing, id: known.id), .ok)
            }
        }
        XCTAssertTrue(seen.ok > 100 && seen.tooSoon > 100 && seen.dayFull > 100, "\(seen)")
    }

    func testMergeIgnoresOrderAndDuplicatesAndDeletionWins() {
        var random = Random(state: 4)
        for _ in 0..<1000 {
            let originals = (0..<random.int(1...6)).map { entry($0, at: random.time(), offset: random.offset()) }
            let gone = originals.map { _ in random.int(0...2) == 0 }
            // Every entry, its tombstone if deleted, and some repeats.
            var deliveries = originals
            for (index, original) in originals.enumerated() where gone[index] {
                var tombstone = original
                tombstone.deleted = true
                deliveries.append(tombstone)
            }
            for _ in 0..<random.int(0...8) { deliveries.append(deliveries[random.int(0...deliveries.count - 1)]) }
            for index in stride(from: deliveries.count - 1, to: 0, by: -1) {
                deliveries.swapAt(index, random.int(0...index))
            }
            var expected = originals
            for index in expected.indices { expected[index].deleted = gone[index] }
            let merged = deliveries.reduce([], merge).sorted { $0.id.raw < $1.id.raw }
            XCTAssertEqual(merged, expected)
        }
    }

    func testBraveWeeksAgainstWeekByWeekModel() {
        var random = Random(state: 5)
        for _ in 0..<5000 {
            let today = random.int(20000...21000)
            // Up to next week: an entry logged further east can be ahead of the viewer.
            let days = (0..<random.int(0...12)).map { _ in today + random.int(-120...1) }
            // Model: walk back a week at a time until two finished weeks in a row are empty.
            func week(_ day: Int) -> Int { referenceDay((day + 3) * 86400 + 4 * 3600, 0) / 7 }
            let current = week(today), weeks = Set(days.map(week))
            var expected = 0, empty = 0, w = current + 1
            while empty < 2 && w > current - 30 {
                if weeks.contains(w) {
                    expected += 1
                    empty = 0
                } else if w < current {
                    empty += 1
                }
                w -= 1
            }
            XCTAssertEqual(braveWeeks(approachDays: days, today: today), expected, "\(today) \(days)")
        }
    }
}
