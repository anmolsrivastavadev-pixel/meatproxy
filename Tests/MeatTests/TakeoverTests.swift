import AppKit
import XCTest
@testable import Meat

final class TakeoverTests: XCTestCase {
    @MainActor func testMovementThresholdAndOwnEvents() throws {
        let flow = Flow()
        for (x, y, ours, stops) in [(0,0,false,false), (1,0,false,false), (-1,1,false,true),
                                    (2,0,false,true), (3,1,true,false)] {
            let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                              mouseCursorPosition: .zero, mouseButton: .left))
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(x))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(y))
            if ours { event.setIntegerValueField(.eventSourceUserData, value: 0x4D505859) }
            flow.response = ""
            flow.busy = true
            flow.handleGlobalInput(try XCTUnwrap(NSEvent(cgEvent: event)))
            XCTAssertEqual(flow.busy, !stops)
            XCTAssertEqual(flow.response, stops ? "You took control." : "")
        }
    }

    @MainActor func testConsecutiveEscapePairs() {
        let flow = Flow()
        var hides = 0
        flow.hideBar = { hides += 1 }
        flow.busy = true
        flow.escape(at: 10)
        XCTAssertEqual(flow.response, "Stopped")
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(hides, 0)
        flow.escape(at: 10.3)
        XCTAssertEqual(hides, 1)
        flow.escape(at: 10.5)
        XCTAssertEqual(hides, 2)
    }
}
