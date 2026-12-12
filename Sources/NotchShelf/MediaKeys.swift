import AppKit
import ApplicationServices

func dlog(_ m: String) {
    let f = NSHomeDirectory() + "/Library/Logs/NotchShelf.log"
    let line = "\(Date()) \(m)\n"
    if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(toFile: f, atomically: true, encoding: .utf8) }
}

let hotkeyChoices: [(id: String, label: String, code: Int, mods: CGEventFlags)] = [
    ("ctrlOptSpace", "⌃⌥ Space", 49, [.maskControl, .maskAlternate]),
    ("optSpace", "⌥ Space", 49, [.maskAlternate]),
    ("cmdShiftSpace", "⌘⇧ Space", 49, [.maskCommand, .maskShift]),
    ("ctrlOptN", "⌃⌥ N", 45, [.maskControl, .maskAlternate]),
    ("off", "Off", -1, []),
]

/// Global F7/F8/F9 (previous / play-pause / next). Handles both the media-key events the Mac sends by default
/// and plain F7/F8/F9 key codes when "use F1, F2 as standard function keys" is on. Needs Accessibility permission.
final class MediaKeys {
    var handler: ((Action) -> Void)?
    enum Action { case previous, playPause, next, quickView, escape }
    var quickIsOpen: () -> Bool = { false }
    private var tap: CFMachPort?
    private var prompted = false, lastTrust: Bool?

    var running: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let opts = ["AXTrustedCheckOptionPrompt": !prompted] as CFDictionary // ask once, then retry silently
        prompted = true
        let trusted = AXIsProcessTrustedWithOptions(opts)
        if trusted != lastTrust { lastTrust = trusted; dlog("MediaKeys: accessibility trusted = \(trusted)") }
        guard trusted else { return }
        let mask = CGEventMask(1 << 14) | CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                Unmanaged<MediaKeys>.fromOpaque(refcon!).takeUnretainedValue().handle(type, event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        dlog("MediaKeys: event tap created = \(tap != nil)")
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return pass }
        let d = UserDefaults.standard

        if type == .keyDown || type == .keyUp {
            let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let mods = event.flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift])
            // quick-view shortcut
            if let hk = hotkeyChoices.first(where: { $0.id == d.string(forKey: "hotkey") }), hk.code == key, hk.mods == mods {
                if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { DispatchQueue.main.async { self.handler?(.quickView) } }
                return nil
            }
            // Esc closes an open quick view but still reaches the app you are typing in
            if key == 53, type == .keyDown, quickIsOpen() { DispatchQueue.main.async { self.handler?(.escape) } }
        }
        guard d.bool(forKey: "mediaKeys") else { return pass }

        var action: Action?, down = false
        if type.rawValue == 14 { // NX_SYSDEFINED: media keys
            guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
            let code = (ns.data1 & 0xFFFF0000) >> 16
            down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            // F7/F9 send REWIND(20)/FAST(19) on most keyboards; PREVIOUS(18)/NEXT(17) on others
            action = [18: .previous, 20: .previous, 16: .playPause, 17: .next, 19: .next][code]
            if (ns.data1 & 0x1) != 0 { return action == nil ? pass : nil } // key auto-repeat: swallow, don't skip again
        } else { // plain F7 / F8 / F9
            down = type == .keyDown
            if down && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }
            action = [98: .previous, 100: .playPause, 101: .next][Int(event.getIntegerValueField(.keyboardEventKeycode))]
        }
        guard let action else { return pass }
        if down { DispatchQueue.main.async { self.handler?(action) } }
        return nil // swallow so macOS doesn't also launch/control Music
    }
}
