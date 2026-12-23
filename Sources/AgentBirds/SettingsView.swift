import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var decks = Decks.shared
    let store: Store
    let moveHome: () -> Void

    var body: some View {
        Form {
            Section {
                ForEach(decks.all) { deck in
                    DeckRow(deck: deck, chosen: decks.current.id == deck.id) { prefs.deck = deck.id }
                }
                HStack {
                    Button("Open Decks Folder") { NSWorkspace.shared.open(Paths.decks) }
                    Button("Refresh") { decks.refresh(); prefs.objectWillChange.send() }
                }
            } header: { Text("Deck") } footer: {
                Text("To add a deck, put a folder of pictures in the decks folder. Each picture is a character, named after its file. Name.png and Name-2.png make two frames; Name.wav is its call.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Look") {
                LabeledContent("Size") {
                    HStack {
                        Slider(value: $prefs.scale, in: Prefs.scales)
                        Text("\(Int((prefs.scale * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                        Button("Reset") { prefs.scale = 1 }.disabled(prefs.scale == 1)
                    }
                }
                Toggle("Hop and bob", isOn: $prefs.lively)
                Toggle("Show character names", isOn: $prefs.showNames)
                Toggle("Santa hats on the birds in December", isOn: $prefs.santa)
                LabeledContent("Position") { Button("Move Back to the Corner", action: moveHome) }
            }
            Section {
                Picker("Volume", selection: $prefs.sound) { ForEach(BirdCall.Level.allCases, id: \.self) { Text($0.rawValue) } }
                    .onChange(of: prefs.sound) { store.sampleCall() }
            } header: { Text("Sound") } footer: {
                Text("Always silent while a microphone is in use.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Agents") {
                Toggle("Include scheduled runs", isOn: $prefs.showScheduled)
                Picker("Quiet ones leave after", selection: $prefs.idleHours) {
                    ForEach([3, 8, 24], id: \.self) { Text("\($0) hours") }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 640)
    }
}

struct DeckRow: View {
    let deck: Deck
    let chosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : .secondary)
                VStack(alignment: .leading) {
                    Text(deck.name)
                    Text("\(deck.characters.count) character\(deck.characters.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ForEach(deck.characters.prefix(5)) { c in
                    if let critter = c.critter {
                        CritterPet(index: critter, mood: .working).frame(width: 34, height: 38)
                    } else {
                        BirdPet(birdId: c.id, mood: .sleepy, t: 0, level: 0, linked: true)
                            .frame(width: petArtWidth, height: petArtHeight)
                            .scaleEffect(34 / petArtWidth)
                            .frame(width: 34, height: 38)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
