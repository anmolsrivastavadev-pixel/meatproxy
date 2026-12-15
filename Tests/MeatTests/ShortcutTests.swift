import XCTest
@testable import Meat

final class ShortcutTests: XCTestCase {
    func testSimpleIntents() {
        XCTAssertEqual(Shortcut.parse("Open a new tab."), .tab)
        XCTAssertEqual(Shortcut.parse("freccia sinistra"), .arrow("left"))
        XCTAssertEqual(QuickCommand.parse("Go to Google Drive"), .open("Google Drive"))
        XCTAssertEqual(QuickCommand.parse("Scorri in alto"), .scroll(560))
        XCTAssertEqual(Shortcut.parse("Pause the video!"), .playback(false))
        XCTAssertEqual(Shortcut.parse("Play the first video on YouTube"), .youtubeVideo(0))
        XCTAssertEqual(Shortcut.parse("Open YouTube and play the first video"), .youtubeVideo(0))
        XCTAssertEqual(Shortcut.parse("play the third video"), .youtubeVideo(2))
        XCTAssertNil(Shortcut.parse("Play the first video and comment"))
    }

    func testYouTubeURLHandling() throws {
        let query = "C++ & You #1?"
        XCTAssertEqual(Shortcut.parse("Open YouTube and search for " + query), .youtubeSearch(query))
        let url = try XCTUnwrap(Shortcut.searchURL(query))
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,query)
        XCTAssertEqual(Shortcut.watchID(URL(string:"https://www.youtube.com/watch?v=a-bcD_12345&t=23")!), "a-bcD_12345")
        for path in ["https://youtube.com.example.org/watch?v=a-bcD_12345", "https://youtube.com/redirect?v=a-bcD_12345","https://youtube.com/watch?v=bad"] {
            XCTAssertNil(Shortcut.watchID(URL(string: path)!))
        }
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
