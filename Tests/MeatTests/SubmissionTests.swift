import AppKit
import XCTest
@testable import Meat

final class SubmissionTests: XCTestCase {
    @MainActor func testDisconnectedCommandReturnsToSetup() {
        let flow = Flow()
        defer { flow.end() }
        var presentations = 0
        flow.showSetup = { presentations += 1 }
        flow.draft = "Open Calculator"
        flow.send()
        XCTAssertEqual(presentations, 1)
        XCTAssertFalse(flow.busy)
        XCTAssertTrue(flow.draft.isEmpty)
        flow.draft = "stop"
        flow.send()
        XCTAssertEqual(flow.response, "Stopped")
        XCTAssertEqual(presentations, 1)
    }

    @MainActor func testEmptyReturnResetsDraftAndPartial() {
        let flow = Flow()
        flow.signedIn = true
        flow.draft = "  "
        flow.heard = "partial"
        flow.send()
        XCTAssertEqual(flow.draft, "")
        XCTAssertEqual(flow.heard, "")
        XCTAssertFalse(flow.busy)
    }

    @MainActor func testTakeoverBeforeLaunch() async throws {
        let flow = Flow()
        flow.signedIn = true
        let motion = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                           mouseCursorPosition: .zero, mouseButton: .left))
        motion.setIntegerValueField(.mouseEventDeltaX, value: 2)
        let input = try XCTUnwrap(NSEvent(cgEvent: motion))
        flow.draft = "Open Calculator"
        flow.send()
        XCTAssertTrue(flow.busy)
        flow.handleGlobalInput(input)
        await Task.yield()
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.response, "You took control.")
    }

    @MainActor func testStopListeningRestoresFullBar() {
        let state = Flow()
        state.listening = true
        state.small = true
        state.toggleMic()
        XCTAssertFalse(state.listening)
        XCTAssertFalse(state.small)
    }
}

extension SubmissionTests {
    @MainActor func testScrollDeliveredDuringCommandCancelsRegardlessOfTimestamp() throws {
        let flow = Flow()
        defer { flow.end() }
        flow.signedIn = true
        let previous = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                             wheel1: 5, wheel2: 0, wheel3: 0))
        previous.timestamp = UInt64((ProcessInfo.processInfo.systemUptime - 0.004) * 1e9)
        flow.draft = "Open Calculator"
        flow.send()
        flow.handleGlobalInput(try XCTUnwrap(NSEvent(cgEvent: previous)))
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.response, "You took control.")
        flow.draft = "Open Calculator"
        flow.send()
        XCTAssertTrue(flow.busy)
        let next = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                         wheel1: 5, wheel2: 0, wheel3: 0))
        next.timestamp = UInt64(ProcessInfo.processInfo.systemUptime * 1e9)
        flow.handleGlobalInput(try XCTUnwrap(NSEvent(cgEvent: next)))
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.response, "You took control.")
    }
}
