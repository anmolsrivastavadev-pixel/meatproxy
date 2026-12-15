import XCTest
@testable import Meat

final class DesktopTests: XCTestCase {
    func testQuickCommands() {
        XCTAssertEqual(QuickCommand.parse(" Open Safari and search Google for red fox "), .search("Safari", "red fox"))
        XCTAssertEqual(QuickCommand.parse("apri Calcolatrice."), .open("Calcolatrice"))
        XCTAssertEqual(QuickCommand.parse("click on Save As"), .locate("Save As", click: true))
        XCTAssertEqual(QuickCommand.parse("Highlight Save"), .locate("Save", click: false))
        XCTAssertEqual(QuickCommand.parse("Scroll down"), .scroll(-560))
        XCTAssertEqual(QuickCommand.parse("scorri su"), .scroll(560))
        XCTAssertNil(QuickCommand.parse("find the font size"))
    }

    func testSearchEncoding() throws {
        let query = "C++ & #swift?"
        let url = try XCTUnwrap(QuickCommand.searchURL(query))
        XCTAssertFalse(url.absoluteString.contains("+"))
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.host, "www.google.com")
        XCTAssertEqual(components?.queryItems, [URLQueryItem(name: "q", value: query)])
    }

    func testFrameConversion() throws {
        let frame = Snapshot(jpeg: Data(), width: 1000, height: 500, app: "Test",
                             bounds: CGRect(x: 0, y: 0, width: 1600, height: 800))
        XCTAssertEqual(try frame.point(500, 250), CGPoint(x: 800, y: 400))
        XCTAssertThrowsError(try frame.point(-1, 0))
        XCTAssertThrowsError(try frame.point(0, 500))
        XCTAssertThrowsError(try frame.point(nil, 0))
        XCTAssertThrowsError(try frame.point(Int.max, 0))
    }

    func testActionDecoding() throws {
        let data = Data(#"{"op":"drag","x":1,"y":2,"toX":3,"toY":4}"#.utf8)
        let step = try JSONDecoder().decode(DesktopStep.self, from: data)
        XCTAssertEqual(step.toX, 3)
        XCTAssertNil(step.text)
        XCTAssertThrowsError(try JSONDecoder().decode(DesktopStep.self, from: Data("{}".utf8)))
    }
}
