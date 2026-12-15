import SwiftUI
import XCTest
@testable import Meat

final class FieldTests: XCTestCase {
    @MainActor func testCommandEditing() async throws {
        _ = NSApplication.shared
        let flow = Flow()
        flow.draft = "Fixture"
        let panel = PalettePanel(contentRect: CGRect(x: 0, y: 0, width: 464, height: 65),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: Strip(flow: flow, resize: { _ in }))
        panel.contentView = host
        defer { panel.orderOut(nil) }
        panel.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()
        NotificationCenter.default.post(name: .activateInput, object: nil)
        for _ in 0..<40 where !(panel.firstResponder is NSTextView) {
            try await Task.sleep(for: .milliseconds(15))
        }
        let editor = try XCTUnwrap(panel.firstResponder as? NSTextView)
        func command(_ key: String, _ code: UInt16) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            return panel.performKeyEquivalent(with: event)
        }
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(try command("a", 0))
        XCTAssertEqual(editor.selectedRange().length, 7)
        editor.insertText("stop", replacementRange: editor.selectedRange())
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(flow.draft, "stop")
        editor.breakUndoCoalescing()
        XCTAssertTrue(try command("z", 6))
        try await Task.sleep(for: .milliseconds(40))
        print("UNDO", editor.string, flow.draft)
        XCTAssertEqual(editor.string, "Fixture")
        XCTAssertEqual(flow.draft, "Fixture")
    }
}
