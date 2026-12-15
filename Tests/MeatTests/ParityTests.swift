import XCTest
@testable import Meat

final class ParityTests: XCTestCase {
    func testCompoundCommandsStayIntact() {
        for text in ["Search Google for hotels and click first", "Cerca su Google voli e poi apri il primo",
                     "Apri Google e cerca", "click Save and then close", "apri Terminale"] {
            XCTAssertNil(QuickCommand.parse(text), text)
        }
        XCTAssertEqual(QuickCommand.parse("search cats on Google"), .search(nil, "cats"))
        XCTAssertEqual(QuickCommand.parse("cercami C++ su Google"), .search(nil, "C++"))
        XCTAssertEqual(QuickCommand.parse("Apri Google e cerca su Google Parigi"), .search(nil, "Parigi"))
        XCTAssertEqual(QuickCommand.parse("search Google for rock and roll"), .search(nil, "rock and roll"))
    }

    func testSpokenBrowserSequence() {
        var stream = PhraseWindow()
        stream.accept("Open Safari and then", start: 0, end: 1, final: true, now: 1)
        XCTAssertEqual(stream.firstNavigation(), .app("Safari"))
        XCTAssertNil(stream.take(at: 2))
        stream.accept("search Google for cities in Italy", start: 1, end: 3, final: true, now: 3)
        XCTAssertNil(stream.firstNavigation())
        XCTAssertEqual(stream.take(at: 4).flatMap(QuickCommand.parse), .search("Safari", "cities in Italy"))
        stream.accept("Scroll down", start: 3, end: 4, final: true, now: 5)
        XCTAssertEqual(stream.take(at: 5.4).flatMap(QuickCommand.parse), .scroll(-560))
        XCTAssertEqual(QuickCommand.parse("Search for C++ on Google"), .search(nil, "C++"))
        XCTAssertNil(Shortcut.parse("Search YouTube for jazz and play the first video"))
        XCTAssertNil(QuickCommand.parse("Search YouTube for jazz and play the first video"))
    }

    func testQuotedTargets() {
        XCTAssertEqual(QuickCommand.parse("Clicca su «Salva»"), .locate("Salva", click: true))
        XCTAssertEqual(QuickCommand.parse("mostrami dove si trova “Nome utente”"), .locate("Nome utente", click: false))
    }

    func testSpeechBoundaries() {
        func phrase(_ text: String) -> PhraseWindow {
            var result = PhraseWindow()
            result.accept(text, start: 0, end: 1, final: false, now: 1)
            result.heard(at: 1)
            return result
        }
        var fast = phrase("Open Safari")
        XCTAssertEqual(fast.take(at: 1.4), "Open Safari")
        var talking = phrase("search for tickets")
        talking.heard(at: 4)
        XCTAssertNil(talking.take(at: 4.1))
        var partial = phrase("apri Safari e cerca su")
        XCTAssertNil(partial.take(at: 3))
        var unknown = phrase("open mystery and search")
        XCTAssertNil(unknown.firstNavigation())
        var scroll = phrase("scorri su")
        XCTAssertEqual(scroll.take(at: 1.4), "scorri su")
    }
}

@MainActor private final class PlaybackScreen: OperatorScreen {
    var events: [String] = []
    var loseFocus = false
    func capture() async throws -> Snapshot {
        Snapshot(jpeg: Data(), width: 32, height: 32, app: "Test",
                 bounds: CGRect(x: 0, y: 0, width: 32, height: 32))
    }
    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        if loseFocus && events.count == 1 { throw FocusChanged() }
        events.append(step.op)
    }
}

extension ParityTests {
    @MainActor func testFocusChangeDropsRemainingSteps() async throws {
        let screen = PlaybackScreen()
        screen.loseFocus = true
        let reply = try await OperatorClient().drive(screen, status: { _ in }) { snapshot, turn in
            if turn == 0 {
                return DesktopPlan(actions: [.init(op: "click", x: 4, y: 4),
                                              .init(op: "type", text: "hello")], message: "Enter text")
            }
            XCTAssertTrue(snapshot.feedback.contains("Completed actions: 1"))
            return DesktopPlan(actions: [], message: "Stopped")
        }
        XCTAssertEqual(reply, "Stopped")
        XCTAssertEqual(screen.events, ["click"])
    }

    @MainActor func testNoPartialExecutionOfInvalidPlan() async throws {
        let screen = PlaybackScreen()
        let invalid: [DesktopStep] = [.init(op: "wait", amount: 2001), .init(op: "type", text: "a\nb"),
            .init(op: "drag", x: 2, y: 2, toX: 32, toY: 3), .init(op: "key", key: "q", modifiers: ["cmd"]),
            .init(op: "open", text: "Safari"), .init(op: "scroll", x: 2, y: 2, amount: 0)]
        for step in invalid {
            do {
                _ = try await OperatorClient().drive(screen, status: { _ in }) { _, _ in
                    DesktopPlan(actions: [.init(op: "click", x: 1, y: 2), step], message: "Test")
                }
                XCTFail("Invalid batch accepted")
            } catch { XCTAssertTrue(screen.events.isEmpty) }
        }
        let frame = try await screen.capture()
        XCTAssertNoThrow(try DesktopPlan(actions: [.init(op: "open", text: "Safari")], message: "Open").validate(in: frame))
        XCTAssertThrowsError(try DesktopPlan(actions: [.init(op: "open", text: "Terminal")], message: "Open").validate(in: frame))
    }
}

extension ParityTests {
    @MainActor func testModelLaunchNames() async throws {
        let frame = try await PlaybackScreen().capture()
        func check(_ name: String) throws {
            try DesktopPlan(actions: [.init(op: "open", text: name)], message: "").validate(in: frame)
        }
        for name in ["Discord", "Photo Booth", "My Independent App", String(repeating: "a", count: 70)] {
            XCTAssertNoThrow(try check(name), name)
        }
        for name in ["", " ", ".", "../Discord", "https://example.org", "file:foo", "a\nb", String(repeating: "a", count: 71)] {
            XCTAssertThrowsError(try check(name), name)
        }
    }
}
