// Menu bar warmth dial (not part of Nook). Calls the `warmth` script so all rules stay in one place.
// Build: swiftc -O WarmthMenu.swift -o WarmthMenu    Run: ./WarmthMenu &
import Cocoa
import CoreGraphics
import SwiftUI

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().path
let home = NSHomeDirectory()
let levelFile = home + "/.nook-warmth-level"
let standbyFile = home + "/.nook-warmth-standby"      // lines: prevLevel, prevScreen, prevKeys, startEpoch, endEpoch
let scheduleFile = home + "/.nook-warmth-schedule"     // lines: enabled, startHour, startMinute, hours
let lastEndFile = home + "/.nook-warmth-last-end"       // epoch when Sleep last ended, for any reason
let maxSinceFile = home + "/.nook-warmth-max-since"
let maxSeconds: TimeInterval = 2 * 3600
let standbyLevel = 5

struct Mode { let name: String; let value: Int; let tip: String }
let modes: [Mode] = [
    Mode(name: "Sleep", value: 5, tip: "Night mode. Screen and keyboard light go to 0, chip up to 43°C, one light job. Press any key or click to wake. Ends by itself at the end time you set."),
    Mode(name: "Hush", value: 15, tip: "Almost silent and cool. Chip up to 48°C. One job at a time. Fine all day."),
    Mode(name: "Lap", value: 35, tip: "Case stays comfortable on your legs. Chip up to 58°C. One simulator and one build."),
    Mode(name: "Design", value: 55, tip: "Steady work with 2 simulators. Chip up to 68°C. Fine all day, fans mostly quiet."),
    Mode(name: "Build", value: 75, tip: "Good speed for a full work day. Chip up to 78°C. Fine for 8 hours at a desk. Fans audible."),
    Mode(name: "Forge", value: 100, tip: "Fastest builds and tests: several jobs at once, no waiting. Chip up to 90°C, fans loud, case hot. Use for up to 2 hours, then rest at Build for 30 minutes. Switches back to Build by itself after 2 hours. Never on your lap. Long daily use wears the battery faster.")
]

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

// Three colours around the level's own place on the theme, so every level has its own gradient.
func drift(_ stops: [NSColor], _ level: Int) -> [NSColor] {
    let lo = Int(Double(max(0, min(100, level))) * 0.6)
    return [colour(stops, lo), colour(stops, lo + 20), colour(stops, lo + 40)]
}
// White or dark text: whichever reads better on the worst part of the gradient.
func ink(onAll cs: [NSColor]) -> NSColor { cs.contains { ink(on: $0) != .white } ? NSColor.black.withAlphaComponent(0.85) : .white }

// Dark text on light pills (yellow, lime, light orange), white on dark ones. WCAG relative luminance.
func ink(on c: NSColor) -> NSColor {
    guard let s = c.usingColorSpace(.sRGB) else { return .white }
    func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let l = 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
    return l > 0.3 ? NSColor.black.withAlphaComponent(0.85) : .white
}

// Icon styles, all drawn in a 14 pt box. Each one fills up as the warmth number rises.
let iconStyles = ["Circle", "Arc", "Ripple", "Tide", "Moon", "Sun", "Orbit", "Pie"]
func icon(_ style: Int, _ level: Int, _ ink: NSColor, size: CGFloat = 14) -> NSImage {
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
            hex(0x15121c).setFill(); circle(6.8).fill(); hex(0xfff6dc).setFill()
            let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 6.2, startAngle: -90, endAngle: 90)
            let lit = 0.06 + 0.87 * f, k = 6.2 * (1 - 2 * lit), h: CGFloat = 0.5523
            p.curve(to: NSPoint(x: 7 + k, y: 7), controlPoint1: NSPoint(x: 7 + k * h, y: 13.2), controlPoint2: NSPoint(x: 7 + k, y: 7 + 6.2 * h))
            p.curve(to: NSPoint(x: 7, y: 0.8), controlPoint1: NSPoint(x: 7 + k, y: 7 - 6.2 * h), controlPoint2: NSPoint(x: 7 + k * h, y: 0.8))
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

// ---- Brightness (private Apple calls, may break after a macOS update) ----
enum Brightness {
    static let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    static func screen() -> Float? {
        guard let h = ds, let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        typealias F = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        var v: Float = 0
        return unsafeBitCast(s, to: F.self)(CGMainDisplayID(), &v) == 0 ? v : nil
    }
    static func setScreen(_ v: Float) -> Bool {
        guard let h = ds, let s = dlsym(h, "DisplayServicesSetBrightness") else { return false }
        typealias F = @convention(c) (UInt32, Float) -> Int32
        return unsafeBitCast(s, to: F.self)(CGMainDisplayID(), v) == 0
    }
    static var kb: AnyObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString("KBCBrightnessClient") as? NSObject.Type)?.init()
            ?? (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
    }()
    static func keys() -> Float? {
        guard let c = kb else { return nil }
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        guard c.responds(to: sel), let imp = c.method(for: sel) else { return nil }
        typealias F = @convention(c) (AnyObject, Selector, UInt64) -> Float
        return unsafeBitCast(imp, to: F.self)(c, sel, 1)
    }
    static func setKeys(_ v: Float) -> Bool {
        guard let c = kb else { return false }
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard c.responds(to: sel), let imp = c.method(for: sel) else { return false }
        typealias F = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        return unsafeBitCast(imp, to: F.self)(c, sel, v, 1)
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var chip = "?", thermal = "unknown"
    var showName: Bool { get { UserDefaults.standard.object(forKey: "showName") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "showName") } }
    var compact: Bool { get { UserDefaults.standard.object(forKey: "compact") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "compact") } }
    var iconIndex: Int { get { max(0, min(iconStyles.count - 1, UserDefaults.standard.integer(forKey: "icon"))) } set { UserDefaults.standard.set(newValue, forKey: "icon") } }
    var themeIndex: Int { get { UserDefaults.standard.integer(forKey: "theme") } set { UserDefaults.standard.set(newValue, forKey: "theme") } }
    var inStandby: Bool { FileManager.default.fileExists(atPath: standbyFile) }
    var brightnessNote = ""

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        refresh()
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watchWake() }
    }
    func menuWillOpen(_ m: NSMenu) { refresh() }

    func tick() { refresh(); checkMaxTimer(); checkSchedule(); checkStandbyEnd() }
    func refresh() {
        DispatchQueue.global().async {
            var c = "?", t = "unknown"
            for line in run("sensors", []).split(separator: "\n") {
                let f = line.split(separator: " ")
                if f.count >= 2 && f[0] == "chip" { c = String(f[1]) }
                if f.count >= 2 && f[0] == "thermal" { t = String(f[1]) }
            }
            DispatchQueue.main.async { self.chip = c; self.thermal = t; self.rebuild() }
        }
    }

    // ---- Bar item: coloured pill with an icon that grows with warmth ----
    func rebuildBar() {
        let s = readState()
        guard let b = item.button else { return }
        let stops = themes[min(themeIndex, themes.count - 1)].stops
        b.wantsLayer = true
        if !s.on {
            b.image = nil; b.layer?.backgroundColor = NSColor.clear.cgColor
            item.length = NSStatusItem.variableLength; b.title = "Warmth off"; return
        }
        let mode = modes.first { $0.value == s.level }
        var text = ""
        if !compact, showName, let m = mode { text += m.name + " · " }
        else if !compact, showName { text += "\(s.level) · " }
        text += "\(chip)°"
        let size: CGFloat = 11.5
        let font = NSFont.systemFont(ofSize: size, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        let colours = drift(stops, s.level), fg = ink(onAll: colours)
        let title = NSAttributedString(string: text, attributes: [.font: rounded, .foregroundColor: fg])
        let ts = title.size(), w = ceil(ts.width) + 14 + 18, h: CGFloat = 22, mark = icon(iconIndex, s.level, fg)
        let pill = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
            NSGradient(colors: colours)?.draw(in: NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9), angle: -35)
            mark.draw(in: NSRect(x: 7, y: 4, width: 14, height: 14))
            title.draw(at: NSPoint(x: 25, y: (h - ts.height) / 2)); return true
        }
        b.layer?.backgroundColor = NSColor.clear.cgColor
        b.title = ""; b.image = pill; b.imagePosition = .imageOnly; item.length = w
        b.setAccessibilityLabel("Warmth \(mode?.name ?? String(s.level)), chip \(chip) degrees")
    }

    // ---- Glass pop-up: left click. The full menu stays on right click and on the … button. ----
    let dial = Dial()
    lazy var panel: GlassPanel = {
        let p = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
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
        refresh(); rebuild()
        guard let b = item.button, let bw = b.window, let v = panel.contentView else { return }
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
        let s = readState(), sch = schedule()
        dial.level = s.level; dial.on = s.on; dial.chip = chip; dial.limit = s.chipMax; dial.theme = min(themeIndex, themes.count - 1)
        dial.icon = iconIndex; dial.sleepOn = sch.on; dial.sleepAt = String(format: "%02d:%02d", sch.h, sch.m)
        dial.allowed = "\(s.sims) simulator\(s.sims == 1 ? "" : "s"), \(s.builds) build\(s.builds == 1 ? "" : "s")"
        menu.removeAllItems()
        let t = NSMenuItem(title: "Warmth limit", action: #selector(toggle), keyEquivalent: ""); t.target = self
        t.state = s.on ? .on : .off; menu.addItem(t)
        menu.addItem(.separator())
        for m in modes.reversed() {
            let mi = NSMenuItem(title: "\(m.name)  (\(m.value))", action: #selector(pick(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = m.value; mi.toolTip = m.tip
            mi.state = (s.on && s.level == m.value && (m.value != standbyLevel || inStandby)) ? .on : .off
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        // Sleep schedule
        let sc = schedule()
        let sm = NSMenu()
        let en = NSMenuItem(title: "Start automatically", action: #selector(toggleSchedule), keyEquivalent: ""); en.target = self; en.state = sc.on ? .on : .off; sm.addItem(en)
        for (label, h, mn) in [("21:00", 21, 0), ("22:00", 22, 0), ("23:00", 23, 0), ("00:00", 0, 0), ("01:00", 1, 0)] {
            let i = NSMenuItem(title: "Starts at " + label, action: #selector(setStart(_:)), keyEquivalent: ""); i.target = self
            i.representedObject = [h, mn]; i.state = (sc.h == h && sc.m == mn) ? .on : .off; sm.addItem(i)
        }
        sm.addItem(.separator())
        for hrs in [6, 7, 8, 9, 10] {
            let i = NSMenuItem(title: "Lasts \(hrs) hours", action: #selector(setHours(_:)), keyEquivalent: ""); i.target = self
            i.representedObject = hrs; i.state = sc.hours == hrs ? .on : .off; sm.addItem(i)
        }
        let sched = NSMenuItem(title: "Sleep schedule: \(sc.on ? String(format: "%02d:%02d, %d h", sc.h, sc.m, sc.hours) : "off")", action: nil, keyEquivalent: "")
        sched.submenu = sm; menu.addItem(sched)
        if inStandby {
            let off = NSMenuItem(title: "Turn off Sleep now", action: #selector(endStandby), keyEquivalent: ""); off.target = self; menu.addItem(off)
        }
        // Look
        let look = NSMenu()
        let cp = NSMenuItem(title: "Compact pill", action: #selector(toggleCompact), keyEquivalent: ""); cp.target = self; cp.state = compact ? .on : .off
        cp.toolTip = "Only the icon and the temperature."; look.addItem(cp)
        // Greyed out while Compact is on, because the name is hidden then.
        let nm = NSMenuItem(title: "Show mode name", action: compact ? nil : #selector(toggleName), keyEquivalent: ""); nm.target = self; nm.state = showName ? .on : .off; look.addItem(nm)
        look.addItem(.separator())
        for (i, th) in themes.enumerated() {
            let ti = NSMenuItem(title: th.name, action: #selector(setTheme(_:)), keyEquivalent: ""); ti.target = self
            ti.representedObject = i; ti.state = themeIndex == i ? .on : .off; look.addItem(ti)
        }
        look.addItem(.separator())
        let icons = NSMenu()
        for (i, name) in iconStyles.enumerated() {
            let ii = NSMenuItem(title: name, action: #selector(setIcon(_:)), keyEquivalent: ""); ii.target = self
            let img = icon(i, 55, .black); img.isTemplate = true
            ii.image = img; ii.representedObject = i; ii.state = iconIndex == i ? .on : .off; icons.addItem(ii)
        }
        let ic = NSMenuItem(title: "Icon: \(iconStyles[iconIndex])", action: nil, keyEquivalent: ""); ic.submenu = icons; look.addItem(ic)
        let lk = NSMenuItem(title: "Look", action: nil, keyEquivalent: ""); lk.submenu = look; menu.addItem(lk)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Now: chip \(chip)°C, thermal \(thermal)", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Allowed: \(s.threads) threads, \(s.sims) simulators, \(s.builds) builds", action: nil, keyEquivalent: ""))
        if !brightnessNote.isEmpty { menu.addItem(NSMenuItem(title: brightnessNote, action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    // ---- Actions ----
    @objc func toggle() { _ = run("warmth", [readState().on ? "off" : "on"]); rebuild() }
    @objc func toggleName() { showName.toggle(); rebuild() }
    @objc func toggleCompact() { compact.toggle(); rebuild() }
    @objc func setIcon(_ m: NSMenuItem) { iconIndex = m.representedObject as? Int ?? 0; rebuild() }
    @objc func setTheme(_ m: NSMenuItem) { themeIndex = m.representedObject as? Int ?? 0; rebuild() }
    @objc func pick(_ m: NSMenuItem) { choose(m.representedObject as? Int ?? 50) }
    func choose(_ v: Int) {
        if v == standbyLevel { startStandby(hours: schedule().hours); return }
        if inStandby { endStandby() }
        _ = run("warmth", ["set", String(v)])
        if v == 100 { try? String(Date().timeIntervalSince1970).write(toFile: maxSinceFile, atomically: true, encoding: .utf8) }
        rebuild()
    }
    func checkMaxTimer() {
        let s = readState()
        guard s.on, s.level == 100, let t = try? String(contentsOfFile: maxSinceFile, encoding: .utf8), let since = Double(t) else { return }
        if Date().timeIntervalSince1970 - since > maxSeconds {
            _ = run("warmth", ["set", "75"]); notify("Forge ran for 2 hours. Back to Build.")
        }
    }
    func notify(_ text: String) {
        let n = Process(); n.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        n.arguments = ["-e", "display notification \"\(text)\" with title \"Warmth\""]; try? n.run()
    }

    // ---- Sleep (standby) ----
    func schedule() -> (on: Bool, h: Int, m: Int, hours: Int) {
        let l = lines(scheduleFile).compactMap { Int($0) }
        return l.count == 4 ? (l[0] == 1, l[1], l[2], l[3]) : (false, 23, 0, 8)
    }
    func saveSchedule(_ on: Bool, _ h: Int, _ m: Int, _ hours: Int) {
        try? "\(on ? 1 : 0)\n\(h)\n\(m)\n\(hours)\n".write(toFile: scheduleFile, atomically: true, encoding: .utf8)
    }
    @objc func toggleSchedule() { let s = schedule(); saveSchedule(!s.on, s.h, s.m, s.hours); rebuild() }
    @objc func setStart(_ m: NSMenuItem) { let a = m.representedObject as? [Int] ?? [23, 0]; let s = schedule(); saveSchedule(s.on, a[0], a[1], s.hours); rebuild() }
    @objc func setHours(_ m: NSMenuItem) { let s = schedule(); saveSchedule(s.on, s.h, s.m, m.representedObject as? Int ?? 8); rebuild() }

    func startStandby(hours: Int) {
        if inStandby { return }
        let s = readState()
        let screen = Brightness.screen() ?? -1, keys = Brightness.keys() ?? -1
        let now = Date().timeIntervalSince1970
        let end = now + Double(min(hours, 12)) * 3600
        let prev = (s.on && s.level != standbyLevel) ? s.level : 55
        try? "\(prev)\n\(screen)\n\(keys)\n\(now)\n\(end)\n".write(toFile: standbyFile, atomically: true, encoding: .utf8)
        _ = run("warmth", ["set", String(standbyLevel)])
        let okScreen = Brightness.setScreen(0), okKeys = Brightness.setKeys(0)
        brightnessNote = (okScreen && okKeys) ? "" : "Sleep: could not dim " + [okScreen ? nil : "screen", okKeys ? nil : "keyboard"].compactMap { $0 }.joined(separator: " and ")
        rebuild()
    }
    @objc func endStandby() {
        try? "\(Date().timeIntervalSince1970)\n".write(toFile: lastEndFile, atomically: true, encoding: .utf8)
        let l = lines(standbyFile)
        guard l.count >= 5 else { try? FileManager.default.removeItem(atPath: standbyFile); return }
        let prev = Int(l[0]) ?? 55, screen = Float(l[1]) ?? -1, keys = Float(l[2]) ?? -1
        try? FileManager.default.removeItem(atPath: standbyFile)
        _ = Brightness.setScreen(screen >= 0 ? screen : 0.5)
        if keys >= 0 { _ = Brightness.setKeys(keys) }
        _ = run("warmth", ["set", String(prev)])
        brightnessNote = ""
        rebuild()
    }
    func checkStandbyEnd() {
        let l = lines(standbyFile)
        if l.count >= 5, let end = Double(l[4]), Date().timeIntervalSince1970 > end { endStandby() }
    }
    func checkSchedule() {
        let s = schedule()
        guard s.on, !inStandby else { return }
        let now = Date()
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let nowMin = (c.hour ?? 0) * 60 + (c.minute ?? 0), startMin = s.h * 60 + s.m
        // Start only in the first 2 minutes after the start time.
        guard nowMin >= startMin && nowMin < startMin + 2 else { return }
        // If Sleep already ended since this start time, the user woke it: do not start it again.
        guard let start = Calendar.current.date(bySettingHour: s.h, minute: s.m, second: 0, of: now) else { return }
        if let last = lines(lastEndFile).first.flatMap({ Double($0) }), last >= start.timeIntervalSince1970 { return }
        startStandby(hours: s.hours)
    }
    // Any key press or click ends Sleep. Mouse movement does not count.
    var wakeArmedAt = Date.distantFuture
    func watchWake() {
        guard inStandby else { wakeArmedAt = .distantFuture; return }
        if wakeArmedAt == .distantFuture { wakeArmedAt = Date().addingTimeInterval(2) }  // ignore input right at start
        guard Date() > wakeArmedAt else { return }
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        for t in types where CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: t) < 0.6 { endStandby(); return }
    }
}

final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? App)?.closePanel() }   // Esc
}

final class Dial: ObservableObject {
    @Published var level = 50
    @Published var on = false
    @Published var chip = "?"
    @Published var limit = 65
    @Published var theme = 0
    @Published var icon = 0
    @Published var sleepOn = false
    @Published var sleepAt = "23:00"
    @Published var allowed = ""
}

struct DialView: View {
    @ObservedObject var dial: Dial
    let app: App
    static let effort = ["Sleep": "Night mode, one light job", "Hush": "Almost silent, one job at a time", "Lap": "Comfortable on your legs",
                         "Design": "Steady work, fans mostly quiet", "Build": "Fast, fans audible", "Forge": "Fastest, fans loud, 2 hours at most"]
    func gradient(_ theme: Int, _ level: Int) -> LinearGradient {
        LinearGradient(colors: drift(themes[theme].stops, level).map { Color(nsColor: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    func mark(_ level: Int, _ size: CGFloat) -> Image {
        Image(nsImage: icon(dial.icon, level, ink(onAll: drift(themes[dial.theme].stops, level)), size: size))
    }
    var mode: Mode? { modes.first { $0.value == dial.level } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                mark(dial.level, 30).frame(width: 52, height: 52).background(gradient(dial.theme, dial.level), in: .rect(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 1) {
                    Text(dial.on ? (mode?.name ?? "Level \(dial.level)") : "Off").font(.system(size: 19, weight: .bold, design: .rounded))
                    Text("Chip \(dial.chip)° · limit \(dial.limit)°").font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.8))
                }
                Spacer()
                Toggle("Warmth limit", isOn: Binding(get: { dial.on }, set: { _ in app.toggle() })).toggleStyle(.switch).labelsHidden()
            }
            HStack(spacing: 8) {
                ForEach(modes, id: \.value) { m in
                    let picked = dial.on && dial.level == m.value
                    Button { if m.value == standbyLevel { app.closePanel() }; app.choose(m.value) } label: {
                        VStack(spacing: 5) {
                            mark(m.value, 24).frame(width: 46, height: 46).background(gradient(dial.theme, m.value), in: .circle)
                                .overlay(Circle().strokeBorder(.white, lineWidth: picked ? 2.5 : 0))
                            Text(m.name).font(.system(size: 11, weight: picked ? .bold : .medium, design: .rounded))
                        }.contentShape(.rect)
                    }.buttonStyle(.plain).help(m.tip).accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            Text("\(mode.flatMap { Self.effort[$0.name] } ?? "Custom level"). \(dial.allowed).").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.8))
            Divider()
            HStack(spacing: 8) {
                ForEach(themes.indices, id: \.self) { i in
                    Button { app.themeIndex = i; app.rebuild() } label: {
                        Text(themes[i].name).font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(nsColor: ink(onAll: drift(themes[i].stops, 55)))).frame(maxWidth: .infinity, minHeight: 28)
                            .background(gradient(i, 55), in: .capsule).overlay(Capsule().strokeBorder(.white, lineWidth: dial.theme == i ? 2 : 0))
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Toggle(isOn: Binding(get: { dial.sleepOn }, set: { _ in app.toggleSchedule() })) {
                    Text("Sleep at \(dial.sleepAt)").font(.system(size: 12, weight: .medium))
                }.toggleStyle(.switch).controlSize(.mini)
                Spacer()
                Button { app.closePanel(); app.showMenu() } label: { Image(systemName: "ellipsis.circle").font(.system(size: 16)) }
                    .buttonStyle(.plain).help("All settings").accessibilityLabel("All settings")
            }
        }
        .padding(18).frame(width: 356)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(8)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// Debug: `WarmthMenu --sheet out.png` draws every icon style in every mode. No menu bar item, nothing changes.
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
            let cs = drift(themes[sheetTheme].stops, m.value), fg = ink(onAll: cs), x = left + cw * CGFloat(j)
            NSGradient(colors: cs)?.draw(in: NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 52, height: 22), xRadius: 9, yRadius: 9), angle: -35)
            icon(i, m.value, fg).draw(in: NSRect(x: x + 6, y: y + 4, width: 14, height: 14)); put("56°", x + 23, y + 4, fg)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--sheet" { drawSheet(CommandLine.arguments[2]); exit(0) }
let delegate = App()
// Debug: `WarmthMenu --tips` prints the hover tips on the real menu items and quits.
if CommandLine.arguments.contains("--tips") {
    delegate.rebuild()
    for i in delegate.menu.items where i.toolTip != nil { print("\(i.title): \(i.toolTip!)") }
    exit(0)
}
app.delegate = delegate
// Debug: `WarmthMenu --open` shows the pop-up right away.
if CommandLine.arguments.contains("--open") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { delegate.openPanel() } }
app.run()
