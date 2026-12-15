import AVFoundation
import Speech
import XCTest
@testable import Meat

final class ReplayTests: XCTestCase {
    @MainActor func testRecordedCommands() async throws {
        guard let path = ProcessInfo.processInfo.environment["MEATPROXY_REPLAY"] else {
            throw XCTSkip("Provide a 16 kHz mono PCM WAV for the optional dictation replay.")
        }
        let source = try AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatInt16, interleaved: true)
        let speech = DictationTranscriber(locale: Locale(identifier: "en-US"), preset: .progressiveLongDictation)
        let analyzer = SpeechAnalyzer(modules: [speech])
        let (input, sender) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.prepareToAnalyze(in: source.processingFormat)
        try await analyzer.start(inputSequence: input)
        var window = PhraseWindow()
        var activity = SpeechActivity()
        var flushing = false
        var launches = [String]()
        var commands = [String]()
        // As in the microphone helper, keep feeding frames while a phrase finalizes.
        let (requests, flushes) = AsyncStream<Void>.makeStream()
        let worker = Task {
            for await _ in requests {
                try await analyzer.finalize(through: nil)
            }
        }
        defer { flushes.finish(); worker.cancel() }
        let begin = ProcessInfo.processInfo.systemUptime
        let reader = Task { @MainActor in
            for try await result in speech.results {
                let time = ProcessInfo.processInfo.systemUptime - begin
                window.accept(String(result.text.characters), start: result.range.start.seconds,
                              end: result.range.end.seconds, final: result.isFinal, now: time)
                if result.isFinal { flushing = false }
            }
        }
        defer { reader.cancel() }
        while source.framePosition < source.length {
            let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 320))
            try source.read(into: chunk)
            let values = UnsafeBufferPointer(start: chunk.int16ChannelData![0], count: Int(chunk.frameLength))
            let energy = values.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
            let time = Double(source.framePosition) / source.processingFormat.sampleRate
            if activity.detect(power: energy / Double(values.count),
                               duration: Double(values.count) / source.processingFormat.sampleRate,
                               transcribing: !window.text.isEmpty) { window.heard(at: time) }
            sender.yield(AnalyzerInput(buffer: chunk))
            try await Task.sleep(for: .seconds(max(0, begin + time - ProcessInfo.processInfo.systemUptime)))
            if case .app(let app) = window.stableNavigation(at: time) {
                launches.append(app.lowercased())
                print("Early launch", time, app)
                XCTAssertLessThan(time, 2)
            }
            var flush = false
            let result = window.poll(at: time) { flush = true }
            if flush && !flushing {
                flushing = true
                flushes.yield(())
            }
            if let command = result {
                print("Dispatched", time, command)
                commands.append(command.lowercased())
            }
        }
        flushes.finish()
        sender.finish()
        try await worker.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader.value
        XCTAssertEqual(launches, ["safari"])
        XCTAssertEqual(commands.compactMap(QuickCommand.parse), [.search("safari", "the best hotels in rome"), .scroll(-560)])
        XCTAssertEqual(commands.count, 2)
    }
}
