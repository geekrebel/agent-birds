import SwiftUI

/// Pets stand in a column at the right edge of the screen, the lowest one 10% up
/// from the bottom, until you drag them elsewhere. Each row is a pet with its label; its bubble opens to the left,
/// or to the right when they stand near the left edge.
var petScale: CGFloat { CGFloat(Prefs.shared.scale) }
var petColumnWidth: CGFloat { 96 * petScale }
var petRowHeight: CGFloat { 84 * petScale }
var petArtWidth: CGFloat { 44 * petScale }
var petArtHeight: CGFloat { 52 * petScale }
let bubbleWidth: CGFloat = 280
let bubbleGap: CGFloat = 2
let bubbleMargin: CGFloat = 14        // room left of the bubble for its shadow
let bubbleTail: CGFloat = 7
/// A tall bubble grows upward over the pets above. Small pets leave less room beside them, so it gets more above.
var bubbleOverhang: CGFloat { max(190, 190 + 84 - petRowHeight) }
let handleSize: CGFloat = 24          // corner of a pet that resizes them all
let tabSize = CGSize(width: 26, height: 64)   // what stays when the pets are swiped away
var panelWidth: CGFloat { bubbleMargin + bubbleWidth + bubbleTail + bubbleGap + petColumnWidth }

/// Finished and not looked at yet: name tag, glow and badge.
let doneGreen = Color(red: 0.07, green: 0.60, blue: 0.29)

struct PetsView: View {
    @ObservedObject var store: Store
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        if store.tucked { TuckedTab(store: store) } else { pets }
    }

    var pets: some View {
        VStack(spacing: 0) {
            let shown = Array(store.visible.prefix(store.maxVisible))
            ForEach(shown) { r in
                let above = CGFloat(shown.firstIndex { $0.id == r.id } ?? 0)
                PetView(record: r, attention: store.needsAttention(r), store: store,
                        bubbleRoom: store.headroom + (above + 1) * petRowHeight)
                    .frame(width: panelWidth, height: petRowHeight, alignment: store.flipped ? .leading : .trailing)
                    .zIndex(store.hoveredId == r.id ? 2 : (store.needsAttention(r) ? 1 : 0))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: store.flipped ? .bottomLeading : .bottomTrailing)
    }
}



/// The tab at the screen edge while the pets are swiped away. Click it, or swipe left on it.
struct TuckedTab: View {
    @ObservedObject var store: Store

    var body: some View {
        let waiting = store.visible.filter(store.needsAttention)
        let asks = waiting.contains { $0.state == .needsInput }
        VStack(spacing: 3) {
            Image(systemName: "chevron.left").font(.system(size: 10, weight: .heavy))
            if !waiting.isEmpty { Text("\(waiting.count)").font(.system(size: 13, weight: .heavy, design: .rounded)) }
        }
        .foregroundStyle(.white)
        .frame(width: tabSize.width, height: tabSize.height)
        .background(UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
            .fill(asks ? Color.orange : waiting.isEmpty ? .black.opacity(0.45) : doneGreen))
        .contentShape(Rectangle())
        .onTapGesture { store.tucked = false }
        .help("Show pets")
    }
}

enum Mood { case needsYou, done, working, sleepy }

struct PetView: View {
    let record: SessionRecord
    let attention: Bool
    @ObservedObject var store: Store
    @ObservedObject var prefs = Prefs.shared
    /// How tall this pet's bubble can get before it leaves the screen.
    var bubbleRoom: CGFloat = petRowHeight + bubbleOverhang

    var mood: Mood {
        if attention { return record.state == .needsInput ? .needsYou : .done }
        return record.state == .working ? .working : .sleepy
    }

    var seed: Int { stableHash(record.id) }

    var body: some View {
        // When they stand still, a slow clock is plenty for the dots and halo.
        TimelineView(.animation(minimumInterval: prefs.lively ? 1.0 / 30.0 : mood == .sleepy || mood == .done ? 0.5 : 0.2)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let wait = ctx.date.timeIntervalSince1970 - record.since
            let snoozeLeft = store.snoozeLeft(record)
            let level = snoozeLeft != nil ? 0 : (wait < 120 ? 0 : (wait < 600 ? 1 : 2))

            let hovered = store.hoveredId == record.id
            let linked = store.viewing.contains(record.id)
            // Needs-you bubbles always show; everything else only on mouseover.
            let showBubble = (attention && mood == .needsYou) || hovered

            let flipped = store.flipped
            let bubble =
                ZStack(alignment: flipped ? .bottomLeading : .bottomTrailing) {
                    if showBubble {
                        Bubble(flipped: flipped, mood: mood, message: record.message, wait: wait, level: level, t: t,
                               snoozeLeft: snoozeLeft, state: record.state,
                               topic: store.topic(for: record),
                               actions: hovered ? BubbleActions(record: record, store: store, snoozed: snoozeLeft != nil) : nil,
                               maxLines: min(14, max(2, Int((bubbleRoom - 100) / 14))))
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.scale(scale: 0.5, anchor: flipped ? .bottomLeading : .bottomTrailing).combined(with: .opacity))
                            .onTapGesture { store.focus(record) }
                    }
                }
                // Bottom-aligned with its pet; a long message grows upward past the row.
                .frame(width: bubbleWidth + bubbleTail, height: petRowHeight, alignment: flipped ? .bottomLeading : .bottomTrailing)
            let pet =
                VStack(spacing: 2 * petScale) {
                    ZStack {
                        // The art stands on the bottom of its frame, so its middle is a little low.
                        if linked { LinkHalo(t: t, ring: petArtWidth * 1.3).offset(y: (petArtHeight - petArtWidth) / 2) }
                        BirdPet(birdId: store.bird(for: record).id, mood: mood, t: t + Double(seed % 100), level: level, linked: linked)
                    }
                        .frame(width: petArtWidth, height: petArtHeight)
                        .offset(y: prefs.lively ? hop(t: t, level: level) * 0.5 : 0)
                        .rotationEffect(.degrees(prefs.lively ? shake(t: t, level: level) : 0), anchor: .bottom)
                        .scaleEffect(mood == .sleepy && !linked ? 0.85 : 1.0, anchor: .bottom)
                    Text("\(snoozeLeft != nil ? "💤 " : "")\(record.source == "gemini" ? "✦ " : "")\(prefs.showNames ? store.bird(for: record).name + " · " : "")\(store.label(for: record))")
                        .font(.system(size: 9 * petScale, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 7 * petScale).padding(.vertical, 2 * petScale)
                        .background(RoundedRectangle(cornerRadius: 9).fill(mood == .done ? doneGreen : linked ? Color.accentColor.opacity(0.9) : .black.opacity(0.55)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(linked ? 0.9 : 0), lineWidth: 1))
                        .frame(maxWidth: petColumnWidth - 6 * petScale)
                }
                .frame(width: petColumnWidth)
                .opacity(mood == .sleepy && !linked && !hovered ? 0.75 : 1)
                .contentShape(Rectangle())
                .onTapGesture { store.focus(record) }
                .overlay(alignment: flipped ? .topLeading : .topTrailing) {
                    if hovered { CloseButton { store.dismiss(record) } }
                }
                .overlay(alignment: flipped ? .topTrailing : .topLeading) { if hovered { ResizeHandle(flipped: flipped) } }
                .contextMenu {
                    Button("Go to agent") { store.focus(record) }
                    // After the menu has closed, or the window would open behind it.
                    Button("Rename…") { DispatchQueue.main.async { store.askName(record) } }
                    Button("Mark as seen") { store.acknowledge(record) }
                    if snoozeLeft != nil {
                        Button("Wake up") { store.wake(record) }
                    } else {
                        Menu("Snooze") {
                            Button("15 minutes") { store.snooze(record, minutes: 15) }
                            Button("1 hour") { store.snooze(record, minutes: 60) }
                            Button("3 hours") { store.snooze(record, minutes: 180) }
                        }
                    }
                    Button("Show folder in Finder") { store.revealFolder(record) }
                    Divider()
                    Button("Dismiss pet") { store.dismiss(record) }
                }
            HStack(alignment: .bottom, spacing: bubbleGap) {
                if flipped { pet; bubble } else { bubble; pet }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showBubble)
        }
    }

    func hop(t: Double, level: Int) -> CGFloat {
        switch mood {
        case .working: return CGFloat(sin(t * 2.2) * 3)
        case .sleepy: return CGFloat(sin(t * 0.8) * 1.5)
        case .done:
            let speed = 3.0 + Double(level) * 1.5
            return -CGFloat(abs(sin(t * speed)) * (5 + Double(level) * 8))
        case .needsYou:
            let speed = 4.0 + Double(level) * 2
            return -CGFloat(abs(sin(t * speed)) * (9 + Double(level) * 10))
        }
    }

    func shake(t: Double, level: Int) -> Double {
        guard level >= 2, mood == .needsYou || mood == .done else { return 0 }
        return fmod(t, 3) < 0.6 ? sin(t * 28) * 8 : 0
    }
}

/// One of the G'day Bird pixel birds (BirdSprites.swift), Santa hat in December,
/// a round critter (Critters.swift), or a picture from a deck folder (Decks.swift).
struct BirdPet: View {
    let birdId: String
    let mood: Mood
    let t: Double
    let level: Int
    var linked = false

    static let palette: [Character: Color] = {
        func hex(_ v: UInt32) -> Color {
            Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        }
        return ["k": hex(0x606268), "d": hex(0x3A3C42), "v": hex(0x46484E), "w": hex(0xEEECE6),
                "y": hex(0xF2C61E), "r": hex(0xBA2E28), "o": hex(0xE27624), "g": hex(0x609E48),
                "b": hex(0x486EBE), "p": hex(0xE28EA0), "n": hex(0x8C6842), "s": hex(0xA0A0A4),
                "c": hex(0x787C84), "e": hex(0x141416), "h": hex(0xFAFAFA), "l": hex(0xC49E50)]
    }()

    var frames: [[String]] {
        let december = Prefs.shared.santa && Calendar.current.component(.month, from: Date()) == 12
        return (december ? birdSpritesSanta[birdId] : nil) ?? birdSprites[birdId] ?? birdSprites["laughing-kookaburra"]!
    }

    /// Which frame: flapping when it wants you, pecking while working, still when asleep.
    var frameIndex: Int {
        switch mood {
        case .needsYou: return Int(t * (4 + Double(level) * 2)) % 2
        case .done: return Int(t * 2.5) % 2
        case .working: return fmod(t, 1.6) < 0.35 ? 1 : 0
        case .sleepy: return 0
        }
    }

    /// Green when finished, red when it has needed you for 10 minutes.
    var glow: Color? {
        switch mood {
        case .done: return doneGreen.opacity(0.45)
        case .needsYou: return level >= 2 ? .red.opacity(0.5) : nil
        default: return nil
        }
    }

    var body: some View {
        art
            .shadow(color: glow ?? .black.opacity(0.45), radius: glow == nil ? 1.5 : 3, y: glow == nil ? 1 : 0)
            .opacity(mood == .sleepy && !linked ? 0.8 : 1)
            .frame(width: petArtWidth, height: petArtHeight, alignment: .bottom)
            .overlay(alignment: .topLeading) { badge.scaleEffect(petScale, anchor: .topLeading) }
            .overlay(alignment: .topLeading) { if mood == .working { thinkingDots.scaleEffect(petScale, anchor: .topLeading) } }
            .overlay(alignment: .topLeading) { if mood == .sleepy && !linked { zzz.scaleEffect(petScale, anchor: .topLeading) } }
    }

    @ViewBuilder var art: some View {
        let character = Decks.shared.character(birdId)
        if let critter = character?.critter {
            CritterPet(index: critter, mood: mood)
                .frame(width: petArtWidth, height: petArtHeight, alignment: .bottom)
        } else if let files = character?.frames, !files.isEmpty {
            if let p = Decks.shared.picture(files[min(frameIndex, files.count - 1)]) {
                Image(nsImage: p).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: petArtWidth, height: petArtWidth, alignment: .bottom)
            }
        } else {
            sprite
        }
    }

    var sprite: some View {
        let all = frames
        let rows = all[min(frameIndex, all.count - 1)]
        // Fit the painted cells of every frame, feet on the bottom.
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
        for f in all {
            for (y, row) in f.enumerated() {
                for (x, ch) in row.enumerated() where Self.palette[ch] != nil {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        return Canvas { ctx, size in
            guard maxX >= 0 else { return }
            let cols = maxX - minX + 1, lines = maxY - minY + 1
            let cell = floor(min(size.width / CGFloat(cols), size.height / CGFloat(lines)) * 2) / 2
            let ox = (size.width - cell * CGFloat(cols)) / 2, oy = size.height - cell * CGFloat(lines)
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let color = Self.palette[ch] else { continue }
                    let r = CGRect(x: ox + CGFloat(x - minX) * cell, y: oy + CGFloat(y - minY) * cell,
                                   width: cell + 0.3, height: cell + 0.3)
                    ctx.fill(Path(r), with: .color(color))
                }
            }
        }
        .frame(width: petArtWidth, height: petArtWidth)
    }

    @ViewBuilder var badge: some View {
        switch mood {
        case .needsYou:
            Text("!").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                .frame(width: 13, height: 13).background(Circle().fill(Color.orange))
                .overlay(Circle().stroke(.white, lineWidth: 1.2))
                .scaleEffect(1 + 0.12 * abs(sin(t * 5)))
        case .done:
            Image(systemName: "checkmark").font(.system(size: 7, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 13, height: 13).background(Circle().fill(Color.green))
                .overlay(Circle().stroke(.white, lineWidth: 1.2))
        default:
            EmptyView()
        }
    }

    var thinkingDots: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3) { i in
                Circle().fill(.white).frame(width: 3.5, height: 3.5)
                    .opacity(0.35 + 0.65 * max(0, sin(t * 4 - Double(i) * 0.8)))
                    .shadow(color: .black.opacity(0.4), radius: 1)
            }
        }
    }

    var zzz: some View {
        let p = fmod(t * 0.4, 1)
        return Text("z").font(.system(size: 7 + p * 4, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(1 - p))
            .shadow(color: .black.opacity(0.5), radius: 1)
            .offset(x: p * 5, y: -p * 9)
    }
}


struct Bubble: View {
    /// Opens to the right of its pet.
    var flipped = false
    let mood: Mood
    let message: String
    let wait: Double
    let level: Int
    let t: Double
    var snoozeLeft: Double? = nil
    var state: PetState = .idle
    var topic: String = ""
    var actions: BubbleActions? = nil
    var maxLines = 14

    var header: String {
        if snoozeLeft != nil {
            switch state {
            case .needsInput: return "Snoozed · needs you"
            case .done: return "Snoozed · done"
            case .working: return "Snoozed · working"
            case .idle: return "Snoozed"
            }
        }
        switch mood {
        case .needsYou: return "Needs you"
        case .done: return "Done"
        case .working: return "Working on"
        case .sleepy: return "Done · seen"
        }
    }

    var summary: String {
        // While it works, the message is your own request; skip machine-made ones.
        if message.hasPrefix("<") { return "" }
        // Hovering shows the first paragraphs; a bubble that opened by itself stays short.
        return actions == nil ? Words.short(message) : Words.brief(message)
    }

    var waitText: String {
        if let left = snoozeLeft {
            let m = Int((left / 60).rounded(.up))
            return m < 60 ? "\(m)m left" : "\(m / 60)h \(m % 60)m left"
        }
        let m = Int(wait / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m)m" }
        return "\(m / 60)h \(m % 60)m"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(header)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(snoozeLeft != nil ? Color.purple : mood == .needsYou ? Color.orange : mood == .working ? Color.blue : Color.green)
                Spacer(minLength: 4)
                Text(waitText)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(level >= 2 ? Color.red : Color.gray)
            }
            // What it's about, then the latest in one short sentence.
            Text(topic)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.85))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !summary.isEmpty, summary != topic {
                Text(summary)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.black.opacity(0.65))
                    .lineLimit(actions == nil ? min(3, maxLines) : maxLines)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actions { actions.padding(.top, 3) }
        }
        .padding(8)
        .frame(width: bubbleWidth, alignment: .leading)
        .background(
            BubbleShape(flipped: flipped)
                .fill(.white)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
        )
        .overlay(BubbleShape(flipped: flipped).stroke(level >= 2 ? Color.red.opacity(0.8) : .black.opacity(0.15),
                                      lineWidth: level >= 2 ? 2 : 1))
        .scaleEffect(Prefs.shared.lively && level >= 1 ? 1 + 0.02 * sin(t * 6) : 1, anchor: flipped ? .bottomLeading : .bottomTrailing)
        .padding(flipped ? .leading : .trailing, bubbleTail)
        .padding(.bottom, 4)
    }
}

struct BubbleShape: Shape {
    var flipped = false
    func path(in r: CGRect) -> Path {
        // Tail on the pet's side, pointing at it.
        var p = Path(roundedRect: r, cornerRadius: 10)
        let y = r.maxY - 24   // level with the pet
        let edge = flipped ? r.minX : r.maxX
        p.move(to: CGPoint(x: edge, y: y - 6))
        p.addLine(to: CGPoint(x: edge + (flipped ? -bubbleTail : bubbleTail), y: y))
        p.addLine(to: CGPoint(x: edge, y: y + 6))
        p.closeSubpath()
        return p
    }
}

/// Ring and soft glow around a pet whose session is open on screen: "this is the one you're in".
struct LinkHalo: View {
    let t: Double
    /// Across the ring; wider than the pet, so it goes all the way round.
    let ring: CGFloat
    var body: some View {
        let pulse = 0.75 + 0.25 * sin(t * 2.2)
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.accentColor.opacity(0.55 * pulse), .clear],
                                     center: .center, startRadius: 4, endRadius: ring * 0.62))
            Circle()
                .stroke(Color.accentColor.opacity(0.9), lineWidth: 1.5)
                .frame(width: ring, height: ring)
                .scaleEffect(0.96 + 0.04 * pulse)
        }
        .frame(width: ring * 1.25, height: ring * 1.25)
    }
}

/// The ✕ at a pet's top corner, away from its bubble, while the pointer is on it.
struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(.black.opacity(0.7)))
                .overlay(Circle().stroke(.white, lineWidth: 1.2))
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Send this pet away")
    }
}

/// Drag it to resize every pet. PetPanel does the dragging; this only shows where.
struct ResizeHandle: View {
    var flipped = false
    var body: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
            .scaleEffect(x: flipped ? -1 : 1)
            .frame(width: 18, height: 18)
            .background(Circle().fill(.black.opacity(0.7)))
            .overlay(Circle().stroke(.white, lineWidth: 1.2))
            .frame(width: handleSize, height: handleSize)
            .contentShape(Rectangle())
            .help("Drag to resize the pets")
    }
}

/// Buttons along the bottom of a hovered bubble.
struct BubbleActions: View {
    let record: SessionRecord
    let store: Store
    let snoozed: Bool

    var body: some View {
        HStack(spacing: 4) {
            chip("Open", "arrow.up.forward.app") { store.focus(record) }
            if store.needsAttention(record) { chip("Seen", "checkmark") { store.acknowledge(record) } }
            if snoozed {
                chip("Wake", "sun.max") { store.wake(record) }
            } else {
                chip("15m", "moon.zzz") { store.snooze(record, minutes: 15) }
                chip("1h", nil) { store.snooze(record, minutes: 60) }
            }
        }
    }

    func chip(_ label: String?, _ icon: String?, tint: Color = .blue, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 2) {
                if let icon { Image(systemName: icon).font(.system(size: 8, weight: .bold)) }
                if let label { Text(label).font(.system(size: 9, weight: .bold, design: .rounded)) }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
