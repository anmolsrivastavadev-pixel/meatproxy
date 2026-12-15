import AppKit
import ApplicationServices

enum Shortcut: Equatable {
    case tab
    case arrow(String)
    case youtubeSearch(String)
    case youtubeVideo(Int)
    case playback(Bool)

    static func parse(_ input: String) -> Self? {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        switch key {
        case "new tab", "open new tab", "open a new tab", "nuova scheda", "apri una nuova scheda": return .tab
        case "left arrow", "freccia sinistra": return .arrow("left")
        case "right arrow", "freccia destra": return .arrow("right")
        case "up arrow", "freccia su": return .arrow("up")
        case "down arrow", "freccia giù": return .arrow("down")
        case "play video","play the video","resume video","resume the video","resume youtube","play this video","riprendi il video": return .playback(true)
        case "pause youtube","pause video","pause the video","pause this video","metti in pausa il video": return .playback(false)
        default: break
        }
        for prefix in ["search youtube for ", "open youtube and search for ", "open youtube and search ", "cerca su youtube "] where key.hasPrefix(prefix) {
            let query = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return query.isEmpty || QuickCommand.hasFollowup(query) ? nil : .youtubeSearch(query)
        }
        let selection = key.replacingOccurrences(of: "open youtube and ", with: "", options: .anchored)
        for (number, word) in ["first","second","third","fourth","fifth"].enumerated() {
            if ["play the \(word) video", "play the \(word) video on youtube", "open the \(word) video",
                "play \(word) video", "play the \(word) youtube video"].contains(selection) {
                return .youtubeVideo(number)
            }
        }
        return nil
    }

    static func searchURL(_ query: String) -> URL? {
        var parts = URLComponents(string: "https://www.youtube.com/results")
        parts?.queryItems = [URLQueryItem(name: "search_query", value: query)]
        let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = encoded
        return parts?.url
    }

    static func youtube(_ url: URL) -> Bool {
        url.scheme == "https" && ["youtube.com","www.youtube.com","m.youtube.com"].contains(url.host?.lowercased() ?? "")
    }

    static func watchID(_ url: URL) -> String? {
        guard youtube(url), url.path == "/watch",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value,
              id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return id
    }
}

// Read only the focused browser window. Never press a generic page button or use an unverified URL.
@MainActor struct VideoControls {
    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }
    private static func url(_ item: AXUIElement) -> URL? {
        let raw = attribute(item, kAXURLAttribute)
        return raw as? URL ?? (raw as? String).flatMap(URL.init(string:))
    }
    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    static func run(_ shortcut: Shortcut, app: NSRunningApplication) async throws -> String? {
        guard AXIsProcessTrusted(), let bundle = app.bundleIdentifier,
              ["com.google.Chrome","com.apple.Safari","company.thebrowser.Browser","org.mozilla.firefox",
               "com.brave.Browser","com.microsoft.edgemac"].contains(bundle) else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.18)
        guard let raw = attribute(ax,kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let window = raw as! AXUIElement
        var stack = [window]
        var page: AXUIElement?
        var visited = 0
        var ids = Set<String>()
        let start = ContinuousClock.now
        while let node = stack.popLast(), visited < 2000, ContinuousClock.now - start < .seconds(2) {
            visited += 1
            if visited % 15 == 0 { await Task.yield() }
            try Task.checkCancellation()
            guard app.isActive else { throw CancellationError() }
            let role = attribute(node,kAXRoleAttribute) as? String
            if role == "AXWebArea" {
                guard page == nil, let current = url(node), Shortcut.youtube(current) else { continue }
                page = node
                stack.removeAll()
            } else if page != nil {
                switch shortcut {
                case .youtubeVideo(let index) where role == "AXLink":
                    if let href = url(node), let id = Shortcut.watchID(href), ids.insert(id).inserted,
                       ids.count == index + 1, let watch = URL(string: "https://www.youtube.com/watch?v=" + id) {
                        try Task.checkCancellation()
                        guard app.isActive, let browser = app.bundleURL else { throw CancellationError() }
                        _ = try await NSWorkspace.shared.open([watch], withApplicationAt: browser, configuration: .init())
                        return "Opened YouTube video \(index + 1)"
                    }
                case .playback(let play) where role == kAXButtonRole:
                    let label = (attribute(node,kAXTitleAttribute) as? String ?? attribute(node,kAXDescriptionAttribute) as? String ?? "").lowercased()
                    guard ["play (k)","pause (k)","riproduci (k)","pausa (k)"].contains(label) else { continue }
                    let paused = label == "play (k)" || label == "riproduci (k)"
                    if play != paused { return play ? "Already playing" : "Already paused" }
                    try Task.checkCancellation()
                    guard app.isActive else { throw CancellationError() }
                    if AXUIElementPerformAction(node,kAXPressAction as CFString) == .success {
                        return play ? "Resumed video" : "Paused video"
                    }
                    return nil
                default: break
                }
            }
            stack.append(contentsOf: children(node).reversed())
        }
        return nil
    }
}
