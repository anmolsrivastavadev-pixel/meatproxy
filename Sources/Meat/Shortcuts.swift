import Foundation

enum Shortcut: Equatable {
    case tab
    case arrow(String)
    static func parse(_ input: String, typed: Bool = false) -> Self? {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = typed ? line.lowercased() : PhraseWindow.words(in: line).joined(separator: " ").lowercased()
        switch key {
        case "new tab", "open new tab", "open a new tab", "nuova scheda", "apri una nuova scheda": return .tab
        case "left arrow", "freccia sinistra": return .arrow("left")
        case "right arrow", "freccia destra": return .arrow("right")
        case "up arrow", "freccia su": return .arrow("up")
        case "down arrow", "freccia giù": return .arrow("down")
        default: return nil
        }
    }
}
