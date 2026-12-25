// Mac Throttle: the menu bar dial. It calls the `throttle` script so all rules stay in one place.
// Build: swiftc -O MacThrottleMenu.swift -o MacThrottleMenu    Run: ./MacThrottleMenu &
import Cocoa
import IOKit.ps
import SwiftUI

// Where the scripts are. The app in Applications is a copy of the program, so make-app.sh writes the folder into it.
let dir = Bundle.main.object(forInfoDictionaryKey: "ThrottleFolder") as? String ?? URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().path
let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()   // the same place the scripts use
let levelFile = home + "/.mac-throttle-level"
let maxSinceFile = home + "/.mac-throttle-max-since"   // only older builds wrote it, see migrateTimer

struct Mode { let name: String; let value: Int; let tip: String }
let modes: [Mode] = [
    Mode(name: "Sleep", value: 5, tip: "The coolest level, good for the night. One light job. Your screen and Mac stay as they are."),
    Mode(name: "Lap", value: 35, tip: "Case stays comfortable on your legs."),
    Mode(name: "Design", value: 55, tip: "Steady work. Fine all day, fans mostly quiet."),
    Mode(name: "Build", value: 75, tip: "Good speed for a full work day. Fine for 8 hours at a desk. Fans audible."),
    Mode(name: "Forge", value: 100, tip: "Fastest builds and tests: as many jobs at once as heat and memory allow. Fans loud, case hot. Rest at Build for 30 minutes after it. Never on your lap. Long daily use wears the battery faster.")
]
func modeName(_ level: Int) -> String { modes.first { $0.value == level }?.name ?? "Level \(level)" }

// ---- Mode duration: how long a mode stays on, and the mode after it. 0 seconds means it stays on. ----
let durations = [1800, 3600, 7200, 14400, 28800, 43200, 86400, 0]
func durationName(_ s: Int) -> String { s == 0 ? "Stay on" : s < 3600 ? (s < 120 ? "1 min" : "\(s / 60) min") : plural(s / 3600, "hour") }
let defaultDuration = [75: 14400, 100: 7200], defaultGoBack = [5: 35, 35: 5, 55: 35, 75: 35, 100: 75]
// Your own choices are saved as "duration75" and "goBack75". Forge is never a mode to go back to: it must not start unattended.
func duration(_ level: Int) -> Int { (prefs.object(forKey: "duration\(level)") as? Int).flatMap { durations.contains($0) ? $0 : nil } ?? defaultDuration[level] ?? 0 }
func goBack(_ level: Int, _ saved: Int? = nil) -> Int {
    let ok = { (n: Int) in n != level && n != 100 && modes.contains { $0.value == n } }
    return [saved ?? 0, prefs.integer(forKey: "goBack\(level)")].first(where: ok) ?? defaultGoBack[level] ?? 35
}
// Lives in the level file, so it survives a restart. until 0: the mode stays on.
struct ModeTimer: Equatable {
    var from = 0, until = 0, then = 0
    func over(_ now: Date) -> Bool { until > 0 && Int(now.timeIntervalSince1970) >= until }
    func done(_ now: Date) -> Double { until > from ? max(0, min(1, (now.timeIntervalSince1970 - Double(from)) / Double(until - from))) : 0 }
    func left(_ now: Date) -> String {
        let m = (until - Int(now.timeIntervalSince1970) + 59) / 60   // rounded up, so it never says 0
        return m <= 1 ? "1 min left" : m < 60 ? "\(m) min left" : m % 60 == 0 ? "\(m / 60) h left" : "\(m / 60) h \(m % 60) min left"
    }
}
// Hover text: what the level is for, then its limits as the `throttle` script gives them.
func tip(_ m: Mode, _ l: Limits?) -> String {
    var t = m.tip
    if duration(m.value) > 0 { t += " Goes back to \(modeName(goBack(m.value))) by itself after \(durationName(duration(m.value)))." }
    if let l { t += " Chip up to \(l.chip)°C, \(l.words().joined(separator: ", "))." }
    return t
}

// Panel colours: stops from cool to hot. The colour floats along the stops with the level. The pill has its own colours below.
let themes: [(name: String, stops: [NSColor], flat: Bool)] = [   // flat: no blending, each level has the colour of its nearest stop, like the stripes of a flag
    ("Midnight", [0x1f3a8a, 0x4338ca, 0x8b3fd1, 0xd63fa6, 0xe8508a].map(hex), false),
    ("Prism", [0x4f8fe8, 0x3fb68b, 0xe6c43a, 0xee8a2b, 0xee6a55].map(hex), true),
    ("Pulse", [0x2fb36b, 0x8fc23a, 0xe6c43a, 0xee8a2b, 0xe0442f].map(hex), false),
    ("Amber", [0x5b3a2e, 0xb5532a, 0xe8741f, 0xf59a1f, 0xffc43a].map(hex), false)   // brown embers to the gold of the forge
]
func hex(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
func colour(_ stops: [NSColor], _ level: Int) -> NSColor {
    let f = CGFloat(max(0, min(100, level))) / 100 * CGFloat(stops.count - 1)
    let i = min(Int(f), stops.count - 2), t = f - CGFloat(i)
    return stops[i].blended(withFraction: t, of: stops[i + 1]) ?? stops[i]
}

// Two colours from the level's own place on the theme, so every level has its own gradient.
func tile(_ stops: [NSColor], _ level: Int) -> [NSColor] { [colour(stops, level), colour(stops, level + 25)] }
// The two colours of a level's tile in a panel colour theme. A flat theme gives one solid colour: the stop nearest to the level.
func themeTile(_ i: Int, _ level: Int) -> [NSColor] {
    let t = themes[max(0, min(themes.count - 1, i))]
    guard t.flat else { return tile(t.stops, level) }
    let c = t.stops[min(t.stops.count - 1, Int((CGFloat(max(0, min(100, level))) / 100 * CGFloat(t.stops.count - 1)).rounded()))]
    return [c, c]
}
func themeStops(_ i: Int = UserDefaults.standard.integer(forKey: "theme")) -> [NSColor] { themes[max(0, min(themes.count - 1, i))].stops }
// White or dark text: whichever reads better on the worst part of the gradient.
func ink(onAll cs: [NSColor]) -> NSColor { cs.contains { ink(on: $0) != .white } ? NSColor.black.withAlphaComponent(0.85) : .white }

// Dark text on light pills (yellow, lime, light orange), white on dark ones. WCAG relative luminance.
func ink(on c: NSColor) -> NSColor {
    guard let s = c.usingColorSpace(.sRGB) else { return .white }
    func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let l = 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
    return l > 0.3 ? NSColor.black.withAlphaComponent(0.85) : .white
}

// The menu bar pill: background, text colour and background opacity are three separate choices, and every mix works.
// Every background is dark, with no pure white. `unlit` is the empty part of the icon.
let pillFills = ["Graphite", "Smoked", "Deep dusk", "Midnight", "Ember", "Plum"]
let pillTexts = ["Grey", "Soft white", "Lilac", "Warm", "Follows level"]
let pillOpacities = [40, 60, 80, 100]
struct Pill {
    var fill: [NSColor], edge: NSColor?, text: NSColor, opacity: CGFloat, unlit = NSColor.white.withAlphaComponent(0.18)
    init(_ level: Int, fill look: Int = pillFill(), text ink: Int = pillText(), opacity percent: Int = pillOpacity()) {
        // Colours given for level 35, 75 and 100. In between they blend, and below 35 they stay the first one.
        func at(_ a: Int, _ b: Int, _ c: Int) -> NSColor {
            let l = CGFloat(max(35, min(100, level)))
            return (l < 75 ? hex(a).blended(withFraction: (l - 35) / 40, of: hex(b)) : hex(b).blended(withFraction: (l - 75) / 25, of: hex(c))) ?? hex(b)
        }
        var accent = at(0xa9b4ff, 0xc9a2ff, 0xff8fb0)   // blue, purple, pink. Ember and Plum have their own.
        switch look {
        case 1: fill = [hex(0x33333c)]; edge = .white.withAlphaComponent(0.165)
        case 2: fill = tile([0x1f2a5c, 0x3a2468, 0x5a2560, 0x7a2850].map(hex), level)
        case 3: // the Midnight panel colours, a little darker
            fill = tile(themes[0].stops, level).map { $0.blended(withFraction: 0.24, of: .black) ?? $0 }
        case 4: fill = [at(0x2e2a2c, 0x3d2a2a, 0x4d2424)]; accent = at(0xf0c9a0, 0xffa97a, 0xff7d6b)
        case 5: fill = [at(0x2b2236, 0x3a2340, 0x4a2342)]; accent = at(0xc9b5e8, 0xe3a6e0, 0xff9fc0)
        default: fill = [hex(0x2c2c34)]; edge = .white.withAlphaComponent(0.12)
        }
        switch ink {
        case 1: text = hex(0xececf4)
        case 2: text = hex(0xd9d2f0)
        case 3: text = hex(0xf0c9a0)
        case 4: text = accent
        default: text = hex(0xc8c8d4)
        }
        opacity = CGFloat(percent) / 100
    }
    // The background only. The icon and the number go on top at full strength.
    func draw(_ r: NSRect) {
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.setAlpha(opacity)
        let p = NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9)
        NSGradient(colors: fill.count > 1 ? fill : [fill[0], fill[0]])?.draw(in: p, angle: -35)
        if let edge { let e = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 8.5, yRadius: 8.5); e.lineWidth = 1; edge.setStroke(); e.stroke() }
    }
}
func pillFill() -> Int { max(0, min(pillFills.count - 1, UserDefaults.standard.integer(forKey: "pillFill"))) }
func pillText() -> Int { max(0, min(pillTexts.count - 1, UserDefaults.standard.integer(forKey: "pillText"))) }
func pillOpacity() -> Int { let n = UserDefaults.standard.integer(forKey: "pillOpacity"); return pillOpacities.contains(n) ? n : 100 }
// The old single setting, "pillColour", held the background and the text together:
// Graphite, Smoked, Deep dusk, Ember, Plum, Mono, Midnight. Each one becomes the closest pair (fill, text).
func splitLook(_ old: Int) -> (fill: Int, text: Int) {
    let pairs = [(0, 4), (1, 0), (2, 2), (4, 4), (5, 4), (0, 0), (3, 1)]
    return pairs[max(0, min(pairs.count - 1, old))]
}
// Runs once: only when there is an old choice and no new one. The old key stays, so an older build still works.
func migrateLook(_ d: UserDefaults) {
    guard let old = d.object(forKey: "pillColour") as? Int, d.object(forKey: "pillFill") == nil, d.object(forKey: "pillText") == nil else { return }
    let new = splitLook(old); d.set(new.fill, forKey: "pillFill"); d.set(new.text, forKey: "pillText")
}
func pillIcon() -> Int { max(0, min(iconStyles.count - 1, UserDefaults.standard.integer(forKey: "pillIcon"))) }

// Icon styles, 14 pt high (Dots is 20 wide, Lever 28). Each one fills up with the level: evenly, the lever by mode.
let iconStyles = ["Gauge", "Ring", "Bars", "Dots", "Lever"]
// Where the lever's handle stands, in notches: 0 is Sleep, 4 is Forge. A level between two modes stands between their notches.
func leverPlace(_ level: Int) -> CGFloat {
    let v = modes.map { CGFloat($0.value) }, l = CGFloat(level)
    if l <= v[0] { return 0 }
    for i in 1..<v.count where l <= v[i] { return CGFloat(i - 1) + (l - v[i - 1]) / (v[i] - v[i - 1]) }
    return CGFloat(v.count - 1)
}
func icon(_ style: Int, _ level: Int, _ lit: NSColor, unlit: NSColor? = nil, size: CGFloat = 14) -> NSImage {
    NSImage(size: NSSize(width: style == 4 ? size * 2 : style == 3 ? size * 20 / 14 : size, height: size), flipped: false) { _ in
        NSGraphicsContext.current?.cgContext.scaleBy(x: size / 14, y: size / 14)
        let n = max(1, min(100, level)), f = CGFloat(n) / 100
        let off = unlit ?? lit.withAlphaComponent(lit.alphaComponent * 0.3)
        func count(_ parts: Int) -> Int { (n * parts + 99) / 100 }   // rounded up, so at least one part is lit
        // Clockwise from `from` degrees.
        func sweep(_ c: NSPoint, _ r: CGFloat, _ w: CGFloat, _ from: CGFloat, _ degrees: CGFloat, _ cap: NSBezierPath.LineCapStyle, _ col: NSColor) {
            let p = NSBezierPath()
            if degrees >= 360 { p.appendOval(in: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
            else { p.appendArc(withCenter: c, radius: r, startAngle: from, endAngle: from - degrees, clockwise: true) }
            p.lineWidth = w; p.lineCapStyle = cap; col.setStroke(); p.stroke()
        }
        switch style {
        case 0: // Gauge: a 240 degree arc, open at the bottom, fills from the bottom left
            let c = NSPoint(x: 7, y: 5.6)
            sweep(c, 5.6, 2.3, 210, 240, .round, off); sweep(c, 5.6, 2.3, 210, 240 * f, .round, lit)
        case 2: // Bars: four rising bars
            for i in 0..<4 {
                (i < count(4) ? lit : off).setFill()
                NSBezierPath(roundedRect: NSRect(x: 0.4 + CGFloat(i) * 3.6, y: 1, width: 2.4, height: 4 + CGFloat(i) * 8 / 3), xRadius: 1, yRadius: 1).fill()
            }
        case 3: // Dots: five in a row
            for i in 0..<5 { (i < count(5) ? lit : off).setFill(); NSBezierPath(ovalIn: NSRect(x: CGFloat(i) * 4.25, y: 5.5, width: 3, height: 3)).fill() }
        case 4: // Lever: a handle on a track, with a notch on both sides for each mode. The handle covers its own, but the last one sticks out past it.
            let place = leverPlace(n), at = 2.2 + 5.9 * place
            func bar(_ r: NSRect, _ col: NSColor) { col.setFill(); NSBezierPath(roundedRect: r, xRadius: min(r.width, r.height) / 2, yRadius: min(r.width, r.height) / 2).fill() }
            bar(NSRect(x: 0, y: 5.75, width: 28, height: 2.5), off); bar(NSRect(x: 0, y: 5.75, width: max(2.5, at), height: 2.5), lit)
            for i in 0..<5 {
                let x = 2.2 + 5.9 * CGFloat(i)
                if abs(x - at) < 2.9 { continue }
                for y in [0.8, 10.2] { bar(NSRect(x: x - 0.7, y: y, width: 1.4, height: 3), CGFloat(i) <= place ? lit : off) }
            }
            if place == 4 { for y: CGFloat in [0, 10] { bar(NSRect(x: at - 0.7, y: y, width: 1.4, height: 4), lit) } }   // at the end, its notch shows past the handle
            bar(NSRect(x: at - 2.2, y: 2, width: 4.4, height: 10), lit)
        default: // Ring: fills from the top. Flat ends, so the fill is exact.
            let c = NSPoint(x: 7, y: 7)
            sweep(c, 5.5, 2.5, 90, 360, .butt, off); sweep(c, 5.5, 2.5, 90, 360 * f, .butt, lit)
        }
        return true
    }
}

// The small clock on the pill while a mode's timer runs.
func clockMark(_ c: NSPoint, _ col: NSColor) {
    col.setStroke()
    let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 3.6, y: c.y - 3.6, width: 7.2, height: 7.2)); ring.lineWidth = 1.2; ring.stroke()
    let hands = NSBezierPath(); hands.move(to: NSPoint(x: c.x, y: c.y + 2.1)); hands.line(to: c); hands.line(to: NSPoint(x: c.x + 1.6, y: c.y))
    hands.lineWidth = 1.1; hands.lineCapStyle = .round; hands.lineJoinStyle = .round; hands.stroke()
}

func run(_ tool: String, _ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: dir + "/" + tool); p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(data: d, encoding: .utf8) ?? ""
}
func lines(_ path: String) -> [String] { ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

func readValues() -> [String: Int] {
    var v: [String: Int] = [:]
    for line in lines(levelFile) {
        let kv = line.split(separator: "=", maxSplits: 1)
        if kv.count == 2, let n = Int(kv[1]) { v[String(kv[0])] = n }
    }
    return v
}
// nil: nobody chose a time yet, for example after `throttle set` on the command line.
func readTimer(_ v: [String: Int] = readValues()) -> ModeTimer? { return v["timer_until"].map { ModeTimer(from: v["timer_from"] ?? 0, until: $0, then: v["timer_then"] ?? 0) } }
func readState(_ v: [String: Int] = readValues()) -> (level: Int, on: Bool, chipMax: Int, sims: Int, builds: Int, threads: Int) {
    return (v["level"] ?? 50, (v["enabled"] ?? 0) == 1, v["max_chip_c"] ?? 65, v["max_simulators"] ?? 2, v["max_builds"] ?? 1, v["max_threads"] ?? 3)
}

let noLimit = 99   // in Forge: no fixed number, as in the `throttle` script
struct Limits: Equatable {
    var chip = 0, threads = 1, sims = 1, builds = 1
    func words() -> [String] {
        if min(threads, sims, builds) >= noLimit { return ["no fixed job limit"] }
        return [(threads, "thread"), (sims, "simulator"), (builds, "build")].map { $0 >= noLimit ? "any \($1)s" : plural($0, $1) }
    }
    // The pop-up's three boxes: how many run, out of how many may. Threads cannot be counted, so that box has only the number that may.
    func boxes(sims running: Int, builds runningBuilds: Int) -> [Box] {
        func box(_ run: Int, _ limit: Int, _ word: String) -> Box {
            limit >= noLimit ? Box(value: "\(run)", label: "\(word)s, no limit") : Box(value: "\(run) of \(limit)", label: limit == 1 ? word : "\(word)s")
        }
        return [Box(value: threads >= noLimit ? "any" : "\(threads)", label: threads == 1 ? "thread max" : "threads max"), box(running, sims, "simulator"), box(runningBuilds, builds, "build")]
    }
}
struct Box: Equatable { let value, label: String }
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
// The `throttle` script owns every limit. The app only asks it, and asks it to change one.
func readLimits() -> [Int: Limits] {
    var out: [Int: Limits] = [:]
    for line in run("throttle", ["limits"]).split(separator: "\n") {
        let n = line.split(separator: " ").compactMap { Int($0) }
        if n.count == 6 { out[n[0]] = Limits(chip: n[1], threads: n[2], sims: n[3], builds: n[4]) }
    }
    return out
}

// ---- Status file: what other tools may read. Written when a value changes and at least once a minute. ----
// Older than max_age_s means unknown: the app is gone, or it rests because the screen sleeps. `throttle status --json` always measures now.
let maxAge = 90
let stamps = ISO8601DateFormatter()
let supportDir = home + "/Library/Application Support/MacThrottleDial"
let statusFile = supportDir + "/thermal.json"
// Private folder, private file, and never a half-written one: a new temp file, then a rename.
@discardableResult func writePrivate(_ path: String, _ object: [String: Any]) -> Bool {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return false }
    try? FileManager.default.createDirectory(atPath: supportDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    chmod(supportDir, 0o700)
    let tmp = "\(path).\(getpid()).tmp"
    unlink(tmp)
    let fd = open(tmp, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { return false }
    let wrote = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    close(fd)
    guard wrote == data.count, rename(tmp, path) == 0 else { unlink(tmp); return false }
    return true
}

// Your own processes with exactly one of these names. The start time tells a reused PID apart.
struct Proc: Equatable { let pid: pid_t, startS: UInt64, startUS: UInt64, name: String, nice: Int32; var ppid: pid_t = 0 }
func proc(_ pid: pid_t) -> Proc? {
    var i = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size, i.pbi_uid == getuid() else { return nil }
    let name = withUnsafeBytes(of: &i.pbi_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    return Proc(pid: pid, startS: i.pbi_start_tvsec, startUS: i.pbi_start_tvusec, name: name, nice: i.pbi_nice, ppid: pid_t(i.pbi_ppid))
}
func myProcesses(_ names: Set<String>) -> [Proc] { myProcesses().filter { names.contains($0.name) } }
func myProcesses() -> [Proc] {
    let mine = UInt32(PROC_UID_ONLY), size = MemoryLayout<pid_t>.size
    var pids = [pid_t](repeating: 0, count: Int(proc_listpids(mine, getuid(), nil, 0)) / size + 256)
    let n = proc_listpids(mine, getuid(), &pids, Int32(pids.count * size))
    return pids.prefix(max(0, Int(n) / size)).compactMap(proc)
}

// The hottest chip sensor and the thermal state, read inside the app: starting the `sensors` tool for each reading cost more than
// everything else together. Same private Apple calls as sensors.swift, which the scripts use. One connection, kept open. Only one thread at a time.
@_silgen_name("IOHIDEventSystemClientCreate") func hidClient(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventSystemClientSetMatching") func hidMatch(_ client: AnyObject, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices") func hidServices(_ client: AnyObject) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty") func hidProperty(_ service: AnyObject, _ key: CFString) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDServiceClientCopyEvent") func hidEvent(_ service: AnyObject, _ type: Int64, _ options: Int32, _ time: Int64) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventGetFloatValue") func hidFloat(_ event: AnyObject, _ field: Int32) -> Double
var hid: AnyObject?, chipSensors: [AnyObject] = []
func readSensors() -> (chip: Double?, thermal: String) {
    if chipSensors.isEmpty, let c = hidClient(kCFAllocatorDefault)?.takeRetainedValue() {
        _ = hidMatch(c, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        hid = c
        chipSensors = (hidServices(c)?.takeRetainedValue() as [AnyObject]? ?? []).filter { (hidProperty($0, "Product" as CFString)?.takeRetainedValue() as? String)?.contains("tdie") == true }
    }
    let chip = chipSensors.compactMap { hidEvent($0, 15, 0, 0)?.takeRetainedValue() }.map { hidFloat($0, 15 << 16) }.filter { $0 > 0 && $0 < 130 }.max()
    if chip == nil { chipSensors = []; hid = nil }   // connect again next time
    let state: String
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: state = "nominal"
    case .fair: state = "fair"
    case .serious: state = "serious"
    case .critical: state = "critical"
    @unknown default: state = "unknown"
    }
    return (chip?.rounded(), state)
}

// ---- Fans, read only. This file only reads keys of the SMC: it has no write command, so it can never control a fan. ----
struct Fans: Equatable {
    var rpm: [Double], low: [Double], high: [Double]   // one of each per fan
    // How much cooling is left, 0 to 1: 1 = all fans at their slowest, 0 = a fan at its maximum. The fan with the least left counts.
    var headroom: Double? { zip(rpm, zip(low, high)).map { min(1, max(0, ($1.1 - $0) / ($1.1 - $1.0))) }.min() }
    // How hard the fans work, 0 to 100 %: the other side of headroom. 0 = slowest, 100 = a fan at its maximum.
    var busy: Int? { headroom.map { Int(((1 - $0) * 100).rounded()) } }
    // Fans at rest run a little above their slowest speed, so only under 90 % cooling left they count as working (as in the fan record).
    var working: Bool { (headroom ?? 1) < 0.9 }
    var words: String { "Fans: " + rpm.map { Int(($0 / 10).rounded()) * 10 }.map { $0.formatted() }.joined(separator: " and ") + " rpm, \(Int(((headroom ?? 0) * 100).rounded()))% cooling left" }
}
var smc: io_connect_t = 0
func readFans() -> Fans? {   // nil: no fans, or one value is missing or strange
    if smc == 0 {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &smc) == kIOReturnSuccess else { smc = 0; return nil }
    }
    // One 80-byte block in and out: key at 0, size at 28, type at 32, result at 40, command at 42 (9 = info, 5 = read), value at 48.
    func ask(_ key: String, _ command: UInt8, size: UInt32 = 0) -> [UInt8]? {
        var send = [UInt8](repeating: 0, count: 80), got = send, n = got.count
        send.withUnsafeMutableBytes {
            $0.storeBytes(of: key.utf8.reduce(0) { $0 << 8 | UInt32($1) }, toByteOffset: 0, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: 28, as: UInt32.self); $0[42] = command
        }
        return IOConnectCallStructMethod(smc, 2, send, send.count, &got, &n) == kIOReturnSuccess && got[40] == 0 ? got : nil
    }
    func value(_ key: String) -> Double? {
        guard let info = ask(key, 9) else { return nil }
        let size = info.withUnsafeBytes { $0.load(fromByteOffset: 28, as: UInt32.self) }, type = info.withUnsafeBytes { $0.load(fromByteOffset: 32, as: UInt32.self) }
        guard let d = ask(key, 5, size: size) else { return nil }
        if type == 0x75693820, size == 1 { return Double(d[48]) }                                                               // "ui8 "
        if type == 0x666c7420, size == 4 { return Double(d.withUnsafeBytes { $0.load(fromByteOffset: 48, as: Float.self) }) }   // "flt "
        return nil
    }
    func all() -> Fans? {
        guard let n = value("FNum"), (1...8).contains(n) else { return nil }
        var f = Fans(rpm: [], low: [], high: [])
        for i in 0..<Int(n) {
            guard let a = value("F\(i)Ac"), let l = value("F\(i)Mn"), let h = value("F\(i)Mx"), l >= 0, h > l, h < 20000, a >= 0, a < h * 1.5 else { return nil }
            f.rpm.append(a); f.low.append(l); f.high.append(h)
        }
        return f
    }
    let f = all()
    if f == nil { IOServiceClose(smc); smc = 0 }   // connect again next time
    return f
}

// ---- What the fans change in the limits, without side effects. `MacThrottleMenu --test-fans` checks the rules. ----
// Build and Forge only. Much cooling left for a minute: one more build and thread. Almost none left while the chip gets warmer: no new jobs.
// The mode's chip limit and the thermal state of macOS always win, and without fan data nothing changes.
enum FanState: String { case room, normal, hold, unknown }
struct FanRules {
    static let levels = [75, 100]
    var room = SafetyRules.Streak(), steady = SafetyRules.Streak(), heats = SafetyRules.Streak()
    var state = FanState.unknown, level = 0, limit = 0, lastAt = Date.distantPast
    var past: [(at: Date, chip: Double)] = []
    var bonus: Int { state == .room ? 1 : 0 }
    // Two averages, so one jumpy reading does not count: the last 30 s against the minute before.
    func warming(_ at: Date) -> Bool {
        let new = past.filter { at.timeIntervalSince($0.at) < 30 }.map(\.chip), old = past.filter { at.timeIntervalSince($0.at) >= 30 }.map(\.chip)
        guard !new.isEmpty, !old.isEmpty else { return false }
        return new.reduce(0, +) / Double(new.count) - old.reduce(0, +) / Double(old.count) >= 2
    }
    mutating func step(_ headroom: Double?, chip: Double?, thermal: String, level: Int, limit: Int?, at: Date) -> FanState {
        guard let h = headroom, let c = chip, (10...110).contains(c) else { self = FanRules(); return .unknown }
        guard let limit, Self.levels.contains(level) else { self = FanRules(); state = .normal; return .normal }
        if level != self.level || limit != self.limit || !(0...75).contains(at.timeIntervalSince(lastAt)) { self = FanRules(); state = .normal }   // a new mode or a long gap: earn it again
        self.level = level; self.limit = limit; lastAt = at
        past = past.filter { at.timeIntervalSince($0.at) < 90 } + [(at, c)]
        let l = Double(limit), up = warming(at)
        room.add(h >= 0.5 && c <= l - 5 && thermal == "nominal", at)
        heats.add(h < 0.15 && c >= l - 15 && up, at); steady.add(!up, at)
        if state == .room, h < 0.3 || c > l - 5 || thermal != "nominal" { state = .normal }
        if state == .hold, h >= 0.3 || steady.holds(at, for: 60) { state = .normal }
        if state == .normal { if heats.count >= 2 { state = .hold } else if room.holds(at, for: 60) { state = .room } }
        return state
    }
}

// ---- Fan record: one line at each reading while a build runs or the fans work, to find better numbers for FanRules later. Local only. ----
// No names of projects or processes. Over 2 MB the oldest lines go. `MacThrottleMenu --test-record` checks it.
struct FanRecord {
    static let head = "time,level,limit_c,chip_c,thermal,fan_rpm,headroom,fan_state,builds,simulators,load,swap_mb\n"
    var path = supportDir + "/fans.csv", most = 2_000_000
    // Fans at rest run a little above their slowest speed, so only under 0.9 they count as working.
    static func wanted(_ f: Fans?, builds: Int) -> Bool { f?.headroom.map { builds > 0 || $0 < 0.9 } ?? false }
    static func line(_ at: Date, level: Int, limit: Int?, chip: Double?, thermal: String, fans f: Fans, state: FanState, builds: Int, sims: Int, load: Double, swap: Int?) -> String {
        let rpm = f.rpm.map { String(Int($0)) }.joined(separator: " ")
        let fields: [String] = [stamps.string(from: at), String(level), limit.map(String.init) ?? "", chip.map { String(Int($0)) } ?? "", thermal, rpm,
                                String(format: "%.2f", f.headroom ?? 0), state.rawValue, String(builds), String(sims), String(format: "%.1f", load), swap.map(String.init) ?? ""]
        return fields.joined(separator: ",") + "\n"
    }
    func add(_ line: String) {
        let fd = open(path, O_CREAT | O_APPEND | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let size = lseek(fd, 0, SEEK_END), text = (size == 0 ? Self.head : "") + line
        guard Int(size) + text.utf8.count > most else { _ = text.withCString { write(fd, $0, strlen($0)) }; return }
        // Full: keep the newest three quarters, whole lines only, so this happens rarely. A new file, then a rename.
        guard let all = FileManager.default.contents(atPath: path) else { return }
        let tail = all.suffix(most * 3 / 4), start = tail.firstIndex(of: 10).map { $0 + 1 } ?? tail.endIndex
        let tmp = path + ".tmp"; unlink(tmp)
        let new = open(tmp, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard new >= 0 else { return }
        let data = Data(Self.head.utf8) + tail[start...] + Data(line.utf8)
        let wrote = data.withUnsafeBytes { write(new, $0.baseAddress, $0.count) }
        close(new)
        if wrote != data.count || rename(tmp, path) != 0 { unlink(tmp) }
    }
}
func loadNow() -> Double { var l = [0.0, 0, 0]; return getloadavg(&l, 3) > 0 ? l[0] : 0 }
func swapNow() -> Int? { var u = xsw_usage(), n = MemoryLayout<xsw_usage>.size; return sysctlbyname("vm.swapusage", &u, &n, nil, 0) == 0 ? Int(u.xsu_used / 1_048_576) : nil }

// ---- Safety rules, without side effects. `MacThrottleMenu --test-safety` checks them. ----
enum Stage: Int, Comparable {
    case ok, warm, hot, danger
    var word: String { ["ok", "warm", "hot", "danger"][rawValue] }
    static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
}
struct SafetyRules {
    struct Streak {
        var count = 0, since = Date.distantPast
        mutating func add(_ over: Bool, _ at: Date) { if !over { count = 0 } else { if count == 0 { since = at }; count += 1 } }
        func holds(_ at: Date, for seconds: Double) -> Bool { count >= 3 && at.timeIntervalSince(since) >= seconds }
    }
    var last: Double?, lastAt = Date.distantPast
    var warm = Streak(), hot = Streak(), danger = Streak()
    // limit is nil while the heat limit is off: then only the danger stage counts.
    mutating func step(_ chip: Double?, _ thermal: String, limit: Int?, at: Date) -> Stage {
        let before = last, gap = at.timeIntervalSince(lastAt)
        guard let c = chip, (10...110).contains(c) else { last = nil; reset(); return .ok }
        last = c; lastAt = at
        // A jump over 20 C in one step may be a bad reading, and a gap longer than the slowest pace means the Mac slept: start counting again.
        if let before, gap > 75 || abs(before - c) > 20 { reset(); return .ok }
        let l = limit.map(Double.init) ?? .infinity, serious = thermal == "serious" || thermal == "critical"
        warm.add(c > l, at); hot.add(c >= l + 5, at)
        // Danger needs macOS to agree: 95 C with at least "fair", or macOS itself says "serious".
        danger.add(serious || (c >= 95 && thermal == "fair"), at)
        return danger.holds(at, for: 0) ? .danger : hot.holds(at, for: 60) ? .hot : warm.holds(at, for: 60) ? .warm : .ok
    }
    mutating func reset() { warm = Streak(); hot = Streak(); danger = Streak() }
}

// ---- Follow the dial, without side effects. `MacThrottleMenu --test-follow` checks the rules. ----
// Too warm or too many for the mode: first slow Claude's jobs, then pause one a minute, newest first. Never the last one: it is only slowed.
// Room again: let one go on at a time, oldest first. After the dial goes up: at once, as many as the new mode allows.
enum JobState: String { case normal, slow, paused }
struct FollowRules {
    var over = SafetyRules.Streak(), room = SafetyRules.Streak()
    var limit: Int?, cap = 0, lastAt = Date.distantPast, actedAt = Date.distantPast, relaxedAt = Date.distantPast
    var calm = 60.0   // how long it must be cool before work grows again. Doubles when that was too early, so it does not swing.
    // extra: the room that the fans give. It is not part of cap, because only a turn of the dial may start work at once.
    // jobs: oldest first. others: builds that Claude did not start; they count, but nothing touches them. limit is nil while the heat limit is off.
    mutating func step(_ jobs: [JobState], others: Int = 0, chip: Double?, serious: Bool = false, limit: Int?, cap: Int, extra: Int = 0, canPause: Bool = true, at: Date) -> [JobState] {
        guard let limit else { self = FollowRules(); return jobs.map { _ in .normal } }
        let raised = self.limit.map { limit > $0 || cap > self.cap } ?? false
        let changed = self.limit != nil && (limit != self.limit || cap != self.cap)
        self.limit = limit; self.cap = cap
        if changed || at.timeIntervalSince(lastAt) > 75 { over = .init(); room = .init() }   // a long gap: the Mac slept
        if changed { calm = 60; actedAt = .distantPast }
        lastAt = at
        let hot = serious || (chip ?? 0) > Double(limit)
        over.add(hot, at); room.add(!serious && (chip ?? 0) <= Double(limit - 5), at)
        var out = jobs
        let allowed = max(1, cap + extra - others)
        var running: Int { out.filter { $0 != .paused }.count }
        func start(_ state: JobState, upTo n: Int) { while running < n, let i = out.firstIndex(of: .paused) { out[i] = state } }
        if raised, !hot {
            out = out.map { $0 == .slow ? .normal : $0 }
            start(.normal, upTo: allowed); return out
        }
        start(.slow, upTo: 1)   // the last job never stands still
        let tooMany = running > allowed, tooWarm = over.holds(at, for: 20)
        if tooMany || tooWarm {
            if out.contains(.normal) {
                if tooWarm, at.timeIntervalSince(relaxedAt) < 300 { calm = min(960, calm * 2) }
                out = out.map { $0 == .normal ? .slow : $0 }; actedAt = at; room = .init()
            } else if canPause, running > 1, at.timeIntervalSince(actedAt) >= 60, let i = out.lastIndex(where: { $0 != .paused }) {
                if tooWarm, at.timeIntervalSince(relaxedAt) < 300 { calm = min(960, calm * 2) }
                out[i] = .paused; actedAt = at; room = .init()
            }
        } else if room.holds(at, for: calm), out.contains(where: { $0 != .normal }) {
            if running < allowed, out.contains(.paused) { start(.slow, upTo: running + 1); relaxedAt = at; room = .init() }
            else if out.contains(.slow) { out = out.map { $0 == .slow ? .normal : $0 }; relaxedAt = at; room = .init() }
        }
        return out
    }
}
let followFile = supportDir + "/follow.json", simsOffFile = supportDir + "/sims-off"
// Claude Code itself, by its path: the app bundle inside Claude Desktop, or the command line version.
func isClaude(_ p: Proc) -> Bool {
    if fakeTemp != nil { return p.name == environment["THROTTLE_TEST_CLAUDE"] }
    var b = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(p.pid, &b, UInt32(b.count)) > 0 else { return false }
    let path = String(cString: b)
    return path.hasSuffix("/claude") || path.contains("/claude/versions/")
}
// macOS keeps "background" processes on the efficiency cores. Their new children start there too. The same call as `taskpolicy -b -p`.
func setSlow(_ p: Proc, _ slow: Bool) { _ = setpriority(PRIO_DARWIN_PROCESS, id_t(p.pid), slow ? PRIO_DARWIN_BG : 0) }

let journalFile = supportDir + "/pause.json"
let logFile = home + "/Library/Logs/MacThrottleDial.log"
func log(_ text: String) {
    let line = "\(stamps.string(from: Date())) \(text)\n"
    try? FileManager.default.createDirectory(atPath: home + "/Library/Logs", withIntermediateDirectories: true)
    if let size = (try? FileManager.default.attributesOfItem(atPath: logFile))?[.size] as? Int, size > 1_000_000 { rename(logFile, logFile + ".old") }
    let fd = open(logFile, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW, 0o600)
    if fd >= 0 { _ = line.withCString { write(fd, $0, strlen($0)) }; close(fd) }
}

// Test mode: THROTTLE_FAKE_TEMP=97 [THROTTLE_FAKE_THERMAL=serious] THROTTLE_TEST_NAMES=some-dummy. It needs its own HOME,
// touches only processes with the test names, and only logs what it would do to simulators.
let environment = ProcessInfo.processInfo.environment
let fakeTemp = environment["THROTTLE_FAKE_TEMP"].flatMap(Double.init)
let heavyNames: Set<String> = fakeTemp == nil ? ["xcodebuild", "swift-frontend"] : Set((environment["THROTTLE_TEST_NAMES"] ?? "").split(separator: ",").map(String.init))
let jobNames: Set<String> = fakeTemp == nil ? ["xcodebuild", "swift-build", "swift-test"] : heavyNames

// How long until the next reading. nil: rest. Fast only when somebody looks, a build runs or it gets hot.
func pace(chip: Double?, calm: Bool, builds: Int, limit: Int?, safety: Bool, paused: Bool, watched: Bool, asleep: Bool, saving: Bool, follow: Bool = false) -> Double? {
    if asleep && !safety && !paused { return follow ? (saving ? 60 : 30) : nil }
    if paused || watched || !calm || builds > 0 || (chip ?? 0) >= 60 { return 10 }
    if safety, let limit, let chip, chip > Double(limit - 5) { return 10 }
    return saving && !safety ? 60 : 30
}
// Samples the Mac on its own queue, so a busy window never delays it.
final class Engine {
    let queue = DispatchQueue(label: "macthrottle.engine", qos: .utility, autoreleaseFrequency: .workItem)
    let lock = NSRecursiveLock()
    var closing = false
    var timer: DispatchSourceTimer?, signals: [DispatchSourceSignal] = [], awake: NSObjectProtocol?
    var publish: (Double?, String) -> Void = { _, _ in }

    func start() {
        log("start"); resumeAll("Mac Throttle started"); release("Mac Throttle started")
        for s in [SIGTERM, SIGINT] {
            signal(s) { _ in }   // a handler, not SIG_IGN: child tools must not inherit an ignored signal
            let source = DispatchSource.makeSignalSource(signal: s, queue: .global(qos: .userInteractive))
            source.setEventHandler { [weak self] in self?.stop(); exit(0) }
            source.resume(); signals.append(source)
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now())
        t.setEventHandler { [weak self] in self?.step() }
        t.resume(); timer = t
    }
    // Only used on the queue.
    private var watched = false, asleep = false
    private var written: NSDictionary?, writtenAt = Date.distantPast
    func kick() { queue.async { self.timer?.schedule(deadline: .now()) } }   // a reading now, then the normal pace
    func watch(_ on: Bool) { queue.async { self.watched = on; if on { self.timer?.schedule(deadline: .now()) } } }
    func screen(asleep off: Bool) { queue.async { self.asleep = off; if !off { self.timer?.schedule(deadline: .now()) } } }
    func macWoke() { queue.async { self.rules.reset(); self.timer?.schedule(deadline: .now()) } }
    private func next(_ chip: Double?, _ thermal: String, builds: Int, limit: Int?) {
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled || IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
        let safety = prefs.bool(forKey: "safetyActions")
        lock.lock(); let busy = !jobs.isEmpty; lock.unlock()
        var wait = pace(chip: chip, calm: thermal == "nominal" && stage < .hot, builds: builds, limit: limit, safety: safety, paused: pausedUntil != nil || busy, watched: watched, asleep: asleep, saving: saving, follow: prefs.bool(forKey: "followDial"))
        // Without this macOS may slow the timer of an app that has no window. Only the safety actions and jobs that follow the dial need that.
        let alert = safety || busy
        if alert, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Mac Throttle watches running jobs") }
        if !alert, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        if let until = pausedUntil, let w = wait { wait = min(w, max(0.1, until.timeIntervalSinceNow)) }   // a pause ends on time
        if let wait { timer?.schedule(deadline: .now() + wait, leeway: .milliseconds(Int(wait * (safety ? 50 : 100)))) } else { timer?.schedule(deadline: .distantFuture) }
    }
    func step() {
        if let until = pausedUntil, Date() >= until { resumeAll("90 seconds are over") }   // first, whatever happens below
        var (chip, thermal) = readSensors()
        if let f = fakeTemp { chip = f; thermal = environment["THROTTLE_FAKE_THERMAL"] ?? thermal }
        let s = readState(), now = Date()
        let next = rules.step(chip, thermal, limit: s.on ? s.chipMax : nil, at: now)
        if next != stage { log("stage \(next.word): chip \(chip.map { String(Int($0)) } ?? "?")C, limit \(s.chipMax)C, thermal \(thermal)") }
        stage = next
        let f = fakeTemp == nil ? readFans() : environment["THROTTLE_FAKE_FANS"].flatMap(Double.init).map { Fans(rpm: [$0], low: [2000], high: [8000]) }
        lock.lock()
        let was = fans.state, after = fans.step(f?.headroom, chip: chip, thermal: thermal, level: s.level, limit: s.on ? s.chipMax : nil, at: now); fan = f
        lock.unlock()
        if was != after { log("fans \(after.rawValue): \(f?.headroom.map { String(Int($0 * 100)) } ?? "?")% cooling left, chip \(chip.map { String(Int($0)) } ?? "?")C, limit \(s.chipMax)C") }
        if prefs.bool(forKey: "safetyActions") { act(now, allowed: s.sims, "chip \(chip.map { String(Int($0)) } ?? "?") of \(s.chipMax)°C") }
        follow(now, chip, thermal, s)
        let builds = writeStatus(chip, thermal)
        if let f, FanRecord.wanted(f, builds: builds) {
            record.add(FanRecord.line(now, level: s.level, limit: s.on ? s.chipMax : nil, chip: chip, thermal: thermal, fans: f, state: after, builds: builds, sims: simsNow, load: loadNow(), swap: swapNow()))
        }
        self.next(chip, thermal, builds: builds, limit: s.on ? s.chipMax : nil)
        DispatchQueue.main.async { self.publish(chip, thermal) }
    }
    let record = FanRecord()
    private var simsNow = 0   // only used on the queue
    var fans = FanRules(), fan: Fans?   // use both with the lock held
    var fanNow: Fans? { lock.lock(); defer { lock.unlock() }; return fan }   // for the pill, the pop-up and the menu
    var fanBonus: Int { lock.lock(); defer { lock.unlock() }; let s = readState(); return s.on && s.level == fans.level && s.builds < noLimit ? fans.bonus : 0 }
    var lastSwitch: [String: Any]?   // the last time a mode's time ended
    func switched(_ from: Int, _ to: Int) {
        lock.lock(); defer { lock.unlock() }
        lastSwitch = ["time": stamps.string(from: Date()), "from": modeName(from), "to": modeName(to), "why": "time is over"]
    }
    // Returns how many builds run.
    @discardableResult func writeStatus(_ chip: Double?, _ thermal: String, last: Bool = false) -> Int {
        let v = readValues(), s = readState(v), t = readTimer(v), runs = s.on && (t?.until ?? 0) > 0
        let heavy = myProcesses(["launchd_sim", "xcodebuild"]), builds = heavy.filter { $0.name == "xcodebuild" }.count   // one launchd_sim per booted simulator
        if !last { simsNow = heavy.count - builds }
        lock.lock(); defer { lock.unlock() }
        if closing && !last { return builds }
        let known = !last && fan != nil, more = known && s.on && s.level == fans.level && s.builds < noLimit ? fans.bonus : 0   // the file has the limits that count now, with the extra room
        var status: [String: Any] = [
            "schema": 1, "max_age_s": maxAge,
            "enabled": s.on, "level": s.level, "mode": modes.first { $0.value == s.level }?.name ?? "custom",
            "chip_temp_c": chip.map { $0 as Any } ?? NSNull(), "chip_limit_c": s.chipMax,
            "thermal_state": ["nominal", "fair", "serious", "critical"].contains(thermal) ? thermal : "unknown",
            "max_threads": s.threads + more, "max_simulators": s.sims, "max_builds": s.builds + more,
            "fan_count": known ? fan!.rpm.count as Any : NSNull(), "fan_rpm": known ? fan!.rpm.map { Int($0 / 250) * 250 } as Any : NSNull(), "fan_max_rpm": known ? fan!.high.map { Int($0) } as Any : NSNull(),
            "fan_state": known ? fans.state.rawValue : "unknown", "fan_bonus": more,
            "simulators_booted": heavy.count - builds, "xcodebuild_running": builds,
            "safety": safetyWord, "claude_slow": jobs.filter { $0.state == .slow }.count, "claude_paused": jobs.filter { $0.state == .paused }.count,
            "mode_until": runs ? stamps.string(from: Date(timeIntervalSince1970: Double(t!.until))) as Any : NSNull(),
            "mode_after": runs ? goBack(s.level, t!.then) as Any : NSNull(), "last_switch": lastSwitch.map { $0 as Any } ?? NSNull(), "app_pid": Int(getpid())
        ]
        // The same values again: no write for up to a minute. With the safety actions on, or a slowed or paused job, every reading counts, because the watchdog wants a file under 20 s old.
        let now = Date(), same = written?.isEqual(to: status) == true, age = now.timeIntervalSince(writtenAt)
        if same, !last, (0..<50).contains(age), !prefs.bool(forKey: "safetyActions"), pausedUntil == nil, !jobs.contains(where: { $0.state != .normal }), access(statusFile, F_OK) == 0 { return builds }
        let plain = status as NSDictionary
        // Fans never stand still, so above they count in steps of 250. The file gets the real numbers.
        status["fan_rpm"] = known ? fan!.rpm.map { Int($0) } as Any : NSNull()
        status["fan_headroom"] = known ? fan!.headroom.map { NSDecimalNumber(string: String(format: "%.2f", $0)) } as Any : NSNull()
        status["timestamp"] = stamps.string(from: now)
        if writePrivate(statusFile, status) { written = plain; writtenAt = now }
        return builds
    }
    var safetyWord: String { pausedUntil != nil ? "paused" : stage.word }   // call with the lock held

    // ---- Safety actions. They never quit an app, delete a file or erase a simulator. ----
    var rules = SafetyRules(), stage = Stage.ok
    var pausedUntil: Date?, quietUntil = Date.distantPast          // quiet: no new pause for 5 minutes after one
    var lastSims = [Stage: Date]()                                 // the same step at most every 5 minutes
    let simQueue = DispatchQueue(label: "macthrottle.simulators")
    func act(_ now: Date, allowed: Int, _ why: String) {
        if stage == .danger { pause(now) }
        if stage >= .hot {
            for p in myProcesses(heavyNames) where p.nice < 10 { if setpriority(PRIO_PROCESS, id_t(p.pid), 10) == 0 { log("lower priority: \(p.name) \(p.pid)") } }
        }
        let step = min(stage, .hot)
        guard step >= .warm, now.timeIntervalSince(lastSims[step] ?? .distantPast) >= 300 else { return }
        lastSims[step] = now
        simQueue.async { self.shutDownSimulators(keep: step == .hot ? 0 : allowed, step, why) }
    }
    func shutDownSimulators(keep: Int, _ step: Stage, _ why: String) {
        var booted: [(id: String, at: String)] = []
        if let d = try? JSONSerialization.jsonObject(with: Data(xcrun(["simctl", "list", "devices", "booted", "-j"]).utf8)) as? [String: Any], let all = d["devices"] as? [String: [[String: Any]]] {
            for x in all.values.joined() where x["state"] as? String == "Booted" { if let id = x["udid"] as? String { booted.append((id, x["lastBootedAt"] as? String ?? "")) } }
        }
        let extra = booted.sorted { $0.at > $1.at }.dropFirst(keep)   // the newest ones stay
        for x in extra {
            if fakeTemp != nil { log("test mode, would shut down simulator \(x.id)"); continue }
            log("shut down simulator \(x.id)"); _ = xcrun(["simctl", "shutdown", x.id])
        }
        let sims = extra.isEmpty ? "" : " · \(plural(extra.count, "simulator")) shut down"
        tell((step == .hot ? "Builds at low priority" : "Mac is over its limit") + " · \(why)\(sims)")
    }
    func xcrun(_ args: [String]) -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
    func tell(_ text: String) {
        log("notify: \(text)")
        if fakeTemp == nil { DispatchQueue.main.async { (NSApp.delegate as? App)?.notify(text) } }
    }

    // A paused build needs the watchdog: without it a crash of this app would leave the build frozen.
    let watchdogPlist = home + "/Library/LaunchAgents/local.macthrottlewatchdog.plist"
    // Freezes builds for at most 90 s. The journal is written before the first signal, so a crash can always be undone.
    func pause(_ now: Date) {
        lock.lock(); defer { lock.unlock() }
        guard !closing, prefs.bool(forKey: "safetyActions"), pausedUntil != nil || now >= quietUntil else { return }   // asked again: the switch may be off since the sample
        let old = journal(), new = myProcesses(heavyNames).filter { p in !old.contains { $0.pid == p.pid && $0.startS == p.startS && $0.startUS == p.startUS } }
        guard !new.isEmpty else { return }
        guard FileManager.default.fileExists(atPath: watchdogPlist) else { log("watchdog is not installed, so no pause"); return }
        let first = pausedUntil == nil, until = pausedUntil ?? now.addingTimeInterval(90)
        guard writePrivate(journalFile, ["schema": 1, "until_s": Int(until.timeIntervalSince1970),
                                         "processes": (old + new).map { ["pid": Int($0.pid), "start_s": $0.startS, "start_us": $0.startUS] as [String: Any] }]) else { log("no journal, so no pause"); return }
        pausedUntil = until
        if first {   // on time, even if a sample hangs. step() and the watchdog are the backups.
            DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 89.5) { [weak self] in
                guard let self else { return }
                lock.lock(); defer { lock.unlock() }
                if pausedUntil == until { resumeAll("90 seconds are over") }
            }
        }
        for p in new where same(p) { kill(p.pid, SIGSTOP); log("paused \(p.name) \(p.pid)") }
        if first { tell("Builds paused for up to 90 seconds · macOS heat state is high") }
    }
    func same(_ p: Proc) -> Bool { proc(p.pid).map { $0.startS == p.startS && $0.startUS == p.startUS } ?? false }
    func journal(_ file: String = journalFile) -> [Proc] {
        guard let d = FileManager.default.contents(atPath: file), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return (j["processes"] as? [[String: Any]] ?? []).compactMap {
            guard let p = $0["pid"] as? Int, let pid = pid_t(exactly: p), let a = $0["start_s"] as? UInt64, let b = $0["start_us"] as? UInt64 else { return nil }
            return Proc(pid: pid, startS: a, startUS: b, name: "", nice: 0)
        }
    }
    func resumeAll(_ why: String) {
        lock.lock(); defer { lock.unlock() }
        let all = journal()
        for p in all where same(p) { kill(p.pid, SIGCONT); log("resumed \(p.pid): \(why)") }
        unlink(journalFile)
        if pausedUntil != nil || !all.isEmpty { quietUntil = Date().addingTimeInterval(300) }
        pausedUntil = nil
    }

    // ---- Follow the dial: Claude's own jobs shrink to what the mode allows, and grow again. Not a safety action: it has its own switch, off by default. ----
    struct Job { let root: Proc; var state = JobState.normal; var since = Date() }
    var followRules = FollowRules(), jobs: [Job] = [], freeUntil = Date.distantPast, fanExtra = 0, fanLevel = 0, simsAt = Date.distantPast, simsOver: Date?
    var following: String {   // one line for the menu
        lock.lock(); defer { lock.unlock() }
        let slow = jobs.filter { $0.state == .slow }.count, paused = jobs.filter { $0.state == .paused }.count
        return jobs.isEmpty ? "no jobs" : slow + paused == 0 ? "\(plural(jobs.count, "job")), full speed" : "\(plural(jobs.count, "job")), \(slow) slowed, \(paused) paused"
    }
    func follow(_ now: Date, _ chip: Double?, _ thermal: String, _ s: (level: Int, on: Bool, chipMax: Int, sims: Int, builds: Int, threads: Int)) {
        lock.lock(); defer { lock.unlock() }
        guard !closing, prefs.bool(forKey: "followDial") else { if !jobs.isEmpty { release("the switch is off") }; return }
        guard now >= freeUntil else { return }
        let all = myProcesses(), byPid = Dictionary(all.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        func above(_ p: Proc) -> [Proc] { var up: [Proc] = [], at = p; while let q = byPid[at.ppid], up.count < 40 { up.append(q); at = q }; return up }
        let named = all.filter { jobNames.contains($0.name) }, tops = named.map { ($0, above($0)) }.filter { !$0.1.contains { jobNames.contains($0.name) } }
        let known = jobs
        var next: [Job] = []
        for (p, up) in tops {
            if let j = known.first(where: { $0.root.pid == p.pid && $0.root.startS == p.startS && $0.root.startUS == p.startUS }) { next.append(j) }
            else if up.contains(where: isClaude) { next.append(Job(root: p)) }
        }
        next.sort { ($0.root.startS, $0.root.startUS) < ($1.root.startS, $1.root.startUS) }
        // Sleep and Lap mean one heavy job, also with a higher limit of your own. The same rule as `throttle pace`.
        let cap = s.level < 50 ? 1 : s.builds
        // The extra build that the fans gave may end, but then a running job is not paused for it. It stays allowed until it is gone, or the dial moves.
        if fans.bonus > 0 { fanExtra = fans.bonus } else if tops.count <= cap || s.level != fanLevel || !s.on { fanExtra = 0 }
        fanLevel = s.level
        let want = followRules.step(next.map(\.state), others: tops.count - next.count, chip: chip, serious: thermal == "serious" || thermal == "critical",
                                    limit: s.on ? s.chipMax : nil, cap: cap, extra: fanExtra, canPause: FileManager.default.fileExists(atPath: watchdogPlist), at: now)
        let before = next.map(\.state)
        for i in next.indices where next[i].state != want[i] { next[i].state = want[i]; next[i].since = now }
        jobs = next
        // Their whole family: the build tool starts helpers and compilers. The journal comes before the first signal, so a crash can always be undone.
        func family(_ root: Proc, _ all: [Proc]) -> [Proc] {
            let kids = Dictionary(grouping: all, by: \.ppid); var out = [root], i = 0
            while i < out.count { out += (kids[out[i].pid] ?? []).filter { k in !out.contains { $0.pid == k.pid } }; i += 1 }
            return out
        }
        var held: [Proc] = [], snapshot = all
        for round in 0..<5 {   // a child can start while its parent is being stopped, so look again until there is nothing new
            let touched = next.filter { $0.state != .normal }.flatMap { family($0.root, snapshot) }
            let new = touched.filter { !held.contains($0) && same($0) }
            if round > 0 && new.isEmpty { break }
            held += new
            guard saveFollow(held) else { log("no follow journal, so nothing is slowed or paused"); undo(held); jobs = []; return }
            for j in next where j.state != .normal {
                for p in family(j.root, snapshot) where new.contains(p) { setSlow(p, true); if j.state == .paused { kill(p.pid, SIGSTOP) } }
            }
            snapshot = myProcesses()
        }
        for (i, j) in next.enumerated() where before[i] != j.state {
            let f = family(j.root, snapshot)
            if j.state == .normal { f.forEach { setSlow($0, false) } }
            if before[i] == .paused { f.reversed().forEach { kill($0.pid, SIGCONT) } }   // helpers first, the build tool last
            log("follow: \(j.root.name) \(j.root.pid) \(before[i].rawValue) -> \(j.state.rawValue), chip \(chip.map { String(Int($0)) } ?? "?")C, limit \(s.chipMax)C, \(modeName(s.level))")
        }
        followSimulators(now, allowed: s.on ? s.sims : 99, calm: !next.contains { $0.state != .normal } && (chip ?? 0) < Double(s.on ? s.chipMax : 999))
    }
    // Keys in this order: the watchdog and the `throttle` script read them as text.
    func saveFollow(_ held: [Proc]) -> Bool {
        guard jobs.contains(where: { $0.state != .normal }) else { unlink(followFile); return true }
        return writePrivate(followFile, ["schema": 1, "paused": jobs.filter { $0.state == .paused }.count, "slow": jobs.filter { $0.state == .slow }.count,
            "jobs": jobs.map { ["job": Int($0.root.pid), "name": $0.root.name, "state": $0.state.rawValue, "since": stamps.string(from: $0.since)] as [String: Any] },
            "processes": held.map { ["pid": Int($0.pid), "start_s": $0.startS, "start_us": $0.startUS] as [String: Any] }])
    }
    func undo(_ ps: [Proc]) { for p in ps where same(p) { setSlow(p, false); kill(p.pid, SIGCONT) } }
    func release(_ why: String) {
        lock.lock(); defer { lock.unlock() }
        let all = journal(followFile)
        undo(all); unlink(followFile)
        if !all.isEmpty { log("follow: all jobs at full speed, \(why)") }
        jobs = []; followRules = FollowRules()
    }
    // Simulators: the script knows which ones Claude started. More than the mode allows for a minute: shut down idle ones of Claude. Room again: start them again, one a minute.
    func followSimulators(_ now: Date, allowed: Int, calm: Bool) {
        let booted = myProcesses(["launchd_sim"]).count, asked = fakeTemp == nil ? booted : Int(environment["THROTTLE_TEST_SIMS"] ?? "0") ?? 0
        if asked <= allowed { simsOver = nil } else if simsOver == nil { simsOver = now }
        guard now.timeIntervalSince(simsAt) >= 60 else { return }
        let word: String
        if let t = simsOver, now.timeIntervalSince(t) >= 60 { word = "reduce" }
        else if asked < allowed, calm, access(simsOffFile, F_OK) == 0 { word = "restore" } else { return }
        simsAt = now
        simQueue.async { let said = run("throttle", ["sims", word, String(allowed)]); if !said.isEmpty { log("follow: \(said.replacingOccurrences(of: "\n", with: "; "))") } }
    }

    // Quit, log out or SIGTERM.
    func stop() {
        lock.lock(); let first = !closing; closing = true; resumeAll("Mac Throttle quits"); release("Mac Throttle quits"); lock.unlock()
        if first { log("quit"); writeStatus(nil, "unknown", last: true) }
    }
}

// Saved choices. The views use the same keys with @AppStorage.
let prefs = UserDefaults.standard
let detailNames = ["Detailed", "Simple", "Compact"], lookNames = ["Vivid", "Spotlight", "Graphite"], pillNames = ["Full", "Outline", "Plain", "Icon"]
let defaultPrefs: [String: Any] = ["appearance": 0, "detail": 0, "panelLook": 0, "pill": 0, "theme": 0, "pillIcon": 1, "pillFill": 0, "pillText": 0, "pillOpacity": 100, "pillName": false, "pillFan": true, "pillFanAlways": false, "tileInk": 0, "forgeNotify": true, "safetyActions": false, "followDial": false]   // both stay off until the user switches them on

// Hide: the screen light and the keyboard light go all the way down, and the first key or mouse move brings them back.
// This uses Apple's private DisplayServices and CoreBrightness, loaded by name. If one is missing on this Mac, that part is skipped.
// The old levels stay in the settings until they are back, so a crash or a quit cannot leave the Mac dark: the next launch puts them back.
final class Dimmer {
    private typealias GetScreen = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetScreen = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetKeys = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetKeys = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private let getScreen: GetScreen?, setScreen: SetScreen?
    private let keyClient: NSObject?, keyboards: [UInt64]
    private var watcher: Timer?, since = 0.0
    var active: Bool { watcher != nil }
    init() {
        let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        getScreen = ds.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetScreen.self) }
        setScreen = ds.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetScreen.self) }
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        let client = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
        let ids = Selector(("copyKeyboardBacklightIDs"))
        keyClient = client
        keyboards = (client?.responds(to: ids) == true ? client?.perform(ids)?.takeRetainedValue() as? [NSNumber] : nil)?.map(\.uint64Value) ?? []
    }
    private func displays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        return CGGetOnlineDisplayList(16, &ids, &n) == .success ? Array(ids.prefix(Int(n))) : []
    }
    private func screenLevel(_ d: CGDirectDisplayID) -> Float? { var v: Float = 0; return getScreen?(d, &v) == 0 ? v : nil }
    private func keyLevel(_ k: UInt64) -> Float? {
        let sel = Selector(("brightnessForKeyboard:"))
        guard let c = keyClient, c.responds(to: sel) else { return nil }
        return unsafeBitCast(c.method(for: sel), to: GetKeys.self)(c, sel, k)
    }
    private func setKey(_ k: UInt64, _ v: Float) {
        let sel = Selector(("setBrightness:forKeyboard:"))
        guard let c = keyClient, c.responds(to: sel) else { return }
        _ = unsafeBitCast(c.method(for: sel), to: SetKeys.self)(c, sel, v, k)
    }
    /// What the lights are now: one number for each screen and each keyboard we can read. For the debug test.
    func levels() -> (screens: [Float], keys: [Float]) { (displays().compactMap(screenLevel), keyboards.compactMap(keyLevel)) }
    /// False: nothing on this Mac can be dimmed.
    @discardableResult func dim() -> Bool {
        if active { return true }
        var screens = [String: Double](), keys = [String: Double]()
        for d in displays() { if let v = screenLevel(d) { screens["\(d)"] = Double(v) } }
        for k in keyboards { if let v = keyLevel(k) { keys["\(k)"] = Double(v) } }
        guard !screens.isEmpty || !keys.isEmpty else { return false }
        prefs.set(screens, forKey: "dimScreen"); prefs.set(keys, forKey: "dimKeys")
        for d in displays() where screens["\(d)"] != nil { _ = setScreen?(d, 0) }
        for k in keyboards where keys["\(k)"] != nil { setKey(k, 0) }
        since = ProcessInfo.processInfo.systemUptime
        watcher = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() }
        return true
    }
    // The click on Hide is input too, so the first 2 seconds do not count. After that, any key, click or mouse move brings the light back.
    private func look() {
        guard ProcessInfo.processInfo.systemUptime - since > 2 else { return }
        if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 0.4 { restore() }
    }
    /// Also right after a launch: levels left in the settings mean the last run ended while dark.
    func restore() {
        watcher?.invalidate(); watcher = nil
        let screens = prefs.dictionary(forKey: "dimScreen") as? [String: Double] ?? [:], keys = prefs.dictionary(forKey: "dimKeys") as? [String: Double] ?? [:]
        for (d, v) in screens { if let id = CGDirectDisplayID(d) { _ = setScreen?(id, Float(v)) } }
        for (k, v) in keys { if let id = UInt64(k) { setKey(id, Float(v)) } }
        prefs.removeObject(forKey: "dimScreen"); prefs.removeObject(forKey: "dimKeys")
    }
    var left: Bool { prefs.object(forKey: "dimScreen") != nil || prefs.object(forKey: "dimKeys") != nil }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var chip = "?", thermal = "unknown"
    var barLook: NSKeyValueObservation?
    var darkBar: Bool { item.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    var drawnDark = false

    func applicationDidFinishLaunching(_ n: Notification) {
        if dimmer.left { dimmer.restore() }   // the last run ended while the Mac was dark
        menu.delegate = self
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
#if canImport(AppKit, _version: 2700)   // the macOS 27 SDK
        if #available(macOS 27, *) { item.expandedInterfaceDelegate = self }
#endif
        // Cmd-W closes the settings windows. The app has no visible main menu.
        let main = NSMenu(), file = NSMenuItem(), sub = NSMenu()
        sub.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")); file.submenu = sub; main.addItem(file); NSApp.mainMenu = main
        // Only on a real dark/light change: setting the image also reports an appearance change, which would loop.
        barLook = item.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { if let self, self.darkBar != self.drawnDark { self.rebuildBar() } }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async {   // later, because macOS can send this in the middle of a layout
                guard let self else { return }
                let safety = prefs.bool(forKey: "safetyActions"), follow = prefs.bool(forKey: "followDial")
                if follow != self.hadFollow { self.hadFollow = follow; self.engine.kick() }
                if safety != self.hadSafety { self.hadSafety = safety; self.engine.kick() }
                self.rebuild()
            }
        }
        // macOS tells the app when something changes, so it does not have to look again and again.
        func on(_ c: NotificationCenter, _ names: [Notification.Name], _ act: @escaping (App) -> Void) {
            for n in names { c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in if let self { act(self) } } }
        }
        let space = NSWorkspace.shared.notificationCenter
        on(space, [NSWorkspace.screensDidSleepNotification]) { $0.engine.screen(asleep: true) }
        on(space, [NSWorkspace.screensDidWakeNotification]) { $0.engine.screen(asleep: false) }
        on(space, [NSWorkspace.didWakeNotification]) { $0.tick(); $0.engine.macWoke() }
        on(.default, [.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]) { $0.tick() }
        on(.default, [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange]) { $0.engine.kick() }
        _ = ProcessInfo.processInfo.thermalState   // macOS sends the change only after somebody asked once
        dial.limits = readLimits()
        migrateTimer()
        // Hidden, for tests: the mode in use gets a 1-minute timer.
        if CommandLine.arguments.contains("--test-minute"), readState().on { stay(60) }
        tick()
        engine.publish = { [weak self] c, t in self?.show(c, t) }
        engine.start()
        watchLevel()
        warmUp()
    }
    // The pop-up and the windows are built once, hidden, a moment after launch, one at a time. Then the first click does not wait for SwiftUI.
    func warmUp() {
        let steps: [() -> Void] = [
            { self.panel.contentView?.layoutSubtreeIfNeeded() },
            { self.window("Mac Throttle Settings", SettingsView(app: self)).contentViewController?.view.layoutSubtreeIfNeeded() },
            { self.window("Level Limits", LimitsView(dial: self.dial, app: self)).contentViewController?.view.layoutSubtreeIfNeeded() },
            { self.window("Schedule", ScheduleView(app: self)).contentViewController?.view.layoutSubtreeIfNeeded() }]
        for (i, step) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(i) * 0.5) { step() } }
    }
    var hadSafety = prefs.bool(forKey: "safetyActions"), hadFollow = prefs.bool(forKey: "followDial")

    // ---- The level file changes when you pick a mode, here or with `throttle set`. macOS tells the app, so nothing has to look every few seconds. ----
    var levelWatch: DispatchSourceFileSystemObject?, settle: DispatchWorkItem?
    func watchLevel() {
        levelWatch?.cancel(); levelWatch = nil
        let fd = open(levelFile, O_EVTONLY)
        guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        w.setEventHandler { [weak self] in self?.levelChanged() }
        w.setCancelHandler { close(fd) }
        w.resume(); levelWatch = w
    }
    func levelChanged() {
        watchLevel(); rebuild()   // the script puts a new file in its place, so watch that one
        // A moment later, so `throttle set` and a `throttle timer` right after it count as one change.
        settle?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.tick(); self?.engine.kick() }
        settle = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
    // One timer for the next moment that matters: the end of the mode or the next change in the schedule. On the wall clock, so it is right after sleep too.
    var alarm: DispatchSourceTimer?
    func setAlarm() {
        alarm?.cancel(); alarm = nil
        let v = readValues(), until = readTimer(v)?.until ?? 0, w = week, now = Date()
        guard readState(v).on else { return }
        guard let at = [until > 0 ? Date(timeIntervalSince1970: Double(until)) : nil, w.paused ? nil : w.nextChange(after: now)].compactMap({ $0 }).min() else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(wallDeadline: .now() + max(0.1, at.timeIntervalSince(now)), leeway: .seconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume(); alarm = t
    }
    let engine = Engine()
    func applicationWillTerminate(_ n: Notification) { engine.stop(); if dimmer.active { dimmer.restore() } }
    let dimmer = Dimmer()
    // Hide: close the panel, then screen and keyboard light all the way down until the next key or mouse move.
    func hide() { closePanel(); dimmer.dim() }
    var menuOpen = false
    func menuNeedsUpdate(_ m: NSMenu) { rebuildMenu() }
    func menuWillOpen(_ m: NSMenu) { menuOpen = true; engine.kick() }
    func menuDidClose(_ m: NSMenu) { menuOpen = false }

    func tick() { checkTimer(); checkPlan(); setAlarm() }   // the engine brings the temperature
    func show(_ c: Double?, _ t: String) {
        if levelWatch == nil { watchLevel(); if levelWatch != nil { tick() } }   // the level file was gone for a moment
        chip = c.map { String(Int($0)) } ?? "?"; thermal = t; rebuild()
    }

    // ---- Bar item: icon that grows with the level, temperature, and the mode name if you want it ----
    var drawn: [AnyHashable] = []   // what the pill shows now
    let copy = BarCopy()
    func rebuildBar() {
        let v = readValues(), s = readState(v), timed = (readTimer(v)?.until ?? 0) > 0
        guard let b = item.button else { return }
        // Nothing new: leave the pill alone. Every choice that changes its looks must be in this list.
        // The fan speed shows only while the fans work, in steps of 5 %, so the pill does not change at each reading.
        // With "always", the fan icon stays in the pill (on a Mac that has fans), and the speed comes next to it while they work.
        let f = engine.fanNow, always = prefs.bool(forKey: "pillFanAlways") && f != nil
        // Fans at rest count as 0 %, so with "always" the pill reads a steady 0 % until they work.
        let fanPart: Int? = !prefs.bool(forKey: "pillFan") ? nil : f?.working == true ? f?.busy.map { max(5, $0 / 5 * 5) } : always ? 0 : nil
        let want: [AnyHashable] = [s.on, s.level, timed, chip, darkBar, prefs.integer(forKey: "pill"), prefs.bool(forKey: "pillName"), pillIcon(), pillFill(), pillText(), pillOpacity(), fanPart, always]
        if want == drawn { return }
        drawn = want
        let style = prefs.integer(forKey: "pill"), name = modeName(s.level)
        let text = (prefs.bool(forKey: "pillName") ? name + " · " : "") + "\(chip)°"
        let size: CGFloat = 11.5, font = NSFont.systemFont(ofSize: size, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        drawnDark = darkBar
        let pill = Pill(s.level), outline = drawnDark ? pill.text : pill.text.blended(withFraction: 0.45, of: .black) ?? .black
        // Plain and Icon are template images, so macOS colours them like its own icons.
        let fg = style == 0 ? pill.text : style == 1 && drawnDark ? pill.text : .black
        let title = NSMutableAttributedString(string: text, attributes: [.font: rounded, .foregroundColor: fg])
        if fanPart != nil || always {
            let a = NSTextAttachment()
            if let fan = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: "fans")?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold).applying(.init(paletteColors: [fg]))) {
                a.image = fan; a.bounds = NSRect(x: 0, y: -1, width: fan.size.width, height: fan.size.height)
            }
            title.append(NSAttributedString(string: " · ", attributes: [.font: rounded, .foregroundColor: fg]))
            title.append(NSAttributedString(attachment: a))
            if let fanPart { title.append(NSAttributedString(string: " \(fanPart)%", attributes: [.font: rounded, .foregroundColor: fg])) }
        }
        let mark = icon(pillIcon(), s.level, fg, unlit: style == 0 ? pill.unlit : nil, size: style == 3 ? 16 : 14)
        let ts = title.size(), h: CGFloat = 22, inner = ceil(mark.size.width) + (style == 3 ? 8 : ceil(ts.width) + 18)
        let w = inner + (timed ? 11 : 0)   // room for the clock mark
        let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
            if style == 0 { pill.draw(r) }
            if timed { clockMark(NSPoint(x: w - (style == 3 ? 7 : 11), y: h / 2), fg) }
            if style == 3 { mark.draw(in: NSRect(origin: NSPoint(x: 4, y: 3), size: mark.size)); return true }
            if style == 1 { let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.9, dy: 0.9), xRadius: 8, yRadius: 8); p.lineWidth = 1.8; outline.setStroke(); p.stroke() }
            mark.draw(in: NSRect(origin: NSPoint(x: 7, y: 4), size: mark.size))
            title.draw(at: NSPoint(x: 11 + mark.size.width, y: (h - ts.height) / 2)); return true
        }
        image.isTemplate = style >= 2
        copy.image = image; copy.dark = drawnDark   // the example in Settings is this same picture
        if !s.on { b.image = nil; item.length = NSStatusItem.variableLength; b.title = "Throttle off"; return }
        b.title = ""; b.image = image; b.imagePosition = .imageOnly; item.length = w
        b.setAccessibilityLabel("Mac Throttle \(name), chip \(chip) degrees\(fanPart.map { ", fans at \($0) percent" } ?? "")\(timed ? ", timer on" : "")")
    }

    // ---- Glass pop-up: left click. Right click has the menu, with Settings at the bottom. ----
    let dial = Dial()
    lazy var panel: GlassPanel = {
        let p = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = NSHostingView(rootView: DialView(dial: dial, app: self))
        return p
    }()
    var outside: Any?
    var sessionOpened = 0.0   // when macOS itself opened the pop-up
    var closedOutside = 0.0   // when a click outside the pop-up closed it
    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseDown {   // the menu opens after the click ends: inside the click, the next right click is lost
            closePanel(); menuWanted = true
            RunLoop.main.perform(inModes: [.default]) { [weak self] in if let self, self.menuWanted { self.showMenu() } }
            return
        }
        // The same click just closed the pop-up (the icon on a second screen): do not open it again.
        if ProcessInfo.processInfo.systemUptime - closedOutside < 0.3 { closedOutside = 0; return }
        if ProcessInfo.processInfo.systemUptime - sessionOpened < 0.3 { return }
        if panel.isVisible { closePanel(); closedOutside = ProcessInfo.processInfo.systemUptime } else { openPanel() }
    }
    var menuWanted = false   // a right click that did not show its menu yet
    func showMenu() { menuWanted = false; item.menu = menu; item.button?.performClick(nil); item.menu = nil }   // returns when the menu closes
    // Opening Mac Throttle again, from Applications or Spotlight, shows the pop-up.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openPanel() }
        return false
    }
    func openPanel() {
        if outside != nil { closePanel() }   // not when it is closed: that would end the new session
        engine.watch(true); updateDial()
        guard placePanel() else { engine.watch(false); return }
        panel.alphaValue = 0; panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; panel.animator().alphaValue = 1 }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.clickedOutside(NSEvent.mouseLocation) }
        // macOS 26: light the icon after the click, because the end of a click turns the light off. macOS 27 does it with the session below.
        if !hasSessions { RunLoop.main.perform(inModes: [.default]) { [weak self] in if let self, self.outside != nil { self.item.button?.highlight(true) } } }
    }
    // A click on the icon while the pop-up is open can reach only this monitor: on macOS 27 neither clicked() nor the end of the
    // session comes. So close here. closedOutside makes a late clicked() or a new session from the same click do nothing.
    func clickedOutside(_ p: NSPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        if let b = item.button, let w = b.window, w.convertToScreen(b.convert(b.bounds, to: nil)).insetBy(dx: -1, dy: -1).contains(p), now - sessionOpened < 0.3 { return }   // the click that opened it
        closePanel(); closedOutside = now
    }
    // Under the menu bar item, as high as its content. Called again when a timer row comes or goes.
    @discardableResult func placePanel() -> Bool {
        guard let b = item.button, let bw = b.window, let v = panel.contentView else { return false }
        panel.appearance = look; v.layoutSubtreeIfNeeded()
        let size = v.fittingSize, bar = bw.convertToScreen(b.convert(b.bounds, to: nil))
        let area = (bw.screen ?? NSScreen.main)?.visibleFrame ?? bar
        let x = max(area.minX, min(area.maxX - size.width, bar.midX - size.width / 2))
        panel.setFrame(NSRect(x: x, y: bar.minY - size.height, width: size.width, height: size.height), display: true)
        return true
    }
    func closePanel() {
        if let o = outside { NSEvent.removeMonitor(o); outside = nil; engine.watch(false) }
        if panel.isVisible { panel.orderOut(nil) }
#if canImport(AppKit, _version: 2700)   // the macOS 27 SDK
        if #available(macOS 27, *) { item.expandedInterfaceSession?.cancel() }
#endif
        if !hasSessions { item.button?.highlight(false) }
    }
#if canImport(AppKit, _version: 2700)   // the macOS 27 SDK
    // macOS 27 keeps the icon lit while a session runs. A click can arrive here, in clicked(), or in both: the second one does nothing.
    @available(macOS 27, *) func statusItem(_ s: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        let now = ProcessInfo.processInfo.systemUptime
        if item.menu != nil { return }   // the open menu has its own session: to cancel it would close the menu
        // Right click: the menu, not the pop-up. currentEvent is not the click here.
        if NSEvent.pressedMouseButtons & 2 != 0 { menuWanted = true; session.cancel(); return }
        if now - closedOutside < 0.3 { session.cancel(); return }
        if outside == nil { openPanel(); sessionOpened = now }
    }
    @available(macOS 27, *) func statusItemDidEndExpandedInterfaceSession(_ s: NSStatusItem, animated: Bool) {
        if outside != nil { closePanel(); closedOutside = ProcessInfo.processInfo.systemUptime }
        if menuWanted { DispatchQueue.main.async { if self.menuWanted { self.showMenu() } } }
    }
#endif

    // The pop-up and the menu cost nothing while they are closed: they are filled when they open.
    func rebuild() {
        rebuildBar()
        if outside == nil, windows["Mac Throttle Settings"]?.isVisible == true { updateDial() }   // for the main panel preview
        if outside != nil { updateDial(); DispatchQueue.main.async { if self.outside != nil { self.placePanel() } } }   // open now. Asking the panel itself would create it.
        for w in windows.values where w.appearance != look { w.appearance = look }
        if menuOpen { rebuildMenu() }
    }
    func updateDial() {
        func put<T: Equatable>(_ k: ReferenceWritableKeyPath<Dial, T>, _ v: T) { if dial[keyPath: k] != v { dial[keyPath: k] = v } }
        let v = readValues(), s = readState(v), now = Date(), t = readTimer(v) ?? ModeTimer(), more = engine.fanBonus
        put(\.chip, Int(chip))
        if pending == 0 { put(\.level, s.level); put(\.on, s.on) }   // a command is running: the screen already shows the answer
        put(\.now, Limits(chip: s.chipMax, threads: s.threads + more, sims: s.sims, builds: s.builds + more))
        let heavy = myProcesses(["launchd_sim", "xcodebuild"]), running = heavy.filter { $0.name == "xcodebuild" }.count   // counted as in the status file
        put(\.builds, running); put(\.sims, heavy.count - running)
        put(\.schedule, week.summary(at: now))
        if pending == 0 { put(\.timed, s.on && t.until > 0); put(\.picked, t.until > 0 ? t.until - t.from : 0) }
        let f = engine.fanNow
        put(\.fanRPM, f?.rpm.map { Int(($0 / 10).rounded()) * 10 } ?? []); put(\.fanBusy, f?.busy ?? 0); put(\.fanLeft, f?.headroom.map { Int(($0 * 100).rounded()) } ?? 0)
        put(\.done, t.done(now)); put(\.left, t.left(now)); put(\.after, modeName(goBack(s.level, t.until > 0 ? t.then : nil)))
    }
    func rebuildMenu() {
        let s = readState(), more = engine.fanBonus
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ key: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.target = self; menu.addItem(i); return i
        }
        add("Heat limit", #selector(toggle)).state = s.on ? .on : .off
        _ = add("Settings…", #selector(openSettings), ",")
        menu.addItem(.separator())
        for m in modes.reversed() {
            let mi = add("\(m.name)  (\(m.value))", #selector(pick(_:)))
            mi.representedObject = m.value; mi.toolTip = tip(m, dial.limits[m.value]); mi.state = (s.on && s.level == m.value) ? .on : .off
        }
        menu.addItem(.separator())
        _ = add("Now: chip \(chip)°C, thermal \(thermal)", nil)
        if let f = engine.fanNow { _ = add(f.words, nil) }
        _ = add("Allowed: \(Limits(threads: s.threads + more, sims: s.sims, builds: s.builds + more).words().joined(separator: ", "))", nil)
        if prefs.bool(forKey: "followDial") { _ = add("Claude: \(engine.following)", nil) }
        menu.addItem(.separator())
        let icons = NSMenu()
        for (i, name) in iconStyles.enumerated() {
            let ii = NSMenuItem(title: name, action: #selector(setIcon(_:)), keyEquivalent: ""); ii.target = self
            let img = icon(i, 55, .black); img.isTemplate = true
            ii.image = img; ii.representedObject = i; ii.state = pillIcon() == i ? .on : .off; icons.addItem(ii)
        }
        add("Menu bar icon: \(iconStyles[pillIcon()])", nil).submenu = icons
        _ = add("Resume all", #selector(resumeBuilds))
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    // ---- Actions ----
    // ---- Buttons answer at once: the screen changes first, the `throttle` script runs behind it on its own queue. ----
    let commands = DispatchQueue(label: "macthrottle.commands", qos: .userInteractive)
    var pending = 0   // commands still running. Main thread only. While it is above 0 the screen shows what you asked for, not the file.
    // The pop-up grows or shrinks when the timer row comes or goes: fit it to the new content on the next turn, once SwiftUI has laid it out.
    func refit() { if outside != nil { DispatchQueue.main.async { if self.outside != nil { self.placePanel() } } } }
    func behind(_ work: @escaping () -> Void, then done: @escaping () -> Void = {}) {
        pending += 1
        commands.async { work(); DispatchQueue.main.async { self.pending -= 1; done(); if self.pending == 0 { self.setAlarm(); self.rebuild() } } }
    }
    @objc func toggle() {
        let want = !dial.on
        dial.on = want; rebuildBar(); refit()
        behind({ _ = run("throttle", [want ? "on" : "off"]) }, then: { self.tick() })
    }
    @objc func resumeBuilds() { engine.resumeAll("Resume all in the menu"); engine.lock.lock(); engine.release("Resume all in the menu"); engine.freeUntil = Date().addingTimeInterval(300); engine.lock.unlock() }
    @objc func setIcon(_ m: NSMenuItem) { prefs.set(m.representedObject as? Int ?? 1, forKey: "pillIcon") }
    @objc func pick(_ m: NSMenuItem) { chooseNow(m.representedObject as? Int ?? 50) }
    // A button press: same as choose, without waiting for the script.
    func chooseNow(_ v: Int) {
        let secs = duration(v)
        dial.level = v; dial.on = true; dial.timed = secs > 0; dial.picked = secs; dial.done = 0; dial.after = modeName(goBack(v)); rebuildBar(); refit()
        behind { _ = run("throttle", ["set", String(v)]); self.writeTimer(secs) }
    }
    func stayNow(_ secs: Int) {
        dial.timed = secs > 0 && dial.on; dial.picked = secs; dial.done = 0; refit()
        behind { self.writeTimer(secs) }
    }
    func writeTimer(_ seconds: Int) { _ = run("throttle", seconds > 0 ? ["timer", String(seconds), String(goBack(readState().level))] : ["timer", "off"]) }
    // hold: the schedule holds the mode, so it ends the mode too. Only Forge keeps its own time.
    func choose(_ v: Int, hold: Bool = false) {
        _ = run("throttle", ["set", String(v)])
        stay(hold && v != 100 ? 0 : duration(v))
    }
    // How long the mode in use stays on, from now. 0 means it stays on.
    func stay(_ seconds: Int) {
        writeTimer(seconds)
        setAlarm(); rebuild()
    }
    func checkTimer() {
        let s = readState()
        guard s.on else { return }
        guard let t = readTimer() else { stay(duration(s.level)); return }   // set from the command line: the mode's own time starts now
        guard t.over(Date()) else { return }
        let next = goBack(s.level, t.then)
        choose(next)
        if !(prefs.string(forKey: "planKey") ?? "").isEmpty { prefs.set(next, forKey: "planLevel") }
        let text = "\(modeName(s.level)) time is over (\(durationName(t.until - t.from))). Back to \(modeName(next))."
        engine.switched(s.level, next); log(text)
        if prefs.bool(forKey: "forgeNotify") { notify(text) }
    }
    // Runs once. The mode you are in stays on; a running Forge clock of an older build goes on.
    func migrateTimer() {
        guard !prefs.bool(forKey: "timerReady") else { return }
        prefs.set(true, forKey: "timerReady")
        if let h = prefs.object(forKey: "forgeHours") as? Int, durations.contains(h * 3600) { prefs.set(h * 3600, forKey: "duration100") }
        let s = readState(), since = (try? String(contentsOfFile: maxSinceFile, encoding: .utf8)).flatMap(Double.init)
        try? FileManager.default.removeItem(atPath: maxSinceFile)
        guard s.on, readTimer() == nil else { return }
        if s.level == 100, let since, duration(100) > 0 { stay(max(1, Int(since) + duration(100) - Int(Date().timeIntervalSince1970))) }
        else if s.level != 100 { stay(0) }
    }
    func notify(_ text: String) {
        let n = Process(); n.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        n.arguments = ["-e", "display notification \"\(text)\" with title \"Mac Throttle\""]; try? n.run()
    }
    // Saves changed limits through the script, then reads back what it accepted.
    func saveLimits(_ new: [Int: Limits]) {
        let changed = new.filter { $0.value != dial.limits[$0.key] }
        dial.limits = new   // shown at once; the script may adjust it, and we read back what it accepted
        commands.async {
            for (n, l) in changed { _ = run("throttle", ["limits", "set"] + [n, l.chip, l.threads, l.sims, l.builds].map(String.init)) }
            let back = readLimits()
            DispatchQueue.main.async { self.dial.limits = back; self.rebuild() }
        }
    }
    func resetLimits() {
        for m in modes { prefs.removeObject(forKey: "duration\(m.value)"); prefs.removeObject(forKey: "goBack\(m.value)") }
        commands.async {
            _ = run("throttle", ["limits", "reset"]); let back = readLimits()
            DispatchQueue.main.async { self.dial.limits = back; self.rebuild() }
        }
    }

    // ---- Schedule ----
    var week: Week {
        get { prefs.data(forKey: "week").flatMap { try? JSONDecoder().decode(Week.self, from: $0) } ?? Week() }
        set { prefs.set(try? JSONEncoder().encode(newValue), forKey: "week"); tick() }
    }
    // Acts only when a block starts or ends, so a level you pick by hand stays until the next change.
    func checkPlan() {
        let s = readState(), w = week, old = prefs.string(forKey: "planKey") ?? ""
        guard !w.paused, s.on else { if !old.isEmpty { prefs.set("", forKey: "planKey") }; return }
        let block = w.block(at: Date()), key = block.map { $0.key(Date()) } ?? ""
        guard key != old else { return }
        var next = s.level
        if let b = block {
            if old.isEmpty { prefs.set(s.level, forKey: "planBefore") }
            prefs.set(b.level, forKey: "planLevel"); next = b.level
        } else if s.level == prefs.integer(forKey: "planLevel") {
            // The block is over: back to the level from before it. Never back into Forge unattended.
            let before = prefs.integer(forKey: "planBefore"); if before > 0 { next = before == 100 ? 75 : before }
        }
        prefs.set(key, forKey: "planKey")
        if block != nil, next == s.level, next != 100 { stay(0) }   // the block holds the mode now
        if next != s.level { choose(next, hold: block != nil); notify("Schedule: switched to \(modeName(next)).") }
    }

    // ---- Windows ----
    var windows: [String: NSWindow] = [:]
    var look: NSAppearance? { [nil, NSAppearance(named: .darkAqua), NSAppearance(named: .aqua)][max(0, min(2, prefs.integer(forKey: "appearance")))] }
    // The window of this name, built the first time and kept. Not shown.
    @discardableResult func window<V: View>(_ title: String, _ view: V) -> NSWindow {
        if let w = windows[title] { return w }
        let host = NSHostingController(rootView: view); host.sizingOptions = .preferredContentSize   // the window follows the height of the open tab
        let w = NSWindow(contentViewController: host)
        w.title = title; w.styleMask = [.titled, .closable, .miniaturizable]; w.isReleasedWhenClosed = false; w.center(); windows[title] = w
        return w
    }
    func show<V: View>(_ title: String, _ view: V) {
        closePanel()
        let w = window(title, view)
        w.appearance = look; NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
    @objc func openSettings() { updateDial(); show("Mac Throttle Settings", SettingsView(app: self)) }
    func openLimits() {
        show("Level Limits", LimitsView(dial: dial, app: self))
        commands.async { let l = readLimits(); DispatchQueue.main.async { if self.pending == 0, l != self.dial.limits { self.dial.limits = l } } }   // what the script says now, a moment later
    }
    func openSchedule() { show("Schedule", ScheduleView(app: self)) }
}

// ---- Schedule rules: blocks on a week, each with a level, a start and an end ----
func clock(_ minute: Int) -> String {
    let d = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: minute / 60 % 24, minute: minute % 60)) ?? Date()
    return d.formatted(date: .omitted, time: .shortened)
}
struct Block: Codable, Identifiable, Equatable {
    var id = UUID()
    var day: Int                 // Calendar weekday, 1 = Sunday
    var start: Int, end: Int     // minutes after midnight, end up to 1440
    var level: Int
    func key(_ d: Date, _ cal: Calendar = .current) -> String { "\(cal.startOfDay(for: d).timeIntervalSince1970) \(id) \(level)" }
}
struct Week: Codable, Equatable {
    var paused = false
    var blocks: [Block] = []
    // Adds a block on each day. An end before the start runs into the next day. Anything underneath is cut away.
    mutating func add(days: Set<Int>, start: Int, end: Int, level: Int) {
        for d in days.sorted() {
            if end > start { put(d, start, end, level) }
            else { put(d, start, 1440, level); if end > 0 { put(d % 7 + 1, 0, end, level) } }
        }
    }
    private mutating func put(_ day: Int, _ a: Int, _ b: Int, _ level: Int) {
        blocks = blocks.flatMap { o -> [Block] in
            guard o.day == day, o.start < b, o.end > a else { return [o] }
            var left = o, right = o; left.end = a; right.start = b; right.id = UUID()
            return [left, right].filter { $0.end > $0.start }
        }
        blocks.append(Block(day: day, start: a, end: b, level: level))
    }
    func block(at d: Date, _ cal: Calendar = .current) -> Block? {
        let c = cal.dateComponents([.weekday, .hour, .minute], from: d), m = c.hour! * 60 + c.minute!
        return blocks.first { $0.day == c.weekday! && $0.start <= m && m < $0.end }
    }
    // The next start or end of a block.
    func nextChange(after d: Date, _ cal: Calendar = .current) -> Date? {
        blocks.flatMap { b in [b.start, b.end].map { m in DateComponents(hour: m / 60 % 24, minute: m % 60, weekday: m == 1440 ? b.day % 7 + 1 : b.day) } }
            .compactMap { cal.nextDate(after: d, matching: $0, matchingPolicy: .nextTime) }.min()
    }
    func summary(at d: Date, _ cal: Calendar = .current) -> String {
        if blocks.isEmpty { return "Not set" }
        if paused { return "Paused" }
        if let b = block(at: d, cal) { return "\(modeName(b.level)) until \(clock(b.end))" }
        let c = cal.dateComponents([.weekday, .hour, .minute], from: d), m = c.hour! * 60 + c.minute!
        for ahead in 0...7 {
            let day = (c.weekday! - 1 + ahead) % 7 + 1
            if let b = blocks.filter({ $0.day == day && (ahead > 0 || $0.start > m) }).min(by: { $0.start < $1.start }) {
                return "\(modeName(b.level)) \(ahead == 0 ? "at" : cal.shortWeekdaySymbols[day - 1]) \(clock(b.start))"
            }
        }
        return "On"
    }
}

// ---- Shared view parts ----
func gradient(_ theme: Int, _ level: Int) -> LinearGradient {
    LinearGradient(colors: themeTile(theme, level).map { Color(nsColor: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
}
struct Tile: View {
    let level: Int, size: CGFloat
    var grey = false, picked = false     // grey: no theme colour, for the Spotlight and Graphite looks
    @AppStorage("theme") private var theme = 0
    @AppStorage("pillIcon") private var style = 1
    @AppStorage("tileInk") private var tileInk = 0   // 0 Auto (whichever reads better), 1 White, 2 Black
    @Environment(\.colorScheme) private var scheme
    private var tall: CGFloat { style == 4 ? 0.38 : 0.54 }   // the lever is twice as wide as high
    var body: some View {
        if grey {
            // The picked grey tile is solid, so it still stands out without colour.
            let mark: NSColor = (scheme == .dark) == picked ? .black : .white
            Image(nsImage: icon(style, level, mark, size: size * tall))
                .frame(width: size, height: size).background(.primary.opacity(picked ? 0.9 : 0.14), in: .rect(cornerRadius: size * 0.3))
        } else {
            Image(nsImage: icon(style, level, tileInk == 1 ? .white : tileInk == 2 ? NSColor(white: 0.08, alpha: 1) : ink(onAll: themeTile(theme, level)), size: size * tall))
                .frame(width: size, height: size).background(gradient(theme, level), in: .rect(cornerRadius: size * 0.3))
        }
    }
}

// The example at the top of Settings: a small menu bar with your own pill at real size. It shows the pill also while the limit is off.
final class BarCopy: ObservableObject {
    @Published var image: NSImage?
    @Published var dark = true
}
func wallpaper(_ dark: Bool) -> LinearGradient {
    LinearGradient(colors: (dark ? [0x1c2440, 0x39244f] : [0xdfe8f5, 0xf1e3ea]).map { Color(nsColor: hex($0)) }, startPoint: .leading, endPoint: .trailing)
}
struct BarStrip: View {
    @ObservedObject var copy: BarCopy
    var body: some View {
        HStack(spacing: 13) {
            Spacer()
            if let i = copy.image { Image(nsImage: i).renderingMode(i.isTemplate ? .template : .original) }
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            TimelineView(.everyMinute) { t in
                Text(t.date.formatted(.dateTime.weekday().day().month()) + "  " + t.date.formatted(date: .omitted, time: .shortened)).monospacedDigit()
            }
        }
        .font(.system(size: 13, weight: .medium)).foregroundStyle(copy.dark ? .white : .black)
        .padding(.horizontal, 13).frame(height: 34)
        .background(wallpaper(copy.dark))
        .accessibilityElement(children: .ignore).accessibilityLabel("Example of the menu bar pill")
    }
}

// What @State does. Since the macOS 27 SDK that one is a macro, whose plug-in comes only with full Xcode. This builds with the command line tools too.
@propertyWrapper struct Kept<Value>: DynamicProperty {
    private var state: State<Value>
    init(wrappedValue: Value) { state = State(initialValue: wrappedValue) }
    var wrappedValue: Value { get { state.wrappedValue } nonmutating set { state.wrappedValue = newValue } }
    var projectedValue: Binding<Value> { state.projectedValue }
}

// The example on the Main panel tab: the real panel at 62% of its size. Clicks and keys do nothing here.
struct PanelPreview: View {
    @ObservedObject var copy: BarCopy
    let app: App
    @Kept private var size = CGSize(width: 356, height: 352)
    let scale: CGFloat = 0.62
    var body: some View {
        DialView(dial: app.dial, app: app, live: false).fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .scaleEffect(scale, anchor: .topLeading).frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
            .allowsHitTesting(false)
            .padding(.vertical, 7).frame(maxWidth: .infinity)
            .background(wallpaper(copy.dark), in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .ignore).accessibilityLabel("Example of the main panel")
    }
}

struct SettingsView: View {
    let app: App
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("detail") private var detail = 0
    @AppStorage("panelLook") private var panelLook = 0
    @AppStorage("pill") private var pill = 0
    @AppStorage("pillIcon") private var pillIcon = 1
    @AppStorage("pillFill") private var pillFill = 0
    @AppStorage("pillText") private var pillText = 0
    @AppStorage("pillOpacity") private var pillOpacity = 100
    @AppStorage("theme") private var theme = 0
    @AppStorage("pillName") private var pillName = false
    @AppStorage("pillFan") private var pillFan = true
    @AppStorage("pillFanAlways") private var pillFanAlways = false
    @AppStorage("tileInk") private var tileInk = 0
    @AppStorage("forgeNotify") private var forgeNotify = true
    @AppStorage("safetyActions") private var safetyActions = false
    @AppStorage("followDial") var followDial = false
    @Kept private var login = false
    @Kept private var tab = 0
    static let loginFile = home + "/Library/LaunchAgents/local.macthrottlemenu.plist"
    func choice(_ title: String, _ names: [String], _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }.pickerStyle(.segmented)
    }
    var body: some View {
        VStack(spacing: 0) {
        BarStrip(copy: app.copy).zIndex(1)
        // One tab for what you see in the menu bar, one for what opens after a click on it, one for the rest.
        Picker("Settings for", selection: $tab) { Text("Menu bar icon").tag(0); Text("Main panel").tag(1); Text("General").tag(2) }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8).zIndex(1)
        if tab == 1 { PanelPreview(copy: app.copy, app: app).padding(.horizontal, 20).padding(.bottom, 12) }
        Form {
            if tab == 0 {
                // The icon style shows in the main panel too, so its row says so.
                Section("Menu bar icon") {
                    choice("Menu bar pill", pillNames, $pill)
                    Picker(selection: $pillIcon) { ForEach(iconStyles.indices, id: \.self) { Text(iconStyles[$0]).tag($0) } } label: { Text("Icon"); Text("Also in the main panel") }.pickerStyle(.segmented)
                    // Outline has no background. Plain and Icon get their colour from macOS.
                    Picker("Pill colour", selection: $pillFill) { ForEach(pillFills.indices, id: \.self) { Text(pillFills[$0]).tag($0) } }.disabled(pill > 0)
                    Picker("Text and icon colour", selection: $pillText) { ForEach(pillTexts.indices, id: \.self) { Text(pillTexts[$0]).tag($0) } }.disabled(pill > 1)
                    Picker("Pill opacity", selection: $pillOpacity) { ForEach(pillOpacities, id: \.self) { Text("\($0)%").tag($0) } }.pickerStyle(.segmented).disabled(pill > 0)
                    Toggle("Show mode name in the menu bar", isOn: $pillName).disabled(pill == 3)
                    Toggle("Show fan speed in the menu bar while the fans work", isOn: $pillFan).disabled(pill == 3)
                    Toggle("Always show the fan icon in the menu bar", isOn: $pillFanAlways).disabled(pill == 3)
                }
            } else if tab == 1 {
                Section("Main panel, opens when you click the icon") {
                    choice("Panel look", lookNames, $panelLook)
                    choice("Panel detail", detailNames, $detail)
                    choice("Panel colours", themes.map(\.name), $theme)
                    choice("Tile icon", ["Auto", "White", "Black"], $tileInk)
                    Picker(selection: $appearance) { ForEach(0..<3, id: \.self) { Text(["Default", "Dark", "Light"][$0]).tag($0) } } label: { Text("Appearance"); Text("Also for the settings windows") }.pickerStyle(.segmented)
                }
            } else {
                Section {
                    Toggle("Claude follows the dial", isOn: $followDial)
                } footer: {
                    Text("Too warm or too many jobs for the mode: Claude's builds and tests slow down, then pause one by one, newest first. The last one never pauses. They go on by themselves when there is room. Your own builds and simulators are never touched. Pausing also needs the watchdog: ./install-login-item.sh --watchdog")
                }
                Section {
                    Toggle("Safety actions", isOn: $safetyActions).onChange(of: safetyActions) { _, on in if !on { app.engine.resumeAll("safety actions switched off") } }
                } footer: {
                    Text("Over the limit for a minute: extra simulators shut down. 5°C over: all simulators shut down and builds get low priority. Danger: builds pause for up to 90 seconds, then go on. Pausing also needs the watchdog: ./install-login-item.sh --watchdog")
                }
                Section {
                    Toggle("Start at login", isOn: Binding(get: { login }, set: { on in
                        login = on   // at once; the script runs behind it, then we look at what it really did
                        DispatchQueue.global(qos: .userInitiated).async {
                            _ = run("install-login-item.sh", on ? [] : ["--off"])
                            let real = FileManager.default.fileExists(atPath: Self.loginFile)
                            DispatchQueue.main.async { login = real }
                        }
                    }))
                    Toggle("Notify when a mode's time is over", isOn: $forgeNotify)
                } footer: { Text("Level limits sets how long each mode stays on, and the mode after it.") }
                Section {
                    LabeledContent("Level limits") { Button("Edit…") { app.openLimits() } }
                    LabeledContent("Schedule") { Button("Edit…") { app.openSchedule() } }
                }
            }
        }
        .formStyle(.grouped).id(tab).padding(.top, -10)   // a fresh form for each tab, so the window gets the right height
        // Never taller than the screen: title bar, strip and tabs are 118. The settings scroll under the strip then.
        .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 900) - 122)
        }
        .frame(width: 500).fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity, alignment: .top)   // the strip stays at the top if the window is a little taller
        .onAppear { login = FileManager.default.fileExists(atPath: Self.loginFile) }
    }
}

struct LimitsView: View {
    @ObservedObject var dial: Dial
    let app: App
    @AppStorage("theme") private var theme = 0
    @Kept private var draft: [Int: Limits] = [:]
    @Kept private var asking = false
    @Kept private var saved = 0   // counts changes, so the time menus show the new choice
    func bind(_ n: Int) -> Binding<Limits> { Binding(get: { draft[n] ?? Limits(chip: 40) }, set: { draft[n] = $0 }) }
    @ViewBuilder func count(_ what: String, _ mode: String, _ v: Binding<Int>) -> some View {
        if v.wrappedValue >= noLimit { Text("No limit").foregroundStyle(.secondary).accessibilityLabel("\(mode), \(what), no fixed limit") }
        else { Stepper(value: v, in: 1...16) { Text("\(v.wrappedValue)").monospacedDigit().frame(width: 20, alignment: .trailing) }
            .accessibilityLabel("\(mode), \(what)").accessibilityValue("\(v.wrappedValue)") }
    }
    func stays(_ m: Mode) -> some View {
        Picker("\(m.name), stay in this mode for", selection: Binding(get: { _ = saved; return duration(m.value) }, set: { prefs.set($0, forKey: "duration\(m.value)"); saved += 1 })) {
            ForEach(durations, id: \.self) { Text(durationName($0)).tag($0) }
        }.labelsHidden().frame(width: 100)
    }
    func then(_ m: Mode) -> some View {
        Picker("\(m.name), then go back to", selection: Binding(get: { _ = saved; return goBack(m.value) }, set: { prefs.set($0, forKey: "goBack\(m.value)"); saved += 1 })) {
            ForEach(modes.filter { $0.value != m.value && $0.value != 100 }, id: \.value) { Text($0.name).tag($0.value) }
        }.labelsHidden().frame(width: 100)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Drag to change the chip limit of each level. The safe maximum is 90°C.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Level"); Text("Chip limit"); Text(""); Text("Threads"); Text("Simulators"); Text("Builds"); Text("Stay in this mode for"); Text("Then go back to:")
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(modes, id: \.value) { m in
                    let l = bind(m.value)
                    GridRow {
                        HStack(spacing: 9) { Tile(level: m.value, size: 30); Text(m.name).fontWeight(.semibold) }
                        Slider(value: Binding(get: { Double(l.wrappedValue.chip) }, set: { l.wrappedValue.chip = Int($0.rounded()) }), in: 40...90)
                            .tint(Color(nsColor: themeTile(theme, m.value)[0])).frame(width: 160)
                            .accessibilityLabel("\(m.name) chip limit").accessibilityValue("\(l.wrappedValue.chip) degrees")
                        Text("\(l.wrappedValue.chip)°C").monospacedDigit().frame(width: 44, alignment: .trailing)
                        count("threads", m.name, l.threads); count("simulators", m.name, l.sims); count("builds", m.name, l.builds)
                        stays(m); then(m)
                    }
                }
            }
            HStack {
                Text("Saved as you change them. A new time counts from the next time you pick the mode.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Reset to Defaults…") { asking = true }
            }
        }
        .padding(20).fixedSize()
        .onAppear { draft = dial.limits }
        .onChange(of: dial.limits) { _, new in draft = new }
        // Waits until the slider rests, so one drag is one save.
        .task(id: draft) {
            guard !draft.isEmpty, draft != dial.limits, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            app.saveLimits(draft)
        }
        .alert("Reset all level limits?", isPresented: $asking) {
            Button("Reset", role: .destructive) { app.resetLimits(); draft = dial.limits; saved += 1 }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your own numbers and times for all five levels are removed.") }
    }
}

struct ScheduleView: View {
    let app: App
    @AppStorage("theme") private var theme = 0
    @Kept private var week = Week()
    @Kept private var selected: UUID? = nil
    @Kept private var days: Set<Int> = [2, 3, 4, 5, 6]
    @Kept private var start = 9 * 60
    @Kept private var end = 17 * 60
    @Kept private var level = 55
    let order = [2, 3, 4, 5, 6, 7, 1]   // Monday to Sunday
    func time(_ m: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: m.wrappedValue / 60 % 24, minute: m.wrappedValue % 60)) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }
    func select(_ b: Block) { selected = b.id; days = [b.day]; start = b.start; end = b.end % 1440; level = b.level }
    func save() {
        if let s = selected { week.blocks.removeAll { $0.id == s } }
        week.add(days: days, start: start, end: end, level: level); selected = nil
    }
    func row(_ day: Int) -> some View {
        HStack(spacing: 10) {
            Text(Calendar.current.shortWeekdaySymbols[day - 1]).font(.system(size: 12, weight: .semibold)).frame(width: 34, alignment: .leading)
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.08))
                    ForEach([6, 12, 18], id: \.self) { Rectangle().fill(.primary.opacity(0.1)).frame(width: 1).offset(x: w * CGFloat($0) / 24) }
                    // Empty space: start a new one-hour block there.
                    Color.clear.contentShape(.rect).onTapGesture { p in
                        let hour = max(0, min(23, Int(p.x / w * 24))); selected = nil; days = [day]; start = hour * 60; end = (hour + 1) % 24 * 60
                    }.accessibilityHidden(true)
                    ForEach(week.blocks.filter { $0.day == day }) { b in
                        let bw = max(4, w * CGFloat(b.end - b.start) / 1440 - 1)
                        Button { select(b) } label: {
                            Text(bw > 44 ? modeName(b.level) : "").font(.system(size: 11, weight: .bold, design: .rounded)).lineLimit(1)
                                .foregroundStyle(Color(nsColor: ink(onAll: themeTile(theme, b.level))))
                                .padding(.leading, bw > 44 ? 7 : 0).frame(width: bw, height: 26, alignment: .leading)
                                .background(gradient(theme, b.level), in: .rect(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.primary, lineWidth: selected == b.id ? 2 : 0))
                        }.buttonStyle(.plain).offset(x: w * CGFloat(b.start) / 1440)
                            .help("\(modeName(b.level)), \(clock(b.start)) to \(clock(b.end))")
                            .accessibilityLabel("\(Calendar.current.weekdaySymbols[day - 1]), \(modeName(b.level)), \(clock(b.start)) to \(clock(b.end))")
                    }
                }
            }.frame(height: 26)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("The level changes when a block starts. After a block it goes back to the level from before.").foregroundStyle(.secondary)
                Spacer()
                Toggle("Pause schedule", isOn: $week.paused).toggleStyle(.switch)
            }
            VStack(spacing: 6) {
                ForEach(order, id: \.self) { row($0) }
                HStack(spacing: 0) {
                    ForEach([0, 6, 12, 18], id: \.self) { Text(clock($0 * 60)).frame(maxWidth: .infinity, alignment: .leading) }
                }.font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 44)
            }.opacity(week.paused ? 0.45 : 1)
            GroupBox(selected == nil ? "New block" : "Edit block") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Picker("Level", selection: $level) { ForEach(modes, id: \.value) { Text($0.name).tag($0.value) } }.fixedSize()
                        DatePicker("Start", selection: time($start), displayedComponents: .hourAndMinute).fixedSize()
                        DatePicker("End", selection: time($end), displayedComponents: .hourAndMinute).fixedSize()
                        if end < start && end > 0 { Text("ends the next day").font(.caption).foregroundStyle(.secondary) }
                    }
                    HStack(spacing: 6) {
                        ForEach(order, id: \.self) { d in
                            let on = days.contains(d)
                            Button { if on { days.remove(d) } else { days.insert(d) } } label: {
                                Text(Calendar.current.shortWeekdaySymbols[d - 1]).font(.system(size: 11, weight: .bold)).frame(width: 40, height: 26)
                                    .foregroundStyle(on ? Color.white : Color.primary).background(on ? Color.accentColor : Color.primary.opacity(0.1), in: .capsule)
                            }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[d - 1]).accessibilityAddTraits(on ? .isSelected : [])
                        }
                        Spacer()
                        if let s = selected {
                            Button("Delete", role: .destructive) { week.blocks.removeAll { $0.id == s }; selected = nil }
                            Button("Cancel") { selected = nil }
                        }
                        Button(selected == nil ? "Add Block" : "Save") { save() }.buttonStyle(.borderedProminent).disabled(days.isEmpty || start == end)
                    }
                }.padding(8)
            }
            Text("Click a block to change or delete it. A new block replaces what is under it. The schedule runs only while the heat limit is on.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 680).fixedSize(horizontal: false, vertical: true)
        .onAppear { week = app.week }
        .onChange(of: week) { _, new in if new != app.week { app.week = new } }
    }
}

#if canImport(AppKit, _version: 2700)   // the macOS 27 SDK
@available(macOS 27, *) extension App: NSStatusItemExpandedInterfaceDelegate {}
#endif

// Menu bar sessions came with macOS 27. Built with an older SDK, or run on macOS 26, the app lights its icon itself.
var hasSessions: Bool {
#if canImport(AppKit, _version: 2700)   // the macOS 27 SDK
    if #available(macOS 27, *) { return true }
#endif
    return false
}

final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? App)?.closePanel() }   // Esc
}

final class Dial: ObservableObject {
    @Published var level = 50
    @Published var on = false
    @Published var chip: Int?
    @Published var now = Limits()                // limits of the level in use
    @Published var sims = 0         // simulators booted now
    @Published var builds = 0       // builds that run now
    @Published var limits: [Int: Limits] = [:]   // limits of all six levels
    @Published var schedule = ""
    @Published var timed = false    // a timer runs
    @Published var picked = 0       // how long it is in seconds
    @Published var done = 0.0
    @Published var left = ""
    @Published var after = ""
    @Published var fanRPM: [Int] = []   // empty: no fan data
    @Published var fanBusy = 0          // 0 to 100 %
    @Published var fanLeft = 0          // cooling left, 0 to 100 %
}

// The pop-up: one strip of levels on smoked glass. Detailed, Simple or Compact (Settings, Panel detail).
struct MoonStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(c.isPressed ? Color(red: 0.62, green: 0.40, blue: 0.95) : Color.primary.opacity(0.6)).animation(.easeOut(duration: 0.1), value: c.isPressed)
    }
}

struct DialView: View {
    @ObservedObject var dial: Dial
    let app: App
    var live = true   // false: only an example, the buttons do nothing
    @AppStorage("theme") private var theme = 0
    @AppStorage("detail") private var detail = 0
    @AppStorage("panelLook") private var panelLook = 0   // 0 Vivid, 1 Spotlight, 2 Graphite
    @Environment(\.colorScheme) private var scheme
    var name: String { dial.on ? modeName(dial.level) : "Off" }
    var over: Bool { dial.on && (dial.chip ?? 0) > dial.now.chip }
    var power: some View {
        Toggle("Heat limit", isOn: Binding(get: { dial.on }, set: { _ in if live { app.toggle() } })).toggleStyle(.switch).tint(.green).labelsHidden()
    }
    // Hide: a small moon. Purple while it is pressed. It turns the screen and keyboard light all the way down.
    var moon: some View {
        Button { if live { app.hide() } } label: { Image(systemName: "moon.fill").font(.system(size: 13)).frame(width: 28, height: 28).contentShape(.rect) }
            .buttonStyle(MoonStyle()).help("Hide: turns the screen and keyboard light all the way down. A key or the mouse brings them back.").accessibilityLabel("Hide")
    }
    var strip: some View {
        HStack(spacing: 0) {
            ForEach(modes, id: \.value) { m in
                let picked = dial.on && dial.level == m.value
                Button { if live { app.chooseNow(m.value) } } label: {
                    VStack(spacing: 5) {
                        Tile(level: m.value, size: 42, grey: panelLook == 2 || (panelLook == 1 && !picked), picked: picked).overlay(RoundedRectangle(cornerRadius: 15).stroke(.primary, lineWidth: picked ? 2 : 0).padding(-2))
                        Text(m.name).font(.system(size: 11, weight: picked ? .bold : .medium, design: .rounded))
                    }.contentShape(.rect)
                }.buttonStyle(.plain).help(tip(m, dial.limits[m.value])).accessibilityLabel(m.name).accessibilityAddTraits(picked ? .isSelected : [])
                if m.value != modes.last?.value { Spacer(minLength: 0) }
            }
        }
    }
    var solid: Color { scheme == .dark ? Color(white: 0.92) : Color(white: 0.1) }   // glass dims .primary, these stay readable
    // How long the mode in use stays on, only for this time. Settings, Level limits has the usual time of each mode.
    var stay: some View {
        VStack(spacing: 7) {
            Text("Stay in this mode for").font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(durations, id: \.self) { d in
                    let on = dial.on && dial.picked == d
                    Button { if live { app.stayNow(d) } } label: {
                        Text(durationName(d)).font(.system(size: 12, weight: on ? .bold : .medium, design: .rounded)).frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundStyle(on ? (scheme == .dark ? Color.black : .white) : .primary)
                            .background(on ? solid : Color.primary.opacity(0.1), in: .capsule).contentShape(.capsule)
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if dial.timed {
                HStack(spacing: 10) {
                    Capsule().fill(.primary.opacity(0.12)).frame(height: 4)
                        .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(solid.opacity(0.8)).frame(width: g.size.width * dial.done) } }
                    Text(dial.left).font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
                }.accessibilityElement(children: .combine)
                Text("Goes back to \(dial.after) after that.").font(.system(size: 11)).foregroundStyle(.primary.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.opacity(dial.on ? 1 : 0.4).disabled(!dial.on)
    }
    // In use out of allowed, one box each.
    var counts: some View {
        HStack(spacing: 6) {
            ForEach(dial.now.boxes(sims: dial.sims, builds: dial.builds), id: \.label) { b in
                VStack(spacing: 1) {
                    Text(b.value).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(b.label).font(.system(size: 11, weight: .medium)).foregroundStyle(.primary.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, minHeight: 40).background(.primary.opacity(0.1), in: .rect(cornerRadius: 11)).accessibilityElement(children: .combine)
            }
        }.opacity(dial.on ? 1 : 0.4)
    }
    func heatBar(_ height: CGFloat) -> some View {
        Capsule().fill(.primary.opacity(0.12)).frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(panelLook == 0 ? AnyShapeStyle(gradient(theme, dial.level)) : AnyShapeStyle(.primary.opacity(0.7)))
                        .frame(width: g.size.width * min(1, CGFloat(dial.chip ?? 0) / CGFloat(max(1, dial.now.chip))))
                }
            }
            .opacity(dial.on ? 1 : 0.4)
            .accessibilityElement().accessibilityLabel("Chip \(dial.chip.map(String.init) ?? "unknown") degrees, limit \(dial.now.chip)")
    }
    // Fan speed, read only. The bar fills as the fans speed up: empty = slowest, full = a fan at its maximum.
    var fanRow: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Fans \(dial.fanRPM.map { $0.formatted() }.joined(separator: " · ")) rpm"); Spacer()
                Text("\(dial.fanLeft)% cooling left").fontWeight(.medium)
            }.font(.system(size: 12, weight: .medium)).monospacedDigit()
            Capsule().fill(.primary.opacity(0.12)).frame(height: 6)
                .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.primary.opacity(0.55)).frame(width: g.size.width * CGFloat(dial.fanBusy) / 100) } }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Fans \(dial.fanRPM.map(String.init).joined(separator: " and ")) rpm, \(dial.fanLeft) percent cooling left")
    }
    var body: some View {
        VStack(spacing: 12) {
            if detail == 2 {
                HStack(spacing: 10) {
                    Text(name).font(.system(size: 15, weight: .bold, design: .rounded))
                    Spacer()
                    Text("\(dial.chip.map(String.init) ?? "?")° / \(dial.now.chip)°").font(.system(size: 13, weight: over ? .bold : .medium)).monospacedDigit()
                    moon; power
                }
                strip
                stay
                heatBar(6)
            } else {
                HStack { Text("Mac Throttle").font(.system(size: 16, weight: .bold, design: .rounded)); Spacer(); moon; power }
                strip
                stay
                HStack(spacing: 5) {
                    Text(name).fontWeight(.bold)
                    if dial.on { Text("up to \(dial.now.chip)°C").foregroundStyle(.primary.opacity(0.75)) }
                }.font(.system(size: 14, design: .rounded))
                if detail == 0 {
                    counts
                }
                VStack(spacing: 6) {
                    HStack {
                        Text("Chip now \(dial.chip.map(String.init) ?? "?")°C"); Spacer()
                        Text(over ? "over the limit, \(dial.now.chip)°C" : "limit \(dial.now.chip)°C").fontWeight(over ? .bold : .medium)
                    }.font(.system(size: 12, weight: .medium)).monospacedDigit()
                    heatBar(10)
                }
                if !dial.fanRPM.isEmpty { fanRow }
                if detail == 1 {
                    Button { if live { app.openSchedule() } } label: {
                        HStack { Text("Schedule"); Spacer(); Text(dial.schedule).foregroundStyle(.primary.opacity(0.75)); Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)) }
                            .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 12).frame(minHeight: 36).background(.primary.opacity(0.1), in: .rect(cornerRadius: 13)).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(16).frame(width: detail == 2 ? 320 : 340)
        // Smoked neutral glass. Colour is only on the tiles and the bar, and Panel look decides how much.
        .background(scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.125).opacity(0.55) : Color.white.opacity(0.62), in: .rect(cornerRadius: 26))
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(8)
    }
}

struct PanelSample: View {
    let dial: Dial, app: App
    var body: some View {
        let d = DialView(dial: dial, app: app)
        VStack(spacing: 12) { d.strip; d.stay; d.counts; d.heatBar(10); if !dial.fanRPM.isEmpty { d.fanRow } }.padding(16).frame(width: 340).background(Color(white: 0.16))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// An unknown word must not start a second full app: a wrong test name once did that.
let knownFlags: Set<String> = ["--test-look", "--test-plan", "--test-timer", "--test-safety", "--test-follow", "--test-fans", "--test-record", "--test-pace", "--test-dim", "--test-latency", "--test-minute",
                               "--sheet", "--tips", "--panel", "--pill", "--open", "--settings", "--limits", "--schedule"]
if let wrong = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") && !knownFlags.contains($0) }) { print("unknown option \(wrong)"); exit(2) }
// Debug: `MacThrottleMenu --test-look` checks the move from the old pill setting and quits. It uses its own settings, not yours. It stands before the defaults, because those count for every suite.
if CommandLine.arguments.contains("--test-look") {
    let suite = "local.macthrottlemenu.testlook", d = UserDefaults(suiteName: suite)!
    func moved(_ saved: [String: Int]) -> [Int?] {
        d.removePersistentDomain(forName: suite); for (k, v) in saved { d.set(v, forKey: k) }
        migrateLook(d); migrateLook(d)
        return [d.object(forKey: "pillFill") as? Int, d.object(forKey: "pillText") as? Int]
    }
    let old = ["Graphite", "Smoked", "Deep dusk", "Ember", "Plum", "Mono", "Midnight"]
    let want = ["Graphite + Follows level", "Smoked + Grey", "Deep dusk + Lilac", "Ember + Follows level", "Plum + Follows level", "Graphite + Grey", "Midnight + Soft white"]
    var checks: [(String, Bool)] = old.indices.map { i in
        let m = moved(["pillColour": i]); return ("\(old[i]) becomes \(want[i])", m[0] != nil && m[1] != nil && "\(pillFills[m[0]!]) + \(pillTexts[m[1]!])" == want[i])
    }
    checks.append(("no old choice: nothing saved", moved([:]) == [nil, nil]))
    checks.append(("a new choice is never replaced", moved(["pillColour": 6, "pillFill": 2, "pillText": 0]) == [2, 0]))
    var same = true, white = false
    for l in 1...100 { for f in pillFills.indices { for t in pillTexts.indices {
        let a = Pill(l, fill: f, text: t, opacity: 100), b = Pill(l, fill: f, text: t, opacity: 40)
        if a.fill != Pill(l, fill: f, text: 0, opacity: 100).fill || a.text != b.text || a.fill != b.fill { same = false }
        if t < 4, a.text != Pill(l, fill: 0, text: t, opacity: 100).text { same = false }
        if a.text == hex(0xffffff) { white = true }
    } } }
    checks.append(("all \(pillFills.count * pillTexts.count) mixes: one setting never changes another", same)); checks.append(("no pure white text", !white))
    d.removePersistentDomain(forName: suite)
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-dim` turns the screen and keyboard light down for 2 seconds, checks the levels, puts them back and quits.
if CommandLine.arguments.contains("--test-dim") {
    let d = Dimmer(), before = d.levels()
    var checks: [(String, Bool)] = [("can read a screen or a keyboard light", !before.screens.isEmpty || !before.keys.isEmpty)]
    guard d.dim() else { print("FAIL nothing to dim"); exit(1) }
    Thread.sleep(forTimeInterval: 2)
    let dark = d.levels()
    checks.append(("screen is at 0", dark.screens.allSatisfy { $0 < 0.01 }))
    checks.append(("keyboard is at 0", dark.keys.allSatisfy { $0 < 0.01 }))
    d.restore()
    Thread.sleep(forTimeInterval: 0.5)
    let after = d.levels()
    checks.append(("screen is back", zip(before.screens, after.screens).allSatisfy { abs($0 - $1) < 0.03 }))
    checks.append(("keyboard is back", zip(before.keys, after.keys).allSatisfy { abs($0 - $1) < 0.03 }))
    checks.append(("nothing left in the settings", !d.left))
    print("before \(before)  dark \(dark)  after \(after)")
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
migrateLook(prefs)   // before the defaults, which would hide a missing choice
prefs.register(defaults: defaultPrefs)
// Debug: `MacThrottleMenu --sheet out.png` draws every pill colour, text colour, opacity and icon in every mode. No menu bar item, nothing changes.
func drawSheet(_ path: String) {
    let f = pillFill(), t = pillText(), o = pillOpacity(), s = pillIcon()
    var rows: [(name: String, fill: Int, text: Int, opacity: Int, icon: Int)] = pillFills.indices.map { (pillFills[$0], $0, t, o, s) }
    rows += pillTexts.indices.map { (pillTexts[$0], f, $0, o, s) }
    rows += pillOpacities.map { ("\($0)%", f, t, $0, s) }
    rows += iconStyles.indices.map { (iconStyles[$0], f, t, o, $0) }
    let cw: CGFloat = 78, rh: CGFloat = 34, left: CGFloat = 100, top: CGFloat = 30
    let w = left + cw * CGFloat(modes.count) + 10, h = top + rh * CGFloat(rows.count) + 10, k: CGFloat = 3
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * k), pixelsHigh: Int(h * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    rep.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    hex(0x101014).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    func put(_ t: String, _ x: CGFloat, _ y: CGFloat, _ c: NSColor) { (t as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold), .foregroundColor: c]) }
    for (j, m) in modes.enumerated() { put(m.name, left + cw * CGFloat(j) + 6, h - 24, .lightGray) }
    for (i, row) in rows.enumerated() {
        let y = h - top - rh * CGFloat(i + 1) + 6
        put(row.name, 14, y + 4, .lightGray)
        for (j, m) in modes.enumerated() {
            let p = Pill(m.value, fill: row.fill, text: row.text, opacity: row.opacity), mark = icon(row.icon, m.value, p.text, unlit: p.unlit), x = left + cw * CGFloat(j)
            p.draw(NSRect(x: x, y: y, width: mark.size.width + 42, height: 22))
            mark.draw(in: NSRect(origin: NSPoint(x: x + 7, y: y + 4), size: mark.size)); put("56°", x + 11 + mark.size.width, y + 4, p.text)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--sheet" { drawSheet(CommandLine.arguments[2]); exit(0) }
// Debug: `MacThrottleMenu --test-plan` checks the schedule rules and quits.
if CommandLine.arguments.contains("--test-plan") {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    func d(_ day: Int, _ h: Int, _ m: Int, _ s: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m, second: s))! }
    var w = Week()
    w.add(days: [2, 3, 4, 5, 6], start: 540, end: 1020, level: 55)   // weekdays 9-17 Design
    w.add(days: [1], start: 1380, end: 420, level: 5)                // Sunday 23:00 to Monday 7:00 Sleep
    w.add(days: [2], start: 720, end: 780, level: 100)               // Monday 12-13 Forge, on top of Design
    func at(_ t: Date) -> Int? { w.block(at: t, cal)?.level }
    let monday = w.blocks.filter { $0.day == 2 }.sorted { $0.start < $1.start }.map { "\($0.start)-\($0.end):\($0.level)" }.joined(separator: " ")
    let checks: [(String, Bool)] = [   // 13 Dec 2026 is a Sunday
        ("nothing before the first block", at(d(13, 22, 59, 59)) == nil),
        ("starts on time", at(d(13, 23, 0)) == 5),
        ("runs past midnight", at(d(14, 6, 59, 59)) == 5),
        ("ends on time", at(d(14, 7, 0)) == nil),
        ("a new block cuts the one under it", monday == "0-420:5 540-720:55 720-780:100 780-1020:55"),
        ("weekday only", at(d(19, 12, 0)) == nil),
        ("same key all through one block", w.block(at: d(14, 9, 0), cal)?.key(d(14, 9, 0), cal) == w.block(at: d(14, 11, 59), cal)?.key(d(14, 11, 59), cal)),
        ("new key next week", w.block(at: d(15, 9, 0), cal)?.key(d(15, 9, 0), cal) != w.block(at: d(22, 9, 0), cal)?.key(d(22, 9, 0), cal)),
        ("next change: a start, an end, the next week", [d(13, 12, 0), d(14, 6, 0), d(14, 12, 0), d(18, 17, 0)].map { w.nextChange(after: $0, cal) } == [d(13, 23, 0), d(14, 7, 0), d(14, 13, 0), d(20, 23, 0)]),
        ("no blocks, no next change", Week().nextChange(after: d(13, 12, 0), cal) == nil),
        ("summary: next block", w.summary(at: d(13, 12, 0), cal).hasPrefix("Sleep at")),
        ("summary: next week", w.summary(at: d(18, 18, 0), cal).hasPrefix("Sleep Sun")),
        ("end at midnight", { var m = Week(); m.add(days: [7], start: 1320, end: 0, level: 5); return m.blocks.count == 1 && m.blocks[0].end == 1440 }())]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-timer` checks the mode timer rules and quits. It looks at the built-in times, not at yours.
if CommandLine.arguments.contains("--test-timer") {
    let t = ModeTimer(from: 1000, until: 1000 + 14400, then: 35), d = { (s: Int) in Date(timeIntervalSince1970: Double(1000 + s)) }
    let checks: [(String, Bool)] = [
        ("runs until the last second", !t.over(d(14399)) && t.over(d(14400))),
        ("long over counts as over", t.over(d(999_999))),
        ("Stay on is never over", !ModeTimer().over(d(999_999)) && ModeTimer().done(d(5)) == 0),
        ("time left", [0, 5340, 5400, 10800, 12000, 14399].map { t.left(d($0)) } == ["4 h left", "2 h 31 min left", "2 h 30 min left", "1 h left", "40 min left", "1 min left"]),
        ("progress", t.done(d(7200)) == 0.5 && t.done(d(-50)) == 0 && t.done(d(99_999)) == 1),
        ("names", durations.map(durationName) == ["30 min", "1 hour", "2 hours", "4 hours", "8 hours", "12 hours", "24 hours", "Stay on"]),
        ("built-in times", modes.map { defaultDuration[$0.value] ?? 0 } == [0, 0, 0, 14400, 7200]),
        ("Forge goes back to Build, Build to Lap", defaultGoBack[100] == 75 && defaultGoBack[75] == 35),
        ("every mode goes back to one that exists", modes.allSatisfy { m in modes.contains { $0.value == defaultGoBack[m.value] } }),
        ("lever stands on each mode's notch", modes.map { leverPlace($0.value) } == [0, 1, 2, 3, 4] && leverPlace(45) == 1.5 && leverPlace(1) == 0),
        ("limits in words", Limits(threads: 4, sims: 1, builds: 2).words() == ["4 threads", "1 simulator", "2 builds"] && Limits(threads: 99, sims: 99, builds: 99).words() == ["no fixed job limit"] && Limits(threads: 99, sims: 4, builds: 99).words() == ["any threads", "4 simulators", "any builds"]),
        ("boxes: in use of allowed", Limits(threads: 4, sims: 3, builds: 1).boxes(sims: 2, builds: 1).map { "\($0.value) \($0.label)" } == ["4 threads max", "2 of 3 simulators", "1 of 1 build"]),
        ("boxes without a limit", Limits(threads: 99, sims: 99, builds: 99).boxes(sims: 0, builds: 3).map { "\($0.value) \($0.label)" } == ["any threads max", "0 simulators, no limit", "3 builds, no limit"]),
        ("never back to Forge, itself or nothing", [100, 75, 0, 42].allSatisfy { ![100, 75, 0, 42].contains(goBack(75, $0)) })]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-safety` checks the safety rules and quits.
if CommandLine.arguments.contains("--test-safety") {
    // Feeds one reading every 10 s and returns the stage after each.
    func play(_ xs: [Double?], _ thermal: String = "nominal", limit: Int? = 68, every: Double = 10) -> [Stage] {
        var r = SafetyRules(); let t = Date(timeIntervalSince1970: 0)
        return xs.enumerated().map { r.step($1, thermal, limit: limit, at: t.addingTimeInterval(Double($0) * every)) }
    }
    func n(_ c: Double?, _ k: Int) -> [Double?] { Array(repeating: c, count: k) }
    let checks: [(String, Bool)] = [
        ("at the limit is ok", play(n(68, 12)).allSatisfy { $0 == .ok }),
        ("warm after one minute, not before", play(n(70, 8)).map(\.rawValue) == [0, 0, 0, 0, 0, 0, 1, 1]),
        ("hot after one minute, 5 over", play(n(73, 8)).map(\.rawValue) == [0, 0, 0, 0, 0, 0, 2, 2]),
        ("a short peak does nothing", play(n(75, 5) + n(60, 1) + n(75, 5)).allSatisfy { $0 == .ok }),
        ("danger on the third reading", play(n(97, 4), "fair").map(\.rawValue) == [0, 0, 3, 3]),
        ("95 needs macOS to agree", !play(n(97, 12), "nominal").contains(.danger)),
        ("serious is danger", play(n(80, 3), "serious").last == .danger),
        ("no sensor, no action", play(n(nil, 12), "serious").allSatisfy { $0 == .ok }),
        ("impossible readings do nothing", play(n(125, 12), "serious").allSatisfy { $0 == .ok }),
        ("a jump over 20 starts again", play(n(60, 2) + n(97, 3), "fair").allSatisfy { $0 == .ok }),
        ("after a jump real heat still counts", play(n(60, 2) + n(97, 4), "fair").last == .danger),
        ("sleep starts again", play(n(97, 6), "serious", every: 80).allSatisfy { $0 == .ok }),
        ("the slow pace still counts", play(n(70, 3), every: 30).last == .warm),
        ("limit off: no warm or hot", play(n(90, 12), limit: nil).allSatisfy { $0 == .ok }),
        ("limit off: danger still counts", play(n(97, 3), "serious", limit: nil).last == .danger),
        ("cools down to ok", play(n(75, 8) + n(60, 1)).last == .ok)]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-follow` checks how Claude's jobs shrink and grow with the dial, and quits.
if CommandLine.arguments.contains("--test-follow") {
    // Plays readings 10 s apart and returns the states as text after each, such as "nsp". One letter for each job, oldest first.
    struct Play {
        var r = FollowRules(), jobs: [JobState], t = Date(timeIntervalSince1970: 0), extra = 0
        init(_ n: Int) { jobs = Array(repeating: .normal, count: n) }
        var text: String { jobs.map { String($0.rawValue.first!) }.joined() }
        mutating func go(_ seconds: Int, _ chip: Double?, limit: Int?, cap: Int, others: Int = 0, canPause: Bool = true, every: Int = 10) -> [String] {
            stride(from: 0, to: seconds, by: every).map { _ in
                jobs = r.step(jobs, others: others, chip: chip, limit: limit, cap: cap, extra: extra, canPause: canPause, at: t); t += Double(every); return text
            }
        }
    }
    var checks: [(String, Bool)] = []
    func check(_ name: String, _ ok: Bool) { checks.append((name, ok)) }
    var a = Play(3)
    check("Forge, cool: three jobs at full speed", a.go(300, 70, limit: 90, cap: 3).allSatisfy { $0 == "nnn" })
    let down = a.go(300, 60, limit: 78, cap: 2)
    check("dial to Build: slow first, then pause only one, the newest", down[0] == "sss" && down[5] == "sss" && down[6] == "ssp" && !down.contains { $0.filter { $0 == "p" }.count > 1 })
    check("then the two that stay get full speed again", down.last == "nnp")
    check("dial up to Forge: the paused one goes on at once", a.go(10, 70, limit: 90, cap: 3) == ["nnn"])
    var b = Play(3)
    _ = b.go(30, 70, limit: 90, cap: 3)
    let sleep = b.go(1200, 60, limit: 43, cap: 1)
    check("Sleep, always too warm: one job stays, slowed, never paused", sleep.last == "spp" && sleep.allSatisfy { $0.contains("s") || $0.contains("n") })
    b.jobs.removeFirst()
    check("the last running job ends: the oldest paused one goes on", b.go(10, 60, limit: 43, cap: 1) == ["sp"])
    check("limit off: all at full speed", b.go(10, 60, limit: nil, cap: 1) == ["nn"])
    var c = Play(2)
    let hot = c.go(300, 85, limit: 78, cap: 2)
    check("too warm in the same mode: slow after 20 s, pause a minute later", hot[1] == "nn" && hot[2] == "ss" && hot[7] == "ss" && hot[8] == "sp")
    check("just under the limit: nothing changes", c.go(600, 76, limit: 78, cap: 2).allSatisfy { $0 == "sp" })
    let cool = c.go(150, 60, limit: 78, cap: 2)
    check("cool for a minute: one step at a time", cool.contains("ss") && cool.last == "nn" && cool.first == "sp")
    _ = c.go(50, 85, limit: 78, cap: 2)
    check("too warm again soon: it waits longer the next time", c.r.calm == 120)
    var d = Play(2)
    check("a short peak does nothing", (d.go(20, 85, limit: 78, cap: 2) + d.go(10, 70, limit: 78, cap: 2) + d.go(20, 85, limit: 78, cap: 2)).allSatisfy { $0 == "nn" })
    var e = Play(1)
    check("your own builds count, but Claude keeps one job", e.go(600, 50, limit: 58, cap: 1, others: 2).allSatisfy { $0 == "n" })
    var f = Play(3)
    check("no watchdog: slow only, never pause", f.go(600, 85, limit: 58, cap: 1, canPause: false).allSatisfy { !$0.contains("p") } && f.text == "sss")
    var g = Play(2)
    check("no sensor: only the number of jobs counts", g.go(600, nil, limit: 58, cap: 1).last == "np")
    var h = Play(2); _ = h.go(30, 85, limit: 90, cap: 2); _ = h.go(200, 85, limit: 58, cap: 1)
    check("dial up, but too warm for the new mode: nothing starts yet", h.go(10, 85, limit: 78, cap: 2) == ["sp"])
    var i = Play(4); i.extra = 1
    check("Forge with room from the fans: four jobs at full speed", i.go(300, 70, limit: 90, cap: 3).allSatisfy { $0 == "nnnn" })
    i.extra = 0
    check("without that room the fourth is slowed, then paused: so the app keeps it while the job runs", i.go(120, 70, limit: 90, cap: 3).last == "nnnp" || i.text == "sssp")
    var k = Play(2); _ = k.go(50, 85, limit: 78, cap: 2); k.extra = 1
    check("room from the fans does not end a slow-down at once", k.go(10, 72, limit: 78, cap: 2) == ["ss"])
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-fans` checks what the fans change, reads the real fans once, and quits.
if CommandLine.arguments.contains("--test-fans") {
    let calm: (FanState) -> Bool = { $0 == FanState.normal }
    struct Play {
        var r = FanRules(), t = Date(timeIntervalSince1970: 0), chip = 60.0
        mutating func go(_ seconds: Int, _ room: Double?, _ chip: Double?, rise: Double = 0, thermal: String = "nominal", level: Int = 100, limit: Int? = 90, every: Int = 10) -> [FanState] {
            var c = chip
            return stride(from: 0, to: seconds, by: every).map { _ in
                defer { t += Double(every); c = c.map { $0 + rise } }
                return r.step(room, chip: c, thermal: thermal, level: level, limit: limit, at: t)
            }
        }
    }
    var checks: [(String, Bool)] = []
    func check(_ name: String, _ ok: Bool) { checks.append((name, ok)) }
    check("headroom: the fan with the least left counts", Fans(rpm: [2000, 6500], low: [2000, 2000], high: [8000, 8000]).headroom == 0.25)
    check("headroom stays between 0 and 1", Fans(rpm: [1900], low: [2000], high: [8000]).headroom == 1 && Fans(rpm: [8100], low: [2000], high: [8000]).headroom == 0)
    var a = Play(); let up = a.go(120, 0.9, 80)
    check("slow fans, warm chip: room after 60 s, not sooner", up[5] == .normal && up[6] == .room && up.last == .room && a.r.bonus == 1)
    check("between 0.3 and 0.5 the room stays", a.go(300, 0.35, 80).allSatisfy { $0 == .room })
    check("under 0.3 it ends at once", a.go(10, 0.29, 80) == [.normal])
    check("between 0.3 and 0.5 it does not come back", a.go(300, 0.45, 80).allSatisfy(calm))
    var b = Play(); _ = b.go(90, 0.9, 80)
    check("less than 5 C under the limit: the room ends", b.go(10, 0.9, 86) == [.normal])
    _ = b.go(90, 0.9, 80)
    check("macOS says fair: the room ends", b.go(10, 0.9, 80, thermal: "fair") == [.normal])
    for m in [5, 35, 55, 80] { var c = Play(); check("level \(m): the fans change nothing", (c.go(300, 1, 40, level: m, limit: 68) + c.go(300, 0, 55, rise: 1, level: m, limit: 68)).allSatisfy(calm)) }
    var d = Play(); check("Build mode: room under 73 C", d.go(120, 0.9, 72, level: 75, limit: 78).last == .room)
    check("a new mode must earn its room again", d.go(50, 0.9, 72, level: 100, limit: 90).allSatisfy(calm))
    var e = Play(); let hot = e.go(120, 0.05, 76, rise: 1)
    check("fans near their maximum and the chip gets warmer: hold", hot.contains(.hold) && hot.last == .hold)
    let flat = e.go(200, 0.05, 88)
    check("the chip stays the same for a minute: the hold ends, and not at once", flat[0] == .hold && flat[5] == .hold && flat.last == .normal && zip(flat, flat.dropFirst()).filter { $0 != $1 }.count == 1)
    _ = e.go(10, 0.5, 60); var f = Play(); _ = f.go(120, 0.05, 76, rise: 1)
    check("the fans have room again: the hold ends", f.go(10, 0.3, 88) == [.normal])
    var g = Play(); check("fans near their maximum, steady chip: no hold", g.go(600, 0.05, 80).allSatisfy(calm))
    var h = Play(); check("fans near their maximum, but the chip is cool: no hold", h.go(120, 0.05, 50, rise: 1).allSatisfy(calm))
    var i = Play(); check("a chip that jumps 2 C up and down: no hold", (0..<60).flatMap { i.go(10, 0.05, $0 % 2 == 0 ? 80 : 82) }.allSatisfy(calm))
    var j = Play(); _ = j.go(90, 0.9, 80)
    check("no fan data or no chip sensor: unknown, no bonus", j.go(10, nil, 80) == [.unknown] && j.r.bonus == 0 && j.go(10, 0.9, nil) == [.unknown])
    var k = Play(); _ = k.go(90, 0.9, 80); k.t += 100
    check("a long gap: the Mac slept, the room starts again", k.go(10, 0.9, 80) == [.normal])
    var l = Play(); check("limit off: no bonus", l.go(300, 0.9, 60, limit: nil).allSatisfy(calm))
    var m = Play(); check("readings 60 s apart, on battery: room too", m.go(300, 0.9, 50, every: 60).last == .room)
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    let t0 = DispatchTime.now(), first = readFans(), t1 = DispatchTime.now(); _ = readFans(); let t2 = DispatchTime.now()
    print("Fans now:", first.map { "\($0.rpm.map { Int($0) }) RPM, \(Int(($0.headroom ?? 0) * 100))% cooling left" } ?? "no data", "(\((t1.uptimeNanoseconds - t0.uptimeNanoseconds) / 1000) µs, then \((t2.uptimeNanoseconds - t1.uptimeNanoseconds) / 1000) µs)")
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-record` checks the fan record in a temporary file, and quits.
if CommandLine.arguments.contains("--test-record") {
    var checks: [(String, Bool)] = []
    func check(_ name: String, _ ok: Bool) { checks.append((name, ok)) }
    let rest = Fans(rpm: [2300, 2500], low: [2317, 2317], high: [7826, 7826]), work = Fans(rpm: [2300, 4000], low: [2317, 2317], high: [7826, 7826])
    check("no build and fans at rest: no line", !FanRecord.wanted(rest, builds: 0))
    check("a build, or working fans: a line", FanRecord.wanted(rest, builds: 1) && FanRecord.wanted(work, builds: 0))
    check("no fan data: no line", !FanRecord.wanted(nil, builds: 2))
    let one = FanRecord.line(Date(timeIntervalSince1970: 0), level: 100, limit: 90, chip: 71, thermal: "nominal", fans: work, state: .room, builds: 2, sims: 3, load: 9.26, swap: 8000)
    check("what one line has", one == "1970-01-01T00:00:00Z,100,90,71,nominal,2300 4000,0.69,room,2,3,9.3,8000\n")
    check("a missing value stays empty, with the same number of columns", FanRecord.line(Date(), level: 5, limit: nil, chip: nil, thermal: "unknown", fans: rest, state: .unknown, builds: 1, sims: 0, load: 1, swap: nil).filter { $0 == "," }.count == FanRecord.head.filter { $0 == "," }.count)
    let file = NSTemporaryDirectory() + "throttle-record-\(getpid()).csv", small = FanRecord(path: file, most: 5000)
    var biggest = 0
    for n in 0..<300 { small.add("\(n)," + one); biggest = max(biggest, (try? FileManager.default.attributesOfItem(atPath: file)[.size] as? Int) ?? 0) }
    let rows = lines(file), numbers = rows.dropFirst().compactMap { row in Int(String(row.prefix(while: { $0 != "," }))) }
    check("never over its size", biggest <= 5000 && biggest > 4000)
    check("the heading stays, the oldest lines go, no line is broken or lost", rows.first! + "\n" == FanRecord.head && numbers.count == rows.count - 1 && numbers.last == 299 && numbers.first! > 0 && numbers == Array(numbers.first!...299))
    check("only you can read it", ((try? FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int) ?? 0) == 0o600)
    unlink(file)
    check("load and swap can be read", loadNow() > 0 && swapNow() != nil)
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `MacThrottleMenu --test-pace` checks how often the app looks at the Mac and quits.
if CommandLine.arguments.contains("--test-pace") {
    func p(_ chip: Double? = 45, calm: Bool = true, builds: Int = 0, limit: Int? = 68, safety: Bool = false, paused: Bool = false, watched: Bool = false, asleep: Bool = false, saving: Bool = false, follow: Bool = false) -> Double? {
        pace(chip: chip, calm: calm, builds: builds, limit: limit, safety: safety, paused: paused, watched: watched, asleep: asleep, saving: saving, follow: follow)
    }
    let checks: [(String, Bool)] = [
        ("cool and idle: 30 s, on battery 60 s", p() == 30 && p(saving: true) == 60),
        ("hot, a build, or the pop-up is open: 10 s", p(60) == 10 && p(builds: 1) == 10 && p(watched: true) == 10 && p(calm: false) == 10),
        ("the screen sleeps: rest", p(asleep: true) == nil && p(70, builds: 2, asleep: true) == nil),
        ("safety actions never rest", p(safety: true, asleep: true) == 30 && p(safety: true, saving: true) == 30 && p(paused: true, asleep: true) == 10),
        ("following the dial goes on while the screen sleeps", p(asleep: true, follow: true) == 30 && p(follow: true) == 30),
        ("safety actions near a low limit: 10 s", p(45, limit: 43, safety: true) == 10 && p(45, limit: 43) == 30),
        ("no sensor: slow", p(nil) == 30)]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// A fake temperature must never reach the real status file or real builds.
if fakeTemp != nil, home == getpwuid(getuid()).map({ String(cString: $0.pointee.pw_dir) }) { print("THROTTLE_FAKE_TEMP needs its own HOME"); exit(2) }
let delegate = App()
// Debug: `MacThrottleMenu --tips` prints the hover tips on the real menu items and quits.
if CommandLine.arguments.contains("--tips") {
    delegate.dial.limits = readLimits(); delegate.rebuildMenu()
    for i in delegate.menu.items where i.toolTip != nil { print("\(i.title): \(i.toolTip!)") }
    exit(0)
}
// Debug: `HOME=/some/folder MacThrottleMenu --test-latency` presses every button handler and times how long the screen waits, then quits.
// A button is instant when it gives the screen back inside one frame (16 ms); opening a window gets two, because macOS itself needs part of that. It changes the level file, so it only runs with its own HOME.
if CommandLine.arguments.contains("--test-latency") {
    guard home != NSHomeDirectory() else { print("Set HOME to an empty folder first: this test changes the level file."); exit(2) }
    func ms(_ f: () -> Void) -> Double { let t = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }
    func settle() { let end = Date().addingTimeInterval(10); while delegate.pending > 0, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    _ = run("throttle", ["set", "50"]); delegate.dial.limits = readLimits(); delegate.updateDial()
    var rows: [(String, Double, Double)] = []   // button, old way (waits for the script), new way (answers at once)
    for m in modes {
        let old = ms { delegate.choose(m.value) }
        let new = ms { delegate.chooseNow(m.value) }; settle()
        rows.append((m.name, old, new))
    }
    for d in durations {
        let old = ms { delegate.stay(d) }
        let new = ms { delegate.stayNow(d) }; settle()
        rows.append(("stay \(durationName(d))", old, new))
    }
    let old = ms { _ = run("throttle", ["off"]); delegate.tick(); delegate.rebuild() }   // how the switch used to work
    let new = ms { delegate.toggle() }; settle()
    rows.append(("power switch", old, new))
    // Opening things: one number each, the first time (the window is built) and the second.
    var opens: [(String, Double, Double)] = []
    app.setActivationPolicy(.accessory); delegate.warmUp(); RunLoop.main.run(until: Date().addingTimeInterval(4))   // as after launch
    for (name, f) in [("pop-up (pill click)", { delegate.openPanel() }), ("Settings", { delegate.openSettings() }), ("Level limits", { delegate.openLimits() }), ("Schedule", { delegate.openSchedule() })] as [(String, () -> Void)] {
        delegate.closePanel()
        let first = ms(f); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); let second = ms(f); RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        opens.append((name, first, second)); delegate.closePanel()
    }
    print("opens                first   second")
    for o in opens { print(o.0.padding(toLength: 20, withPad: " ", startingAt: 0), String(format: "%7.1f ms %7.1f ms", o.1, o.2), max(o.1, o.2) < 33 ? "ok" : "SLOW") }
    print("button               before     now")
    for r in rows { print(r.0.padding(toLength: 18, withPad: " ", startingAt: 0), String(format: "%7.1f ms %7.1f ms", r.1, r.2), r.2 < 16 ? "ok" : "SLOW") }
    exit(rows.allSatisfy { $0.2 < 16 } && opens.allSatisfy { max($0.1, $0.2) < 33 } ? 0 : 1)
}
// Debug: `MacThrottleMenu --panel out.png -panelLook 1` draws the level strip in dark mode and quits (glass cannot be drawn to a file).
if let i = CommandLine.arguments.firstIndex(of: "--panel"), i + 1 < CommandLine.arguments.count {
    delegate.dial.level = 55; delegate.dial.on = true; delegate.dial.chip = 61; delegate.dial.now = Limits(chip: 68, threads: 3, sims: 2, builds: 1)
    delegate.dial.sims = 1; delegate.dial.builds = 1
    delegate.dial.timed = true; delegate.dial.picked = 14400; delegate.dial.done = 0.37; delegate.dial.left = "2 h 31 min left"; delegate.dial.after = "Lap"
    delegate.dial.fanRPM = [2820, 3030]; delegate.dial.fanBusy = 17; delegate.dial.fanLeft = 83
    MainActor.assumeIsolated {
        let r = ImageRenderer(content: PanelSample(dial: delegate.dial, app: delegate).environment(\.colorScheme, .dark)); r.scale = 2
        if let t = r.nsImage?.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    }
    exit(0)
}
// Debug: `MacThrottleMenu --pill out.png` draws your pill as it is now, with the clock mark if a timer runs, and quits.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--pill" {
    delegate.chip = readSensors().chip.map { String(Int($0)) } ?? "?"
    delegate.engine.fan = ProcessInfo.processInfo.environment["THROTTLE_FAKE_FANS"].flatMap(Double.init).map { Fans(rpm: [$0, $0 + 200], low: [2317, 2317], high: [7826, 7826]) } ?? readFans()
    delegate.rebuildBar()
    if let image = delegate.item.button?.image, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * 6), pixelsHigh: Int(image.size.height * 6), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
        rep.size = image.size; NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if image.isTemplate { NSColor.white.setFill(); NSRect(origin: .zero, size: image.size).fill() }
        image.draw(in: NSRect(origin: .zero, size: image.size)); NSGraphicsContext.current = nil
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
    exit(0)
}
// One app for each home folder: two would write the same files and both slow the same builds. The lock ends with the app, also after a crash.
// It waits 10 s, because at a restart the old app may still be quitting. Child tools do not get the lock.
try? FileManager.default.createDirectory(atPath: supportDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let only = open(supportDir + "/app.lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
if only >= 0 {
    var tries = 0
    while flock(only, LOCK_EX | LOCK_NB) != 0 {
        tries += 1
        if tries > 50 { print("Mac Throttle already runs"); exit(1) }
        usleep(200_000)
    }
}
app.delegate = delegate
// Debug: `MacThrottleMenu --open` shows the pop-up right away.
if CommandLine.arguments.contains("--open") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { delegate.openPanel() } }
for (flag, open) in ["--settings": delegate.openSettings, "--limits": delegate.openLimits, "--schedule": delegate.openSchedule] where CommandLine.arguments.contains(flag) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { open() }
}
app.run()
