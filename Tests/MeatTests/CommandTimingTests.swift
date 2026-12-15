import XCTest
@testable import Meat

// Silence boundaries measured with 251 spoken inputs against Volo 1.2.1.
// At 1.65 seconds an unfinished sentence enters the continuation window.
final class CommandTimingTests: XCTestCase {
    func testEnglishAndItalianBoundaries() {
        let cases: [Double: [String]] = [
            0.36: [
                "open google.com",
                "launch spotify",
                "go to Gmail",
                "vai su YouTube",
                "open a new tab",
                "go to youtube",
                "open google drive",
                "scroll up",
                "scorri su",
                "scroll down.",
                "new tab!",
                "launch Chrome",
                "open Google.com",
                "apri calcolatrice",
                "apri note",
                "apri messaggi",
                "apri musica",
                "apri calendario",
                "apri foto",
                "apri mappe",
                "open Safari",
                "open Google Chrome",
                "open Chrome",
                "open Firefox",
                "open Arc",
                "open YouTube",
                "open Google Drive",
                "open Google Maps",
                "open Gmail",
                "open ChatGPT",
                "open Calculator",
                "open Notes",
                "open Music",
                "open Calendar",
                "open Finder",
                "open Mail",
                "open Maps",
                "open Messages",
                "open Photos",
                "open Spotify",
                "open TextEdit",
                "open Zoom",
                "open Slack",
                "open WhatsApp",
                "open App Store",
                "open Clock",
                "open Reminders",
                "open Pages",
                "open Numbers",
                "open Preview",
            ],
            0.48: [
                "click on “Continue”",
                "start Spotify",
                "avvia Spotify",
                "apri il calendario",
                "pause music",
                "stop it",
                "can you",
                "what is",
                "which one",
                "show me where",
                "could you",
                "stop listening",
                "never mind",
                "please stop",
                "wait",
                "pause",
                "stoppami",
                "ferma",
                "annulla",
                "interrompi",
                "basta così",
                "chiudi",
                "lascia stare",
                "cancella",
                "open https://google.com",
                "open google docs",
                "move left",
                "how many windows",
                "find the button",
                "open settings",
                "close window",
                "switch tab",
                "new window",
                "press cmd t",
                "Stop!",
                "Cancel",
                "abort",
                "fermati",
                "basta",
                "stop now",
                "stop listening",
                "no stop",
                "google C++",
                "google for flights",
                "look up London",
                "highlight Save",
                "mark Save",
                "click on Save",
                "show me Save",
                "where is Save",
                "find Save",
                "point to Save",
                "double click Save",
                "right click Save",
                "evidenzia Salva",
                "mostra Salva",
                "mostrami Salva",
                "dov’è Salva",
                "clicca su Salva",
                "Press Return",
                "start Safari",
                "open Edge",
                "open Brave",
                "open YouTube.com",
                "open GitHub",
                "open Netflix",
                "open Reddit",
                "open LinkedIn",
                "open Discord",
                "open FaceTime",
                "open Terminal",
                "open Settings",
                "open Weather",
                "open Unknown",
            ],
            0.59: [
                "open safari and then scroll down",
                "look up weather on google",
                "Open Chrome instead open Safari",
                "click Save actually click Cancel",
                "new tab and go to google",
                "open Maps, no, Safari",
                "open calculator and scroll down",
                "open Safari then new tab",
                "open Safari then click on Save",
                "what is the time",
                "open YouTube and play the first video",
                "open Safari instead Firefox",
                "open notes no calendar",
                "open notes actually open calendar",
                "open safari and then open notes",
                "scroll down and then scroll up",
                "show me where the icon is",
                "what is on my screen",
                "what do you see",
                "tell me the time",
                "scroll down and click Save",
                "scroll up then click Save",
                "Open Safari actually Chrome",
                "apri safari anzi chrome",
                "Open Safari, no, open Chrome",
                "show me where Save is",
                "click the Save button",
                "click Save and then close",
                "dove si trova Salva",
                "fai clic su Salva",
            ],
            0.65: [
                "Search Google",
                "go to Google",
                "open Google",
            ],
            0.76: [
                "open safari then search google for London",
                "go to Chrome and search for pizza",
                "apri safari poi cerca Roma",
                "open safari and search for pizza on google",
                "open google chrome and search Google for C++",
                "Open Safari, and then search for Rome",
                "search flights on google",
                "search on Google for pizza",
                "search Google for books and read the first",
                "search for Rome actually Milan",
                "write no actually yes",
                "where is the search box",
                "type hello world",
                "Search Youtube for jazz",
                "open youtube and search for jazz",
                "Search Google for birds on Google",
                "search google for the best",
                "search for the name and choose the first",
                "search Google for pizza and click the first result",
                "search Google for espresso and coffee",
                "write a message",
                "open notes and write hello",
                "Open Safari and then search Google for Rome",
                "Open a new tab and search for cats",
                "new tab and then search Google for mars",
                "scorri giù e poi cerca Milano",
                "apri una nuova scheda e cerca voli",
                "search flights",
                "search for cats on google",
                "Search Google for cats and dogs",
                "cerca su Google",
                "cercami su Google roma",
                "cerca voli",
                "cerca voli su Google",
                "cerca su Google C++",
                "Open Google and search for dogs",
                "Open Chrome and search for cars",
                "open youtube and search for songs",
                "Apri Google Chrome e cerca su Google Roma",
                "Open Safari and search Google for the best hotels in Rome.",
                "Open Safari and search for flowers and click the first one",
                "type hello",
                "write a note",
            ],
            1.65: [
                "open safari and search for the best restaurants near me",
                "open Safari actually",
                "new tab and then",
                "cancel please",
                "tell me",
                "how do i",
                "Open Safari and then search Google for flights to",
                "Search Google for flights from",
                "click on the",
                "Scroll down and then",
                "Find the label and",
                "Open Google Chrome and",
                "turn off the",
                "Search Google for the",
                "open safari and then",
                "Open Safari and search for",
                "show me",
                "show me the",
                "what is this",
                "please",
                "open a",
                "type in this",
                "go to",
                "highlight the",
                "select",
                "scroll",
                "no",
                "non",
                "apri un",
                "apri la",
                "apri il",
                "seleziona",
                "vai",
                "cercami",
                "digita",
                "mostrami",
                "apri Safari e poi",
                "Open Spotify, then",
                "click on",
                "fai clic su",
                "highlight a",
                "stop please",
                "cancel that",
                "click that",
                "Open Safari and",
                "click send and then",
                "open Safari and actually",
                "search google for",
                "search for",
                "Apri Safari e cerca su",
                "open",
            ],
        ]
        for (boundary, phrases) in cases {
            for phrase in phrases {
                var window = PhraseWindow()
                window.accept(phrase, start: 0, end: 1, final: false, now: 1)
                window.heard(at: 1)
                XCTAssertNil(window.take(at: 1 + boundary - 0.001), phrase)
                XCTAssertFalse(window.awaitingContinuation, phrase)
                let output = window.take(at: 1 + boundary + 0.001)
                if boundary == 1.65 {
                    XCTAssertNil(output, phrase)
                    XCTAssertTrue(window.awaitingContinuation, phrase)
                } else {
                    XCTAssertEqual(output, phrase, phrase)
                }
            }
        }
    }

    func testEarlyNavigationOnlyOnce() {
        let inputs: [(String, NavigationLead, String)] = [
            ("open a new tab and search for cats", .tab, "search for cats"),
            ("nuova scheda e poi cerca voli", .tab, "cerca voli"),
            ("scroll down and click Save", .scroll(-560), "click Save"),
            ("scroll up then click Save", .scroll(560), "click Save"),
            ("scorri giù e poi cerca Milano", .scroll(-560), "cerca Milano"),
            ("open Safari and click Save", .app("Safari"), "click Save")
        ]
        for (phrase, action, remainder) in inputs {
            var window = PhraseWindow()
            window.accept(phrase, start: 0, end: 1, final: false, now: 1)
            XCTAssertEqual(window.firstNavigation(), action)
            XCTAssertNil(window.firstNavigation())
            XCTAssertEqual(action.remaining(phrase), remainder)
        }
        for phrase in ["click Send and wait", "scroll down and actually stop", "new tab and no", "type hello then"] {
            XCTAssertNil(NavigationLead.split(phrase))
        }
    }

    func testContinuationAfterPause() {
        var window = PhraseWindow()
        window.accept("Apri Google e cerca", start: 0, end: 1, final: true, now: 1)
        window.heard(at: 1)
        XCTAssertEqual(window.firstNavigation(), .app("Google"))
        XCTAssertNil(window.take(at: 4))
        XCTAssertTrue(window.awaitingContinuation)
        window.accept("su Google Parigi", start: 4, end: 5, final: true, now: 5)
        XCTAssertFalse(window.awaitingContinuation)
        XCTAssertNil(window.firstNavigation())
        XCTAssertEqual(window.take(at: 6).flatMap(QuickCommand.parse), .search(nil, "Parigi"))
    }
}

extension CommandTimingTests {
    @MainActor func testOnlyFinalSpeechCanReleaseVisualPlan() async throws {
        var window = PhraseWindow()
        let text = "show me the font size"
        window.accept(text, start: 0, end: 1, final: false, now: 1)
        window.heard(at: 1)
        XCTAssertNil(window.planningCandidate(at: 1.1))
        XCTAssertEqual(window.planningCandidate(at: 1.35), text)
        XCTAssertNil(window.planningCandidate(at: 1.4))
        let gate = SpeechConfirmation(text)
        let work = Task { try await gate.wait() }
        gate.resolve("show me the font family")
        gate.resolve(text)
        do { try await work.value; XCTFail("A revised transcript released a stale plan") }
        catch is CancellationError {}
        let accepted = SpeechConfirmation(text)
        accepted.resolve(text)
        try await accepted.wait()
    }
}
