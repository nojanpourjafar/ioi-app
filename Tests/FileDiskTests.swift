import Foundation
import XCTest
@testable import IOIApp

final class FileDiskTests: XCTestCase {
    func testReadWriteMoveAndBackupExclusion() throws {
        let disk = FileDisk(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        XCTAssertNil(try disk.read("local/state"))
        try disk.write("local/contacts", [1], .contacts)
        try disk.write("local/contacts", [2], .contacts)
        XCTAssertEqual(try disk.read("local/contacts"), [2])
        try disk.move("local", to: "accounts/a")
        XCTAssertEqual(disk.list("accounts/a"), ["contacts"])
        let values = try disk.root.appending(path: "accounts/a/contacts").resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
        try disk.write("accounts/a/selfies/x.jpg", [1], .sealed)
        let selfie = try disk.root.appending(path: "accounts/a/selfies/x.jpg").resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(selfie.isExcludedFromBackup, true)
        try disk.write("accounts/a/social", [1], .friends)
        let social = try disk.root.appending(path: "accounts/a/social").resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(social.isExcludedFromBackup, true)
        disk.remove("accounts")
        XCTAssertEqual(disk.list("accounts"), [])
    }
}
