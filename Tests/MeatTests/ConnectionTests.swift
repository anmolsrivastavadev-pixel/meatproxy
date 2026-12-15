import Foundation
import XCTest
@testable import Meat

final class ConnectionTests: XCTestCase {
    @MainActor func testUnexpectedExitReturnsToSetupAndReconnects() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_CODEX"] == "1" else {
            throw XCTSkip("Requires a signed-in Codex helper")
        }
        let flow = Flow()
        defer { flow.shutdown() }
        var visits = 0
        flow.showSetup = { visits += 1 }
        func connect() async throws {
            flow.connect()
            for _ in 0..<300 where flow.checking { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertTrue(flow.signedIn)
        }
        try await connect()
        // Only stop the private process created by this test's own client.
        let bridge = try XCTUnwrap(Mirror(reflecting: flow.client).descendant("server"))
        let helper = try XCTUnwrap(Mirror(reflecting: bridge).descendant("child") as? Process)
        XCTAssertTrue(helper.isRunning)
        flow.busy = true
        helper.terminate()
        for _ in 0..<100 where visits == 0 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(helper.isRunning)
        XCTAssertEqual(visits, 1)
        XCTAssertFalse(flow.signedIn)
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.accountInfo, "Connection lost. Try again.")
        XCTAssertTrue(flow.models.isEmpty)
        try await connect()
        XCTAssertFalse(flow.models.isEmpty)
        flow.shutdown()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(visits, 1, "Intentional shutdown must not reopen setup")
    }
}

@MainActor private final class ObservationFixture: OperatorScreen {
    var captures = 0
    func capture() async throws -> Snapshot {
        captures += 1
        throw CancellationError()
    }
    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        XCTFail("No input should be dispatched")
    }
}

extension ConnectionTests {
    @MainActor func testScreenAccessForObservation() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_CODEX"] == "1" else {
            throw XCTSkip("Requires a signed-in Codex helper")
        }
        let fixture = ObservationFixture()
        let flow = Flow(screen: fixture)
        defer { flow.shutdown() }
        flow.signedIn = try await flow.client.connect()
        for allowed in [false, true] {
            flow.updateAccess(screen: allowed, control: false)
            flow.draft = "What is on this screen?"
            flow.send()
            for _ in 0..<200 where flow.busy { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertFalse(flow.busy)
            XCTAssertEqual(fixture.captures, allowed ? 1 : 0)
        }
    }
}
