import Foundation

/// Reads session metadata the Claude desktop app keeps in
/// ~/Library/Application Support/Claude/claude-code-sessions/<account>/<org>/local_<id>.json
/// (undocumented; everything here fails soft and returns nil).
enum ClaudeDesktop {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")

    private static var fileCache: [String: URL] = [:]      // host id -> file
    private static var cliToHost: [String: String] = [:]   // cli session id -> host id

    /// All session metadata files, two folders down.
    private static func allFiles() -> [URL] {
        let fm = FileManager.default
        var out: [URL] = []
        for a in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            for o in (try? fm.contentsOfDirectory(at: a, includingPropertiesForKeys: nil)) ?? [] {
                out += ((try? fm.contentsOfDirectory(at: o, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                    .filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
            }
        }
        return out
    }

    static func file(hostId: String) -> URL? {
        if let f = fileCache[hostId], FileManager.default.fileExists(atPath: f.path) { return f }
        let f = allFiles().first { $0.deletingPathExtension().lastPathComponent == hostId }
        if let f { fileCache[hostId] = f }
        return f
    }

    /// For sessions recorded before we saved the host id: find the metadata
    /// file whose cliSessionId matches. Only recent files are scanned.
    static func hostId(forCli cli: String) -> String? {
        if let h = cliToHost[cli] { return h }
        let needle = Data("\"cliSessionId\":\"\(cli)\"".utf8)
        let cutoff = Date().addingTimeInterval(-2 * 24 * 3600)
        for f in allFiles() {
            let mod = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            guard mod > cutoff, let d = try? Data(contentsOf: f), d.range(of: needle) != nil else { continue }
            let host = f.deletingPathExtension().lastPathComponent
            cliToHost[cli] = host
            fileCache[host] = f
            return host
        }
        return nil
    }

    private static var scheduled: [String: Bool] = [:]     // host id -> started by a scheduled task

    /// True for runs a scheduled task started. Those get no pet.
    static func isScheduled(hostId: String) -> Bool {
        if let s = scheduled[hostId] { return s }
        guard let f = file(hostId: hostId),
              let d = try? Data(contentsOf: f),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return false }
        let s = (o["scheduledTaskId"] as? String)?.isEmpty == false || o["cronMade"] as? Bool == true
        scheduled[hostId] = s
        return s
    }

    static func title(hostId: String) -> String? {
        guard let f = file(hostId: hostId),
              let d = try? Data(contentsOf: f),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let t = o["title"] as? String else { return nil }
        let clean = TextUtil.clean(t, max: 80)
        return clean.isEmpty ? nil : clean
    }
}
