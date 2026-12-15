import SwiftUI
import Charts
import IOKit.ps

struct Machine {
    var cpu: [Double] = []
    var previous: (Double, Double)?
    var memory = 0.0
    var free = ""
    var power = "AC"
    var apps = [String]()
    mutating func sample() {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var ticks = host_cpu_load_info()
        var size = mach_msg_type_number_t(MemoryLayout.size(ofValue:ticks)/4)
        let result = withUnsafeMutablePointer(to:&ticks) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        if result == KERN_SUCCESS {
            let t = ticks.cpu_ticks
            let all = Double(t.0)+Double(t.1)+Double(t.2)+Double(t.3)
            if let (total,idle) = previous, all > total {
                cpu = Array((cpu + [max(0,min(100,100*(1-(Double(t.2)-idle)/(all-total))))]).suffix(45))
            }
            previous = (all,Double(t.2))
        }
        var vm = vm_statistics64()
        size = mach_msg_type_number_t(MemoryLayout.size(ofValue:vm)/4)
        let ok = withUnsafeMutablePointer(to:&vm) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
                host_statistics64(host,HOST_VM_INFO64,$0,&size)
            }
        }
        if ok == KERN_SUCCESS {
            let pages = Double(vm.active_count)+Double(vm.wire_count)+Double(vm.compressor_page_count)
            memory = pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory)
        }
        if let bytes = try? URL(fileURLWithPath:"/").resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity {
            free = ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)
        }
        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [AnyObject],
           let first = sources.first,
           let info = IOPSGetPowerSourceDescription(snapshot,first)?.takeUnretainedValue() as? [String:Any],
           let charge = info["Current Capacity"] as? Int { power = "\(charge)%" }
        apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName).sorted()
    }
}

struct PerformanceTile: View {
    @State private var data = Machine()
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("CPU",systemImage:"cpu")
                Spacer()
                Text(data.cpu.last.map { String(format:"%.0f%%",$0) } ?? "Sampling…").monospacedDigit()
            }
            Chart(Array(data.cpu.enumerated()),id:\.offset) { i,v in
                AreaMark(x:.value("Sample",i),y:.value("CPU",v)).foregroundStyle(.indigo.opacity(0.12))
                LineMark(x:.value("Sample",i),y:.value("CPU",v)).foregroundStyle(.indigo)
            }.chartYScale(domain:0...100).chartXScale(domain:0...44).chartXAxis(.hidden).frame(height:88)
            LabeledContent("Active, wired & compressed RAM",value:data.memory.formatted(.percent.precision(.fractionLength(0))))
            ProgressView(value:min(data.memory,1))
            LabeledContent("Storage available",value:data.free)
            LabeledContent("Power",value:data.power)
            DisclosureGroup("Running apps (\(data.apps.count))") {
                ForEach(data.apps.indices,id:\.self) { Text(data.apps[$0]) }
            }
        }.task {
            while !Task.isCancelled {
                data.sample()
                do { try await Task.sleep(for:.seconds(2)) } catch { break }
            }
        }
    }
}

struct ControlsTile: View {
    @State private var level = 0.0
    @State private var muted = false
    @State private var issue = ""
    private func volume(_ change: String) -> String? {
        // Only constant commands and an integer bounded by the native slider can reach this API.
        var error: NSDictionary?
        let out = NSAppleScript(source: change)?.executeAndReturnError(&error)
        if error != nil { issue = "Volume unavailable on this device"; return nil }
        return out?.stringValue
    }
    var body: some View {
        VStack(spacing:15) {
            HStack {
                Image(systemName:"speaker.wave.2.fill")
                Slider(value:$level,in:0...100,step:1) { editing in
                    if !editing { _ = volume("set volume output volume \(Int(level))") }
                }.accessibilityLabel("Volume")
                Text("\(Int(level))%").monospacedDigit()
            }
            Toggle("Mute",isOn:Binding(get:{ muted },set:{ value in
                _ = volume(value ? "set volume with output muted" : "set volume without output muted")
                if issue.isEmpty { muted = value }
            }))
            if !issue.isEmpty { Text(issue) }
            HStack {
                ForEach(["Displays","Sound","Battery"],id:\.self) { name in
                    Button(name) {
                        if let link = URL(string:"x-apple.systempreferences:com.apple.\(name)-Settings.extension") {
                            NSWorkspace.shared.open(link)
                        }
                    }
                }
            }
        }.onAppear {
            level = Double(volume("output volume of (get volume settings) as string") ?? "") ?? 0
            muted = volume("output muted of (get volume settings) as string") == "true"
        }
    }
}

struct Countdown: View {
    @ObservedObject var board: Board
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { stamp in
            let value = board.seconds(stamp.date)
            HStack(spacing:24) {
                ZStack {
                    Circle().stroke(.quaternary,lineWidth:6)
                    Circle().trim(from:0,to:Double(value)/Double(max(1,board.duration)))
                        .stroke(.indigo,style:.init(lineWidth:6,lineCap:.round)).rotationEffect(.degrees(-90))
                    Text(String(format:"%02d:%02d",value/60,value%60)).font(.title.monospacedDigit())
                }.frame(width:128,height:128)
                VStack {
                    if value == 0 { Text("Time’s up") }
                    else {
                        Button(board.until == nil ? "Resume" : "Pause") {
                            board.act(board.until == nil ? .resume : .pause)
                        }.buttonStyle(.borderedProminent)
                    }
                    Button("Reset") { board.act(.reset) }
                }
            }.frame(maxWidth:.infinity)
        }
    }
}

struct NumberPad: View {
    @State private var calc = Keypad()
    var body: some View {
        VStack(alignment:.trailing) {
            Text(calc.entry).font(.largeTitle.monospacedDigit()).textSelection(.enabled)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4)) {
                ForEach(["C","±","%","÷","7","8","9","×","4","5","6","−","1","2","3","+","0",".","="],id:\.self) { k in
                    Button { calc.hit(k) } label: { Text(k).frame(maxWidth:.infinity,minHeight:24) }
                        .tint("=+−×÷".contains(k) ? Color.indigo : Color.secondary)
                }
            }
        }
    }
}
