// The create/edit window: editor.html in a WKWebView, talking to the app through `orbcrew` messages.
//   ready  → the app sends init({mode, id, team, agent, taken})
//   save   → the app writes crew.json, regenerates the agent files, and closes the window
//   delete → asks for confirmation, removes the mascot and its agent file
//   cancel → closes

import Cocoa
import WebKit

final class EditorWindow: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    let window: NSWindow
    let web: WKWebView
    let mode: String
    let id: String?
    weak var app: AppDelegate?
    var onClose: (() -> Void)?

    init(mode: String, id: String?, app: AppDelegate) {
        self.mode = mode
        self.id = id
        self.app = app
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 760),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(calibratedRed: 0.086, green: 0.086, blue: 0.094, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.level = Layer.editor
        window.isReleasedWhenClosed = false

        let config = WKWebViewConfiguration()
        web = WKWebView(frame: window.contentView!.bounds, configuration: config)
        web.autoresizingMask = [.width, .height]
        web.setValue(false, forKey: "drawsBackground")
        super.init()
        config.userContentController.add(self, name: "orbcrew")
        window.contentView?.addSubview(web)
        window.delegate = self

        let res = Bundle.main.resourceURL!
        web.loadFileURL(res.appendingPathComponent("editor.html"), allowingReadAccessTo: res)
    }

    func show() {
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func js(_ code: String) { web.evaluateJavaScript(code, completionHandler: nil) }
    func jsonString(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String, let app else { return }
        switch action {
        case "ready":
            var payload: [String: Any] = ["mode": mode, "taken": app.takenNames(except: id)]
            if let id, let entry = app.crewEntry(id) {
                payload["id"] = id
                payload["team"] = entry["file"] != nil
                payload["agent"] = entry.filter { ["name", "does", "role", "model", "body", "eyes", "visor", "color", "lens"].contains($0.key) }
            }
            js("init(\(jsonString(payload)))")
        case "save":
            guard let agent = body["agent"] as? [String: Any] else { return }
            if let err = app.saveAgent(mode: mode, id: id, fields: agent) {
                js("saved(\(jsonString(["ok": false, "error": err])))")
            } else {
                window.close()
            }
        case "delete":
            guard let id else { return }
            let alert = NSAlert()
            alert.messageText = "Excluir \(app.crewEntry(id)?["name"] as? String ?? "este agente")?"
            alert.informativeText = "O mascote e o arquivo do agente em ~/.claude/agents serão apagados. Não dá para desfazer."
            alert.addButton(withTitle: "Excluir")
            alert.addButton(withTitle: "Cancelar")
            alert.alertStyle = .warning
            alert.beginSheetModal(for: window) { [weak self] resp in
                guard resp == .alertFirstButtonReturn else { return }
                app.deleteAgent(id)
                self?.window.close()
            }
        default:
            window.close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "orbcrew")
        onClose?()
    }
}
