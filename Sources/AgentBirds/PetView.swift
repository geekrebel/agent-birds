import SwiftUI

/// Pets stand in a column at the right edge of the screen, the lowest one 10% up
/// from the bottom. Each row is a pet with its label; its bubble opens to the left.
let petColumnWidth: CGFloat = 96
let petRowHeight: CGFloat = 72
let bubbleWidth: CGFloat = 230
let bubbleGap: CGFloat = 2
let bubbleMargin: CGFloat = 14        // room left of the bubble for its shadow
let bubbleTail: CGFloat = 7
let bubbleOverhang: CGFloat = 170     // a tall bubble grows upward over the pets above
let panelWidth: CGFloat = bubbleMargin + bubbleWidth + bubbleTail + bubbleGap + petColumnWidth

struct PetsView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            ForEach(store.visible.prefix(store.maxVisible)) { r in
                PetView(record: r, attention: store.needsAttention(r), store: store)
                    .frame(width: panelWidth, height: petRowHeight, alignment: .trailing)
                    .zIndex(store.hoveredId == r.id ? 2 : (store.needsAttention(r) ? 1 : 0))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}



enum Mood { case needsYou, done, working, sleepy }

struct PetView: View {
    let record: SessionRecord
    let attention: Bool
    @ObservedObject var store: Store

    var mood: Mood {
        if attention { return record.state == .needsInput ? .needsYou : .done }
        return record.state == .working ? .working : .sleepy
    }

    var seed: Int { stableHash(record.id) }
    var bird: (id: String, name: String) { store.bird(for: record.id) }
    var name: String { bird.name }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let wait = ctx.date.timeIntervalSince1970 - record.since
            let snoozeLeft = store.snoozeLeft(record)
            let level = snoozeLeft != nil ? 0 : (wait < 120 ? 0 : (wait < 600 ? 1 : 2))

            let hovered = store.hoveredId == record.id
            let linked = store.viewing.contains(record.id)
            // Needs-you bubbles always show; everything else only on mouseover.
            let showBubble = (attention && mood == .needsYou) || hovered

            HStack(alignment: .bottom, spacing: bubbleGap) {
                ZStack(alignment: .bottomTrailing) {
                    if showBubble {
                        Bubble(mood: mood, message: record.message, wait: wait, level: level, t: t,
                               snoozeLeft: snoozeLeft, state: record.state,
                               context: store.titles[record.id] ?? record.title ?? record.project,
                               folder: record.project, prompt: record.prompt,
                               actions: hovered ? BubbleActions(record: record, store: store, snoozed: snoozeLeft != nil) : nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.scale(scale: 0.5, anchor: .bottomTrailing).combined(with: .opacity))
                            .onTapGesture { store.focus(record) }
                    }
                }
                // Bottom-aligned with its pet; a long message grows upward past the row.
                .frame(width: bubbleWidth + bubbleTail, height: petRowHeight, alignment: .bottomTrailing)
                VStack(spacing: 2) {
                    ZStack {
                        if linked { LinkHalo(t: t) }
                        BirdPet(birdId: bird.id, mood: mood, t: t + Double(seed % 100), level: level, linked: linked)
                    }
                        .frame(width: 52, height: 52)
                        .offset(y: hop(t: t, level: level) * 0.5)
                        .rotationEffect(.degrees(shake(t: t, level: level)), anchor: .bottom)
                        .scaleEffect(mood == .sleepy && !linked ? 0.85 : 1.0, anchor: .bottom)
                    Text("\(snoozeLeft != nil ? "💤 " : "")\(record.source == "gemini" ? "✦ " : "")\(name) · \(store.label(for: record))")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(Capsule().fill(linked ? Color.accentColor.opacity(0.9) : .black.opacity(0.55)))
                        .overlay(Capsule().stroke(.white.opacity(linked ? 0.9 : 0), lineWidth: 1))
                        .frame(maxWidth: petColumnWidth - 6)
                }
                .frame(width: petColumnWidth)
                .opacity(mood == .sleepy && !linked ? 0.75 : 1)
                .contentShape(Rectangle())
                .onTapGesture { store.focus(record) }
                .contextMenu {
                    Button("Go to agent") { store.focus(record) }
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

/// One of the G'day Bird pixel birds (BirdSprites.swift), Santa hat in December.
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
        let december = Calendar.current.component(.month, from: Date()) == 12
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

    var body: some View {
        ZStack {
            if level >= 2 && (mood == .needsYou || mood == .done) {
                Circle()
                    .stroke(Color.red.opacity(0.5 + 0.5 * abs(sin(t * 4))), lineWidth: 2)
                    .frame(width: 50, height: 50)
                    .blur(radius: 0.5)
            }
            sprite
                .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                .opacity(mood == .sleepy && !linked ? 0.8 : 1)
            badge.offset(x: 17, y: -18)
            if mood == .working { thinkingDots.offset(y: -28) }
            if mood == .sleepy && !linked { zzz.offset(x: 16, y: -16) }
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
        .frame(width: 44, height: 44)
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
    let mood: Mood
    let message: String
    let wait: Double
    let level: Int
    let t: Double
    var snoozeLeft: Double? = nil
    var state: PetState = .idle
    var context: String = ""
    var folder: String = ""
    var prompt: String? = nil
    var actions: BubbleActions? = nil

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
            // What this session is: its title, and the folder if that adds anything.
            if !context.isEmpty {
                Text(context == folder || folder.isEmpty ? context : "\(context) · \(folder)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.black.opacity(0.75))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let prompt, !prompt.isEmpty, prompt != message {
                Text("You: \(prompt)")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .italic()
                    .foregroundStyle(.black.opacity(0.55))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(message.isEmpty ? (mood == .needsYou ? "Waiting for you" : "Finished") : TextUtil.clean(message))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.black.opacity(0.85))
                .lineLimit(10)
                .fixedSize(horizontal: false, vertical: true)
            if let actions { actions.padding(.top, 3) }
        }
        .padding(8)
        .frame(width: bubbleWidth, alignment: .leading)
        .background(
            BubbleShape()
                .fill(.white)
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
        )
        .overlay(BubbleShape().stroke(level >= 2 ? Color.red.opacity(0.8) : .black.opacity(0.15),
                                      lineWidth: level >= 2 ? 2 : 1))
        .scaleEffect(level >= 1 ? 1 + 0.02 * sin(t * 6) : 1, anchor: .bottomTrailing)
        .padding(.trailing, bubbleTail)
        .padding(.bottom, 4)
    }
}

struct BubbleShape: Shape {
    func path(in r: CGRect) -> Path {
        // Tail on the right, pointing at the pet.
        var p = Path(roundedRect: r, cornerRadius: 10)
        let y = r.maxY - 24   // level with the pet
        p.move(to: CGPoint(x: r.maxX, y: y - 6))
        p.addLine(to: CGPoint(x: r.maxX + bubbleTail, y: y))
        p.addLine(to: CGPoint(x: r.maxX, y: y + 6))
        p.closeSubpath()
        return p
    }
}

/// Soft glow under a pet whose session is open on screen: "this is the one you're in".
struct LinkHalo: View {
    let t: Double
    var body: some View {
        let pulse = 0.75 + 0.25 * sin(t * 2.2)
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.accentColor.opacity(0.55 * pulse), .clear],
                                     center: .center, startRadius: 4, endRadius: 30))
            Circle()
                .stroke(Color.accentColor.opacity(0.9), lineWidth: 1.5)
                .frame(width: 48, height: 48)
                .scaleEffect(0.96 + 0.04 * pulse)
        }
        .frame(width: 60, height: 60)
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
            Spacer(minLength: 0)
            chip(nil, "xmark", tint: .red) { store.dismiss(record) }
                .help("Dismiss pet")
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
