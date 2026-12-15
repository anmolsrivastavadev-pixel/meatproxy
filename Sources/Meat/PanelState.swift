import SwiftUI
import UserNotifications

struct Keypad {
    var entry = "0"
    var stored: Double?
    var op = ""
    var replace = false
    mutating func hit(_ key: String) {
        if key == "C" { self = Self(); return }
        if "0123456789.".contains(key), key.count == 1 {
            if replace { entry = "0"; replace = false }
            if key == "." && entry.contains(".") || entry.count > 14 { return }
            entry = entry == "0" && key != "." ? key : entry + key
            return
        }
        guard let right = Double(entry) else { return }
        if key == "±" { entry = entry.hasPrefix("-") ? String(entry.dropFirst()) : "-" + entry; return }
        if key == "%" { entry = String(right/100); return }
        guard ["+","−","×","÷","="].contains(key) else { return }
        var result = right
        if let left = stored, !replace || key == "=" {
            switch op {
            case "+": result = left + right
            case "−": result = left - right
            case "×": result = left * right
            case "÷": result = left / right
            default: break
            }
        }
        guard result.isFinite else { self = Self(); entry = "Error"; replace = true; return }
        entry = String(format: "%.12g", result)
        stored = key == "=" ? nil : result
        op = key
        replace = true
    }
}

@MainActor final class Board: ObservableObject {
    @Published var tiles: [Tile] = []
    @Published var pinned = false
    @Published var expanded = false
    @Published var note = ""
    @Published var loading = false
    @Published var until: Date?
    @Published var left = 0
    @Published var duration = 0
    @Published var revision = UUID()
    @Published var pending: String?
    private var last = ""
    private var request = UUID()
    private var job: Task<Void,Never>?
    private let provider: PanelProvider
    private let alarm = "meatproxy.countdown"
    init(_ provider: PanelProvider) { self.provider = provider }
    var active: Tile.Kind? { tiles.first?.kind }
    var visible: Bool { loading || !tiles.isEmpty || !note.isEmpty }
    func seconds(_ now: Date) -> Int { until.map { max(0, Int(ceil($0.timeIntervalSince(now)))) } ?? left }

    func cancel() {
        pending = nil
        request = UUID()
        job?.cancel()
        job = nil
        loading = false
    }
    func clear() {
        cancel()
        if duration > 0 && Bundle.main.bundleURL.pathExtension == "app" { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[alarm]) }
        duration = 0; left = 0; until = nil
        tiles = []; note = ""; pinned = false; expanded = false; last = ""
        revision = UUID()
    }
    private func schedule(_ interval: Int, running: Bool) {
        left = interval
        until = running ? Date().addingTimeInterval(Double(interval)) : nil
        guard Bundle.main.bundleURL.pathExtension == "app" else { note = "Open the app bundle for timer notifications."; return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [alarm])
        guard let target = until else { return }
        Task {
            do {
                let allowed = try await center.requestAuthorization(options: [.alert,.sound])
                guard until == target else { return }
                guard allowed else { note = "Notifications disabled. Keep this timer visible."; return }
                let message = UNMutableNotificationContent()
                message.title = "Time’s up"
                message.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1,target.timeIntervalSinceNow), repeats:false)
                try await center.add(.init(identifier: alarm, content: message, trigger: trigger))
            } catch { if until == target { note = error.localizedDescription } }
        }
    }
    func refresh() {
        if !last.isEmpty { pending = last; note = "Refresh with Codex?" }
        else if active != .timer { revision = UUID() }
    }
    func act(_ intent: PanelIntent, text: String = "") {
        switch intent {
        case .dismiss: clear()
        case .local(let kind):
            guard [.calculator,.performance,.controls].contains(kind) else { return }
            clear(); tiles = [Tile(kind: kind)]
        case .clock(let amount):
            guard (1...86400).contains(amount) else { return }
            clear(); tiles = [Tile(kind:.timer)]; duration = amount; schedule(amount,running:true)
        case .pause: if until != nil { schedule(seconds(Date()), running:false) }
        case .resume: if until == nil && left > 0 { schedule(left,running:true) }
        case .reset: if duration > 0 { schedule(duration,running:false) }
        case .adjust(let n):
            if duration > 0 && n > 0 && n <= 86400-duration {
                duration += n; schedule(seconds(Date())+n,running:until != nil)
            }
        case .generate:
            cancel()
            pending = text
            note = "Send this prompt and previous generated content to Codex? No screenshots."

        }
    }
    func confirm() {
        guard let text = pending else { return }
        let follow = text != last

        cancel()
        var query = text
        if duration > 0 { clear() }
        if follow, !last.isEmpty, let data = try? JSONEncoder().encode(tiles), data.count <= 64000 {
            query = "Existing view: " + String(decoding:data, as: UTF8.self) + "\nRequest: " + text
        }
        last = query
        let id = request
        loading = true; note = "Generating with Codex · Text only"
        let old = tiles
        var parser = PanelStream()
        var partial = [Tile]()
        job = Task { [self] in
            defer { if id == request { loading = false; job = nil } }
            do {
                let full = try await provider.panels(query) { [weak self] chunk in
                    guard let self, request == id else { return }
                    if let next = try? parser.feed(chunk), !next.isEmpty {
                        partial += next
                        tiles = partial
                    }
                }
                try Task.checkCancellation()
                guard id == request else { return }
                var final = PanelStream()
                let checked = try final.feed(full+"\n")
                guard !checked.isEmpty else { throw PanelFault.invalid }
                tiles = checked; note = "Generated by Codex"; revision = UUID()
            } catch {
                guard id == request else { return }
                tiles = old
                note = error.localizedDescription
            }
        }
    }
}
