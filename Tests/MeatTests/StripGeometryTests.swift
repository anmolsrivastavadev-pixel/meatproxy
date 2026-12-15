import SwiftUI
import XCTest
@testable import Meat

final class StripGeometryTests: XCTestCase {
    @MainActor func testCommandBarStates() {
        _ = NSApplication.shared
        let model = Flow()
        func check(_ width: CGFloat, _ height: CGFloat, line: UInt = #line) {
            let host = NSHostingView(rootView: Strip(flow: model, resize: { _ in }))
            XCTAssertEqual(host.fittingSize, CGSize(width: width, height: height), line: line)
        }
        check(464, 65)
        model.busy = true
        check(464, 123)
        model.phase = "Working"
        check(464, 123)
        model.busy = false
        model.response = "Hello"
        check(464, 150)
        model.response = String(repeating: "Long reply ", count: 100)
        check(464, 302)
        model.response = ""
        model.listening = true
        check(464, 65)
        model.heard = "Open YouTube"
        check(464, 150)
        model.small = true
        check(110, 65)
        model.busy = true
        check(154, 65)
    }

    @MainActor func testPermissionChangesPublishOnlyWhenNeeded() {
        let flow = Flow()
        flow.updateAccess(screen: false, control: false)
        var updates = 0
        let observer = flow.objectWillChange.sink { updates += 1 }
        defer { observer.cancel() }
        flow.updateAccess(screen: false, control: true)
        flow.updateAccess(screen: false, control: true)
        XCTAssertEqual(updates, 1)
        XCTAssertTrue(flow.canAct)
        flow.updateAccess(screen: true, control: false)
        XCTAssertEqual(updates, 3)
        XCTAssertTrue(flow.canSee)
        XCTAssertFalse(flow.canAct)
    }

    @MainActor func testListeningControlEndsSimulatedSpeech() throws {
        _ = NSApplication.shared
        let flow = Flow()
        flow.listening = true
        let host = NSHostingView(rootView: Strip(flow: flow, resize: { _ in }))
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        func findMic(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.toolTip == "Turn off microphone" { return button }
            return view.subviews.lazy.compactMap { findMic($0) }.first
        }
        let button = try XCTUnwrap(findMic(host))
        XCTAssertGreaterThanOrEqual(button.frame.width, 36)
        button.performClick(nil)
        XCTAssertFalse(flow.listening)
    }
}
