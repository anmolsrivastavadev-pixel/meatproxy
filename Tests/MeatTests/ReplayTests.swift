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
        var launches = [String]()
        var commands = [String]()
        let begin = ProcessInfo.processInfo.systemUptime
        let reader = Task { @MainActor in
            for try await result in speech.results {
                let time = ProcessInfo.processInfo.systemUptime - begin
                window.accept(String(result.text.characters), start: result.range.start.seconds,
                              end: result.range.end.seconds, final: result.isFinal, now: time)
                if case .app(let app) = window.firstNavigation() {
                    launches.append(app.lowercased())
                    print("Early launch", time, app)
                    XCTAssertLessThan(time, 2)
                }
            }
        }
        defer { reader.cancel() }
        while source.framePosition < source.length {
            let chunk = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 800))
            try source.read(into: chunk)
            let values = UnsafeBufferPointer(start: chunk.int16ChannelData![0], count: Int(chunk.frameLength))
            let energy = values.reduce(0.0) { $0 + pow(Double($1) / 32768, 2) }
            let time = Double(source.framePosition) / source.processingFormat.sampleRate
            if energy > 0.0001 * Double(values.count) { window.heard(at: time) }
            sender.yield(AnalyzerInput(buffer: chunk))
            try await Task.sleep(for: .seconds(max(0, begin + time - ProcessInfo.processInfo.systemUptime)))
            if let command = window.take(at: time) {
                print("Dispatched", time, command)
                commands.append(command.lowercased())
            }
        }
        sender.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reader.value
        XCTAssertEqual(launches, ["safari"])
        XCTAssertEqual(commands.compactMap(QuickCommand.parse), [.search("safari", "the best hotels in rome"), .scroll(-560)])
        XCTAssertEqual(commands.count, 2)
    }
}
