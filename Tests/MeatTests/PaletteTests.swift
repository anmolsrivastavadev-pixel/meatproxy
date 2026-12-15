import AppKit
import XCTest
@testable import Meat

final class PaletteTests: XCTestCase {
    @MainActor func testRepositionAcrossDisplays() async {
        for width in [104, 148, 458] {
            let size = CGSize(width: width, height: 59)
            for visible in [CGRect(x: 0, y: 45, width: 1440, height: 840),
                            CGRect(x: -1920, y: -120, width: 1920, height: 1080)] {
                let frame = PalettePanel.placement(size: size, visible: visible)
                XCTAssertEqual(frame.midX, visible.midX)
                XCTAssertEqual(frame.minY, visible.minY + 26)
                XCTAssertEqual(frame.size, size)
            }
        }
    }

    @MainActor func testSelectAll() async throws {
        _ = NSApplication.shared
        let panel = PalettePanel(contentRect: CGRect(x: 0,y: 0,width: 458,height: 59),
                                 styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        defer { panel.orderOut(nil) }
        let editor = NSTextView(frame: panel.contentView!.bounds)
        editor.string = "Fixture"
        panel.contentView = editor
        panel.makeKeyAndOrderFront(nil)
        XCTAssertTrue(panel.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.command], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        let handled = panel.performKeyEquivalent(with: event)
        print("SELECT", handled, editor.selectedRange().length)
        XCTAssertTrue(handled)
        XCTAssertEqual(editor.selectedRange().length, 7)
    }
}
