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
    @MainActor func testLiveMonkeytype() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_SITE"] == "1" else {
            throw XCTSkip("Set MEATPROXY_CHECK_SITE=1 to open Monkeytype in your default browser.")
        }
        let result = try await MacDesktop().local("Open Monkeytype")
        XCTAssertEqual(result, "Opened monkeytype.com")
    }
}

extension BrowserRoutingTests {
    @MainActor func testDestinations() throws {
        let desktop = MacDesktop()
        XCTAssertEqual(desktop.destination("Open Monkey Type."), .website(URL(string: "https://monkeytype.com")!))
        XCTAssertEqual(desktop.destination("Visit example.org/Test?q=A"), .website(URL(string: "https://example.org/Test?q=A")!))
        XCTAssertEqual(desktop.destination("Open https://example.org"), .website(URL(string: "https://example.org")!))
        XCTAssertEqual(desktop.destination("Open TextEdit"), .application("TextEdit"))
        if FileManager.default.fileExists(atPath: "/Applications/Discord.app") {
            XCTAssertEqual(desktop.destination("Open Discord"), .application("Discord"))
        }
        guard case .store(let url) = desktop.destination("Install Example & Test") else { return XCTFail() }
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "Example & Test")
        for input in ["open Terminal", "open file:///tmp/file", "visit https://user@example.com",
                      "open example.org and click Save", "open unknown", "open ../Discord"] {
            XCTAssertNil(desktop.destination(input), input)
        }
    }
}
