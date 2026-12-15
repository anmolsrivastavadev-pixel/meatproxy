import AppKit
import XCTest
@testable import Meat

// An isolated browser for exercising the real planner without sending a real
// desktop or typing into the user's browser. Only a valid submission navigates.
@MainActor private final class BrowserScene: OperatorScreen {
    var racer = false
    private(set) var app = "Finder"
    private(set) var address = ""
    private(set) var loaded = false
    private(set) var verified = false
    private var editing = false
    private(set) var events: [String] = []
    enum Unexpected: Error { case action(DesktopStep) }

    func capture() async throws -> Snapshot {
        let bounds = CGRect(x: 0, y: 0, width: 960, height: 600)
        let page = loaded ? (racer ? "TypeRacer" : "Monkeytype | Typing test") : "Start Page"
        let title = app == "Finder" ? "Finder" : page
        let field = editing ? address + "|" : address
        let image = NSImage(size: bounds.size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black]
            (title as NSString).draw(at: CGPoint(x: 280, y: 220), withAttributes: style)
            if title != "Finder" {
                NSColor.lightGray.setFill()
                CGRect(x: 100, y: 12, width: 760, height: 48).fill()
                ((field.isEmpty ? "Search or enter website name" : field) as NSString)
                    .draw(at: CGPoint(x: 125, y: 22), withAttributes: style)
            }
            return true
        }
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [:]))
        if loaded { verified = true }
        return Snapshot(jpeg: data, width: cg.width, height: cg.height, app: app, bounds: bounds)
    }

    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        events.append(step.op + " " + (step.text ?? step.key ?? ""))
        switch step.op {
        case "open" where step.text?.lowercased() == "safari": app = "Safari"
        case "key" where step.modifiers == ["cmd"] && ["l","t"].contains(step.key ?? "") && app == "Safari":
            editing = true
        case "click" where app == "Safari" && Double(step.y ?? -1) / Double(frame.height) < 0.11:
            editing = true
        case "type" where editing: address = step.text ?? ""
        case "key" where step.key == "return" && editing:
            let url = URL(string: address.contains("://") ? address : "https://" + address)
            let hosts = racer ? ["play.typeracer.com", "typeracer.com", "www.typeracer.com"] : ["monkeytype.com", "www.monkeytype.com"]
            guard let host = url?.host, hosts.contains(host) else {
                throw Unexpected.action(step)
            }
            loaded = true
            editing = false
        case "wait": break
        default: throw Unexpected.action(step)
        }
    }
}

final class BrowserSceneTests: XCTestCase {
    @MainActor func testOfflineNavigationAndPlannerFailureAfterSubmission() async throws {
        enum Failure: Error { case quota, unexpectedTurn }
        for racer in [true, false] {
            let address = racer ? "https://play.typeracer.com/" : "https://monkeytype.com"
            let scene = BrowserScene()
            scene.racer = racer
            let client = OperatorClient()
            defer { client.close() }
            do {
                let reply = try await client.drive(scene, status: { _ in }) { frame, turn in
                    switch turn {
                    case 0:
                        XCTAssertEqual(frame.app, "Finder")
                        return DesktopPlan(actions: [.init(op: "open", text: "Safari")], message: "Open")
                    case 1:
                        XCTAssertEqual(frame.app, "Safari")
                        return DesktopPlan(actions: [
                            .init(op: "key", key: "l", modifiers: ["cmd"]),
                            .init(op: "type", text: address),
                            .init(op: "key", key: "return")
                        ], message: "Navigate")
                    case 2:
                        XCTAssertTrue(scene.verified)
                        XCTAssertTrue(frame.feedback.contains("Screen updated"))
                        if racer { throw Failure.quota }
                        return DesktopPlan(actions: [], message: "Loaded")
                    default: throw Failure.unexpectedTurn
                    }
                }
                XCTAssertFalse(racer)
                XCTAssertEqual(reply, "Loaded")
            } catch Failure.quota {
                XCTAssertTrue(racer)
            }
            XCTAssertTrue(scene.loaded)
            XCTAssertEqual(scene.events, ["open Safari", "key l", "type " + address, "key return"])
        }
    }

    @MainActor func testWebsiteThroughFinalObservation() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_VISION"] == "1" else {
            throw XCTSkip("Opt in to send a synthetic browser to Codex.")
        }
        for racer in [true, false] {
            try await checkSite(racer: racer)
        }
    }

    @MainActor private func checkSite(racer: Bool) async throws {
        let client = OperatorClient()
        let scene = BrowserScene()
        scene.racer = racer
        defer { client.close(); print("Browser sequence", scene.events) }
        let response = try await client.run(racer ? "Open Type Racer in Safari" : "Open Monkeytype in Safari", desktop: scene,
            instructions: "", model: "", speed: "default", status: { _ in })
        XCTAssertTrue(scene.loaded)
        XCTAssertTrue(scene.verified)
        XCTAssertFalse(response.isEmpty)
    }
}
