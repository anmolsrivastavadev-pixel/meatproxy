import AppKit
import XCTest
@testable import Meat

final class LabelTests: XCTestCase {
    func testLocalRouting() {
        XCTAssertEqual(QuickCommand.parse("click on", submitted: true), .locate("on", click: true))
        XCTAssertEqual(QuickCommand.parse("click Save and then close", submitted: true),
                       .locate("Save and then close", click: true))
        XCTAssertNil(QuickCommand.parse("mark Save"))
        XCTAssertEqual(QuickCommand.parse("highlight “Save”"), .locate("Save", click: false))
        XCTAssertEqual(QuickCommand.parse("clicca su «Salva»"), .locate("Salva", click: true))
        XCTAssertEqual(QuickCommand.parse("click on Save As"), .locate("Save As", click: true))
    }

    @MainActor func testSimultaneousLabels() async throws {
        _ = NSApplication.shared
        let desktop = MacDesktop()
        defer { desktop.clearHighlight() }
        let frame = Snapshot(jpeg: Data(), width: 800, height: 600, app: "Fixture",
                             bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        func marks() -> [NSWindow] {
            NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible && $0.ignoresMouseEvents }
        }
        for x in [10, 790] {
            try await desktop.perform(DesktopStep(op: "mark", x: x, y: 25, text: "Label"), in: frame)
        }
        XCTAssertEqual(marks().count, 2)
        desktop.clearHighlight()
        XCTAssertTrue(marks().isEmpty)
    }

    func testCaptureSize() {
        for (w,h,x,y) in [(1920,1080,1440,810), (1080,1920,607,1080), (800,600,800,600)] {
            XCTAssertEqual(Snapshot.captureSize(CGSize(width: w, height: h)), CGSize(width: x, height: y))
        }
    }

    @MainActor func testTargets() async throws {
        for (label, copies, shade) in [("Save", 1, 0.0), ("Save", 2, 0.0), ("Salva", 1, 0.0),
                                       ("Continue", 1, 0.90), ("Continue", 1, 0.995), ("Save", 0, 0.0)] {
            let canvas = NSImage(size: CGSize(width: 840, height: 480), flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()
                for n in 0..<copies {
                    (label as NSString).draw(at: CGPoint(x: 125, y: 95 + n * 180),
                        withAttributes: [.font: NSFont.systemFont(ofSize: 28),
                                         .foregroundColor: NSColor(white: shade, alpha: 1)])
                }
                return true
            }
            let image = try XCTUnwrap(canvas.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let matches = try await MacDesktop.find(label, image: image)
            if copies == 1 && shade == 0 {
                XCTAssertEqual(matches.count, 1)
                let hit = try XCTUnwrap(matches.first)
                XCTAssertEqual(hit.x * 840, label == "Save" ? 154 : 157, accuracy: 2)
                XCTAssertEqual(hit.y * 480, 369, accuracy: 2)
            } else {
                XCTAssertNotEqual(matches.count, 1)
            }
        }
    }
}
