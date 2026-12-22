import Foundation

/// `agentbirds install-hooks` / `uninstall-hooks`: copies this binary to
/// ~/.agent-birds/bin and merges hook entries into ~/.claude/settings.json
/// (a timestamped backup is written first).
enum Installer {
    static let marker = "agentbirds' hook"

    static let events: [(name: String, matcher: String?)] = [
        ("SessionStart", nil),
        ("UserPromptSubmit", nil),
        ("Notification", nil),
        ("Stop", nil),
        ("SessionEnd", nil),
        ("PreToolUse", "AskUserQuestion|ExitPlanMode"),
        ("PostToolUse", "*"),
    ]

    static func install() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.bin.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        if me.path != Paths.bin.path {
            // Copy to a temp file, then rename over the old one in a single step,
            // so nothing (launchd, a hook) ever sees a half-written binary.
            let tmp = Paths.bin.deletingLastPathComponent().appendingPathComponent(".agentbirds.tmp")
            try? fm.removeItem(at: tmp)
            do {
                try fm.copyItem(at: me, to: tmp)
                SignTool.signStable(tmp)
                if rename(tmp.path, Paths.bin.path) != 0 { throw CocoaError(.fileWriteUnknown) }
            } catch { print("Could not copy binary: \(error)"); exit(1) }
        }
        print("Installed binary at \(Paths.bin.path)")

        var settings = readSettings()
        let before = settings as NSDictionary
        var hooks = stripOurs(settings["hooks"] as? [String: Any] ?? [:])
        let command = "'\(Paths.bin.path)' hook"
        for e in events {
            var list = hooks[e.name] as? [[String: Any]] ?? []
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if let m = e.matcher { entry["matcher"] = m }
            list.append(entry)
            hooks[e.name] = list
        }
        settings["hooks"] = hooks
        if before.isEqual(to: settings) {
            print("Claude Code hooks already up to date; settings.json left untouched.")
        } else {
            backup()
            writeSettings(settings)
            print("Hooks added to \(Paths.claudeSettings.path). New Claude Code sessions will report to Agent Birds.")
        }
        installGemini()
    }

    static let geminiPlugin = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".gemini/config/plugins/agent-birds")

    /// Gemini desktop app agent: a local plugin whose hooks.json calls `agentbirds hook-gemini`.
    static func installGemini() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: geminiPlugin.deletingLastPathComponent().path) else {
            print("No ~/.gemini/config/plugins folder; skipping Gemini."); return
        }
        try? fm.createDirectory(at: geminiPlugin, withIntermediateDirectories: true)
        let cmd = "'\(Paths.bin.path)' hook-gemini"
        let handler: [String: Any] = ["type": "command", "command": cmd, "timeout": 5]
        let hooks: [String: Any] = ["agent-birds": [
            "SessionStart": [handler],
            "PreInvocation": [handler],
            "PostToolUse": [["matcher": "*", "hooks": [handler]]],
            "Stop": [handler],
        ]]
        let manifest: [String: Any] = [
            "name": "agent-birds",
            "displayName": "Agent Birds",
            "description": "Reports agent status to the Agent Birds desktop overlay. Never changes what the agent does.",
        ]
        let opts: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? JSONSerialization.data(withJSONObject: manifest, options: opts)
            .write(to: geminiPlugin.appendingPathComponent("plugin.json"))
        try? JSONSerialization.data(withJSONObject: hooks, options: opts)
            .write(to: geminiPlugin.appendingPathComponent("hooks.json"))
        print("Gemini plugin written to \(geminiPlugin.path). New Gemini agent sessions will report to Agent Birds.")
    }

    static func uninstall() {
        var settings = readSettings()
        let before = settings as NSDictionary
        let hooks = stripOurs(settings["hooks"] as? [String: Any] ?? [:])
        if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }
        if !before.isEqual(to: settings) { backup(); writeSettings(settings) }
        try? FileManager.default.removeItem(at: geminiPlugin)
        print("Agent Birds hooks removed (Claude Code settings and Gemini plugin).")
    }

    private static func stripOurs(_ hooks: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (event, value) in hooks {
            guard let list = value as? [[String: Any]] else { out[event] = value; continue }
            let kept = list.filter { entry in
                let inner = entry["hooks"] as? [[String: Any]] ?? []
                return !inner.contains { ($0["command"] as? String ?? "").contains(marker) }
            }
            if !kept.isEmpty { out[event] = kept }
        }
        return out
    }

    private static func readSettings() -> [String: Any] {
        guard let d = try? Data(contentsOf: Paths.claudeSettings) else { return [:] }
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            print("~/.claude/settings.json is not valid JSON; refusing to edit it."); exit(1)
        }
        return o
    }

    private static func backup() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: Paths.claudeSettings.path) else { return }
        let ts = Int(Date().timeIntervalSince1970)
        let dest = Paths.claudeSettings.deletingLastPathComponent()
            .appendingPathComponent("settings.json.agentbirds-backup-\(ts)")
        try? fm.copyItem(at: Paths.claudeSettings, to: dest)
        print("Backup: \(dest.path)")
    }

    private static func writeSettings(_ s: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        try? d.write(to: Paths.claudeSettings, options: .atomic)
    }
}

/// `agentbirds demo` writes fake sessions so the overlay can be tried without agents.
enum Demo {
    static func write() {
        try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        let now = Date().timeIntervalSince1970
        let samples: [(String, String, PetState, String, Double)] = [
            ("demo-1", "garden-app", .needsInput, "Should I run the database migration on staging now?", 40),
            ("demo-2", "bookkeeping", .done, "Finished reconciling November invoices. 3 need a manual look.", 13 * 60),
            ("demo-3", "news-site", .working, "Refactor the feed ranking job", 90),
            ("demo-4", "map-tiles", .idle, "All tests passing.", 50 * 60),
        ]
        for (id, project, state, msg, age) in samples {
            let r = SessionRecord(id: id, cwd: "/tmp/\(project)", project: project, state: state, message: msg,
                                  since: now - age, updated: now - min(age, 60),
                                  appBundle: "com.anthropic.claudefordesktop", termProgram: nil, source: "claude")
            if let d = try? JSONEncoder().encode(r) {
                try? d.write(to: Paths.sessions.appendingPathComponent("\(id).json"), options: .atomic)
            }
        }
        print("Wrote 4 demo sessions. Remove with: agentbirds clear-demo")
    }

    static func clear() {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: Paths.sessions.path)) ?? [] where f.hasPrefix("demo-") {
            try? fm.removeItem(at: Paths.sessions.appendingPathComponent(f))
        }
    }
}

enum SignTool {
    /// Sign with the user's Apple Development certificate when there is one. A stable
    /// signature lets macOS keep the Accessibility permission across rebuilds (an ad-hoc
    /// signature changes every build, and launchd sometimes refuses a fresh one).
    static func signStable(_ url: URL) {
        func run(_ path: String, _ args: [String]) -> (Int32, String) {
            let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
            guard (try? p.run()) != nil else { return (-1, "") }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            return (p.terminationStatus, out)
        }
        let (_, ids) = run("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"])
        guard let line = ids.split(separator: "\n").first(where: { $0.contains("\"Apple Development:") }),
              let hash = line.split(separator: " ").first(where: { $0.count == 40 }) else {
            // Without a certificate, macOS ties the Accessibility permission to one exact build.
            // This rule ties it to the app's identifier (and its path) instead, so updates keep
            // it. The trade-off: whatever replaces this file under that identifier keeps it too.
            let id = "com.agentbirds.overlay"
            let (status, out) = run("/usr/bin/codesign", ["-f", "-s", "-", "--identifier", id,
                                                          "-r=designated => identifier \"\(id)\"", url.path])
            print(status == 0 ? "Signed so that updates keep the Accessibility permission." : "Signing failed: \(out)")
            return
        }
        let (status, out) = run("/usr/bin/codesign", ["-f", "-s", String(hash), "--identifier", "com.agentbirds.overlay", url.path])
        print(status == 0 ? "Signed with your Apple Development certificate." : "Signing failed, keeping ad-hoc: \(out)")
    }
}
