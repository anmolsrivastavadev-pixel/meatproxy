import XCTest
@testable import Meat

final class FocusTests: XCTestCase {
    @MainActor func testActivationWaitIsBoundedAndStopsAtFirstTarget() async throws {
        for delay in [0, 1, 3, 20, 100] {
            var ticks = 0
            var attempts = 0
            try await MacDesktop.awaitFocus(ready: { ticks >= delay }, activate: {
                attempts += 1
            }, pause: { ticks += 1 })
            XCTAssertEqual(attempts, delay == 0 ? 0 : 1)
            XCTAssertEqual(ticks, min(delay, 20))
        }
    }

    @MainActor func testCancellationDuringActivationStopsBeforeInput() async {
        let task = Task { @MainActor in
            try await MacDesktop.awaitFocus(ready: { false }, activate: {}, pause: {
                withUnsafeCurrentTask { $0?.cancel() }
            })
        }
        do {
            try await task.value
            XCTFail("Activation ignored cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}
