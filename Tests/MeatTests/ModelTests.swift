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
