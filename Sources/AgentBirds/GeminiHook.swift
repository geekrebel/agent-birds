import Foundation

/// `agentbirds hook-gemini` — called by the Gemini desktop app's agent (Antigravity /
/// `agy`) through the hooks.json in ~/.gemini/config/plugins/agent-birds.
/// Payload keys are camelCase. Every hook must print a JSON object on stdout;
/// `{}` means "no opinion", so we never change what the agent does.
enum GeminiHook {
    static let bundle = "com.google.GeminiMacOS"

    static func run() {
        defer { print("{}") }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let conv = obj["conversationId"] as? String, !conv.isEmpty else { return }

        let event = obj["hookEventName"] as? String ?? ""
        let id = "gemini-" + conv.replacingOccurrences(of: "/", with: "_")
        let file = Paths.sessions.appendingPathComponent("\(id).json")
        try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        let existing: SessionRecord? = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) }

        let userInput = TextUtil.clean(obj["lastUserInput"] as? String ?? "")
        var state: PetState
        var message = existing?.message ?? ""

        switch event {
        case "SessionStart":
            state = existing?.state ?? .idle
        case "PreInvocation":
            // Fires before every model call in a turn; only the first flips state.
            if existing?.state == .working { return touch(existing!, file) }
            state = .working
            if !userInput.isEmpty { message = userInput }
        case "PostToolUse":
            if existing?.state == .working { return touch(existing!, file) }
            state = .working
        case "Stop":
            switch obj["terminationReason"] as? String ?? "" {
            case "USER_CANCELED":
                state = .idle
            case "ERROR", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED":
                state = .needsInput
                let err = obj["error"] as? String ?? ""
                message = TextUtil.clean("Stopped: " + (err.isEmpty ? (obj["terminationReason"] as? String ?? "") : err))
            default:
                state = .done
                message = lastModelText(obj["transcriptPath"] as? String) ?? "Finished"
            }
        default:
            return
        }

        let now = Date().timeIntervalSince1970
        let cwd = obj["cwd"] as? String ?? (obj["workspacePaths"] as? [String])?.first ?? existing?.cwd ?? ""
        let isScratchTask = cwd.contains("/.gemini/tasks/")
        var title = existing?.title
        if title == nil, !userInput.isEmpty { title = TextUtil.clean(userInput, max: 60) }

        let record = SessionRecord(
            id: id,
            cwd: cwd,
            project: isScratchTask || cwd.isEmpty ? "Gemini" : (cwd as NSString).lastPathComponent,
            state: state,
            message: message,
            since: existing?.state == state ? (existing?.since ?? now) : now,
            updated: now,
            appBundle: ProcessInfo.processInfo.environment["__CFBundleIdentifier"] ?? existing?.appBundle ?? bundle,
            termProgram: nil,
            source: "gemini",
            hostSessionId: nil,
            title: title
        )
        Hook.save(record, to: file)
    }

    private static func touch(_ r: SessionRecord, _ file: URL) {
        var r = r
        r.updated = Date().timeIntervalSince1970
        Hook.save(r, to: file)
    }

    /// Last PLANNER_RESPONSE (the model's reply text) in the Antigravity transcript.
    static func lastModelText(_ path: String?) -> String? {
        guard let path, let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let chunk: UInt64 = 512 * 1024
        try? h.seek(toOffset: size > chunk ? size - chunk : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let d = line.data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  o["type"] as? String == "PLANNER_RESPONSE",
                  let content = o["content"] as? String,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            return TextUtil.clean(content.replacingOccurrences(of: "**", with: ""))
        }
        return nil
    }
}
