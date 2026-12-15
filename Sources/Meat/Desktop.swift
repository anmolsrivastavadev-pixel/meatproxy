import AppKit
import ScreenCaptureKit
import Vision

struct DesktopStep: Codable, Equatable {
    var isPassive: Bool { ["mark", "observe", "wait"].contains(op) }
    var progressLabel: String {
        let point = "\(x ?? 0), \(y ?? 0)"
        let value = text ?? ""
        switch op {
        case "open": return "Open " + value
        case "key": return "Press " + ((modifiers ?? []) + [key ?? ""]).joined(separator: "+")
        case "click": return text.map { "Click “\($0)”" } ?? "Click at " + point
        case "rightClick": return "Right-click at " + point
        case "doubleClick": return "Double-click at " + point
        case "move": return "Move the pointer to " + point
        case "drag": return "Drag from \(point) to \(toX ?? 0), \(toY ?? 0)"
        case "scroll": return (amount ?? 0) > 0 ? "Scroll up" : "Scroll down"
        case "wait": return "Wait \(amount ?? 0) ms"
        case "type": return "Type “\(value)”"
        case "mark": return text ?? "Highlight"
        default: return "Checking the screen"
        }
    }

    var op: String
    var x, y, toX, toY, amount: Int?
    var text, key: String?
    var modifiers: [String]?
}

private struct DesktopError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct LaunchUnavailable: LocalizedError {
    var errorDescription: String? { "The requested app is unavailable." }
}

struct FocusChanged: LocalizedError {
    var errorDescription: String? { "Focus changed repeatedly. Keep the target app in front and retry." }
}

struct Snapshot {
    var feedback = ""
    let jpeg: Data
    let width, height: Int
    let app: String
    var pid: pid_t = -1
    var bounds: CGRect = .zero
    var excluded: [CGRect] = []

    var pixels: CGImage?

    static func captureSize(_ area: CGSize) -> CGSize {
        let ratio = min(1, 1440 / area.width, 1080 / area.height)
        return CGSize(width: max(1, floor(area.width * ratio)), height: max(1, floor(area.height * ratio)))
    }

    func sameDisplay(as other: Snapshot) -> Bool {
        pid == other.pid && app == other.app && bounds == other.bounds &&
            width == other.width && height == other.height && jpeg == other.jpeg
    }

    func point(_ x: Int?, _ y: Int?) throws -> CGPoint {
        guard let x, let y, (0..<width).contains(x), (0..<height).contains(y), !bounds.isEmpty else {
            throw DesktopError("Point outside the captured display.")
        }
        let result = CGPoint(x: bounds.minX + CGFloat(x) * bounds.width / CGFloat(width),
                       y: bounds.minY + CGFloat(y) * bounds.height / CGFloat(height))
        guard !excluded.contains(where: { $0.contains(result) }) else {
            throw DesktopError("Move protected windows away from the target first.")
        }
        return result
    }
}

enum QuickCommand: Equatable {
    case open(String), search(String?, String), scroll(Int), locate(String, click: Bool)

    // The shortcut vocabulary is smaller than the set of installed apps.
    // Keep a failed lookup recoverable without interpreting paths or URLs as app names.
    static func validLaunchRequest(_ name: String) -> Bool {
        (1...70).contains(name.count) && !name.contains("/") && !name.contains(":") &&
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "terminal"
    }

    static func validAppName(_ name: String) -> Bool {
        validLaunchRequest(name) && !name.hasPrefix(".") &&
        name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static let aliases = [
        "calendario": "Calendar", "calcolatrice": "Calculator", "contatti": "Contacts",
        "foto": "Photos", "mappe": "Maps", "messaggi": "Messages", "musica": "Music",
        "note": "Notes", "orologio": "Clock", "promemoria": "Reminders", "anteprima": "Preview",
        "chrome": "Google Chrome", "google.com": "Google", "zoom": "zoom.us"
    ]
    static let launchTargets: Set<String> = Set([
        "safari", "google chrome", "firefox", "arc", "finder", "calculator", "notes", "music",
        "spotify", "google", "youtube", "gmail", "google maps", "google drive", "chatgpt",
        "calendar", "mail", "messages", "maps", "photos", "textedit", "slack", "whatsapp",
        "telegram", "figma", "notion", "contacts", "clock", "reminders", "app store",
        "pages", "numbers", "keynote", "preview", "zoom.us"
    ]).union(aliases.keys)

    static func hasFollowup(_ input: String) -> Bool {
        input.range(of: #"\b(?:then|poi|quindi|instead|actually|invece|anzi|(?:and|e)\s+(?:open|click|select|play|type|scroll|press|close|apri|clicca|seleziona|scrivi|scorri|premi|chiudi|send|save|show|tell|copy|go|read|write|summarize|find|choose|search|download|share|book|buy|pay|submit|invia|salva|mostrami|dimmi|copia|vai|leggi))\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    // A typed search names the service explicitly. Keep the original words
    // for the query, and use normalized tokens only for matching the grammar.
    private static func typedSearch(_ text: String, browser: String? = nil) -> Self? {
        let raw = text.split(whereSeparator: { $0.isWhitespace })
        let tokens = raw.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        guard tokens.count >= 2, !tokens.contains(""),
              let last = tokens.last, !PhraseWindow.needsObject.contains(last) else { return nil }
        let range: Range<Int>
        switch tokens.dropFirst().prefix(2).joined(separator: " ") {
        case "google for", "su google": range = 3..<tokens.count
        default:
            let suffix = last == "google" && ["on", "su"].contains(tokens[tokens.count - 2])
            guard suffix || browser != nil else { return nil }
            let start = tokens[1] == "for" ? 2 : 1
            let end = tokens.count - (suffix ? 2 : 0)
            guard start < end else { return nil }
            range = start..<end
        }
        let terms = tokens[range].joined(separator: " ")
        let extraAction = #"\b(then|instead|actually|poi|quindi|invece|anzi|(and|e) (open|click|select|type|scroll|apri|clicca|seleziona|scrivi|send|save|show|tell|copy|go|read|write|summarize|find|choose|search|download|share|invia|salva|mostrami|dimmi|copia|vai|leggi))\b"#
        guard terms.range(of: extraAction, options: .regularExpression) == nil else { return nil }
        let phrase = raw[range].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        return (1...240).contains(phrase.count) ? .search(browser?.lowercased() == "google" ? nil : browser, phrase) : nil
    }

    static func dispatch(_ raw: String, typed: Bool) -> Self? {
        if typed { return parse(raw, submitted: true) }
        // Speech punctuation is incidental for shortcuts. Preserve the original
        // string for literal labels and search terms, including symbols like C++.
        let spoken = PhraseWindow.words(in: raw).joined(separator: " ")
        switch parse(spoken, submitted: true) {
        case .open(let name): return .open(name)
        case .scroll(let distance): return .scroll(distance)
        default: break
        }
        if let combined = parse(raw), case .search = combined, NavigationLead.split(raw) != nil {
            return combined
        }
        return parse(raw, submitted: true)
    }

    static func parse(_ raw: String) -> Self? {
        parse(raw, submitted: false)
    }

    static func parse(_ raw: String, submitted: Bool) -> Self? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        func match(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let hit = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
            return (1..<hit.numberOfRanges).map { index in
                Range(hit.range(at: index), in: line).map { String(line[$0]) } ?? ""
            }
        }
        func search(_ query: String, in browser: String? = nil) -> Self? {
            let clean = query.trimmingCharacters(in: CharacterSet(charactersIn: "., "))
            guard (1...240).contains(clean.count), !hasFollowup(clean),
                  let last = clean.split(whereSeparator: { $0.isWhitespace }).last,
                  !PhraseWindow.needsObject.contains(last.lowercased().trimmingCharacters(in: .punctuationCharacters))
            else { return nil }
            return .search(browser?.lowercased() == "google" ? nil : browser, clean)
        }
        if submitted {
            let key = line.lowercased()
            if let verb = key.split(whereSeparator: { $0.isWhitespace }).first,
               ["search", "cerca", "cercami"].contains(verb) {
                return typedSearch(line)
            }
            if key.hasPrefix("scroll ") || key.hasPrefix("scorri ") {
                switch key {
                case "scroll up", "scorri su", "scorri in alto": return .scroll(560)
                case "scroll down", "scorri giù", "scorri in basso": return .scroll(-560)
                default: return nil
                }
            }
            if let launch = match(#"^(open|launch|go to|apri|vai su) (.+)$"#) {
                let name = launch[1].lowercased()
                guard launchTargets.contains(name), name != "zoom.us" else { return nil }
                if name == "google.com" && !["open", "apri"].contains(launch[0].lowercased()) { return nil }
                return .open(launch[1])
            }
        }
        if let parts = match(#"^(?:open|launch|apri|go to|vai su) (safari|google chrome|chrome|google),? (?:and|then|e|poi|quindi|dopo)(?: (?:and|then|e|poi|quindi|dopo))* ((?:search|cerca(?:mi)?) .+)$"#) {
            return typedSearch(parts[1], browser: parts[0])
        }
        // Only a submitted command can target a literal label that sounds unfinished.
        if submitted || !hasFollowup(line) {
            if let fields = match(#"^(highlight|evidenzia|mostrami dove si trova|click(?: on)?|clicca(?: su)?|fai clic su) (.+)$"#) {
                let label = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: " «»“”\""))
                guard (1...65).contains(label.count), submitted || !["click on", "clicca su"].contains(line.lowercased()) else { return nil }
                return .locate(label, click: fields[0].lowercased().contains("clic"))
            }
        }
        guard !hasFollowup(line) else { return nil }
        if let fields = match(#"^(?:search google for|cerca(?:mi)? su google) (.+)$"#) {
            return search(fields[0])
        }
        if let fields = match(#"^(?:search(?: for)?|cerca(?:mi)?) (.+?) (?:on|su) google[.,]?$"#) {
            return search(fields[0])
        }
        if let fields = match(#"^(?:scroll|scorri) (up|down|su|giù|in alto|in basso)[.!]?$"#) {
            return .scroll(["up", "su", "in alto"].contains(fields[0].lowercased()) ? 560 : -560)
        }
        if let fields = match(#"^(?:open|launch|go to|apri|vai su) (.+?)[.!]?$"#) {
            guard launchTargets.contains(fields[0].lowercased()) else { return nil }
            return .open(fields[0])
        }
        return nil
    }

    static func searchURL(_ query: String) -> URL? {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "www.google.com"
        url.path = "/search"
        url.queryItems = [.init(name: "q", value: query)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }
}

@MainActor final class MacDesktop {
    nonisolated static let inputTag: Int64 = 0x4D505859
    var slow = false
    var passPointer: (Bool) -> Void = { _ in }
    func clearHighlight() { markers.forEach { $0.orderOut(nil) }; markers.removeAll() }
    var alreadyOpened: String?
    private let workspace = NSWorkspace.shared
    private var previous: NSRunningApplication?
    private var markers: [NSPanel] = []
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    func rememberFocus() {
        if let app = workspace.frontmostApplication, app.processIdentifier != ownPID {
            previous = app
        }
    }

    func restoreFocus() {
        if workspace.frontmostApplication?.processIdentifier == ownPID, let previous, !previous.isTerminated {
            previous.activate(options: [])
        }
    }

    // Activation is asynchronous. Allow the previous app to become frontmost
    // before checking its identity, without relaxing the per-action checks.
    static func awaitFocus(ready: () -> Bool, activate: () -> Void,
                           pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(15)) }) async throws {
        try Task.checkCancellation()
        if ready() { return }
        activate()
        for _ in 0..<20 {
            try await pause()
            try Task.checkCancellation()
            if ready() { return }
        }
    }

    private func settleFocus() async throws {
        try await Self.awaitFocus(ready: {
            guard let front = workspace.frontmostApplication else { return false }
            return front.processIdentifier != ownPID
        }, activate: restoreFocus)
    }

    private func protected(_ bundle: String) -> Bool {
        let blocked = ["terminal", "iterm", "warp-stable", "ghostty", "alacritty", "wezterm",
                       "kitty", "password", "systempreferences", "keychain", "securityagent",
                       "loginwindow", "authkit", "bitwarden", "keepass", "wallet", "scripteditor"]
        return blocked.contains(where: { bundle.lowercased().contains($0) })
    }

    private func activeApp() throws -> NSRunningApplication {
        guard let app = workspace.frontmostApplication, app.processIdentifier != ownPID,
              let id = app.bundleIdentifier?.lowercased() else {
            throw DesktopError("Focus the app you want to control first.")
        }
        guard !protected(id) else {
            throw DesktopError("Switch away from this sensitive app before continuing.")
        }
        return app
    }

    private let browsers = [
        "safari": "com.apple.Safari", "chrome": "com.google.Chrome", "google chrome": "com.google.Chrome",
        "firefox": "org.mozilla.firefox", "arc": "company.thebrowser.Browser",
        "brave": "com.brave.Browser", "edge": "com.microsoft.edgemac"
    ]

    private static let webTargets = [
        "google": "www.google.com", "google drive": "drive.google.com",
        "google maps": "maps.google.com", "youtube": "www.youtube.com",
        "gmail": "mail.google.com", "chatgpt": "chatgpt.com"
    ]

    func application(_ name: String) -> URL? {
        guard QuickCommand.validAppName(name) else { return nil }
        for app in workspace.runningApplications where app.activationPolicy == .regular {
            guard let url = app.bundleURL else { continue }
            let labels = [app.localizedName, url.deletingPathExtension().lastPathComponent]
            if labels.contains(where: { $0?.caseInsensitiveCompare(name) == .orderedSame }) {
                return url
            }
        }
        let folders = ["/System/Applications", "/Applications", NSHomeDirectory() + "/Applications",
                       "/System/Library/CoreServices", "/System/Applications/Utilities", "/Applications/Utilities"]
        for folder in folders {
            let path = URL(fileURLWithPath: folder).appendingPathComponent(name + ".app")
            if Bundle(url: path)?.bundleIdentifier != nil { return path }
        }
        return nil
    }

    func openApp(_ requested: String) async throws {
        try Task.checkCancellation()
        let name = QuickCommand.aliases[requested.lowercased()] ?? requested
        if let host = Self.webTargets[name.lowercased()] {
            guard let url = URL(string: "https://" + host + "/"), workspace.open(url) else {
                throw LaunchUnavailable()
            }
            return
        }
        guard let app = application(name), let id = Bundle(url: app)?.bundleIdentifier else {
            throw LaunchUnavailable()
        }
        guard !protected(id), id != Bundle.main.bundleIdentifier else {
            throw DesktopError("Control paused for this protected app.")
        }
        do { _ = try await workspace.openApplication(at: app, configuration: .init()) }
        catch { try Task.checkCancellation(); throw LaunchUnavailable() }
    }

    func local(_ prompt: String, typed: Bool = true) async throws -> String? {
        let early = alreadyOpened
        alreadyOpened = nil
        try Task.checkCancellation()
        if let shortcut = Shortcut.parse(prompt, typed: typed) {
            try await settleFocus()
            _ = try activeApp()
            guard AXIsProcessTrusted() else { throw DesktopError("Allow Accessibility for meatproxy.") }
            switch shortcut {
            case .arrow(let direction):
                try press(DesktopStep(op: "key", key: direction))
                return "Press " + direction
            case .tab:
                try press(DesktopStep(op: "key", key: "t", modifiers: ["cmd"]))
                return NavigationLead.tab.feedback
            }
        }
        switch QuickCommand.dispatch(prompt, typed: typed) {
        case .open(let name):
            if early?.caseInsensitiveCompare(name) != .orderedSame {
                do { try await openApp(name) } catch is CancellationError { throw CancellationError() }
                catch { return nil }
            }
            return NavigationLead.app(name).feedback
        case .search(let browser, let query):
            guard let url = QuickCommand.searchURL(query) else { return nil }
            if let browser {
                guard let id = browsers[browser.lowercased()] else { return nil }
                guard let app = workspace.urlForApplication(withBundleIdentifier: id) else {
                    throw DesktopError("Couldn’t find \(browser).")
                }
                _ = try await workspace.open([url], withApplicationAt: app, configuration: .init())
            } else if !workspace.open(url) { throw DesktopError("Couldn’t open your browser.") }
            return "Google search · " + query
        case .scroll(let amount):
            try await settleFocus()
            _ = try activeApp()
            guard let location = CGEvent(source: nil)?.location else { throw DesktopError("Pointer unavailable.") }
            try scroll(amount, location)
            return NavigationLead.scroll(amount).feedback
        case let .locate(label, click):
            let frame = try await capture()
            guard let pixels = frame.pixels else { return nil }
            let matches = try await Self.find(label, image: pixels)
            guard matches.count == 1, let center = matches.first else { return nil }
            let step = DesktopStep(op: click ? "click" : "mark",
                                   x: Int(center.x * CGFloat(frame.width)), y: Int(center.y * CGFloat(frame.height)), text: click ? nil : label)
            try await perform(step, in: frame)
            return click ? "Click “\(label)”" : "Highlighted “\(label)”."
        case nil: return nil
        }
    }

    nonisolated static func find(_ label: String, image: CGImage) async throws -> [CGPoint] {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.minimumTextHeight = 0.006
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "it-IT"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.5,
                  candidate.string.trimmingCharacters(in: .whitespacesAndNewlines).compare(label, options: [.widthInsensitive, .caseInsensitive]) == .orderedSame else { return nil }
            return CGPoint(x: observation.boundingBox.midX, y: 1 - observation.boundingBox.midY)
        }
    }

    func capture() async throws -> Snapshot {
        try Task.checkCancellation()
        try await settleFocus()
        let app = try activeApp()
        guard CGPreflightScreenCaptureAccess() else { throw DesktopError("Enable Screen Recording for meatproxy.") }
        let screen = CGMainDisplayID()
        let area = CGDisplayBounds(screen)
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen }) else {
            throw DesktopError("Main display unavailable.")
        }
        let hidden = content.applications.filter { $0.processID == ownPID || protected($0.bundleIdentifier) }
        // Hidden windows can still receive clicks. Block their screen regions, too.
        let hiddenIDs = Set(hidden.map { $0.processID })
        let excluded = content.windows.compactMap { window -> CGRect? in
            guard let owner = window.owningApplication, hiddenIDs.contains(owner.processID),
                  window.windowLayer == 0 else { return nil }
            return window.frame
        }
        let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let size = Snapshot.captureSize(area.size)
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard try activeApp().processIdentifier == app.processIdentifier else { throw FocusChanged() }
        guard let bytes = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.76])
        else { throw DesktopError("Screen changed. Try again.") }
        return Snapshot(jpeg: bytes, width: image.width, height: image.height,
                        app: app.localizedName ?? "Mac", pid: app.processIdentifier, bounds: area, excluded: excluded, pixels: image)
    }

    private func send(_ event: CGEvent?) {
        event?.setIntegerValueField(.eventSourceUserData, value: MacDesktop.inputTag)
        event?.post(tap: .cghidEventTap)
    }

    private func scroll(_ amount: Int, _ point: CGPoint) throws {
        guard AXIsProcessTrusted() else { throw DesktopError("Allow Accessibility for meatproxy.") }
        guard (-1600...1600).contains(amount), amount != 0,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: Int32(amount), wheel2: 0, wheel3: 0) else {
            throw DesktopError("Invalid scroll distance.")
        }
        event.location = point
        send(event)
    }

    private func highlight(_ point: CGPoint, label: String?) {
        let screen = CGDisplayBounds(CGMainDisplayID())
        let panel = NSPanel(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        let overlay = TargetOverlay(frame: screen)
        overlay.target = point
        overlay.caption = String((label ?? "").prefix(50))
        panel.contentView = overlay
        markers.append(panel)
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak panel] in
            panel?.orderOut(nil)
            self?.markers.removeAll { $0 === panel }
        }
    }

    nonisolated static func typingPackets(_ text: String) throws -> [[UInt16]] {
        // Plan the entire request before posting anything, so an invalid final
        // grapheme cannot leave a partially typed command in another app.
        var packets = [[UInt16]]()
        for character in text {
            let encoded = character.utf16
            guard encoded.count <= 20 else { throw DesktopError("Character too long.") }
            if packets.isEmpty || packets[packets.count - 1].count + encoded.count > 20 {
                packets.append([])
            }
            packets[packets.count - 1].append(contentsOf: encoded)
        }
        return packets
    }

    private func validate(_ frame: Snapshot) throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw DesktopError("Allow Accessibility for meatproxy.") }
        guard try activeApp().processIdentifier == frame.pid, CGDisplayBounds(CGMainDisplayID()) == frame.bounds else {
            throw FocusChanged()
        }
    }

    func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
        try Task.checkCancellation()
        if step.op == "observe" { return }
        if step.op == "wait", let delay = step.amount, (1...2000).contains(delay) {
            try await Task.sleep(for: .milliseconds(delay))
            return
        }
        if step.op == "open", let name = step.text, QuickCommand.validAppName(name) {
            try validate(frame)
            try await openApp(name)
            return
        }
        if step.op == "mark" { highlight(try frame.point(step.x, step.y), label: step.text); return }
        try await settleFocus()
        try validate(frame)
        let pointer = ["click","doubleClick","rightClick","scroll","move","drag"].contains(step.op)
        if pointer { passPointer(true) }
        defer { if pointer { passPointer(false) } }
        switch step.op {
        case "scroll":
            try scroll(step.amount ?? 0, frame.point(step.x, step.y))
        case "key":
            try press(step)
        case "type":
            guard let text = step.text, text.utf16.count <= 4000 else { throw DesktopError("Text too long or missing.") }
            for (index, units) in try Self.typingPackets(text).enumerated() {
                if index != 0 { try await Task.sleep(for: .milliseconds(7)) }
                try validate(frame)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    send(event)
                }
            }
        case "move", "click", "rightClick", "doubleClick", "drag":
            let start = try frame.point(step.x, step.y)
            let end = step.op == "drag" ? try frame.point(step.toX, step.toY) : start
            let right = step.op == "rightClick"
            let button: CGMouseButton = right ? .right : .left
            func mouse(_ kind: CGEventType, _ position: CGPoint, _ count: Int = 1) {
                let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: position, mouseButton: button)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
                send(event)
            }
            if slow, let origin = CGEvent(source: nil)?.location {
                for i in 1...15 {
                    try validate(frame)
                    mouse(.mouseMoved, CGPoint(x: origin.x + (start.x-origin.x) * CGFloat(i)/15,
                                               y: origin.y + (start.y-origin.y) * CGFloat(i)/15))
                    try await Task.sleep(for: .milliseconds(15))
                }
            }
            try validate(frame)
            mouse(.mouseMoved, start)
            if step.op == "move" { return }
            for count in 1...(step.op == "doubleClick" ? 2 : 1) {
                try validate(frame)
                var last = start
                mouse(right ? .rightMouseDown : .leftMouseDown, start, count)
                defer { mouse(right ? .rightMouseUp : .leftMouseUp, last, count) }
                if step.op == "drag" {
                    for i in 1...20 {
                        try await Task.sleep(for: .milliseconds(slow ? 20 : 8))
                        try validate(frame)
                        last = CGPoint(x: start.x + (end.x-start.x) * CGFloat(i)/20,
                                       y: start.y + (end.y-start.y) * CGFloat(i)/20)
                        mouse(.leftMouseDragged, last)
                    }
                }
            }
        default: throw DesktopError("Unsupported action.")
        }
    }

    nonisolated static let keyCodes: [String: CGKeyCode] = [
            "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,
            "q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"1":18,"2":19,"3":20,"4":21,
            "6":22,"5":23,"=":24,"9":25,"7":26,"-":27,"8":28,"0":29,"]":30,"o":31,
            "u":32,"[":33,"i":34,"p":35,"return":36,"enter":36,"l":37,"j":38,"'":39,
            "k":40,";":41,",":43,"/":44,"n":45,"m":46,".":47,"tab":48,"space":49,
            "delete":51,"backspace":51,"escape":53,"home":115,"pageup":116,"end":119,
            "pagedown":121,"left":123,"right":124,"down":125,"up":126
        ]

    private func press(_ step: DesktopStep) throws {
        guard let code = Self.keyCodes[step.key?.lowercased() ?? ""] else { throw DesktopError("Unknown key.") }
        var flags = CGEventFlags()
        for modifier in step.modifiers ?? [] {
            switch modifier.lowercased() {
            case "command", "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "option", "alt": flags.insert(.maskAlternate)
            case "control", "ctrl": flags.insert(.maskControl)
            default: throw DesktopError("Unknown key modifier.")
            }
        }
        for down in [true,false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            send(event)
        }
    }
}
