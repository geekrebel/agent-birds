import AppKit
import ApplicationServices

/// Ordinary Claude app chats (Chat mode, not Code) run on Anthropic's servers and
/// run no hooks. While the app is in Chat mode its sidebar lists each chat with a
/// status ("Running", "Unread response", "Awaiting input", "Something went wrong"),
/// readable through the Accessibility API. In Code mode the chat list isn't drawn,
/// but the "Claude" mode button gains a hint (e.g. "Claude, unread response") when a
/// chat has something new. We turn that into session files like the hooks write.
enum ClaudeChats {
    static let prefix = "claudechat-"
    private static var lastPoll: Double = 0
    private static var firstScanDone = false

    struct Chat { let title: String; let status: String }

    enum Mode { case chat, code, unknown }

    static func id(for title: String) -> String { prefix + String(stableHash(title)) }

    /// Chats whose pet you clicked away, with the state it had. The pet returns when that changes.
    private static var dismissed: [String: String] = (try? Data(contentsOf: Paths.dismissed))
        .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] {
        didSet { if let d = try? JSONEncoder().encode(dismissed) { try? d.write(to: Paths.dismissed, options: .atomic) } }
    }
    static func dismiss(_ r: SessionRecord) { dismissed[r.id] = r.state.rawValue }

    private static var askedPid: pid_t = 0

    /// The Claude app only shows other apps its contents once asked; ask again after it restarts.
    static func askToExpose(_ app: NSRunningApplication) {
        guard askedPid != app.processIdentifier else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        if AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success {
            askedPid = app.processIdentifier
        }
    }

    /// Call often; scans at most every 4 seconds.
    static func poll(now: Double) {
        guard now - lastPoll >= 4, FocusWatch.permitted else { return }
        lastPoll = now
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: FocusWatch.claudeBundle).first
        else { return }
        askToExpose(app)
        let (mode, chats, modeHint) = scan(app)
        switch mode {
        case .chat: apply(chats, now: now)
        case .code: if !modeHint.isEmpty { markRunningProbablyDone(now: now, hint: modeHint) }
        case .unknown: break
        }
    }

    // MARK: reading the window

    private static func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, a as CFString, &v)
        return v
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    private static func text(_ e: AXUIElement) -> String {
        let t = attr(e, kAXTitleAttribute) as? String ?? ""
        return t.isEmpty ? (attr(e, kAXDescriptionAttribute) as? String ?? "") : t
    }

    /// Mode, the sidebar chats (Chat mode only), and the hint on the "Claude" mode
    /// button (Code mode only; empty when there's none).
    static func scan(_ app: NSRunningApplication) -> (Mode, [Chat], String) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        guard let windows = attr(axApp, kAXWindowsAttribute) as? [AXUIElement] else { return (.unknown, [], "") }
        var mode = Mode.unknown
        var chats: [Chat] = []
        var hint = ""
        var budget = 3000

        func walk(_ el: AXUIElement, _ depth: Int) {
            budget -= 1
            guard budget > 0, depth < 40 else { return }
            let role = attr(el, kAXRoleAttribute) as? String ?? ""
            let label = text(el)
            if role == "AXWebArea" {
                if label.hasSuffix(" - Claude Code") || label.hasSuffix(" – Claude Code") { mode = .code }
                else if label.hasSuffix(" - Claude") || label.hasSuffix(" – Claude") || label == "Claude" { mode = .chat }
            }
            if role == "AXRadioButton", label.hasPrefix("Claude, ") {
                hint = String(label.dropFirst("Claude, ".count))
            }
            // The chat pane itself can be huge; the sidebar is all we need.
            if role == "AXGroup", label == "Primary pane" { return }
            let kids = children(el)
            // A chat row is a link whose sibling is "More options for <title>".
            let menus = Set(kids.compactMap { k -> String? in
                let t = text(k)
                return t.hasPrefix("More options for ") ? String(t.dropFirst("More options for ".count)) : nil
            })
            for k in kids {
                if !menus.isEmpty, attr(k, kAXRoleAttribute) as? String == "AXLink" {
                    let full = text(k)
                    if let title = menus.first(where: { full == $0 || full.hasPrefix($0 + " ") }) {
                        let status = String(full.dropFirst(title.count)).trimmingCharacters(in: .whitespaces)
                        chats.append(Chat(title: title, status: status))
                        continue
                    }
                }
                walk(k, depth + 1)
            }
        }
        for w in windows { walk(w, 0) }
        return (mode, chats, hint)
    }

    // MARK: session files

    private static func file(_ id: String) -> URL { Paths.sessions.appendingPathComponent("\(id).json") }

    private static func load(_ id: String) -> SessionRecord? {
        (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) }
    }

    private static func existing() -> [SessionRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Paths.sessions.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }
            .compactMap { load(String($0.dropLast(5))) }
    }

    /// Scheduled chats show how often they run in the sidebar ("Weekly Unread response"),
    /// or say so in their title ("Email drafts (hourly)").
    static func isScheduled(_ c: Chat) -> Bool {
        let often = "hourly|daily|weekdays|weekly|monthly|yearly|custom"
        return c.status.range(of: "^(\(often))\\b", options: [.regularExpression, .caseInsensitive]) != nil
            || c.title.range(of: "\\((\(often))\\)", options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func apply(_ chats: [Chat], now: Double) {
        let first = !firstScanDone
        firstScanDone = true
        var listed: Set<String> = []
        for c in chats {
            let id = id(for: c.title)
            if listed.contains(id) { continue }   // same title twice: first (newest) wins
            listed.insert(id)
            if !Prefs.shared.showScheduled, isScheduled(c) {
                if load(id) != nil { try? FileManager.default.removeItem(at: file(id)) }
                continue
            }
            let s = c.status.lowercased()
            let state: PetState?
            let message: String
            if s.contains("running") { state = .working; message = "Claude is answering…" }
            else if s.contains("awaiting input") { state = .needsInput; message = "Claude is waiting for your input." }
            else if s.contains("went wrong") { state = .needsInput; message = "Something went wrong in this chat." }
            else if s.contains("unread") { state = .done; message = "Claude replied. You haven't read it yet." }
            else { state = nil; message = "" }

            if let gone = dismissed[id] {
                if gone == state?.rawValue { continue }
                dismissed[id] = nil
            }
            let old = load(id)
            guard let state else {
                // No status any more: you've read it (or it's an old, quiet chat).
                if old != nil { try? FileManager.default.removeItem(at: file(id)) }
                continue
            }
            if let old, old.state == state {
                // Unchanged; keep it from timing out while the app still shows it.
                if now - old.updated > 600 { var r = old; r.updated = now; Hook.save(r, to: file(id)) }
                continue
            }
            // A reply already waiting when Agent Birds first looked: show it, but quietly.
            let since = (first && old == nil && state != .working) ? now - 1900 : now
            let r = SessionRecord(
                id: id, cwd: "", project: "Claude chat", state: state, message: message,
                since: since, updated: now, appBundle: FocusWatch.claudeBundle, termProgram: nil,
                source: "claude-chat", hostSessionId: nil, title: c.title, prompt: old?.prompt
            )
            Hook.save(r, to: file(id))
        }
        // Chats that dropped out of the list while answering were deleted or scrolled away.
        for r in existing() where !listed.contains(r.id) && r.state == .working && now - r.updated > 60 {
            try? FileManager.default.removeItem(at: file(r.id))
        }
    }

    /// In Code mode we can't see the chat list, only a hint on the "Claude" button.
    /// Treat any hint as "a chat that was answering has finished".
    private static func markRunningProbablyDone(now: Double, hint: String) {
        for var r in existing() where r.state == .working {
            r.state = .done
            r.since = now
            r.updated = now
            r.message = "Claude has probably replied (the Chat tab says “\(hint)”)."
            Hook.save(r, to: file(r.id))
        }
    }

    // MARK: opening a chat

    /// Bring Claude forward, switch to Chat mode if needed, and click the chat's row.
    static func open(title: String) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: FocusWatch.claudeBundle).first
        else { return }
        app.activate()
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        func find(_ match: (String, String) -> Bool) -> AXUIElement? {
            var budget = 3000
            var hit: AXUIElement?
            func walk(_ el: AXUIElement, _ depth: Int) {
                budget -= 1
                guard hit == nil, budget > 0, depth < 40 else { return }
                let role = attr(el, kAXRoleAttribute) as? String ?? ""
                let label = text(el)
                if match(role, label) { hit = el; return }
                if role == "AXGroup", label == "Primary pane" { return }
                for k in children(el) { walk(k, depth + 1) }
            }
            for w in attr(axApp, kAXWindowsAttribute) as? [AXUIElement] ?? [] { walk(w, 0) }
            return hit
        }
        func clickRow() -> Bool {
            guard let row = find({ role, label in role == "AXLink" && (label == title || label.hasPrefix(title + " ")) })
            else { return false }
            AXUIElementPerformAction(row, kAXPressAction as CFString)
            return true
        }
        // The window (or its sidebar, after switching modes) may take a moment to appear:
        // look right away, then ten times a second until the row is there.
        var switched = false
        func attempt(_ left: Int) {
            if clickRow() || left == 0 { return }
            if !switched, let mode = find({ role, label in role == "AXRadioButton" && (label == "Claude" || label.hasPrefix("Claude, ")) }) {
                switched = true
                AXUIElementPerformAction(mode, kAXPressAction as CFString)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { attempt(left - 1) }
        }
        attempt(40)
    }
}
