import XCTest
import IOIWire
import IOICore
import IOIPrivate

// Reference times: Thursday 2026-12-24 is day 20811 and starts at 1_798_070_400 UTC.
// Its week starts on Monday, day 20808.
private let midnight = 1_798_070_400
private let noon = midnight + 12 * 3600

private func entry(_ id: String = "a", at: Int = noon, logged: Int? = nil, offset: Int = 0,
                   approached: Answer = .unanswered, gotContact: Answer = .unanswered,
                   selfie: String? = nil, deleted: Bool = false) -> Entry {
    Entry(id: IOIID(raw: id), occurredAt: at, loggedAt: logged ?? at, utcOffset: offset, source: .watch,
          approached: approached, gotContact: gotContact, selfieFile: selfie, deleted: deleted)
}

/// The phone's handling of a watch delivery: a refused entry is kept as a tombstone.
private func receive(_ local: [Entry], _ incoming: Entry) -> [Entry] {
    var entry = incoming
    if canLog(at: entry.occurredAt, utcOffset: entry.utcOffset, existing: local, id: entry.id) != .ok {
        entry.deleted = true
    }
    return merge(local, entry)
}

final class RulesTests: XCTestCase {
    func testDayRollsOverAtFourLocal() {
        XCTAssertEqual(dayNumber(at: midnight + 14_399, utcOffset: 0), 20810)
        XCTAssertEqual(dayNumber(at: midnight + 14_400, utcOffset: 0), 20811)
        // UTC-5: 04:00 local is 09:00 UTC.
        XCTAssertEqual(dayNumber(at: midnight + 32_399, utcOffset: -18_000), 20810)
        XCTAssertEqual(dayNumber(at: midnight + 32_400, utcOffset: -18_000), 20811)
        // UTC+5:30: 04:00 local is 22:30 UTC the evening before.
        XCTAssertEqual(dayNumber(at: midnight - 5_401, utcOffset: 19_800), 20810)
        XCTAssertEqual(dayNumber(at: midnight - 5_400, utcOffset: 19_800), 20811)
        // UTC-3:30: 04:00 local is 07:30 UTC.
        XCTAssertEqual(dayNumber(at: midnight + 26_999, utcOffset: -12_600), 20810)
        XCTAssertEqual(dayNumber(at: midnight + 27_000, utcOffset: -12_600), 20811)
    }

    func testDaysBeforeTheEpoch() {
        XCTAssertEqual(dayNumber(at: 14_400, utcOffset: 0), 0)
        XCTAssertEqual(dayNumber(at: 0, utcOffset: 0), -1)
        XCTAssertEqual(dayNumber(at: -72_000, utcOffset: 0), -1)
        XCTAssertEqual(dayNumber(at: -72_001, utcOffset: 0), -2)
    }

    func testBackdatingAcrossDaylightSaving() {
        // US Eastern moves from UTC-5 to UTC-4 on Sunday 2026-03-08. An entry at
        // 03:30 on the 7th (08:30 UTC), added after the change, belongs to the 6th
        // (day 20518). Today's offset would wrongly put it on the 7th.
        let at = 1_772_872_200
        XCTAssertEqual(dayNumber(at: at, utcOffset: -18_000), 20518)
        XCTAssertEqual(dayNumber(at: at, utcOffset: -14_400), 20519)
        // Ten entries from noon EST on the 6th fill that day.
        let friday = (0..<10).map { entry("\($0)", at: 1_772_816_400 + $0 * 60, offset: -18_000) }
        XCTAssertEqual(canLog(at: at, utcOffset: -18_000, existing: friday), .dayFull)
    }

    func testAWeeksCardFollowsFromThePairAndTheWeek() {
        let a = UserID(raw: "00000000-0000-4000-8000-000000000001")
        let b = UserID(raw: "00000000-0000-4000-8000-000000000002")
        // Fixed, so a phone, a new version and a reinstall all agree. Day 20808 is Monday 2026-12-21.
        XCTAssertEqual(weekCard(a, b, week: 20808), 5)
        XCTAssertEqual(weekCard(b, a, week: 20808), 5)
        XCTAssertEqual(Set((0..<weekCards.count).map { weekCard(a, b, week: 20808 + 7 * $0) }),
                       Set(0..<weekCards.count), "every card before any repeats")
    }

    func testWeeksStartOnMonday() {
        XCTAssertEqual(weekStart(ofDay: 20808), 20808)
        XCTAssertEqual(weekStart(ofDay: 20811), 20808)
        XCTAssertEqual(weekStart(ofDay: 20814), 20808) // Sunday
        XCTAssertEqual(weekStart(ofDay: 20815), 20815) // Monday
        XCTAssertEqual(weekStart(ofDay: 4), 4)
        XCTAssertEqual(weekStart(ofDay: 3), -3)
        XCTAssertEqual(weekStart(ofDay: -3), -3)
        XCTAssertEqual(weekStart(ofDay: -4), -10)
    }

    func testScoringFromDemoScript() {
        XCTAssertEqual(points(iois: 0, approaches: 0), 0)
        XCTAssertEqual(points(iois: 1, approaches: 1), 4)
        XCTAssertEqual(points(iois: 5, approaches: 2), 11)
    }

    func testLateIsMoreThanTenMinutes() {
        XCTAssertFalse(isLate(entry(logged: noon + 600)))
        XCTAssertTrue(isLate(entry(logged: noon + 601)))
    }

    func testBraveWeeks() {
        func weeks(_ days: [Int]) -> Int { braveWeeks(approachDays: days, today: 20811) }
        XCTAssertEqual(weeks([]), 0)
        XCTAssertEqual(weeks([20809, 20811, 20811]), 1)
        XCTAssertEqual(weeks([20801]), 1)
        XCTAssertEqual(weeks([20794]), 1)                  // one empty week pauses
        XCTAssertEqual(weeks([20793]), 0)                  // two empty weeks reset
        XCTAssertEqual(weeks([20787, 20811, 20801]), 3)    // single gap inside a run
        XCTAssertEqual(weeks([20780, 20801, 20808]), 2)    // double gap ends the run
        XCTAssertEqual(weeks([20807, 20808]), 2)           // Sunday then Monday
        // Logged while travelling east: already next week for the entry.
        XCTAssertEqual(braveWeeks(approachDays: [20815], today: 20814), 1)
    }

    func testEveryAnswerPath() {
        func step(_ approached: Answer, _ got: Answer = .unanswered, contact: Bool = false,
                  selfie: String? = nil) -> Step? {
            nextStep(entry(approached: approached, gotContact: got, selfie: selfie),
                     hasContact: contact, now: noon)
        }
        XCTAssertEqual(step(.unanswered), .approached)     // new, or skipped
        XCTAssertEqual(step(.unanswered, selfie: "s"), .approached)
        XCTAssertEqual(step(.no), nil)            // the recap only shows one on an approach
        XCTAssertEqual(step(.no, selfie: "s"), nil)
        XCTAssertEqual(step(.yes), .gotContact)            // new, or skipped
        XCTAssertEqual(step(.yes, .no), nil)        // a skipped selfie leaves nothing to finish
        XCTAssertEqual(step(.yes, .yes), .contact)         // text skipped
        XCTAssertEqual(step(.yes, .yes, contact: true), nil)
        XCTAssertEqual(step(.yes, .yes, contact: true, selfie: "s"), nil)
    }

    func testLockAfterFortyEightHours() {
        XCTAssertEqual(nextStep(entry(), hasContact: false, now: noon + 172_800), .approached)
        XCTAssertEqual(nextStep(entry(), hasContact: false, now: noon + 172_801), nil)
        XCTAssertEqual(nextStep(entry(deleted: true), hasContact: false, now: noon), nil)
    }

    func testThirtySecondTapLimit() {
        let existing = [entry()]
        XCTAssertEqual(canLog(at: noon + 29, utcOffset: 0, existing: existing), .tooSoon)
        XCTAssertEqual(canLog(at: noon - 29, utcOffset: 0, existing: existing), .tooSoon)
        XCTAssertEqual(canLog(at: noon + 30, utcOffset: 0, existing: existing), .ok)
        // Undone, then tapped again.
        XCTAssertEqual(canLog(at: noon + 5, utcOffset: 0, existing: [entry(deleted: true)]), .ok)
    }

    func testTenPerDay() {
        let nine = (0..<9).map { entry("\($0)", at: noon + $0 * 60) }
        let ten = nine + [entry("9", at: noon + 540)]
        XCTAssertEqual(canLog(at: noon + 3600, utcOffset: 0, existing: nine), .ok)
        XCTAssertEqual(canLog(at: noon + 3600, utcOffset: 0, existing: ten), .dayFull)
        XCTAssertEqual(canLog(at: noon + 3600, utcOffset: 0, existing: nine + [entry("9", deleted: true)]), .ok)
        // 03:59 the next night is still the same day; 04:00 is not.
        XCTAssertEqual(canLog(at: midnight + 100_799, utcOffset: 0, existing: ten), .dayFull)
        XCTAssertEqual(canLog(at: midnight + 100_800, utcOffset: 0, existing: ten), .ok)
    }

    func testTravelKeepsEachEntryOnItsOwnDay() {
        // 20:00 UTC on the 23rd is 05:00 on the 24th at UTC+9.
        let tokyo = (0..<10).map { entry("\($0)", at: midnight - 14_400 + $0 * 60, offset: 32_400) }
        // Then at UTC-5: noon UTC is still the 24th, 08:00 UTC is still the 23rd.
        XCTAssertEqual(canLog(at: noon, utcOffset: -18_000, existing: tokyo), .dayFull)
        XCTAssertEqual(canLog(at: midnight + 28_800, utcOffset: -18_000, existing: tokyo), .ok)
    }

    func testResendOfKnownIDIsNotRefused() {
        let ten = (0..<10).map { entry("\($0)", at: noon + $0 * 60) }
        XCTAssertEqual(canLog(at: noon, utcOffset: 0, existing: ten, id: IOIID(raw: "0")), .ok)
        XCTAssertEqual(canLog(at: noon + 3600, utcOffset: 0, existing: ten, id: IOIID(raw: "new")), .dayFull)
        XCTAssertEqual(receive(ten, ten[0]), ten)
    }

    func testLateAndOutOfOrderArrivalsAreJudgedByTheirOwnTime() {
        // Today is full; yesterday's entry arriving now is still accepted.
        let ten = (0..<10).map { entry("\($0)", at: noon + $0 * 60) }
        let yesterday = entry("y", at: noon - 86_400)
        XCTAssertEqual(receive(ten, yesterday), ten + [yesterday])
        // Taps at 0, 20 and 40 seconds: the middle one is refused in either order.
        let taps = [entry("0"), entry("20", at: noon + 20), entry("40", at: noon + 40)]
        for order in [taps, taps.reversed()] {
            let kept = order.reduce([], receive).filter { !$0.deleted }
            XCTAssertEqual(kept.map(\.occurredAt).sorted(), [noon, noon + 40])
        }
    }

    func testDuplicateDeliveryKeepsOneEntryAndOriginalTime() {
        let first = merge([], entry())
        XCTAssertEqual(merge(first, entry()), [entry()])
        XCTAssertEqual(merge(first, entry(at: noon + 999)), [entry()])
    }

    func testOutOfOrderDeliveryKeepsBoth() {
        let later = entry("b", at: noon + 60)
        XCTAssertEqual(merge(merge([], later), entry()), [later, entry()])
    }

    func testResendNeverOverwritesAnswers() {
        let answered = entry(approached: .yes, gotContact: .yes, selfie: "s")
        XCTAssertEqual(merge([answered], entry()), [answered])
    }

    func testDeletionWinsInEitherOrder() {
        let gone = entry(deleted: true)
        XCTAssertEqual(merge([entry(approached: .yes)], gone), [entry(approached: .yes, deleted: true)])
        XCTAssertEqual(merge(merge([], gone), entry()), [gone])
    }

    func testSharedFormDropsDeletedAndOnlyYesCountsAsApproach() {
        XCTAssertEqual(entry(approached: .yes).shared?.approached, true)
        XCTAssertEqual(entry(approached: .no).shared?.approached, false)
        XCTAssertEqual(entry().shared?.approached, false)
        XCTAssertEqual(entry(deleted: true).shared, nil)
    }

    func testReactionStorageValues() {
        XCTAssertEqual(Reaction.allCases.map(\.rawValue), ["clap", "fire", "respect", "strong"])
    }

    func testContactBookRoundTrip() {
        var book = ContactBook()
        let awkward = "a\tb\nc\r\nd\\e\\n é 👋 \u{301}"
        book.set(Contact(kind: .instagram, value: awkward), for: IOIID(raw: "a"))
        book.set(Contact(kind: .number, value: "+15550100"), for: IOIID(raw: "b"))
        book.set(Contact(kind: .number, value: ""), for: IOIID(raw: "c"))
        let loaded = ContactBook(fileContents: book.fileContents)
        XCTAssertEqual(loaded?.get(IOIID(raw: "a")), Contact(kind: .instagram, value: awkward))
        XCTAssertEqual(loaded?.get(IOIID(raw: "b")), Contact(kind: .number, value: "+15550100"))
        XCTAssertEqual(loaded?.get(IOIID(raw: "c")), Contact(kind: .number, value: ""))
        XCTAssertEqual(loaded?.fileContents, book.fileContents)

        book.set(nil, for: IOIID(raw: "a"))
        XCTAssertEqual(ContactBook(fileContents: book.fileContents)?.get(IOIID(raw: "a")), nil)
        XCTAssertEqual(ContactBook(fileContents: ContactBook().fileContents)?.fileContents, "contacts 1\n")
    }

    func testContactBooksShareNothing() {
        var first = ContactBook()
        first.set(Contact(kind: .number, value: "1"), for: IOIID(raw: "a"))
        XCTAssertEqual(ContactBook().get(IOIID(raw: "a")), nil)
        var copy = first
        copy.set(nil, for: IOIID(raw: "a"))
        XCTAssertEqual(first.get(IOIID(raw: "a")), Contact(kind: .number, value: "1"))
    }

    func testContactBookRejectsDamagedInput() {
        for bad in ["", "contacts 1", "contacts 2\n", "junk\n",
                    "contacts 1\na\tnumber\t1",              // cut off
                    "contacts 1\na\tnumber\n",               // missing field
                    "contacts 1\na\tnumber\t1\t2\n",         // extra field
                    "contacts 1\na\tfax\t1\n",               // unknown kind
                    "contacts 1\na\tnumber\t1\\\n",          // dangling escape
                    "contacts 1\na\tnumber\t\\x\n",          // unknown escape
                    "contacts 1\na\tnumber\t1\na\tnumber\t2\n", // same id twice
                    "contacts 1\n\n"] {
            XCTAssertTrue(ContactBook(fileContents: bad) == nil, bad)
        }
    }
}
