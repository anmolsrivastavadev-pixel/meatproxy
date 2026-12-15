import XCTest
@testable import Meat

final class ActionLimitsTests: XCTestCase {
    let frame = Snapshot(jpeg: Data(), width: 100, height: 100, app: "Fixture", bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
    func accepts(_ step: DesktopStep) -> Bool {
        (try? DesktopPlan(actions: [step], message: "").validate(in: frame)) != nil
    }

    func testLimits() {
        for n in -2200...2200 {
            XCTAssertEqual(accepts(.init(op: "scroll", x: 1, y: 1, amount: n)), (1...1600).contains(abs(n)))
            XCTAssertEqual(accepts(.init(op: "wait", amount: n)), (1...2000).contains(n))
        }
        for unit in ["a","😀"," ","\t","\n","👩‍💻","é","\u{200B}"] {
            for n in [0,1,100,500,1000,2000,2001,3999,4000,4001,8000] {
                let expected = ["a"," ","é"].contains(unit) ? (1...4000).contains(n) : unit == "😀" && (1...2000).contains(n)
                XCTAssertEqual(accepts(.init(op: "type", text: String(repeating: unit, count: n))), expected)
            }
        }
    }

    @MainActor func testUnresolvableNamesAllowRecoveryWithoutLaunching() async throws {
        for name in ["  Safari  ", " ", ".app", "..", "a\tb", "a\nb"] {
            XCTAssertFalse(accepts(.init(op: "open", text: name)))
            let screen = MacDesktop()
            XCTAssertNil(screen.application(name))

        }
        for name in ["", "Terminal", "a/b", "a:b", String(repeating: "x", count: 71)] {
            XCTAssertFalse(accepts(.init(op: "open", text: name)))
        }
    }
}
