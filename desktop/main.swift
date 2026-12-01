// Orb Crew — the five design agents as floating desktop mascots.
// Each agent is a transparent, always-on-top panel rendering mascot.html.
// Drag to move, click to poke, right-click for options. A menu bar icon toggles each one.

import Cocoa
import WebKit

let agentOrder = ["lead", "ux", "ui", "eng", "rev"]
let panelSize = NSSize(width: 150, height: 176)
let ateliePage = "https://claude.ai/artifact/Nv8s3KK1y7bYPjmDRhuqbG#atelie"

// MARK: - Config

enum Config {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("OrbCrew", isDirectory: true)
    }
    static var file: URL { dir.appendingPathComponent("crew.json") }

    /// Copies the bundled crew.json on first run, then reads the user's copy.
    static func load() -> [(id: String, data: [String: Any])] {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: file.path), let bundled = Bundle.main.url(forResource: "crew", withExtension: "json") {
            try? fm.copyItem(at: bundled, to: file)
        }
        guard let raw = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: [String: Any]] else { return [] }
        let known = agentOrder.filter { obj[$0] != nil }
        let extra = obj.keys.filter { !agentOrder.contains($0) }.sorted()
        return (known + extra).map { ($0, obj[$0]!) }
    }
}

// MARK: - Mouse layer on top of the web view (drag, click, hover, right-click)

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
        let startMouse = NSEvent.mouseLocation
        let startOrigin = window.frame.origin
        var dragged = false
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = NSEvent.mouseLocation
            let dx = now.x - startMouse.x, dy = now.y - startMouse.y
            if e.type == .leftMouseUp { break }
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

// MARK: - One mascot

final class Mascot: NSObject, WKNavigationDelegate {
    let id: String
    var data: [String: Any]
    let panel: NSPanel
    let web: WKWebView
    private var ready = false
    weak var app: AppDelegate?

    var name: String { data["name"] as? String ?? id }
    var role: String { data["role"] as? String ?? "" }

    init(id: String, data: [String: Any], origin: NSPoint, resources: URL) {
        self.id = id
        self.data = data
        panel = NSPanel(contentRect: NSRect(origin: origin, size: panelSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        web = WKWebView(frame: NSRect(origin: .zero, size: panelSize), configuration: WKWebViewConfiguration())
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        super.init()
        web.navigationDelegate = self

        let root = NSView(frame: NSRect(origin: .zero, size: panelSize))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        root.addSubview(web)
        let grab = GrabView(frame: root.bounds)
        grab.autoresizingMask = [.width, .height]
        root.addSubview(grab)
        panel.contentView = root

        grab.onClick = { [weak self] in self?.js("poke()") }
        grab.onMoved = { [weak self] in self?.savePosition() }
        grab.onHover = { [weak self] on in self?.js("showName(\(on))") }
        grab.contextMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }

        web.loadFileURL(resources.appendingPathComponent("mascot.html"), allowingReadAccessTo: resources)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        pushAgent()
    }

    func pushAgent() {
        guard ready, let json = try? JSONSerialization.data(withJSONObject: data),
              let str = String(data: json, encoding: .utf8) else { return }
        js("setAgent(\(str))")
    }

    func js(_ code: String) { if ready { web.evaluateJavaScript(code, completionHandler: nil) } }

    func look(at mouse: NSPoint) {
        let f = panel.frame
        let vx = mouse.x - f.midX
        let vy = -(mouse.y - (f.minY + f.height * 0.55))
        js("look(\(Int(vx)),\(Int(vy)))")
    }

    var isShown: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless(); UserDefaults.standard.set(false, forKey: "hidden.\(id)") }
    func hide() { panel.orderOut(nil); UserDefaults.standard.set(true, forKey: "hidden.\(id)") }

    func savePosition() { UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "pos.\(id)") }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        let title = NSMenuItem(title: role.isEmpty ? name : "\(name) · \(role)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        m.addItem(title)
        m.addItem(.separator())
        m.addItem(item("Pular", #selector(pokeAction)))
        m.addItem(item("Esconder", #selector(hideAction)))
        m.addItem(.separator())
        m.addItem(item("Mostrar todos", #selector(AppDelegate.showAll), target: app))
        m.addItem(item("Organizar no canto", #selector(AppDelegate.arrange), target: app))
        return m
    }
    private func item(_ t: String, _ s: Selector, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: s, keyEquivalent: "")
        i.target = target ?? self
        return i
    }
    @objc func pokeAction() { js("poke()") }
    @objc func hideAction() { hide(); app?.rebuildMenu() }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var mascots: [Mascot] = []
    var status: NSStatusItem!
    var timer: Timer?
    var lastMouse = NSPoint(x: -1, y: -1)
    let resources = Bundle.main.resourceURL!

    func applicationDidFinishLaunching(_ note: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: "Orb Crew") {
            img.isTemplate = true
            status.button?.image = img
        } else {
            status.button?.title = "◉"
        }
        loadCrew()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in self?.tick() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func defaultOrigin(_ i: Int, of n: Int) -> NSPoint {
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let gap: CGFloat = 4
        let x = v.maxX - CGFloat(n - i) * (panelSize.width + gap) - 12
        return NSPoint(x: x, y: v.minY + 8)
    }

    func loadCrew() {
        mascots.forEach { $0.panel.orderOut(nil) }
        mascots = []
        let crew = Config.load()
        for (i, entry) in crew.enumerated() {
            var origin = defaultOrigin(i, of: crew.count)
            if let s = UserDefaults.standard.string(forKey: "pos.\(entry.id)") { origin = NSPointFromString(s) }
            let m = Mascot(id: entry.id, data: entry.data, origin: origin, resources: resources)
            m.app = self
            if !UserDefaults.standard.bool(forKey: "hidden.\(entry.id)") { m.panel.orderFrontRegardless() }
            mascots.append(m)
        }
        keepOnScreen()
        rebuildMenu()
    }

    func tick() {
        let mouse = NSEvent.mouseLocation
        guard mouse != lastMouse else { return }
        lastMouse = mouse
        for m in mascots where m.isShown { m.look(at: mouse) }
    }

    func keepOnScreen() {
        for m in mascots {
            let f = m.panel.frame
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(f) }) {
                m.panel.setFrameOrigin(defaultOrigin(mascots.firstIndex { $0 === m } ?? 0, of: mascots.count))
            }
        }
    }
    @objc func screensChanged() { keepOnScreen() }

    func rebuildMenu() {
        let menu = NSMenu()
        let head = NSMenuItem(title: "Orb Crew", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for (i, m) in mascots.enumerated() {
            let it = NSMenuItem(title: m.role.isEmpty ? m.name : "\(m.name) — \(m.role)", action: #selector(toggle(_:)), keyEquivalent: "\(i + 1)")
            it.target = self
            it.tag = i
            it.state = m.isShown ? .on : .off
            menu.addItem(it)
        }
        menu.addItem(.separator())
        add(menu, "Mostrar todos", #selector(showAll))
        add(menu, "Esconder todos", #selector(hideAll))
        add(menu, "Organizar no canto", #selector(arrange))
        menu.addItem(.separator())
        add(menu, "Abrir o Ateliê…", #selector(openAtelie))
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
        rebuildMenu()
    }
    @objc func showAll() { mascots.forEach { $0.show() }; rebuildMenu() }
    @objc func hideAll() { mascots.forEach { $0.hide() }; rebuildMenu() }
    @objc func arrange() {
        for (i, m) in mascots.enumerated() {
            m.panel.setFrameOrigin(defaultOrigin(i, of: mascots.count))
            m.savePosition()
        }
    }
    @objc func openAtelie() { if let u = URL(string: ateliePage) { NSWorkspace.shared.open(u) } }
    @objc func openConfig() {
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([Config.file], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }
    @objc func reload() { loadCrew() }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
