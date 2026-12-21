import Foundation
import SQLite3

/// Ordinary Gemini desktop chats don't run hooks, but the app keeps a local
/// Core Data cache of chats and messages. Message text and titles are
/// encrypted; who spoke last and when are not. We read it read-only and turn
/// each recently active chat into a session file like the hooks write.
enum GeminiChats {
    static let store = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/com.google.GeminiMacOS/Gemini/user1/ChatInfo2.store")
    static let bundle = "com.google.GeminiMacOS"
    static let coreDataEpoch = 978_307_200.0

    private static var lastStamp: Double = 0

    /// Call often; only re-reads when the cache changed.
    static func poll() {
        let fm = FileManager.default
        let wal = URL(fileURLWithPath: store.path + "-wal")
        let stamp = [store, wal].compactMap {
            (try? fm.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date)?.timeIntervalSince1970
        }.max() ?? 0
        guard stamp > lastStamp else { return }
        lastStamp = stamp
        for chat in recentChats() { write(chat) }
    }

    struct Chat { let id: String; let lastUser: Double; let lastModel: Double }

    static func recentChats() -> [Chat] {
        var db: OpaquePointer?
        let uri = "file:\(store.path)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db); return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        let sql = """
        SELECT ZCHATUUID,
               MAX(CASE WHEN ZISUSERTURN = 1 THEN ZCREATEDTIME END),
               MAX(CASE WHEN ZISUSERTURN = 0 THEN ZCREATEDTIME END)
        FROM ZCHATMESSAGESTOREDMODEL
        GROUP BY ZCHATUUID
        HAVING MAX(ZCREATEDTIME) > ?
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970 - coreDataEpoch - 2 * 3600)
        var out: [Chat] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let c = sqlite3_column_text(stmt, 0) else { continue }
            let u = sqlite3_column_type(stmt, 1) == SQLITE_NULL ? 0 : sqlite3_column_double(stmt, 1) + coreDataEpoch
            let m = sqlite3_column_type(stmt, 2) == SQLITE_NULL ? 0 : sqlite3_column_double(stmt, 2) + coreDataEpoch
            out.append(Chat(id: String(cString: c), lastUser: u, lastModel: m))
        }
        return out
    }

    private static func write(_ chat: Chat) {
        let id = "gemchat-" + chat.id.replacingOccurrences(of: "/", with: "_")
        let file = Paths.sessions.appendingPathComponent("\(id).json")
        let existing: SessionRecord? = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode(SessionRecord.self, from: $0) }
        // The app stamps a reply a few seconds *before* the prompt it answers,
        // so "replied" means the newest model row is within 2 min of the newest prompt.
        let replied = chat.lastModel > 0 && chat.lastModel >= chat.lastUser - 120
        let state: PetState = replied ? .done : .working
        let activity = max(chat.lastUser, chat.lastModel)
        let since = existing?.state == state && existing.map({ $0.since >= activity - 5 }) == true
            ? existing!.since : activity
        if let e = existing, e.state == state, e.since == since { return }

        let time = DateFormatter.localizedString(from: Date(timeIntervalSince1970: activity), dateStyle: .none, timeStyle: .short)
        let record = SessionRecord(
            id: id, cwd: "", project: "Gemini", state: state,
            message: replied ? "Gemini replied (\(time))" : "Gemini is answering…",
            since: since, updated: Date().timeIntervalSince1970,
            appBundle: bundle, termProgram: nil, source: "gemini",
            hostSessionId: nil, title: "Gemini chat · \(time)"
        )
        Hook.save(record, to: file)
    }
}
