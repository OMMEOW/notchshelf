import SwiftUI
import AppKit
import ServiceManagement

final class Panel: NSPanel { override var canBecomeKey: Bool { true } }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var keyItem: NSMenuItem!, audioItem: NSMenuItem!
    let m = Model()
    var panel: Panel!
    var settingsWin: NSWindow?
    var statusItem: NSStatusItem!
    var timer: Timer?
    var hotSince: Date?
    let keys = MediaKeys()

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UserDefaults.standard.register(defaults: defaultSettings)

        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: NotchView(m: m))
        let s = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens[0] // notch display, else menu-bar display
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea { // hardware notch = gap between the two menu-bar areas
            m.notch = CGSize(width: s.frame.width - l.width - r.width, height: s.safeAreaInsets.top)
        }
        let pw: CGFloat = 660, ph: CGFloat = 320 // max size from settings ranges + margin
        panel.setFrame(NSRect(x: s.frame.midX - pw / 2, y: s.frame.maxY - ph, width: pw, height: ph), display: true)
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "NotchShelf")
        let menu = NSMenu()
        keyItem = menu.addItem(withTitle: "", action: #selector(openAccessibility), keyEquivalent: ""); keyItem.target = self
        audioItem = menu.addItem(withTitle: "", action: #selector(openScreenRecording), keyEquivalent: ""); audioItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quick View", action: #selector(quickView), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NotchShelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.delegate = self
        statusItem.menu = menu
        NotificationCenter.default.addObserver(self, selector: #selector(showSettings), name: .openSettings, object: nil)

        keys.handler = { [m] in
            if [.previous, .playPause, .next].contains($0) { m.keyActivity() }
            switch $0 { case .previous: m.skip("previous"); case .playPause: m.playPause(); case .next: m.skip("next"); case .quickView: m.quickToggle(); case .escape: m.closeQuick() }
        }
        keys.quickIsOpen = { [m] in m.quick }
        keys.start()
        if !UserDefaults.standard.bool(forKey: "loginConfigured") { // first run: start at login by default
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginConfigured"); UserDefaults.standard.set(true, forKey: "launchAtLogin")
        }
        if CommandLine.arguments.contains("--settings") { showSettings() }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [keys] _ in keys.start() } // picks up the permission once granted

        // Hover is evaluated on every mouse move (event-driven, no polling lag); a slow timer covers drags and edge cases.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .scrollWheel]
        NSEvent.addGlobalMonitorForEvents(matching: mask) { [self] _ in evaluateHover(s, event: true) }
        NSEvent.addLocalMonitorForEvents(matching: mask) { [m] e in m.bump(); return e } // clicks, scrolls and slider drags inside the notch itself
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [self] _ in evaluateHover(s) }
    }

    var pending: DispatchWorkItem?
    func evaluateHover(_ s: NSScreen, event: Bool = false) {
        let d = UserDefaults.standard
        let p = NSEvent.mouseLocation, cx = s.frame.midX, top = s.frame.maxY
        let cw = m.closedWidth, nh = m.notch.height, w = d.double(forKey: "width"), h = d.double(forKey: "height")
        let closedZone = NSRect(x: cx - cw / 2 - 6, y: top - nh - 2, width: cw + 12, height: nh + 2) // small margin: the idle target is only notch-sized
        let openZone = NSRect(x: cx - w / 2 - 10, y: top - h - 10, width: w + 20, height: h + 10)
        if m.quick { if event && openZone.contains(p) { m.bump() }; return } // opened by shortcut/keys: hover must not close it; real activity keeps it up
        let hot = m.open ? openZone.contains(p) : closedZone.contains(p)
        let ignore = !m.open && !closedZone.contains(p)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
        if hot == m.open || (m.pin && m.open) { pending?.cancel(); pending = nil; return }
        if !hot { pending?.cancel(); pending = nil; m.open = false; return }
        guard pending == nil else { return }
        let item = DispatchWorkItem { [self] in pending = nil; m.flushStats(); m.open = true }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + d.double(forKey: "hoverDelay"), execute: item)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        keys.start()
        keyItem.title = keys.running ? "✓ F7 / F8 / F9 active" : "⚠︎ Allow Accessibility for F7 / F8 / F9…"
        audioItem.title = CGPreflightScreenCaptureAccess() ? "✓ Live equalizer active" : "⚠︎ Allow Screen Recording for equalizer…"
    }
    @objc func openAccessibility() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
    @objc func openScreenRecording() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }

    @objc func quickView() { m.quickToggle() }

    @objc func showSettings() {
        if settingsWin == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 700), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "NotchShelf Settings"; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center(); settingsWin = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWin?.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
