import AppKit
import SwiftUI

/// Round little critters, drawn for Agent Birds. One per bird in `birdRoster`, in the same
/// order, so a session keeps its pet (and its call) whichever look is chosen.
struct Critter {
    let name: String
    let body: String            // body colour
    var back = ""               // SVG behind the body: ears, wings, spikes
    var front = ""              // SVG on the body, under the face: belly, stripes, muzzle
    var top = ""                // SVG over everything: nose, hat
    var ink = "#33272A"         // face colour
    var cheeks = "#FF8FA3"

    /// The same outline in every mood, so a pet doesn't change size when its face changes.
    func svg(_ mood: Mood) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 132" width="120" height="132">
        \(back)
        <ellipse cx="43" cy="121" rx="12" ry="7" fill="\(body)" stroke="#000" stroke-opacity=".18" stroke-width="2"/>
        <ellipse cx="77" cy="121" rx="12" ry="7" fill="\(body)" stroke="#000" stroke-opacity=".18" stroke-width="2"/>
        <path d="\(Critter.outline)" fill="\(body)" stroke="#000" stroke-opacity=".18" stroke-width="2"/>
        \(front)
        <ellipse cx="33" cy="87" rx="7" ry="4.5" fill="\(cheeks)" opacity=".65"/>
        <ellipse cx="87" cy="87" rx="7" ry="4.5" fill="\(cheeks)" opacity=".65"/>
        \(face(mood))
        \(top)
        </svg>
        """
    }

    static let outline = "M60 30C92 30 107 56 107 84C107 110 88 121 60 121C32 121 13 110 13 84C13 56 28 30 60 30Z"

    private func face(_ mood: Mood) -> String {
        let line = "fill=\"none\" stroke=\"\(ink)\" stroke-width=\"4\" stroke-linecap=\"round\""
        func eyes(_ r: Double) -> String {
            [44.0, 76.0].map { x in
                "<circle cx=\"\(x)\" cy=\"74\" r=\"\(r)\" fill=\"\(ink)\"/><circle cx=\"\(x + 2)\" cy=\"\(74 - r * 0.35)\" r=\"\(r * 0.35)\" fill=\"#fff\"/>"
            }.joined()
        }
        let closed = "<path d=\"M37 74Q44 81 51 74M69 74Q76 81 83 74\" \(line)/>"
        switch mood {
        case .working:
            return eyes(6) + "<path d=\"M54 90Q60 95 66 90\" \(line)/>"
        case .done:
            // Excited: wide sparkling eyes and a big open smile.
            let sparkle = [44.0, 76.0].map { x in "<circle cx=\"\(x - 3)\" cy=\"77\" r=\"1.8\" fill=\"#fff\"/>" }.joined()
            return eyes(9) + sparkle + "<path d=\"M35 60Q42 53 49 58M71 58Q78 53 85 60\" \(line)/><path d=\"M47 88H73Q72 106 60 106Q48 106 47 88Z\" fill=\"\(ink)\"/><ellipse cx=\"60\" cy=\"101\" rx=\"7\" ry=\"4\" fill=\"#FF7F8E\"/>"
        case .needsYou:
            // Dozed off waiting for you; the orange badge and bubble say so.
            return "\(closed)<ellipse cx=\"60\" cy=\"93\" rx=\"4\" ry=\"4.5\" fill=\"\(ink)\"/>"
        case .sleepy:
            return "\(closed)<path d=\"M57 91H63\" \(line)/>"
        }
    }

    // MARK: parts

    private static func dot(_ x: Double, _ y: Double, _ r: Double, _ c: String) -> String {
        "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(r)\" fill=\"\(c)\"/>"
    }
    private static func edge(_ d: String, _ c: String) -> String {
        "<path d=\"\(d)\" fill=\"\(c)\" stroke=\"#000\" stroke-opacity=\".18\" stroke-width=\"2\" stroke-linejoin=\"round\"/>"
    }
    private static func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ c: String, turn: Double = 0) -> String {
        "<ellipse cx=\"\(x)\" cy=\"\(y)\" rx=\"\(rx)\" ry=\"\(ry)\" fill=\"\(c)\" transform=\"rotate(\(turn) \(x) \(y))\"/>"
    }
    /// The same part on both sides.
    private static func pair(_ x: Double, _ part: (Double, Double) -> String) -> String { part(x, 1) + part(120 - x, -1) }
    private static func roundEars(_ x: Double, _ y: Double, _ r: Double, _ outer: String, _ inner: String) -> String {
        pair(x) { x, _ in "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(r)\" fill=\"\(outer)\" stroke=\"#000\" stroke-opacity=\".18\" stroke-width=\"2\"/>" + dot(x, y, r * 0.58, inner) }
    }
    private static func nose(_ c: String) -> String { oval(60, 82, 4.5, 3.2, c) }

    static let all: [Critter] = [
        Critter(name: "Bear", body: "#B98058", back: roundEars(31, 38, 14, "#B98058", "#E3B48F"),
                front: oval(60, 90, 19, 14, "#EBC7A6"), top: nose("#4A2F25")),
        Critter(name: "Bunny", body: "#F7EEF1",
                back: pair(43) { x, s in oval(x, 27, 11, 26, "#D9C9CF", turn: -8 * s) + oval(x, 27, 9.5, 24.5, "#F7EEF1", turn: -8 * s) + oval(x, 29, 4.5, 17, "#FFB9C8", turn: -8 * s) },
                top: nose("#F0849B")),
        Critter(name: "Cat", body: "#9C93B8",
                back: edge("M22 60L20 18L52 36Z", "#9C93B8") + edge("M98 60L100 18L68 36Z", "#9C93B8") + "<path d=\"M27 46L26 28L41 38ZM93 46L94 28L79 38Z\" fill=\"#F3B6C6\"/>",
                front: "<path d=\"M60 33V46M50 35V43M70 35V43\" stroke=\"#756C93\" stroke-width=\"5\" stroke-linecap=\"round\"/>", top: nose("#F08BA2")),
        Critter(name: "Fox", body: "#F0813A",
                back: edge("M20 62L16 16L54 38Z", "#F0813A") + edge("M100 62L104 16L66 38Z", "#F0813A") + "<path d=\"M25 44L23 27L40 39ZM95 44L97 27L80 39Z\" fill=\"#5B3327\"/>",
                front: "<path d=\"M15 92C30 78 50 84 60 80C70 84 90 78 105 92C101 112 84 120 60 120C36 120 19 112 15 92Z\" fill=\"#FFF4E8\"/>", top: nose("#3B2620")),
        Critter(name: "Chick", body: "#FFD54A",
                back: edge("M60 34C50 24 52 14 60 10C60 18 66 20 72 16C74 26 68 32 60 34Z", "#FFC21F") + pair(13) { x, s in oval(x, 88, 8, 15, "#FFC21F", turn: 20 * s) },
                top: "<path d=\"M52 79H68L60 87Z\" fill=\"#F58A1F\"/>"),
        Critter(name: "Koala", body: "#A9B4C0", back: roundEars(20, 46, 20, "#A9B4C0", "#F2D3DA"),
                front: oval(60, 110, 24, 10, "#DDE4EA"), top: oval(60, 80, 7, 9, "#3A3F47")),
        Critter(name: "Hedgehog", body: "#F3DCC0",
                back: edge("M8 96L2 80L12 76L4 60L17 58L13 41L28 42L29 25L43 31L50 15L60 26L70 15L77 31L91 25L92 42L107 41L103 58L116 60L108 76L118 80L112 96Z", "#7A5644"),
                front: "<path d=\"M22 62C30 40 44 32 60 32C76 32 90 40 98 62L86 54L78 60L69 50L60 58L51 50L42 60L34 54Z\" fill=\"#7A5644\"/>", top: nose("#3B2620")),
        Critter(name: "Pig", body: "#FFB3C1",
                back: edge("M24 58L20 26L48 38Z", "#FF9DB0") + edge("M96 58L100 26L72 38Z", "#FF9DB0"),
                top: oval(60, 82, 10, 6.5, "#F0869C") + oval(56, 82, 1.8, 2.8, "#B54F66") + oval(64, 82, 1.8, 2.8, "#B54F66"), cheeks: "#FF7D95"),
        Critter(name: "Turtle", body: "#8CCB7E",
                back: "<circle cx=\"60\" cy=\"72\" r=\"57\" fill=\"#5D7F4B\"/><circle cx=\"60\" cy=\"72\" r=\"52\" fill=\"#7FA35F\"/><path d=\"M60 20V40M22 38L38 50M98 38L82 50M8 76H22M112 76H98\" stroke=\"#5D7F4B\" stroke-width=\"5\"/>",
                front: oval(60, 109, 26, 10, "#D8EDB8")),
        Critter(name: "Bee", body: "#FFCF3F",
                back: pair(16) { x, s in oval(x, 52, 19, 13, "#A9CFE3", turn: 32 * s) + oval(x, 52, 17, 11, "#E4F5FD", turn: 32 * s) }
                    + "<path d=\"M48 34Q44 16 34 14M72 34Q76 16 86 14\" fill=\"none\" stroke=\"#3B2A1E\" stroke-width=\"4\" stroke-linecap=\"round\"/>" + dot(34, 14, 5, "#3B2A1E") + dot(86, 14, 5, "#3B2A1E"),
                front: "<path d=\"M29 44Q60 32 91 44L97 54Q60 42 23 54ZM17 101Q60 112 103 101L95 112Q60 122 25 112Z\" fill=\"#3B2A1E\"/>"),
        Critter(name: "Ghost", body: "#F4F3FF",
                back: pair(11) { x, s in oval(x, 80, 10, 7, "#CFCBE8", turn: 35 * s) + oval(x, 80, 8.5, 5.5, "#F4F3FF", turn: 35 * s) },
                front: "<path d=\"M40 40Q50 34 60 34\" fill=\"none\" stroke=\"#fff\" stroke-width=\"5\" stroke-linecap=\"round\"/>", ink: "#4B4668", cheeks: "#C7A6F5"),
        Critter(name: "Cactus", body: "#5FB07A",
                back: edge("M20 92H8Q-1 92 2 80V66Q3 59 9 59Q15 59 15 66V77H24Z", "#5FB07A") + edge("M100 84H112Q121 84 118 72V56Q117 49 111 49Q105 49 105 56V69H96Z", "#5FB07A"),
                front: "<path d=\"M32 52L36 57M88 52L84 57M60 108V114M36 104L40 108M84 104L80 108\" stroke=\"#E6F6D8\" stroke-width=\"3.5\" stroke-linecap=\"round\"/>",
                top: [0.0, 72, 144, 216, 288].map { a in "<ellipse cx=\"60\" cy=\"19\" rx=\"6\" ry=\"8.5\" fill=\"#FF7FA8\" transform=\"rotate(\(a) 60 28)\"/>" }.joined() + dot(60, 28, 5.5, "#FFD54A")),
        Critter(name: "Mushroom", body: "#FBEBD6",
                top: edge("M4 58C6 26 30 6 60 6C90 6 114 26 116 58C100 66 80 62 60 62C40 62 20 66 4 58Z", "#E5484D") + oval(34, 34, 9, 7.5, "#fff", turn: -25) + oval(66, 22, 10, 7, "#fff") + oval(93, 42, 7.5, 7, "#fff", turn: 25) + oval(58, 49, 6, 4.5, "#fff")),
        Critter(name: "Strawberry", body: "#F2495C",
                front: [(26.0, 66.0), (94, 66), (60, 54), (42, 52), (78, 52), (24, 103), (96, 103), (44, 112), (76, 112)].map { oval($0.0, $0.1, 2, 3.2, "#FFE08A") }.joined(),
                top: edge("M60 38L44 48L42 36L24 36L38 26L32 14L50 20L60 6L70 20L88 14L82 26L96 36L78 36L76 48Z", "#4FA65B"), ink: "#4A1420", cheeks: "#FFB0B8"),
        Critter(name: "Robot", body: "#6CC5C9",
                back: "<path d=\"M60 34V14\" stroke=\"#4A7F88\" stroke-width=\"5\"/>" + dot(60, 11, 8, "#FFB03A") + "<rect x=\"3\" y=\"70\" width=\"14\" height=\"24\" rx=\"5\" fill=\"#4A7F88\"/><rect x=\"103\" y=\"70\" width=\"14\" height=\"24\" rx=\"5\" fill=\"#4A7F88\"/>",
                front: "<rect x=\"22\" y=\"50\" width=\"76\" height=\"58\" rx=\"17\" fill=\"#E9FBFA\"/>", ink: "#24545C"),
        Critter(name: "Cloud", body: "#CFE6FA",
                back: [(24.0, 62.0, 20.0), (44, 38, 22), (76, 36, 24), (98, 62, 19), (16, 90, 16), (104, 90, 16)].map { dot($0.0, $0.1, $0.2 + 1.5, "#A9C6DF") }.joined()
                    + [(24.0, 62.0, 20.0), (44, 38, 22), (76, 36, 24), (98, 62, 19), (16, 90, 16), (104, 90, 16)].map { dot($0.0, $0.1, $0.2, "#CFE6FA") }.joined(),
                front: "<path d=\"M40 42Q50 34 60 38\" fill=\"none\" stroke=\"#fff\" stroke-width=\"6\" stroke-linecap=\"round\"/>", ink: "#3E5573"),
        Critter(name: "Avocado", body: "#5E8C3A", back: edge("M36 48C42 20 50 8 60 8C70 8 78 20 84 48Z", "#5E8C3A"),
                front: "<path d=\"M60 18C70 18 76 36 86 52C94 64 98 74 98 86C98 105 82 113 60 113C38 113 22 105 22 86C22 74 26 64 34 52C44 36 50 18 60 18Z\" fill=\"#E4EE9E\"/>" + dot(60, 42, 11, "#8A5A3B") + dot(56, 38, 3, "#B98058")),
        Critter(name: "Mouse", body: "#D9CBBE", back: roundEars(24, 34, 21, "#D9CBBE", "#F7B7C3"),
                front: "<path d=\"M24 80L8 77M24 88L9 91M96 80L112 77M96 88L111 91\" stroke=\"#8E7F73\" stroke-width=\"2.5\" stroke-linecap=\"round\"/>", top: nose("#EE7F95")),
    ]
}

/// Draws a critter once per mood and keeps the picture, trimmed to its painted area.
@MainActor
enum CritterArt {
    private static var cache: [String: NSImage] = [:]
    private static let height = 260   // pixels; enough for a Retina screen at the largest size

    static func image(_ index: Int, _ mood: Mood) -> NSImage {
        let key = "\(index)-\(mood)"
        if let i = cache[key] { return i }
        let made = render(Critter.all[index % Critter.all.count].svg(mood)) ?? NSImage()
        cache[key] = made
        return made
    }

    private static func render(_ svg: String) -> NSImage? {
        guard let art = NSImage(data: Data(svg.utf8)), art.size.height > 0 else { return nil }
        let w = Int(Double(height) * art.size.width / art.size.height)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = g
        g.imageInterpolation = .high
        art.draw(in: NSRect(x: 0, y: 0, width: w, height: height))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData, let full = rep.cgImage else { return nil }
        var minX = w, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<w where data[y * rep.bytesPerRow + x * 4 + 3] > 8 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0, let cut = full.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        return NSImage(cgImage: cut, size: NSSize(width: cut.width, height: cut.height))
    }
}

/// A critter. Its face shows the mood; it stands still.
struct CritterPet: View {
    let index: Int
    let mood: Mood

    var body: some View {
        Image(nsImage: CritterArt.image(index, mood))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
    }
}
