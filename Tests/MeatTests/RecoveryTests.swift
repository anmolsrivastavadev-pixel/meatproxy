import XCTest
@testable import Meat

@MainActor private final class ScriptedScreen: OperatorScreen {
    var captures = 0
    var steps: [String] = []
    var changedAt = Int.max
    var focusLosses = 0
    var loseFocusOnMove = false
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
        if loseFocusOnMove && step.op == "move" {
            changedAt = captures + 1
            throw FocusChanged()
        }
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

    @MainActor func testFocusRecoveryKeepsDuplicateGuard() async throws {
        let screen = ScriptedScreen()
        screen.loseFocusOnMove = true
        let ops = ["click", "move", "click", "observe", "click"]
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 2 {
                XCTAssertEqual(snapshot.jpeg, Data([1]))
                XCTAssertTrue(snapshot.feedback.contains("Focus changed"))
            }
            if turn == 3 || turn == 5 { XCTAssertTrue(snapshot.feedback.contains("duplicate")) }
            guard turn < ops.count else { return DesktopPlan(actions: [], message: "Done") }
            return DesktopPlan(actions: [.init(op: ops[turn], x: 5, y: 6)], message: "")
        }
        XCTAssertEqual(screen.steps, ["click"])
        XCTAssertEqual(screen.captures, 7)
    }

    @MainActor func testConfirmedUpdateAllowsRepeatClick() async throws {
        let screen = ScriptedScreen()
        screen.changedAt = 4
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 2 { XCTAssertTrue(snapshot.feedback.contains("Screen updated")) }
            guard turn < 3 else { return DesktopPlan(actions: [], message: "Done") }
            let op = turn == 1 ? "observe" : "click"
            return DesktopPlan(actions: [.init(op: op, x: 5, y: 6)], message: "")
        }
        XCTAssertEqual(screen.steps, ["click", "click"])
        XCTAssertEqual(screen.captures, 6)
    }

    func testProgressLabels() {
        let cases: [(DesktopStep, String)] = [
            (.init(op: "open", text: "Safari"), "Open Safari"),
            (.init(op: "key", key: "l", modifiers: ["cmd"]), "Press cmd+l"),
            (.init(op: "click", text: "Safari"), "Click “Safari”"),
            (.init(op: "type", text: "Safari"), "Type “Safari”"),
            (.init(op: "rightClick", x: 50, y: 60), "Right-click at 50, 60"),
            (.init(op: "doubleClick", x: 50, y: 60), "Double-click at 50, 60"),
            (.init(op: "mark", text: "Safari"), "Safari"),
            (.init(op: "observe"), "Checking the screen"),
            (.init(op: "move", x: 50, y: 60), "Move the pointer to 50, 60"),
            (.init(op: "drag", x: 50, y: 60, toX: 100, toY: 120), "Drag from 50, 60 to 100, 120"),
            (.init(op: "scroll", amount: 100), "Scroll up"),
            (.init(op: "wait", amount: 100), "Wait 100 ms")
        ]
        for (step, expected) in cases { XCTAssertEqual(step.progressLabel, expected) }
    }

    @MainActor func testClickTraceAndDuplicate() async throws {
        let screen = ScriptedScreen()
        var progress = [String]()
        let start = Date()
        _ = try await OperatorClient().drive(screen, status: { progress.append($0) }) { snapshot, turn in
            if turn == 1 {
                XCTAssertEqual(screen.captures, 3)
                XCTAssertTrue(snapshot.feedback.contains("No visible change"))
                print("Frozen click duration", Date().timeIntervalSince(start))
            }
            if turn == 2 {
                XCTAssertTrue(snapshot.feedback.contains("duplicate"))
                return DesktopPlan(actions: [], message: "Finished")
            }
            return DesktopPlan(actions: [.init(op: "click", x: 5, y: 6)], message: "Generic")
        }
        XCTAssertEqual(screen.steps, ["click"])
        XCTAssertEqual(screen.captures, 4)
        XCTAssertEqual(progress.filter { !$0.hasPrefix("Checking screen ·") }, ["Click at 5, 6", "Checking the result"])
    }

    @MainActor func testDelayedPaintUsesFreshFrameBeforeCallingPlanner() async throws {
        let screen = ScriptedScreen()
        screen.changedAt = 3
        _ = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 0 { return DesktopPlan(actions: [.init(op: "click", x: 1, y: 1)], message: "Click") }
            XCTAssertEqual(snapshot.jpeg, Data([1]))
            XCTAssertTrue(snapshot.feedback.contains("Screen updated"))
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

    @MainActor func testPassiveRefreshDoesNotResetIneffectiveClickLimit() async throws {
        let screen = ScriptedScreen()
        do {
            _ = try await OperatorClient().drive(screen, status: { _ in }) { _, turn in
                if turn.isMultiple(of: 2) {
                    return DesktopPlan(actions: [.init(op: "click", x: 5, y: 6)], message: "")
                }
                screen.changedAt = turn % 4 == 1 ? screen.captures + 1 : Int.max
                return DesktopPlan(actions: [.init(op: "observe")], message: "")
            }
            XCTFail("Expected the fifth ineffective click to end the task")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("progress"))
            XCTAssertEqual(screen.steps, Array(repeating: "click", count: 5))
        }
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
