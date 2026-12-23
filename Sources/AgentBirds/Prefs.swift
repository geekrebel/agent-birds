import Foundation

/// Everything you can choose in the Settings window, saved between launches.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults(suiteName: "com.agentbirds") ?? .standard

    /// From half size to 1.4 times the normal one.
    static let scales: ClosedRange<Double> = 0.5...1.4

    /// `Deck.id` of the characters on screen.
    @Published var deck: String { didSet { d.set(deck, forKey: "deck") } }
    /// Size of the pets, 1 = normal. Bubbles keep their size so they stay readable.
    @Published var scale: Double { didSet { d.set(scale, forKey: "scale") } }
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
        let s = d.double(forKey: "scale")
        scale = s == 0 ? 1 : min(max(s, Self.scales.lowerBound), Self.scales.upperBound)
        lively = d.bool(forKey: "lively")
        showNames = d.bool(forKey: "showNames")
        santa = d.bool(forKey: "santa")
        showScheduled = d.bool(forKey: "showScheduled")
        idleHours = max(1, d.integer(forKey: "idleHours"))
        sound = BirdCall.level
    }
}
