import XCTest
@testable import Meat

final class ModelTests: XCTestCase {
    func testAccountSpeedChoices() throws {
        let record: [String: Any] = ["model": "demo", "inputModalities": ["text", "image"],
            "serviceTiers": [["id":"ultrafast"], ["id":"unknown"], ["id":"priority"]]]
        let model = try XCTUnwrap(VisualModel(record))
        XCTAssertEqual(model.speeds, ["default", "priority", "ultrafast"])
        XCTAssertEqual(model.tier("fast"), "priority")
        XCTAssertEqual(model.tier("ultrafast"), "ultrafast")
        XCTAssertEqual(model.tier("unknown"), "default")
        XCTAssertNil(VisualModel(["model": "text", "inputModalities": ["text"]]))
    }

    func testFallbackAndExplicitModel() throws {
        let a = try XCTUnwrap(VisualModel(["model": "first", "inputModalities": ["image"]]))
        let b = try XCTUnwrap(VisualModel(["model": "gpt-6.2-sol", "inputModalities": ["image"]]))
        XCTAssertEqual(VisualModel.select([a,b], preferred: ""), b)
        XCTAssertEqual(VisualModel.select([a,b], preferred: "first"), a)
        XCTAssertEqual(VisualModel.select([a], preferred: ""), a)
        XCTAssertNil(VisualModel.select([a], preferred: "missing"))
        XCTAssertEqual(a.tier("ultrafast"), "default")
    }
}

extension ModelTests {
    func testSpeedFallbackDoesNotReactivateAfterReconnect() throws {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let standard = try XCTUnwrap(VisualModel(["model": "a", "inputModalities": ["image"]]))
        let fast = try XCTUnwrap(VisualModel(["model": "b", "inputModalities": ["image"],
                                            "serviceTiers": [["id":"priority"]]]))
        prefs.set("priority", forKey: "speed")
        VisualModel.reconcileSpeed([], preferences: prefs)
        XCTAssertEqual(prefs.string(forKey: "speed"), "priority")
        VisualModel.reconcileSpeed([fast], preferences: prefs)
        XCTAssertEqual(prefs.string(forKey: "speed"), "priority")
        VisualModel.reconcileSpeed([standard], preferences: prefs)
        VisualModel.reconcileSpeed([fast], preferences: prefs)
        XCTAssertEqual(prefs.string(forKey: "speed"), "default")
        prefs.set("fast", forKey: "speed")
        prefs.set("b", forKey: "model")
        VisualModel.reconcileSpeed([standard, fast], preferences: prefs)
        XCTAssertEqual(prefs.string(forKey: "speed"), "priority")
    }

    @MainActor func testAccountClearsRetiredTier() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_CODEX"] == "1" else {
            throw XCTSkip("Requires account model list.")
        }
        let preferences = UserDefaults.standard
        let saved = preferences.object(forKey: "speed")
        defer { preferences.set(saved, forKey: "speed") }
        preferences.set("removed-test-tier", forKey: "speed")
        let flow = Flow()
        defer { flow.shutdown() }
        flow.connect()
        for _ in 0..<300 where flow.checking { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(flow.signedIn)
        let chosen = try XCTUnwrap(VisualModel.select(flow.models, preferred: ""))
        print("MODEL", chosen.id, chosen.speeds)
        XCTAssertEqual(preferences.string(forKey: "speed"), "default")
    }
}
