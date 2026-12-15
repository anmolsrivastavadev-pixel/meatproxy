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
    @Published var began = Date()
    var showSetup: () -> Void = {}
    var hideBar: () -> Void = {}
    var yieldBar: (Bool) -> Void = { _ in }
    var ready: Bool { signedIn && canSee && canAct }

    init() {
        voice.failure = { [weak self] error in
            self?.silence()
            self?.response = error
        }
        voice.partial = { [weak self] text in self?.heard = text }
        voice.finalText = { [weak self] text in
            guard let self, self.listening else { return }
            self.heard = ""
            if !self.busy || Self.isStop(text) { self.execute(text) }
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
        ["stop","cancel","ferma","basta","annulla"].contains(input.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)))
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy || Self.isStop(text) else { return }
        draft = ""
        heard = ""
        voice.discard()
        clearEarly()
        execute(text)
    }

    private func execute(_ text: String) {
        if Self.isStop(text) { stop(); return }
        guard !busy, !text.isEmpty else { return }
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
                    busy = false
                    phase = ""
                    yieldBar(false)
                    work = nil
                    clearEarly()
                }
            }
            do {
                await earlyLaunch?.value
                try await Task.sleep(for: .milliseconds(140))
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
                let reply = try await client.run(text, desktop: mac,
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
        client.cancel()
        clearEarly()
        voice.discard()
        heard = ""
        busy = false
        phase = ""
        yieldBar(false)
        response = "Stopped"
    }

    func escape(at time: TimeInterval) {
        if gate.press(time) { end() }
        else if busy { stop() }
        else { response = "Press Esc again to close" }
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
