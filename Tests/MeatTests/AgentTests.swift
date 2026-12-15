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
    XCTAssertEqual(screen.captures, 2)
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
