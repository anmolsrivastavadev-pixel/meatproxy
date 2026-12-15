import Foundation

enum PanelFault: Error, LocalizedError {
    case invalid
    var errorDescription: String? { "That panel couldn't be validated. Try a simpler request." }
}

struct Tile: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case calendar, form, choices, slider, toggle, checklist, text, line, bar, area, donut, table, code, group, progress, timeline, comparison, accordion
        case timer, calculator, performance, controls
    }
    let kind: Kind
    var title: String?
    var items: [String]?
    var values: [Double]?
    var children: [Tile]?

    static func parse(_ line: String) throws -> Tile {
        guard line.utf8.count <= 16384,
              let obj = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String:Any]
        else { throw PanelFault.invalid }
        var left = 24
        func check(_ node: [String:Any], level: Int) throws {
            left -= 1
            guard level <= 3, left >= 0,
                  Set(node.keys).isSubset(of: ["kind","title","items","values","children"]),
                  let k = node["kind"] as? String, let kind = Kind(rawValue:k),
                  ![.timer,.calculator,.performance,.controls].contains(kind),
                  (node["title"] as? String ?? "").count <= 160,
                  (node["items"] as? [String] ?? []).count <= 64 else { throw PanelFault.invalid }
            if kind == .group {
                guard let kids = node["children"] as? [[String:Any]], !kids.isEmpty else { throw PanelFault.invalid }
                for child in kids { try check(child, level: level+1) }
            } else {
                guard node["children"] == nil, let lines = node["items"] as? [String], !lines.isEmpty else { throw PanelFault.invalid }
                if kind == .choices && lines.count > 5 { throw PanelFault.invalid }
                if [.line,.bar,.area,.donut,.progress].contains(kind) {
                    guard let numbers = node["values"] as? [Double], numbers.count == lines.count,
                          numbers.allSatisfy({ $0.isFinite && abs($0) < 1e12 }),
                          kind != .donut || (numbers.allSatisfy { $0 >= 0 } && numbers.contains { $0 > 0 }),
                          kind != .progress || numbers.allSatisfy({ (0...1).contains($0) })
                    else { throw PanelFault.invalid }
                } else if node["values"] != nil { throw PanelFault.invalid }
            }
        }
        try check(obj, level: 0)
        return try JSONDecoder().decode(Tile.self, from: Data(line.utf8))
    }
}

struct PanelStream {
    private var pending = ""
    private var size = 0
    private var count = 0
    mutating func feed(_ delta: String) throws -> [Tile] {
        try Task.checkCancellation()
        size += delta.utf8.count
        guard size <= 65536 else { throw PanelFault.invalid }
        pending += delta
        var result = [Tile]()
        while let index = pending.firstIndex(where: { $0.isNewline }) {
            let line = pending[..<index].trimmingCharacters(in: .whitespaces)
            pending.removeSubrange(...index)
            if line.isEmpty { continue }
            count += 1
            guard count <= 12 else { throw PanelFault.invalid }
            result.append(try Tile.parse(line))
        }
        return result
    }
}

enum PanelIntent: Equatable {
    case local(Tile.Kind), clock(Int), pause, resume, reset, adjust(Int), generate, dismiss
    static func route(_ input: String, active: Tile.Kind?) -> Self? {
        let s = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if ["close widget","dismiss panel"].contains(s) { return .dismiss }
        if active == .timer {
            if ["pause","pause timer","pause the timer"].contains(s) { return .pause }
            if ["resume","resume timer","continue timer"].contains(s) { return .resume }
            if ["reset","restart timer","reset timer"].contains(s) { return .reset }
        }
        // Explicit UI requests go through the text-only review even when their
        // subject is also the name of a local panel.
        if s.hasPrefix("ui ") { return .generate }
        if let clock = timerIntent(s, active: active == .timer) { return clock }
        if s == "calculator" || s.wholeMatch(of: #/(?:build|show|create|make)(?: me)?(?: a| the)? calculator/#) != nil {
            return .local(.calculator)
        }
        if ["control my mac","mac controls","show controls","control centre","control center"].contains(s) { return .local(.controls) }
        if ["system monitor","system performance","show cpu usage","system dashboard"].contains(s)
            || s.wholeMatch(of: #/(?:show (?:me )?)?(?:my |the )?mac(?:['’]s)? performance(?: panel)?/#) != nil {
            return .local(.performance)
        }
        if s.hasPrefix("compare ") || s.hasPrefix("explain ") {
            let desktop = #/\b(?:screen|tabs?|windows?|selected|selection|highlighted|visible|on-screen|open documents?)\b/#
            return s.contains(desktop) ? nil : .generate
        }
        if ["build a dashboard","show a chart","make a checklist","create a checklist"].contains(where:s.hasPrefix) { return .generate }
        if let active, ![.timer,.calculator,.performance,.controls].contains(active),
           ["add ","change ","make it ","show it ","turn it ","expand "].contains(where:s.hasPrefix) { return .generate }
        return nil
    }

    private static func timerIntent(_ command: String, active: Bool) -> Self? {
        guard let span = command.firstMatch(of: #/\b([0-9]{1,5})[ -]?(hour|hr|minute|min|second|sec|h|m|s)s?\b/#),
              let amount = Int(span.1), amount > 0 else { return nil }
        let seconds = amount * (span.2.first == "h" ? 3600 : span.2.first == "m" ? 60 : 1)
        guard seconds <= 86400 else { return nil }
        let request = command.replacingCharacters(in: span.range, with: "#")
        if active && ["add #", "add # to the timer"].contains(request) { return .adjust(seconds) }
        if active && request == "make it #" { return .clock(seconds) }
        let pattern = #/(?:please )?(?:(?:set|create|start|make)(?: me)? )?(?:(?:a|the) )?(?:# timer|timer (?:for )?#)/#
        return request.wholeMatch(of: pattern) == nil ? nil : .clock(seconds)
    }
}

protocol PanelProvider: AnyObject {
    @MainActor func panels(_ prompt: String, receive: @escaping (String) -> Void) async throws -> String
}
