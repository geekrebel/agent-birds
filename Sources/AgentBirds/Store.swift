import AppKit
import Foundation

@MainActor
final class Store: ObservableObject {
    @Published var visible: [SessionRecord] = []
    @Published var now: Double = Date().timeIntervalSince1970
    /// How many pets fit on the current screen (set by the window layout).
    @Published var maxVisible: Int = 12
    /// True while a full-screen video is playing: pets hidden, no sounds.
    var muted = false
    /// True while the user has hidden the pets from the 🐦 menu: no sounds either.
    var hidden = false
    /// True while any microphone is in use (a call or meeting, dictation).
    var inCall = false
    var silenced: Bool { muted || hidden || inCall || BirdCall.level == .off }
    /// Pets whose first call was due while silenced; they call once sound is back.
    private var pendingCall: Set<String> = []
    /// Nags (one combined reminder for every waiting pet) start after 10 minutes,
    /// repeat every 3, and stop once a pet has waited 30.
    let nagStart: Double = 600, nagEvery: Double = 180, nagStop: Double = 1800
    /// Free space above the top pet, for its bubble.
    @Published var headroom: CGFloat = bubbleOverhang
    /// The pets stand near the left edge, so their bubbles open to the right.
    @Published var flipped = false
    /// Swiped away to the screen edge: only a small tab shows.
    @Published var tucked = false
    /// Pet under the mouse pointer (set by the window's hover poller).
    @Published var hoveredId: String?
    /// Pets whose session is open on screen right now (Claude desktop app).
    @Published var viewing: Set<String> = []
    private var viewStart: [String: Double] = [:]
    private var focusTimer: Timer?
    private let focusQueue = DispatchQueue(label: "com.agentbirds.focus", qos: .userInitiated)
    private var checkingFocus = false
    /// A pet you just clicked: highlighted straight away, while Claude is still opening its session.
    private var opening: (id: String, until: Double)?
    /// Titles on screen that no pet has, and when they first showed up.
    private var unknownTitles: (titles: Set<String>, since: Double, tried: Double) = ([], 0, 0)
    /// How long a session must stay on screen before its pet counts as seen.
    let seenAfter: Double = 1

    /// session id -> `since` value the user acknowledged (clicked). A new state resets it.
    private var acked: [String: Double] = (try? Data(contentsOf: Paths.seen))
        .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:] {
        didSet {
            if let d = try? JSONEncoder().encode(acked) { try? d.write(to: Paths.seen, options: .atomic) }
        }
    }
    /// session id -> when its pet first appeared. Pets are laid out by this and never re-sorted.
    private var firstSeen: [String: Double] = (try? Data(contentsOf: Paths.order))
        .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
    /// session id (or "*" for every pet) -> snoozed until (epoch seconds).
    /// A snoozed pet sleeps in its spot: no bubble, no sound, not counted.
    @Published private(set) var snoozes: [String: Double] = (try? Data(contentsOf: Paths.snooze))
        .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:] {
        didSet {
            if let d = try? JSONEncoder().encode(snoozes) { try? d.write(to: Paths.snooze, options: .atomic) }
        }
    }
    /// Pets with no activity for this long disappear on their own…
    var idleLimit: Double { Double(Prefs.shared.idleHours) * 3600 }
    /// …except ones that still want you (unseen "needs you" or "done"): those stay this long.
    let unseenLimit: Double = 24 * 3600
    private var chimed: [String: Double] = [:]
    /// When the last nag played; saved so a restart doesn't set one off straight away.
    private var lastNag: Double = (try? Data(contentsOf: Paths.nag))
        .flatMap { try? JSONDecoder().decode(Double.self, from: $0) } ?? Date().timeIntervalSince1970 {
        didSet { if let d = try? JSONEncoder().encode(lastNag) { try? d.write(to: Paths.nag, options: .atomic) } }
    }
    private var timer: Timer?
    /// session id -> bird id from `birdRoster`; saved so a pet keeps its bird.
    private var birds: [String: String] = (try? Data(contentsOf: Paths.birds))
        .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] {
        didSet { if let d = try? JSONEncoder().encode(birds) { try? d.write(to: Paths.birds, options: .atomic) } }
    }
    /// session id -> Claude desktop app title, refreshed every 20s.
    @Published var titles: [String: String] = [:]
    private var titleFetched: [String: Double] = [:]
    private var hostIds: [String: String] = [:]

    private func refreshTitles(_ records: [SessionRecord]) {
        for r in records where r.appBundle == "com.anthropic.claudefordesktop" && !r.id.hasPrefix(ClaudeChats.prefix) {
            if now - (titleFetched[r.id] ?? 0) < 20 { continue }
            titleFetched[r.id] = now
            guard let host = r.hostSessionId ?? hostIds[r.id] ?? ClaudeDesktop.hostId(forCli: r.id) else { continue }
            hostIds[r.id] = host
            if let t = ClaudeDesktop.title(hostId: host), titles[r.id] != t { titles[r.id] = t }
        }
    }

    func hostId(for r: SessionRecord) -> String? { r.hostSessionId ?? hostIds[r.id] }

    private static let taskPrefix = "task:"

    /// Whose pet this is: the session's own, or one shared by every run of a scheduled task.
    /// A run you wrote in yourself is a normal conversation and gets its own pet.
    func seat(_ r: SessionRecord) -> String {
        guard r.source == "claude", r.prompt == nil, let host = hostId(for: r),
              let task = ClaudeDesktop.taskId(hostId: host) else { return r.id }
        return Self.taskPrefix + task
    }

    /// One session per pet. For a scheduled task that's a run waiting for your answer, else the
    /// latest run. Results replaced by a newer finished run are cleared away.
    private func onePerSeat(_ all: [SessionRecord]) -> [SessionRecord] {
        Dictionary(grouping: all, by: seat).flatMap { seat, group -> [SessionRecord] in
            guard seat.hasPrefix(Self.taskPrefix), group.count > 1 else { return group }
            let runs = group.sorted { $0.updated > $1.updated }
            if let latest = runs.first(where: { $0.state == .done }) {
                for r in runs where r.state == .done && r.id != latest.id {
                    try? FileManager.default.removeItem(at: Paths.sessions.appendingPathComponent("\(r.id).json"))
                }
            }
            return [runs.first { $0.state == .needsInput && wantsYou($0) } ?? runs[0]]
        }
    }

    /// The character for a session: stable, and not shared with another session while
    /// a free one exists. The twelve core birds are handed out before the spares.
    /// Each deck keeps its own picks, so switching back gives everyone their old bird.
    func bird(for r: SessionRecord) -> Deck.Character {
        let id = seat(r)
        let deck = Decks.shared.current, all = deck.characters
        func key(_ id: String) -> String { deck.id == Deck.birdsId ? id : "\(deck.id)|\(id)" }
        if let b = birds[key(id)], let c = all.first(where: { $0.id == b }) { return c }
        let used = Set(birds.values)   // every session on file, also ones not on screen
        let core = deck.id == Deck.birdsId ? 12 : all.count, start = stableHash(id) % core
        let order = (0..<core).map { all[(start + $0) % core] } + all.dropFirst(core)
        let pick = order.first { !used.contains($0.id) } ?? order[0]
        birds[key(id)] = pick.id
        return pick
    }

    /// What a session is about, in full: its title, else your last message, else its folder.
    func topic(for r: SessionRecord) -> String {
        if let t = titles[r.id] ?? r.title { return t }
        if let p = r.prompt, !p.hasPrefix("<") { return Words.short(p, max: 60) }
        return r.project
    }

    /// session id -> the name you gave its pet. Kept when the pet goes, in case the session comes back.
    @Published private(set) var names: [String: String] = (try? Data(contentsOf: Paths.names))
        .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] {
        didSet { if let d = try? JSONEncoder().encode(names) { try? d.write(to: Paths.names, options: .atomic) } }
    }

    /// Name a pet yourself; an empty name goes back to the automatic one.
    func rename(_ r: SessionRecord, to name: String) {
        let clean = TextUtil.clean(name, max: 40)
        names[seat(r)] = clean.isEmpty ? nil : clean
    }

    /// Ask for a new name in a small window.
    func askName(_ r: SessionRecord) {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = label(for: r)
        field.placeholderString = "Automatic name"
        let alert = NSAlert()
        alert.messageText = "Rename pet"
        alert.informativeText = "\(topic(for: r))\n\nLeave it empty for the automatic name."
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.window.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        let before = field.stringValue
        guard alert.runModal() == .alertFirstButtonReturn, field.stringValue != before else { return }
        rename(r, to: field.stringValue)
    }

    /// The pet's name: a short phrase for what it's working on. Two pets never share one
    /// while the later one has another to offer.
    func label(for r: SessionRecord) -> String {
        if let mine = names[seat(r)] { return mine }
        if r.id.hasPrefix("gemchat-") { return "Gemini" }
        var taken = Set(names.values)
        for v in visible where names[seat(v)] == nil {
            let options = Words.names(for: topic(for: v))
            let word = options.first { !taken.contains($0) } ?? options.first ?? v.project
            if v.id == r.id { return word }
            taken.insert(word)
        }
        return Words.names(for: topic(for: r)).first ?? r.project
    }

    private func call(_ r: SessionRecord) {
        Decks.shared.call(bird(for: r).id, volume: r.state == .needsInput ? 1 : 0.6)
    }

    /// One call from the chosen deck, at the current volume.
    func sampleCall() {
        let deck = Decks.shared.current
        Decks.shared.call(deck.id == Deck.birdsId ? "australian-magpie" : deck.characters[0].id, volume: 1)
    }

    func start() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        // The highlight follows you quickly, so it has its own faster check.
        focusTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFocus() }
        }
    }

    private func wantsYou(_ r: SessionRecord) -> Bool {
        (r.state == .needsInput || r.state == .done) && acked[r.id] != r.since
    }

    func needsAttention(_ r: SessionRecord) -> Bool { wantsYou(r) && !isSnoozed(r) }

    /// Still on screen: unseen results stay up to a day, everything else until
    /// 8 hours without activity (counted from when a snooze ends, if later).
    func isAround(_ r: SessionRecord) -> Bool {
        let quiet = now - max(r.updated, snoozes[seat(r)] ?? 0)
        return wantsYou(r) ? quiet < unseenLimit : quiet < idleLimit
    }

    /// Seconds of snooze left for this pet (its own or snooze-all), nil if awake.
    func snoozeLeft(_ r: SessionRecord) -> Double? {
        let until = max(snoozes[seat(r)] ?? 0, snoozes["*"] ?? 0)
        return until > now ? until - now : nil
    }

    func isSnoozed(_ r: SessionRecord) -> Bool { snoozeLeft(r) != nil }

    var allSnoozedUntil: Double? { (snoozes["*"] ?? 0) > now ? snoozes["*"] : nil }

    func snooze(_ r: SessionRecord, minutes: Double) {
        now = Date().timeIntervalSince1970
        snoozes[seat(r)] = now + minutes * 60
        reload()
    }

    func snoozeAll(minutes: Double) {
        now = Date().timeIntervalSince1970
        snoozes["*"] = now + minutes * 60
        reload()
    }

    func wake(_ r: SessionRecord) {
        snoozes[seat(r)] = nil
        if snoozes["*"] != nil { snoozes["*"] = nil }
        reload()
    }

    func wakeAll() {
        snoozes = [:]
        reload()
    }

    /// Snoozes that ran out: drop them and give the pets that still want you a chime.
    private func expireSnoozes(_ all: [SessionRecord]) {
        let ids = Set(all.map(seat))
        var next = snoozes
        var woke: [String] = []
        for (id, until) in snoozes where until <= now || (id != "*" && !id.hasPrefix(Self.taskPrefix) && !ids.contains(id)) {
            next[id] = nil
            if until <= now { woke.append(id) }
        }
        guard next != snoozes else { return }
        snoozes = next
        let wokeAll = woke.contains("*")
        let ringing = all.filter { (wokeAll || woke.contains(seat($0))) && needsAttention($0) }
        if let r = ringing.first(where: { $0.state == .needsInput }) ?? ringing.first {
            if silenced { pendingCall.formUnion(ringing.map(\.id)) } else { call(r); lastNag = now }
        }
    }

    var attentionCount: Int { visible.filter(needsAttention).count }

    func reload() {
        now = Date().timeIntervalSince1970
        GeminiChats.poll()
        ClaudeChats.poll(now: now)
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        var all: [SessionRecord] = []
        for f in (try? fm.contentsOfDirectory(atPath: Paths.sessions.path)) ?? [] where f.hasSuffix(".json") {
            let url = Paths.sessions.appendingPathComponent(f)
            guard let d = try? Data(contentsOf: url),
                  let r = try? JSONDecoder().decode(SessionRecord.self, from: d) else { continue }
            if now - r.updated > unseenLimit { try? fm.removeItem(at: url); continue }
            if !Prefs.shared.showScheduled, r.source == "claude", let host = hostId(for: r), ClaudeDesktop.isScheduled(hostId: host) { continue }
            // An ended session's pet goes once you've seen it.
            if r.ended == true, !wantsYou(r) { try? fm.removeItem(at: url); continue }
            all.append(r)
        }

        all = onePerSeat(all)

        // Gemini chats: if the Gemini app is in front you're already reading the reply.
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == GeminiChats.bundle {
            for r in all where r.id.hasPrefix("gemchat-") && needsAttention(r) { acked[r.id] = r.since }
        }

        expireSnoozes(all)
        // Idle clock starts from the last activity, or from when a snooze ends.
        let shown = all.filter { isAround($0) }

        // Fixed places: order by when each pet first appeared, newest on the left,
        // so existing pets never move when another one changes state.
        var orderChanged = false
        for r in shown where firstSeen[seat(r)] == nil { firstSeen[seat(r)] = now; orderChanged = true }
        let ids = Set(all.map(seat))
        for id in firstSeen.keys where !ids.contains(id) { firstSeen[id] = nil; orderChanged = true }
        if orderChanged, let d = try? JSONEncoder().encode(firstSeen) { try? d.write(to: Paths.order, options: .atomic) }

        var sorted = shown.sorted {
            let a = firstSeen[seat($0)] ?? 0, b = firstSeen[seat($1)] ?? 0
            return a != b ? a > b : $0.id < $1.id
        }
        // More pets than fit on screen: drop the stalest ones that don't need you.
        while sorted.count > maxVisible {
            let pool = sorted.indices.filter { !needsAttention(sorted[$0]) }
            let i = (pool.isEmpty ? Array(sorted.indices) : pool).min { sorted[$0].updated < sorted[$1].updated }!
            sorted.remove(at: i)
        }
        if sorted != visible { visible = sorted }
        refreshTitles(sorted)

        playSounds(all)
        for key in birds.keys where !ids.contains(String(key.split(separator: "|").last ?? "")) { birds[key] = nil }
    }

    /// The session you're looking at: its pet gets a highlight while it's on screen,
    /// and counts as seen once it has been there for `seenAfter` seconds (a quick
    /// click through doesn't count).
    private func watchFocus(_ onScreen: Set<String>) {
        let pets = visible, now = Date().timeIntervalSince1970
        var nowViewing: Set<String> = []
        if !onScreen.isEmpty {
            for r in pets where r.appBundle == FocusWatch.claudeBundle {
                if let t = titles[r.id] ?? r.title, onScreen.contains(t) { nowViewing.insert(r.id) }
            }
        }
        lookUpUnknown(onScreen, pets, now)
        if let o = opening {
            if nowViewing.contains(o.id) || now > o.until { opening = nil }
            else {
                if viewing != [o.id] { viewing = [o.id] }
                return
            }
        }
        // Two sessions with the same title can't be told apart from the window:
        // highlight both, but don't mark either as seen.
        var ambiguous: Set<String> = []
        func titleOf(_ id: String) -> String? { titles[id] ?? pets.first(where: { $0.id == id })?.title }
        for id in nowViewing where nowViewing.contains(where: { other in other != id && titleOf(other) == titleOf(id) }) {
            ambiguous.insert(id)
        }
        viewStart = viewStart.filter { nowViewing.contains($0.key) }
        for id in nowViewing where viewStart[id] == nil { viewStart[id] = now }
        for r in pets where nowViewing.contains(r.id) && !ambiguous.contains(r.id) && now - (viewStart[r.id] ?? now) >= seenAfter && wantsYou(r) {
            acked[r.id] = r.since
            objectWillChange.send()
        }
        if viewing != nowViewing { viewing = nowViewing }
    }

    /// Read what's on screen in the background (the Claude app can be slow to answer).
    private func checkFocus() {
        guard !checkingFocus else { return }
        guard let pid = FocusWatch.claudeInFront else { watchFocus([]); return }
        checkingFocus = true
        focusQueue.async { [weak self] in
            let titles = Set(FocusWatch.viewedClaudeTitles(pid: pid))
            DispatchQueue.main.async {
                guard let self else { return }
                self.checkingFocus = false
                self.watchFocus(FocusWatch.claudeInFront == pid ? titles : [])
            }
        }
    }

    /// A title no pet has may be a session that was just named or renamed: read the pets'
    /// titles again now, and for a few seconds, instead of at the next 20-second refresh.
    private func lookUpUnknown(_ onScreen: Set<String>, _ pets: [SessionRecord], _ now: Double) {
        let known = Set(pets.compactMap { titles[$0.id] ?? $0.title })
        let unknown = onScreen.subtracting(known)
        if unknown != unknownTitles.titles { unknownTitles = (unknown, now, 0) }
        guard !unknown.isEmpty, now - unknownTitles.since < 6, now - unknownTitles.tried >= 1.5 else { return }
        unknownTitles.tried = now
        for id in hostIds.keys { titleFetched[id] = nil }
        refreshTitles(pets.filter { hostIds[$0.id] != nil })
    }

    /// A pet calls once when it starts wanting you (quieter for "done"). Calls that
    /// came while silenced play when sound is back. One combined nag covers every pet
    /// that has waited 10–30 minutes; after that it's up to the bubble.
    private func playSounds(_ all: [SessionRecord]) {
        let wanting = all.filter { needsAttention($0) && isAround($0) }
        var fresh: [SessionRecord] = []
        for r in wanting where chimed[r.id] != r.since {
            chimed[r.id] = r.since
            if now - r.since < 30 { fresh.append(r) }
        }
        let live = Set(wanting.map(\.id))
        pendingCall = pendingCall.filter { live.contains($0) }
        if silenced {
            pendingCall.formUnion(fresh.map(\.id))
            return
        }
        let due = fresh + wanting.filter { pendingCall.contains($0.id) && !fresh.contains($0) }
        pendingCall = []
        if let r = due.first(where: { $0.state == .needsInput }) ?? due.first {
            call(r)
            lastNag = now
            return
        }
        let nagging = wanting.filter { now - $0.since >= nagStart && now - $0.since < nagStop }
        if let oldest = nagging.min(by: { $0.since < $1.since }), now - lastNag >= nagEvery {
            lastNag = now
            call(oldest)
        }
    }

    func focus(_ r: SessionRecord) {
        acked[r.id] = r.since
        if r.appBundle == FocusWatch.claudeBundle, FocusWatch.permitted {
            opening = (r.id, Date().timeIntervalSince1970 + 3)
            viewing = [r.id]
        }
        let terminals = [
            "iTerm.app": "com.googlecode.iterm2",
            "Apple_Terminal": "com.apple.Terminal",
            "vscode": "com.microsoft.VSCode",
            "WarpTerminal": "dev.warp.Warp-Stable",
            "ghostty": "com.mitchellh.ghostty",
        ]
        // Claude app chat (Chat mode): switch to Chat mode and click its row.
        if r.id.hasPrefix(ClaudeChats.prefix), let t = r.title {
            ClaudeChats.open(title: t)
            reload()
            return
        }
        // Claude desktop app: jump straight to the session.
        if r.appBundle == "com.anthropic.claudefordesktop",
           let host = hostId(for: r),
           host.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil,
           let url = URL(string: "claude://code/continue?session=\(host)") {
            NSWorkspace.shared.open(url)
            reload()
            return
        }
        // Gemini desktop app chat: jump straight to the conversation.
        if r.id.hasPrefix("gemchat-") {
            let chat = String(r.id.dropFirst("gemchat-".count))
            if chat.range(of: "^c_[A-Za-z0-9]{1,64}$", options: .regularExpression) != nil,
               let url = URL(string: "googlegemini://conversation/\(chat)") {
                NSWorkspace.shared.open(url)
                reload()
                return
            }
        }
        let bundle = r.appBundle ?? r.termProgram.flatMap { terminals[$0] }
        if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        }
        reload()
    }

    func acknowledge(_ r: SessionRecord) {
        acked[r.id] = r.since
        reload()
    }

    func dismiss(_ r: SessionRecord) {
        if r.id.hasPrefix(ClaudeChats.prefix) { ClaudeChats.dismiss(r) }
        try? FileManager.default.removeItem(at: Paths.sessions.appendingPathComponent("\(r.id).json"))
        reload()
    }

    func revealFolder(_ r: SessionRecord) {
        guard !r.cwd.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: r.cwd)])
    }
}
