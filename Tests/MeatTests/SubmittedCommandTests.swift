import XCTest
@testable import Meat

final class SubmittedCommandTests: XCTestCase {
    // Typed routes measured against Volo 1.2.1 without opening apps or starting inference.
    func testTypedRoutes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/SubmittedCommands.tsv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(rows.count, 987)
        for line in rows {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 2 else { return XCTFail("Invalid route fixture") }
            let input = parts[0]
            let result = describe(input, typed: true)
            XCTAssertEqual(result, parts[1], input)
        }
    }
}

extension SubmittedCommandTests {
    @MainActor func testCompletedSpeechRoutes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/SpokenDispatch.tsv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(rows.count, 1724)
        for row in rows {
            let fields = row.components(separatedBy: "\t")
            guard fields.count == 2 else { return XCTFail("Malformed dispatch fixture") }
            let text = fields[0]
            let lead = NavigationLead.split(text)?.0
            let final = Flow.corrected(text)
            let command = lead?.remaining(final) ?? final
            let result = describe(command, typed: false)
            XCTAssertEqual(result, fields[1], text)
        }
    }

    private func describe(_ command: String, typed: Bool) -> String {
        XCTAssertNil(PanelIntent.route(command, active: nil), command)
        let result: String
        switch Shortcut.parse(command, typed: typed) {
        case .tab: result = NavigationLead.tab.feedback
        case .arrow(let key): result = "Press " + key
        case nil:
            switch QuickCommand.dispatch(command, typed: typed) {
            case .open(let app): result = NavigationLead.app(app).feedback
            case .scroll(let offset): result = NavigationLead.scroll(offset).feedback
            case .locate(let name, let click): result = (click ? "click " : "mark ") + name
            case .search(let browser, let query):
                let id = ["chrome":"com.google.Chrome", "google chrome":"com.google.Chrome",
                          "safari":"com.apple.Safari"][browser?.lowercased() ?? ""] ?? ""
                result = id + "search " + query
            case nil: result = "visual"
            }
        }
        return result
    }
}

extension SubmittedCommandTests {
    @MainActor func testGoogleAsFirstWordOfSpokenSearchTerm() {
        for (prefix, browser) in [("Apri Safari e cerca ", "Safari"), ("Open Chrome and search ", "Chrome")] {
            for term in ["Google Maps", "Google Earth!", "google", "Google Photos?"] {
                let request = prefix + term
                let lead = NavigationLead.split(request)?.0
                XCTAssertEqual(lead?.remaining(request), request)
                XCTAssertEqual(QuickCommand.dispatch(request, typed: false), .search(browser, term))
                XCTAssertNil(QuickCommand.dispatch(request, typed: true))
            }
        }
        XCTAssertNil(QuickCommand.dispatch("Open Safari and search Google Maps then click home", typed: false))
    }
}
