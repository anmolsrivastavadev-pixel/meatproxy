import SwiftUI

// A target/action control keeps mouse delivery independent of SwiftUI gesture state.
struct Pad: NSViewRepresentable {
    var symbol: String
    var name: String
    var tinted = false
    var tap: () -> Void

    final class Receiver: NSObject {
        var invoke: (() -> Void)?
        @objc func hit(_ button: NSButton) { invoke?() }
    }
    func makeCoordinator() -> Receiver { Receiver() }
    func makeNSView(context: Context) -> NSButton {
        let control = NSButton(title: "", target: context.coordinator, action: #selector(Receiver.hit(_:)))
        control.imagePosition = .imageOnly
        control.isBordered = false
        control.setButtonType(.momentaryPushIn)
        return control
    }
    func updateNSView(_ control: NSButton, context: Context) {
        context.coordinator.invoke = tap
        control.image = symbol.isEmpty ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
        control.contentTintColor = tinted ? .white : .labelColor
        control.toolTip = name
        control.setAccessibilityLabel(name)
    }
}

struct Strip: View {
    @ObservedObject var flow: Flow
    @FocusState private var typing: Bool
    let resize: (CGSize) -> Void
    private var hasText: Bool { !flow.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var showsFeedback: Bool {
        !flow.small && (flow.busy || !flow.heard.isEmpty || !flow.response.isEmpty)
    }
    private func submit() {
        typing = false
        flow.send()
    }

    var body: some View {
        VStack(spacing: 8) {
            BoardView(board:flow.board,compact:flow.small)
            if showsFeedback {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if flow.busy { ProgressView().controlSize(.small) }
                        else { Image(systemName: "waveform.circle.fill").foregroundStyle(.blue) }
                        Text(flow.feedbackTitle)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer()
                        if !flow.elapsed.isEmpty {
                            Text(flow.elapsed).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .help("Time to first action or reply")
                        }
                        if !flow.busy { Pad(symbol: "xmark", name: "Dismiss") {
                                flow.response = ""
                                flow.mac.clearHighlight()
                        }.frame(width: 16,height: 16) }
                    }
                    if !flow.heard.isEmpty || !flow.response.isEmpty {
                        Text(flow.heard.isEmpty ? flow.response : flow.heard)
                            .font(.system(size: 14)).lineSpacing(2).textSelection(.enabled)
                            .lineLimit(9).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(17).frame(width: 448, alignment: .leading)
                    .glassEffect(.regular, in: .rect(cornerRadius: 23))
            }
            HStack(spacing: 8) {
                if flow.small {
                    Pad(symbol: "chevron.up", name: "Expand") {
                        flow.small = false
                    }.frame(width: 36,height: 38)
                } else {
                    Menu {
                        Button("Minimize") { flow.small = true }
                        Button("Preferences & Permissions…") { flow.showSetup() }
                        Button("End session") { flow.end() }
                        Divider()
                        Button("Quit meatproxy") { NSApp.terminate(nil) }
                    } label: {
                        Image(systemName: "chevron.down").fontWeight(.semibold)
                            .frame(width: 23, height: 34)
                    }
                    .menuIndicator(.hidden).menuStyle(.borderlessButton)
                    .accessibilityLabel("Options").fixedSize()
                    TextField(flow.listening ? "Speak or type" : "Control your Mac", text: $flow.draft)
                        .font(.system(size: 19)).textFieldStyle(.plain)
                        .focused($typing).onSubmit(submit)
                }
                if hasText && !flow.small {
                    Pad(symbol: "arrow.up", name: "Send", tinted: true, tap: submit)
                        .frame(width: 38,height: 38).background(Color.blue, in: Circle())
                } else {
                    ZStack {
                        Circle().fill(flow.listening ? Color.blue : Color.primary.opacity(0.09))
                        Image(systemName: flow.listening ? "waveform" : "mic.fill")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(flow.listening ? Color.white : Color.primary)
                            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: flow.listening)
                            .accessibilityHidden(true)
                        Pad(symbol: "", name: flow.listening ? "Turn off microphone" : "Start listening") {
                            typing = false
                            flow.toggleMic()
                        }
                    }.frame(width: 38, height: 38)
                }
                if flow.busy {
                    Pad(symbol: "stop.fill", name: "Stop") { flow.stop() }
                        .frame(width: 38, height: 38)
                        .background(Color.primary.opacity(0.09), in: Circle())
                }
            }
            .padding(.leading, flow.small ? 8 : 13).padding(.trailing, 10)
            .frame(width: flow.small ? (flow.busy ? 148 : 104) : 458, height: 59)
            .glassEffect(.regular.tint(flow.busy || flow.listening ? Color.blue.opacity(0.18) : .clear), in: .capsule)
        }.padding(3).fixedSize()
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: resize)
        .onReceive(NotificationCenter.default.publisher(for: .releaseInput)) { _ in typing = false }
        .onReceive(NotificationCenter.default.publisher(for: .activateInput)) { _ in typing = true }
    }
}

extension Notification.Name {
    static let releaseInput = Notification.Name("meatproxy.releaseInput")
    static let activateInput = Notification.Name("meatproxy.input")
}

struct Console: View {
    @ObservedObject var flow: Flow
    let open: () -> Void
    let restart: () -> Void
    @State var custom = false
    @AppStorage("planDuringSpeech") private var planning = true
    @AppStorage("waitForSpeech") private var wait = false
    @AppStorage("instructions") private var notes = ""
    @AppStorage("dictation") private var language = "en-US"
    @AppStorage("slowPointer") private var slow = false
    @AppStorage("speed") private var speed = "default"
    @AppStorage("model") private var model = ""
    @State private var details = false
    private var chosen: VisualModel? { VisualModel.select(flow.models, preferred: model) }

    private var header: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Pad(symbol: custom ? "chevron.left" : "slider.horizontal.3",
                    name: custom ? "Back" : "Preferences") {
                    details = false
                    custom.toggle()
                }.frame(width: 37, height: 37).glassEffect(.regular, in: .circle)
                Text(flow.shortcut).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.vertical, 5).padding(.horizontal, 10).background(.quaternary, in: Capsule())
            }.frame(height: 40)
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                .shadow(color: .blue.opacity(0.22), radius: 12, y: 6)
            Text(custom ? "Preferences" : "meatproxy")
                .font(.system(size: 33, weight: .bold, design: .rounded)).frame(height: 41).padding(.top, 10)
            Text(custom ? (chosen?.id ?? "No visual model available") : "Control your Mac with voice or text.")
                .font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1).frame(height: 24)
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 11) {
            Picker("Model speed", selection: Binding(
                get: { chosen?.tier(speed) ?? "default" },
                set: { speed = $0 }
            )) {
                Text("Standard").tag("default")
                if chosen?.speeds.contains("priority") == true { Text("Fast").tag("priority") }
                if chosen?.speeds.contains("ultrafast") == true { Text("Ultrafast").tag("ultrafast") }
            }.pickerStyle(.segmented)
            Text("Fast and Ultrafast can use more credits.").font(.caption).foregroundStyle(.secondary)
            Picker("Dictation", selection: $language) {
                Text("English (US)").tag("en-US")
                Text("Italian").tag("it-IT")
            }.disabled(flow.listening)
            Toggle("Slow down the pointer", isOn: $slow)
            Label("Automatic execution", systemImage: "bolt.fill").foregroundStyle(.secondary)
            Text("Commands can click or type in the wrong place. Move the mouse to interrupt.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Custom instructions").fontWeight(.medium)
            TextField("Example — Show me where to click", text: $notes, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...3)
            Button("More options…") { details = true }
                .popover(isPresented: $details) { extraOptions }
        }.toggleStyle(.switch)
    }

    private var extraOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button("Refresh") {
                flow.refresh()
                flow.connect()
            }.disabled(flow.checking)
            Picker("Visual model", selection: $model) {
                Text("Automatic").tag("")
                ForEach(flow.models, id: \.id) { item in Text(item.id).tag(item.id) }
                if !model.isEmpty && !flow.models.contains(where: { $0.id == model }) {
                    Text(model + " (unavailable)").tag(model)
                }
            }
            .onChange(of: model) { _, selection in
                if let selected = VisualModel.select(flow.models, preferred: selection) {
                    speed = selected.tier(speed)
                }
            }
            Toggle("Wait before opening apps, tabs or scrolling", isOn: $wait)
            Toggle("Plan visual tasks during speech pauses", isOn: $planning)
            Text("Early planning can send unfinished requests and screenshots to Codex. Actions wait for the final phrase.")
            Text("Install the dictation language in System Settings → Keyboard → Dictation.")
                .foregroundStyle(.secondary)
        }.padding().frame(width: 360).fixedSize(horizontal: false, vertical: true)
    }

    private var access: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(spacing: 8) {
                row("ChatGPT", flow.accountInfo.isEmpty ? "Use your ChatGPT account" : flow.accountInfo,
                    flow.signedIn, "Sign in") { flow.connect(login: true) }.disabled(flow.checking)
                Divider()
                row("Screen Recording", "See the main display", flow.canSee, "Allow") { flow.request(true) }
                Divider()
                row("Accessibility", "Click and type in apps", flow.canAct, "Allow") { flow.request(false) }
            }.padding(.vertical, 12).padding(.horizontal, 17)
                .background(.background.opacity(0.65), in: .rect(cornerRadius: 21))
                .overlay(RoundedRectangle(cornerRadius: 21).stroke(.quaternary, lineWidth: 0.6))
            if flow.canSee && flow.canAct {
                Label("Screen recording and control enabled", systemImage: "checkmark.shield").foregroundStyle(.green)
            } else {
                HStack(spacing: 12) {
                    Text("Already enabled? Restart meatproxy. If a checkmark is missing, remove the old entry in System Settings and add this copy.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack {
                        Button("Restart meatproxy", action: restart)
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }.buttonStyle(.link)
                    }.controlSize(.small)
                }
            }
            Text("Commands run automatically. Visual tasks send requests and screenshots to Codex, including during pauses if early planning is on. Press Esc twice to end.")
                .lineSpacing(2)
        }.font(.system(size: 12)).foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if custom { options } else { access }
            }.padding(.top, 23)
            Spacer(minLength: 6)
            Button {
                if custom { custom = false }
                else if flow.signedIn { open() }
                else { flow.connect(login: true) }
            } label: {
                HStack(spacing: 8) {
                    if flow.checking { ProgressView().controlSize(.small) }
                    if custom { Text("Done") }
                    else if flow.checking { Text("Connecting…") }
                    else {
                        Text(flow.signedIn ? "Open meatproxy" : "Sign in with ChatGPT")
                        Image(systemName: "arrow.right")
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 31)
            }
            .disabled(flow.checking)
            .controlSize(.large).buttonStyle(.borderedProminent).tint(.blue)
            Text("Independent app · Sign-in via Codex").font(.caption).foregroundStyle(.secondary).padding(.top, 13)
        }.padding(.horizontal, 30).padding(.top, 23).padding(.bottom, 20)
        .frame(width: 480, height: 635)
        .background(LinearGradient(colors: [.blue.opacity(0.09), .clear], startPoint: .top, endPoint: .center))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            flow.refresh()
        }
        .onReceive(Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()) { _ in
            if NSApp.windows.contains(where: { $0.title == "meatproxy" && $0.isVisible }) { flow.refresh() }
        }
    }
    private func row(_ title: String, _ detail: String, _ ok: Bool, _ label: String,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Image(systemName: title == "ChatGPT" ? "person.crop.circle" : title == "Accessibility" ? "cursorarrow.motionlines" : "macwindow")
                .font(.system(size: 19)).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading,spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(.primary)
                Text(detail).foregroundStyle(.secondary).font(.system(size: 12)).lineLimit(2).help(detail)
            }
            Spacer()
            if ok { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2).accessibilityLabel("Enabled") }
            else { Button(label, action: action) }
        }.frame(minHeight: 46)
    }
}
