import XCTest

/// A UI test can't tap a watch face (`-fromFace` hands the model the address itself), so this reads the two
/// lines that carry a real tap to it. The sources are on the Mac that runs the simulator.
final class WatchFaceWiringTests: XCTestCase {
    func testTheFaceButtonsAddressReachesTheModel() throws {
        let widget = try code("WatchWidget/LogWidget.swift")
        let link = try XCTUnwrap(widget.firstMatch(of: #/\.widgetURL\(URL\(string: "([^"]+)"\)\)/#),
                                 "the button has no address")
        // `WatchModel.open` logs for this host only; `testWatchFaceTapLogs` covers the rest of the way.
        XCTAssertEqual(URL(string: String(link.1))?.host(), "log")
        XCTAssertTrue(try code("Watch/IOIWatchApp.swift").contains(".onOpenURL { model.open($0) }"),
                      "the app ignores the address")
    }

    /// Without comment lines, so a line that is commented out doesn't count.
    private func code(_ path: String) throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: path), encoding: .utf8)
            .split(separator: "\n")
            .filter { !$0.drop(while: \.isWhitespace).hasPrefix("//") }
            .joined(separator: "\n")
    }
}
