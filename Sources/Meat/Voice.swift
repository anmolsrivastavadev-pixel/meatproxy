import AVFoundation
import Foundation
import Speech

private struct AudioIssue: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum NavigationLead: Equatable {
    case app(String), tab, scroll(Int)

    static func split(_ text: String) -> (NavigationLead, String)? {
        let words = text.split(whereSeparator: { $0.isWhitespace }).filter {
            !$0.trimmingCharacters(in: .punctuationCharacters).isEmpty
        }
        let normalized = words.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let connectors: Set<String> = ["and","then","e","poi","quindi","dopo"]
        guard !normalized.contains(where: { ["no","not","non","wait","aspetta","don’t","don't","instead","actually","anzi","invece"].contains($0) }),
              let i = normalized.firstIndex(where: { connectors.contains($0) }),
              (2...5).contains(i) else { return nil }
        let prefix = words[..<i].map { $0.trimmingCharacters(in: .punctuationCharacters) }.joined(separator: " ")
        var start = i + 1
        while start < words.count && connectors.contains(normalized[start]) { start += 1 }
        let rest = words[start...].joined(separator: " ")
        if Shortcut.parse(prefix) == .tab { return (.tab, rest) }
        switch QuickCommand.parse(prefix, submitted: true) {
        case .open(let name): return (.app(name), rest)
        case .scroll(let amount): return (.scroll(amount), rest)
        default: return nil
        }
    }

    var feedback: String {
        switch self {
        case .app(let name):
            let key = name.lowercased()
            let label = QuickCommand.aliases[key] ?? ["youtube": "YouTube", "chatgpt": "ChatGPT",
                "textedit": "TextEdit", "whatsapp": "WhatsApp", "gmail": "Gmail", "zoom.us": "zoom.us"][key]
                ?? key.capitalized
            return "Open " + label
        case .tab: return "Press cmd+t"
        case .scroll(let delta): return delta > 0 ? "Scroll up" : "Scroll down"
        }
    }

    var command: String {
        switch self {
        case .app(let app): return "open " + app
        case .tab: return "new tab"
        case .scroll(let n): return n > 0 ? "scroll up" : "scroll down"
        }
    }

    func remaining(_ text: String) -> String {
        if let (only, tail) = Self.split(text + " and"), tail.isEmpty,
           only.command.caseInsensitiveCompare(command) == .orderedSame { return "" }
        guard let (lead, tail) = Self.split(text),
              command.caseInsensitiveCompare(lead.command) == .orderedSame else { return text }
        if case .app = self {
            if case .search = QuickCommand.parse(text) { return text }
        }
        return tail
    }
}

// A final recognizer segment may be only one clause of a command.
struct PhraseWindow {
    private var pendingPrefix: String?
    private var committed = ""
    private var interim = ""
    // A volatile DictationTranscriber result may span several pauses. Preserve
    // the consumed word boundary until that specific segment is finalized.
    private var finalizedThrough = -1.0
    private var segmentStart = -1.0
    private var consumedWords = 0
    private var segmentWords = 0
    private var changed = 0.0
    private var sound = 0.0
    private var launched = false
    private var planned = false

    mutating func planningCandidate(at now: Double) -> String? {
        guard !planned, !launched, !awaitingContinuation, now - sound > 0.13, now - changed > 0.18,
              tokens.count >= 4, let verb = tokens.first?.lowercased(),
              ["what","where","which","how","find","show","select","arrange","sort","format","move","resize","draw","ridimensiona","disegna","formatta",
               "mostrami","sistema","indica","dov’è","qual","quanto","cosa","come","quale","dove","trova","mostra","seleziona","ordina","sposta"].contains(verb),
              QuickCommand.parse(text) == nil, Shortcut.parse(text) == nil else { return nil }
        var check = self
        guard check.take(at: now + 1) == text else { return nil }
        planned = true
        return text
    }
    private(set) var awaitingContinuation = false
    var text: String { [committed, interim].filter { !$0.isEmpty }.joined(separator: " ") }

    mutating func heard(at now: Double) { sound = now }

    mutating func accept(_ words: String, start: Double, end: Double, final: Bool, now: Double) {
        guard start >= finalizedThrough, end >= start else { return }
        let previous = text
        if start != segmentStart {
            consumedWords = 0
            segmentStart = start
        }
        let pieces = words.split(whereSeparator: { $0.isWhitespace })
        segmentWords = pieces.count
        interim = pieces.dropFirst(consumedWords).joined(separator: " ")
        if final {
            if let prefix = pendingPrefix, text.hasPrefix(prefix) {
                let continuation = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if Flow.isStop(continuation) {
                    committed = ""
                    interim = continuation
                }
            }
            committed = text
            interim = ""
            finalizedThrough = end
            consumedWords = 0
            segmentWords = 0
        }
        if previous != text { changed = now; awaitingContinuation = false }
    }

    private var tokens: [String] { Self.words(in: text) }

    static func words(in text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace })
            .map { String($0).trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    mutating func stableNavigation(at time: Double) -> NavigationLead? {
        guard time - changed >= 0.075 else { return nil }
        return firstNavigation()
    }

    mutating func firstNavigation() -> NavigationLead? {
        guard !launched, let (lead, _) = NavigationLead.split(text) else { return nil }
        launched = true
        return lead
    }

    static let needsObject: Set<String> = [
        "i", "a", "an", "the", "that", "this", "my", "your", "me", "to", "for", "on", "in", "with",
        "into", "from", "of", "at", "until", "if", "or", "and", "but", "then", "no", "not",
        "instead", "actually", "please", "um", "uh", "can", "could", "want", "would", "like",
        "open", "launch", "scroll", "type", "write", "click", "search", "show", "find", "go",
        "select", "highlight", "move", "insert", "put", "apri", "scorri", "scrivi", "digita",
        "clicca", "cerca", "cercami", "mostrami", "trova", "vai", "seleziona", "evidenzia",
        "sposta", "un", "una", "uno", "il", "la", "lo", "per", "su", "di", "con", "e", "poi",
        "anzi", "non", "vorrei", "voglio", "devo", "puoi", "fai", "sul", "sulla", "della",
        "ad", "agli", "ai", "al", "alla", "alle", "allo", "che", "come", "da", "dal", "dalla",
        "dei", "del", "delle", "devi", "ed", "ehm", "fammi", "fino", "fra", "gli", "inserisci",
        "le", "ma", "metti", "nel", "nella", "o", "prima", "quindi", "se", "tipo", "tra", "don't"
    ]

    // Never consume a provisional hypothesis. Recheck silence and completeness
    // when the recognizer supplies its definitive text, including corrections.
    var hasInterim: Bool { !interim.isEmpty }

    var partialText: String {
        guard let pendingPrefix, text.hasPrefix(pendingPrefix) else { return text }
        let tail = text.dropFirst(pendingPrefix.count).trimmingCharacters(in: .whitespaces)
        return Flow.isStop(tail) ? tail : text
    }

    mutating func poll(at now: Double, finalize: () -> Void) -> String? {
        if !hasInterim { return take(at: now) }
        var candidate = self
        if candidate.take(at: now) != nil || candidate.awaitingContinuation { finalize() }
        return nil
    }

    mutating func take(at now: Double) -> String? {
        guard !text.isEmpty else { return nil }
        let words = tokens.map { $0.lowercased() }
        let tail = words.last ?? ""
        let normalized = words.joined(separator: " ")
        let shortcut = Shortcut.parse(normalized, typed: true)
        let command = QuickCommand.parse(normalized, submitted: true)
        let scrolling: Bool
        if case .scroll = command { scrolling = true } else { scrolling = false }
        let unfinished = Self.needsObject.contains(tail) && shortcut == nil && !scrolling
        let pause: Double
        if words == ["search", "google"] { pause = 0.65 }
        else if scrolling { pause = 0.36 }
        else if case .tab = shortcut { pause = 0.36 }
        else if case .arrow = shortcut { pause = 0.36 }
        else if case .open(let name) = command {
            pause = name.lowercased() == "google" ? 0.65 : 0.36
        } else if tokens.contains(where: { ["search", "cerca", "cercami", "type", "scrivi", "write", "digita", "detta", "dictate", "insert", "inserisci"].contains($0.lowercased()) }) {
            pause = 0.76
        } else { pause = tokens.count >= 4 ? 0.59 : 0.48 }
        let quiet = now - sound
        let stable = now - changed
        if unfinished {
            awaitingContinuation = quiet >= 1.65 && stable >= 0.15
            if awaitingContinuation { pendingPrefix = text }
            guard awaitingContinuation, quiet >= 7.65, stable >= 6.15 else { return nil }
        } else {
            guard stable >= 0.15, quiet >= pause else { return nil }
        }
        let result = unfinished ? "" : text
        pendingPrefix = nil
        consumedWords = max(consumedWords, segmentWords)
        committed = ""
        interim = ""
        launched = false
        planned = false
        awaitingContinuation = false
        return result
    }
}

// Work in mean-square power. Follow the room level slowly during speech,
// reject short impulses, and let recent loud syllables mask quieter echoes.
struct SpeechActivity {
    private var ambient = -63.0
    private var recent = -85.0
    private var onset = 0.0

    mutating func detect(power: Double, duration: Double, transcribing: Bool) -> Bool {
        guard duration > 0, power.isFinite else { return false }
        let level = 10 * log10(max(power, 1e-10))
        recent = max(recent - 4 * duration, level)
        let exceedsNoise = level > ambient + 9 && level > recent - 24 && level > -56
        let weight = level < ambient ? 0.08 : (transcribing ? 0.002 : 0.023)
        ambient = ambient * (1 - weight) + weight * max(-85, level)
        onset = exceedsNoise || level > -24 ? onset + duration : 0
        return onset >= 0.027
    }
}

private enum Wire: Codable {
    case online, level(Double, Double), error(String)
    case words(String, Double, Double, Bool)
}

@MainActor final class Dictation {
    var partial: (String) -> Void = { _ in }
    var finalText: (String) -> Void = { _ in }
    var incomplete: () -> Void = {}
    var preview: (String) -> Void = { _ in }
    var early: (NavigationLead) -> Void = { _ in }
    var failure: (String) -> Void = { _ in }

    private var process: Process?
    private var lifeline: Pipe?
    private var clock: Task<Void, Never>?
    private var reader: Task<Void, Never>?
    private var window = PhraseWindow()
    private var activity = SpeechActivity()
    private var epoch = UUID()
    private var requestedAt: Double?
    private var online = false
    private var ignoring = false

    func start(locale: String) async throws {
        stop()
        let ticket = epoch
        let allowed = await AVCaptureDevice.requestAccess(for: .audio)
        guard epoch == ticket, !Task.isCancelled else { throw CancellationError() }
        guard allowed else { throw AudioIssue("Allow microphone access in Privacy & Security.") }
        guard let url = Bundle.main.executableURL else { throw AudioIssue("Missing audio helper.") }
        try launch(url, arguments: ["--dictate", locale])
    }

    func launch(_ url: URL, arguments: [String]) throws {
        let child = Process()
        let fromChild = Pipe()
        let toChild = try helperPipe()
        child.executableURL = url
        child.arguments = arguments
        child.standardOutput = fromChild
        child.standardInput = toChild
        child.standardError = FileHandle.nullDevice
        try child.run()
        process = child
        lifeline = toChild
        let ticket = epoch
        let handle = fromChild.fileHandleForReading
        reader = Task { [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self, self.epoch == ticket else { return }
                    let event = try JSONDecoder().decode(Wire.self, from: Data(line.utf8))
                    self.receive(event)
                }
            } catch {}
            guard let self, self.epoch == ticket else { return }
            self.fail("Dictation stopped. Check the input device or type your command.")
        }
        let began = ProcessInfo.processInfo.systemUptime
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard let self, self.epoch == ticket else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if !self.online && now - began > 15 {
                    self.fail("No microphone input. Check the selected microphone and dictation language.")
                    return
                }
                if !self.ignoring, let lead = self.window.stableNavigation(at: now) { self.early(lead) }
                let waiting = self.window.awaitingContinuation
                var flush = false
                let result = self.window.poll(at: now) { flush = true }
                if flush && self.requestedAt == nil {
                    self.requestedAt = now
                    do { try self.lifeline?.fileHandleForWriting.write(contentsOf: Data([10])) }
                    catch { self.fail("Dictation helper disconnected."); return }
                }
                if let start = self.requestedAt, now - start > 5 {
                    self.fail("Dictation did not finalize. Restart listening and try again.")
                    return
                }
                if !waiting && self.window.awaitingContinuation && !self.ignoring { self.partial("Still listening…") }
                if result == nil, !self.ignoring, let input = self.window.planningCandidate(at: now) {
                    self.preview(input)
                }
                if let command = result {
                    if command.isEmpty && !self.ignoring { self.incomplete() }
                    let shouldSubmit = !self.ignoring && !command.isEmpty
                    self.ignoring = false
                    self.partial("")
                    if shouldSubmit { self.finalText(command) }
                }
            }
        }
    }

    private func receive(_ event: Wire) {
        let now = ProcessInfo.processInfo.systemUptime
        switch event {
        case .online: online = true
        case .level(let power, let duration):
            if activity.detect(power: power, duration: duration, transcribing: !window.text.isEmpty) {
                window.heard(at: now)
            }
        case .error(let reason): fail(reason)
        case .words(let value, let begin, let end, let final):
            window.accept(value, start: begin, end: end, final: final, now: now)
            if final || !window.hasInterim { requestedAt = nil }
            if window.text.isEmpty { ignoring = false }
            if !ignoring {
                partial(window.partialText)
            }
        }
    }

    private func fail(_ reason: String) {
        stop()
        failure(reason)
    }

    func discard() {
        ignoring = !window.text.isEmpty
        partial("")
    }

    func stop() {
        epoch = UUID()
        clock?.cancel()
        reader?.cancel()
        try? lifeline?.fileHandleForWriting.close()
        if let process, process.isRunning { process.terminate() }
        lifeline = nil
        process = nil
        requestedAt = nil
        online = false
        ignoring = false
        window = PhraseWindow()
        activity = SpeechActivity()
    }

    deinit { try? lifeline?.fileHandleForWriting.close() }
}

// Only text and timing signals cross the process boundary. Serialize writes so a
// microphone callback and a transcript update can never interleave JSON lines.
private let outputQueue = DispatchQueue(label: "meatproxy.speech.pipe")
private func publish(_ message: Wire) {
    outputQueue.sync {
        do {
            var data = try JSONEncoder().encode(message)
            data.append(10)
            try FileHandle.standardOutput.write(contentsOf: data)
        } catch { exit(1) }
    }
}

private func streamSpeech(_ language: String, requests: AsyncStream<Void>) async throws {
    guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)),
          await DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) })
    else { throw AudioIssue("Install \(language) in System Settings → Keyboard → Dictation.") }

    let recognizer = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
    let engine = AVAudioEngine()
    let node = engine.inputNode
    let input = node.outputFormat(forBus: 0)
    guard input.sampleRate > 0, input.channelCount > 0,
          let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [recognizer]),
          let converter = AVAudioConverter(from: input, to: target) else {
        throw AudioIssue("Select a working microphone in System Settings → Sound.")
    }
    let analyzer = SpeechAnalyzer(modules: [recognizer])
    try await analyzer.prepareToAnalyze(in: target)
    let (frames, feed) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(48))
    try await analyzer.start(inputSequence: frames)
    let finalizer = Task {
        for await _ in requests {
            do { try await analyzer.finalize(through: nil) }
            catch { publish(.error("Dictation could not finish this phrase.")); return }
        }
    }
    defer { finalizer.cancel() }
    var first = true
    node.installTap(onBus: 0, bufferSize: 2048, format: input) { buffer, _ in
        guard buffer.frameLength > 0, buffer.format == input else { return }
        let capacity = ceil(Double(buffer.frameLength) * target.sampleRate / input.sampleRate) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(capacity)) else { return }
        var used = false
        var issue: NSError?
        let status = converter.convert(to: converted, error: &issue) { _, flags in
            if used { flags.pointee = .noDataNow; return nil }
            flags.pointee = .haveData
            used = true
            return buffer
        }
        if status == .error {
            publish(.error("Microphone format changed. Restart dictation."))
            exit(1)
        }
        guard converted.frameLength > 0 else { return }
        if first { first = false; publish(.online) }
        if let samples = buffer.floatChannelData?[0] {
            let count = Int(buffer.frameLength)
            var power: Float = 0
            for i in 0..<count { let x = samples[i * buffer.stride]; power += x * x }
            publish(.level(Double(power) / Double(count), Double(count) / input.sampleRate))
        }
        feed.yield(AnalyzerInput(buffer: converted))
    }
    try engine.start()
    defer { engine.stop(); feed.finish() }
    for try await segment in recognizer.results {
        publish(.words(String(segment.text.characters), segment.range.start.seconds,
                       segment.range.end.seconds, segment.isFinal))
    }
    withExtendedLifetime(analyzer) {}
}

@MainActor func runVoiceHelperIfNeeded() {
    let args = CommandLine.arguments
    guard args.count == 3, args[1] == "--dictate" else { return }
    let (requests, writer) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    DispatchQueue.global().async {
        // Each newline requests a flush. EOF means the parent has gone away.
        while readLine() != nil { writer.yield(()) }
        writer.finish()
        exit(0)
    }
    Task {
        do { try await streamSpeech(args[2], requests: requests) }
        catch { publish(.error(error.localizedDescription)) }
        exit(1)
    }
    dispatchMain()
}
