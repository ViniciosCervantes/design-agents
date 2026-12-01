// Keeps one Claude Code agent file per mascot in ~/.claude/agents.
//
// The mascot's name is the agent's name: "Maestro" becomes `name: maestro`, and the file tells the
// agent "your name is Maestro". Renaming a mascot rewrites its file and removes the old one, so the
// agent answers to the new name in the next Claude Code session.
//
// Team agents are generated from the repo (~/design-agents/agents, or the copy bundled in the app);
// your own agents are generated from what you typed in the editor. Every generated file ends with
// a marker (<!-- orb-crew:<id> -->); files without it are never touched.

import Foundation

enum AgentSync {
    static let repoURL = "https://github.com/ViniciosCervantes/design-agents/blob/main/"
    static var agentsDir: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/agents", isDirectory: true) }
    static var repoDir: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("design-agents", isDirectory: true) }

    static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        var out = "", dash = false
        for ch in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(ch) && ch.isASCII { out.unicodeScalars.append(ch); dash = false }
            else if !dash && !out.isEmpty { out.append("-"); dash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "agente" : out
    }

    static func marker(_ id: String) -> String { "<!-- orb-crew:\(id) -->" }

    static func managedId(of url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let r = text.range(of: "<!-- orb-crew:", options: .backwards),
              let end = text.range(of: " -->", range: r.upperBound..<text.endIndex) else { return nil }
        return String(text[r.upperBound..<end.lowerBound])
    }

    /// Source text of a team agent: the repo clone if present (stays current with `git pull`), else the bundled copy.
    static func teamSource(file: String) -> String? {
        let fromRepo = repoDir.appendingPathComponent(file)
        if let t = try? String(contentsOf: fromRepo, encoding: .utf8) { return t }
        if let b = Bundle.main.resourceURL?.appendingPathComponent("agents").appendingPathComponent((file as NSString).lastPathComponent) {
            return try? String(contentsOf: b, encoding: .utf8)
        }
        return nil
    }

    static func persona(name: String, role: String, slug: String) -> String {
        "> **Your name is \(name).** You are the \(role) on this design team. When the user mentions or calls \(name) (or `\(slug)`), they mean you. Introduce yourself and sign your hand-offs as \(name)."
    }

    /// Builds the agent file for one crew entry.
    static func content(id: String, entry: [String: Any], slug: String) -> String {
        let name = (entry["name"] as? String ?? id).trimmingCharacters(in: .whitespaces)
        let role = entry["role"] as? String ?? "Meu agente"
        let model = (entry["model"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let does = (entry["does"] as? String ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)

        if let file = entry["file"] as? String, let src = teamSource(file: file) {
            var lines = src.components(separatedBy: "\n")
            var inFront = false, frontEnd = 0, sawModel = false
            for (i, line) in lines.enumerated() {
                if line == "---" { if !inFront && i == 0 { inFront = true; continue } else if inFront { frontEnd = i; break } }
                guard inFront else { continue }
                if line.hasPrefix("name:") { lines[i] = "name: \(slug)" }
                else if line.hasPrefix("description:") {
                    let original = line.dropFirst("description:".count).trimmingCharacters(in: .whitespaces)
                    lines[i] = "description: \(name) — \(original)"
                } else if line.hasPrefix("model:") { sawModel = true; lines[i] = model.isEmpty ? "\u{0}" : "model: \(model)" }
            }
            if !sawModel && !model.isEmpty && frontEnd > 0 { lines.insert("model: \(model)", at: frontEnd); frontEnd += 1 }
            lines = lines.filter { $0 != "\u{0}" }   // drop a model line the user cleared
            // Retitle and add the persona right after the first heading.
            if let h = lines.firstIndex(where: { $0.hasPrefix("# ") }) {
                lines[h] = "# \(name) — \(role)"
                lines.insert(contentsOf: ["", persona(name: name, role: role, slug: slug)], at: h + 1)
            }
            var text = lines.joined(separator: "\n")
            text = text.replacingOccurrences(of: "](../", with: "](\(repoURL)")   // repo-relative links still work from ~/.claude/agents
            return text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + marker(id) + "\n"
        }

        // Your own agent, from the editor.
        let desc = does.isEmpty ? "\(name) — \(role)." : "\(name) — \(does)"
        return """
        ---
        name: \(slug)
        description: \(desc)
        \(model.isEmpty ? "" : "model: \(model)\n")---

        # \(name) — \(role)

        \(persona(name: name, role: role, slug: slug))

        ## Role

        \(does.isEmpty ? "Help the user with the work described by your name and role." : does)

        ## Workflow

        1. Read the request and the available context before acting.
        2. Do the work this role owns. Record decisions, evidence, and open items.
        3. Hand off with what was verified and what still needs validation.

        \(marker(id))

        """
    }

    /// Writes every crew member's agent file and removes stale ones. Returns id → agent name (slug).
    @discardableResult
    static func sync(_ crew: [(id: String, data: [String: Any])]) -> [String: String] {
        let fm = FileManager.default
        try? fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        let existing = (try? fm.contentsOfDirectory(at: agentsDir, includingPropertiesForKeys: nil)) ?? []

        // Earlier installs linked the repo files directly; the generated files replace them.
        for url in existing {
            if let dest = try? fm.destinationOfSymbolicLink(atPath: url.path), dest.contains("design-agents/agents/") { try? fm.removeItem(at: url) }
        }

        var result: [String: String] = [:], written = Set<String>()
        for (id, entry) in crew {
            var s = slug(entry["name"] as? String ?? id)
            var target = agentsDir.appendingPathComponent("\(s).md")
            // never overwrite a file we don't manage, or another mascot's file
            var n = 2
            while (fm.fileExists(atPath: target.path) && managedId(of: target) != id) || written.contains(target.lastPathComponent) {
                s = "\(slug(entry["name"] as? String ?? id))-\(n)"; n += 1
                target = agentsDir.appendingPathComponent("\(s).md")
            }
            let text = content(id: id, entry: entry, slug: s)
            if (try? String(contentsOf: target, encoding: .utf8)) != text { try? text.write(to: target, atomically: true, encoding: .utf8) }
            written.insert(target.lastPathComponent)
            result[id] = s
        }
        // Renamed or deleted mascots: drop files we manage that are no longer current.
        for url in (try? fm.contentsOfDirectory(at: agentsDir, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "md" {
            if managedId(of: url) != nil && !written.contains(url.lastPathComponent) { try? fm.removeItem(at: url) }
        }
        return result
    }
}
