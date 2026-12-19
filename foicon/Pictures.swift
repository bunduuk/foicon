import AppKit
import Vision

/// What to do with the user's picture.
enum PictureUse: String, CaseIterable {
    /// lift the logo off its background and put it on a matching folder
    case logo
    /// the picture covers the folder's front, cropped round its subject
    case cover
    /// the same, with the photo turned into an illustration
    case art
    /// a finished icon, used whole. Foicon decides this itself; it's never offered as a choice.
    case asIs
    var label: String {
        switch self {
        case .logo: return "Logo on folder"
        case .cover: return "Cover the front"
        case .art: return "Turn into art"
        case .asIs: return "Finished icon"
        }
    }
}

/// A picture Foicon has looked at: what it is, the logo in it, its subject and its colours.
/// Everything happens on this Mac.
final class Picture {
    let image: CGImage
    /// What suits it best.
    let best: PictureUse
    /// The logo alone on a transparent background, trimmed. Nil when there isn't one.
    let cutout: CGImage?
    /// The logo is one colour, so it can be redrawn lighter or darker to stay readable.
    let mono: Bool
    /// The logo's average colour.
    let logoColour: RGB
    /// The plain background behind the logo, if the picture has one.
    let background: RGB?
    /// The middle of the subject, 0...1 from the top left.
    let focus: CGPoint
    /// The largest face, 0...1 from the top left.
    let face: CGRect?

    private init(face: CGRect? = nil, image: CGImage, best: PictureUse, cutout: CGImage?, mono: Bool, logoColour: RGB, background: RGB?, focus: CGPoint) {
        self.face = face; self.image = image; self.best = best; self.cutout = cutout; self.mono = mono
        self.logoColour = logoColour; self.background = background; self.focus = focus
    }

    // MARK: Loading

    private static let lock = NSLock()
    private static var cache: [String: Picture] = [:]

    /// Reads a picture once and remembers it until the file changes. Safe from any thread.
    static func at(_ path: String) -> Picture? {
        guard !path.isEmpty else { return nil }
        let full = (path as NSString).expandingTildeInPath
        let date = (try? FileManager.default.attributesOfItem(atPath: full))?[.modificationDate] as? Date
        let key = "\(full)|\(date?.timeIntervalSince1970 ?? 0)"
        lock.lock(); defer { lock.unlock() }
        if let p = cache[key] { return p }
        guard let img = NSImage(contentsOfFile: full), let cg = bitmap(img) else { return nil }
        if cache.count > 8 { cache.removeAll() }
        let p = read(cg)
        cache[key] = p
        return p
    }

    /// The image's best version as a plain sRGB bitmap, at most 2048 px on its long side.
    private static func bitmap(_ img: NSImage) -> CGImage? {
        let rep = img.representations.max { $0.pixelsWide < $1.pixelsWide }
        var w = CGFloat(rep?.pixelsWide ?? 0), h = CGFloat(rep?.pixelsHigh ?? 0)
        if w < 1 || h < 1 {                       // vector files have no pixels: draw them large
            let s = img.size; guard s.width > 0, s.height > 0 else { return nil }
            let k = 1600 / max(s.width, s.height); w = s.width * k; h = s.height * k
        }
        let k = min(1, 2048 / max(w, h))
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        guard let c = context(Int(size.width), Int(size.height)) else { return nil }
        c.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        img.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// The picture as an illustration. Made once per look.
    func art(_ look: ArtLook) -> CGImage? {
        artLock.lock(); defer { artLock.unlock() }
        if let done = arts[look] { return done }
        let made = PhotoArt.make(image, look)
        arts[look] = made
        return made
    }
    /// The subject cut out of the photo, as it is or illustrated. Nil when the photo has no clear subject.
    func cut(_ look: ArtLook?) -> PhotoArt.Cut? {
        artLock.lock(); defer { artLock.unlock() }
        let key = look?.rawValue ?? ""
        if let done = cuts[key] { return done }
        let made = PhotoArt.cut(image, look)
        cuts[key] = .some(made)
        return made
    }
    func stencil(_ look: ArtLook?) -> CGImage? {
        guard let c = cut(look) else { return nil }
        artLock.lock(); defer { artLock.unlock() }
        let key = look?.rawValue ?? ""
        if let done = stencils[key] { return done }
        let made = PhotoArt.stencil(c.image)
        stencils[key] = made
        return made
    }
    private var cuts: [String: PhotoArt.Cut?] = [:]
    private var stencils: [String: CGImage] = [:]
    private let artLock = NSLock()
    private var arts: [ArtLook: CGImage] = [:]

    // MARK: Looking at it

    private struct Pixels {
        let w: Int, h: Int
        var d: [UInt8]
        init?(_ cg: CGImage, _ w: Int, _ h: Int) {
            self.w = w; self.h = h
            d = [UInt8](repeating: 0, count: w * h * 4)
            let ok: Bool = d.withUnsafeMutableBytes { b in
                guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.interpolationQuality = .high
                c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            if !ok { return nil }
        }
        func alpha(_ i: Int) -> Double { Double(d[i * 4 + 3]) / 255 }
        /// The pixel's own colour, without its transparency.
        func rgb(_ i: Int) -> RGB {
            let a = max(1, Double(d[i * 4 + 3]))
            return RGB(unit: min(1, Double(d[i * 4]) / a), min(1, Double(d[i * 4 + 1]) / a), min(1, Double(d[i * 4 + 2]) / a))
        }
    }

    static func distance(_ a: RGB, _ b: RGB) -> Double {
        (((a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b)) / 3).squareRoot()
    }

    private static func read(_ cg: CGImage) -> Picture {
        // a small copy is enough to understand the picture
        let k = min(1, 400 / CGFloat(max(cg.width, cg.height)))
        let w = max(1, Int(CGFloat(cg.width) * k)), h = max(1, Int(CGFloat(cg.height) * k))
        func cover() -> Picture {
            let s = subject(cg)
            return Picture(face: s.face, image: cg, best: .cover, cutout: nil, mono: false, logoColour: .white, background: nil, focus: s.focus)
        }
        guard w >= 8, h >= 8, let s = Pixels(cg, w, h) else { return cover() }
        let n = w * h
        let border = (0..<n).filter { $0 % w == 0 || $0 % w == w - 1 || $0 / w == 0 || $0 / w == h - 1 }

        var strong = [Bool](repeating: false, count: n)
        var background: RGB?
        var reach = 1.0                       // how far the logo's colour is from the background
        let clear = (0..<n).filter { s.alpha($0) < 0.1 }.count
        if Double(clear) > 0.04 * Double(n) {
            for i in 0..<n { strong[i] = s.alpha(i) > 0.4 }
        } else {
            // a plain background: nearly all of the edge is one colour
            func median(_ f: (RGB) -> Double) -> Double { let v = border.map { f(s.rgb($0)) }.sorted(); return v[v.count / 2] }
            let bg = RGB(unit: median { $0.r }, median { $0.g }, median { $0.b })
            let flat = border.filter { distance(s.rgb($0), bg) < 0.1 }.count
            guard Double(flat) > 0.88 * Double(border.count) else { return cover() }
            let dist = (0..<n).map { distance(s.rgb($0), bg) }
            // a portrait on a plain backdrop is a photo, not a logo
            let faces = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([faces])
            if faces.results?.contains(where: { $0.boundingBox.height > 0.1 }) == true { return cover() }
            reach = dist.sorted()[min(n - 1, Int(Double(n) * 0.998))]
            guard reach > 0.15 else { return cover() }          // nothing stands out
            // only what stands out clearly: a faint watermark is background, not logo
            for i in 0..<n { strong[i] = dist[i] > 0.4 * reach }
            // logos are flat: few colours and hard edges. Photos shade softly from one tone to the next
            let soft = Double(dist.filter { $0 > 0.07 && $0 < 0.4 * reach }.count) / Double(n)
            var tones: [Int: Int] = [:]
            for i in 0..<n where strong[i] { let c = s.rgb(i); tones[Int(c.r * 7.99) << 6 | Int(c.g * 7.99) << 3 | Int(c.b * 7.99), default: 0] += 1 }
            let flatInk = Double(tones.values.sorted(by: >).prefix(6).reduce(0, +)) / Double(max(1, tones.values.reduce(0, +)))
            if soft > 0.12 && flatInk < 0.6 { return cover() }
            background = bg
        }

        guard let box = mainBox(strong, w, h) else { return cover() }
        let filled = Double(strong.filter { $0 }.count) / Double(n)
        if background == nil {
            // see-through, about square and nearly filling its canvas: already a finished icon
            let ratio = Double(w) / Double(h)
            if ratio > 0.8, ratio < 1.25, filled > 0.5 {
                return Picture(image: cg, best: .asIs, cutout: cg, mono: false, logoColour: .white, background: nil, focus: CGPoint(x: 0.5, y: 0.5))
            }
        } else if filled > 0.7 { return cover() }

        guard let cut = lift(cg, box: box, background: background, reach: reach) else { return cover() }
        return Picture(image: cg, best: .logo, cutout: cut.image, mono: cut.mono, logoColour: cut.colour, background: background,
                       focus: CGPoint(x: box.midX, y: box.midY))
    }

    /// The box (0...1, top-left origin) round everything that matters, ignoring specks.
    private static func mainBox(_ on: [Bool], _ w: Int, _ h: Int) -> CGRect? {
        var seen = [Bool](repeating: false, count: w * h)
        var parts: [(count: Int, x0: Int, y0: Int, x1: Int, y1: Int)] = []
        for start in 0..<(w * h) where on[start] && !seen[start] {
            var stack = [start], p = (count: 0, x0: w, y0: h, x1: 0, y1: 0)
            seen[start] = true
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                p.count += 1
                p.x0 = min(p.x0, x); p.x1 = max(p.x1, x); p.y0 = min(p.y0, y); p.y1 = max(p.y1, y)
                // a gap of a pixel or two still belongs together
                for dy in -2...2 { for dx in -2...2 {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
                    let j = ny * w + nx
                    if on[j] && !seen[j] { seen[j] = true; stack.append(j) }
                } }
            }
            parts.append(p)
        }
        guard let largest = parts.map(\.count).max(), largest >= 12 else { return nil }
        let keep = parts.filter { $0.count * 50 >= largest }
        let x0 = keep.map(\.x0).min()!, y0 = keep.map(\.y0).min()!, x1 = keep.map(\.x1).max()! + 1, y1 = keep.map(\.y1).max()! + 1
        return CGRect(x: Double(x0) / Double(w), y: Double(y0) / Double(h), width: Double(x1 - x0) / Double(w), height: Double(y1 - y0) / Double(h))
    }

    /// Cuts the logo out at full size, with clean soft edges.
    private static func lift(_ cg: CGImage, box: CGRect, background: RGB?, reach: Double) -> (image: CGImage, mono: Bool, colour: RGB)? {
        let W = CGFloat(cg.width), H = CGFloat(cg.height), pad = max(W, H) * 0.004 + 1
        let r = CGRect(x: box.minX * W, y: box.minY * H, width: box.width * W, height: box.height * H)
            .insetBy(dx: -pad, dy: -pad).integral.intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard let crop = cg.cropping(to: r), var p = Pixels(crop, crop.width, crop.height) else { return nil }
        let n = p.w * p.h
        // its colour, and whether it is all one colour
        var core: [RGB] = []
        for i in 0..<n where background.map({ distance(p.rgb(i), $0) > 0.6 * reach }) ?? (p.alpha(i) > 0.8) { core.append(p.rgb(i)) }
        guard !core.isEmpty else { return nil }
        let c = Double(core.count)
        let mean = RGB(unit: core.reduce(0) { $0 + $1.r } / c, core.reduce(0) { $0 + $1.g } / c, core.reduce(0) { $0 + $1.b } / c)
        let mono = core.reduce(0) { $0 + distance($1, mean) } / c < 0.09
        if let bg = background {
            for i in 0..<n {
                let col = p.rgb(i), d = distance(col, bg)
                // one colour: how far along from background to ink. Several: anything clearly not background.
                let a = mono ? min(1, max(0, (d / distance(mean, bg) - 0.18) / 0.7)) : min(1, max(0, (d - 0.05) / 0.12))
                var out = mean
                if !mono, a > 0 {   // take the background's colour back out of the soft edges
                    func un(_ v: Double, _ b: Double) -> Double { min(1, max(0, (v - (1 - a) * b) / a)) }
                    out = RGB(unit: un(col.r, bg.r), un(col.g, bg.g), un(col.b, bg.b))
                }
                p.d[i * 4] = UInt8(out.r * a * 255); p.d[i * 4 + 1] = UInt8(out.g * a * 255)
                p.d[i * 4 + 2] = UInt8(out.b * a * 255); p.d[i * 4 + 3] = UInt8(a * 255)
            }
        }
        let (w, h) = (p.w, p.h)
        let made: CGImage? = p.d.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        return made.map { ($0, mono, mean) }
    }

    /// The middle of the subject, found by macOS: the largest face, else the clearest object, else where the eye goes.
    private static func subject(_ cg: CGImage) -> (focus: CGPoint, face: CGRect?) {
        let faces = VNDetectFaceRectanglesRequest()
        let objects = VNGenerateObjectnessBasedSaliencyImageRequest(), attention = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        for r in [faces, objects, attention] as [VNRequest] { try? handler.perform([r]) }
        func best(_ r: [VNSaliencyImageObservation]?) -> CGRect? { r?.first?.salientObjects?.max { $0.confidence < $1.confidence }?.boundingBox }
        let face = faces.results?.map(\.boundingBox).max { $0.width * $0.height < $1.width * $1.height }
        guard let box = face ?? best(objects.results) ?? best(attention.results) else { return (CGPoint(x: 0.5, y: 0.5), nil) }
        return (CGPoint(x: box.midX, y: 1 - box.midY), face.map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) })
    }

    // MARK: Deciding

    /// The folder that suits a picture.
    static func theme(_ path: String, use: PictureUse, art: ArtLook = .night) -> FolderTheme {
        let pic = at(path)
        let look = (use == .art ? art.palette : nil) ?? pic.flatMap { use == .logo ? $0.logoPalette : nil } ?? Palette.from(imageAt: path) ?? Palettes.named("graphite")
        return FolderTheme(id: "picture", name: "Your picture", front: [], back: .white,
                           style: use == .logo ? .plain : .art, peek: .image, imagePath: path, decoration: .none,
                           art: use == .art ? art : nil).with(look)
    }

    /// Folder colours for a logo: the background it came on, so it keeps its own look.
    var logoPalette: Palette? {
        guard cutout != nil else { return nil }
        func lum(_ c: RGB) -> Double { 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
        func sat(_ c: RGB) -> Double { max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }
        // no background: a pale folder for a dark or colourful logo, a deep one for a light logo
        let base = background ?? (lum(logoColour) > 0.62 ? (sat(logoColour) > 0.15 ? logoColour.darker(0.75) : RGB(45, 70, 150))
                                                         : RGB.white.mix(logoColour, 0.08))
        // a white folder gets its depth from the logo's colour, not from grey
        let back = lum(base) > 0.85 && sat(base) < 0.12 ? (sat(logoColour) > 0.15 ? logoColour : RGB(90, 100, 125)) : base.darker(0.3)
        return Palette(id: "picture", name: "From your picture", front: [base.darker(0.07), base, base.mix(.white, 0.1)], back: back)
    }

    /// A picture that isn't square, centred on a square see-through canvas. macOS would squash it otherwise.
    static func squared(_ img: NSImage) -> NSImage {
        guard img.size.width > 0, img.size.height > 0, abs(img.size.width / img.size.height - 1) > 0.005, let cg = bitmap(img) else { return img }
        let n = 1024, k = CGFloat(n) / CGFloat(max(cg.width, cg.height))
        guard let c = context(n, n) else { return img }
        c.interpolationQuality = .high
        let w = CGFloat(cg.width) * k, h = CGFloat(cg.height) * k
        c.draw(cg, in: CGRect(x: (CGFloat(n) - w) / 2, y: (CGFloat(n) - h) / 2, width: w, height: h))
        return c.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: n, height: n)) } ?? img
    }
}
