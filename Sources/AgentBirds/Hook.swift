import Foundation

/// `agentbirds hook` — called by Claude Code hooks with the event JSON on stdin.
/// Must be fast, silent, and always exit 0 so it never disturbs the agent.
enum Hook {
    static func run() {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sid = obj["session_id"] as? String, !sid.isEmpty else { return }

        let event = obj["hook_event_name"] as? String ?? ""
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        let safe = sid.replacingOccurrences(of: "/", with: "_")
        let file = Paths.sessions.appendingPathComponent("\(safe).json")

        if event == "SessionEnd" {
            // A result you haven't seen keeps its pet (the overlay removes it once seen);
            // anything else goes straight away.
            if var r = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(SessionRecord.self, from: $0) }),
               r.state == .needsInput || r.state == .done {
                r.ended = true
                save(r, to: file)
            } else {
                try? fm.removeItem(at: file)
            }
            return
        }

        let existing: SessionRecord? = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) }

        var state: PetState
        var message = existing?.message ?? ""

        switch event {
        case "SessionStart":
            state = existing?.state ?? .idle
        case "UserPromptSubmit":
            state = .working
            // Background-task notices arrive as prompts too; keep your own last words.
            let prompt = obj["prompt"] as? String ?? ""
            message = prompt.hasPrefix("<") ? existing?.prompt ?? "" : TextUtil.clean(prompt)
        case "PreToolUse":
            // Only registered for tools that block on the user.
            let tool = obj["tool_name"] as? String ?? ""
            let input = obj["tool_input"] as? [String: Any] ?? [:]
            state = .needsInput
            if tool == "AskUserQuestion",
               let qs = input["questions"] as? [[String: Any]],
               let q = qs.first?["question"] as? String {
                message = TextUtil.clean(q)
            } else if tool == "ExitPlanMode" {
                message = "Plan ready for your review"
            } else {
                message = "Waiting on you (\(tool))"
            }
        case "PostToolUse":
            // Back to work after a permission prompt / question was answered.
            if var e = existing, e.state == .working {
                // Long turn: refresh `updated` (at most once a minute) so it doesn't count as idle.
                let t = Date().timeIntervalSince1970
                if t - e.updated > 60 { e.updated = t; save(e, to: file) }
                return
            }
            // No record: you clicked its pet away. It comes back when it finishes or needs you.
            if existing == nil { return }
            state = .working
        case "Notification":
            // The idle "waiting for your input" ping after a finished turn
            // shouldn't replace the turn summary.
            if existing?.state == .done { return }
            state = .needsInput
            message = TextUtil.clean(obj["message"] as? String ?? "Needs your attention")
        case "Stop":
            state = .done
            message = (obj["last_assistant_message"] as? String).map { TextUtil.paragraphs($0) }
                ?? lastAssistantText(obj["transcript_path"] as? String)
                ?? "Finished"
        default:
            return
        }

        let now = Date().timeIntervalSince1970
        let cwd = obj["cwd"] as? String ?? existing?.cwd ?? ""
        let env = ProcessInfo.processInfo.environment
        var record = SessionRecord(
            id: sid,
            cwd: cwd,
            project: cwd.isEmpty ? "agent" : (cwd as NSString).lastPathComponent,
            state: state,
            message: message,
            since: existing?.state == state ? (existing?.since ?? now) : now,
            updated: now,
            appBundle: env["__CFBundleIdentifier"] ?? existing?.appBundle,
            termProgram: env["TERM_PROGRAM"] ?? existing?.termProgram,
            source: "claude",
            hostSessionId: env["CLAUDE_CODE_HOST_SESSION_ID"] ?? existing?.hostSessionId
        )
        record.prompt = event == "UserPromptSubmit" && !(obj["prompt"] as? String ?? "").hasPrefix("<")
            ? TextUtil.clean(obj["prompt"] as? String ?? "", max: 200) : existing?.prompt
        save(record, to: file)
    }

    static func save(_ record: SessionRecord, to file: URL) {
        if let out = try? JSONEncoder().encode(record) {
            try? out.write(to: file, options: .atomic)
        }
    }

    /// Fallback: last assistant text block from the tail of the JSONL transcript.
    static func lastAssistantText(_ path: String?) -> String? {
        guard let path, let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let chunk: UInt64 = 512 * 1024
        try? h.seek(toOffset: size > chunk ? size - chunk : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let d = line.data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  o["type"] as? String == "assistant",
                  let msg = o["message"] as? [String: Any],
                  let content = msg["content"] as? [[String: Any]] else { continue }
            let texts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            let joined = texts.joined(separator: " ")
            if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return TextUtil.paragraphs(joined)
            }
        }
        return nil
    }
}
