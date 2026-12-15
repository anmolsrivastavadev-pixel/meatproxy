import SwiftUI
import XCTest
@testable import Meat

private final class StubPanels: PanelProvider {
    let streamed = XCTestExpectation(description: "First panel rendered")
    let finished = XCTestExpectation(description: "Late response returned")
    private let gate = AsyncStream<Void>.makeStream()
    func finish() { gate.continuation.finish() }
    var requests: [String] = []
    @MainActor func panels(_ prompt: String, receive: @escaping (String) -> Void) async throws -> String {
        requests.append(prompt)
        let row = #"{"kind":"text","items":["first"]}"#
        receive(row+"\n")
        streamed.fulfill()
        for await _ in gate.stream {}
        defer { finished.fulfill() }
        return row+"\n"+row
    }
}

final class PanelTests: XCTestCase {
    func testNestedAndSplit() throws {
        var stream = PanelStream()
        XCTAssertEqual(try stream.feed(#"{"kind":"group","children":["#),[])
        let tiles = try stream.feed(#"{"kind":"line","items":["A"],"values":[2]}]}"#+"\n")
        XCTAssertEqual(tiles.first?.children?.first?.values,[2])
    }
    func testRejectUnsafe() {
        for invalid in [#"{"kind":"controls"}"#, #"{"kind":"text","items":["test"],"action":"shell"}"#,
                        #"{"kind":"group","children":[{"kind":"timer"}]}"#, #"{"kind":"bar","items":["x"],"values":[]}"#,
                        #"{"kind":"progress","items":["x"],"values":[10]}"#, "{", String(repeating:"a",count:20000)] {
            XCTAssertThrowsError(try Tile.parse(invalid))
        }
    }
    func testRoute() {
        XCTAssertEqual(PanelIntent.route("Create a timer for 25 minutes",active:nil),.clock(1500))
        XCTAssertEqual(PanelIntent.route("Add 2 minutes",active:.timer),.adjust(120))
        XCTAssertEqual(PanelIntent.route("Build me a calculator",active:nil),.local(.calculator))
        XCTAssertNil(PanelIntent.route("Open Calculator",active:nil))
        XCTAssertEqual(PanelIntent.route("Show me my Mac's performance",active:nil),.local(.performance))
    }
    func testCalculator() {
        var calc = Keypad()
        for key in ["2","×","3","="] { calc.hit(key) }
        XCTAssertEqual(calc.entry,"6")
        for key in ["÷","0","="] { calc.hit(key) }
        XCTAssertEqual(calc.entry,"Error")
    }
    @MainActor func testRenderingAndDispatch() async {
        _ = NSApplication.shared
        let board = Board(StubPanels())
        board.act(.local(.calculator))
        let view = NSHostingView(rootView: BoardView(board:board,compact:false))
        XCTAssertGreaterThan(view.fittingSize.height,100)
        board.act(.dismiss)
        XCTAssertFalse(board.visible)
    }
    @MainActor func testStreamingAndCancellation() async throws {
        let provider = StubPanels()
        let board = Board(provider)
        board.act(.generate,text:"Explain waves")
        XCTAssertTrue(provider.requests.isEmpty)
        board.confirm()
        await fulfillment(of: [provider.streamed], timeout: 5)
        XCTAssertEqual(board.tiles.count,1)
        board.clear()
        provider.finish()
        await fulfillment(of: [provider.finished], timeout: 5)
        XCTAssertTrue(board.tiles.isEmpty)
        XCTAssertFalse(board.loading)
    }
}

extension PanelTests {
    @MainActor func testTimerFollowUps() async {
        let board = Board(StubPanels())
        board.act(.clock(120))
        board.act(.pause)
        XCTAssertNil(board.until)
        board.act(.adjust(60))
        XCTAssertEqual(board.duration,180)
        board.act(.resume)
        XCTAssertNotNil(board.until)
        board.act(.reset)
        XCTAssertEqual(board.left,180)
        board.clear()
        XCTAssertFalse(board.visible)
    }

    @MainActor func testAllGeneratedViews() async throws {
        _ = NSApplication.shared
        for kind in Tile.Kind.allCases where ![.timer,.calculator,.performance,.controls,.group].contains(kind) {
            let numeric = [Tile.Kind.line,.bar,.area,.donut,.progress].contains(kind)
            let tile = Tile(kind:kind,items:["One","Two"],values:numeric ? [0.2,0.3] : nil)
            let data = try JSONEncoder().encode(tile)
            let checked = try Tile.parse(String(decoding:data,as:UTF8.self))
            let host = NSHostingView(rootView:TileView(tile:checked,board:Board(StubPanels())))
            XCTAssertGreaterThan(host.fittingSize.height,0,"\(kind)")
        }
    }
}

extension PanelTests {
    @MainActor func testLiveCodexPanels() async throws {
        guard ProcessInfo.processInfo.environment["MEATPROXY_LIVE_PANELS"] == "1" else {
            throw XCTSkip("Opt in to a text-only Codex prompt with MEATPROXY_LIVE_PANELS=1")
        }
        let client = OperatorClient()
        defer { client.close() }
        let connected = try await client.connect()
        guard connected else { return XCTFail("Sign in through Codex") }
        var deltas = 0
        let reply = try await client.panels("Return exactly one bar chart object for sample data Monday 3, Tuesday 7, Wednesday 4. Use kind bar, items and values.") { _ in deltas += 1 }
        var stream = PanelStream()
        let tiles = try stream.feed(reply + "\n")
        XCTAssertEqual(tiles.first?.kind, .bar)
        XCTAssertEqual(tiles.first?.values,[3,7,4])
        XCTAssertGreaterThan(deltas,0)
        _ = NSApplication.shared
        let board = Board(client)
        board.tiles = tiles
        let host = NSHostingView(rootView: BoardView(board:board,compact:false))
        let size = host.fittingSize
        XCTAssertGreaterThan(size.height,180)
        XCTAssertGreaterThan(size.width,300)
        host.setFrameSize(size)
        host.layoutSubtreeIfNeeded()
        print("Live chart panel dimensions:",size)
        print("Codex panel deltas received:",deltas)
    }
}
