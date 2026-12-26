import Foundation
import XCTest
import IOIWire
import IOICore

final class WireJSONTests: XCTestCase {
    /// Guards against local-only fields ever reaching the uploadable form.
    func testUploadedKeysAndBareStringID() throws {
        let entry = Entry(id: IOIID(raw: "abc"), occurredAt: 1, loggedAt: 2, utcOffset: 3, source: .heartRate,
                          approached: .yes, gotContact: .yes, selfieFile: "s.jpg", selfieAt: 4)
        let data = try JSONEncoder().encode(entry.shared)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object.keys.sorted(),
                       ["approached", "id", "loggedAt", "occurredAt", "posted", "utcOffset"])
        XCTAssertEqual(object["id"] as? String, "abc")
        XCTAssertEqual(try JSONDecoder().decode(SharedIOI.self, from: data), entry.shared)
    }

    /// Files saved while stats still carried the logged days.
    func testOldStatsStillRead() throws {
        let old = Data(#"{"user":{"id":"a","name":"Ana"},"iois":2,"approaches":1,"days":[1],"approachDays":[1]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(FriendStats.self, from: old),
                       FriendStats(user: Profile(id: UserID(raw: "a"), name: "Ana"), iois: 2, approaches: 1))
    }

    func testEntrySurvivesReload() throws {
        let entry = Entry(id: IOIID(raw: "abc"), occurredAt: 1, loggedAt: 2, utcOffset: 3, source: .watch,
                          approached: .yes)
        let data = try JSONEncoder().encode([entry])
        XCTAssertEqual(try JSONDecoder().decode([Entry].self, from: data), [entry])
    }
}
