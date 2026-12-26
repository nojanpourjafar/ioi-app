import IOIBackend
import XCTest
@testable import IOIApp

@MainActor
final class IntentTests: XCTestCase {
    /// As when the intent starts the process: no screen has called `start()`.
    private func cold(_ phone: AppDataTests.Phone) -> AppModel {
        AppModel(backend: phone.backend, disk: phone.disk, coder: phone.coder, device: phone.device,
                 newInstallSignsOut: true)
    }

    private func signedInPhone() async throws -> AppDataTests.Phone {
        let phone = AppDataTests.Phone()
        try await phone.signIn(await phone.launch())
        return phone
    }

    func testLogsFromAColdStartAndIsSaved() async throws {
        let phone = try await signedInPhone()
        let reply = await IntentReply.log(into: cold(phone))
        XCTAssertEqual(reply, .logged)
        XCTAssertEqual(phone.device.watch.last?.count, 1)
        let again = await phone.launch()
        XCTAssertEqual(again.entries.count, 1)
    }

    func testSameLimitsAsTheButton() async throws {
        let phone = try await signedInPhone()
        let model = cold(phone)
        var replies: [IntentReply] = []
        replies.append(await IntentReply.log(into: model))
        phone.device.time += 29
        replies.append(await IntentReply.log(into: model))
        for _ in 0..<10 {
            phone.device.time += 30
            replies.append(await IntentReply.log(into: model))
        }
        XCTAssertEqual(replies, [.logged, .tooSoon] + Array(repeating: .logged, count: 9) + [.dayFull])
        XCTAssertEqual(model.entries.count, 10)
    }

    func testNobodySignedInLogsNothing() async throws {
        let phone = AppDataTests.Phone()
        let never = cold(phone)
        var reply = await IntentReply.log(into: never)
        XCTAssertEqual(reply, .notSignedIn)
        XCTAssertTrue(never.entries.isEmpty)

        let model = await phone.launch()
        try await phone.signIn(model)
        try await model.signOut()
        reply = await IntentReply.log(into: cold(phone))
        XCTAssertEqual(reply, .notSignedIn)
        try await phone.signIn(model)
        XCTAssertTrue(model.entries.isEmpty)
    }

    func testUnreadableFilesLogNothing() async throws {
        let phone = try await signedInPhone()
        let saved = phone.disk.files
        phone.disk.locked = Set(saved.keys)
        let reply = await IntentReply.log(into: cold(phone))
        // As before the first unlock: signed in, but nothing can be read yet.
        XCTAssertEqual(reply, .notSaved)
        XCTAssertEqual(phone.disk.files, saved)
    }

    func testAnUnsavedEntryIsNeverCalledAlreadyLogged() async throws {
        let phone = try await signedInPhone()
        let model = cold(phone)
        await model.resume()
        phone.disk.full = true
        _ = model.log()
        let reply = await IntentReply.log(into: model)
        XCTAssertEqual(reply, .notSaved)
    }

    func testFailedSaveIsNeverCalledLogged() async throws {
        let phone = try await signedInPhone()
        let model = cold(phone)
        phone.disk.full = true
        var reply = await IntentReply.log(into: model)
        XCTAssertEqual(reply, .notSaved)
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(phone.device.watch.last?.count, 0)
        // Trying again is not "too soon".
        phone.disk.full = false
        reply = await IntentReply.log(into: model)
        XCTAssertEqual(reply, .logged)
        let again = await phone.launch()
        XCTAssertEqual(again.entries.count, 1)
    }

    /// The system's way in, against the one model of this process: the demo backend, as in CI.
    func testPerformLogsIntoTheAppsModel() async throws {
        try XCTSkipIf(liveServer != nil, "would sign up on a real server")
        let model = await AppProcess.model()
        await model.start()
        if case .ready = model.account { try await model.signOut() }
        let email = "intent-test@example.com"
        try await model.sendCode(email: email, creating: true)
        try await model.verify(email: email, code: FakeServer.code)
        try await model.createProfile(name: "Intent", birthDate: "2000-01-01", systemBand: nil)
        // A run that was stopped half way may have left entries.
        for entry in model.entries { model.delete(entry.id) }

        _ = try await LogIOIIntent().perform()
        let logged = model.entries.count
        // Erases what this wrote, so the next run starts empty.
        try await model.deleteAccount()
        XCTAssertEqual(logged, 1)
    }
}
