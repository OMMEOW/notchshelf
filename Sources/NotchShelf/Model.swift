import SwiftUI
import AppKit

enum Tab: String, CaseIterable {
    case music, shelf, clips, stats
    var symbol: String { ["music": "music.note", "shelf": "tray.full", "clips": "doc.on.clipboard", "stats": "gauge.with.dots.needle.33percent"][rawValue]! }
    var title: String { rawValue.capitalized }
}

// High-frequency data lives in its own objects so only the views that show it re-render, not the whole notch.
final class LevelsModel: ObservableObject { @Published var v: [Double] = [0, 0, 0, 0] }

struct Snap {
    var cpu = 0.0, cpuHist = [Double](repeating: 0, count: 30)
    var ram = (used: 0.0, total: 1.0), disk = (used: 0.0, total: 1.0)
    var batt: (pct: Double, charging: Bool)?
    var net = (down: 0.0, up: 0.0)
}
final class StatsModel: ObservableObject { @Published var s = Snap() }

final class Model: ObservableObject {
    @Published var open = false
    @Published var pin = false
    @Published var notch = CGSize(width: 179, height: 32)   // real notch size, set from the screen at launch
    @Published var quick = false      // opened by shortcut, ignores hover
    private var hideItem: DispatchWorkItem?
    @Published var tab: Tab = .music
    @Published var shelf: [URL] = []
    @Published var clips: [String] = []
    @Published var track = "Nothing playing"
    @Published var artist = ""
    @Published var playing = false { didSet { if playing != oldValue { playing ? meter.start() : meter.stop() } } }
    @Published var art: NSImage? { didSet { artColor = art.flatMap(Model.dominant) } }
    @Published var artColor: Color?
    @Published var duration = 0.0
    @Published var volume = 50.0
    @Published var dir: CGFloat = 1   // tab-switch direction
    @Published var shown = false      // open-animation stagger
    @Published var scrub: Double?     // seek position while dragging
    // not published: read by the progress TimelineView, which ticks on its own
    var position = 0.0
    var posStamp = Date()

    let levels = LevelsModel(), stats = StatsModel()
    let meter = AudioMeter()
    private let sys = SysStats()
    private let scriptQ = DispatchQueue(label: "scripts"), statsQ = DispatchQueue(label: "stats")
    private var lastChange = NSPasteboard.general.changeCount
    private var artKey = "", activeApp: String?
    private var polling = false, holdVolumeUntil = Date.distantPast
    private var pendingVolume: Double?, hist = [Double](repeating: 0, count: 30)

    struct Info { var app: String, playing: Bool, track: String, artist: String, pos: Double, dur: Double, vol: Double }

    init() {
        meter.onLevels = { [weak self] in self?.levels.v = $0 }
        tab = Tab(rawValue: UserDefaults.standard.string(forKey: "defaultTab") ?? "") ?? .music
        Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.clipTick() }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.statsTick() }
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let s = self else { return }
            if s.playing && !s.meter.active { s.meter.start() } // picks up Screen Recording permission once granted
            if s.open || UserDefaults.standard.bool(forKey: "miniPlayer") { s.refreshMusic() }
        }
        // players announce track/state changes, so the UI reacts instantly instead of waiting for a poll
        for n in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { [weak self] _ in self?.refreshMusic() }
        }
        statsTick(); refreshMusic()
    }

    /// Resting width: the real notch when idle (so it is invisible), wider while the mini player shows.
    var closedWidth: CGFloat {
        let d = UserDefaults.standard
        return d.bool(forKey: "miniPlayer") && playing ? max(CGFloat(d.double(forKey: "closedWidth")), notch.width + 60) : notch.width
    }

    func quickToggle() { quick ? closeQuick() : openQuick() }
    func openQuick() { quick = true; flushStats(); open = true; scheduleHide() }

    /// Any real interaction (key press, click, scroll, drag, mouse move over the notch) restarts the idle countdown,
    /// so quick view only hides after the LAST event, not on a fixed timer.
    private var lastBump = Date.distantPast
    func bump() {
        guard quick, Date().timeIntervalSince(lastBump) > 0.15 else { return } // mouse moves fire constantly
        lastBump = Date(); scheduleHide()
    }
    /// Media keys show the notch and keep it up while you keep pressing them.
    func keyActivity() {
        if quick { lastBump = .distantPast; bump() }
        else if UserDefaults.standard.bool(forKey: "keysOpen") { openQuick() }
    }
    private func scheduleHide() {
        hideItem?.cancel()
        let secs = UserDefaults.standard.double(forKey: "quickSeconds")
        guard secs > 0 else { return } // 0 = stay until toggled
        let item = DispatchWorkItem { [weak self] in self?.closeQuick() }
        hideItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: item)
    }
    func closeQuick() { quick = false; hideItem?.cancel(); if !pin { open = false } }

    func clipTick() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        if pb.types?.contains(.init("org.nspasteboard.ConcealedType")) == true { return } // password managers mark secrets
        if let s = pb.string(forType: .string), !s.isEmpty, clips.first != s {
            clips.removeAll { $0 == s }
            clips.insert(s, at: 0)
            clips = Array(clips.prefix(max(UserDefaults.standard.integer(forKey: "clipLimit"), 1))) // shortcut: in-memory only
        }
    }

    // MARK: stats (sampled off the main thread, always on, so the first open already has real numbers)
    func statsTick() {
        statsQ.async { [self] in
            var s = Snap()
            s.cpu = sys.cpu(); hist.append(s.cpu); hist.removeFirst(); s.cpuHist = hist
            s.ram = sys.ram(); s.disk = sys.disk(); s.batt = sys.battery(); s.net = sys.net()
            DispatchQueue.main.async { if self.open { self.stats.s = s } else { self.latest = s } }
        }
    }
    private var latest: Snap?
    func flushStats() { if let l = latest { stats.s = l; latest = nil } } // called when the notch opens

    /// Average colour of the cover, boosted so it stays visible on black.
    static func dominant(_ img: NSImage) -> Color? {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0
        NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
            .getHue(&h, saturation: &sat, brightness: &b, alpha: nil)
        return Color(hue: h, saturation: min(max(sat, 0.45), 0.7), brightness: 1)
    }

    func livePosition(at t: Date) -> Double {
        let p = position + (playing ? t.timeIntervalSince(posStamp) : 0)
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }

    // MARK: music. AppleScript is slow (~100 ms+), so it only ever runs on scriptQ, never the main thread.
    private func run(_ src: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        let d = NSAppleScript(source: src)?.executeAndReturnError(&err)
        return err == nil ? d : nil
    }
    private func running(_ app: String) -> Bool { NSWorkspace.shared.runningApplications.contains { $0.localizedName == app } }

    func refreshMusic() {
        guard !polling else { return }
        polling = true
        scriptQ.async { [self] in
            var info: Info?
            for app in ["Spotify", "Music"] where running(app) {
                let src = "tell application \"\(app)\"\nif player state is stopped then return \"\"\nset sep to (ASCII character 31)\nset ppos to player position\nset dur to duration of current track\nset pstate to player state as string\nset vol to sound volume\nreturn pstate & sep & name of current track & sep & artist of current track & sep & (ppos as integer) & sep & (dur as integer) & sep & vol\nend tell"
                if let p = run(src)?.stringValue?.split(separator: "\u{1F}", maxSplits: 5, omittingEmptySubsequences: false).map(String.init), p.count == 6 {
                    info = Info(app: app, playing: p[0] == "playing", track: p[1], artist: p[2], pos: Double(p[3]) ?? 0,
                                dur: (Double(p[4]) ?? 0) / (app == "Spotify" ? 1000 : 1), vol: Double(p[5]) ?? 50)
                    break
                }
            }
            DispatchQueue.main.async { self.apply(info); self.polling = false }
        }
    }

    private func apply(_ i: Info?) {
        guard let i else {
            activeApp = nil
            if playing { playing = false }
            if track != "Nothing playing" { track = "Nothing playing"; artist = "" }
            if art != nil { art = nil }; artKey = ""
            return
        }
        activeApp = i.app
        if playing != i.playing { playing = i.playing }
        if track != i.track { track = i.track }
        if artist != i.artist { artist = i.artist }
        if duration != i.dur { duration = i.dur }
        if Date() > holdVolumeUntil, volume != i.vol { volume = i.vol }
        position = i.pos; posStamp = Date()
        let key = i.track + i.artist
        if key != artKey { // new track: drop the old cover (never show another track's art) and fetch
            artKey = key; artFails = 0; art = nil; fetchArt(i.app, key: key)
        }
    }

    private var artFails = 0
    /// Spotify can report an empty/stale artwork URL right at a track change, so a failed fetch is retried on the next poll.
    private func fetchArt(_ app: String, key: String) {
        scriptQ.async { [self] in
            if app == "Spotify" {
                guard let u = run("tell application \"Spotify\" to artwork url of current track")?.stringValue, let url = URL(string: u) else {
                    return DispatchQueue.main.async { self.finishArt(nil, key) }
                }
                URLSession.shared.dataTask(with: url) { d, _, _ in // download off scriptQ so it can't stall player commands
                    DispatchQueue.main.async { self.finishArt(d, key) }
                }.resume()
            } else {
                let d = run("tell application \"Music\" to data of artwork 1 of current track")?.data
                DispatchQueue.main.async { self.finishArt(d, key) }
            }
        }
    }

    private func finishArt(_ d: Data?, _ key: String, app: String = "") {
        guard key == artKey else { return } // track changed meanwhile
        if let d, let img = NSImage(data: d), img.isValid { art = img; artFails = 0; return }
        artFails += 1
        dlog("album art fetch failed (\(artFails)) for \(key)")
        guard artFails < 6, let a = activeApp else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if let s = self, s.artKey == key { s.fetchArt(a, key: key) }
        }
    }

    // Controls update the UI immediately (optimistic) and talk to the player in the background.
    private func tell(_ cmd: String, then refresh: Bool = true) {
        guard let a = activeApp else { return }
        scriptQ.async { [self] in
            _ = run("tell application \"\(a)\" to \(cmd)")
            if refresh { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refreshMusic() } }
        }
    }
    func playPause() {
        position = livePosition(at: Date()); posStamp = Date()
        playing.toggle()
        tell("playpause")
    }
    func skip(_ cmd: String) { tell("\(cmd) track") }
    func seek(to sec: Double) { position = sec; posStamp = Date(); tell("set player position to \(Int(sec))", then: false) }
    func setVolume(_ v: Double) {
        volume = v; holdVolumeUntil = Date().addingTimeInterval(1.5)
        let idle = pendingVolume == nil
        pendingVolume = v
        guard idle, let a = activeApp else { return }
        scriptQ.async { [self] in // coalesce: while one script runs, only the newest slider value is kept
            while true {
                var next: Double?
                DispatchQueue.main.sync { next = self.pendingVolume; self.pendingVolume = nil }
                guard let n = next else { break }
                _ = run("tell application \"\(a)\" to set sound volume to \(Int(n))")
            }
        }
    }
}
