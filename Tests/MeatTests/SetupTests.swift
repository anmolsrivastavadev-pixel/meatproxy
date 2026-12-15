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
