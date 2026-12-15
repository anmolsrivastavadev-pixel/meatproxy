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
        control.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
        control.contentTintColor = tinted ? .white : .labelColor
        control.toolTip = name
        control.setAccessibilityLabel(name)
    }
}

struct Strip: View {
    @ObservedObject var flow: Flow
    @FocusState private var typing: Bool
    @State private var menu = false
    let resize: (CGSize) -> Void
    private var hasText: Bool { !flow.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var message: String {
        flow.busy ? flow.phase : !flow.heard.isEmpty ? flow.heard : flow.response
    }
    private func submit() {
        typing = false
        flow.send()
    }

    var body: some View {
        VStack(spacing: 8) {
            if !message.isEmpty && !flow.small {
                HStack(alignment: .top, spacing: 10) {
                    if flow.busy { ProgressView().controlSize(.small) }
                    Text(message).textSelection(.enabled).lineLimit(7).frame(maxWidth: .infinity, alignment: .leading)
                    if flow.busy {
                        Text(flow.began, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                    } else if flow.heard.isEmpty {
                        Pad(symbol: "xmark", name: "Dismiss") { flow.response = "" }.frame(width: 18,height: 18)
                    }
                }.padding(14).frame(width: 482).glassEffect(.regular, in: .rect(cornerRadius: 20))
            }
            HStack(spacing: 8) {
                if flow.small {
                    Pad(symbol: "arrow.up.left.and.arrow.down.right", name: "Expand") {
                        flow.small = false
                        typing = true
                    }.frame(width: 36,height: 38)
                } else {
                    Pad(symbol: "waveform", name: "Options") { menu.toggle() }
                        .frame(width: 36,height: 38)
                        .popover(isPresented: $menu) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("meatproxy").bold()
                                Button("Settings & access") { menu = false; flow.showSetup() }
                                Button("Compact mode") { menu = false; flow.small = true }
                                Button("End session") { menu = false; flow.end() }
                                Button("Quit meatproxy") { NSApp.terminate(nil) }
                            }.buttonStyle(.plain).padding()
                        }
                    TextField(flow.listening ? "Listening…" : "What should I do?", text: $flow.draft)
                        .font(.system(size: 18)).textFieldStyle(.plain)
                        .focused($typing).onSubmit(submit)
                }
                if flow.busy {
                    Pad(symbol: "stop.fill", name: "Stop", tinted: true) { flow.stop() }
                        .frame(width: 38,height: 38).background(.red, in: Circle())
                } else if hasText && !flow.small {
                    Pad(symbol: "arrow.up", name: "Send", tinted: true, tap: submit)
                        .frame(width: 38,height: 38).background(Color.indigo, in: Circle())
                } else {
                    Pad(symbol: flow.listening ? "waveform" : "mic.fill",
                        name: flow.listening ? "Stop listening" : "Start listening", tinted: flow.listening) {
                        flow.toggleMic()
                    }.frame(width: 38,height: 38)
                     .background(flow.listening ? Color.indigo : Color.secondary.opacity(0.14), in: Circle())
                }
            }.padding(10).frame(width: flow.small ? 106 : 482)
                .glassEffect(.regular, in: .capsule)
        }.padding(4).fixedSize()
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: resize)
        .onReceive(NotificationCenter.default.publisher(for: .activateInput)) { _ in typing = true }
    }
}

extension Notification.Name {
    static let activateInput = Notification.Name("meatproxy.input")
}

struct Console: View {
    @ObservedObject var flow: Flow
    let open: () -> Void
    let restart: () -> Void
    @State private var custom = false
    @AppStorage("waitForSpeech") private var wait = false
    @AppStorage("instructions") private var notes = ""
    @AppStorage("dictation") private var language = "en-US"
    @AppStorage("slowPointer") private var slow = false
    @AppStorage("speed") private var speed = "default"
    @AppStorage("model") private var model = ""
    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64,height: 64)
                VStack(alignment: .leading) {
                    Text("meatproxy").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Control your Mac by voice or text").foregroundStyle(.secondary)
                }
                Spacer()
                Text(flow.shortcut).font(.body.monospaced()).padding(8).background(.quaternary, in: Capsule())
            }
            Picker("Section", selection: $custom) {
                Text("Setup").tag(false)
                Text("Preferences").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if custom {
                Form {
                    Picker("Dictation", selection: $language) {
                        Text("English (US)").tag("en-US")
                        Text("Italiano").tag("it-IT")
                    }
                    Text("Install the matching language in System Settings → Keyboard → Dictation.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Wait for the whole phrase before opening apps", isOn: $wait)
                    Toggle("Move the pointer slowly", isOn: $slow)
                    TextField("Codex model", text: $model, prompt: Text("Account default"))
                    Picker("Speed", selection: $speed) {
                        Text("Default").tag("default")
                        Text("Fast").tag("fast")
                        Text("Ultrafast").tag("ultrafast")
                    }
                    Text("Priority modes require account support and may cost more.").font(.caption)
                    Text("Instructions for visual tasks").bold()
                    TextEditor(text: $notes).frame(height: 72).border(.quaternary)
                }.formStyle(.grouped).scrollContentBackground(.hidden)
            } else {
                VStack(spacing: 14) {
                    row("ChatGPT", flow.accountInfo, flow.signedIn, "Sign in") { flow.connect(login: true) }
                        .disabled(flow.checking)
                    Divider()
                    row("Screen Recording", "See the main display", flow.canSee, "Allow") { flow.request(true) }
                    Divider()
                    row("Accessibility", "Click, type and scroll", flow.canAct, "Allow") { flow.request(false) }
                }.padding(18).background(.background.secondary, in: .rect(cornerRadius: 20))
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                    Spacer()
                    Button("Refresh") { flow.refresh(); flow.connect() }
                    Button("Restart app", action: restart)
                }
                Text("If a checkmark is missing, remove the previous entry in Privacy & Security, add this copy and restart.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("Actions run automatically. Visual tasks send screenshots to Codex. Move the mouse to interrupt or press Esc twice to end.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(action: open) {
                Text(flow.ready ? "Open meatproxy" : "Open command bar").fontWeight(.semibold)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }.controlSize(.large).buttonStyle(.borderedProminent).tint(.indigo)
        }.padding(26).frame(width: 500,height: 590)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if NSApp.windows.contains(where: { $0.title == "meatproxy" && $0.isVisible }) { flow.refresh() }
        }
    }
    private func row(_ title: String, _ detail: String, _ ok: Bool, _ label: String,
                     action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading,spacing: 3) {
                Text(title).bold()
                Text(detail).foregroundStyle(.secondary).font(.callout).lineLimit(3).help(detail)
            }
            Spacer()
            if ok { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2) }
            else { Button(label, action: action) }
        }
    }
}
