import SwiftUI
import Charts

struct BoardView: View {
    @ObservedObject var board: Board
    var compact: Bool
    var body: some View {
        if board.visible && !compact {
            let frame = NSScreen.main?.visibleFrame ?? .zero
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    if board.loading { ProgressView().controlSize(.small) }
                    Text(board.active?.rawValue.capitalized ?? "Panel").fontWeight(.semibold)
                    Spacer()
                    if board.loading {
                        Button("Cancel") { board.cancel(); board.note = "Cancelled" }
                    } else if board.active != .timer {
                        Button("Refresh",systemImage:"arrow.clockwise") { board.refresh() }.labelStyle(.iconOnly)
                    }
                    Button("Pin",systemImage:board.pinned ? "pin.fill":"pin") { board.pinned.toggle() }.labelStyle(.iconOnly)
                    Button("Expand",systemImage:board.expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right") { board.expanded.toggle() }.labelStyle(.iconOnly)
                    Button("Close",systemImage:"xmark") { board.clear() }.labelStyle(.iconOnly)
                }.buttonStyle(.borderless)
                if !board.note.isEmpty { Text(board.note).font(.caption).foregroundStyle(.secondary) }
                if let text = board.pending {
                    Text(verbatim:String(text.suffix(320))).lineLimit(3)
                    HStack {
                        Button("Cancel") { board.cancel(); board.note = "" }
                        Button("Generate") { board.confirm() }.buttonStyle(.borderedProminent)
                    }
                }
                if !board.tiles.isEmpty {
                    ScrollView {
                        VStack(alignment:.leading,spacing:14) {
                            ForEach(board.tiles.indices,id:\.self) { i in
                                TileView(tile:board.tiles[i],board:board)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).id(board.revision)
                    }.frame(height:min(max(120,frame.height-320),board.expanded ? 580 : height))
                }
            }.padding(18).frame(width:min(max(380,frame.width-30),board.expanded ? 820 : 458))
                .glassEffect(.regular,in:.rect(cornerRadius:25))
                .animation(.spring(duration:0.25),value:board.expanded)
                .transition(.move(edge:.bottom).combined(with:.opacity))
        }
    }
    private var height: CGFloat {
        switch board.active {
        case .timer,.controls: return 150
        case .calculator: return 270
        default: return 310
        }
    }
}

struct TileView: View {
    let tile: Tile
    let board: Board
    @State private var done = Set<Int>()
    @State private var day = Date()
    @State private var answers = [Int:String]()
    @State private var levels = [Int:Double]()
    @State private var selected = 0
    @State private var search = ""
    @State private var reverse = false
    private var rows: [String] { tile.items ?? [] }
    private var numbers: [Double] { tile.values ?? [] }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let title = tile.title { Text(verbatim:title).font(.headline) }
            switch tile.kind {
            case .calendar:
                DatePicker(rows.first ?? "Choose a date", selection:$day, displayedComponents:.date)
                    .datePickerStyle(.graphical)
            case .form:
                Text("Local draft only · Never enter secrets").font(.caption)
                ForEach(rows.indices,id:\.self) { i in
                    TextField(rows[i],text:Binding(get:{answers[i] ?? ""},set:{answers[i]=$0}))
                }
            case .slider:
                ForEach(rows.indices,id:\.self) { i in
                    HStack {
                        Text(verbatim:rows[i])
                        Slider(value:Binding(get:{levels[i] ?? 50},set:{levels[i]=$0}),in:0...100)
                        Text("\(Int(levels[i] ?? 50))").monospacedDigit()
                    }
                }
            case .choices:
                Picker("Options",selection:$selected) {
                    ForEach(rows.indices,id:\.self) { i in Text(verbatim:rows[i]).tag(i) }
                }.pickerStyle(.segmented)
            case .calculator: NumberPad()
            case .performance: PerformanceTile()
            case .controls: ControlsTile()
            case .timer: Countdown(board:board)
            case .group:
                ForEach(Array((tile.children ?? []).enumerated()),id:\.offset) { _,child in
                    AnyView(TileView(tile:child,board:board))
                }
            case .line,.area,.donut,.bar:
                Chart(numbers.indices,id:\.self) { i in
                    let x = PlottableValue.value("Label",rows[i])
                    let y = PlottableValue.value("Value",numbers[i])
                    switch tile.kind {
                    case .donut: SectorMark(angle:y,innerRadius:.ratio(0.64)).foregroundStyle(by:x)
                    case .line: LineMark(x:x,y:y)
                    case .bar: BarMark(x:x,y:y)
                    default: AreaMark(x:x,y:y)
                    }
                }.frame(height:180)
            case .comparison,.table:
                HStack {
                    TextField("Filter rows",text:$search)
                    Button(reverse ? "Z → A":"A → Z") { reverse.toggle() }
                }
                Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:8) {
                    ForEach(sorted.indices,id:\.self) { i in
                        GridRow {
                            let cells = sorted[i].components(separatedBy:"|")
                            ForEach(cells.indices,id:\.self) { j in Text(verbatim:cells[j]) }
                        }
                    }
                }
            case .code:
                ScrollView(.horizontal) { Text(verbatim:rows.joined(separator:"\n")).font(.body.monospaced()).textSelection(.enabled) }
            default:
                ForEach(rows.indices,id:\.self) { i in
                    switch tile.kind {
                    case .checklist,.toggle:
                        Toggle(isOn:Binding(get:{ done.contains(i) },set:{ if $0 { done.insert(i) } else { done.remove(i) } })) { Text(verbatim:rows[i]) }
                    case .timeline: Label(rows[i],systemImage:"\(i+1).circle")
                    case .progress: ProgressView(value:numbers[i]) { Text(verbatim:rows[i]) }
                    case .accordion: DisclosureGroup("Part \(i+1)") { Text(verbatim:rows[i]) }
                    default: Text(verbatim:rows[i]).textSelection(.enabled)
                    }
                }
            }
        }
    }
    private var sorted: [String] {
        rows.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }.sorted(by:{ reverse ? $0 > $1 : $0 < $1 })
    }
}
