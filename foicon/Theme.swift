import SwiftUI
import AppKit

/// An sRGB colour, stored as 0...1 components so it can be saved and compared.
struct RGB: Codable, Hashable {
    var r: Double, g: Double, b: Double

    /// 0...255 components, as in the original Python generator.
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r / 255; self.g = g / 255; self.b = b / 255 }
    init(unit r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(unit: Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
    }

    func cg(_ alpha: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(unit: r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
    func darker(_ t: Double) -> RGB { mix(RGB(unit: 0, 0, 0), t) }

    static let white = RGB(255, 255, 255)
}

/// The folder's shape and how the emblem sits on it.
enum FolderStyle: String, CaseIterable, Codable, Identifiable {
    /// the front is ripped open and the emblem peeks through
    case torn
    /// a whole front with the emblem on it
    case plain
    /// a white paper label stuck on the front, the emblem printed on it
    case label
    /// a round cut-out in the front showing the emblem inside
    case window
    /// a stitched pocket on the front
    case stitched
    /// a bold diagonal band across the front, the emblem in the band
    case stripe
    /// the emblem on a tilted instant photo, taped on
    case polaroid
    /// the emblem as a die-cut sticker with a white border
    case sticker
    /// the emblem repeated as a small tiled pattern
    case pattern
    /// the emblem pressed into the front, shown by light and shadow
    case embossed
    /// sheets of paper sticking out of the top
    case papers
    /// the emblem on a postage stamp with a postmark
    case stamp
    /// a ribbon hanging over the front edge
    case ribbon
    /// the front cut diagonally into two colours
    case split
    /// the front is covered by the user's own picture
    case art
    var id: String { rawValue }
    var label: String {
        switch self {
        case .torn: return "Torn"
        case .plain: return "Plain"
        case .label: return "Label"
        case .window: return "Window"
        case .stitched: return "Stitched"
        case .stripe: return "Stripe"
        case .polaroid: return "Polaroid"
        case .sticker: return "Sticker"
        case .pattern: return "Pattern"
        case .embossed: return "Embossed"
        case .papers: return "Papers"
        case .stamp: return "Stamp"
        case .ribbon: return "Ribbon"
        case .split: return "Split"
        case .art: return "Art"
        }
    }
}

/// The emblem: what goes on (or inside) the folder.
enum Peek: String, CaseIterable, Codable, Identifiable {
    case symbol, emoji, text, image, badge, none
    var id: String { rawValue }
    var label: String {
        switch self {
        case .badge: return "Badge"
        case .symbol: return "Symbol"
        case .emoji: return "Emoji"
        case .text: return "Text"
        case .image: return "Picture"
        case .none: return "None"
        }
    }
}

/// Small details on the folder's front, behind the emblem.
enum Decoration: String, CaseIterable, Codable, Identifiable {
    case none, sparkles, stars, hearts, confetti, bubbles, snow, dots, waves, rays
    var id: String { rawValue }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var icon: String {
        switch self {
        case .none: return "nosign"
        case .sparkles: return "plus"
        case .stars: return "sparkle"
        case .hearts: return "heart.fill"
        case .confetti: return "party.popper.fill"
        case .bubbles: return "bubbles.and.sparkles.fill"
        case .snow: return "snowflake"
        case .dots: return "circle.grid.3x3.fill"
        case .waves: return "water.waves"
        case .rays: return "rays"
        }
    }
}

/// Everything the generator needs to draw one folder icon.
struct FolderTheme: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    /// Front gradient, three stops from bottom-left to top-right.
    var front: [RGB]
    /// The back panel and tab; the inside of the tear and the shadows are derived from it.
    var back: RGB
    var style: FolderStyle = .torn
    var peek: Peek = .symbol
    var symbol = "arrow.down.circle.fill"
    var emoji = "🚀"
    /// A short word or year for the Text emblem.
    var text = "2026"
    /// The picture for the Picture emblem and the Art style.
    var imagePath = ""
    /// Colour of a symbol or text.
    var tint = RGB.white
    var decoration = Decoration.sparkles
    /// Draws the picture as an illustration instead of showing it as it is.
    var art: ArtLook?
    /// Seed for the ragged tear edges.
    var seed: UInt64 = 7

    func with(_ p: Palette) -> FolderTheme { var t = self; t.front = p.front; t.back = p.back; return t }
}

/// A colour scheme: the front gradient and the back.
struct Palette: Identifiable, Hashable {
    let id: String, name: String
    let front: [RGB]
    let back: RGB
}

enum Palettes {
    static let all: [Palette] = [
        Palette(id: "vivid", name: "Vivid", front: [RGB(255, 150, 30), RGB(255, 40, 125), RGB(125, 60, 255)], back: RGB(95, 30, 185)),
        Palette(id: "doddy", name: "Doddy", front: [RGB(245, 95, 170), RGB(110, 100, 255), RGB(40, 190, 245)], back: RGB(58, 50, 150)),
        Palette(id: "ocean", name: "Ocean", front: [RGB(40, 110, 255), RGB(40, 180, 245), RGB(70, 225, 210)], back: RGB(22, 66, 140)),
        Palette(id: "aurora", name: "Aurora", front: [RGB(46, 200, 190), RGB(90, 220, 150), RGB(166, 240, 74)], back: RGB(20, 70, 85)),
        Palette(id: "forest", name: "Forest", front: [RGB(25, 145, 95), RGB(60, 195, 120), RGB(170, 230, 110)], back: RGB(22, 80, 62)),
        Palette(id: "sunset", name: "Sunset", front: [RGB(255, 80, 110), RGB(255, 135, 80), RGB(255, 200, 70)], back: RGB(140, 45, 80)),
        Palette(id: "rose", name: "Rose", front: [RGB(255, 95, 140), RGB(255, 130, 170), RGB(255, 185, 205)], back: RGB(130, 30, 75)),
        Palette(id: "grape", name: "Grape", front: [RGB(140, 60, 230), RGB(195, 85, 225), RGB(250, 120, 190)], back: RGB(70, 35, 125)),
        Palette(id: "ink", name: "Ink", front: [RGB(45, 70, 150), RGB(70, 100, 190), RGB(110, 150, 235)], back: RGB(22, 30, 70)),
        Palette(id: "graphite", name: "Graphite", front: [RGB(85, 92, 110), RGB(125, 132, 150), RGB(175, 180, 196)], back: RGB(48, 50, 62)),
    ]
    static func named(_ id: String) -> Palette { all.first { $0.id == id } ?? all[0] }
}

/// The gallery: ready-made icons, each a style, a palette and an emblem.
enum Presets {
    static func make(_ id: String, _ name: String, _ style: FolderStyle, _ palette: String,
                     _ peek: Peek = .symbol, _ symbol: String = "star.fill", decor: Decoration = .sparkles,
                     emoji: String = "🚀", text: String = "2026") -> FolderTheme {
        FolderTheme(id: id, name: name, front: [], back: .white, style: style, peek: peek, symbol: symbol, emoji: emoji, text: text, decoration: decor)
            .with(Palettes.named(palette))
    }

    static let all: [FolderTheme] = [
        // the Mac's own kinds of folder
        make("doddy", "Downloads", .torn, "doddy", .badge),
        make("graphite", "Documents", .label, "graphite", .symbol, "doc.text.fill", decor: .none),
        make("desktop", "Desktop", .plain, "ocean", .symbol, "desktopcomputer", decor: .waves),
        make("pictures", "Pictures", .polaroid, "aurora", .symbol, "photo.fill", decor: .none),
        make("videos", "Videos", .torn, "grape", .symbol, "play.rectangle.fill"),
        make("music", "Music", .stripe, "rose", .symbol, "music.note.list", decor: .none),
        make("apps", "Applications", .window, "ink", .symbol, "square.grid.2x2.fill", decor: .dots),
        make("software", "Software", .stitched, "doddy", .symbol, "shippingbox.fill", decor: .none),
        make("wallpaper", "Wallpaper", .stamp, "sunset", .symbol, "mountain.2.fill", decor: .rays),
        make("screenshots", "Screenshots", .sticker, "ocean", .symbol, "camera.viewfinder", decor: .dots),
        make("archive", "Archive", .label, "forest", .symbol, "archivebox.fill", decor: .none),
        make("backups", "Backups", .embossed, "ink", .symbol, "externaldrive.fill", decor: .none),
        // work and study
        make("work", "Work", .stitched, "ink", .symbol, "briefcase.fill", decor: .none),
        make("school", "School", .label, "forest", .symbol, "graduationcap.fill", decor: .none),
        make("code", "Code", .plain, "ink", .symbol, "chevron.left.forwardslash.chevron.right", decor: .dots),
        make("notes", "Notes", .papers, "ocean", .symbol, "pencil", decor: .none),
        make("projects", "Projects", .split, "sunset", .symbol, "hammer.fill", decor: .none),
        make("clients", "Clients", .window, "aurora", .symbol, "person.2.fill", decor: .waves),
        make("money", "Money", .stripe, "forest", .symbol, "creditcard.fill", decor: .none),
        make("bills", "Bills", .papers, "sunset", .symbol, "doc.plaintext.fill", decor: .none),
        make("reports", "Reports", .ribbon, "graphite", .symbol, "chart.bar.fill", decor: .none),
        make("books", "Books", .ribbon, "grape", .symbol, "book.fill", decor: .none),
        make("design", "Design", .sticker, "vivid", .symbol, "scribble.variable", decor: .dots),
        make("fonts", "Fonts", .embossed, "sunset", .text, decor: .none, text: "Aa"),
        // personal
        make("family", "Family", .polaroid, "rose", .symbol, "figure.2.and.child.holdinghands", decor: .hearts),
        make("love", "Love", .window, "rose", .symbol, "heart.fill", decor: .hearts),
        make("memories", "Memories", .polaroid, "sunset", .symbol, "camera.fill", decor: .none),
        make("home", "Home", .plain, "sunset", .symbol, "house.fill", decor: .waves),
        make("health", "Health", .label, "rose", .symbol, "cross.case.fill", decor: .none),
        make("recipes", "Recipes", .stitched, "sunset", .symbol, "fork.knife", decor: .none),
        make("fitness", "Fitness", .split, "vivid", .symbol, "figure.run", decor: .none),
        make("pets", "Pets", .pattern, "aurora", .symbol, "pawprint.fill", decor: .none),
        make("letters", "Letters", .stamp, "rose", .symbol, "envelope.fill", decor: .none),
        make("private", "Private", .embossed, "graphite", .symbol, "lock.fill", decor: .none),
        make("favourites", "Favourites", .ribbon, "ink", .symbol, "star.fill", decor: .stars),
        make("year", "This year", .split, "aurora", .text, decor: .none),
        // fun
        make("paint", "Studio", .torn, "vivid", .symbol, "paintbrush.pointed.fill"),
        make("games", "Games", .stripe, "vivid", .symbol, "gamecontroller.fill", decor: .dots),
        make("grape", "Mixtape", .stripe, "grape", .symbol, "music.note", decor: .stars),
        make("party", "Party", .plain, "grape", .emoji, decor: .confetti, emoji: "🎉"),
        make("ideas", "Ideas", .sticker, "vivid", .symbol, "lightbulb.fill", decor: .rays),
        make("aurora", "Starlight", .plain, "aurora", .symbol, "star.fill", decor: .stars),
        // nature and travel
        make("ocean", "Deep sea", .window, "ocean", .symbol, "drop.fill", decor: .bubbles),
        make("sunset", "Sunny", .label, "sunset", .symbol, "sun.max.fill", decor: .rays),
        make("forest", "Garden", .stitched, "forest", .symbol, "leaf.fill", decor: .none),
        make("travel", "Travel", .stripe, "ocean", .symbol, "airplane", decor: .none),
        make("winter", "Winter", .plain, "ink", .symbol, "snowflake", decor: .snow),
        make("maps", "Maps", .stamp, "forest", .symbol, "map.fill", decor: .none),
        make("art", "Your art", .art, "graphite", .none, decor: .none),
    ]

    static func named(_ id: String) -> FolderTheme? { all.first { $0.id == id.lowercased() } }

    /// How the gallery groups them, so it reads as a few short shelves instead of one wall of icons.
    static let groups: [(title: String, ids: [String])] = [
        ("Everyday", ["doddy", "graphite", "desktop", "pictures", "videos", "music",
                      "apps", "software", "wallpaper", "screenshots", "archive", "backups"]),
        ("Work and study", ["work", "school", "code", "notes", "projects", "clients",
                            "money", "bills", "reports", "books", "design", "fonts"]),
        ("Personal", ["family", "love", "memories", "home", "health", "recipes",
                      "fitness", "pets", "letters", "private", "favourites", "year"]),
        ("Fun", ["paint", "games", "grape", "party", "ideas", "aurora"]),
        ("Nature and travel", ["ocean", "sunset", "forest", "travel", "winter", "maps"]),
        ("Make it yours", ["art"]),
    ]
}

/// Symbols offered in the emblem picker, with plain names for tooltips. Nobody types symbol names.
let symbolChoices: [(String, String)] = [
    ("arrow.down.circle.fill", "Download"), ("star.fill", "Star"), ("heart.fill", "Heart"), ("doc.text.fill", "Document"),
    ("photo.fill", "Photo"), ("camera.fill", "Camera"), ("music.note", "Music"), ("film.fill", "Film"),
    ("briefcase.fill", "Work"), ("gamecontroller.fill", "Games"), ("chevron.left.forwardslash.chevron.right", "Code"), ("book.fill", "Book"),
    ("graduationcap.fill", "School"), ("house.fill", "Home"), ("airplane", "Travel"), ("cart.fill", "Shopping"),
    ("leaf.fill", "Leaf"), ("sun.max.fill", "Sun"), ("drop.fill", "Drop"), ("bolt.fill", "Bolt"),
    ("cloud.fill", "Cloud"), ("lock.fill", "Private"), ("creditcard.fill", "Money"), ("paintbrush.pointed.fill", "Paintbrush"),
    ("play.rectangle.fill", "Video"), ("shippingbox.fill", "Software"), ("mountain.2.fill", "Wallpaper"), ("desktopcomputer", "Desktop"),
    ("archivebox.fill", "Archive"), ("externaldrive.fill", "Drive"), ("person.2.fill", "People"), ("fork.knife", "Food"),
    ("pawprint.fill", "Pets"), ("cross.case.fill", "Health"), ("hammer.fill", "Tools"), ("chart.bar.fill", "Chart"),
]

/// Emoji offered with one click.
let emojiChoices = ["🚀", "📸", "🎵", "🎮", "💼", "📚", "🏠", "✈️", "❤️", "⭐️", "🔥", "🌿"]

/// Colours for a symbol or text.
let inkChoices: [RGB] = [.white, RGB(20, 22, 30), RGB(255, 214, 70), RGB(46, 230, 197), RGB(255, 110, 150)]

extension Palette {
    /// A colour scheme taken from a picture: its three main colours for the front (darkest first) and a deep
    /// shade of the middle one for the back. Colourful pixels count more, so a small bright subject still shows.
    static func from(imageAt path: String) -> Palette? {
        guard let img = NSImage(contentsOfFile: (path as NSString).expandingTildeInPath),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let s = 36
        var px = [UInt8](repeating: 0, count: s * s * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let c = CGContext(data: buf.baseAddress, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: s, height: s))
            return true
        }
        guard drawn else { return nil }
        func lum(_ c: RGB) -> Double { 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
        func sat(_ c: RGB) -> Double { max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }
        var pts: [(c: RGB, w: Double)] = []
        for i in 0..<(s * s) {
            let a = Double(px[i * 4 + 3]) / 255
            guard a > 0.5 else { continue }
            let c = RGB(unit: min(1, Double(px[i * 4]) / 255 / a), min(1, Double(px[i * 4 + 1]) / 255 / a), min(1, Double(px[i * 4 + 2]) / 255 / a))
            pts.append((c, 0.2 + sat(c)))
        }
        guard pts.count >= 16 else { return nil }
        // k-means on colour, seeded across the brightness range
        pts.sort { lum($0.c) < lum($1.c) }
        let k = 5
        var centres = (0..<k).map { pts[min(pts.count - 1, (2 * $0 + 1) * pts.count / (2 * k))].c }
        var weight = [Double](repeating: 0, count: k)
        for _ in 0..<10 {
            var sum = [(Double, Double, Double)](repeating: (0, 0, 0), count: k)
            weight = [Double](repeating: 0, count: k)
            for p in pts {
                var best = 0, bd = Double.infinity
                for (j, c) in centres.enumerated() {
                    let d = (p.c.r - c.r) * (p.c.r - c.r) + (p.c.g - c.g) * (p.c.g - c.g) + (p.c.b - c.b) * (p.c.b - c.b)
                    if d < bd { bd = d; best = j }
                }
                sum[best].0 += p.c.r * p.w; sum[best].1 += p.c.g * p.w; sum[best].2 += p.c.b * p.w; weight[best] += p.w
            }
            for j in 0..<k where weight[j] > 0 {
                centres[j] = RGB(unit: sum[j].0 / weight[j], sum[j].1 / weight[j], sum[j].2 / weight[j])
            }
        }
        // the three that matter most, by share and colourfulness; nothing too dark or washed out for a folder front
        var front = (0..<k).filter { weight[$0] > 0 }
            .sorted { weight[$0] * (0.5 + sat(centres[$0])) > weight[$1] * (0.5 + sat(centres[$1])) }
            .prefix(3).map { centres[$0] }
        while front.count < 3 { front.append(front.last!.mix(.white, 0.25)) }
        front = front.map { c in
            var c = c
            if lum(c) < 0.22 { c = c.mix(.white, 0.22 - lum(c)) }
            if lum(c) > 0.88 { c = c.darker(lum(c) - 0.82) }
            return c
        }.sorted { lum($0) < lum($1) }
        if lum(front[2]) - lum(front[0]) < 0.12 { front[0] = front[0].darker(0.14); front[2] = front[2].mix(.white, 0.16) }
        return Palette(id: "picture", name: "From your picture", front: front, back: front[1].darker(0.58))
    }
}
