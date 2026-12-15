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
