import XCTest
@testable import Meat

@MainActor private final class ScriptedScreen: OperatorScreen {
    var captures = 0
    var steps: [String] = []
    var changedAt = Int.max
    var focusLosses = 0
    func capture() async throws -> Snapshot {
        captures += 1
        if focusLosses > 0 {
            focusLosses -= 1
            throw FocusChanged()
        }
        return Snapshot(jpeg: Data([captures >= changedAt ? 1 : 0]), width: 20, height: 20,
                        app: "Test", bounds: CGRect(x: 0, y: 0, width: 20, height: 20))
    }
    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        steps.append(step.op)
        if step.op == "open" { throw LaunchUnavailable() }
    }
}

final class RecoveryTests: XCTestCase {
    @MainActor func testMalformedLookupRecoversWithoutExecuting() async throws {
        let screen = ScriptedScreen()
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 0 { return DesktopPlan(actions: [.init(op: "open", text: "  Safari  ")], message: "") }
            XCTAssertTrue(snapshot.feedback.contains("unavailable"))
            return DesktopPlan(actions: [], message: "Recovered")
        }
        XCTAssertTrue(screen.steps.isEmpty)
        XCTAssertEqual(screen.captures, 2)
    }

    @MainActor func testDelayedPaintUsesFreshFrameBeforeCallingPlanner() async throws {
        let screen = ScriptedScreen()
        screen.changedAt = 3
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 0 { return DesktopPlan(actions: [.init(op: "click", x: 1, y: 1)], message: "Click") }
            XCTAssertEqual(snapshot.jpeg, Data([1]))
            XCTAssertEqual(turn, 1)
            return DesktopPlan(actions: [], message: "Ready")
        }
        XCTAssertEqual(screen.steps, ["click"])
    }

    @MainActor func testUnavailableAppAndTemporaryFocusLoss() async throws {
        let screen = ScriptedScreen()
        screen.focusLosses = 3
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 0 { return DesktopPlan(actions: [.init(op: "open", text: "Spotify")], message: "Launch") }
            XCTAssertTrue(snapshot.feedback.contains("unavailable"))
            XCTAssertTrue(snapshot.feedback.contains("0 of 1"))
            return DesktopPlan(actions: [], message: "No app")
        }
        XCTAssertEqual(screen.steps, ["open"])
        XCTAssertEqual(screen.captures, 5)
    }

    @MainActor func testChangingActionsCannotLoopOnFrozenWindow() async throws {
        let screen = ScriptedScreen()
        do {
            _ = try await OperatorClient().drive(screen, status: { _ in }) { _, turn in
                DesktopPlan(actions: [.init(op: "move", x: turn % 10, y: 2)], message: "Move")
            }
            XCTFail("Expected to stop")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("progress"))
            XCTAssertEqual(screen.steps.count, 5)
        }
    }

    func testQueryAndLabelLimits() {
        XCTAssertEqual(QuickCommand.parse("Search Google for birds on Google"), .search(nil, "birds on Google"))
        XCTAssertNil(QuickCommand.parse("click " + String(repeating: "a", count: 66)))
        XCTAssertNil(QuickCommand.parse("Search Google for my"))
        XCTAssertNil(QuickCommand.parse("click on"))
        XCTAssertNil(QuickCommand.parse("search Google for flights and book a seat"))
    }
}
