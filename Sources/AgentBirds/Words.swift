import Foundation
import NaturalLanguage

/// Turns session titles and replies into something you can read at a glance.
/// Runs on this Mac only.
enum Words {
    /// Words that say nothing about which piece of work it is.
    private static let vague: Set<String> = [
        "update", "updates", "check", "checks", "checkpoint", "version", "versions", "repository", "repo", "project",
        "content", "setup", "fix", "fixes", "improvement", "improvements", "strategy", "organization", "file", "files",
        "folder", "task", "work", "thing", "things", "issue", "issues", "problem", "question", "help", "request",
        "session", "chat", "fork", "new", "daily", "weekly", "monthly", "morning", "january", "february", "march",
        "april", "june", "july", "august", "september", "october", "november", "december", "year", "day", "week",
        "today", "agent", "claude", "code", "data", "app", "analysis", "review", "failure", "animation", "animations",
        "edit", "selection", "page", "pages", "mode", "flow", "performance", "allocation", "conversion", "story",
        "feature", "test", "tests", "live", "run", "job", "refresh", "ready", "btw", "please", "the", "and", "for",
        "with", "from", "this", "that", "into", "your", "scratch", "user", "users",
    ]
    /// A name never runs across one of these.
    private static let joints: Set<String> = [
        "and", "or", "for", "on", "in", "with", "of", "the", "a", "an", "to", "from", "by", "into", "at", "is", "it",
        "btw", "down", "about", "allow", "my", "your", "our", "this", "that", "us",
    ]
    private static var cache: [String: [String]] = [:]

    /// Short names for a piece of work, best first: two neighbouring words from its title
    /// ("Subscription conversion", "Windows 11"), or one when that's all there is.
    static func names(for text: String) -> [String] {
        if let c = cache[text] { return c }
        // What's in brackets is a side note, not the topic.
        let plain = text.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[’']s\\b", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[_/:,–]| - ", with: " | ", options: .regularExpression)
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = plain
        var words: [(text: String, score: Double)?] = []   // nil = a gap no name may cross
        for piece in plain.split(separator: " ") {
            let low = piece.lowercased()
            if ["new", "newest", "latest"].contains(low) { continue }
            if piece == "|" || joints.contains(low) { words.append(nil); continue }
            let tag = tagger.tag(at: piece.startIndex, unit: .word, scheme: .lexicalClass).0
            var score = tag == .verb ? 1.0 : 3.0
            if low.hasSuffix("ing") { score = 1 }
            if piece.allSatisfy(\.isNumber) { score = 1.5 }
            if vague.contains(low) { score = 0.5 }
            words.append((String(piece), score))
        }
        var found: [(name: String, score: Double)] = []
        for (i, w) in words.enumerated() {
            guard let w else { continue }
            let early = -0.15 * Double(i)   // the topic tends to come first
            if w.text.contains(where: \.isLetter) { found.append((w.text, w.score + early)) }
            if i + 1 < words.count, let n = words[i + 1], w.text.contains(where: \.isLetter) {
                found.append((w.text + " " + n.text, w.score + n.score + 0.5 + early))
            }
        }
        let ranked = found.enumerated().sorted {
            $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset
        }.map { $0.element.name.prefix(1).uppercased() + $0.element.name.dropFirst() }
        if cache.count > 500 { cache = [:] }
        cache[text] = ranked
        return ranked
    }

    /// The first paragraphs of a message, for the hover bubble.
    static func brief(_ text: String, max: Int = 420) -> String {
        let key = "brief|\(max)|\(text)"
        if let c = shortCache[key] { return c }
        let plain = text.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        var out = "", left = max
        for line in plain.components(separatedBy: "\n") {
            if line.count <= left { out += line + "\n"; left -= line.count + 1; continue }
            // Too long: cut at a word, unless only a scrap would fit.
            if left > 60 || out.isEmpty {
                let cut = line.prefix(left)
                out += cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)]
            }
            out = out.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:•"))) + "…"
            break
        }
        // A heading or "here's the list:" with nothing under it says nothing.
        let made = out.trimmingCharacters(in: .whitespacesAndNewlines)
        shortCache[key] = made
        return made
    }

    /// The first sentence of a message, without links or markup, short enough for two lines.
    static func short(_ text: String, max: Int = 90) -> String {
        let key = "\(max)|\(text)"   // asked for on every redraw
        if let c = shortCache[key] { return c }
        let made = shorten(text, max)
        if shortCache.count > 200 { shortCache = [:] }
        shortCache[key] = made
        return made
    }
    private static var shortCache: [String: String] = [:]

    private static func shorten(_ text: String, _ max: Int) -> String {
        var s = text.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "https?://\\S+", with: "", options: .regularExpression)
        s = TextUtil.clean(s, max: 1000)
        let tokens = NLTokenizer(unit: .sentence)
        tokens.string = s
        var out = ""
        tokens.enumerateTokens(in: s.startIndex..<s.endIndex) { range, _ in
            out += s[range]
            return out.count < 20   // "Done." alone says too little
        }
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard out.count > max else { return out }
        let cut = out.prefix(max - 1)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return cut[..<end].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + "…"
    }
}
