import AppKit
import SwiftUI

struct EscapePair {
    private var first: TimeInterval?
    mutating func press(_ now: TimeInterval) -> Bool {
        if let first, now - first <= 1, now >= first {
            self.first = nil
            return true
        }
        first = now
        return false
    }
}

@MainActor final class Flow: ObservableObject {
    let mac = MacDesktop()
    let client = OperatorClient()
    private let voice = Dictation()
    private var work: Task<Void, Never>?
    private var recording: Task<Void, Never>?
    private var signIn: Task<Void, Never>?
    private var earlyLaunch: Task<Void, Never>?
    private var ticket = UUID()
    private var openingTimeout: Task<Void, Never>?
    private var gate = EscapePair()
    @Published var signedIn = false
    @Published var checking = false
    @Published var accountInfo = ""
    @Published var canSee = false
    @Published var canAct = false
    @Published var draft = ""
    @Published var heard = ""
    @Published var response = ""
    @Published var phase = ""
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

    init() {
        voice.failure = { [weak self] error in
            self?.silence()
            self?.response = error
        }
        voice.incomplete = { [weak self] in
            self?.clearEarly()
            self?.response = "Incomplete sentence. Please repeat the command."
        }
        voice.partial = { [weak self] text in self?.heard = text }
        voice.finalText = { [weak self] text in
            guard let self, self.listening else { return }
            self.heard = ""
            self.execute(Self.corrected(text))
        }
        voice.early = { [weak self] name in
            guard let self, !self.busy, self.listening, self.earlyLaunch == nil,
                  !UserDefaults.standard.bool(forKey: "waitForSpeech") else { return }
            self.openingTimeout = Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                if !self.busy { self.clearEarly() }
            }
            self.earlyLaunch = Task {
                do {
                    try await self.mac.openApp(name)
                    if !Task.isCancelled { self.mac.alreadyOpened = name }
                } catch { self.earlyLaunch = nil }
            }
        }
        refresh()
    }

    func refresh() {
        canSee = CGPreflightScreenCaptureAccess()
        canAct = AXIsProcessTrusted()
    }

    func request(_ screen: Bool) {
        let item = screen ? "ScreenCapture" : "Accessibility"
        if screen { _ = CGRequestScreenCaptureAccess() }
        else { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) }
        refresh()
        if !(screen ? canSee : canAct),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + item) {
            NSWorkspace.shared.open(url)
        }
    }

    func connect(login: Bool = false) {
        guard !checking else { return }
        checking = true
        accountInfo = login ? "Finish sign-in in your browser" : "Checking Codex…"
        signIn = Task {
            defer { checking = false }
            do {
                if login { try await client.login() }
                signedIn = try await client.connect()
                accountInfo = signedIn ? "Connected through Codex" : "Sign in for visual tasks"
            } catch {
                signedIn = false
                accountInfo = error.localizedDescription
            }
        }
    }

    func toggleMic() {
        if listening { silence(); return }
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

    func silence() {
        listening = false
        recording?.cancel()
        recording = nil
        voice.stop()
        heard = ""
        clearEarly()
    }

    private func clearEarly() {
        openingTimeout?.cancel()
        openingTimeout = nil
        earlyLaunch?.cancel()
        earlyLaunch = nil
        mac.alreadyOpened = nil
    }

    static func isStop(_ input: String) -> Bool {
        let words = input.lowercased().split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
        let stopWords: Set<Substring> = ["stop","cancel","ferma","basta","annulla","abort","interrompi","fermati"]
        return (words.count == 1 || words.dropLast().last == "no") && stopWords.contains(words.last ?? "")
    }

    static func corrected(_ raw: String) -> String {
        let tokens = raw.split(whereSeparator: { $0.isWhitespace || $0 == "," })
        guard let verb = tokens.first?.lowercased(), ["open","launch","apri"].contains(verb),
              let i = tokens.lastIndex(where: { ["actually","instead","anzi","invece","no"].contains($0.lowercased()) }),
              i+1 < tokens.count else { return raw }
        let replacement = tokens[(i+1)...].joined(separator: " ")
        if QuickCommand.parse(replacement) != nil || Shortcut.parse(replacement) != nil { return replacement }
        return verb + " " + replacement
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        heard = ""
        voice.discard()
        clearEarly()
        execute(text)
    }

    private func execute(_ text: String) {
        if Self.isStop(text) { stop(); return }
        guard !text.isEmpty else { return }
        if busy { stop() }
        mac.clearHighlight()
        elapsed = ""
        began = Date()
        busy = true
        response = ""
        phase = "Working…"
        let current = UUID()
        ticket = current
        let prefs = UserDefaults.standard
        mac.slow = prefs.bool(forKey: "slowPointer")
        yieldBar(true)
        work = Task { [self] in
            defer {
                if ticket == current {
                    elapsed = String(format: "%.2f s", Date().timeIntervalSince(began))
                    busy = false
                    phase = ""
                    yieldBar(false)
                    work = nil
                    clearEarly()
                }
            }
            do {
                await earlyLaunch?.value
                let opened = mac.alreadyOpened
                if case .open = QuickCommand.parse(text) {
                    try Task.checkCancellation()
                } else {
                    try await Task.sleep(for: .milliseconds(140))
                }
                try Task.checkCancellation()
                if let result = try await mac.local(text) {
                    if current == ticket { response = result }
                    return
                }
                try Task.checkCancellation()
                refresh()
                guard ready else {
                    response = "Open Settings to connect Codex and allow screen and control access."
                    return
                }
                let request = opened.map { "Already opened \($0). Inspect the result and continue without repeating the launch.\nOriginal request: \(text)" } ?? text
                let reply = try await client.run(request, desktop: mac,
                    instructions: prefs.string(forKey: "instructions") ?? "",
                    model: prefs.string(forKey: "model") ?? "",
                    speed: prefs.string(forKey: "speed") ?? "default") { [weak self] update in
                        if self?.ticket == current { self?.phase = update }
                    }
                if current == ticket { response = reply }
            } catch {
                if ticket == current { response = error.localizedDescription }
            }
        }
    }

    func stop() {
        ticket = UUID()
        work?.cancel()
        work = nil
        mac.clearHighlight()
        client.cancel()
        clearEarly()
        voice.discard()
        heard = ""
        busy = false
        phase = ""
        yieldBar(false)
        elapsed = ""
        response = "Stopped"
    }

    func escape(at time: TimeInterval) {
        if gate.press(time) { end() }
        else if canInterrupt || !heard.isEmpty { stop() }
        else { response = ""; mac.clearHighlight() }
    }

    func end() {
        stop()
        silence()
        client.reset()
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
