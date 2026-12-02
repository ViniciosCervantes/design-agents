// The Orb Crew window: crew.html in a WKWebView. A sidebar lists the agents; the main pane creates a new
// agent (with suggestions) or edits the selected one.
//
// Each agent also has a decisions log at ~/design-agents/decisions/<agent>.md (the user's design choices the
// agent records while it works); the page shows it read-only in the agent's "Decisões" tab.
//
// Page → app (`orbcrew` messages): ready · save · delete · claudeApp · callTeam · openDecisions · revealDecisions
// App → page: update(crew) · showView(view, id) · saved(result)

import Cocoa
import WebKit

final class CrewWindow: NSObject, WKScriptMessageHandler, NSWindowDelegate, WKNavigationDelegate {
    let window: NSWindow
    let web: WKWebView
    weak var app: AppDelegate?
    private var ready = false
    private var pending: (String, String?)?       // a view asked for before the page loaded

    init(app: AppDelegate) {
        self.app = app
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Orb Crew"
        window.minSize = NSSize(width: 720, height: 520)
        window.backgroundColor = NSColor(calibratedRed: 0.078, green: 0.078, blue: 0.086, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        if !window.setFrameUsingName("OrbCrewMain") { window.center() }
        window.setFrameAutosaveName("OrbCrewMain")

        let config = WKWebViewConfiguration()
        web = WKWebView(frame: window.contentView!.bounds, configuration: config)
        web.autoresizingMask = [.width, .height]
        web.setValue(false, forKey: "drawsBackground")
        super.init()
        config.userContentController.add(self, name: "orbcrew")
        web.navigationDelegate = self
        window.contentView?.addSubview(web)
        window.delegate = self

        let res = Bundle.main.resourceURL!
        web.loadFileURL(res.appendingPathComponent("crew.html"), allowingReadAccessTo: res)

        // agents write their decision logs while they work: pick up changes while the window is open
        watchTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.window.isVisible, let app = self.app else { return }
            let sig = self.decisionsSignature(app.mascots.map { $0.callName })
            if sig != self.lastSignature { self.refresh() }
        }
    }

    private var watchTimer: Timer?
    private var lastSignature = ""

    static var decisionsDir: URL { AgentSync.repoDir.appendingPathComponent("decisions", isDirectory: true) }
    static func decisionsFile(_ agent: String) -> URL { decisionsDir.appendingPathComponent("\(agent).md") }

    /// Modification dates of every decisions file, so the window only re-sends the crew when one changed.
    private func decisionsSignature(_ agents: [String]) -> String {
        agents.map { a -> String in
            let date = (try? FileManager.default.attributesOfItem(atPath: Self.decisionsFile(a).path)[.modificationDate] as? Date) ?? nil
            return "\(a):\(date?.timeIntervalSince1970 ?? 0)"
        }.joined(separator: "|")
    }

    /// view: "new", or "edit" with the agent's id. Without a view it just comes to the front.
    func show(_ view: String? = nil, id: String? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        guard let view else { return }
        if ready { js("showView(\(json(view)), \(json(id ?? "")))") } else { pending = (view, id) }
    }

    func js(_ code: String) { web.evaluateJavaScript(code, completionHandler: nil) }
    func json(_ v: Any) -> String {
        if let s = v as? String { return (try? String(data: JSONSerialization.data(withJSONObject: [s]), encoding: .utf8)).map { String($0.dropFirst().dropLast()) } ?? "\"\"" }
        guard JSONSerialization.isValidJSONObject(v), let d = try? JSONSerialization.data(withJSONObject: v), let s = String(data: d, encoding: .utf8) else { return "null" }
        return s
    }

    /// Sends the whole crew with each agent's current state.
    func refresh() {
        guard ready, let app else { return }
        let list: [[String: Any]] = app.mascots.map { m in
            var d = m.data.filter { ["does", "model", "body", "eyes", "visor", "color", "lens"].contains($0.key) }
            d["id"] = m.id
            d["name"] = m.name
            d["role"] = m.role
            d["agent"] = m.callName
            d["team"] = m.data["file"] != nil
            d["state"] = m.state
            d["visible"] = m.isShown
            let file = Self.decisionsFile(m.callName)
            d["decisions"] = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            d["decisionsPath"] = file.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
            return d
        }
        lastSignature = decisionsSignature(app.mascots.map { $0.callName })
        js("update(\(json(list)))")
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String, let app else { return }
        let id = body["id"] as? String
        let m = id.flatMap { i in app.mascots.first { $0.id == i } }
        switch action {
        case "ready":
            ready = true
            refresh()
            if let (v, i) = pending { pending = nil; js("showView(\(json(v)), \(json(i ?? "")))") }
        case "save":
            guard let agent = body["agent"] as? [String: Any] else { return }
            let mode = body["mode"] as? String ?? "new"
            if let err = app.saveAgent(mode: mode, id: mode == "edit" ? id : nil, fields: agent) {
                js("saved(\(json(["ok": false, "error": err])))")
            } else {
                let name = (agent["name"] as? String ?? "").lowercased()
                let saved = app.mascots.first { $0.name.lowercased() == name }
                js("saved(\(json(["ok": true, "id": saved?.id ?? ""])))")
            }
        case "delete":
            guard let id else { return }
            let alert = NSAlert()
            alert.messageText = "Excluir \(m?.name ?? "este agente")?"
            alert.informativeText = "O mascote e o arquivo do agente em ~/.claude/agents serão apagados. Não dá para desfazer."
            alert.addButton(withTitle: "Excluir")
            alert.addButton(withTitle: "Cancelar")
            alert.alertStyle = .warning
            alert.beginSheetModal(for: window) { resp in
                guard resp == .alertFirstButtonReturn else { return }
                app.deleteAgent(id)
            }
        case "claudeApp": if let m { app.openClaude(prompt: "@\(m.callName) ") }
        case "callTeam": app.callTeam(in: "claude")
        case "openDecisions", "revealDecisions":
            guard let m else { return }
            let file = Self.decisionsFile(m.callName)
            if !FileManager.default.fileExists(atPath: file.path) {
                // start an empty log so there is something to open; the agent fills it in as it works
                try? FileManager.default.createDirectory(at: Self.decisionsDir, withIntermediateDirectories: true)
                try? "# Decisões — \(m.name)\n\nRegistro das escolhas e correções que valem para o trabalho de \(m.name).\n".write(to: file, atomically: true, encoding: .utf8)
                refresh()
            }
            if action == "revealDecisions" { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            else { NSWorkspace.shared.open(file) }
        default: break
        }
    }

    // never navigate the window away from the app page
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.navigationType == .linkActivated ? .cancel : .allow)
    }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }
}
