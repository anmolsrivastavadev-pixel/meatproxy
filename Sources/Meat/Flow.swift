import AppKit
import SwiftUI

struct EscapePair {
    private var previous: TimeInterval?
    mutating func press(_ now: TimeInterval) -> Bool {
        defer { previous = now }
        guard let previous else { return false }
        return (0..<1).contains(now - previous)
    }
}

// A partial transcript may start inference, but no plan can reach the desktop
// until the final transcript matches. A revision permanently invalidates it.
@MainActor final class SpeechConfirmation {
    let phrase: String
    private var decision: Bool?
    init(_ phrase: String) { self.phrase = phrase }
    func resolve(_ final: String?) {
        if decision == nil { decision = final == phrase }
    }
    func wait() async throws {
        while decision == nil { try await Task.sleep(for: .milliseconds(15)) }
        try Task.checkCancellation()
        guard decision == true else { throw CancellationError() }
    }
}

@MainActor final class RequestDeadline {
    private var timer: Task<Void, Never>?

    func restart(after duration: Duration = .seconds(60), expire: @escaping @MainActor () -> Void) {
        timer?.cancel()
        timer = Task {
            do { try await Task.sleep(for: duration) } catch { return }
            guard !Task.isCancelled else { return }
            expire()
        }
    }

    func cancel() {
        timer?.cancel()
        timer = nil
    }

    deinit { timer?.cancel() }
}

@MainActor final class Flow: ObservableObject {
    private let deadline = RequestDeadline()

    private func trackProgress(_ id: UUID) {
        deadline.restart { [weak self] in
            guard let self, self.ticket == id, self.busy else { return }
            self.stop()
            self.response = "Request timed out. Try again."
        }
    }
    let mac = MacDesktop()
    let client = OperatorClient()
    lazy var board = Board(client)
    private let visualScreen: OperatorScreen
    private let voice: Dictation
    private var work: Task<Void, Never>?
    private var recording: Task<Void, Never>?
    private var signIn: Task<Void, Never>?
    private var preview: SpeechConfirmation?
    private var executedLead: NavigationLead?
    private var earlyLaunch: Task<Void, Never>?
    private var ticket = UUID()
    private var inFlightRequest: String?
    private var openingTimeout: Task<Void, Never>?
    private var gate = EscapePair()
    @Published var models = [VisualModel]()
    @Published var signedIn = false
    @Published var checking = false
    @Published var accountInfo = ""
    @Published var canSee = false
    @Published var canAct = false
    @Published var draft = ""
    @Published var heard = ""
    @Published var response = ""
    @Published var phase = ""
    @Published private(set) var speechAction = ""
    var feedbackTitle: String {
        if heard.isEmpty { return busy ? phase : "meatproxy" }
        return speechAction.isEmpty ? "Listening" : speechAction + " · Listening"
    }
    @Published var busy = false
    @Published var listening = false
    @Published var small = false
    @Published var shortcut = "⌃ Space"
    @Published var elapsed = ""
    @Published var began = Date()
    var showSetup: () -> Void = {}
    var hideBar: () -> Void = {}
    var yieldBar: (Bool) -> Void = { _ in }
    var canInterrupt: Bool { busy || earlyLaunch != nil }
    var ready: Bool { signedIn && canSee && canAct }

    init(screen: OperatorScreen? = nil, dictation: Dictation? = nil) {
        voice = dictation ?? Dictation()
        visualScreen = screen ?? mac
        client.connectionLost = { [weak self] in
            guard let self else { return }
            self.signIn?.cancel()
            self.signedIn = false
            self.models = []
            self.stop()
            self.silence()
            self.response = ""
            self.accountInfo = "Connection lost. Try again."
            self.showSetup()
        }
        voice.failure = { [weak self] error in
            self?.silence()
            self?.response = error
        }
        voice.waitingForMore = { [weak self] in
            self?.cancelPreview()
            self?.heard = ""
            self?.speechAction = ""
            self?.response = "Still listening…"
        }
        voice.incomplete = { [weak self] in
            self?.cancelPreview()
            self?.clearEarly()
            self?.response = "Incomplete sentence. Please repeat the command."
        }
        voice.partial = { [weak self] text in self?.receivePartial(text) }
        voice.preview = { [weak self] text in
            guard let self, self.listening, self.ready, !self.canInterrupt,
                  PanelIntent.route(text, active: self.board.active) == nil,
                  Self.planningEnabled(.standard), Self.corrected(text) == text else { return }
            let gate = SpeechConfirmation(text)
            self.speechAction = "Checking the screen"
            self.preview = gate
            self.execute(text, speech: gate)
        }
        voice.finalText = { [weak self] text in
            guard let self, self.listening else { return }
            self.heard = ""
            self.speechAction = ""
            if let preview = self.preview, preview.phrase == text {
                self.inFlightRequest = text
                preview.resolve(text)
                self.preview = nil
                self.began = Date()
                return
            }
            self.cancelPreview()
            let final = Self.corrected(text)
            if let lead = self.executedLead, lead.remaining(final).isEmpty {
                self.clearEarly()
                return
            }
            self.execute(final)
        }
        voice.early = { [weak self] lead in
            guard let self, self.signedIn, !self.busy, self.listening, self.earlyLaunch == nil,
                  !UserDefaults.standard.bool(forKey: "waitForSpeech") else { return }
            self.response = ""
            self.elapsed = ""
            self.began = Date()
            self.speechAction = lead.feedback
            self.openingTimeout = Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                if !self.busy { self.clearEarly() }
            }
            self.earlyLaunch = Task {
                do {
                    try Task.checkCancellation()
                    let result = try await self.mac.local(lead.command, typed: false)
                    try Task.checkCancellation()
                    guard let result else { self.clearEarly(); return }
                    if !self.busy {
                        self.response = result
                        self.recordLatency()
                    }
                    self.executedLead = lead
                    if case .app(let name) = lead { self.mac.alreadyOpened = name }
                } catch { if !Task.isCancelled { self.clearEarly() } }
            }
        }
        refresh()
    }

    func receivePartial(_ text: String) {
        if Self.isStop(text) { stop(); return }
        if let preview, !text.isEmpty && text != preview.phrase { cancelPreview() }
        heard = text
    }

    func refresh() {
        updateAccess(screen: CGPreflightScreenCaptureAccess(), control: AXIsProcessTrusted())
    }

    func updateAccess(screen: Bool, control: Bool) {
        if screen != canSee { canSee = screen }
        if control != canAct { canAct = control }
    }

    func request(_ screen: Bool) {
        refresh()
        guard !(screen ? canSee : canAct) else { return }
        let item = screen ? "ScreenCapture" : "Accessibility"
        if screen { _ = CGRequestScreenCaptureAccess() }
        else { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) }
        refresh()
        if !(screen ? canSee : canAct),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + item) {
            NSWorkspace.shared.open(url)
        }
    }

    func prepareSession() {
        guard signedIn, !busy else { return }
        let prefs = UserDefaults.standard
        client.prepare(instructions: prefs.string(forKey: "instructions") ?? "",
                       model: prefs.string(forKey: "model") ?? "")
    }

    func connect(login: Bool = false) {
        guard !checking else { return }
        checking = true
        accountInfo = login ? "Finish sign-in in your browser" : "Checking Codex…"
        signIn = Task {
            defer { checking = false }
            do {
                if login { try await client.login() }
                let connected = try await client.connect()
                try Task.checkCancellation()
                signedIn = connected
                models = client.visualModels
                VisualModel.reconcileSpeed(models, preferences: .standard)
                prepareSession()
                accountInfo = signedIn ? "Connected through Codex" : "Sign in for visual tasks"
            } catch {
                guard !Task.isCancelled else { return }
                models = []
                signedIn = false
                accountInfo = error.localizedDescription
            }
        }
    }

    func toggleMic() {
        if listening {
            silence()
            small = false
            return
        }
        listening = true
        response = ""
        let language = UserDefaults.standard.string(forKey: "dictation") ?? "en-US"
        recording = Task {
            do { try await voice.start(locale: language) }
            catch {
                guard !Task.isCancelled else { return }
                silence()
                response = error.localizedDescription
            }
        }
    }

    private func cancelPreview() {
        guard let preview else { return }
        speechAction = ""
        preview.resolve(nil)
        self.preview = nil
        deadline.cancel()
        ticket = UUID()
        work?.cancel()
        work = nil
        client.reset()
        busy = false
        phase = ""
        yieldBar(false)
    }

    func silence() {
        cancelPreview()
        listening = false
        recording?.cancel()
        recording = nil
        voice.stop()
        heard = ""
        clearEarly()
    }

    private func clearEarly() {
        speechAction = ""
        openingTimeout?.cancel()
        openingTimeout = nil
        earlyLaunch?.cancel()
        earlyLaunch = nil
        executedLead = nil
        mac.alreadyOpened = nil
    }

    static func planningEnabled(_ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: "planDuringSpeech") as? Bool ?? true
    }

    nonisolated static func isStop(_ input: String) -> Bool {
        let words = input.lowercased().split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
        let stopWords: Set<Substring> = ["stop","cancel","ferma","basta","annulla","abort","interrompi","fermati"]
        return (words.count == 1 || words.dropLast().last == "no") && stopWords.contains(words.last ?? "")
    }

    static func corrected(_ raw: String) -> String {
        let tokens = PhraseWindow.words(in: raw)
        guard let verb = tokens.first?.lowercased(),
              !["type","write","dictate","scrivi","digita","detta","insert","inserisci"].contains(verb),
              let i = tokens.lastIndex(where: { ["actually","instead","anzi","invece","no"].contains($0.lowercased()) }),
              i+1 < tokens.count else { return raw }
        let replacement = tokens[(i+1)...].joined(separator: " ")
        switch QuickCommand.parse(replacement, submitted: true) {
        case .open, .scroll: return replacement
        default: break
        }
        switch Shortcut.parse(replacement) {
        case .tab, .arrow: return replacement
        default: break
        }
        guard ["open","launch","apri"].contains(verb) else { return raw }
        let candidate = (verb == "apri" ? "apri " : "open ") + replacement
        guard case .open = QuickCommand.parse(candidate, submitted: true) else { return raw }
        return candidate
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelPreview()
        draft = ""
        heard = ""
        voice.discard()
        clearEarly()
        execute(text, typed: true)
    }

    private func recordLatency() {
        guard elapsed.isEmpty else { return }
        let seconds = max(0, Date().timeIntervalSince(began))
        elapsed = seconds < 1 ? String(Int(seconds * 1000)) + " ms" : String(format: "%.2f s", seconds)
    }

    private func execute(_ text: String, typed: Bool = false, speech: SpeechConfirmation? = nil) {
        if Self.isStop(text) { stop(); return }
        guard !text.isEmpty else { return }
        guard signedIn else {
            clearEarly()
            showSetup()
            return
        }
        let interrupted = busy && preview == nil ? inFlightRequest : nil
        if busy { stop() }
        if speech == nil, let intent = PanelIntent.route(text, active: board.active) {
            clearEarly()
            response = ""
            small = false
            board.act(intent, text: text)
            return
        }
        if board.loading { board.cancel() }
        if !board.pinned && board.active != .timer { board.clear() }
        inFlightRequest = speech == nil ? text : nil
        mac.clearHighlight()
        elapsed = ""
        began = Date()
        busy = true
        response = ""
        phase = text
        let current = UUID()
        ticket = current
        trackProgress(current)
        let prefs = UserDefaults.standard
        mac.slow = prefs.bool(forKey: "slowPointer")
        yieldBar(true)
        work = Task { [self] in
            defer {
                if ticket == current {
                    inFlightRequest = nil
                    deadline.cancel()
                    if let speech, preview === speech { preview = nil }
                    recordLatency()
                    busy = false
                    phase = ""
                    yieldBar(false)
                    work = nil
                    clearEarly()
                }
            }
            do {
                await earlyLaunch?.value
                try Task.checkCancellation()
                let opened = mac.alreadyOpened
                let remaining = executedLead?.remaining(text) ?? text
                if remaining.isEmpty, let executedLead { response = executedLead.feedback; return }
                if visualScreen is MacDesktop {
                    mac.restoreFocus()
                    if speech == nil, let result = try await mac.local(remaining, typed: typed) {
                        if current == ticket { response = result }
                        return
                    }
                    try Task.checkCancellation()
                    refresh()
                }
                guard canSee else {
                    response = "Allow Screen Recording for meatproxy."
                    return
                }
                let request = opened.map { "Already opened \($0). Inspect the result and continue without repeating the launch.\nRemaining request: \(remaining)" } ?? remaining
                let prompt = interrupted.map {
                    "Previous request (interrupted, context only): \($0)\nFollow this new request instead: \(request)"
                } ?? request
                let reply = try await client.run(prompt, desktop: visualScreen,
                    instructions: prefs.string(forKey: "instructions") ?? "",
                    model: prefs.string(forKey: "model") ?? "",
                    speed: prefs.string(forKey: "speed") ?? "default",
                    speech: speech, firstAction: { [weak self] in
                        if self?.ticket == current { self?.recordLatency() }
                    }) { [weak self] update in
                        guard let self, self.ticket == current else { return }
                        self.trackProgress(current)
                        self.phase = update
                    }
                if current == ticket { response = reply }
            } catch {
                if ticket == current { response = error.localizedDescription }
            }
        }
    }

    func stop() {
        if board.loading { board.cancel(); board.note = "Cancelled" }
        cancelPreview()
        deadline.cancel()
        ticket = UUID()
        work?.cancel()
        work = nil
        mac.clearHighlight()
        if busy { client.reset() } else { client.cancel() }
        inFlightRequest = nil
        clearEarly()
        voice.discard()
        heard = ""
        busy = false
        phase = ""
        yieldBar(false)
        elapsed = ""
        response = "Stopped"
    }

    func handleGlobalInput(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != MacDesktop.inputTag else { return }
        if event.type == .keyDown && event.keyCode == 53 {
            escape(at: event.timestamp)
        } else if canInterrupt {
            if event.type == .mouseMoved && abs(event.deltaX) + abs(event.deltaY) < 2 { return }
            stop()
            response = "You took control."
        }
    }

    func escape(at time: TimeInterval) {
        if gate.press(time) { end() }
        else if board.loading || canInterrupt || !heard.isEmpty { stop() }
        else { response = ""; mac.clearHighlight() }
    }

    func end() {
        stop()
        silence()
        client.reset()
        board.clear()
        response = ""
        draft = ""
        small = false
        hideBar()
    }

    func shutdown() {
        signIn?.cancel()
        end()
        client.close()
    }
}
