import Foundation
import IOIWire
import XCTest
@testable import IOIApp

@MainActor
final class WidgetTests: XCTestCase {
    private func signedIn() async throws -> (AppDataTests.Phone, AppModel) {
        let phone = AppDataTests.Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        return (phone, model)
    }

    func testFollowsTodayUntilFourInTheMorning() async throws {
        let (phone, model) = try await signedIn()
        XCTAssertEqual(phone.device.widget?.marks, [])
        model.log()
        let entry = try XCTUnwrap(model.entries.first)
        XCTAssertEqual(phone.device.widget?.marks.map(\.approached), [false])
        model.answer(entry.id, approached: .yes)
        XCTAssertEqual(phone.device.widget?.marks.map(\.approached), [true])
        let day = try XCTUnwrap(phone.device.widget)
        // 2026-12-25 04:00 UTC.
        XCTAssertEqual(day.until, 1_798_113_600 + 16 * 3600)
        XCTAssertEqual(day.at(day.until - 1), day)
        XCTAssertEqual(day.at(day.until).marks, [])
        model.delete(entry.id)
        XCTAssertEqual(phone.device.widget?.marks, [])
    }

    func testEndsAtFourOnANightTheClockChanges() async throws {
        for (before, after) in [(0, 3600), (3600, 0)] {
            let (phone, model) = try await signedIn()
            phone.device.offset = before
            let midnight = phone.device.time - phone.device.time % 86400 + 86400
            phone.device.clockChange = (at: midnight + 3600, offset: after)
            model.log()
            XCTAssertEqual(phone.device.widget?.until, midnight + 4 * 3600 - after)
        }
    }

    func testAFullDayIsSaid() async throws {
        let (phone, model) = try await signedIn()
        for _ in 0..<10 {
            XCTAssertEqual(phone.device.widget?.full, false)
            phone.device.time += 30
            model.log()
        }
        XCTAssertEqual(phone.device.widget?.full, true)
    }

    func testSigningOutAndDeletingClearIt() async throws {
        let (phone, model) = try await signedIn()
        model.log()
        try await model.signOut()
        XCTAssertNil(phone.device.widget)
        try await phone.signIn(model)
        XCTAssertNotNil(phone.device.widget)
        try await model.deleteAccount()
        XCTAssertNil(phone.device.widget)
    }

    func testEveryWayOfSigningOutOrErasingClearsIt() async throws {
        typealias Way = @MainActor (AppDataTests.Phone, AppModel) async throws -> Void
        /// A deletion whose answer is lost, so the phone can't know the account is gone.
        let lost: Way = { phone, model in
            phone.backend.deletionAnswerLost = true
            try? await model.deleteAccount()
            phone.backend.deletionAnswerLost = false
        }
        let ways: [(String, Way)] = [
            ("sign out", { _, model in try await model.signOut() }),
            ("delete the account", { _, model in try await model.deleteAccount() }),
            ("the server ends the session", { phone, model in
                phone.backend.revoked = true
                await model.refresh()
            }),
            ("the session is gone on return", { phone, model in
                phone.backend.user = nil
                await model.refresh()
            }),
            ("the session is gone at launch", { phone, _ in
                phone.backend.user = nil
                _ = await phone.launch()
            }),
            ("a button press after the session is gone", { phone, model in
                phone.backend.user = nil
                _ = await IntentReply.log(into: model)
            }),
            ("a deletion whose answer is lost, then a relaunch", { phone, model in
                try await lost(phone, model)
                _ = await phone.launch()
            }),
            ("an erase cut short, finished at launch", { phone, _ in
                phone.disk.files["index"] = try phone.coder.encode(
                    PhoneIndex(last: UserID(raw: "alice"), signedIn: true, deleted: true))
                _ = await phone.launch()
            }),
            ("a new install ending a leftover session", { phone, _ in
                phone.disk.files = [:]
                _ = await phone.launch()
            }),
            ("under 14 with no profile", { phone, model in
                try await model.signOut()
                phone.backend.nextUser = UserID(raw: "kid")
                try await model.verify(email: "kid@example.com", code: "1")
                phone.device.widget = WidgetDay(until: .max, marks: [], full: false)
                XCTAssertFalse(model.checkBirthDate("2020-01-01"))
                await model.refresh()
            }),
        ]
        for (name, way) in ways {
            let (phone, model) = try await signedIn()
            model.log()
            await model.upload()
            XCTAssertEqual(phone.device.widget?.marks.count, 1, name)
            try await way(phone, model)
            XCTAssertNil(phone.device.widget, name)
        }
    }

    /// The button is the first thing to run after the app was closed.
    func testAButtonWithNobodySignedInClearsWhatIsLeft() async throws {
        let phone = AppDataTests.Phone()
        phone.device.widget = WidgetDay(until: .max, marks: [], full: false)
        let model = AppModel(backend: phone.backend, disk: phone.disk, coder: phone.coder, device: phone.device)
        let reply = await IntentReply.log(into: model)
        XCTAssertEqual(reply, .notSignedIn)
        XCTAssertNil(phone.device.widget)
    }

    func testTheWatchIsToldWhenThisPhoneIsUnderFourteen() async throws {
        let (phone, model) = try await signedIn()
        XCTAssertFalse(model.isUnderFourteen)
        var sends = phone.device.watch.count
        await model.systemAnswered(.under14)
        XCTAssertTrue(model.isUnderFourteen)
        XCTAssertGreaterThan(phone.device.watch.count, sends)
        await model.systemAnswered(.adult)
        XCTAssertFalse(model.isUnderFourteen)
        try await model.signOut()
        sends = phone.device.watch.count
        XCTAssertFalse(model.checkBirthDate("2020-01-01"))
        XCTAssertTrue(model.isUnderFourteen)
        XCTAssertGreaterThan(phone.device.watch.count, sends)
    }

    /// The widget, the control and Siri all go through this.
    func testAButtonUnderFourteenLogsNothing() async throws {
        let (phone, model) = try await signedIn()
        await model.systemAnswered(.under14)
        let reply = await IntentReply.log(into: model)
        XCTAssertEqual(reply, .notSignedIn)
        XCTAssertNil(phone.device.widget)
        await model.systemAnswered(.adult)
        XCTAssertEqual(model.entries.count, 0)
    }

    func testTheSharedFile() {
        let file = URL.temporaryDirectory.appending(path: "widget-\(UUID().uuidString).json")
        let day = WidgetDay(until: 100, marks: [DayMark(occurredAt: 50, utcOffset: 0, approached: true, late: false)],
                            full: false)
        XCTAssertTrue(WidgetDay.save(day, to: file))
        XCTAssertFalse(WidgetDay.save(day, to: file))
        XCTAssertEqual(WidgetDay.read(from: file), day)
        XCTAssertTrue(WidgetDay.save(nil, to: file))
        XCTAssertNil(WidgetDay.read(from: file))
    }
}
