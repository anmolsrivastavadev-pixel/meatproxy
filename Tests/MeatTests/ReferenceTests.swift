import XCTest
@testable import Meat

final class ReferenceTests: XCTestCase {
    // Measured with Volo 1.2.1 on synthetic utterances. Columns are transcript,
    // Google query, lead, incomplete, silence (seconds), stop and correction.
    @MainActor func testVoiceReference() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/VoiceReference.tsv")
        let rows = try String(contentsOf: fixture, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(rows.count, 393)
        for row in rows {
            let f = row.components(separatedBy: "\t")
            guard f.count == 7, let pause = Double(f[4]) else { return XCTFail(String(row)) }
            let q = f[0]
            var window = PhraseWindow()
            window.accept(q, start: 0, end: 1, final: true, now: 1)
            window.heard(at: 1)
            let lead = window.firstNavigation()
            let action: String
            switch lead {
            case .app(let name): action = "Open " + (QuickCommand.aliases[name.lowercased()] ?? name)
            case .tab: action = "Press cmd+t"
            default: action = lead?.command ?? "-"
            }
            XCTAssertEqual(action.lowercased(), f[2].lowercased(), "lead: " + q)
            let rest = lead?.remaining(q) ?? q
            var query = "-"
            if case .search(_, let term) = QuickCommand.parse(rest) { query = term }
            XCTAssertEqual(query, f[1], "query: " + q)
            XCTAssertEqual(Flow.isStop(q), f[5] == "true", "stop: " + q)
            XCTAssertEqual(Flow.corrected(q).lowercased(), f[6].lowercased(), "correction: " + q)
            XCTAssertNil(window.take(at: 1 + pause - 0.001), "early: " + q)
            XCTAssertFalse(window.awaitingContinuation, q)
            let result = window.take(at: 1 + pause + 0.001)
            XCTAssertEqual(window.awaitingContinuation, f[3] == "true", q)
            XCTAssertEqual(result, f[3] == "true" ? nil : q, "late: " + q)
        }
    }
}

extension ReferenceTests {
    @MainActor func testExtendedSpeechBoundaries() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/SpeechBoundaries.tsv")
        let rows = try String(contentsOf: path, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(rows.count, 1469)
        for row in rows {
            let parts = row.components(separatedBy: "\t")
            guard parts.count == 5, let pause = Double(parts[2]) else { return XCTFail("Malformed speech fixture") }
            let text = parts[0]
            var window = PhraseWindow()
            window.accept(text, start: 0, end: 1, final: true, now: 1)
            window.heard(at: 1)
            XCTAssertEqual(window.firstNavigation()?.feedback ?? "-", parts[1], "lead " + text)
            XCTAssertEqual(Flow.isStop(text), parts[3] == "true", "stop " + text)
            XCTAssertEqual(Flow.corrected(text).lowercased(), parts[4].lowercased(), "correction " + text)
            var before = window
            XCTAssertTrue(before.take(at: 1 + pause - 0.001) == nil && !before.awaitingContinuation, "early " + text)
            let output = window.take(at: 1 + pause + 0.001)
            XCTAssertTrue(pause == 1.65 ? window.awaitingContinuation && output == nil : output == text, "late " + text)
        }
    }
}
