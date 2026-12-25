import Foundation
import Testing
import WalkBy

@Test func startsOffWithNothingSaved() throws {
    let engine = try Engine(saved: nil)
    #expect(!engine.isOn)
    #expect(engine.matches.isEmpty)
}
