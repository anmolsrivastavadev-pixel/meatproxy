import AppKit
import XCTest
@testable import Meat

@MainActor private final class HighlightScene: OperatorScreen {
    var captures = 0
    var marks = [DesktopStep]()
    func capture() async throws -> Snapshot {
        captures += 1
        let bounds = CGRect(x: 0, y: 0, width: 512, height: 256)
        let canvas = NSImage(size: bounds.size, flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let image = try XCTUnwrap(canvas.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bytes = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
        print("Synthetic frame", image.width, image.height)
        return Snapshot(jpeg: bytes, width: image.width, height: image.height, app: "Demo", bounds: bounds)
    }

    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        XCTAssertEqual(step.op, "mark")
        let point = try frame.point(step.x, step.y)
        print("Mark", step.text ?? "", step.x ?? -1, step.y ?? -1, point)
        XCTAssertEqual(point.x < frame.bounds.midX, step.text == "Left")
        marks.append(step)
    }
}

final class HighlightSceneTests: XCTestCase {
    @MainActor func testTwoHighlights() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_VISION"] == "1" else {
            throw XCTSkip("Requires a live planner with a synthetic image.")
        }
        let scene = HighlightScene()
        let client = OperatorClient()
        defer { client.close() }
        let reply = try await client.run(
            "Use two mark actions together on the red image at left and right with exactly the labels Left and Right.",
            desktop: scene, instructions: "", model: "", speed: "default", status: { _ in })
        XCTAssertEqual(scene.captures, 1)
        XCTAssertEqual(scene.marks.map { $0.text }, ["Left", "Right"])
        XCTAssertEqual(reply, "Left · Right")
    }
}
