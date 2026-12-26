import IOICore
import IOIPrivate
import IOIWire
import XCTest
@testable import IOIApp

@MainActor
final class SelfieRemovalTests: XCTestCase {
    func testRemovingASelfieKeepsTheEntry() async throws {
        let phone = AppDataTests.Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        guard case .logged(let logged) = model.log() else { return XCTFail("not logged") }
        let id = logged.id
        XCTAssertTrue(model.answer(id, approached: .yes))
        XCTAssertTrue(model.setSelfie(id, jpeg: [1]))
        // Long after the answers and selfie can be changed.
        phone.device.time += editWindow * 30

        // A removal that can't be saved leaves the selfie where it was, now and after a relaunch.
        phone.disk.full = true
        XCTAssertFalse(model.deleteSelfie(id))
        phone.disk.full = false
        let path = try XCTUnwrap(model.selfiePath(model.entries[0]))
        XCTAssertNotNil(phone.disk.files[path])
        await model.upload()
        model = await phone.launch()
        XCTAssertEqual(model.selfiePath(model.entries[0]), path)
        XCTAssertNotNil(phone.disk.files[path])

        XCTAssertTrue(model.deleteSelfie(id))
        XCTAssertNil(phone.disk.files[path])
        model = await phone.launch()
        XCTAssertNil(model.selfiePath(model.entries[0]))
        XCTAssertEqual(model.entries.first?.id, id)
        XCTAssertEqual(model.entries.first?.approached, .yes)
    }
}
