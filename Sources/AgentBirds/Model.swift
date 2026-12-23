import Foundation

enum PetState: String, Codable {
    case idle
    case working
    case needsInput = "needs_input"
    case done
}

/// One file per agent session in ~/.agent-birds/sessions/<id>.json.
/// Written by `agentbirds hook`, read by the overlay app.
struct SessionRecord: Codable, Identifiable, Equatable {
    var id: String
    var cwd: String
    var project: String
    var state: PetState
    var message: String
    var since: Double      // when the current state began (epoch seconds)
    var updated: Double    // last hook event (epoch seconds)
    var appBundle: String? // GUI app the agent runs inside (for click-to-focus)
    var termProgram: String?
    var source: String     // "claude" for now; room for codex/gemini later
    var hostSessionId: String? = nil // Claude desktop app session id (local_…), for deep links
    var title: String? = nil         // fallback label (Gemini: first prompt)
    var prompt: String? = nil        // your last message to the agent, for bubble context
    var ended: Bool? = nil           // session closed; the pet stays only until you've seen it
}

enum Paths {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".agent-birds")
    static let sessions = root.appendingPathComponent("sessions")
    static let bin = root.appendingPathComponent("bin/agentbirds")
    static let pid = root.appendingPathComponent("app.pid")
    static let seen = root.appendingPathComponent("seen.json")
    static let order = root.appendingPathComponent("order.json")
    static let snooze = root.appendingPathComponent("snooze.json")
    static let birds = root.appendingPathComponent("birds.json")
    static let decks = root.appendingPathComponent("decks")
    static let names = root.appendingPathComponent("names.json")
    static let access = root.appendingPathComponent("accessibility.txt")
    static let dismissed = root.appendingPathComponent("dismissed.json")
    static let nag = root.appendingPathComponent("nag.json")
    static let claudeSettings = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")
}

enum TextUtil {
    /// Like `clean`, but keeps paragraphs and list items on their own lines. Drops code and tables.
    static func paragraphs(_ s: String, max: Int = 1200) -> String {
        var out: [String] = []
        var inCode = false
        for line in s.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") { inCode.toggle(); continue }
            if inCode || t.hasPrefix("|") || t.hasPrefix("---") { continue }
            if t.isEmpty { if out.last?.isEmpty == false { out.append("") }; continue }
            let item = t.replacingOccurrences(of: "^[-*•] +", with: "• ", options: .regularExpression)
            out.append(clean(item, max: max))
        }
        let joined = out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.count <= max ? joined : String(joined.prefix(max - 1)) + "…"
    }

    static func clean(_ s: String, max: Int = 500) -> String {
        let plain = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "#{1,6} ", with: "", options: .regularExpression)
        let collapsed = plain.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.count <= max { return collapsed }
        return String(collapsed.prefix(max - 1)) + "…"
    }
}

/// Stable hash (Swift's hashValue is randomized per launch).
func stableHash(_ s: String) -> Int {
    var h: UInt64 = 5381
    for b in s.utf8 { h = (h &* 33) ^ UInt64(b) }
    return Int(h % 1_000_000)
}
