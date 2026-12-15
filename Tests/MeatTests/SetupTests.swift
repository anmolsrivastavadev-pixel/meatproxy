import SwiftUI
import Vision
import XCTest
@testable import Meat

final class SetupTests: XCTestCase {
    @MainActor func testSetupStates() async throws {
        _ = NSApplication.shared
        let flow = Flow()
        for (busy, signed, title) in [(false,false,"Sign in with ChatGPT"), (true,false,"Connecting"), (false,true,"Open meatproxy")] {
            flow.checking = busy
            flow.signedIn = signed
            let renderer = ImageRenderer(content: Console(flow: flow, open: {}, restart: {}).background(Color.white).environment(\.colorScheme, .light))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let request = VNRecognizeTextRequest()
            request.regionOfInterest = CGRect(x: 0, y: 0, width: 1, height: 0.17)
            try VNImageRequestHandler(cgImage: image).perform([request])
            let labels = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            print("SETUP", labels)
            XCTAssertTrue(labels.contains { $0.contains(title) })
        }
    }
}

extension SetupTests {
    @MainActor func testSetupReadingOrderAndPositions() throws {
        _ = NSApplication.shared
        let flow = Flow()
        flow.signedIn = true
        flow.accountInfo = "Codex connected"
        for granted in [false, true] {
            flow.updateAccess(screen: granted, control: granted)
            let screen = Console(flow: flow, open: {}, restart: {})
            let renderer = ImageRenderer(content: screen.background(Color.white).environment(\.colorScheme, .light))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 960)
            XCTAssertEqual(image.height, 1270)
            let scan = VNRecognizeTextRequest()
            try VNImageRequestHandler(cgImage: image).perform([scan])
            let rows = scan.results ?? []
            for (label, position) in [("Control your Mac",190), ("ChatGPT",249), ("Screen Recording",314),
                                      ("Accessibility",377), ("Sign-in via Codex",609)] {
                let match = rows.first { $0.topCandidates(1).first?.string.contains(label) == true }
                XCTAssertNotNil(match, label)
                if let match {
                    XCTAssertEqual((1 - match.boundingBox.midY) * 635, CGFloat(position), accuracy: 3, label)
                }
            }
            XCTAssertEqual(rows.filter { $0.topCandidates(1).first?.string == "Allow" }.count, granted ? 0 : 2)
        }
    }
}

extension SetupTests {
    @MainActor func testPreferencesShowActiveModelAndInstructions() throws {
        _ = NSApplication.shared
        let flow = Flow()
        let model = try XCTUnwrap(VisualModel(["model":"VisionModel", "inputModalities":["image"]]))
        flow.models = [model]
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let view = Console(flow: flow, open: {}, restart: {}, custom: true)
            .defaultAppStorage(defaults).background(Color.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let scan = VNRecognizeTextRequest()
        try VNImageRequestHandler(cgImage: XCTUnwrap(renderer.cgImage)).perform([scan])
        let labels = (scan.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        for phrase in ["VisionModel", "Custom instructions", "Automatic execution", "Done"] {
            XCTAssertTrue(labels.contains { $0.contains(phrase) }, phrase)
        }
    }
}
