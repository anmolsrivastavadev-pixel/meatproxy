import UserNotifications
import SwiftUI
import Carbon.HIToolbox

final class PalettePanel: NSPanel {
    static let editCommands = [("Cut","x","cut:"),("Copy","c","copy:"),("Paste","v","paste:"),
                                       ("Select All","a","selectAll:"),("Undo","z","undo:")]

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           let editor = firstResponder as? NSTextView,
           let command = Self.editCommands.first(where: { $0.1 == event.charactersIgnoringModifiers }),
           editor.tryToPerform(NSSelectorFromString(command.2), with: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    static func placement(size: CGSize, visible: CGRect) -> CGRect {
        CGRect(origin: CGPoint(x: visible.midX - size.width * 0.5, y: visible.minY + 26),
               size: size).integral
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class Host: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
    let flow = Flow()
    private var palette: PalettePanel!
    private var requestedSize = CGSize(width: 490, height: 66)
    private var settings: NSWindow!
    private var tray: NSStatusItem!
    private var key: EventHotKeyRef?
    private var listeners: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
        }
        flow.mac.rememberFocus()
        bindHotKey()
        buildMenus()
        palette = PalettePanel(contentRect: NSRect(x: 0,y: 0,width: 490,height: 66),
                               styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        palette.isReleasedWhenClosed = false
        palette.level = .floating
        palette.isOpaque = false
        palette.backgroundColor = .clear
        palette.hidesOnDeactivate = false
        palette.collectionBehavior = [.fullScreenAuxiliary,.canJoinAllSpaces,.ignoresCycle]
        let bar = NSHostingView(rootView: Strip(flow: flow) { [weak self] size in
            DispatchQueue.main.async { self?.place(size) }
        })
        bar.sizingOptions = []
        palette.contentView = bar

        settings = NSWindow(contentViewController: NSHostingController(rootView: Console(flow: flow,
            open: { [weak self] in self?.presentBar() }, restart: { [weak self] in self?.relaunch() })))
        settings.title = "meatproxy"
        settings.styleMask = [.titled,.closable]
        settings.isReleasedWhenClosed = false
        settings.center()

        flow.hideBar = { [weak self] in self?.palette.orderOut(nil) }
        flow.showSetup = { [weak self] in self?.preferences() }
        flow.mac.passPointer = { [weak self] enabled in self?.palette.ignoresMouseEvents = enabled }
        flow.yieldBar = { [weak self] working in
            guard let self else { return }
            if !working { palette.ignoresMouseEvents = false }
            if working {
                palette.makeFirstResponder(nil)
                palette.resignKey()
                flow.mac.restoreFocus()
            }
        }
        monitor()
        flow.connect()
        if flow.canSee && flow.canAct && UserDefaults.standard.bool(forKey: "started") {
            presentBar()
        } else { preferences() }
    }

    private func place(_ size: CGSize) {
        guard let area = NSScreen.screens.first?.visibleFrame, size.width > 0, size.height > 0 else { return }
        requestedSize = size
        palette.setFrame(PalettePanel.placement(size: size, visible: area), display: true)
        palette.invalidateShadow()
    }

    @objc private func displayChanged(_ notification: Notification) {
        place(requestedSize)
    }

    @objc func show() {
        if flow.signedIn { presentBar() } else { preferences() }
    }

    private func presentBar() {
        flow.prepareSession()
        flow.mac.rememberFocus()
        settings.orderOut(nil)
        UserDefaults.standard.set(true, forKey: "started")
        flow.mac.restoreFocus()
        flow.small = false
        place(requestedSize)
        palette.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { NotificationCenter.default.post(name: .activateInput, object: nil) }
    }

    @objc func preferences() {
        flow.mac.rememberFocus()
        if flow.busy { flow.stop() }
        flow.silence()
        flow.refresh()
        palette.orderOut(nil)
        NSApp.activate()
        settings.makeKeyAndOrderFront(nil)
    }

    @objc func finish() { flow.end() }
    @objc func quit() { NSApp.terminate(nil) }

    private func relaunch() {
        flow.end()
        if let key { UnregisterEventHotKey(key); self.key = nil }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, _ in
            DispatchQueue.main.async {
                if app != nil { NSApp.terminate(nil) }
                else { self.flow.accountInfo = "Restart failed. Quit and reopen meatproxy." }
            }
        }
    }

    private func buildMenus() {
        let root = NSMenu()
        let menu = NSMenu(title: "meatproxy")
        for (title, action, shortcut) in [
            ("Open command bar", #selector(show), ""),
            ("Settings…", #selector(preferences), ","),
            ("End session", #selector(finish), ""),
            ("Quit meatproxy", #selector(quit), "q")
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: shortcut).target = self
        }
        root.addItem(NSMenuItem())
        root.items[0].submenu = menu
        let edit = NSMenu(title: "Edit")
        for (name, code, selector) in PalettePanel.editCommands {
            edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: code)
        }
        root.addItem(NSMenuItem())
        root.items[1].submenu = edit
        NSApp.mainMenu = root
        tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        tray.button?.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "meatproxy")
        tray.button?.toolTip = "meatproxy  " + flow.shortcut
        tray.menu = menu.copy() as? NSMenu
    }

    private func bindHotKey() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _,_,_ in
            DispatchQueue.main.async { (NSApp.delegate as? Host)?.show() }
            return noErr
        }, 1, &kind, nil, nil)
        let id = EventHotKeyID(signature: 0x4D505859, id: 42)
        for (mask, label) in [(controlKey, "⌃ Space"),(controlKey | optionKey,"⌃ ⌥ Space")] {
            if RegisterEventHotKey(UInt32(kVK_Space), UInt32(mask), id, GetApplicationEventTarget(), 0, &key) == noErr {
                flow.shortcut = label
                return
            }
        }
        flow.shortcut = "Menu bar"
    }

    private func monitor() {
        let mask: NSEvent.EventTypeMask = [.keyDown,.mouseMoved,.leftMouseDragged,.leftMouseDown,.rightMouseDown,.scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self, palette.isVisible,
                  event.cgEvent?.getIntegerValueField(.eventSourceUserData) != 0x4D505859 else { return }
            if event.type == .keyDown && event.keyCode == 53 && !event.isARepeat {
                flow.escape(at: event.timestamp)
            } else if flow.canInterrupt {
                if event.type == .mouseMoved && abs(event.deltaX) + abs(event.deltaY) < 2 { return }
                flow.stop()
                flow.response = "You took control"
            }
        }) { listeners.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if let self, palette.isVisible, event.keyCode == 53 {
                if !event.isARepeat { flow.escape(at: event.timestamp) }
                return nil
            }
            return event
        }) { listeners.append(local) }
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(finish),
            name: NSWorkspace.screensDidSleepNotification, object: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        listeners.forEach(NSEvent.removeMonitor)
        if let key { UnregisterEventHotKey(key) }
        flow.shutdown()
    }
}

MainActor.assumeIsolated { runVoiceHelperIfNeeded() }
let program = NSApplication.shared
let host = MainActor.assumeIsolated { Host() }
program.delegate = host
program.setActivationPolicy(.regular)
program.run()
