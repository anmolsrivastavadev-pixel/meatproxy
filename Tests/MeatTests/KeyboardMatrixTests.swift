import XCTest
@testable import Meat

final class KeyboardMatrixTests: XCTestCase {
    func testKeyboardPolicy() {
        let frame = Snapshot(jpeg: Data(), width: 640, height: 480, app: "Fixture")
        let expected: [String: [String]] = [
            "": ["up", "down", "left", "right", "tab", "return", "space", "escape", "pageup", "pagedown", "backspace"],
            "cmd+": ["a", "b", "f", "g", "i", "l", "n", "o", "r", "s", "t", "u", "z", "[", "]", "up", "down", "left", "right"],
            "shift+": ["up", "down", "left", "right", "tab", "return"],
            "cmd+shift+": ["n", "s", "z"],
            "option+": [],
            "ctrl+": [],
        ]
        let keys = Array("abcdefghijklmnopqrstuvwxyz0123456789[]").map(String.init) + ["up","down","left","right","tab","return","space","escape","pageup","pagedown","backspace","delete","home","end"]
        for (prefix, accepted) in expected {
            let modifiers = prefix.split(separator: "+").map(String.init)
            let actual = keys.filter { key in
                let step = DesktopStep(op: "key", key: key, modifiers: modifiers)
                return (try? DesktopPlan(actions: [step], message: "").validate(in: frame)) != nil
            }
            XCTAssertEqual(actual, accepted, prefix)
        }
    }
}
