import XCTest
@testable import Meat

final class PanelRoutingTests: XCTestCase {
    func testBareSubjectsUseDesktopRouting() {
        for subject in ["calculator", "Mac performance"] {
            for prefix in ["", "Show me "] {
                for suffix in ["", "!", "?"] {
                    let input = prefix + subject + suffix
                    XCTAssertNil(PanelIntent.route(input, active: nil), input)
                    XCTAssertNil(QuickCommand.dispatch(input, typed: true), input)
                }
            }
        }
        XCTAssertEqual(PanelIntent.route("Show me Mac performance panel", active: nil), .local(.performance))
    }

    func testDesktopRequestsReachDesktopRouting() {
        let searches = ["Mac performance", "timer 5 minutes", "machine performance"]
        for query in searches {
            let request = "Search Google for " + query
            XCTAssertNil(PanelIntent.route(request, active: nil), request)
            XCTAssertEqual(QuickCommand.dispatch(request, typed: true), .search(nil, query))
        }
        for request in ["Open Safari and search for Mac performance", "Type Mac performance",
                        "Click 5 minute timer", "Show me how to open Calculator",
                        "Highlight Mac Performance", "Compare the two tabs", "Explain this screen",
                        "Open Maps and find a 30 minute timer"] {
            XCTAssertNil(PanelIntent.route(request, active: nil), request)
        }
    }

    func testExplicitGenerationAlwaysUsesTextReview() {
        for request in ["UI show my Mac performance", "UI compare 5 minute timers",
                        "UI build a calculator", "UI explain this screen"] {
            XCTAssertEqual(PanelIntent.route(request, active: nil), .generate, request)
        }
    }

    func testTimerFollowUpsDoNotConsumeUnrelatedCommands() {
        XCTAssertNil(PanelIntent.route("Add 5 minutes to the calendar event", active: .timer))
        XCTAssertNil(PanelIntent.route("Make it 5 minutes and email the team", active: .timer))
        XCTAssertEqual(PanelIntent.route("Add 5 minutes", active: .timer), .adjust(300))
        XCTAssertEqual(PanelIntent.route("Make it 3 minutes", active: .timer), .clock(180))
        XCTAssertEqual(PanelIntent.route("Set a 20-minute timer", active: nil), .clock(1200))
    }
}

extension PanelRoutingTests {
    @MainActor func testPanelDoesNotStealDesktopSubmission() {
        let flow = Flow()
        defer { flow.shutdown() }
        flow.signedIn = true
        for command in ["Search Google for timer 5 minutes", "Type Mac performance",
                        "Compare the two tabs", "Highlight Mac Performance", "Click 5 minute timer"] {
            flow.draft = command
            flow.send()
            // Cancel synchronously before the scheduled desktop task can run.
            XCTAssertTrue(flow.busy, command)
            XCTAssertNil(flow.board.pending, command)
            XCTAssertNil(flow.board.active, command)
            flow.stop()
        }
        let prompt = "UI compare 5 minute timers"
        flow.draft = prompt
        flow.send()
        XCTAssertEqual(flow.board.pending, prompt)
        XCTAssertFalse(flow.busy)
        XCTAssertFalse(flow.board.loading)
        XCTAssertNil(flow.board.active)
    }

    @MainActor func testPanelDoesNotStealSpeechOrPreviewExplicitUI() {
        let voice = Dictation()
        let flow = Flow(dictation: voice)
        defer { flow.shutdown() }
        flow.signedIn = true
        flow.updateAccess(screen: true, control: true)
        flow.listening = true
        voice.preview("UI show my Mac performance")
        XCTAssertFalse(flow.busy)
        voice.finalText("UI show my Mac performance")
        XCTAssertEqual(flow.board.pending, "UI show my Mac performance")
        flow.board.clear()
        voice.finalText("Explain this screen")
        XCTAssertTrue(flow.busy)
        XCTAssertFalse(flow.board.visible)
        flow.stop()
    }
}
