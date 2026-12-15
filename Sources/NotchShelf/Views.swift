import SwiftUI
import AppKit
import ServiceManagement

extension Notification.Name { static let openSettings = Notification.Name("openSettings") }

let accents: [String: Color] = ["Blue": .blue, "Green": .green, "Pink": .pink, "Orange": .orange, "Purple": .purple, "White": .white]

let defaultSettings: [String: Any] = [
    "width": 460.0, "height": 210.0, "radius": 22.0, "closedWidth": 260.0,
    "animSpeed": 1.0, "hoverDelay": 0.03, "accent": "Green", "defaultTab": "music",
    "miniPlayer": true, "miniPaused": true, "hotkey": "ctrlOptSpace", "quickSeconds": 6.0, "keysOpen": true, "mediaKeys": true, "showProgress": true, "statsWithMusic": true, "artTint": true, "clipLimit": 15, "show_music": true, "show_shelf": true, "show_clips": true, "show_stats": true,
]

struct Slide: ViewModifier {
    var x: CGFloat, blur: CGFloat
    func body(content: Content) -> some View { content.offset(x: x).blur(radius: blur) }
}
/// dir = +1: new tab is to the right, so it enters from the right and the old one exits left.
func slide(_ dir: CGFloat) -> AnyTransition {
    .asymmetric(
        insertion: .modifier(active: Slide(x: 40 * dir, blur: 8), identity: Slide(x: 0, blur: 0)).combined(with: .opacity),
        removal: .modifier(active: Slide(x: -40 * dir, blur: 8), identity: Slide(x: 0, blur: 0)).combined(with: .opacity))
}
func fmtTime(_ s: Double) -> String { let t = Int(max(s, 0)); return String(format: "%d:%02d", t / 60, t % 60) }

/// Looping equaliser glyph: bars grow up and down from a centre line while music plays, rest flat when paused.
struct EQ: View {
    var on: Bool, color: Color, thin = false
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !on)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: thin ? 3 : 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(color)
                        .frame(width: thin ? 2.5 : 3, height: on ? 4 + 12 * abs(sin(t * 4.2 + Double(i) * 1.7)) : 3)
                }
            }.frame(height: 18)
        }
    }
}

struct Ring: View {
    var value: Double, label: String, detail: String, color: Color
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 6)
                Circle().trim(from: 0, to: min(max(value, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(Int(value * 100))%").font(.caption.bold()).monospacedDigit()
            }.frame(width: 56, height: 56).animation(.easeOut(duration: 0.6), value: value)
            Text(label).font(.caption2.bold())
            Text(detail).font(.system(size: 9)).foregroundColor(.gray).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct Spark: View {
    var data: [Double], color: Color
    var body: some View {
        GeometryReader { g in
            Path { p in
                for (i, v) in data.enumerated() {
                    let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(data.count - 1), y: g.size.height * (1 - CGFloat(v)))
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
            }.stroke(color, lineWidth: 1.5)
        }
    }
}

/// "9.1/16 GB" style: both values in the same unit, compact.
func fmtPair(_ used: Double, _ total: Double, binary: Bool) -> String {
    let base = binary ? 1_073_741_824.0 : 1_000_000_000.0
    let tb = total >= base * 1000
    let div = tb ? base * 1000 : base
    func n(_ x: Double) -> String { x / div >= 100 ? String(format: "%.0f", x / div) : String(format: "%.1f", x / div).replacingOccurrences(of: ".0", with: "") }
    return "\(n(used))/\(n(total)) \(tb ? "TB" : "GB")"
}
let cpuCores = Double(ProcessInfo.processInfo.activeProcessorCount)
func fmtCores(_ load: Double) -> String { String(format: "%.1f/%.0f cores", load * cpuCores, cpuCores).replacingOccurrences(of: ".0/", with: "/") }

func rate(_ b: Double) -> String { fmtBytes(b) + "/s" }

struct MiniStats: View {
    @ObservedObject var st: StatsModel
    var accent: Color
    var body: some View {
        let s = st.s
        VStack(alignment: .leading, spacing: 8) {
            bar("CPU", s.cpu, accent, fmtCores(s.cpu))
            bar("RAM", s.ram.used / s.ram.total, .cyan, fmtPair(s.ram.used, s.ram.total, binary: true))
            bar("Disk", s.disk.used / s.disk.total, .orange, fmtPair(s.disk.used, s.disk.total, binary: false))
            if let b = s.batt { bar(b.charging ? "Batt ⚡︎" : "Batt", b.pct, b.pct < 0.2 ? .red : .yellow, "") }
            HStack(spacing: 8) {
                Label(rate(s.net.down), systemImage: "arrow.down"); Label(rate(s.net.up), systemImage: "arrow.up")
            }.font(.system(size: 8)).foregroundColor(.gray).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
    func bar(_ label: String, _ v: Double, _ color: Color, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(label); Spacer(minLength: 2)
                Text(detail).font(.system(size: 8)).foregroundColor(.gray).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(Int(min(max(v, 0), 1) * 100))%").monospacedDigit().frame(minWidth: 26, alignment: .trailing)
            }.font(.system(size: 10, weight: .medium))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.2))
                    Capsule().fill(color).frame(width: g.size.width * min(max(v, 0), 1))
                }
            }.frame(height: 4).animation(.easeOut(duration: 0.6), value: v)
        }
    }
}

struct StatsPanel: View {
    @ObservedObject var st: StatsModel
    var accent: Color
    var body: some View {
        let s = st.s
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 18) {
                Ring(value: s.cpu, label: "CPU", detail: fmtCores(s.cpu), color: accent)
                Ring(value: s.ram.used / s.ram.total, label: "RAM", detail: fmtPair(s.ram.used, s.ram.total, binary: true), color: .cyan)
                Ring(value: s.disk.used / s.disk.total, label: "Disk", detail: fmtPair(s.disk.used, s.disk.total, binary: false), color: .orange)
                if let b = s.batt { Ring(value: b.pct, label: b.charging ? "Charging" : "Battery", detail: "", color: b.pct < 0.2 ? .red : .yellow) }
                Spark(data: s.cpuHist, color: accent).frame(width: 70, height: 40).padding(.top, 8)
            }
            HStack(spacing: 14) {
                Label(rate(s.net.down), systemImage: "arrow.down")
                Label(rate(s.net.up), systemImage: "arrow.up")
            }.font(.caption2).foregroundColor(.gray)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Flat top (flush with the screen edge) and rounded bottom corners, like the hardware notch.
struct BottomRounded: Shape {
    var radius: CGFloat
    var animatableData: CGFloat { get { radius } set { radius = newValue } }
    func path(in r: CGRect) -> Path {
        let k = min(radius, r.width / 2, r.height)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - k, y: r.maxY), radius: k)
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - k), radius: k)
        p.closeSubpath(); return p
    }
}

struct NotchView: View {
    @ObservedObject var m: Model
    @AppStorage("width") var w = 460.0
    @AppStorage("height") var h = 210.0
    @AppStorage("radius") var radius = 22.0
    @AppStorage("closedWidth") var cw = 200.0
    @AppStorage("animSpeed") var speed = 1.0
    @AppStorage("accent") var accentName = "Green"
    @AppStorage("artTint") var artTint = true
    @AppStorage("statsWithMusic") var statsWithMusic = true
    @AppStorage("miniPlayer") var mini = true
    @AppStorage("showProgress") var showProgress = true
    @Namespace private var ns
    @AppStorage("show_music") var sMusic = true
    @AppStorage("show_shelf") var sShelf = true
    @AppStorage("show_clips") var sClips = true
    @AppStorage("show_stats") var sStats = true

    var accent: Color { (artTint ? m.artColor : nil) ?? accents[accentName] ?? .green }
    var tabs: [Tab] { Tab.allCases.filter { [.music: sMusic, .shelf: sShelf, .clips: sClips, .stats: sStats][$0]! } }
    var cur: Tab { tabs.contains(m.tab) ? m.tab : (tabs.first ?? .music) }

    var body: some View {
        ZStack(alignment: .top) {
            if m.open { openBody.frame(width: w, height: h, alignment: .top).transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top))) }
            else if m.showMini { closedBody.transition(.opacity) }
        }
        .frame(width: m.open ? w : m.closedWidth, height: m.open ? h : m.notch.height, alignment: .top)
        .background(Color.black)
        .clipShape(BottomRounded(radius: m.open ? radius : 10))
        .animation(.spring(response: 0.42 / speed, dampingFraction: 0.78), value: m.open)
        .animation(.easeInOut(duration: 0.25 / speed), value: m.playing)
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { false }, set: { if $0 { m.open = true; m.tab = .shelf } })) { items in
            for p in items { _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { m.shelf.append(u) } } } }
            return true
        }
    }

    var closedBody: some View {
        HStack {
            Group {
                if let a = m.art { Image(nsImage: a).resizable().scaledToFill() } else { Color.gray.opacity(0.4) }
            }.frame(width: 24, height: 24).clipShape(RoundedRectangle(cornerRadius: 7))
            Spacer()
            EQ(on: m.playing, color: accent, thin: true)
        }.padding(.horizontal, 12).frame(height: m.notch.height)
    }

    var openBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ForEach(tabs, id: \.self) { t in
                    Button { select(t) } label: {
                        ZStack {
                            if cur == t { Capsule().fill(accent.opacity(0.22)).matchedGeometryEffect(id: "sel", in: ns) }
                            Image(systemName: t.symbol).foregroundColor(cur == t ? accent : .gray)
                        }.frame(width: 32, height: 24)
                    }.buttonStyle(.plain).help(t.title)
                }
                Spacer()
                Button { NotificationCenter.default.post(name: .openSettings, object: nil) } label: { Image(systemName: "gearshape").foregroundColor(.gray) }.buttonStyle(.plain)
                Button { m.pin.toggle() } label: { Image(systemName: m.pin ? "pin.fill" : "pin").foregroundColor(m.pin ? accent : .gray) }.buttonStyle(.plain)
            }.padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 6)
            ZStack { content.id(cur).transition(slide(m.dir)) }
                .padding(.horizontal, 18).padding(.bottom, 14).clipped()
                .opacity(m.shown ? 1 : 0).offset(y: m.shown ? 0 : -10)
        }
        .onAppear { m.shown = false; withAnimation(.easeOut(duration: 0.35 / speed).delay(0.12)) { m.shown = true } }
        .onDisappear { m.shown = false }
    }

    func select(_ t: Tab) {
        guard t != cur else { return }
        m.dir = (tabs.firstIndex(of: t) ?? 0) > (tabs.firstIndex(of: cur) ?? 0) ? 1 : -1
        // direction must be rendered before the tab changes, or the outgoing view animates the wrong way
        DispatchQueue.main.async { withAnimation(.spring(response: 0.38 / speed, dampingFraction: 0.82)) { m.tab = t } }
    }

    @ViewBuilder var content: some View {
        switch cur {
        case .music: music
        case .shelf: shelf
        case .clips: clips
        case .stats: stats
        }
    }

    var music: some View {
        HStack(spacing: 16) {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Group {
                        if let a = m.art { Image(nsImage: a).resizable().scaledToFill() }
                        else { ZStack { Color.white.opacity(0.1); Image(systemName: "music.note").foregroundColor(.gray) } }
                    }
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                    .scaleEffect(m.playing ? 1 : 0.92).animation(.spring(response: 0.4, dampingFraction: 0.6), value: m.playing)
                    .shadow(color: accent.opacity(m.playing ? 0.45 : 0), radius: 10)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.track).font(.headline).lineLimit(1)
                        Text(m.artist).font(.subheadline).foregroundColor(.gray).lineLimit(1)
                        EQ(on: m.playing, color: accent, thin: true).padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
                if showProgress { progress }
                HStack(spacing: 22) {
                    Button { m.skip("previous") } label: { Image(systemName: "backward.fill") }
                    Button { m.playPause() } label: { Image(systemName: m.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 30)).foregroundColor(accent) }
                    Button { m.skip("next") } label: { Image(systemName: "forward.fill") }
                    Spacer(minLength: 0)
                    Image(systemName: m.volume < 1 ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 9)).foregroundColor(.gray)
                    Slider(value: Binding(get: { m.volume }, set: { m.setVolume($0) }), in: 0...100).controlSize(.mini).tint(accent).frame(width: 56)
                }.buttonStyle(.plain)
            }
            if statsWithMusic {
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
                MiniStats(st: m.stats, accent: accent).frame(width: 150)
            }
        }.frame(maxHeight: .infinity)
    }

    var progress: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { tl in
            let dur = max(m.duration, 1)
            let pos = m.scrub ?? m.livePosition(at: tl.date)
            HStack(spacing: 6) {
                Text(fmtTime(pos)).frame(width: 30, alignment: .trailing)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule().fill(accent).frame(width: g.size.width * min(pos / dur, 1))
                    }
                    .frame(height: m.scrub == nil ? 4 : 7).frame(maxHeight: .infinity)
                    .animation(.easeOut(duration: 0.15), value: m.scrub == nil)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in m.scrub = min(max(Double(v.location.x / g.size.width), 0), 1) * dur }
                        .onEnded { _ in if let sc = m.scrub { m.seek(to: sc) }; m.scrub = nil })
                }.frame(height: 12)
                Text("-" + fmtTime(dur - pos)).frame(width: 34, alignment: .leading)
            }.font(.system(size: 9)).monospacedDigit().foregroundColor(.gray).opacity(m.duration > 0 ? 1 : 0.4)
        }
    }

    @ViewBuilder var shelf: some View {
        if m.shelf.isEmpty {
            VStack { Image(systemName: "tray.and.arrow.down").font(.title); Text("Drop files here").font(.caption) }
                .foregroundColor(.gray).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(m.shelf, id: \.self) { u in
                        VStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 48, height: 48)
                            Text(u.lastPathComponent).font(.caption2).lineLimit(1).frame(width: 64)
                        }
                        .transition(.scale.combined(with: .opacity))
                        .onDrag { NSItemProvider(object: u as NSURL) }
                        .contextMenu { Button("Remove") { withAnimation { m.shelf.removeAll { $0 == u } } } }
                    }
                }.animation(.spring(), value: m.shelf)
            }
        }
    }

    var clips: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if m.clips.isEmpty { Text("Copy some text…").foregroundColor(.gray).font(.caption) }
                ForEach(m.clips, id: \.self) { c in
                    Button {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string)
                    } label: {
                        Text(c.replacingOccurrences(of: "\n", with: " ")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6).background(Color.white.opacity(0.1)).cornerRadius(6)
                    }.buttonStyle(.plain).transition(.move(edge: .top).combined(with: .opacity))
                }
            }.animation(.spring(), value: m.clips)
        }
    }

    var stats: some View { StatsPanel(st: m.stats, accent: accent) }
}

struct SettingsView: View {
    @AppStorage("width") var w = 460.0
    @AppStorage("height") var h = 210.0
    @AppStorage("radius") var radius = 22.0
    @AppStorage("closedWidth") var cw = 200.0
    @AppStorage("animSpeed") var speed = 1.0
    @AppStorage("hoverDelay") var delay = 0.1
    @AppStorage("accent") var accent = "Green"
    @AppStorage("defaultTab") var defTab = "music"
    @AppStorage("miniPlayer") var mini = true
    @AppStorage("artTint") var artTint = true
    @AppStorage("mediaKeys") var mediaKeys = true
    @AppStorage("launchAtLogin") var launchAtLogin = true
    @AppStorage("hotkey") var hotkey = "ctrlOptSpace"
    @AppStorage("quickSeconds") var quickSeconds = 6.0
    @AppStorage("keysOpen") var keysOpen = true
    @AppStorage("miniPaused") var miniPaused = true
    @AppStorage("showProgress") var showProgress = true
    @AppStorage("statsWithMusic") var statsWithMusic = true
    @AppStorage("clipLimit") var clipLimit = 15
    @AppStorage("show_music") var sMusic = true
    @AppStorage("show_shelf") var sShelf = true
    @AppStorage("show_clips") var sClips = true
    @AppStorage("show_stats") var sStats = true

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Accent", selection: $accent) { ForEach(accents.keys.sorted(), id: \.self) { Text($0) } }
                slider("Open width", $w, 300...620)
                slider("Open height", $h, 150...300)
                slider("Corner radius", $radius, 8...40)
                slider("Mini player width", $cw, 240...320)
                Toggle("Tint accent from album art", isOn: $artTint)
                slider("Animation speed", $speed, 0.5...2)
            }
            Section("Behavior") {
                slider("Hover delay (s)", $delay, 0...1)
                Toggle("Mini player when closed", isOn: $mini)
                Toggle("Keep mini player while paused", isOn: $miniPaused)
                Toggle("Show stats beside music", isOn: $statsWithMusic)
                Toggle("F7 / F8 / F9 control playback", isOn: $mediaKeys)
                Picker("Quick view shortcut", selection: $hotkey) { ForEach(hotkeyChoices, id: \.id) { Text($0.label).tag($0.id) } }
                slider("Hide after idle (s, 0 = never)", $quickSeconds, 0...30)
                Toggle("F7 / F8 / F9 also show the notch", isOn: $keysOpen)
                Toggle("Launch at login", isOn: $launchAtLogin).onChange(of: launchAtLogin) { on in
                    if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                }
                Toggle("Track progress & timestamps", isOn: $showProgress)
                Stepper("Clipboard history: \(clipLimit)", value: $clipLimit, in: 5...50)
                Picker("Default tab", selection: $defTab) { ForEach(Tab.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
            }
            Section("Tabs") {
                Toggle("Music", isOn: $sMusic); Toggle("Shelf", isOn: $sShelf)
                Toggle("Clipboard", isOn: $sClips); Toggle("System stats", isOn: $sStats)
            }
            Button("Reset to defaults") {
                for (k, v) in defaultSettings { UserDefaults.standard.set(v, forKey: k) }
            }
        }.formStyle(.grouped).frame(width: 420, height: 700)
    }
    func slider(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        HStack { Text(t); Slider(value: v, in: r); Text(String(format: "%.1f", v.wrappedValue)).monospacedDigit().frame(width: 40) }
    }
}
