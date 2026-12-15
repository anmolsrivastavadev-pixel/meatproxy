import AppKit
import XCTest

@testable import Meat

@MainActor
private final class TestScreen: OperatorScreen {
  var image = Data()
  var captures = 0
  var actions = [String]()
  func capture() async throws -> Snapshot {
    captures += 1
    return Snapshot(jpeg: image, width: 256, height: 256, app: "Synthetic", bounds: CGRect(x: 0, y: 0, width: 256, height: 256))
  }
  func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
    actions.append(step.op)
  }
}

final class AgentTests: XCTestCase {
  func testRejectsUnknownOperationAndOverlongPlan() throws {
    let unknown = #"{"message":"test","actions":[{"op":"shell"}]}"#
    XCTAssertThrowsError(try DesktopPlan.parse(unknown))
    let steps = Array(repeating: #"{"op":"observe"}"#, count: 11).joined(separator: ",")
    XCTAssertThrowsError(try DesktopPlan.parse("{\"message\":\"test\",\"actions\":[\(steps)]}"))
    XCTAssertTrue(JSONSerialization.isValidJSONObject(DesktopPlan.schema))
  }

  @MainActor func testReobservesAfterExecuting() async throws {
    let screen = TestScreen()
    let answer = try await OperatorClient().drive(screen, status: { _ in }) { _, batch in
      if batch == 0 {
        return DesktopPlan(actions: [DesktopStep(op: "click", x: 1, y: 2)], message: "Click")
      }
      return DesktopPlan(actions: [], message: "Done")
    }
    XCTAssertEqual(answer, "Done")
    XCTAssertEqual(screen.captures, 3) // One local recheck before replanning on an unchanged image.
    XCTAssertEqual(screen.actions, ["click"])
  }

  @MainActor func testIgnoreLateBatchAfterCancellation() async throws {
    let screen = TestScreen()
    let client = OperatorClient()
    do {
      _ = try await client.drive(screen, status: { _ in }) { _, _ in
        client.cancel()
        return DesktopPlan(actions: [DesktopStep(op: "click", x: 1, y: 2)], message: "Click")
      }
      XCTFail("Expected cancellation")
    } catch is CancellationError {}
    XCTAssertTrue(screen.actions.isEmpty)
  }

  @MainActor func testRepeatedActionOnSameFrameStops() async throws {
    let screen = TestScreen()
    do {
      _ = try await OperatorClient().drive(screen, status: { _ in }) { _, _ in
        DesktopPlan(actions: [DesktopStep(op: "click", x: 4, y: 7)], message: "Click")
      }
      XCTFail("Should stop")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("progress"))
      XCTAssertEqual(screen.actions.count, 1)
    }
  }

  @MainActor func testOptionalVisualProbe() async throws {
    guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_VISION"] == "1" else {
      throw XCTSkip("Opt in to send a synthetic red square to Codex. Uses account quota.")
    }
    let screen = TestScreen()
    let pixels = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256,
      pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: pixels)).cgContext
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
    screen.image = try XCTUnwrap(pixels.representation(using: .jpeg, properties: [:]))
    let client = OperatorClient()
    defer { client.close() }
    let account = try await client.connect()
    XCTAssertTrue(account)
    let result = try await client.run("Name the solid color in English. Return no actions.",
      desktop: screen, instructions: "", model: "", speed: "default", status: { _ in })
    XCTAssertTrue(result.lowercased().contains("red"))
    XCTAssertTrue(screen.actions.isEmpty)
  }

  @MainActor func testOptionalAccountProbe() async throws {
    guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_CODEX"] == "1" else {
      throw XCTSkip("Opt in to check ChatGPT sign-in without sending a model request.")
    }
    let client = OperatorClient()
    defer { client.close() }
    let signedIn = try await client.connect()
    XCTAssertTrue(signedIn)
  }
}

@MainActor private final class ButtonScene: OperatorScreen {
  var performed: [DesktopStep] = []
  var captures = 0
  func capture() async throws -> Snapshot {
    captures += 1
    let canvas = CGRect(x: 0, y: 0, width: 1280, height: 800)
    let image = NSImage(size: canvas.size, flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      NSColor.systemBlue.setFill()
      NSBezierPath(roundedRect: CGRect(x: 840, y: 200, width: 120, height: 80), xRadius: 12, yRadius: 12).fill()
      return true
    }
    let pixels = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    let data = try XCTUnwrap(NSBitmapImageRep(cgImage: pixels).representation(using: .jpeg, properties: [:]))
    return Snapshot(jpeg: data, width: pixels.width, height: pixels.height, app: "Demo", bounds: canvas)
  }
  func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
    XCTAssertEqual(step.op, "mark")
    let point = try frame.point(step.x, step.y)
    print("Synthetic target", point)
    XCTAssertTrue(CGRect(x: 840, y: 520, width: 120, height: 80).contains(point))
    performed.append(step)
  }
}

extension AgentTests {
  @MainActor func testTargetLocation() async throws {
    guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_VISION"] == "1" else {
      throw XCTSkip("Opt in to locate a simulated button using Codex.")
    }
    let scene = ButtonScene()
    let client = OperatorClient()
    defer { client.close() }
    _ = try await client.run("Mark the center of the blue button with a single mark action, then reply done.",
      desktop: scene, instructions: "", model: "", speed: "default", status: { _ in })
    XCTAssertEqual(scene.captures, 1)
    XCTAssertEqual(scene.performed.count, 1)
  }
}

extension AgentTests {
  @MainActor func testItalianLabelCoordinates() async throws {
    let canvas = NSImage(size: NSSize(width: 1440, height: 900), flipped: false) { area in
      NSColor.white.setFill()
      area.fill()
      let title = NSAttributedString(string: "Salva", attributes: [
        .font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
      title.draw(at: NSPoint(x: 600, y: 200))
      return true
    }
    let image = try XCTUnwrap(canvas.cgImage(forProposedRect: nil, context: nil, hints: nil))
    let bytes = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
    let hits = try await MacDesktop.find("Salva", image: bytes)
    XCTAssertEqual(hits.count, 1)
    let match = try XCTUnwrap(hits.first)
    XCTAssertTrue((600...680).contains(match.x * 1440))
    XCTAssertTrue((650...700).contains(match.y * 900))
  }
}

extension AgentTests {
  @MainActor func testPreviewWaitsForFinalSpeechBeforeClicking() async throws {
    for confirmed in [false, true] {
      let screen = TestScreen()
      let gate = SpeechConfirmation("Select the first row")
      let planned = expectation(description: "First plan returned")
      let task = Task { @MainActor in
        try await OperatorClient().drive(screen, speech: gate, status: { _ in }) { _, index in
          if index == 0 {
            planned.fulfill()
            return DesktopPlan(actions: [DesktopStep(op: "click", x: 1, y: 2)], message: "Click")
          }
          return DesktopPlan(actions: [], message: "Done")
        }
      }
      await fulfillment(of: [planned], timeout: 2)
      XCTAssertTrue(screen.actions.isEmpty)
      gate.resolve(confirmed ? gate.phrase : "Select the second row")
      do {
        _ = try await task.value
        XCTAssertTrue(confirmed)
      } catch is CancellationError { XCTAssertFalse(confirmed) }
      XCTAssertEqual(screen.actions, confirmed ? ["click"] : [])
    }
  }

  @MainActor func testPreviewDefaultRespectsOptOut() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    XCTAssertTrue(Flow.planningEnabled(prefs))
    prefs.set(false, forKey: "planDuringSpeech")
    XCTAssertFalse(Flow.planningEnabled(prefs))
  }
}

// Stop at the first validated action. No real screen data or input events.
@MainActor private final class LaunchScene: OperatorScreen {
  struct Observed: Error {}
  var first: DesktopStep?
  func capture() async throws -> Snapshot { try await ButtonScene().capture() }
  func perform(_ step: DesktopStep, in frame: Snapshot) async throws {
    first = step
    throw Observed()
  }
}

extension AgentTests {
  @MainActor func testOffscreenLaunchPlanning() async throws {
    guard ProcessInfo.processInfo.environment["MEATPROXY_CHECK_VISION"] == "1" else {
      throw XCTSkip("Opt in to check launch planning with a synthetic screen.")
    }
    let client = OperatorClient()
    defer { client.close() }
    for (prompt, targets) in [("Open Discord", ["discord"]),
                              ("Open Monkeytype", ["safari", "google chrome", "chrome", "firefox", "arc", "brave", "microsoft edge"])] {
      client.reset()
      let scene = LaunchScene()
      do {
        _ = try await client.run(prompt, desktop: scene, instructions: "", model: "", speed: "default", status: { _ in })
      } catch is LaunchScene.Observed {}
      let action = try XCTUnwrap(scene.first)
      print("First action", prompt, action.op, action.text ?? "")
      XCTAssertEqual(action.op, "open")
      XCTAssertTrue(targets.contains(action.text?.lowercased() ?? ""), prompt)
    }
  }
}

extension AgentTests {
  func testHelperDisconnectReturnsWriteError() throws {
    let pipe = try helperPipe()
    let output = pipe.fileHandleForWriting
    XCTAssertEqual(fcntl(output.fileDescriptor, F_GETNOSIGPIPE), 1)
    try pipe.fileHandleForReading.close()
    XCTAssertThrowsError(try output.write(contentsOf: Data([10])))
  }
}
