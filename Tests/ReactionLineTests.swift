import IOIWire
import XCTest
@testable import IOIApp

final class ReactionLineTests: XCTestCase {
    func testRightToLeftNamesStayWithTheirEmoji() {
        let received = [("a", "أحمد", Reaction.clap), ("b", "علي", .fire)].map {
            ReceivedReaction(from: Profile(id: UserID(raw: $0.0), name: $0.1), kind: $0.2)
        }
        XCTAssertEqual(reactionLine(received), "\u{2068}أحمد\u{2069} 👏 · \u{2068}علي\u{2069} 🔥")
    }
}
