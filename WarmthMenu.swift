// Menu bar warmth dial (not part of Nook). Calls the `warmth` script so all rules stay in one place.
// Build: swiftc -O WarmthMenu.swift -o WarmthMenu    Run: ./WarmthMenu &
import Cocoa
import SwiftUI

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().path
let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()   // the same place the scripts use
let levelFile = home + "/.nook-warmth-level"
let maxSinceFile = home + "/.nook-warmth-max-since"

struct Mode { let name: String; let value: Int; let tip: String }
let modes: [Mode] = [
    Mode(name: "Sleep", value: 5, tip: "The coolest level, good for the night. One light job. Your screen and Mac stay as they are."),
    Mode(name: "Hush", value: 15, tip: "Almost silent and cool. One job at a time. Fine all day."),
    Mode(name: "Lap", value: 35, tip: "Case stays comfortable on your legs."),
    Mode(name: "Design", value: 55, tip: "Steady work. Fine all day, fans mostly quiet."),
    Mode(name: "Build", value: 75, tip: "Good speed for a full work day. Fine for 8 hours at a desk. Fans audible."),
    Mode(name: "Forge", value: 100, tip: "Fastest builds and tests: several jobs at once, no waiting. Fans loud, case hot. Rest at Build for 30 minutes after it. Never on your lap. Long daily use wears the battery faster.")
]
func modeName(_ level: Int) -> String { modes.first { $0.value == level }?.name ?? "Level \(level)" }
func forgeHours() -> Int { max(1, min(4, prefs.integer(forKey: "forgeHours"))) }
// Hover text: what the level is for, then its limits as the `warmth` script gives them.
func tip(_ m: Mode, _ l: Limits?) -> String {
    var t = m.tip
    if m.value == 100 { t += " Switches back to Build by itself after \(plural(forgeHours(), "hour"))." }
    if let l { t += " Chip up to \(l.chip)°C, \(plural(l.threads, "thread")), \(plural(l.sims, "simulator")), \(plural(l.builds, "build"))." }
    return t
}

// Colour themes: stops from cool to hot. The pill colour floats along the stops with the warmth number.
let themes: [(name: String, stops: [NSColor])] = [
    ("Dusk", [0x1f3a8a, 0x4338ca, 0x8b3fd1, 0xd63fa6, 0xf0405a].map(hex)),
    ("Prism", [0x4f8fe8, 0x3fb68b, 0xe6c43a, 0xee8a2b, 0xe0442f].map(hex)),
    ("Pulse", [0x2fb36b, 0x8fc23a, 0xe6c43a, 0xee8a2b, 0xe0442f].map(hex))
]
func hex(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
func colour(_ stops: [NSColor], _ level: Int) -> NSColor {
    let f = CGFloat(max(0, min(100, level))) / 100 * CGFloat(stops.count - 1)
    let i = min(Int(f), stops.count - 2), t = f - CGFloat(i)
    return stops[i].blended(withFraction: t, of: stops[i + 1]) ?? stops[i]
}

// Two colours from the level's own place on the theme, so every level has its own gradient.
func tile(_ stops: [NSColor], _ level: Int) -> [NSColor] { [colour(stops, level), colour(stops, level + 25)] }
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

// The full pill. On a dark menu bar pure white and bright colours glare, so there the colours are deeper
// and the moon and the number are a soft white with a little of the pill's own colour.
struct PillColours {
    var fill: [NSColor], fg: NSColor, moon = (lit: hex(0xfff6dc), dark: hex(0x15121c))
    init(_ level: Int, stops: [NSColor], dark: Bool) {
        fill = tile(stops, level)
        if dark { fill = fill.map { $0.blended(withFraction: 0.24, of: .black) ?? $0 } }
        fg = ink(onAll: fill)
        guard dark else { return }
        let light = NSColor.white.blended(withFraction: 0.2, of: fill[0]) ?? .white
        if fg == .white { fg = light }
        moon = (light, fill[0].blended(withFraction: 0.6, of: .black) ?? .black)
    }
}

// Icon styles, all drawn in a 14 pt box. Each one fills up as the warmth number rises.
let flatMoon = 8   // the moon in one colour with a thin ring: level tiles, Outline, Mono and Icon
let iconStyles = ["Circle", "Arc", "Ripple", "Tide", "Moon", "Sun", "Orbit", "Pie"]
func icon(_ style: Int, _ level: Int, _ ink: NSColor, size: CGFloat = 14, moon: (lit: NSColor, dark: NSColor) = (hex(0xfff6dc), hex(0x15121c))) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        NSGraphicsContext.current?.cgContext.scaleBy(x: size / 14, y: size / 14)
        let f = CGFloat(max(0, min(100, level))) / 100, c = NSPoint(x: 7, y: 7)
        let faint = ink.withAlphaComponent(ink.alphaComponent * 0.35)
        func circle(_ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: 7 - r, y: 7 - r, width: r * 2, height: r * 2)) }
        func ring(_ r: CGFloat, _ w: CGFloat, _ col: NSColor) { let p = circle(r); p.lineWidth = w; col.setStroke(); p.stroke() }
        // Clockwise sweep starting at `from` degrees.
        func sweep(_ r: CGFloat, _ w: CGFloat, _ from: CGFloat, _ degrees: CGFloat, _ col: NSColor) {
            let p = NSBezierPath(); p.appendArc(withCenter: c, radius: r, startAngle: from, endAngle: from - degrees, clockwise: true)
            p.lineWidth = w; p.lineCapStyle = .round; col.setStroke(); p.stroke()
        }
        func at(_ r: CGFloat, _ deg: CGFloat) -> NSPoint { NSPoint(x: 7 + r * cos(deg * .pi / 180), y: 7 + r * sin(deg * .pi / 180)) }
        ink.setFill()
        switch style {
        case 1: // Arc: a gauge open at the bottom
            sweep(5.6, 2.2, 225, 270, faint); sweep(5.6, 2.2, 225, max(1, 270 * f), ink)
        case 2: // Ripple: rings light up outward from the centre
            circle(1.6).fill()
            func glow(_ lo: CGFloat, _ hi: CGFloat) -> NSColor { ink.withAlphaComponent(ink.alphaComponent * (0.25 + 0.75 * max(0, min(1, (f - lo) / (hi - lo))))) }
            ring(3.8, 1.2, glow(0.05, 0.55)); ring(6.2, 1.2, glow(0.5, 1))
        case 3: // Tide: liquid rises in a glass circle
            ring(6.2, 1.2, ink)
            NSGraphicsContext.saveGraphicsState(); circle(4.8).addClip()
            NSRect(x: 2.2, y: 2.2, width: 9.6, height: 9.6 * f).fill(); NSGraphicsContext.restoreGraphicsState()
        case 4: // Moon: effort level, thin crescent (Sleep) to almost full (Forge). Own colours, so it glows on any theme.
            moon.dark.setFill(); circle(6.8).fill(); moon.lit.setFill()
            let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 6.2, startAngle: -90, endAngle: 90)
            let lit = 0.06 + 0.87 * f, k = 6.2 * (1 - 2 * lit), h: CGFloat = 0.5523
            p.curve(to: NSPoint(x: 7 + k, y: 7), controlPoint1: NSPoint(x: 7 + k * h, y: 13.2), controlPoint2: NSPoint(x: 7 + k, y: 7 + 6.2 * h))
            p.curve(to: NSPoint(x: 7, y: 0.8), controlPoint1: NSPoint(x: 7 + k, y: 7 - 6.2 * h), controlPoint2: NSPoint(x: 7 + k * h, y: 0.8))
            p.fill()
        case flatMoon:
            ring(5.9, 0.9, ink.withAlphaComponent(ink.alphaComponent * 0.5))
            let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 5.9, startAngle: -90, endAngle: 90)
            let k = 5.9 * (1 - 2 * (0.06 + 0.87 * f)), h: CGFloat = 0.5523
            p.curve(to: NSPoint(x: 7 + k, y: 7), controlPoint1: NSPoint(x: 7 + k * h, y: 12.9), controlPoint2: NSPoint(x: 7 + k, y: 7 + 5.9 * h))
            p.curve(to: NSPoint(x: 7, y: 1.1), controlPoint1: NSPoint(x: 7 + k, y: 7 - 5.9 * h), controlPoint2: NSPoint(x: 7 + k * h, y: 1.1))
            p.fill()
        case 5: // Sun: core and rays grow
            circle(1.6 + 1.6 * f).fill()
            for i in 0..<8 {
                let p = NSBezierPath(), d = CGFloat(i) * 45; p.move(to: at(4.4, d)); p.line(to: at(4.6 + 1.8 * f, d))
                p.lineWidth = 1.3; p.lineCapStyle = .round; ink.setStroke(); p.stroke()
            }
        case 6: // Orbit: a planet travels round the ring
            ring(5, 1.1, faint); sweep(5, 1.1, 90, max(1, 330 * f), ink); circle(1.4).fill()
            let q = at(5, 90 - 330 * f); NSBezierPath(ovalIn: NSRect(x: q.x - 1.9, y: q.y - 1.9, width: 3.8, height: 3.8)).fill()
        case 7: // Pie: the slice opens clockwise
            ring(6.2, 1.2, ink)
            if f >= 1 { circle(4.6).fill() } else {
                let p = NSBezierPath(); p.move(to: c); p.appendArc(withCenter: c, radius: 4.6, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true); p.close(); p.fill()
            }
        default: // Circle: the disc grows inside its ring
            ring(6.2, 1.2, ink); circle(1.5 + 5 * f).fill()
        }
        return true
    }
}

func run(_ tool: String, _ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: dir + "/" + tool); p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(data: d, encoding: .utf8) ?? ""
}
func lines(_ path: String) -> [String] { ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

func readState() -> (level: Int, on: Bool, chipMax: Int, sims: Int, builds: Int, threads: Int) {
    var v: [String: Int] = [:]
    for line in lines(levelFile) {
        let kv = line.split(separator: "=", maxSplits: 1)
        if kv.count == 2, let n = Int(kv[1]) { v[String(kv[0])] = n }
    }
    return (v["level"] ?? 50, (v["enabled"] ?? 0) == 1, v["max_chip_c"] ?? 65, v["max_simulators"] ?? 2, v["max_builds"] ?? 1, v["max_threads"] ?? 3)
}

struct Limits: Equatable { var chip = 0, threads = 1, sims = 1, builds = 1 }
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
// The `warmth` script owns every limit. The app only asks it, and asks it to change one.
func readLimits() -> [Int: Limits] {
    var out: [Int: Limits] = [:]
    for line in run("warmth", ["limits"]).split(separator: "\n") {
        let n = line.split(separator: " ").compactMap { Int($0) }
        if n.count == 6 { out[n[0]] = Limits(chip: n[1], threads: n[2], sims: n[3], builds: n[4]) }
    }
    return out
}

// ---- Status file: what other tools may read. Rewritten every 10 s, so an old file means the app is gone. ----
let supportDir = home + "/Library/Application Support/WarmthDial"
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
struct Proc: Equatable { let pid: pid_t, startS: UInt64, startUS: UInt64, name: String, nice: Int32 }
func proc(_ pid: pid_t) -> Proc? {
    var i = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size, i.pbi_uid == getuid() else { return nil }
    let name = withUnsafeBytes(of: &i.pbi_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    return Proc(pid: pid, startS: i.pbi_start_tvsec, startUS: i.pbi_start_tvusec, name: name, nice: i.pbi_nice)
}
func myProcesses(_ names: Set<String>) -> [Proc] {
    var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 256)
    let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return pids.prefix(max(0, Int(n))).compactMap(proc).filter { names.contains($0.name) }
}

func readSensors() -> (chip: Double?, thermal: String) {
    var c: Double?, t = "unknown"
    for line in run("sensors", []).split(separator: "\n") {
        let f = line.split(separator: " ")
        if f.count >= 2 && f[0] == "chip" { c = Double(f[1]) }
        if f.count >= 2 && f[0] == "thermal" { t = String(f[1]) }
    }
    return (c, t)
}

// ---- Safety rules, without side effects. `WarmthMenu --test-safety` checks them. ----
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
    // limit is nil while the warmth limit is off: then only the danger stage counts.
    mutating func step(_ chip: Double?, _ thermal: String, limit: Int?, at: Date) -> Stage {
        let before = last, gap = at.timeIntervalSince(lastAt)
        guard let c = chip, (10...110).contains(c) else { last = nil; reset(); return .ok }
        last = c; lastAt = at
        // A jump over 20 C in one step may be a bad reading, and a long gap means the Mac slept: start counting again.
        if let before, gap > 30 || abs(before - c) > 20 { reset(); return .ok }
        let l = limit.map(Double.init) ?? .infinity, serious = thermal == "serious" || thermal == "critical"
        warm.add(c > l, at); hot.add(c >= l + 5, at)
        // Danger needs macOS to agree: 95 C with at least "fair", or macOS itself says "serious".
        danger.add(serious || (c >= 95 && thermal == "fair"), at)
        return danger.holds(at, for: 0) ? .danger : hot.holds(at, for: 60) ? .hot : warm.holds(at, for: 60) ? .warm : .ok
    }
    mutating func reset() { warm = Streak(); hot = Streak(); danger = Streak() }
}

let journalFile = supportDir + "/pause.json"
let logFile = home + "/Library/Logs/WarmthDial.log"
func log(_ text: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(text)\n"
    try? FileManager.default.createDirectory(atPath: home + "/Library/Logs", withIntermediateDirectories: true)
    if let size = (try? FileManager.default.attributesOfItem(atPath: logFile))?[.size] as? Int, size > 1_000_000 { rename(logFile, logFile + ".old") }
    let fd = open(logFile, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW, 0o600)
    if fd >= 0 { _ = line.withCString { write(fd, $0, strlen($0)) }; close(fd) }
}

// Test mode: WARMTH_FAKE_TEMP=97 [WARMTH_FAKE_THERMAL=serious] WARMTH_TEST_NAMES=some-dummy. It needs its own HOME,
// touches only processes with the test names, and only logs what it would do to simulators.
let environment = ProcessInfo.processInfo.environment
let fakeTemp = environment["WARMTH_FAKE_TEMP"].flatMap(Double.init)
let heavyNames: Set<String> = fakeTemp == nil ? ["xcodebuild", "swift-frontend"] : Set((environment["WARMTH_TEST_NAMES"] ?? "").split(separator: ",").map(String.init))

// Samples the Mac every 10 s on its own queue, so a busy window never delays it.
final class Engine {
    let queue = DispatchQueue(label: "warmth.engine", qos: .userInitiated)
    let lock = NSRecursiveLock()
    var closing = false
    var timer: DispatchSourceTimer?, signals: [DispatchSourceSignal] = [], awake: NSObjectProtocol?
    var publish: (Double?, String) -> Void = { _, _ in }

    func start() {
        log("start"); resumeAll("Warmth started")
        // Without this macOS may slow the timer of an app that has no window.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Warmth heartbeat")
        for s in [SIGTERM, SIGINT] {
            signal(s) { _ in }   // a handler, not SIG_IGN: child tools must not inherit an ignored signal
            let source = DispatchSource.makeSignalSource(signal: s, queue: .global(qos: .userInteractive))
            source.setEventHandler { [weak self] in self?.stop(); exit(0) }
            source.resume(); signals.append(source)
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 10, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.step() }
        t.resume(); timer = t
    }
    func step() {
        if let until = pausedUntil, Date() >= until { resumeAll("90 seconds are over") }   // first, whatever happens below
        var (chip, thermal) = readSensors()
        if let f = fakeTemp { chip = f; thermal = environment["WARMTH_FAKE_THERMAL"] ?? thermal }
        let s = readState(), now = Date()
        let next = rules.step(chip, thermal, limit: s.on ? s.chipMax : nil, at: now)
        if next != stage { log("stage \(next.word): chip \(chip.map { String(Int($0)) } ?? "?")C, limit \(s.chipMax)C, thermal \(thermal)") }
        stage = next
        if prefs.bool(forKey: "safetyActions") { act(now, allowed: s.sims) }
        writeStatus(chip, thermal)
        DispatchQueue.main.async { self.publish(chip, thermal) }
    }
    func writeStatus(_ chip: Double?, _ thermal: String, last: Bool = false) {
        let s = readState()
        let sims = myProcesses(["launchd_sim"]).count, builds = myProcesses(["xcodebuild"]).count   // one launchd_sim per booted simulator
        lock.lock(); defer { lock.unlock() }
        if closing && !last { return }
        writePrivate(statusFile, [
            "schema": 1, "timestamp": ISO8601DateFormatter().string(from: Date()), "max_age_s": 30,
            "enabled": s.on, "level": s.level, "mode": modes.first { $0.value == s.level }?.name ?? "custom",
            "chip_temp_c": chip.map { $0 as Any } ?? NSNull(), "chip_limit_c": s.chipMax,
            "thermal_state": ["nominal", "fair", "serious", "critical"].contains(thermal) ? thermal : "unknown",
            "max_threads": s.threads, "max_simulators": s.sims, "max_builds": s.builds,
            "simulators_booted": sims, "xcodebuild_running": builds,
            "safety": safetyWord, "app_pid": Int(getpid())
        ])
    }
    var safetyWord: String { pausedUntil != nil ? "paused" : stage.word }   // call with the lock held

    // ---- Safety actions. They never quit an app, delete a file or erase a simulator. ----
    var rules = SafetyRules(), stage = Stage.ok
    var pausedUntil: Date?, quietUntil = Date.distantPast          // quiet: no new pause for 5 minutes after one
    var lastSims = [Stage: Date]()                                 // the same step at most every 5 minutes
    let simQueue = DispatchQueue(label: "warmth.simulators")
    func act(_ now: Date, allowed: Int) {
        if stage == .danger { pause(now) }
        if stage >= .hot {
            for p in myProcesses(heavyNames) where p.nice < 10 { if setpriority(PRIO_PROCESS, id_t(p.pid), 10) == 0 { log("lower priority: \(p.name) \(p.pid)") } }
        }
        let step = min(stage, .hot)
        guard step >= .warm, now.timeIntervalSince(lastSims[step] ?? .distantPast) >= 300 else { return }
        lastSims[step] = now
        simQueue.async { self.shutDownSimulators(keep: step == .hot ? 0 : allowed, step) }
    }
    func shutDownSimulators(keep: Int, _ step: Stage) {
        var booted: [(id: String, at: String)] = []
        if let d = try? JSONSerialization.jsonObject(with: Data(xcrun(["simctl", "list", "devices", "booted", "-j"]).utf8)) as? [String: Any], let all = d["devices"] as? [String: [[String: Any]]] {
            for x in all.values.joined() where x["state"] as? String == "Booted" { if let id = x["udid"] as? String { booted.append((id, x["lastBootedAt"] as? String ?? "")) } }
        }
        let extra = booted.sorted { $0.at > $1.at }.dropFirst(keep)   // the newest ones stay
        for x in extra {
            if fakeTemp != nil { log("test mode, would shut down simulator \(x.id)"); continue }
            log("shut down simulator \(x.id)"); _ = xcrun(["simctl", "shutdown", x.id])
        }
        let sims = extra.isEmpty ? "" : " Shut down \(plural(extra.count, "simulator"))."
        tell(step == .hot ? "The Mac is too hot.\(sims) Builds run at low priority." : "The Mac is over its warmth limit.\(sims)")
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
    let watchdogPlist = home + "/Library/LaunchAgents/local.warmthwatchdog.plist"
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
        if first { tell("Danger: the Mac is very hot. Builds are paused for up to 90 seconds.") }
    }
    func same(_ p: Proc) -> Bool { proc(p.pid).map { $0.startS == p.startS && $0.startUS == p.startUS } ?? false }
    func journal() -> [Proc] {
        guard let d = FileManager.default.contents(atPath: journalFile), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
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
    // Quit, log out or SIGTERM.
    func stop() {
        lock.lock(); let first = !closing; closing = true; resumeAll("Warmth quits"); lock.unlock()
        if first { log("quit"); writeStatus(nil, "unknown", last: true) }
    }
}

// Saved choices. The views use the same keys with @AppStorage.
let prefs = UserDefaults.standard
let detailNames = ["Detailed", "Simple", "Compact"], lookNames = ["Vivid", "Spotlight", "Graphite"], pillNames = ["Full", "Outline", "Mono", "Icon"]
let defaultPrefs: [String: Any] = ["appearance": 0, "detail": 0, "panelLook": 0, "pill": 0, "theme": 0, "icon": 4, "pillName": false, "forgeNotify": true, "forgeHours": 2, "safetyActions": false]   // safety actions stay off until the user switches them on

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var chip = "?", thermal = "unknown"
    var iconIndex: Int { max(0, min(iconStyles.count - 1, prefs.integer(forKey: "icon"))) }
    var barLook: NSKeyValueObservation?
    var darkBar: Bool { item.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    var drawnDark = false

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        // Cmd-W closes the settings windows. The app has no visible main menu.
        let main = NSMenu(), file = NSMenuItem(), sub = NSMenu()
        sub.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")); file.submenu = sub; main.addItem(file); NSApp.mainMenu = main
        // Only on a real dark/light change: setting the image also reports an appearance change, which would loop.
        barLook = item.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { if let self, self.darkBar != self.drawnDark { self.rebuildBar() } }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.rebuild() }
        dial.limits = readLimits()
        tick()
        engine.publish = { [weak self] c, t in self?.show(c, t) }
        engine.start()
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
    }
    let engine = Engine()
    func applicationWillTerminate(_ n: Notification) { engine.stop() }
    func menuWillOpen(_ m: NSMenu) { refresh() }

    func tick() { checkMaxTimer(); checkPlan() }   // the engine brings the temperature
    func show(_ c: Double?, _ t: String) { chip = c.map { String(Int($0)) } ?? "?"; thermal = t; rebuild() }
    func refresh() {
        DispatchQueue.global().async {
            let (c, t) = readSensors()
            DispatchQueue.main.async { self.show(c, t) }
        }
    }

    // ---- Bar item: icon that grows with warmth, temperature, and the mode name if you want it ----
    func rebuildBar() {
        let s = readState()
        guard let b = item.button else { return }
        if !s.on { b.image = nil; item.length = NSStatusItem.variableLength; b.title = "Warmth off"; return }
        let style = prefs.integer(forKey: "pill"), name = modeName(s.level)
        let text = (prefs.bool(forKey: "pillName") ? name + " · " : "") + "\(chip)°"
        let size: CGFloat = 11.5, font = NSFont.systemFont(ofSize: size, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        drawnDark = darkBar
        let pill = PillColours(s.level, stops: themeStops(), dark: drawnDark), colours = style == 0 ? pill.fill : tile(themeStops(), s.level)
        // Mono and Icon are template images, so macOS colours them like its own icons.
        let fg = style == 0 ? pill.fg : style == 1 && drawnDark ? .white : .black
        let title = NSAttributedString(string: text, attributes: [.font: rounded, .foregroundColor: fg])
        let mark = icon(style != 0 && iconIndex == 4 ? flatMoon : iconIndex, s.level, fg, size: style == 3 ? 16 : 14, moon: pill.moon)
        let ts = title.size(), h: CGFloat = 22, w = style == 3 ? 24 : ceil(ts.width) + 32
        let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
            if style == 3 { mark.draw(in: NSRect(x: 4, y: 3, width: 16, height: 16)); return true }
            if style == 0 { NSGradient(colors: colours)?.draw(in: NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9), angle: -35) }
            if style == 1, let cg = NSGraphicsContext.current?.cgContext {
                cg.saveGState(); cg.setLineWidth(1.8)
                cg.addPath(CGPath(roundedRect: r.insetBy(dx: 0.9, dy: 0.9), cornerWidth: 8, cornerHeight: 8, transform: nil))
                cg.replacePathWithStrokedPath(); cg.clip(); NSGradient(colors: colours)?.draw(in: r, angle: -35); cg.restoreGState()
            }
            mark.draw(in: NSRect(x: 7, y: 4, width: 14, height: 14))
            title.draw(at: NSPoint(x: 25, y: (h - ts.height) / 2)); return true
        }
        image.isTemplate = style >= 2
        b.title = ""; b.image = image; b.imagePosition = .imageOnly; item.length = w
        b.setAccessibilityLabel("Warmth \(name), chip \(chip) degrees")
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
    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseDown { closePanel(); showMenu(); return }
        panel.isVisible ? closePanel() : openPanel()
    }
    func showMenu() { item.menu = menu; item.button?.performClick(nil); item.menu = nil }
    func openPanel() {
        closePanel(); refresh(); rebuild()
        guard let b = item.button, let bw = b.window, let v = panel.contentView else { return }
        panel.appearance = look; v.layoutSubtreeIfNeeded()
        let size = v.fittingSize, bar = bw.convertToScreen(b.convert(b.bounds, to: nil))
        let area = (bw.screen ?? NSScreen.main)?.visibleFrame ?? bar
        let x = max(area.minX, min(area.maxX - size.width, bar.midX - size.width / 2))
        panel.setFrame(NSRect(x: x, y: bar.minY - size.height, width: size.width, height: size.height), display: true)
        panel.alphaValue = 0; panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; panel.animator().alphaValue = 1 }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.closePanel() }
    }
    func closePanel() {
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        if panel.isVisible { panel.orderOut(nil) }
    }

    func rebuild() {
        rebuildBar()
        let s = readState()
        dial.level = s.level; dial.on = s.on; dial.chip = Int(chip)
        dial.now = Limits(chip: s.chipMax, threads: s.threads, sims: s.sims, builds: s.builds)
        dial.schedule = week.summary(at: Date())
        for w in windows.values { w.appearance = look }
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ key: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.target = self; menu.addItem(i); return i
        }
        add("Warmth limit", #selector(toggle)).state = s.on ? .on : .off
        menu.addItem(.separator())
        for m in modes.reversed() {
            let mi = add("\(m.name)  (\(m.value))", #selector(pick(_:)))
            mi.representedObject = m.value; mi.toolTip = tip(m, dial.limits[m.value]); mi.state = (s.on && s.level == m.value) ? .on : .off
        }
        menu.addItem(.separator())
        _ = add("Now: chip \(chip)°C, thermal \(thermal)", nil)
        _ = add("Allowed: \(plural(s.threads, "thread")), \(plural(s.sims, "simulator")), \(plural(s.builds, "build"))", nil)
        menu.addItem(.separator())
        let icons = NSMenu()
        for (i, name) in iconStyles.enumerated() {
            let ii = NSMenuItem(title: name, action: #selector(setIcon(_:)), keyEquivalent: ""); ii.target = self
            let img = icon(i == 4 ? flatMoon : i, 55, .black); img.isTemplate = true
            ii.image = img; ii.representedObject = i; ii.state = iconIndex == i ? .on : .off; icons.addItem(ii)
        }
        add("Menu bar icon: \(iconStyles[iconIndex])", nil).submenu = icons
        _ = add("Resume all", #selector(resumeBuilds))
        _ = add("Settings…", #selector(openSettings), ",")
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    // ---- Actions ----
    @objc func toggle() { _ = run("warmth", [readState().on ? "off" : "on"]); rebuild() }
    @objc func resumeBuilds() { engine.resumeAll("Resume all in the menu") }
    @objc func setIcon(_ m: NSMenuItem) { prefs.set(m.representedObject as? Int ?? 4, forKey: "icon") }
    @objc func pick(_ m: NSMenuItem) { choose(m.representedObject as? Int ?? 50) }
    func choose(_ v: Int) {
        _ = run("warmth", ["set", String(v)])
        if v == 100 { startForgeClock() }
        rebuild()
    }
    func startForgeClock() { try? String(Date().timeIntervalSince1970).write(toFile: maxSinceFile, atomically: true, encoding: .utf8) }
    func checkMaxTimer() {
        let s = readState()
        guard s.on, s.level == 100 else { try? FileManager.default.removeItem(atPath: maxSinceFile); return }
        // No start time yet: Forge was set from the command line, so the clock starts now.
        guard let t = try? String(contentsOfFile: maxSinceFile, encoding: .utf8), let since = Double(t) else { startForgeClock(); return }
        let hours = forgeHours()
        guard Date().timeIntervalSince1970 - since > Double(hours) * 3600 else { return }
        choose(75)
        if !(prefs.string(forKey: "planKey") ?? "").isEmpty { prefs.set(75, forKey: "planLevel") }
        if prefs.bool(forKey: "forgeNotify") { notify("Forge ran for \(plural(hours, "hour")). Back to Build.") }
    }
    func notify(_ text: String) {
        let n = Process(); n.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        n.arguments = ["-e", "display notification \"\(text)\" with title \"Warmth\""]; try? n.run()
    }
    // Saves changed limits through the script, then reads back what it accepted.
    func saveLimits(_ new: [Int: Limits]) {
        for (n, l) in new where l != dial.limits[n] { _ = run("warmth", ["limits", "set"] + [n, l.chip, l.threads, l.sims, l.builds].map(String.init)) }
        dial.limits = readLimits(); rebuild()
    }
    func resetLimits() { _ = run("warmth", ["limits", "reset"]); dial.limits = readLimits(); rebuild() }

    // ---- Schedule ----
    var week: Week {
        get { prefs.data(forKey: "week").flatMap { try? JSONDecoder().decode(Week.self, from: $0) } ?? Week() }
        set { prefs.set(try? JSONEncoder().encode(newValue), forKey: "week"); checkPlan() }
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
        if next != s.level { choose(next); notify("Schedule: switched to \(modeName(next)).") }
    }

    // ---- Windows ----
    var windows: [String: NSWindow] = [:]
    var look: NSAppearance? { [nil, NSAppearance(named: .darkAqua), NSAppearance(named: .aqua)][max(0, min(2, prefs.integer(forKey: "appearance")))] }
    func show<V: View>(_ title: String, _ view: V) {
        closePanel()
        let w = windows[title] ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = title; w.styleMask = [.titled, .closable, .miniaturizable]; w.isReleasedWhenClosed = false; w.center(); windows[title] = w; return w
        }()
        w.appearance = look; NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
    @objc func openSettings() { show("Warmth Settings", SettingsView(app: self)) }
    func openLimits() { dial.limits = readLimits(); show("Level Limits", LimitsView(dial: dial, app: self)) }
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
    LinearGradient(colors: tile(themeStops(theme), level).map { Color(nsColor: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
}
struct Tile: View {
    let level: Int, size: CGFloat
    var grey = false, picked = false     // grey: no theme colour, for the Spotlight and Graphite looks
    @AppStorage("theme") private var theme = 0
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if grey {
            // The picked grey tile is solid, so it still stands out without colour.
            let mark: NSColor = (scheme == .dark) == picked ? .black : .white
            Image(nsImage: icon(flatMoon, level, mark, size: size * 0.54))
                .frame(width: size, height: size).background(.primary.opacity(picked ? 0.9 : 0.14), in: .rect(cornerRadius: size * 0.3))
        } else {
            Image(nsImage: icon(flatMoon, level, ink(onAll: tile(themeStops(theme), level)), size: size * 0.54))
                .frame(width: size, height: size).background(gradient(theme, level), in: .rect(cornerRadius: size * 0.3))
        }
    }
}

struct SettingsView: View {
    let app: App
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("detail") private var detail = 0
    @AppStorage("panelLook") private var panelLook = 0
    @AppStorage("pill") private var pill = 0
    @AppStorage("theme") private var theme = 0
    @AppStorage("pillName") private var pillName = false
    @AppStorage("forgeNotify") private var forgeNotify = true
    @AppStorage("forgeHours") private var forgeHours = 2
    @AppStorage("safetyActions") private var safetyActions = false
    @State private var login = false
    static let loginFile = home + "/Library/LaunchAgents/local.warmthmenu.plist"
    func choice(_ title: String, _ names: [String], _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }.pickerStyle(.segmented)
    }
    var body: some View {
        Form {
            Section {
                Toggle("Start at login", isOn: Binding(get: { login }, set: {
                    _ = run("install-login-item.sh", $0 ? [] : ["--off"]); login = FileManager.default.fileExists(atPath: Self.loginFile)
                }))
                choice("Appearance", ["Default", "Dark", "Light"], $appearance)
            }
            Section("Pop-up and menu bar") {
                choice("Panel look", lookNames, $panelLook)
                choice("Panel detail", detailNames, $detail)
                choice("Menu bar pill", pillNames, $pill)
                choice("Colours", themes.map(\.name), $theme)
                Toggle("Show mode name in the menu bar", isOn: $pillName).disabled(pill == 3)
            }
            Section {
                Toggle("Safety actions", isOn: $safetyActions).onChange(of: safetyActions) { _, on in if !on { app.engine.resumeAll("safety actions switched off") } }
            } footer: {
                Text("Over the limit for a minute: extra simulators shut down. 5°C over: all simulators shut down and builds get low priority. Danger: builds pause for up to 90 seconds, then go on. Pausing also needs the watchdog: ./install-login-item.sh --watchdog")
            }
            Section("Forge") {
                Toggle("Notify when Forge ends", isOn: $forgeNotify)
                Picker("Forge never longer than", selection: $forgeHours) { ForEach([1, 2, 4], id: \.self) { Text(plural($0, "hour")).tag($0) } }.pickerStyle(.segmented)
            }
            Section {
                LabeledContent("Level limits") { Button("Edit…") { app.openLimits() } }
                LabeledContent("Schedule") { Button("Edit…") { app.openSchedule() } }
            }
        }
        .formStyle(.grouped).frame(width: 500).fixedSize(horizontal: false, vertical: true)
        .onAppear { login = FileManager.default.fileExists(atPath: Self.loginFile) }
    }
}

struct LimitsView: View {
    @ObservedObject var dial: Dial
    let app: App
    @AppStorage("theme") private var theme = 0
    @State private var draft: [Int: Limits] = [:]
    @State private var asking = false
    func bind(_ n: Int) -> Binding<Limits> { Binding(get: { draft[n] ?? Limits(chip: 40) }, set: { draft[n] = $0 }) }
    func count(_ what: String, _ mode: String, _ v: Binding<Int>) -> some View {
        Stepper(value: v, in: 1...16) { Text("\(v.wrappedValue)").monospacedDigit().frame(width: 20, alignment: .trailing) }
            .accessibilityLabel("\(mode), \(what)").accessibilityValue("\(v.wrappedValue)")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Drag to change the chip limit of each level. The safe maximum is 90°C.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Level"); Text("Chip limit"); Text(""); Text("Threads"); Text("Simulators"); Text("Builds")
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(modes, id: \.value) { m in
                    let l = bind(m.value)
                    GridRow {
                        HStack(spacing: 9) { Tile(level: m.value, size: 30); Text(m.name).fontWeight(.semibold) }
                        Slider(value: Binding(get: { Double(l.wrappedValue.chip) }, set: { l.wrappedValue.chip = Int($0.rounded()) }), in: 40...90)
                            .tint(Color(nsColor: tile(themeStops(theme), m.value)[0])).frame(width: 210)
                            .accessibilityLabel("\(m.name) chip limit").accessibilityValue("\(l.wrappedValue.chip) degrees")
                        Text("\(l.wrappedValue.chip)°C").monospacedDigit().frame(width: 44, alignment: .trailing)
                        count("threads", m.name, l.threads); count("simulators", m.name, l.sims); count("builds", m.name, l.builds)
                    }
                }
            }
            HStack {
                Text("Saved as you change them.").font(.caption).foregroundStyle(.secondary)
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
            Button("Reset", role: .destructive) { app.resetLimits(); draft = dial.limits }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your own numbers for all six levels are removed.") }
    }
}

struct ScheduleView: View {
    let app: App
    @AppStorage("theme") private var theme = 0
    @State private var week = Week()
    @State private var selected: UUID?
    @State private var days: Set<Int> = [2, 3, 4, 5, 6]
    @State private var start = 9 * 60
    @State private var end = 17 * 60
    @State private var level = 55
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
                                .foregroundStyle(Color(nsColor: ink(onAll: tile(themeStops(theme), b.level))))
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
            Text("Click a block to change or delete it. A new block replaces what is under it. The schedule runs only while the warmth limit is on.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 680).fixedSize(horizontal: false, vertical: true)
        .onAppear { week = app.week }
        .onChange(of: week) { _, new in if new != app.week { app.week = new } }
    }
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
    @Published var limits: [Int: Limits] = [:]   // limits of all six levels
    @Published var schedule = ""
}

// The pop-up: one strip of levels on smoked glass. Detailed, Simple or Compact (Settings, Panel detail).
struct DialView: View {
    @ObservedObject var dial: Dial
    let app: App
    @AppStorage("theme") private var theme = 0
    @AppStorage("detail") private var detail = 0
    @AppStorage("panelLook") private var panelLook = 0   // 0 Vivid, 1 Spotlight, 2 Graphite
    @Environment(\.colorScheme) private var scheme
    var name: String { dial.on ? modeName(dial.level) : "Off" }
    var over: Bool { dial.on && (dial.chip ?? 0) > dial.now.chip }
    var power: some View {
        Toggle("Warmth limit", isOn: Binding(get: { dial.on }, set: { _ in app.toggle() })).toggleStyle(.switch).tint(.green).labelsHidden()
    }
    var strip: some View {
        HStack(spacing: 0) {
            ForEach(modes, id: \.value) { m in
                let picked = dial.on && dial.level == m.value
                Button { app.choose(m.value) } label: {
                    VStack(spacing: 5) {
                        Tile(level: m.value, size: 42, grey: panelLook == 2 || (panelLook == 1 && !picked), picked: picked).overlay(RoundedRectangle(cornerRadius: 15).stroke(.primary, lineWidth: picked ? 2 : 0).padding(-2))
                        Text(m.name).font(.system(size: 11, weight: picked ? .bold : .medium, design: .rounded))
                    }.contentShape(.rect)
                }.buttonStyle(.plain).help(tip(m, dial.limits[m.value])).accessibilityLabel(m.name).accessibilityAddTraits(picked ? .isSelected : [])
                if m.value != modes.last?.value { Spacer(minLength: 0) }
            }
        }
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
    var body: some View {
        VStack(spacing: 12) {
            if detail == 2 {
                HStack(spacing: 10) {
                    Text(name).font(.system(size: 15, weight: .bold, design: .rounded))
                    Spacer()
                    Text("\(dial.chip.map(String.init) ?? "?")° / \(dial.now.chip)°").font(.system(size: 13, weight: over ? .bold : .medium)).monospacedDigit()
                    power
                }
                strip
                heatBar(6)
            } else {
                HStack { Text("Warmth").font(.system(size: 16, weight: .bold, design: .rounded)); Spacer(); power }
                strip
                HStack(spacing: 5) {
                    Text(name).fontWeight(.bold)
                    if dial.on { Text("up to \(dial.now.chip)°C").foregroundStyle(.primary.opacity(0.75)) }
                }.font(.system(size: 14, design: .rounded))
                if detail == 0 {
                    HStack(spacing: 6) {
                        ForEach([plural(dial.now.threads, "thread"), plural(dial.now.sims, "simulator"), plural(dial.now.builds, "build")], id: \.self) {
                            Text($0).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 30).background(.primary.opacity(0.1), in: .rect(cornerRadius: 11))
                        }
                    }.opacity(dial.on ? 1 : 0.4)
                }
                VStack(spacing: 6) {
                    HStack {
                        Text("Chip now \(dial.chip.map(String.init) ?? "?")°C"); Spacer()
                        Text(over ? "over the limit, \(dial.now.chip)°C" : "limit \(dial.now.chip)°C").fontWeight(over ? .bold : .medium)
                    }.font(.system(size: 12, weight: .medium)).monospacedDigit()
                    heatBar(10)
                }
                if detail == 1 {
                    Button { app.openSchedule() } label: {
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
        VStack(spacing: 12) { d.strip; d.heatBar(10) }.padding(16).frame(width: 340).background(Color(white: 0.16))
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
prefs.register(defaults: defaultPrefs)
// Debug: `WarmthMenu --sheet out.png` draws every icon style in every mode, with `--dark-bar` as on a dark menu bar. No menu bar item, nothing changes.
let sheetTheme = max(0, min(themes.count - 1, UserDefaults.standard.integer(forKey: "theme")))
func drawSheet(_ path: String) {
    let cw: CGFloat = 78, rh: CGFloat = 34, left: CGFloat = 84, top: CGFloat = 30
    let w = left + cw * CGFloat(modes.count) + 10, h = top + rh * CGFloat(iconStyles.count) + 10, k: CGFloat = 3
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * k), pixelsHigh: Int(h * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    rep.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    hex(0x1c1c22).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    func put(_ t: String, _ x: CGFloat, _ y: CGFloat, _ c: NSColor) { (t as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold), .foregroundColor: c]) }
    for (j, m) in modes.enumerated() { put(m.name, left + cw * CGFloat(j) + 6, h - 24, .lightGray) }
    for (i, n) in iconStyles.enumerated() {
        let y = h - top - rh * CGFloat(i + 1) + 6
        put(n, 14, y + 4, .white)
        for (j, m) in modes.enumerated() {
            let pc = PillColours(m.value, stops: themes[sheetTheme].stops, dark: CommandLine.arguments.contains("--dark-bar")), cs = pc.fill, fg = pc.fg, x = left + cw * CGFloat(j)
            NSGradient(colors: cs)?.draw(in: NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 52, height: 22), xRadius: 9, yRadius: 9), angle: -35)
            icon(i, m.value, fg, moon: pc.moon).draw(in: NSRect(x: x + 6, y: y + 4, width: 14, height: 14)); put("56°", x + 23, y + 4, fg)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--sheet" { drawSheet(CommandLine.arguments[2]); exit(0) }
// Debug: `WarmthMenu --test-plan` checks the schedule rules and quits.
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
        ("summary: next block", w.summary(at: d(13, 12, 0), cal).hasPrefix("Sleep at")),
        ("summary: next week", w.summary(at: d(18, 18, 0), cal).hasPrefix("Sleep Sun")),
        ("end at midnight", { var m = Week(); m.add(days: [7], start: 1320, end: 0, level: 15); return m.blocks.count == 1 && m.blocks[0].end == 1440 }())]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// Debug: `WarmthMenu --test-safety` checks the safety rules and quits.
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
        ("sleep starts again", play(n(97, 6), "serious", every: 40).allSatisfy { $0 == .ok }),
        ("limit off: no warm or hot", play(n(90, 12), limit: nil).allSatisfy { $0 == .ok }),
        ("limit off: danger still counts", play(n(97, 3), "serious", limit: nil).last == .danger),
        ("cools down to ok", play(n(75, 8) + n(60, 1)).last == .ok)]
    for c in checks { print(c.1 ? "ok  " : "FAIL", c.0) }
    exit(checks.allSatisfy(\.1) ? 0 : 1)
}
// A fake temperature must never reach the real status file or real builds.
if fakeTemp != nil, home == getpwuid(getuid()).map({ String(cString: $0.pointee.pw_dir) }) { print("WARMTH_FAKE_TEMP needs its own HOME"); exit(2) }
let delegate = App()
// Debug: `WarmthMenu --tips` prints the hover tips on the real menu items and quits.
if CommandLine.arguments.contains("--tips") {
    delegate.dial.limits = readLimits(); delegate.rebuild()
    for i in delegate.menu.items where i.toolTip != nil { print("\(i.title): \(i.toolTip!)") }
    exit(0)
}
// Debug: `WarmthMenu --panel out.png -panelLook 1` draws the level strip in dark mode and quits (glass cannot be drawn to a file).
if let i = CommandLine.arguments.firstIndex(of: "--panel"), i + 1 < CommandLine.arguments.count {
    delegate.dial.level = 55; delegate.dial.on = true; delegate.dial.chip = 61; delegate.dial.now = Limits(chip: 68, threads: 3, sims: 2, builds: 1)
    MainActor.assumeIsolated {
        let r = ImageRenderer(content: PanelSample(dial: delegate.dial, app: delegate).environment(\.colorScheme, .dark)); r.scale = 2
        if let t = r.nsImage?.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    }
    exit(0)
}
app.delegate = delegate
// Debug: `WarmthMenu --open` shows the pop-up right away.
if CommandLine.arguments.contains("--open") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { delegate.openPanel() } }
for (flag, open) in ["--settings": delegate.openSettings, "--limits": delegate.openLimits, "--schedule": delegate.openSchedule] where CommandLine.arguments.contains(flag) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { open() }
}
app.run()
