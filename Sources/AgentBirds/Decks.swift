import AppKit

/// A set of characters to stand in for your agents. Birds and critters are built in; every
/// folder of pictures in ~/.agent-birds/decks is one more deck:
///
///     decks/Geobesties/Rocky.png      the character, named after the file
///     decks/Geobesties/Rocky-2.png    optional second frame, for flapping or waving
///     decks/Geobesties/Rocky.wav      optional call (also .mp3, .m4a, .aiff)
struct Deck: Identifiable, Equatable {
    static let birdsId = "birds"
    let id: String
    let name: String
    let characters: [Character]

    struct Character: Identifiable, Equatable {
        let id: String
        let name: String
        var frames: [URL] = []     // empty for the built-in decks
        var critter: Int? = nil    // index in `Critter.all`
        var call: URL? = nil
    }

    static let birds = Deck(id: birdsId, name: "Birds", characters: birdRoster.map { Character(id: $0.id, name: $0.name) })
    static let critters = Deck(id: "critters", name: "Critters", characters: Critter.all.enumerated().map {
        Character(id: "critter:\($1.name)", name: $1.name, critter: $0)
    })
}

final class Decks: ObservableObject {
    static let shared = Decks()
    @Published private(set) var all: [Deck] = [.birds, .critters]
    private var byId: [String: Deck.Character] = [:]
    private var pictures: [URL: NSImage] = [:]
    private var sounds: [URL: NSSound] = [:]

    private init() { refresh() }

    /// The chosen deck, or the birds if its folder is gone.
    var current: Deck { all.first { $0.id == Prefs.shared.deck } ?? .birds }

    func character(_ id: String) -> Deck.Character? { byId[id] }

    /// Read the decks folder again.
    func refresh() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.decks, withIntermediateDirectories: true)
        pictures = [:]; sounds = [:]
        let folders = ((try? fm.contentsOfDirectory(at: Paths.decks, includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: .skipsHiddenFiles)) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        all = [.birds, .critters] + folders.compactMap { load($0) }
        byId = Dictionary(all.flatMap(\.characters).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func load(_ folder: URL) -> Deck? {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                   options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        func stem(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent }
        let images = files.filter { ["png", "gif", "jpg", "jpeg", "heic", "webp"].contains($0.pathExtension.lowercased()) }
        let calls = files.filter { ["wav", "mp3", "m4a", "aiff"].contains($0.pathExtension.lowercased()) }
        let stems = Set(images.map(stem))
        let deck = folder.lastPathComponent
        let characters = images.compactMap { file -> Deck.Character? in
            let s = stem(file)
            if s.hasSuffix("-2"), stems.contains(String(s.dropLast(2))) { return nil }   // a second frame
            return Deck.Character(id: "\(deck)/\(s)", name: s, frames: [file] + images.filter { stem($0) == s + "-2" }.prefix(1),
                                  call: calls.first { stem($0) == s })
        }
        return characters.isEmpty ? nil : Deck(id: "folder:\(deck)", name: deck, characters: characters)
    }

    func picture(_ url: URL) -> NSImage? {
        if let p = pictures[url] { return p }
        let p = NSImage(contentsOf: url)
        pictures[url] = p
        return p
    }

    /// Play a character's call. Pictures without a sound file get a soft pop.
    @MainActor func call(_ id: String, volume: Float) {
        // Each critter borrows the call of the bird in the same place.
        if let i = byId[id]?.critter { BirdCall.play(birdRoster[i % birdRoster.count].id, volume: volume); return }
        guard let c = byId[id], !c.frames.isEmpty else { BirdCall.play(id, volume: volume); return }
        let gain = volume * BirdCall.level.gain
        guard gain > 0 else { return }
        var sound = c.call.flatMap { sounds[$0] }
        if sound == nil, let url = c.call { sound = NSSound(contentsOf: url, byReference: true); sounds[url] = sound }
        guard let s = sound ?? NSSound(named: "Pop") else { return }
        s.stop()
        s.volume = gain
        s.play()
    }
}
