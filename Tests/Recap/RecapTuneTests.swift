import XCTest
@testable import IOIApp

final class RecapTuneTests: XCTestCase {
    func testOneNoteAsAMarkLandsAndAChordForAnApproach() throws {
        let script = try RecapDays.script(RecapDays.three)
        let notes = script.notes()
        // An IOI, two approaches of three notes, and the closing three.
        XCTAssertEqual(notes.count, 1 + 3 + 3 + 3)
        XCTAssertEqual(notes[0].at, script.beats[0].land, accuracy: 1e-9)
        XCTAssertEqual(notes.filter { abs($0.at - script.beats[1].land) < 1e-9 }.count, 3)
        XCTAssertEqual(notes.last?.at ?? 0, script.pull + 0.3, accuracy: 1e-9)
        // With Reduce Motion a mark is there as its beat starts.
        XCTAssertEqual(script.notes(reduceMotion: true)[0].at, script.beats[0].start, accuracy: 1e-9)
    }

    func testPitchFollowsTheTimeOfDayAndADayAlwaysSoundsTheSame() throws {
        let morning = try RecapDays.script([("08:00", false, false)])
        let evening = try RecapDays.script([("21:00", false, false)])
        XCTAssertLessThan(morning.notes()[0].hz, evening.notes()[0].hz)
        let again = try RecapDays.script([("08:00", false, false)])
        XCTAssertEqual(morning.soundtrack(), again.soundtrack())
    }

    func testSamplesFillTheFilmWithoutClippingOrClicks() throws {
        for day in [RecapDays.oneQuiet, RecapDays.one, RecapDays.ten] {
            let script = try RecapDays.script(day)
            let samples = script.soundtrack()
            XCTAssertEqual(Double(samples.count) / Double(RecapScript.sampleRate), script.total, accuracy: 1.0 / 30)
            let peak = samples.map { abs(Int($0)) }.max() ?? 0
            XCTAssertGreaterThan(peak, 6_000)
            XCTAssertLessThan(peak, 20_000)
            // No step between neighbours bigger than a smooth wave at this pitch can make.
            XCTAssertLessThan(zip(samples, samples.dropFirst()).map { abs(Int($1) - Int($0)) }.max() ?? 0, 3_000)
            XCTAssertEqual(samples.first, 0)
            XCTAssertEqual(samples.last, 0)
        }
    }

    func testWavHeader() {
        let bytes = RecapScript.wav([0, 1, -1])
        XCTAssertEqual(bytes.count, 50)
        XCTAssertEqual(Array(bytes.prefix(4)), Array("RIFF".utf8))
        XCTAssertEqual(Array(bytes.suffix(4)), [1, 0, 255, 255])
    }

    func testAQuietNightIsOneStillCardWithOneChord() {
        let entry = RecapEntry(id: "a", occurredAt: 20810 * 86400 + 43_200, utcOffset: 0,
                               approached: false, late: false)
        let script = RecapScript(quiet: 20811, date: "Thu 24 Dec", name: "sam.k",
                                 mine: [RecapDated(day: 20810, entry: entry), RecapDated(day: 20800, entry: entry),
                                        // Today's, logged since: not one of the seven days before.
                                        RecapDated(day: 20811, entry: entry)])
        XCTAssertEqual(script.summary, "Recap: a quiet one.")
        XCTAssertEqual(script.quiet?.before.count, 1)
        XCTAssertEqual(script.notes().count, 3)
        let frame = script.frame(at: script.total)
        XCTAssertNil(frame.flood)
        XCTAssertEqual(frame.items.compactMap { if case .text(let text) = $0 { text.string } else { nil } },
                       ["Thu 24 Dec", "A quiet one.", "The seven days before"])
    }

    func testABusyWeekStaysCountableOnAQuietNight() {
        for count in [3, 20] {
            let mine = (0..<count).map { index in
                RecapDated(day: 20810, entry: RecapEntry(id: "\(index)", occurredAt: 20810 * 86400 + 43_200 + index,
                                                         utcOffset: 0, approached: false, late: false))
            }
            let script = RecapScript(quiet: 20811, date: "Thu 24 Dec", name: "sam.k", mine: mine)
            let x = script.frame(at: script.total).items.compactMap {
                if case .mark(let mark) = $0 { mark.x } else { nil }
            }
            XCTAssertEqual(x.count, count)
            XCTAssertTrue(zip(x, x.dropFirst()).allSatisfy { $1 - $0 > 15 })
            XCTAssertTrue(x.allSatisfy { $0 > 31.9 && $0 < 361.1 })
        }
    }

    func testAWeekIsSilent() throws {
        let entry = RecapEntry(id: "a", occurredAt: 20808 * 86400 + 43_200, utcOffset: 0,
                               approached: true, late: false)
        let script = try XCTUnwrap(RecapScript(week: 20808, date: "21 – 27 Dec", name: "sam.k",
                                               mine: [RecapDated(day: 20808, entry: entry)]))
        XCTAssertTrue(script.soundtrack().isEmpty)
    }
}
