import XCTest
@testable import Meat

final class TypingTests: XCTestCase {
    func testCharacterBoundariesAndPacketWidths() throws {
        let cases: [(String, [Int])] = [
            ("", []), ("abc", [3]), (String(repeating: "x", count: 41), [20, 20, 1]),
            (String(repeating: "x", count: 19) + "😀a", [19, 3]),
            (String(repeating: "e\u{301}", count: 11), [20, 2]),
            ("🇬🇧🇮🇹", [8]), (String(repeating: "a", count: 4000), Array(repeating: 20, count: 200))
        ]
        for (text, expected) in cases {
            let packets = try MacDesktop.typingPackets(text)
            XCTAssertEqual(packets.count, expected.count)
            XCTAssertTrue(packets.map(\.count) == expected)
            XCTAssertEqual(packets.flatMap { $0 }, Array(text.utf16))
        }
    }

    func testOversizedCharacterFailsBeforeDispatch() {
        let invalid = "a" + String(repeating: "\u{301}", count: 20)
        XCTAssertThrowsError(try MacDesktop.typingPackets("hello " + invalid))
    }
}
