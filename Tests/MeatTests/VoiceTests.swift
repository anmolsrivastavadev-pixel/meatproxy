import XCTest
@testable import Meat

final class VoiceTests: XCTestCase {
    func testStreamingAndCorrection() {
        var phrase = PhraseWindow()
        phrase.accept("Open Safari and", start: 0, end: 1, final: true, now: 1)
        XCTAssertEqual(phrase.firstNavigation(), .app("Safari"))
        XCTAssertNil(phrase.take(at: 2))
        phrase.accept("search Rome", start: 1, end: 2, final: false, now: 2)
        XCTAssertNil(phrase.firstNavigation())
        phrase.accept("search Milan", start: 1, end: 2.1, final: false, now: 2.2)
        XCTAssertNil(phrase.firstNavigation())
        phrase.heard(at: 2.4)
        XCTAssertNil(phrase.take(at: 2.9))
        XCTAssertEqual(phrase.take(at: 3.2), "Open Safari and search Milan")
        phrase.accept("search Milan", start: 1, end: 2.8, final: true, now: 3.3)
        XCTAssertNil(phrase.take(at: 5))
        phrase.accept("Scroll down", start: 3, end: 4, final: true, now: 5)
        XCTAssertEqual(phrase.take(at: 6), "Scroll down")
    }

    func testTwoCommandsInOneRecognizerSegment() {
        var phrase = PhraseWindow()
        phrase.accept("Open Safari", start: 0, end: 1, final: false, now: 1)
        XCTAssertEqual(phrase.take(at: 2), "Open Safari")
        phrase.accept("Open Safari scroll down", start: 0, end: 4, final: false, now: 4)
        XCTAssertEqual(phrase.take(at: 5), "scroll down")
        phrase.accept("Open Safari scroll down", start: 0, end: 6, final: true, now: 6)
        XCTAssertNil(phrase.take(at: 7))
    }

    func testItalianAndIncompleteCommand() {
        var phrase = PhraseWindow()
        phrase.accept("Apri Google Chrome e cerca", start: 0, end: 2, final: true, now: 2)
        XCTAssertEqual(phrase.firstNavigation(), .app("Google Chrome"))
        XCTAssertNil(phrase.take(at: 7))
        XCTAssertTrue(phrase.awaitingContinuation)
        XCTAssertNil(phrase.take(at: 8))
        XCTAssertEqual(phrase.take(at: 10), "")
        XCTAssertEqual(phrase.text, "")
    }

    @MainActor func testUnexpectedExitDoesNotCloseApp() async throws {
        let voice = Dictation()
        var error = ""
        voice.failure = { error = $0 }
        try voice.launch(URL(fileURLWithPath: "/usr/bin/false"), arguments: [])
        for _ in 0..<100 where error.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(error.isEmpty)
        voice.stop()
    }
}

extension VoiceTests {
    func testPlanningDuringShortPause() {
        for text in ["show me the font size", "quanto spazio libero rimane"] {
            var window = PhraseWindow()
            window.accept(text, start: 0, end: 1, final: false, now: 1)
            window.heard(at: 1.08)
            XCTAssertNil(window.planningCandidate(at: 1.20))
            XCTAssertEqual(window.planningCandidate(at: 1.22), text)
        }
    }
}

extension VoiceTests {
    func testSpeechActivityReference() {
        let cases: [([Double], [Int])] = [
            ([-50,-50,-50,-50], [2,3]), ([-20,-80,-80,-80], []),
            ([-15,-15,-15,-45,-45,-45], [2]), ([-75,-75,-75,-75], []),
            ([-30,-30,-30,-80,-30,-30,-30], [2,6])
        ]
        for (levels, expected) in cases {
            var activity = SpeechActivity()
            let heard = levels.indices.filter {
                activity.detect(power: pow(10, levels[$0] / 10), duration: 0.01, transcribing: false)
            }
            XCTAssertEqual(heard, expected)
        }
    }

    func testRevisedLaunchBeforeStable() {
        var window = PhraseWindow()
        window.accept("Open Safari and", start: 0, end: 1, final: false, now: 1)
        XCTAssertNil(window.stableNavigation(at: 1.074))
        window.accept("Open Notes and", start: 0, end: 1.06, final: false, now: 1.075)
        XCTAssertNil(window.stableNavigation(at: 1.1))
        XCTAssertEqual(window.stableNavigation(at: 1.16), .app("Notes"))
        XCTAssertNil(window.stableNavigation(at: 1.3))
    }
}

extension VoiceTests {
    func testStopAfterPausedSpeechDiscardsPendingWords() {
        var phrase = PhraseWindow()
        phrase.accept("Open Safari and search for", start: 0, end: 1, final: true, now: 1)
        phrase.heard(at: 1)
        XCTAssertEqual(phrase.stableNavigation(at: 1.1), .app("Safari"))
        XCTAssertNil(phrase.take(at: 2.7))
        XCTAssertTrue(phrase.awaitingContinuation)
        phrase.accept("stop", start: 3, end: 3.9, final: false, now: 3.9)
        XCTAssertEqual(phrase.partialText, "stop")
        phrase.accept("stop", start: 3, end: 4, final: true, now: 4)
        XCTAssertEqual(phrase.take(at: 5), "stop")
        XCTAssertNil(phrase.take(at: 6))
    }

    func testContinuationCanPauseAgain() {
        var phrase = PhraseWindow()
        phrase.accept("Open Safari and", start: 0, end: 1, final: true, now: 1)
        phrase.heard(at: 1)
        XCTAssertEqual(phrase.stableNavigation(at: 1.1), .app("Safari"))
        for (time, words) in [(4.0, "search Google for"), (8.0, "sailing lessons")] {
            XCTAssertNil(phrase.take(at: time - 0.1))
            XCTAssertTrue(phrase.awaitingContinuation)
            phrase.heard(at: time)
            phrase.accept(words, start: time - 1, end: time, final: true, now: time)
            XCTAssertNil(phrase.stableNavigation(at: time + 0.1))
        }
        let result = phrase.take(at: 9)
        XCTAssertEqual(result, "Open Safari and search Google for sailing lessons")
        XCTAssertEqual(result.flatMap(QuickCommand.parse), .search("Safari", "sailing lessons"))
    }
}

extension VoiceTests {
    func testRecognizerFinalCanInvalidateCompletePhrase() {
        var window = PhraseWindow()
        window.accept("Open Notes", start: 0, end: 1, final: false, now: 1)
        window.heard(at: 1)
        var requested = false
        XCTAssertNil(window.poll(at: 1.4) { requested = true })
        XCTAssertTrue(requested)
        window.accept("Open Notes and", start: 0, end: 1.1, final: true, now: 1.45)
        XCTAssertNil(window.poll(at: 2) { XCTFail() })
        window.accept("type hello", start: 1.2, end: 2, final: true, now: 2.1)
        XCTAssertEqual(window.poll(at: 3) { XCTFail() }, "Open Notes and type hello")
        XCTAssertNil(window.poll(at: 4) { XCTFail() })
    }
}

extension VoiceTests {
    @MainActor func testHelperReceivesFlushAndOnlyFinalRevisionRuns() async throws {
        let voice = Dictation()
        defer { voice.stop() }
        var commands: [String] = []
        var errors: [String] = []
        voice.finalText = { commands.append($0) }
        voice.failure = { errors.append($0) }
        // This fixture withholds the correction until the parent requests it.
        let helper = #"""
        echo '{"online":{}}'
        echo '{"words":{"_0":"Open Notes","_1":0,"_2":1,"_3":false}}'
        read -r request || exit 1
        echo '{"words":{"_0":"Open Maps","_1":0,"_2":1.1,"_3":true}}'
        read -r request
        """#
        try voice.launch(URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", helper])
        for _ in 0..<100 where commands.isEmpty && errors.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(commands, ["Open Maps"])
        XCTAssertTrue(errors.isEmpty, errors.description)
    }
}

extension VoiceTests {
    @MainActor func testSpokenStopInterruptsBeforeFinalization() {
        let flow = Flow()
        flow.busy = true
        flow.listening = true
        flow.receivePartial("type the word stop")
        XCTAssertTrue(flow.busy)
        flow.receivePartial("Stop!")
        XCTAssertFalse(flow.busy)
        XCTAssertTrue(flow.listening)
        XCTAssertEqual(flow.response, "Stopped")
        XCTAssertTrue(flow.heard.isEmpty)
        flow.end()
    }
}

extension VoiceTests {
    func testContinuationDisplaysOnlyNewSpeechButSubmitsWholeRequest() {
        var phrase = PhraseWindow()
        phrase.accept("Search Google for", start: 0, end: 1, final: true, now: 1)
        phrase.heard(at: 1)
        XCTAssertNil(phrase.take(at: 3))
        XCTAssertEqual(phrase.partialText, "")
        phrase.accept("trains", start: 3, end: 4, final: true, now: 4)
        XCTAssertEqual(phrase.partialText, "trains")
        XCTAssertEqual(phrase.take(at: 5), "Search Google for trains")
    }
}
