import SwiftUI
import XCTest
@testable import Meat

final class StopTests: XCTestCase {
    @MainActor func testStopInCompactAndExpandedBar() async throws {
        _ = NSApplication.shared
        func find(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.toolTip == "Stop" { return button }
            for child in view.subviews {
                if let match = find(child) { return match }
            }
            return nil
        }
        for compact in [true, false] {
            let flow = Flow()
            flow.small = compact
            flow.listening = true
            flow.busy = true
            flow.phase = "Checking"
            let host = NSHostingView(rootView: Strip(flow: flow) { _ in })
            let panel = PalettePanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 175),
                                     styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.contentView = host
            for _ in 0..<25 where find(host) == nil {
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(10))
            }
            let button = try XCTUnwrap(find(host))
            XCTAssertEqual(host.fittingSize.width, compact ? 154 : 464, accuracy: 1)
            button.performClick(nil)
            XCTAssertFalse(flow.busy)
            XCTAssertTrue(flow.listening)
            XCTAssertEqual(flow.response, "Stopped")
            flow.end()
            XCTAssertFalse(flow.listening)
            XCTAssertFalse(flow.small)
        }
    }
}
