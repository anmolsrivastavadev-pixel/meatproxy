import AppKit
import ScreenCaptureKit
import Vision

struct DesktopStep: Codable, Equatable {
    var isPassive: Bool { ["mark", "observe", "wait"].contains(op) }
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

    static func parse(_ raw: String) -> Self? {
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
        if let parts = match(#"^(?:open|launch|apri|go to|vai su) (safari|google chrome|chrome|google),? (?:and|then|e|poi|quindi|dopo)(?: (?:and|then|e|poi|quindi|dopo))* ((?:search|cerca(?:mi)?) .+)$"#) {
            if case .search(_, let query) = parse(parts[1]) { return search(query, in: parts[0]) }
            let query = String(parts[1].drop(while: { !$0.isWhitespace }).dropFirst())
            guard query.range(of: #"(?i)^(?:su|google|on)\b|^for$"#, options: .regularExpression) == nil else { return nil }
            return search(query.replacingOccurrences(of: #"(?i)^for "#, with: "", options: .regularExpression), in: parts[0])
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
        if let fields = match(#"^(highlight|mark|evidenzia|mostrami dove si trova|click(?: on)?|clicca(?: su)?|fai clic su) (.+)$"#) {
            let label = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: " «»“”\""))
            guard (1...65).contains(label.count), !["click on", "clicca su"].contains(line.lowercased()) else { return nil }
            return .locate(label, click: fields[0].lowercased().contains("clic"))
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
    var slow = false
    var passPointer: (Bool) -> Void = { _ in }
    func clearHighlight() { marker?.orderOut(nil) }
    var alreadyOpened: String?
    private let workspace = NSWorkspace.shared
    private var previous: NSRunningApplication?
    private var marker: NSPanel?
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

    private func application(_ name: String) -> URL? {
        let key = name.lowercased()
        let known = ["calculator": "com.apple.calculator", "notes": "com.apple.Notes",
                     "calcolatrice": "com.apple.calculator", "note": "com.apple.Notes",
                     "music": "com.apple.Music", "finder": "com.apple.finder",
                     "vs code": "com.microsoft.VSCode", "spotify": "com.spotify.client"]
        if let id = browsers[key] ?? known[key], let url = workspace.urlForApplication(withBundleIdentifier: id) {
            return url
        }
        guard !name.contains("/"), !name.contains("\0"), !name.hasPrefix(".") else { return nil }
        for folder in ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                       "/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            let path = URL(fileURLWithPath: folder).appendingPathComponent(name + ".app")
            if Bundle(url: path)?.bundleIdentifier != nil { return path }
        }
        return nil
    }

    static let sites = ["monkeytype": "monkeytype.com", "monkey type": "monkeytype.com", "google.com": "www.google.com", "google drive": "drive.google.com",
                     "google maps": "maps.google.com", "youtube.com": "www.youtube.com", "youtube": "youtube.com", "gmail": "mail.google.com", "google": "google.com",
                     "github": "github.com", "reddit": "reddit.com", "wikipedia": "wikipedia.org",
                     "netflix": "netflix.com", "chatgpt": "chatgpt.com", "linkedin": "linkedin.com"]

    // Resolve only a complete user command. Model-generated open steps retain
    // their separate allowlist, and partial speech cannot launch arbitrary apps.
    enum Destination: Equatable {
        case application(String), website(URL), store(URL)
    }

    func destination(_ input: String) -> Destination? {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = line.lowercased()
        guard let prefix = ["open ", "launch ", "go to ", "visit ", "apri ", "vai su ", "install "]
            .first(where: { lower.hasPrefix($0) }) else { return nil }
        let name = String(line.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        guard !name.isEmpty, name.count <= 2048 else { return nil }
        if prefix == "install " {
            guard name.count <= 100, !QuickCommand.hasFollowup(name) else { return nil }
            var store = URLComponents(string: "macappstore://apps.apple.com/search")
            store?.queryItems = [URLQueryItem(name: "term", value: name)]
            return store?.url.map(Destination.store)
        }
        if name.count <= 128, let app = application(name),
           let id = Bundle(url: app)?.bundleIdentifier, !protected(id) {
            return .application(name)
        }
        let target = Self.sites[name.lowercased()] ?? name
        guard target.range(of: #"(?i)\A(?:https://)?(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}(?:[/?#][^\s\\]*)?\z"#,
                           options: .regularExpression) != nil,
              let url = URL(string: target.lowercased().hasPrefix("https://") ? target : "https://" + target),
              url.host != nil else { return nil }
        return .website(url)
    }

    func openApp(_ requested: String) async throws {
        let name = QuickCommand.aliases[requested.lowercased()] ?? requested
        try Task.checkCancellation()
        if let app = application(name), let id = Bundle(url: app)?.bundleIdentifier, !protected(id) {
            do { _ = try await workspace.openApplication(at: app, configuration: .init()) }
            catch { try Task.checkCancellation(); throw LaunchUnavailable() }
            return
        }
        guard let host = Self.sites[name.lowercased()], let url = URL(string: "https://" + host),
              workspace.open(url) else { throw LaunchUnavailable() }
    }

    func local(_ prompt: String) async throws -> String? {
        let early = alreadyOpened
        alreadyOpened = nil
        try Task.checkCancellation()
        if let shortcut = Shortcut.parse(prompt) {
            switch shortcut {
            case .youtubeSearch(let query):
                guard let url = Shortcut.searchURL(query), workspace.open(url) else {
                    throw DesktopError("Could not open YouTube.")
                }
                return "Searched YouTube for " + query
            case .arrow, .tab:
                _ = try activeApp()
                guard AXIsProcessTrusted() else { throw DesktopError("Allow Accessibility for meatproxy.") }
                if case .arrow(let direction) = shortcut {
                    try press(DesktopStep(op: "key", key: direction))
                    return "Pressed " + direction
                }
                try press(DesktopStep(op: "key", key: "t", modifiers: ["cmd"]))
                return "New tab"
            case .youtubeVideo, .playback:
                let openFirst = prompt.lowercased().hasPrefix("open youtube and ")
                if openFirst {
                    if early?.lowercased() != "youtube" { try await openApp("YouTube") }
                    try await Task.sleep(for: .milliseconds(750))
                }
                for attempt in 0..<(openFirst ? 3 : 1) {
                    if attempt > 0 { try await Task.sleep(for: .milliseconds(500)) }
                    if let result = try await VideoControls.run(shortcut, app: activeApp()) { return result }
                }
                return nil
            }
        }
        switch QuickCommand.parse(prompt) {
        case .open(let name):
            if early?.caseInsensitiveCompare(name) != .orderedSame {
                do { try await openApp(name) } catch is CancellationError { throw CancellationError() }
                catch { return nil }
            }
            return "Opened \(name)"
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
            _ = try activeApp()
            guard let location = CGEvent(source: nil)?.location else { throw DesktopError("Pointer unavailable.") }
            try scroll(amount, location)
            return "Scrolled"
        case let .locate(label, click):
            let frame = try await capture()
            let matches = try await Self.find(label, image: frame.jpeg)
            guard matches.count == 1, let center = matches.first else { return nil }
            let step = DesktopStep(op: click ? "click" : "mark",
                                   x: Int(center.x * CGFloat(frame.width)), y: Int(center.y * CGFloat(frame.height)))
            try await perform(step, in: frame)
            return (click ? "Clicked " : "Highlighted ") + label
        case nil:
            switch destination(prompt) {
            case .application(let name):
                try await openApp(name)
                return "Opened " + name
            case .website(let url):
                guard workspace.open(url) else { throw LaunchUnavailable() }
                return "Opened " + (url.host ?? url.absoluteString)
            case .store(let url):
                guard workspace.open(url) else { throw DesktopError("Could not open the App Store.") }
                return "Check the publisher and approve the download in the App Store."
            case nil: return nil
            }
        }
    }

    nonisolated static func find(_ label: String, image: Data) async throws -> [CGPoint] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.minimumTextHeight = 0.006
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "it-IT"]
        try VNImageRequestHandler(data: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string,
                  text.trimmingCharacters(in: .whitespacesAndNewlines).compare(label, options: [.widthInsensitive, .caseInsensitive]) == .orderedSame else { return nil }
            return CGPoint(x: observation.boundingBox.midX, y: 1 - observation.boundingBox.midY)
        }
    }

    func capture() async throws -> Snapshot {
        try Task.checkCancellation()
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
        let scale = min(1, 1600 / max(area.width, area.height))
        config.width = Int(area.width * scale)
        config.height = Int(area.height * scale)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        guard try activeApp().processIdentifier == app.processIdentifier else { throw FocusChanged() }
        guard let bytes = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
        else { throw DesktopError("Screen changed. Try again.") }
        return Snapshot(jpeg: bytes, width: image.width, height: image.height,
                        app: app.localizedName ?? "Mac", pid: app.processIdentifier, bounds: area, excluded: excluded)
    }

    private func send(_ event: CGEvent?) {
        event?.setIntegerValueField(.eventSourceUserData, value: 0x4D505859)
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

    private func highlight(_ point: CGPoint) {
        marker?.orderOut(nil)
        let y = CGDisplayBounds(CGMainDisplayID()).height - point.y
        let panel = NSPanel(contentRect: NSRect(x: point.x-22, y: y-22, width: 44, height: 44),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.borderColor = NSColor.systemOrange.cgColor
        panel.contentView?.layer?.borderWidth = 4
        panel.contentView?.layer?.cornerRadius = 22
        panel.orderFrontRegardless()
        marker = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak panel] in panel?.orderOut(nil) }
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
        if step.op == "open", let name = step.text, QuickCommand.launchTargets.contains(name.lowercased()) {
            try validate(frame)
            try await openApp(name)
            return
        }
        if step.op == "mark" { highlight(try frame.point(step.x, step.y)); return }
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
            for scalar in text.unicodeScalars {
                try validate(frame)
                let units = Array(String(scalar).utf16)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    send(event)
                }
                try await Task.sleep(for: .milliseconds(3))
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
