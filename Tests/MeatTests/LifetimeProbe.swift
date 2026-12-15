import AppKit
import XCTest
@testable import Meat

final class LifetimeProbe: XCTestCase {
    @MainActor func testLifetime() async throws {
        _ = NSApplication.shared
        let desktop = MacDesktop()
        let frame = Snapshot(jpeg: Data(), width: 800, height: 600, app: "Fixture",
                             bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
        defer { desktop.clearHighlight() }
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        func marks() -> Int {
            NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible && $0.ignoresMouseEvents }.count
        }
        try await desktop.perform(DesktopStep(op: "mark", x: 130, y: 145, text: "Test A"), in: frame)
        try await Task.sleep(for: .seconds(1))
        try await desktop.perform(DesktopStep(op: "mark", x: 390, y: 145, text: "Test B"), in: frame)
        XCTAssertEqual(marks(), 2)
        try await Task.sleep(for: .seconds(5.5))
        XCTAssertEqual(marks(), 1)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(marks(), 0)
    }
}
