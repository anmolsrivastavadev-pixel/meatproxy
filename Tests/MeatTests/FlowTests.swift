import XCTest
import SwiftUI
@testable import Meat

final class FlowTests: XCTestCase {
    func testEscapeDeadline() {
        var gate = EscapePair()
        XCTAssertFalse(gate.press(1))
        XCTAssertFalse(gate.press(2.1))
        XCTAssertTrue(gate.press(2.3))
        XCTAssertTrue(gate.press(2.4))
        XCTAssertFalse(gate.press(3.5))
    }

    @MainActor func testRequestDeadlineFollowsProgressAndCancellation() async throws {
        let deadline = RequestDeadline()
        var events = [String]()
        deadline.restart(after: .milliseconds(1)) { events.append("stale") }
        deadline.restart(after: .milliseconds(5)) { events.append("current") }
        for _ in 0..<50 where events.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        deadline.restart(after: .milliseconds(1)) { events.append("cancelled") }
        deadline.cancel()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(events, ["current"])
    }

    func testEscapePairExpiresAtOneSecond() {
        var gate = EscapePair()
        XCTAssertFalse(gate.press(10))
        XCTAssertFalse(gate.press(11))
        XCTAssertTrue(gate.press(11.9))
    }

    @MainActor func testExactStopPhrase() {
        XCTAssertTrue(Flow.isStop(" Stop! "))
        XCTAssertTrue(Flow.isStop("Ferma."))
        XCTAssertFalse(Flow.isStop("search for bus stop"))
    }

    @MainActor func testSubmitAndEnd() {
        let flow = Flow()
        var hidden = false
        flow.hideBar = { hidden = true }
        flow.draft = "stop"
        flow.send()
        XCTAssertEqual(flow.response,"Stopped")
        XCTAssertTrue(flow.draft.isEmpty)
        flow.escape(at: 1)
        flow.escape(at: 1.3)
        XCTAssertTrue(hidden)
        XCTAssertTrue(flow.response.isEmpty)
        XCTAssertFalse(flow.busy)
    }

    @MainActor func testNativeSendCycles() async throws {
        _ = NSApplication.shared
        let flow = Flow()
        let panel = PalettePanel(contentRect: NSRect(x: 0,y: 0,width: 490,height: 66),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let view = NSHostingView(rootView: Strip(flow: flow, resize: { _ in }))
        panel.contentView = view
        func button(in root: NSView) -> NSButton? {
            if let b = root as? NSButton, b.toolTip == "Send" { return b }
            for child in root.subviews {
                if let result = button(in: child) { return result }
            }
            return nil
        }
        for _ in 0..<5 {
            flow.response = ""
            flow.draft = "stop"
            for _ in 0..<40 where button(in: view) == nil {
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(15))
            }
            let pad = try XCTUnwrap(button(in: view))
            pad.performClick(nil)
            XCTAssertTrue(flow.draft.isEmpty)
            XCTAssertEqual(flow.response,"Stopped")
            try await Task.sleep(for: .milliseconds(40))
        }
    }
}

extension FlowTests {
    @MainActor func testFeedbackStartsWithRequest() {
        let flow = Flow()
        flow.signedIn = true
        defer { flow.end() }
        flow.draft = "Open Calculator"
        flow.send()
        XCTAssertEqual(flow.phase, "Open Calculator")
    }

    @MainActor func testLocalLaunchFeedback() async throws {
        let desktop = MacDesktop()
        for (request, expected) in [("Chrome", "Open Google Chrome"), ("Safari", "Open Safari"),
                                     ("calcolatrice", "Open Calculator")] {
            desktop.alreadyOpened = request
            let result = try await desktop.local("open " + request)
            XCTAssertEqual(result, expected)
        }
    }
}

extension FlowTests {
    @MainActor func testListeningFeedbackResets() {
        let dictation = Dictation()
        let flow = Flow(dictation: dictation)
        flow.listening = true
        dictation.partial("Open Safari and")
        XCTAssertEqual(flow.feedbackTitle, "Listening")
        dictation.early(.app("Safari"))
        XCTAssertEqual(flow.feedbackTitle, "Listening")
        XCTAssertFalse(flow.canInterrupt)
        flow.signedIn = true
        dictation.early(.app("Safari"))
        if !UserDefaults.standard.bool(forKey: "waitForSpeech") {
            XCTAssertEqual(flow.feedbackTitle, "Open Safari · Listening")
        }
        flow.stop()
        XCTAssertEqual(flow.feedbackTitle, "meatproxy")
        XCTAssertEqual(NavigationLead.tab.feedback, "Press cmd+t")
        XCTAssertEqual(NavigationLead.scroll(-560).feedback, "Scroll down")
        XCTAssertEqual(NavigationLead.app("chrome").feedback, "Open Google Chrome")
    }
}

extension FlowTests {
    @MainActor func testEarlyLaunchKeepsResultAtEndpoint() async throws {
        XCTAssertEqual(NavigationLead.tab.remaining("New tab"), "")
        XCTAssertEqual(NavigationLead.tab.remaining("New tab and search cats"), "search cats")
        let voice = Dictation()
        let flow = Flow(dictation: voice)
        defer { flow.end() }
        flow.signedIn = true
        flow.listening = true
        flow.mac.alreadyOpened = "Safari"
        voice.partial("Open Safari and")
        voice.early(.app("Safari"))
        guard flow.canInterrupt else { throw XCTSkip("Early launches disabled") }
        for _ in 0..<100 where flow.response.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(flow.response, "Open Safari")
        XCTAssertFalse(flow.elapsed.isEmpty)
        let originalTime = flow.elapsed
        voice.finalText("Open Safari and")
        for _ in 0..<100 where flow.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(flow.elapsed, originalTime)
        XCTAssertEqual(flow.response, "Open Safari")
    }
}

extension FlowTests {
    @MainActor func testWaitingStatusIsSeparateFromDictation() {
        let voice = Dictation()
        let flow = Flow(dictation: voice)
        defer { flow.end() }
        voice.partial("Search Google for")
        voice.waitingForMore()
        XCTAssertTrue(flow.heard.isEmpty)
        XCTAssertEqual(flow.response, "Still listening…")
        voice.incomplete()
        XCTAssertEqual(flow.response, "Incomplete sentence. Please repeat the command.")
    }
}
