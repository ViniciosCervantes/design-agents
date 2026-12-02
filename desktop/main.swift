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
import Carbon.HIToolbox
import ServiceManagement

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
let dockEdges: [(String, String)] = [("dir", "Direita"), ("esq", "Esquerda"), ("topo", "Topo"), ("base", "Embaixo"), ("livre", "Flutuando")]
let dockSnaps: [(String, String)] = [("manter", "Grudar onde soltei"), ("centro", "Grudar e centralizar"), ("inicio", "Grudar no começo (topo ou esquerda)"), ("fim", "Grudar no fim (embaixo ou direita)"), ("nunca", "Nunca grudar, sempre flutuar")]
let dockStyles: [(String, String)] = [("aba", "Aba colada na borda"), ("pilula", "Pílula escura"), ("vidro", "Vidro translúcido"), ("minimo", "Mínimo (só os mascotes)")]
let clickActions: [(String, String)] = [("claude", "Abre uma conversa no app Claude"), ("app", "Abre o agente no Orb Crew"), ("terminal", "Abre o agente no Terminal"), ("cutucar", "Só cutuca o mascote")]
let sleepOptions: [(String, Double)] = [("1 minuto", 60), ("2 minutos", 120), ("5 minutos", 300), ("15 minutos", 900), ("Nunca", 0)]

// MARK: - Body extents
// Where each body shape is drawn inside mascot.html's 200×200 viewBox (rounded strokes included),
// so the dock can space what you actually see, not the transparent panels around it.

struct BodyExtent { let top: CGFloat, bottom: CGFloat, left: CGFloat, right: CGFloat }
let bodyExtents: [String: BodyExtent] = [
    "circulo":   BodyExtent(top: 42, bottom: 174, left: 34, right: 166),
    "gota":      BodyExtent(top: 24, bottom: 186, left: 36, right: 164),
    "losango":   BodyExtent(top: 27, bottom: 189, left: 19, right: 181),
    "nuvem":     BodyExtent(top: 48, bottom: 164, left: 30, right: 172),
    "cabaca":    BodyExtent(top: 38, bottom: 184, left: 50, right: 150),
    "triangulo": BodyExtent(top: 26, bottom: 176, left: 17, right: 183),
    "flor":      BodyExtent(top: 38, bottom: 175, left: 30, right: 170),
    "quadrado":  BodyExtent(top: 46, bottom: 166, left: 40, right: 160),
]

// MARK: - Window layers
// Fixed levels so a click or an app switch can never reorder them: the dock's dark
// background must stay under the mascots, the names over them.

enum Layer {
    static let dock = NSWindow.Level.floating
    static let mascot = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    static let label = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
}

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
    /// Where the side dock sits: "dir" / "esq" glued to that screen edge, or "livre" floating anywhere.
    static var dockEdge: String {
        get { d.string(forKey: "dock.edge") ?? "dir" }
        set { d.set(newValue, forKey: "dock.edge") }
    }
    /// Center of the dock body in global screen coordinates (nil = middle of the right edge of the main screen).
    static var dockCenter: NSPoint? {
        get { d.string(forKey: "dock.center").map(NSPointFromString) }
        set { d.set(newValue.map(NSStringFromPoint), forKey: "dock.center") }
    }
    /// Where a dropped dock lands along the edge: "manter" where dropped · "centro" · "inicio" · "fim" · "nunca" never glue.
    static var dockSnap: String {
        get { d.string(forKey: "dock.snap") ?? "manter" }
        set { d.set(newValue, forKey: "dock.snap") }
    }
    /// Also glue to the top and bottom edges (the dock turns horizontal there).
    static var dockAllEdges: Bool {
        get { d.bool(forKey: "dock.allEdges") }
        set { d.set(newValue, forKey: "dock.allEdges") }
    }
    /// Orientation while floating (glued docks follow their edge).
    static var dockHorizontal: Bool {
        get { d.bool(forKey: "dock.horizontal") }
        set { d.set(newValue, forKey: "dock.horizontal") }
    }
    /// The mascots' order in the dock (ids); mascots missing from it keep the crew order after the listed ones.
    static var dockOrder: [String] {
        get { d.stringArray(forKey: "dock.order") ?? [] }
        set { d.set(newValue, forKey: "dock.order") }
    }
    /// What a click on a mascot does: "claude" opens a Claude Code session calling it, "app" opens the agent
    /// in the Orb Crew window, "terminal" runs `claude --agent <name>`, "cutucar" only pokes it.
    static var clickAction: String {
        get { d.string(forKey: "click.action.v3") ?? "claude" }
        set { d.set(newValue, forKey: "click.action.v3") }
    }
    static var dockStyle: String {
        get { d.string(forKey: "dock.style") ?? "aba" }
        set { d.set(newValue, forKey: "dock.style") }
    }
    /// Speech bubbles beside busy mascots, saying what the agent is doing.
    static var bubbles: Bool {
        get { d.object(forKey: "bubbles") == nil ? true : d.bool(forKey: "bubbles") }
        set { d.set(newValue, forKey: "bubbles") }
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
        panel.level = Layer.label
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

// MARK: - Speech bubble: what a busy agent is doing right now (from the Claude Code hook)

final class Bubble {
    let panel: NSPanel
    private let text = NSTextField(wrappingLabelWithString: "")
    private let bg = NSView()
    private var hideTimer: Timer?
    static let maxWidth: CGFloat = 220

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 28), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Layer.label
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(calibratedWhite: 0.98, alpha: 0.97).cgColor
        bg.layer?.cornerRadius = 12
        bg.layer?.borderWidth = 0.5
        bg.layer?.borderColor = NSColor(calibratedWhite: 0, alpha: 0.12).cgColor
        text.font = .systemFont(ofSize: 12, weight: .medium)
        text.textColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        text.maximumNumberOfLines = 2
        text.lineBreakMode = .byWordWrapping
        text.cell?.truncatesLastVisibleLine = true
        bg.addSubview(text)
        panel.contentView = bg
    }

    /// Beside the mascot, on the side of the screen with more room, vertically centred on it.
    func show(_ message: String, beside mascot: NSRect, for seconds: Double? = nil) {
        let appearing = !panel.isVisible
        text.stringValue = message
        text.preferredMaxLayoutWidth = Self.maxWidth - 24
        let fit = text.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: Self.maxWidth - 24, height: 200)) ?? text.intrinsicContentSize
        let size = NSSize(width: min(Self.maxWidth, ceil(fit.width) + 24), height: ceil(fit.height) + 14)
        text.frame = NSRect(x: 12, y: 7, width: size.width - 24, height: ceil(fit.height))
        let screen = NSScreen.screens.first { $0.frame.intersects(mascot) }?.visibleFrame ?? mascot
        let leftSide = mascot.midX > screen.midX
        var origin = NSPoint(x: leftSide ? mascot.minX - size.width - 2 : mascot.maxX + 2,
                             y: mascot.midY - size.height / 2)
        origin.x = min(max(origin.x, screen.minX + 4), screen.maxX - size.width - 4)
        origin.y = min(max(origin.y, screen.minY + 4), screen.maxY - size.height - 4)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if appearing {
            // occasional, so a short fade-in; text updates while it is open swap instantly
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
                panel.animator().alphaValue = 1
            }
        } else { panel.orderFrontRegardless() }
        hideTimer?.invalidate()
        if let seconds { hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hide() } }
    }
    func hide() { hideTimer?.invalidate(); panel.orderOut(nil) }
}

// MARK: - Side dock: a tab holding the visible mascots and a + button.
// Glued to any screen edge (left, right, top, bottom) or floating; four looks: aba, pilula, vidro, minimo.

final class DockShapeView: NSView {
    static let flare: CGFloat = 16
    /// "dir" / "esq" / "topo" / "base" glued to that edge, or "livre" floating.
    var edge = "dir"
    var horizontal = false
    /// "aba" dark tab with flares into the edge · "pilula" dark rounded pill · "vidro" translucent blur · "minimo" no background.
    var style = "aba"
    private let glass = NSVisualEffectView()
    var onDragStart: (() -> Void)?
    var onDragBy: ((CGFloat, CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    var onMenu: (() -> NSMenu)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.isHidden = true
        addSubview(glass)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        var dragged = false
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }
            let now = NSEvent.mouseLocation
            let dx = now.x - start.x, dy = now.y - start.y
            if !dragged && hypot(dx, dy) > 3 { dragged = true; onDragStart?() }
            if dragged { onDragBy?(dx, dy) }
        }
        if dragged { onDragEnd?() }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = onMenu?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    /// The visible body: the bounds minus the flare room at both ends of the main axis.
    var bodyRect: NSRect {
        let f = DockShapeView.flare
        return horizontal ? bounds.insetBy(dx: f, dy: 0) : bounds.insetBy(dx: 0, dy: f)
    }

    func shapePath() -> NSBezierPath? {
        let b = bodyRect
        let r = min(min(b.width, b.height) / 2, 24)
        if style == "minimo" { return nil }
        guard style == "aba", edge != "livre" else {
            return NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        }
        // Drawn for the right edge in a vertical box (T across, H along), then mapped onto the real edge.
        let T = horizontal ? bounds.height : bounds.width
        let H = horizontal ? bounds.width : bounds.height
        let p = gluedPath(W: T, H: H, f: DockShapeView.flare, r: r)
        switch edge {
        case "esq": p.transform(using: AffineTransform(m11: -1, m12: 0, m21: 0, m22: 1, tX: T, tY: 0))
        case "topo": p.transform(using: AffineTransform(m11: 0, m12: 1, m21: 1, m22: 0, tX: 0, tY: 0))
        case "base": p.transform(using: AffineTransform(m11: 0, m12: -1, m21: 1, m22: 0, tX: 0, tY: T))
        default: break
        }
        return p
    }

    /// Call after a resize or a style change.
    func refresh() {
        glass.isHidden = style != "vidro"
        if style == "vidro", let p = shapePath() {
            glass.frame = bounds
            glass.maskImage = NSImage(size: bounds.size, flipped: false) { _ in NSColor.black.setFill(); p.fill(); return true }
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard style != "vidro", let p = shapePath() else { return }
        NSColor(calibratedRed: 0.067, green: 0.067, blue: 0.075, alpha: 0.97).setFill()
        p.fill()
        NSColor(white: 1, alpha: 0.07).setStroke()
        p.lineWidth = 1
        p.stroke()
    }

    private func gluedPath(W: CGFloat, H: CGFloat, f: CGFloat, r: CGFloat) -> NSBezierPath {
        let top = H - f, bottom = f
        let p = NSBezierPath()
        p.move(to: NSPoint(x: W, y: H))
        p.curve(to: NSPoint(x: W - f, y: top), controlPoint1: NSPoint(x: W, y: top + f * 0.45), controlPoint2: NSPoint(x: W - f * 0.45, y: top))
        p.line(to: NSPoint(x: r, y: top))
        p.curve(to: NSPoint(x: 0, y: top - r), controlPoint1: NSPoint(x: r * 0.45, y: top), controlPoint2: NSPoint(x: 0, y: top - r * 0.55))
        p.line(to: NSPoint(x: 0, y: bottom + r))
        p.curve(to: NSPoint(x: r, y: bottom), controlPoint1: NSPoint(x: 0, y: bottom + r * 0.55), controlPoint2: NSPoint(x: r * 0.45, y: bottom))
        p.line(to: NSPoint(x: W - f, y: bottom))
        p.curve(to: NSPoint(x: W, y: 0), controlPoint1: NSPoint(x: W - f * 0.45, y: bottom), controlPoint2: NSPoint(x: W, y: bottom - f * 0.45))
        p.close()
        return p
    }
}

final class SideDock {
    let panel: NSPanel
    let shape = DockShapeView()
    private let plus = NSButton()
    var onPlus: (() -> Void)?
    /// The + glyph and the padding after it; the gap before it belongs to the mascots' spacing.
    static let plusGlyph: CGFloat = 10.5     // measured height of the "plus" symbol as drawn
    static let endPad: CGFloat = 16
    static var plusArea: CGFloat { plusGlyph + endPad }

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Layer.dock
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        plus.isBordered = false
        plus.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Novo agente")
        plus.contentTintColor = NSColor(white: 1, alpha: 0.62)
        plus.target = self
        plus.action = #selector(tapPlus)
        plus.toolTip = "Novo mascote e agente"
        shape.addSubview(plus)
        panel.contentView = shape
    }

    /// The body as it sits on screen right now (panel frame minus the flare room).
    var bodyFrame: NSRect {
        let f = DockShapeView.flare
        return shape.horizontal ? panel.frame.insetBy(dx: f, dy: 0) : panel.frame.insetBy(dx: 0, dy: f)
    }

    /// `body` is the visible area; the panel adds flare room at both ends of the main axis.
    func place(body: NSRect, edge: String, horizontal: Bool, style: String, animated: Bool) {
        let f = DockShapeView.flare
        let frame = horizontal ? body.insetBy(dx: -f, dy: 0) : body.insetBy(dx: 0, dy: -f)
        shape.edge = edge
        shape.horizontal = horizontal
        shape.style = style
        panel.hasShadow = style != "minimo"
        let layoutPlus = {
            // a 32 pt hit area centred on the glyph, which sits endPad + glyph/2 from the end of the body
            let c = SideDock.endPad + SideDock.plusGlyph / 2
            self.plus.frame = horizontal
                ? NSRect(x: frame.width - f - c - 16, y: 0, width: 32, height: frame.height)
                : NSRect(x: 0, y: f + c - 16, width: frame.width, height: 32)
        }
        layoutPlus()
        if animated && panel.isVisible {
            NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.35; panel.animator().setFrame(frame, display: true) },
                                                 completionHandler: { self.shape.refresh() })
        } else { panel.setFrame(frame, display: true) }
        layoutPlus()
        shape.refresh()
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
    let bubble = Bubble()
    private(set) var activity = ""
    private var hovering = false

    var name: String { data["name"] as? String ?? id }
    var role: String { data["role"] as? String ?? "" }
    var agentName = ""      // the agent file name in ~/.claude/agents (slug of the mascot name)
    var aliases: [String] { [id, agentName] + ((data["aliases"] as? [String]) ?? []) }

    init(id: String, data: [String: Any], origin: NSPoint, resources: URL) {
        self.id = id
        self.data = data
        let size = NSSize(width: baseSize.width * Settings.scale, height: baseSize.height * Settings.scale)
        panel = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true      // resets the level to .floating, so the layer is set after it
        panel.level = Layer.mascot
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
        // In the dock, dropping a mascot back on it changes its place; dropping it elsewhere sets the crew free.
        grab.onMoved = { [weak self] in guard let self else { return }; self.label.hide(); self.savePosition(); self.app?.mascotDropped(self); self.updateBubble() }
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

    /// State plus what the agent is doing, from the hook. Busy states show it in the bubble.
    func setActivity(_ s: String, _ text: String) {
        activity = text
        setState(s)
        updateBubble()
    }

    func updateBubble() {
        guard Settings.bubbles, isShown else { bubble.hide(); return }
        switch state {
        case "pensando", "trabalhando", "esperando":
            let msg = activity.isEmpty ? (state == "esperando" ? "Esperando você" : "Pensando…") : activity
            bubble.show(msg, beside: panel.frame)
        case "concluido":
            bubble.show(activity.isEmpty ? "Pronto" : activity, beside: panel.frame, for: 4)
        default: bubble.hide()
        }
    }

    func setState(_ s: String) {
        guard states.contains(s) else { return }
        stateSince = Date()
        guard s != state else { return }
        state = s
        if !["pensando", "trabalhando", "esperando", "concluido"].contains(s) { activity = ""; bubble.hide() }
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
        if Settings.clickAction != "cutucar" { app?.openChat(with: self, in: Settings.clickAction) }
    }

    /// The name Claude Code knows this agent by (its ~/.claude/agents file).
    var callName: String { agentName.isEmpty ? AgentSync.slug(name) : agentName }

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
    func hide() { label.hide(); bubble.hide(); panel.orderOut(nil); UserDefaults.standard.set(true, forKey: "hidden.\(id)") }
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
        m.addItem(item("Conversar com \(name) no Claude", #selector(chatInClaude)))
        m.addItem(item("Abrir \(name) no Terminal", #selector(chatInTerminal)))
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
        m.addItem(item("Editar mascote e agente…", #selector(editAction)))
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
    @objc func chatInClaude() { app?.openChat(with: self, in: "claude") }
    @objc func chatInTerminal() { app?.openChat(with: self, in: "terminal") }
    @objc func editAction() { app?.openEditor(mode: "edit", id: id) }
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
        dock.onPlus = { [weak self] in self?.openEditor(mode: "new", id: nil) }
        dock.shape.onDragStart = { [weak self] in self?.dockDragBegan() }
        dock.shape.onDragBy = { [weak self] dx, dy in self?.dockDragged(dx, dy) }
        dock.shape.onDragEnd = { [weak self] in self?.dockDropped() }
        dock.shape.onMenu = { [weak self] in self?.dockMenu() ?? NSMenu() }
        loadCrew()
        lookTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in self?.trackMouse() }
        lifeTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.life() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        buildMainMenu()
        registerHotKey()
    }

    // MARK: dock, summon shortcut, login item

    /// Clicking the Dock icon shows or hides the crew.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggleCrew()
        return false
    }

    /// Right-clicking the Dock icon offers the quick actions.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        add(menu, "Agentes…", #selector(openCrewWindow))
        add(menu, mascots.contains { $0.isShown } ? "Esconder equipe" : "Mostrar equipe", #selector(toggleCrew))
        add(menu, "Acordar todos", #selector(wakeAll))
        add(menu, "Pôr todos para dormir", #selector(sleepAll))
        menu.addItem(dockMenuItem())
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Abrir ao iniciar sessão", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        return menu
    }

    /// Hides whoever is on screen, remembering them; brings the same ones back next time.
    @objc func toggleCrew() {
        let shown = mascots.filter { $0.isShown }
        if !shown.isEmpty {
            UserDefaults.standard.set(shown.map { $0.id }, forKey: "summon.set")
            shown.forEach { $0.hide() }
        } else {
            let saved = Set(UserDefaults.standard.stringArray(forKey: "summon.set") ?? [])
            let back = mascots.filter { saved.contains($0.id) }
            (back.isEmpty ? mascots : back).forEach { $0.show() }
        }
        restack()
        rebuildMenu()
    }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Não deu para mudar a abertura automática"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
        rebuildMenu()
    }

    /// ⌥⌘O anywhere toggles the crew (Carbon hot keys need no Accessibility permission).
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { delegate.toggleCrew() }
            return noErr
        }, 1, &spec, nil, nil)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4F524243), id: 1) // 'ORBC'
        RegisterEventHotKey(UInt32(kVK_ANSI_O), UInt32(cmdKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
    }

    /// A regular (Dock) app shows a menu bar when focused; keep it minimal.
    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        add(appMenu, "Agentes…", #selector(openCrewWindow), key: "e")
        add(appMenu, "Mostrar ou esconder equipe", #selector(toggleCrew))
        add(appMenu, "Novo mascote e agente…", #selector(newAgent), key: "n")
        appMenu.addItem(.separator())
        add(appMenu, "Esconder Orb Crew", #selector(NSApplication.hide(_:)), key: "h")
        appMenu.items.last?.target = NSApp
        add(appMenu, "Sair do Orb Crew", #selector(quit), key: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        NSApp.mainMenu = main
    }

    // MARK: crew

    func loadCrew() {
        let previous = Dictionary(uniqueKeysWithValues: mascots.map { ($0.id, $0.state) })
        mascots.forEach { $0.label.hide(); $0.bubble.hide(); $0.panel.orderOut(nil) }
        mascots = []
        let crew = Config.load()
        let agentNames = AgentSync.sync(crew)
        for (i, entry) in crew.enumerated() {
            var origin = layoutOrigin(i, of: crew.count, layout: Settings.layout == "livre" ? "fileira-dir" : Settings.layout)
            if Settings.layout == "livre", let s = UserDefaults.standard.string(forKey: "pos.\(entry.id)") { origin = NSPointFromString(s) }
            let m = Mascot(id: entry.id, data: entry.data, origin: origin, resources: resources)
            m.app = self
            m.agentName = agentNames[entry.id] ?? ""
            if let st = previous[entry.id] { m.setState(st) }
            if !UserDefaults.standard.bool(forKey: "hidden.\(entry.id)") { m.panel.orderFrontRegardless() }
            mascots.append(m)
        }
        // pick up anything already reported in the last few minutes
        seenStatus = [:]
        keepOnScreen()
        applyLayout(animated: false)
        rebuildMenu()
    }

    // MARK: create / edit agents

    var crewWindow: CrewWindow?

    @objc func newAgent() { openEditor(mode: "new", id: nil) }

    /// The create/edit form now lives in the Orb Crew window.
    func openEditor(mode: String, id: String?) { openCrew(mode, id: id) }

    /// The Orb Crew window: the agents, with the form to create ("new") or edit ("edit") one.
    func openCrew(_ view: String? = nil, id: String? = nil) {
        let w = crewWindow ?? CrewWindow(app: self)
        crewWindow = w
        w.show(view, id: id)
    }
    @objc func openCrewWindow() { openCrew() }

    func crewEntry(_ id: String) -> [String: Any]? { Config.readJSON(Config.file)?[id] }

    func takenNames(except id: String?) -> [String] {
        (Config.readJSON(Config.file) ?? [:]).compactMap { k, v in k == id ? nil : v["name"] as? String }
    }

    /// Saves editor fields into crew.json, regenerates agent files, and refreshes the mascots. Returns an error message or nil.
    func saveAgent(mode: String, id: String?, fields: [String: Any]) -> String? {
        var crew = Config.readJSON(Config.file) ?? [:]
        let name = (fields["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return "Dê um nome ao agente." }
        let clash = crew.contains { k, v in k != id && ((v["name"] as? String)?.lowercased() == name.lowercased() || AgentSync.slug(v["name"] as? String ?? "") == AgentSync.slug(name)) }
        if clash { return "Já existe um agente com esse nome." }

        let keys = ["name", "does", "role", "model", "body", "eyes", "visor", "color", "lens"]
        let newId: String
        if mode == "edit", let id, var entry = crew[id] {
            for k in keys where fields[k] != nil {
                if k == "role" && entry["file"] != nil { continue }      // team roles come from the repo
                entry[k] = fields[k]
            }
            crew[id] = entry
            newId = id
        } else {
            newId = "meu-" + String(Int(Date().timeIntervalSince1970), radix: 36)
            var entry: [String: Any] = [:]
            for k in keys { entry[k] = fields[k] ?? "" }
            if (entry["role"] as? String ?? "").isEmpty { entry["role"] = "Meu agente" }
            crew[newId] = entry
        }
        guard writeCrew(crew) else { return "Não foi possível salvar o crew.json." }
        loadCrew()
        if let m = mascots.first(where: { $0.id == newId }) {
            m.show()
            restack()
            m.setState("concluido")
        }
        return nil
    }

    func deleteAgent(_ id: String) {
        var crew = Config.readJSON(Config.file) ?? [:]
        guard crew[id]?["file"] == nil else { return }    // team agents can be hidden, not deleted
        crew.removeValue(forKey: id)
        UserDefaults.standard.removeObject(forKey: "pos.\(id)")
        UserDefaults.standard.removeObject(forKey: "hidden.\(id)")
        _ = writeCrew(crew)
        loadCrew()
    }

    func writeCrew(_ crew: [String: [String: Any]]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: crew, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return false }
        return (try? data.write(to: Config.file, options: .atomic)) != nil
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

    /// Dock: visible mascots in a tab glued to any screen edge, or floating; see the Dock menu for the options.
    /// Visible mascots in the order the user arranged them in the dock.
    func dockedMascots() -> [Mascot] {
        let order = Settings.dockOrder
        return mascots.filter { $0.isShown }.enumerated().sorted { a, b in
            (order.firstIndex(of: a.element.id) ?? 1000 + a.offset) < (order.firstIndex(of: b.element.id) ?? 1000 + b.offset)
        }.map { $0.element }
    }

    func applyDock(animated: Bool) {
        let shown = dockedMascots()
        guard !shown.isEmpty else { dock.hide(); return }
        let w = panelSize.width, h = panelSize.height
        let edge = Settings.dockEdge
        let horiz = edge == "topo" || edge == "base" || (edge == "livre" && Settings.dockHorizontal)
        // 16 pt of visible space before the first mascot, between mascots and before the +
        let gap: CGFloat = 16, u = (horiz ? w : h) / 200
        let ext = shown.map { bodyExtents[$0.data["body"] as? String ?? ""] ?? bodyExtents["circulo"]! }
        let sizes = ext.map { (horiz ? $0.right - $0.left : $0.bottom - $0.top) * u }
        let L = gap + sizes.reduce(0, +) + gap * CGFloat(shown.count) + SideDock.plusArea
        let T = (horiz ? h : w) + 12
        let size = horiz ? NSSize(width: L, height: T) : NSSize(width: T, height: L)
        let screen = Settings.dockCenter.flatMap { c in NSScreen.screens.first { $0.frame.contains(c) } } ?? NSScreen.main ?? NSScreen.screens[0]
        let v = screen.visibleFrame
        let c = Settings.dockCenter ?? NSPoint(x: v.maxX, y: v.midY)
        let f = DockShapeView.flare
        let margin: CGFloat = Settings.dockStyle == "aba" ? 0 : 8     // only the tab touches the edge
        /// Position along the glued edge. "inicio" = top of a side edge / left of a top or bottom edge.
        func along(_ lo: CGFloat, _ hi: CGFloat, _ len: CGFloat, _ cur: CGFloat, startIsLow: Bool) -> CGFloat {
            let minO = lo + f, maxO = max(minO, hi - len - f)
            switch Settings.dockSnap {
            case "centro": return (lo + hi) / 2 - len / 2
            case "inicio": return startIsLow ? minO : maxO
            case "fim": return startIsLow ? maxO : minO
            default: return min(max(cur - len / 2, minO), maxO)
            }
        }
        var o = NSPoint.zero
        switch edge {
        case "dir": o = NSPoint(x: v.maxX - T - margin, y: along(v.minY, v.maxY, L, c.y, startIsLow: false))
        case "esq": o = NSPoint(x: v.minX + margin, y: along(v.minY, v.maxY, L, c.y, startIsLow: false))
        case "topo": o = NSPoint(x: along(v.minX, v.maxX, L, c.x, startIsLow: true), y: v.maxY - T - margin)
        case "base": o = NSPoint(x: along(v.minX, v.maxX, L, c.x, startIsLow: true), y: v.minY + margin)
        default:
            o = NSPoint(x: min(max(c.x - size.width / 2, v.minX), v.maxX - size.width),
                        y: min(max(c.y - size.height / 2, v.minY), v.maxY - size.height))
        }
        let body = NSRect(origin: o, size: size)
        dock.place(body: body, edge: edge, horizontal: horiz, style: Settings.dockStyle, animated: animated)
        var cursor = gap      // distance from the start of the body to the next mascot's visible edge
        for (i, m) in shown.enumerated() {
            let e = ext[i], fr: NSRect
            if horiz {
                let nudge: CGFloat = edge == "topo" ? 2 : edge == "base" ? -2 : 0
                let cy = body.midY - (100 - (e.top + e.bottom) / 2) * u      // centre the visible shape across the dock
                fr = NSRect(x: body.minX + cursor - e.left * u, y: cy - h / 2 + nudge, width: w, height: h)
            } else {
                let nudge: CGFloat = edge == "esq" ? -2 : edge == "dir" ? 2 : 0
                let cx = body.midX + (100 - (e.left + e.right) / 2) * u
                fr = NSRect(x: cx - w / 2 + nudge, y: body.maxY - cursor + e.top * u - h, width: w, height: h)
            }
            cursor += sizes[i] + gap
            if animated { NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; m.panel.animator().setFrame(fr, display: true) } }
            else { m.panel.setFrame(fr, display: true) }
            m.panel.orderFrontRegardless()      // above the dock
            m.savePosition()
        }
    }

    // MARK: dragging the dock

    var dockDragStart: (dock: NSRect, mascots: [(Mascot, NSRect)])?

    func dockDragBegan() {
        mascots.forEach { $0.label.hide(); $0.bubble.hide() }
        dockDragStart = (dock.panel.frame, dockedMascots().map { ($0, $0.panel.frame) })
    }

    func dockDragged(_ dx: CGFloat, _ dy: CGFloat) {
        guard let s = dockDragStart else { return }
        dock.panel.setFrame(s.dock.offsetBy(dx: dx, dy: dy), display: true)
        for (m, f) in s.mascots { m.panel.setFrameOrigin(NSPoint(x: f.minX + dx, y: f.minY + dy)) }
    }

    /// Released near an allowed edge: glue to it (where along it depends on "Ao soltar na borda"). Anywhere else: float there.
    func dockDropped() {
        dockDragStart = nil
        let body = dock.bodyFrame
        let center = NSPoint(x: body.midX, y: body.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens[0]
        let v = screen.visibleFrame, snap: CGFloat = 60
        var near: [(String, CGFloat)] = [("esq", body.minX - v.minX), ("dir", v.maxX - body.maxX)]
        if Settings.dockAllEdges { near += [("topo", v.maxY - body.maxY), ("base", body.minY - v.minY)] }
        if Settings.dockSnap != "nunca", let best = near.min(by: { $0.1 < $1.1 }), best.1 < snap {
            Settings.dockEdge = best.0
            Settings.dockHorizontal = best.0 == "topo" || best.0 == "base"
        } else {
            Settings.dockEdge = "livre"
        }
        Settings.dockCenter = center
        applyDock(animated: true)
        rebuildMenu()
    }

    /// A mascot dropped back onto the dock takes the place it was dropped at; dropped elsewhere, the crew goes free.
    func mascotDropped(_ m: Mascot) {
        guard Settings.layout == "dock", dock.panel.frame.insetBy(dx: -40, dy: -40).contains(NSPoint(x: m.panel.frame.midX, y: m.panel.frame.midY)) else {
            userDragged(); return
        }
        let along = { (p: NSPanel) -> CGFloat in self.dock.shape.horizontal ? p.frame.midX : -p.frame.midY }   // left→right or top→bottom
        var order = dockedMascots().filter { $0 !== m }
        let idx = order.firstIndex { along($0.panel) > along(m.panel) } ?? order.count
        order.insert(m, at: idx)
        Settings.dockOrder = order.map { $0.id } + mascots.filter { !$0.isShown }.map { $0.id }
        applyDock(animated: true)
    }

    // MARK: talking to an agent

    /// "claude": a new Claude Code session in the Claude app with "@agent " already typed (not sent).
    /// "terminal": Terminal runs `claude --agent <agent>`, so the whole session is that agent.
    func openChat(with m: Mascot, in target: String) {
        let agent = m.callName
        guard !agent.isEmpty else { return }
        switch target {
        case "terminal": openTerminal(agent: agent)
        case "claude": openClaude(prompt: "@\(agent) ")
        default: openCrew("edit", id: m.id)
        }
    }

    /// Maestro coordinating the crew: in the Claude app with the team already mentioned, or as the Terminal session's agent.
    func callTeam(in target: String) {
        guard let lead = mascots.first(where: { $0.id == "lead" }) ?? mascots.first else { return }
        if target == "terminal" { openTerminal(agent: lead.callName); return }
        let others = mascots.filter { $0 !== lead && $0.data["file"] != nil }.map { "@\($0.callName)" }
        openClaude(prompt: "@\(lead.callName) coordena o time (\(others.joined(separator: ", "))) para: ")
    }

    /// A new Claude Code session in the Claude app with `prompt` already typed (not sent).
    func openClaude(prompt: String) {
        var c = URLComponents()
        c.scheme = "claude"
        c.host = "code"
        c.path = "/new"
        c.queryItems = [URLQueryItem(name: "q", value: prompt), URLQueryItem(name: "prompt", value: prompt), URLQueryItem(name: "source", value: "orbcrew")]
        if let url = c.url, NSWorkspace.shared.open(url) { return }
        NSSound.beep()
    }

    /// Terminal runs `claude --agent <agent>`, so the whole session is that agent.
    func openTerminal(agent: String) {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("orbcrew-\(agent).command")
        do {
            try "#!/bin/zsh -l\ncd ~\nexec claude --agent \(agent)\n".write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
        } catch { NSSound.beep() }
    }


    func clickMenuItem() -> NSMenuItem {
        let sub = NSMenu()
        for (key, label) in clickActions {
            let it = NSMenuItem(title: label, action: #selector(pickClick(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = key
            it.state = Settings.clickAction == key ? .on : .off
            sub.addItem(it)
        }
        let item = NSMenuItem(title: "Ao clicar no mascote", action: nil, keyEquivalent: "")
        item.submenu = sub
        return item
    }
    @objc func toggleBubbles() {
        Settings.bubbles.toggle()
        mascots.forEach { $0.updateBubble() }
        rebuildMenu()
    }
    @objc func pickClick(_ sender: NSMenuItem) {
        guard let k = sender.representedObject as? String else { return }
        Settings.clickAction = k
        rebuildMenu()
    }

    // MARK: dock menu

    func dockMenu() -> NSMenu {
        let menu = NSMenu()
        func choice(_ m: NSMenu, _ title: String, _ sel: Selector, _ value: String, _ on: Bool) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self
            it.representedObject = value
            it.state = on ? .on : .off
            m.addItem(it)
        }
        func sub(_ title: String, _ build: (NSMenu) -> Void) {
            let m = NSMenu()
            build(m)
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.submenu = m
            menu.addItem(it)
        }
        let inDock = Settings.layout == "dock"
        let head = NSMenuItem(title: "Posição do dock", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for (k, t) in dockEdges { choice(menu, t, #selector(pickDockEdge(_:)), k, inDock && Settings.dockEdge == k) }
        menu.addItem(.separator())
        sub("Ao soltar perto da borda") { m in
            for (k, t) in dockSnaps { choice(m, t, #selector(pickDockSnap(_:)), k, Settings.dockSnap == k) }
        }
        sub("Bordas que grudam") { m in
            choice(m, "Só esquerda e direita", #selector(pickDockEdgesAllowed(_:)), "laterais", !Settings.dockAllEdges)
            choice(m, "Todas (também topo e embaixo)", #selector(pickDockEdgesAllowed(_:)), "todas", Settings.dockAllEdges)
        }
        sub("Orientação ao flutuar") { m in
            choice(m, "Vertical", #selector(pickDockOrientation(_:)), "v", !Settings.dockHorizontal)
            choice(m, "Horizontal", #selector(pickDockOrientation(_:)), "h", Settings.dockHorizontal)
        }
        sub("Estilo") { m in
            for (k, t) in dockStyles { choice(m, t, #selector(pickDockStyle(_:)), k, Settings.dockStyle == k) }
        }
        menu.addItem(.separator())
        for tip in ["Arraste a aba para mover o dock", "Arraste um mascote para mudar a ordem"] {
            let it = NSMenuItem(title: tip, action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
        }
        return menu
    }
    func dockMenuItem() -> NSMenuItem {
        let it = NSMenuItem(title: "Dock", action: nil, keyEquivalent: "")
        it.submenu = dockMenu()
        return it
    }
    private func dockChanged() {
        if Settings.layout != "dock" { Settings.layout = "dock" }
        applyLayout()
        rebuildMenu()
    }
    @objc func pickDockEdge(_ sender: NSMenuItem) {
        guard let e = sender.representedObject as? String else { return }
        if e == "livre", Settings.layout == "dock", dock.panel.isVisible {
            let b = dock.bodyFrame
            Settings.dockCenter = NSPoint(x: b.midX, y: b.midY)
        }
        if e != "livre" { Settings.dockHorizontal = e == "topo" || e == "base" }
        Settings.dockEdge = e
        dockChanged()
    }
    @objc func pickDockSnap(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String else { return }
        Settings.dockSnap = s
        if s == "nunca", Settings.dockEdge != "livre" {
            let b = dock.bodyFrame
            Settings.dockCenter = NSPoint(x: b.midX, y: b.midY)
            Settings.dockEdge = "livre"
        }
        dockChanged()
    }
    @objc func pickDockEdgesAllowed(_ sender: NSMenuItem) {
        Settings.dockAllEdges = (sender.representedObject as? String) == "todas"
        if !Settings.dockAllEdges, Settings.dockEdge == "topo" || Settings.dockEdge == "base" {
            Settings.dockEdge = "dir"
            Settings.dockHorizontal = false
        }
        dockChanged()
    }
    @objc func pickDockOrientation(_ sender: NSMenuItem) {
        Settings.dockHorizontal = (sender.representedObject as? String) == "h"
        dockChanged()
    }
    @objc func pickDockStyle(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? String else { return }
        Settings.dockStyle = s
        dockChanged()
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
            case "pensando", "trabalhando", "esperando":
                if age > 30 * 60 { m.setState("acordado") }   // stale guard
                else if m.bubble.panel.isVisible { m.updateBubble() }   // follow the mascot when the dock moves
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
            // first line: the state; second line (optional): what the agent is doing, for the bubble
            let lines = raw.components(separatedBy: "\n")
            let s = lines[0].trimmingCharacters(in: .whitespaces).lowercased()
            let text = lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespaces) : ""
            apply(target: key.lowercased(), state: s, text: text)
        }
    }

    func apply(target: String, state: String, text: String = "") {
        if target == "_all" {
            // "esperando" only affects mascots that are busy; other states affect everyone
            for m in mascots where state != "esperando" || ["pensando", "trabalhando"].contains(m.state) { m.setActivity(state, text) }
            return
        }
        for m in mascots where m.aliases.map({ $0.lowercased() }).contains(target) { m.setActivity(state, text) }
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
        crewWindow?.refresh()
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
        menu.addItem(dockMenuItem())
        menu.addItem(clickMenuItem())
        let bub = NSMenuItem(title: "Balões do que os agentes fazem", action: #selector(toggleBubbles), keyEquivalent: "")
        bub.target = self
        bub.state = Settings.bubbles ? .on : .off
        menu.addItem(bub)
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
        let summon = NSMenuItem(title: "Mostrar ou esconder equipe", action: #selector(toggleCrew), keyEquivalent: "o")
        summon.keyEquivalentModifierMask = [.command, .option]
        summon.target = self
        menu.addItem(summon)
        add(menu, "Mostrar todos", #selector(showAll))
        add(menu, "Esconder todos", #selector(hideAll))
        add(menu, "Acordar todos", #selector(wakeAll))
        add(menu, "Pôr todos para dormir", #selector(sleepAll))
        add(menu, demoTimer == nil ? "Ver demonstração dos estados" : "Parar demonstração", #selector(toggleDemo))
        menu.addItem(.separator())
        add(menu, "Agentes…", #selector(openCrewWindow), key: "e")
        add(menu, "Novo mascote e agente…", #selector(newAgent), key: "n")
        add(menu, "Abrir o Orb Crew na web…", #selector(openAtelie))
        add(menu, "Editar configuração…", #selector(openConfig))
        add(menu, "Recarregar configuração", #selector(reload), key: "r")
        let login = NSMenuItem(title: "Abrir ao iniciar sessão", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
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
app.setActivationPolicy(.regular)   // shows in the Dock: click it to show/hide the crew
app.run()
