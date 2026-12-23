import Foundation

/// Everything you can choose in the Settings window, saved between launches.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults(suiteName: "com.agentbirds") ?? .standard

    enum Size: String, CaseIterable {
        case small = "Small", medium = "Medium", large = "Large"
        var art: CGFloat { [.small: 44, .medium: 52, .large: 60][self]! }
        var row: CGFloat { [.small: 84, .medium: 95, .large: 106][self]! }
        var font: CGFloat { [.small: 9, .medium: 10, .large: 11][self]! }
    }

    /// `Deck.id` of the characters on screen.
    @Published var deck: String { didSet { d.set(deck, forKey: "deck") } }
    @Published var size: Size { didSet { d.set(size.rawValue, forKey: "size") } }
    /// Hopping, bobbing and shaking. Off: they stand still.
    @Published var lively: Bool { didSet { d.set(lively, forKey: "lively") } }
    /// "Galah · Meta ads" instead of "Meta ads".
    @Published var showNames: Bool { didSet { d.set(showNames, forKey: "showNames") } }
    @Published var santa: Bool { didSet { d.set(santa, forKey: "santa") } }
    /// Runs started by a scheduled task get a pet too.
    @Published var showScheduled: Bool { didSet { d.set(showScheduled, forKey: "showScheduled") } }
    /// Quiet pets disappear after this many hours.
    @Published var idleHours: Int { didSet { d.set(idleHours, forKey: "idleHours") } }
    @Published var sound: BirdCall.Level { didSet { BirdCall.level = sound } }

    private init() {
        d.register(defaults: ["deck": Deck.birdsId, "lively": true, "showNames": true, "santa": true,
                              "showScheduled": true, "idleHours": 8])
        deck = d.string(forKey: "deck") ?? Deck.birdsId
        size = Size(rawValue: d.string(forKey: "size") ?? "") ?? .small
        lively = d.bool(forKey: "lively")
        showNames = d.bool(forKey: "showNames")
        santa = d.bool(forKey: "santa")
        showScheduled = d.bool(forKey: "showScheduled")
        idleHours = max(1, d.integer(forKey: "idleHours"))
        sound = BirdCall.level
    }
}
