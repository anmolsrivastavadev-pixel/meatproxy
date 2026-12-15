import XCTest
@testable import Meat

final class ShortcutTests: XCTestCase {
    func testSimpleIntents() {
        XCTAssertEqual(Shortcut.parse("Open a new tab."), .tab)
        XCTAssertEqual(Shortcut.parse("freccia sinistra"), .arrow("left"))
        XCTAssertEqual(QuickCommand.parse("Go to Google Drive"), .open("Google Drive"))
        XCTAssertEqual(QuickCommand.parse("Scorri in alto"), .scroll(560))
        XCTAssertNil(Shortcut.parse("Play the first video and comment"))
    }

    @MainActor func testSpeechCorrection() {
        XCTAssertTrue(Flow.isStop("no, stop!"))
        XCTAssertTrue(Flow.isStop("interrompi"))
        XCTAssertFalse(Flow.isStop("open bus stop"))
        XCTAssertEqual(Flow.corrected("Open Safari, actually Chrome"), "open Chrome")
        XCTAssertEqual(Flow.corrected("Type no, actually yes"),"Type no, actually yes")
        var phrase = PhraseWindow()
        phrase.accept("Open Safari and wait for me", start: 0, end: 1, final: false, now: 1)
        XCTAssertNil(phrase.firstNavigation())
    }

    @MainActor func testCancellationBeforeExecution() {
        let flow = Flow()
        flow.signedIn = true
        flow.draft = "new tab"
        flow.send()
        XCTAssertTrue(flow.busy)
        flow.draft = "cancel"
        flow.send()
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.response,"Stopped")
        flow.escape(at: 4)
        XCTAssertEqual(flow.response,"")
    }
}
