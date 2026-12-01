// Orb Crew — the five design agents as floating desktop mascots.
// Each agent is a transparent, always-on-top panel rendering mascot.html.
// Drag to move, click to poke, right-click for options. A menu bar icon controls size, layout and visibility.
//
// Activity: anything can set a mascot's state by writing one word to
//   ~/Library/Application Support/OrbCrew/status/<agent-id-or-alias>
// (see `orbcrew` CLI and orbcrew-hook.py for Claude Code). States:
//   dormindo · acordado · pensando · trabalhando · esperando · concluido

import Cocoa
import WebKit

let agentOrder = ["lead", "ux", "ui", "eng", "rev"]
let baseSize = NSSize(width: 150, height: 150)
let ateliePage = "https://vinicioscervantes.github.io/design-agents/mascots/#agentes"
let states = ["dormindo", "acordado", "pensando", "trabalhando", "esperando", "concluido"]
let stateLabels = ["dormindo": "Dormindo", "acordado": "Acordado", "pensando": "Pensando", "trabalhando": "Trabalhando", "esperando": "Esperando você", "concluido": "Concluído"]

// Miniatura is the floor: the shape stays ~36 pt wide, still an easy click target; names show in a native label.
let sizes: [(String, CGFloat)] = [("Miniatura", 0.36), ("Extra pequeno", 0.5), ("Pequeno", 0.66), ("Médio", 1.0), ("Grande", 1.33), ("Enorme", 1.66)]
let layouts: [(String, String)] = [
    ("fileira-dir", "Fileira embaixo, à direita"),
    ("fileira-esq", "Fileira embaixo, à esquerda"),
    ("topo", "Fileira no topo, à direita"),
    ("coluna-dir", "Coluna à direita"),
    ("coluna-esq", "Coluna à esquerda"),
    ("arco", "Arco no canto"),
    ("grupo", "Grupinho no canto"),
    ("dock", "Dock na lateral"),
    ("livre", "Livre (onde eu arrastar)"),
]
let sleepOptions: [(String, Double)] = [("1 minuto", 60), ("2 minutos", 120), ("5 minutos", 300), ("15 minutos", 900), ("Nunca", 0)]

// MARK: - Settings

enum Settings {
    static let d = UserDefaults.standard
    static var scale: CGFloat {
        get { let v = d.double(forKey: "scale"); return v > 0 ? CGFloat(v) : 1 }
        set { d.set(Double(newValue), forKey: "scale") }
    }
    static var layout: String {
        get { d.string(forKey: "layout") ?? "fileira-dir" }
        set { d.set(newValue, forKey: "layout") }
    }
    static var sleepAfter: Double {
        get { d.object(forKey: "sleepAfter") == nil ? 120 : d.double(forKey: "sleepAfter") }
        set { d.set(newValue, forKey: "sleepAfter") }
    }
}

// MARK: - Config

enum Config {
    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbCrew", isDirectory: true)
    }
    static var file: URL { dir.appendingPathComponent("crew.json") }
    static var statusDir: URL { dir.appendingPathComponent("status", isDirectory: true) }

    static func readJSON(_ url: URL) -> [String: [String: Any]]? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: raw) as? [String: [String: Any]]
    }

    /// Copies bundled files on first run, then reads the user's crew.json.
    /// Entries missing `aliases` inherit them from the bundled defaults.
    static func load() -> [(id: String, data: [String: Any])] {
        let fm = FileManager.default
        try? fm.createDirectory(at: statusDir, withIntermediateDirectories: true)
        let bundled = Bundle.main.url(forResource: "crew", withExtension: "json")
        if !fm.fileExists(atPath: file.path), let bundled { try? fm.copyItem(at: bundled, to: file) }
        if let hook = Bundle.main.url(forResource: "orbcrew-hook", withExtension: "py") {
            let dest = dir.appendingPathComponent("orbcrew-hook.py")
            try? fm.removeItem(at: dest)
            try? fm.copyItem(at: hook, to: dest)
        }
        let defaults = bundled.flatMap(readJSON) ?? [:]
        guard var obj = readJSON(file) ?? (defaults.isEmpty ? nil : defaults) else { return [] }
        for (id, entry) in obj where entry["aliases"] == nil {
            if let a = defaults[id]?["aliases"] { obj[id]?["aliases"] = a }
        }
        let known = agentOrder.filter { obj[$0] != nil }
        let extra = obj.keys.filter { !agentOrder.contains($0) }.sorted()
        return (known + extra).map { ($0, obj[$0]!) }
    }
}

// MARK: - Mouse layer on top of the web view

final class GrabView: NSView {
    var onClick: (() -> Void)?
    var onMoved: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var contextMenu: (() -> NSMenu)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let startMouse = NSEvent.mouseLocation, startOrigin = window.frame.origin
        var dragged = false
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }
            let now = NSEvent.mouseLocation
            let dx = now.x - startMouse.x, dy = now.y - startMouse.y
            if !dragged && hypot(dx, dy) > 3 { dragged = true }
            if dragged { window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)) }
        }
        dragged ? onMoved?() : onClick?()
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = contextMenu?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

// MARK: - Name label (native, so it stays readable at every mascot size)

final class NameLabel {
    let panel: NSPanel
    private let text = NSTextField(labelWithString: "")
    private var hideTimer: Timer?

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 22), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let bg = NSView()
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.88).cgColor
        bg.layer?.cornerRadius = 11
        text.font = .systemFont(ofSize: 12, weight: .semibold)
        text.textColor = .white
        text.alignment = .center
        bg.addSubview(text)
        panel.contentView = bg
    }

    func show(_ title: String, under mascot: NSRect, for seconds: Double? = nil) {
        text.stringValue = title
        text.sizeToFit()
        let size = NSSize(width: ceil(text.frame.width) + 20, height: 22)
        text.frame = NSRect(x: 10, y: (size.height - text.frame.height) / 2, width: size.width - 20, height: text.frame.height)
        let screen = NSScreen.screens.first { $0.frame.intersects(mascot) }?.visibleFrame ?? mascot
        var origin = NSPoint(x: mascot.midX - size.width / 2, y: mascot.minY - size.height - 2)
        if origin.y < screen.minY { origin.y = mascot.maxY + 2 }          // no room below: put it above
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
        hideTimer?.invalidate()
        if let seconds { hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hide() } }
    }
    func hide() { hideTimer?.invalidate(); panel.orderOut(nil) }
}

// MARK: - Side dock (a dark pill on the right edge that holds the mascots, with a + button)

final class SideDock {
    let panel: NSPanel
    private let blur = NSVisualEffectView()
    private let plus = NSButton()
    var onPlus: (() -> Void)?
    static let plusHeight: CGFloat = 34

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.masksToBounds = true
        blur.layer?.borderWidth = 1
        blur.layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        plus.isBordered = false
        plus.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Abrir o Orb Crew")
        plus.contentTintColor = NSColor(white: 1, alpha: 0.6)
        plus.target = self
        plus.action = #selector(tapPlus)
        plus.toolTip = "Criar ou editar agentes"
        blur.addSubview(plus)
        panel.contentView = blur
    }

    func place(_ frame: NSRect, animated: Bool) {
        blur.layer?.cornerRadius = frame.width / 2
        plus.frame = NSRect(x: 0, y: 6, width: frame.width, height: SideDock.plusHeight - 6)
        if animated && panel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; panel.animator().setFrame(frame, display: true) }
        } else { panel.setFrame(frame, display: true) }
        plus.frame = NSRect(x: 0, y: 6, width: frame.width, height: SideDock.plusHeight - 6)
        panel.orderFrontRegardless()
    }
    func hide() { panel.orderOut(nil) }
    @objc private func tapPlus() { onPlus?() }
}

// MARK: - One mascot

final class Mascot: NSObject, WKNavigationDelegate {
    let id: String
    var data: [String: Any]
    let panel: NSPanel
    let web: WKWebView
    private var ready = false
    weak var app: AppDelegate?
    private(set) var state = "dormindo"
    private(set) var stateSince = Date()
    let label = NameLabel()
    private var hovering = false

    var name: String { data["name"] as? String ?? id }
    var role: String { data["role"] as? String ?? "" }
    var aliases: [String] { [id] + ((data["aliases"] as? [String]) ?? []) }

    init(id: String, data: [String: Any], origin: NSPoint, resources: URL) {
        self.id = id
        self.data = data
        let size = NSSize(width: baseSize.width * Settings.scale, height: baseSize.height * Settings.scale)
        panel = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: WKWebViewConfiguration())
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        web.autoresizingMask = [.width, .height]
        super.init()
        web.navigationDelegate = self

        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        root.addSubview(web)
        let grab = GrabView(frame: root.bounds)
        grab.autoresizingMask = [.width, .height]
        root.addSubview(grab)
        panel.contentView = root

        grab.onClick = { [weak self] in self?.clicked() }
        grab.onMoved = { [weak self] in self?.label.hide(); self?.savePosition(); self?.app?.userDragged() }
        grab.onHover = { [weak self] on in self?.hover(on) }
        grab.contextMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }

        web.loadFileURL(resources.appendingPathComponent("mascot.html"), allowingReadAccessTo: resources)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        pushAgent()
        js("setScale(\(Settings.scale))")
        js("setState('\(state)')")
    }

    func pushAgent() {
        guard ready, let json = try? JSONSerialization.data(withJSONObject: data), let str = String(data: json, encoding: .utf8) else { return }
        js("setAgent(\(str))")
    }
    func js(_ code: String) { if ready { web.evaluateJavaScript(code, completionHandler: nil) } }

    func setState(_ s: String) {
        guard states.contains(s) else { return }
        stateSince = Date()
        guard s != state else { return }
        state = s
        js("setState('\(s)')")
        if label.panel.isVisible { label.show(labelText, under: panel.frame, for: hovering ? nil : 2.2) }
        app?.rebuildMenu()
        app?.writeSnapshot()
    }

    var labelText: String { "\(name) · \((stateLabels[state] ?? state).lowercased())" }

    func hover(_ on: Bool) {
        hovering = on
        on ? label.show(labelText, under: panel.frame) : label.hide()
    }

    func clicked() {
        if state == "dormindo" { setState("acordado") }
        js("poke()")
        label.show(labelText, under: panel.frame, for: hovering ? nil : 2.2)
    }

    func applyScale(_ s: CGFloat) {
        let size = NSSize(width: baseSize.width * s, height: baseSize.height * s)
        var f = panel.frame
        f.origin.x += (f.width - size.width) / 2      // keep the mascot's feet in place
        f.size = size
        panel.setFrame(f, display: true)
        js("setScale(\(s))")
    }

    func look(at mouse: NSPoint) {
        let f = panel.frame
        js("look(\(Int(mouse.x - f.midX)),\(Int(-(mouse.y - (f.minY + f.height * 0.55)))))")
    }

    var isShown: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless(); UserDefaults.standard.set(false, forKey: "hidden.\(id)") }
    func hide() { label.hide(); panel.orderOut(nil); UserDefaults.standard.set(true, forKey: "hidden.\(id)") }
    func savePosition() { UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "pos.\(id)") }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        let title = NSMenuItem(title: role.isEmpty ? name : "\(name) · \(role)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        m.addItem(title)
        let st = NSMenuItem(title: "Agora: \(stateLabels[state] ?? state)", action: nil, keyEquivalent: "")
        st.isEnabled = false
        m.addItem(st)
        m.addItem(.separator())
        m.addItem(item(state == "dormindo" ? "Acordar" : "Pôr para dormir", #selector(toggleSleep)))
        let stateMenu = NSMenu()
        for s in states {
            let it = NSMenuItem(title: stateLabels[s] ?? s, action: #selector(pickState(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = s
            it.state = s == state ? .on : .off
            stateMenu.addItem(it)
        }
        let stItem = NSMenuItem(title: "Estado", action: nil, keyEquivalent: "")
        stItem.submenu = stateMenu
        m.addItem(stItem)
        m.addItem(item("Pular", #selector(pokeAction)))
        m.addItem(item("Esconder", #selector(hideAction)))
        m.addItem(.separator())
        if let app {
            m.addItem(app.sizeMenuItem())
            m.addItem(app.layoutMenuItem())
        }
        return m
    }
    private func item(_ t: String, _ s: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: s, keyEquivalent: "")
        i.target = self
        return i
    }
    @objc func pokeAction() { js("poke()") }
    @objc func hideAction() { hide(); app?.restack(); app?.rebuildMenu() }
    @objc func toggleSleep() { setState(state == "dormindo" ? "acordado" : "dormindo") }
    @objc func pickState(_ sender: NSMenuItem) { if let s = sender.representedObject as? String { setState(s) } }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var mascots: [Mascot] = []
    let dock = SideDock()
    var status: NSStatusItem!
    var lookTimer: Timer?
    var lifeTimer: Timer?
    var lastMouse = NSPoint(x: -1, y: -1)
    var seenStatus: [String: Date] = [:]
    var demoTimer: Timer?
    let resources = Bundle.main.resourceURL!
    let launchedAt = Date()

    func applicationDidFinishLaunching(_ note: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: "Orb Crew") {
            img.isTemplate = true
            status.button?.image = img
        } else {
            status.button?.title = "◉"
        }
        dock.onPlus = { [weak self] in self?.openAtelie() }
        loadCrew()
        lookTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in self?.trackMouse() }
        lifeTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.life() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: crew

    func loadCrew() {
        mascots.forEach { $0.panel.orderOut(nil) }
        mascots = []
        let crew = Config.load()
        for (i, entry) in crew.enumerated() {
            var origin = layoutOrigin(i, of: crew.count, layout: Settings.layout == "livre" ? "fileira-dir" : Settings.layout)
            if Settings.layout == "livre", let s = UserDefaults.standard.string(forKey: "pos.\(entry.id)") { origin = NSPointFromString(s) }
            let m = Mascot(id: entry.id, data: entry.data, origin: origin, resources: resources)
            m.app = self
            if !UserDefaults.standard.bool(forKey: "hidden.\(entry.id)") { m.panel.orderFrontRegardless() }
            mascots.append(m)
        }
        // pick up anything already reported in the last few minutes
        seenStatus = [:]
        keepOnScreen()
        applyLayout(animated: false)
        rebuildMenu()
    }

    // MARK: layout

    var panelSize: NSSize { NSSize(width: baseSize.width * Settings.scale, height: baseSize.height * Settings.scale) }

    func layoutOrigin(_ i: Int, of n: Int, layout: String) -> NSPoint {
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let w = panelSize.width, h = panelSize.height
        let gap = 4 * Settings.scale, m: CGFloat = 12, bottom = v.minY + 6
        switch layout {
        case "fileira-esq": return NSPoint(x: v.minX + m + CGFloat(i) * (w + gap), y: bottom)
        case "topo": return NSPoint(x: v.maxX - m - CGFloat(n - i) * (w + gap), y: v.maxY - h - 4)
        case "coluna-dir": return NSPoint(x: v.maxX - m - w, y: bottom + CGFloat(n - 1 - i) * h * 0.86)
        case "coluna-esq": return NSPoint(x: v.minX + m, y: bottom + CGFloat(n - 1 - i) * h * 0.86)
        case "arco":
            let span = 1.45, r = max(w * 1.7, CGFloat(n) * w * 0.98 / span)
            let a = (.pi / 2 + 0.06) + (n > 1 ? Double(i) / Double(n - 1) * span : 0)
            let cx = v.maxX - w * 0.15 + r * cos(a), cy = v.minY + h * 0.1 + r * sin(a)
            return clamp(NSPoint(x: cx - w / 2, y: cy - h / 2), in: v, size: NSSize(width: w, height: h))
        case "grupo":
            let back = n / 2, front = n - back
            if i < back { // back row, raised and offset by half a mascot
                return NSPoint(x: v.maxX - m - CGFloat(back - i) * w * 0.86 - w * 0.43, y: bottom + h * 0.6)
            }
            let j = i - back
            return NSPoint(x: v.maxX - m - CGFloat(front - j) * w * 0.86, y: bottom)
        default: return NSPoint(x: v.maxX - m - CGFloat(n - i) * (w + gap), y: bottom)
        }
    }
    func clamp(_ p: NSPoint, in v: NSRect, size: NSSize) -> NSPoint {
        NSPoint(x: min(max(p.x, v.minX), v.maxX - size.width), y: min(max(p.y, v.minY), v.maxY - size.height))
    }

    /// Dock: visible mascots stacked in a pill on the right edge, vertically centered.
    func applyDock(animated: Bool) {
        let shown = mascots.filter { $0.isShown }
        guard !shown.isEmpty else { dock.hide(); return }
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let w = panelSize.width, h = panelSize.height
        let slot = h * 0.8, pad: CGFloat = 6, dockW = w + 4
        let total = pad + CGFloat(shown.count) * slot + SideDock.plusHeight
        let dockFrame = NSRect(x: v.maxX - dockW - 10, y: v.midY - total / 2, width: dockW, height: total)
        dock.place(dockFrame, animated: animated)
        for (i, m) in shown.enumerated() {
            let centerY = dockFrame.maxY - pad - slot * (CGFloat(i) + 0.5)
            let f = NSRect(x: dockFrame.midX - w / 2, y: centerY - h * 0.52, width: w, height: h)
            if animated { NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; m.panel.animator().setFrame(f, display: true) } }
            else { m.panel.setFrame(f, display: true) }
            m.panel.orderFrontRegardless()      // above the dock
            m.savePosition()
        }
    }

    func applyLayout(animated: Bool = true) {
        if Settings.layout == "dock" { applyDock(animated: animated); return }
        dock.hide()
        guard Settings.layout != "livre" else { return }
        for (i, m) in mascots.enumerated() {
            let o = layoutOrigin(i, of: mascots.count, layout: Settings.layout)
            let f = NSRect(origin: o, size: panelSize)
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; m.panel.animator().setFrame(f, display: true) }
            } else { m.panel.setFrame(f, display: true) }
            m.savePosition()
        }
    }

    func userDragged() {
        if Settings.layout != "livre" {
            Settings.layout = "livre"
            dock.hide()
            mascots.forEach { $0.savePosition() }
            rebuildMenu()
        }
    }

    func keepOnScreen() {
        for (i, m) in mascots.enumerated() where !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(m.panel.frame) }) {
            m.panel.setFrameOrigin(layoutOrigin(i, of: mascots.count, layout: "fileira-dir"))
        }
    }
    @objc func screensChanged() { Settings.layout == "livre" ? keepOnScreen() : applyLayout(animated: false) }

    // MARK: life: eyes, status files, automatic sleep

    func trackMouse() {
        let mouse = NSEvent.mouseLocation
        guard mouse != lastMouse else { return }
        lastMouse = mouse
        for m in mascots where m.isShown { m.look(at: mouse) }
    }

    func life() {
        readStatus()
        let now = Date()
        for m in mascots {
            let age = now.timeIntervalSince(m.stateSince)
            switch m.state {
            case "concluido" where age > 6: m.setState("acordado")
            case "acordado" where Settings.sleepAfter > 0 && age > Settings.sleepAfter: m.setState("dormindo")
            case "pensando", "trabalhando", "esperando": if age > 30 * 60 { m.setState("acordado") }   // stale guard
            default: break
            }
        }
    }

    func readStatus() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Config.statusDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for url in files {
            guard let mod = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            let key = url.lastPathComponent
            if let seen = seenStatus[key], seen >= mod { continue }
            seenStatus[key] = mod
            if Date().timeIntervalSince(mod) > 10 * 60 { continue }       // ignore stale reports
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            apply(target: key.lowercased(), state: s)
        }
    }

    func apply(target: String, state: String) {
        if target == "_all" {
            // "esperando" only affects mascots that are busy; other states affect everyone
            for m in mascots where state != "esperando" || ["pensando", "trabalhando"].contains(m.state) { m.setState(state) }
            return
        }
        for m in mascots where m.aliases.map({ $0.lowercased() }).contains(target) { m.setState(state) }
    }

    /// current.json: every mascot's state, for status lines or other tools.
    func writeSnapshot() {
        let snap = Dictionary(uniqueKeysWithValues: mascots.map { ($0.id, ["name": $0.name, "state": $0.state, "visible": $0.isShown] as [String: Any]) })
        if let data = try? JSONSerialization.data(withJSONObject: snap, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Config.dir.appendingPathComponent("current.json"), options: .atomic)
        }
    }

    // MARK: menus

    func sizeMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        for (label, s) in sizes {
            let it = NSMenuItem(title: label, action: #selector(pickSize(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = s
            it.state = abs(Settings.scale - s) < 0.01 ? .on : .off
            sub.addItem(it)
        }
        let item = NSMenuItem(title: "Tamanho", action: nil, keyEquivalent: "")
        item.submenu = sub
        return item
    }
    func layoutMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        for (key, label) in layouts {
            if key == "livre" { sub.addItem(.separator()) }
            let it = NSMenuItem(title: label, action: #selector(pickLayout(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = key
            it.state = Settings.layout == key ? .on : .off
            sub.addItem(it)
        }
        let item = NSMenuItem(title: "Organizar", action: nil, keyEquivalent: "")
        item.submenu = sub
        return item
    }

    func rebuildMenu() {
        let menu = NSMenu()
        let head = NSMenuItem(title: "Orb Crew", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for (i, m) in mascots.enumerated() {
            let it = NSMenuItem(title: "\(m.name) — \(stateLabels[m.state] ?? m.state)", action: #selector(toggle(_:)), keyEquivalent: "\(i + 1)")
            it.target = self
            it.tag = i
            it.state = m.isShown ? .on : .off
            menu.addItem(it)
        }
        menu.addItem(.separator())
        menu.addItem(sizeMenuItem())
        menu.addItem(layoutMenuItem())
        let sleep = NSMenu()
        for (label, secs) in sleepOptions {
            let it = NSMenuItem(title: label, action: #selector(pickSleep(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = secs
            it.state = Settings.sleepAfter == secs ? .on : .off
            sleep.addItem(it)
        }
        let sleepItem = NSMenuItem(title: "Dormir quando parados há", action: nil, keyEquivalent: "")
        sleepItem.submenu = sleep
        menu.addItem(sleepItem)
        menu.addItem(.separator())
        add(menu, "Mostrar todos", #selector(showAll))
        add(menu, "Esconder todos", #selector(hideAll))
        add(menu, "Acordar todos", #selector(wakeAll))
        add(menu, "Pôr todos para dormir", #selector(sleepAll))
        add(menu, demoTimer == nil ? "Ver demonstração dos estados" : "Parar demonstração", #selector(toggleDemo))
        menu.addItem(.separator())
        add(menu, "Abrir o Orb Crew…", #selector(openAtelie))
        add(menu, "Editar configuração…", #selector(openConfig))
        add(menu, "Recarregar configuração", #selector(reload), key: "r")
        menu.addItem(.separator())
        add(menu, "Sair", #selector(quit), key: "q")
        status.menu = menu
    }
    private func add(_ menu: NSMenu, _ title: String, _ sel: Selector, key: String = "") {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        it.target = self
        menu.addItem(it)
    }

    @objc func toggle(_ sender: NSMenuItem) {
        let m = mascots[sender.tag]
        m.isShown ? m.hide() : m.show()
        restack()
        rebuildMenu()
    }
    @objc func pickSize(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? CGFloat else { return }
        Settings.scale = s
        mascots.forEach { $0.applyScale(s) }
        applyLayout()
        rebuildMenu()
    }
    @objc func pickLayout(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        Settings.layout = key
        applyLayout()
        rebuildMenu()
    }
    @objc func pickSleep(_ sender: NSMenuItem) {
        guard let secs = sender.representedObject as? Double else { return }
        Settings.sleepAfter = secs
        rebuildMenu()
    }
    @objc func showAll() { mascots.forEach { $0.show() }; restack(); rebuildMenu() }
    @objc func hideAll() { mascots.forEach { $0.hide() }; restack(); rebuildMenu() }
    /// The dock re-stacks when mascots are shown or hidden.
    func restack() { if Settings.layout == "dock" { applyDock(animated: true) } }
    @objc func wakeAll() { mascots.forEach { $0.setState("acordado") } }
    @objc func sleepAll() { mascots.forEach { $0.setState("dormindo") } }
    @objc func toggleDemo() {
        if let t = demoTimer { t.invalidate(); demoTimer = nil; wakeAll(); rebuildMenu(); return }
        let cycle = ["dormindo", "acordado", "pensando", "trabalhando", "esperando", "concluido"]
        var step = 0
        func advance() {
            for (i, m) in self.mascots.enumerated() { m.setState(cycle[(step + i) % cycle.count]) }
            step += 1
        }
        advance()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in advance() }
        rebuildMenu()
    }
    @objc func openAtelie() { if let u = URL(string: ateliePage) { NSWorkspace.shared.open(u) } }
    @objc func openConfig() {
        NSWorkspace.shared.open([Config.file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration())
    }
    @objc func reload() { loadCrew() }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
