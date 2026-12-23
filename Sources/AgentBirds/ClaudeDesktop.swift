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

    /// host id -> the scheduled task that started it ("" = none, or one without an id).
    private static var tasks: [String: (scheduled: Bool, id: String)] = [:]

    private static func task(hostId: String) -> (scheduled: Bool, id: String)? {
        if let t = tasks[hostId] { return t }
        guard let f = file(hostId: hostId),
              let d = try? Data(contentsOf: f),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
        let id = o["scheduledTaskId"] as? String ?? ""
        let t = (scheduled: !id.isEmpty || o["cronMade"] as? Bool == true, id: id)
        tasks[hostId] = t
        return t
    }

    /// True for runs a scheduled task started.
    static func isScheduled(hostId: String) -> Bool { task(hostId: hostId)?.scheduled ?? false }

    /// Which scheduled task started this run. Every run is a new session with the same task id.
    static func taskId(hostId: String) -> String? {
        guard let id = task(hostId: hostId)?.id, !id.isEmpty else { return nil }
        return id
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
