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
