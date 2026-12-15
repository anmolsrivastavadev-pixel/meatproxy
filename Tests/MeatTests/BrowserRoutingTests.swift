import XCTest
@testable import Meat

final class BrowserRoutingTests: XCTestCase {
    func testBrowserSurvivesSpeechConnectors() {
        let examples = [
            ("Open Safari, and then search for Rome", "Safari", "Rome"),
            ("open safari then search google for London", "safari", "London"),
            ("go to Chrome and search for pizza", "Chrome", "pizza"),
            ("apri safari poi cerca Roma", "safari", "Roma"),
            ("Open Safari and search for pizza on google", "Safari", "pizza"),
            ("open google chrome and search Google for C++", "google chrome", "C++")
        ]
        for (input, browser, query) in examples {
            let lead = NavigationLead.split(input)?.0
            XCTAssertEqual(lead, .app(browser))
            XCTAssertEqual(QuickCommand.parse(lead?.remaining(input) ?? input), .search(browser, query), input)
            XCTAssertEqual(QuickCommand.parse(input), .search(browser, query), input)
        }
    }

    func testPendingCommandCannotLaunchASecondAction() {
        XCTAssertNil(QuickCommand.parse("open safari then search for"))
        XCTAssertNil(QuickCommand.parse("open safari then search for tea and read the first result"))
        XCTAssertNil(QuickCommand.parse("open safari then search Google for flights to"))
        XCTAssertNil(QuickCommand.parse("open safari then search for tea actually coffee"))
    }
}

extension BrowserRoutingTests {
    @MainActor func testVisualFallbackForNonShortcuts() async throws {
        let desktop = MacDesktop()
        for command in ["Open Monkeytype", "Visit example.org", "Open Discord", "Install GarageBand",
                        "Open GitHub", "Open Reddit", "Open Netflix", "Open LinkedIn"] {
            let result = try await desktop.local(command)
            XCTAssertNil(result, command)
        }
        XCTAssertNotNil(desktop.application("TextEdit"))
        XCTAssertNil(desktop.application("../TextEdit"))
        if FileManager.default.fileExists(atPath: "/Applications/Discord.app") {
            let url = try XCTUnwrap(desktop.application("Discord"))
            XCTAssertEqual(Bundle(url: url)?.bundleIdentifier, "com.hnc.Discord")
        }
    }
}

extension BrowserRoutingTests {
    func testVideoRequestsUseVisualPlannerAfterEarlyLaunch() {
        XCTAssertEqual(QuickCommand.parse("Open YouTube"), .open("YouTube"))
        for request in ["Play the first video", "Pause the video", "Search YouTube for piano lessons",
                        "Play the third video", "Cerca su YouTube musica", "Riprendi il video"] {
            XCTAssertNil(Shortcut.parse(request), request)
            XCTAssertNil(QuickCommand.parse(request), request)
        }
        for tail in ["play the first video", "search for jazz"] {
            let words = "Open YouTube and " + tail
            let lead = NavigationLead.split(words)?.0
            XCTAssertEqual(lead, .app("YouTube"))
            XCTAssertEqual(lead?.remaining(words), tail)
        }
    }
}
