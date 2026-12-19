import AppKit
import CoreImage

/// Draws a folder icon in CoreGraphics. A port of Doddy's tools/make_folder_icon.py.
///
/// Positions are measured from a reference folder icon (252 × 242 px) and mapped to a
/// 1024 grid with `X()` / `Y()`. The whole drawing is then scaled by `fill` about the centre, so the
/// folder is about 1013 px wide on a 1024 canvas, like the Finder's own folder icons.
enum FolderArt {
    static let fill: CGFloat = 1.106
    static let K: CGFloat = 4.2
    static func X(_ x: CGFloat) -> CGFloat { (x - 123) * K + 512 }
    static func Y(_ y: CGFloat) -> CGFloat { (y - 118.5) * K + 512 }

    // MARK: Public

    static func cgImage(_ t: FolderTheme, size: Int = 1024) -> CGImage? {
        Painter(theme: t, n: size)?.draw()
    }

    /// Foicon's own app icon: a rounded tile, a folder, and a fan of paint-swatch cards rising out of it.
    /// With `tile` it's a finished icon on a pale rounded tile; without, the artwork alone on a transparent
    /// canvas, for the Icon Composer file where macOS draws the tile (light or dark) itself.
    static func appIcon(size: Int = 1024, tile: Bool = true) -> CGImage? {
        // the tile is 824 of 1024; Icon Composer's tile is the whole canvas, so the bare artwork is 1024/824 bigger
        let k: CGFloat = tile ? 1 : 1024.0 / 824.0
        return Painter(theme: Presets.all[0], n: size, zoom: 0.54 * k, center: CGPoint(x: 512, y: 512 + 70 * k))?.drawAppIcon(tile: tile)
    }

    static func image(_ t: FolderTheme, size: Int = 1024) -> NSImage? {
        guard let cg = cgImage(t, size: size) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
    }

    static func png(_ t: FolderTheme, size: Int = 1024) -> Data? {
        guard let cg = cgImage(t, size: size) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    // MARK: Shapes (1024 grid, y down)

    static func rr(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: X(x0), y: Y(y0), width: X(x1) - X(x0), height: Y(y1) - Y(y0)),
               cornerWidth: r * K, cornerHeight: r * K, transform: nil)
    }

    static func poly(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        p.closeSubpath()
        return p
    }

    static func arc(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, n: Int = 24) -> [CGPoint] {
        (0...n).map { i in
            let a = (a0 + (a1 - a0) * CGFloat(i) / CGFloat(n)) * .pi / 180
            return CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
        }
    }

    static func bezier(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, n: Int = 24) -> [CGPoint] {
        (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n), u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
        }
    }

    /// The back and its tab, in reference pixels (angles: 0 = right, 90 = down).
    static func backOutline(tabLeft rTL: CGFloat = 10, tabRight rTR: CGFloat = 9, concave rC: CGFloat = 7, backRight rBR: CGFloat = 8) -> [CGPoint] {
        let top: CGFloat = 15.25, tabL: CGFloat = 23.5, tabR: CGFloat = 108.5
        let backT: CGFloat = 32, backL: CGFloat = 17, backR: CGFloat = 225, bot: CGFloat = 200
        var pts: [CGPoint] = []
        pts += arc(tabL + rTL, top + rTL, rTL, 180, 270)           // tab: blunt top-left corner
        pts += arc(tabR - rTR, top + rTR, rTR, 270, 360)           // tab: top-right corner
        pts += arc(tabR + rC, backT - rC, rC, 180, 90)             // concave curve into the back's top
        pts += arc(backR - rBR, backT + rBR, rBR, 270, 360)        // back: top-right corner
        pts += [CGPoint(x: backR, y: bot), CGPoint(x: backL, y: bot)]
        pts += bezier(CGPoint(x: backL, y: 39), CGPoint(x: backL, y: 32), CGPoint(x: tabL, y: 31), CGPoint(x: tabL, y: 28))
        return pts
    }

    static let backPath = poly(backOutline().map { CGPoint(x: X($0.x), y: Y($0.y)) })
    /// Top of the front panel. Lower than the reference (47) so more of the back and the paper shows.
    static let frontTop: CGFloat = 55
    static let frontPath = rr(14, frontTop, 232, 221, 11)
    static let paperPath = rr(30, 45, 214, 120, 3)
    static let paperLowerPath = rr(30, 47, 214, 120, 3)
    static let lipRect = CGRect(x: X(23), y: Y(frontTop), width: X(223) - X(23), height: Y(frontTop + 1.6) - Y(frontTop))

    /// A ragged edge (1024 grid): slow wobble plus sharp paper teeth.
    static func tornLine(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ r: inout Rng,
                         big: CGFloat = 26, small: CGFloat = 9, step: CGFloat = 13) -> [CGPoint] {
        var pts: [CGPoint] = []
        var x = x0
        let p1 = r.uniform(0, 6.3), p2 = r.uniform(0, 6.3)
        while x <= x1 + step {
            let wob = big * (0.6 * sin(x / 95 + p1) + 0.4 * sin(x / 41 + p2))
            var tooth = r.uniform(-small, small) * 0.6
            if r.unit() < 0.10 { tooth += (r.unit() < 0.5 ? -1 : 1) * small * 2.2 }
            pts.append(CGPoint(x: x, y: y + wob + tooth))
            x += r.uniform(step * 0.6, step * 1.4)
        }
        return pts
    }

    /// Gradient end points across the whole canvas for an angle in degrees (y down), like the Python `gradient()`.
    static func gradientLine(_ angle: CGFloat) -> (CGPoint, CGPoint) {
        let a = angle * .pi / 180, d = CGPoint(x: cos(a), y: sin(a))
        let ts = [CGPoint(x: 0, y: 0), CGPoint(x: 1024, y: 0), CGPoint(x: 0, y: 1024), CGPoint(x: 1024, y: 1024)].map { $0.x * d.x + $0.y * d.y }
        let lo = ts.min()!, hi = ts.max()!
        return (CGPoint(x: d.x * lo, y: d.y * lo), CGPoint(x: d.x * hi, y: d.y * hi))
    }
}

/// Small deterministic random numbers (SplitMix64), so a tear looks the same every time for a seed.
struct Rng {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 1 }
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> CGFloat { CGFloat(Double(next() >> 11) / Double(1 << 53)) }
    mutating func uniform(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

/// One drawing. The context's user space is the 1024 grid with y down; masks share that mapping.
private final class Painter {
    typealias A = FolderArt
    let t: FolderTheme
    let n: Int
    /// Swapped briefly by `emblemLayer` to draw the emblem on its own.
    var ctx: CGContext
    let everything = CGRect(x: -2048, y: -2048, width: 6144, height: 6144)
    static let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    let zoom: CGFloat
    let center: CGPoint
    /// Overrides the theme's tint for symbols and text (dark ink on a white label).
    var ink: RGB?

    init?(theme: FolderTheme, n: Int, zoom: CGFloat = FolderArt.fill, center: CGPoint = CGPoint(x: 512, y: 512)) {
        self.zoom = zoom; self.center = center
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        t = theme; self.n = n; ctx = c
        applyBase(c)
        c.interpolationQuality = .high
    }

    func applyBase(_ c: CGContext) {
        let s = CGFloat(n) / 1024
        c.translateBy(x: 0, y: CGFloat(n))
        c.scaleBy(x: s, y: -s)
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: zoom, y: zoom)
        c.translateBy(x: -512, y: -512)
    }

    /// Blur radius in device pixels for a radius given in the 1024 grid.
    func px(_ v: CGFloat) -> CGFloat { v * zoom * CGFloat(n) / 1024 }

    // MARK: Masks

    /// A greyscale mask (white = paint). The closure draws in the 1024 grid with white as the fill colour.
    func mask(blur: CGFloat = 0, _ draw: (CGContext) -> Void) -> CGImage {
        let m = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        applyBase(m)
        m.setFillColor(gray: 1, alpha: 1)
        draw(m)
        let img = m.makeImage()!
        guard blur > 0 else { return img }
        let input = CIImage(cgImage: img)
        let out = input.clampedToExtent().applyingGaussianBlur(sigma: Double(px(blur))).cropped(to: input.extent)
        guard let blurred = Painter.ci.createCGImage(out, from: input.extent, format: .L8,
                                                     colorSpace: CGColorSpaceCreateDeviceGray()) else { return img }
        // re-draw into a plain grey image: clip masks must be DeviceGray without alpha
        let g = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        g.draw(blurred, in: CGRect(x: 0, y: 0, width: n, height: n))
        return g.makeImage() ?? img
    }

    /// Intersects the clip with a mask made by `mask()`.
    func clip(_ m: CGImage) {
        let saved = ctx.ctm
        ctx.concatenate(saved.inverted())
        ctx.clip(to: CGRect(x: 0, y: 0, width: n, height: n), mask: m)
        ctx.concatenate(saved)
    }

    func clip(_ p: CGPath) { ctx.addPath(p); ctx.clip() }

    /// Clips to everything outside `p`.
    func clipOutside(_ p: CGPath) {
        ctx.addRect(everything); ctx.addPath(p); ctx.clip(using: .evenOdd)
    }

    func paint(_ c: CGColor) { ctx.setFillColor(c); ctx.fill(everything) }

    /// The back panel and tab, like a real folder: a deeper shade of the front's own gradient (pulled a little
    /// toward the theme's back colour), darker towards the bottom, with a fine light rim on the top edge.
    func paintBack(_ path: CGPath, _ back: RGB, front: [(CGFloat, RGB)]) {
        scoped {
            ctx.addPath(path); ctx.clip()
            paint(front.map { ($0.0, $0.1.mix(back, 0.3).darker(0.38)) }, angle: -35)
            // deepen towards the bottom so the strip above the front reads as the inside back wall
            let r = path.boundingBox
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [RGB(0, 0, 0).cg(0), RGB(0, 0, 0).cg(0.28)] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: FolderArt.Y(FolderArt.frontTop)), options: [.drawsAfterEndLocation])
            ctx.addPath(path); ctx.setLineWidth(10); ctx.setStrokeColor(RGB.white.cg(0.28)); ctx.strokePath()
        }
    }

    func paint(_ stops: [(CGFloat, RGB)], angle: CGFloat, alphas: [CGFloat]? = nil) {
        let colors = stops.enumerated().map { i, s in s.1.cg(alphas.map { Double($0[i]) } ?? 1) }
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: colors as CFArray, locations: stops.map { $0.0 })!
        let (a, b) = FolderArt.gradientLine(angle)
        ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func scoped(_ body: () -> Void) { ctx.saveGState(); body(); ctx.restoreGState() }

    // MARK: Drawing

    func draw() -> CGImage? {
        let back = t.back
        let shadow = back.darker(0.7), shade = back.darker(0.6), deep = back.darker(0.85)
        let front = t.front.count >= 3 ? t.front : Presets.all[0].front
        let frontStops: [(CGFloat, RGB)] = [(0, front[0]), (0.45, front[1]), (1, front[2])]

        // soft shadow under the folder
        let sh = mask(blur: 16) { m in
            m.translateBy(x: 0, y: 10)
            m.addPath(A.backPath); m.fillPath()
            m.addPath(A.frontPath); m.fillPath()
        }
        scoped { clip(sh); paint(shadow.cg(0.32)) }

        // back panel and tab, then the sheet of paper
        paintBack(A.backPath, back, front: frontStops)
        scoped { clip(A.paperPath); paint(RGB.white.cg()) }
        scoped { clip(A.paperLowerPath); paint(RGB(246, 246, 252).cg()) }

        switch t.style {
        case .torn: drawTorn(frontStops: frontStops, shade: shade, deep: deep)
        case .plain:
            plainFront(frontStops)
            scoped { clip(A.frontPath); drawPeek(center: CGPoint(x: 512, y: 594), box: CGSize(width: 470, height: 290), fillRect: nil, badgeCell: 10.5) }
        case .label: drawLabel(frontStops)
        case .window: drawWindow(frontStops, deep: deep)
        case .stitched: drawStitched(frontStops)
        case .stripe: drawStripe(frontStops)
        case .polaroid: drawPolaroid(frontStops)
        case .sticker: drawSticker(frontStops)
        case .pattern: drawPattern(frontStops)
        case .embossed: drawEmbossed(frontStops)
        case .papers: drawPapers(frontStops)
        case .stamp: drawStamp(frontStops)
        case .ribbon: drawRibbon(frontStops)
        case .split: drawSplit(frontStops)
        case .art: drawArt(frontStops)
        }

        return ctx.makeImage()
    }

    func drawTorn(frontStops: [(CGFloat, RGB)], shade: RGB, deep: RGB) {
        var rng = Rng(t.seed)
        let top = A.tornLine(A.X(14) - 20, A.X(232) + 20, 360, &rng, big: 22, small: 8)
        let bot = A.tornLine(A.X(14) - 20, A.X(232) + 20, 676, &rng, big: 24, small: 8)
        let hole = A.poly(top + bot.reversed())
        func bandW(_ x: CGFloat, _ ph: CGFloat) -> CGFloat { 9 + 6 * sin(x / 37 + ph) + rng.uniform(-2, 2) }
        let topF = top.map { CGPoint(x: $0.x, y: $0.y - bandW($0.x, 0.3)) }
        let botF = bot.map { CGPoint(x: $0.x, y: $0.y + bandW($0.x, 2.1)) }
        let fiber = A.poly(topF + botF.reversed())               // pale paper core round the tear
        let curl = A.poly(topF.map { CGPoint(x: $0.x, y: $0.y - 34) } + botF.map { CGPoint(x: $0.x, y: $0.y + 34) }.reversed())

        // the front, minus the torn band
        scoped { clip(A.frontPath); clipOutside(fiber); paint(frontStops, angle: -35); decorate() }
        // curl shadow along both torn edges
        let curlMask = mask(blur: 8) { m in
            m.addPath(A.frontPath); m.clip()
            m.addPath(curl); m.fillPath()
            m.setFillColor(gray: 0, alpha: 1); m.addPath(fiber); m.fillPath()
        }
        scoped { clip(curlMask); paint(shade.cg(0.22)) }
        // light top lip, straight part only
        scoped { clip(A.frontPath); ctx.setFillColor(RGB.white.cg(70.0 / 255)); ctx.fill(A.lipRect) }
        // white ragged paper edges
        scoped { clip(A.frontPath); clip(fiber); clipOutside(hole); paint(RGB(255, 246, 250).cg()) }

        // inside the folder: the picture peeking out, then a soft shadow under the top edge
        scoped {
            clip(A.frontPath); clip(hole)
            paint([(0, t.back.darker(0.55)), (1, t.back.darker(0.25))], angle: 90)
            if t.decoration == .sparkles && t.peek != .image {
                spark(210, 474, RGB(205, 205, 220).cg(230.0 / 255), 10)
                spark(273, 614, RGB(245, 210, 85).cg(), 10)
                spark(818, 456, RGB(245, 210, 85).cg(), 10)
                spark(766, 605, RGB(205, 205, 220).cg(230.0 / 255), 10)
            }
            drawPeek(center: CGPoint(x: 512, y: 518), box: CGSize(width: 440, height: 250),
                     fillRect: CGRect(x: A.X(14), y: 330, width: A.X(232) - A.X(14), height: 380), badgeCell: 12)
            let edge = mask(blur: 9) { m in
                m.fill(everything)
                m.translateBy(x: 0, y: 12)
                m.setFillColor(gray: 0, alpha: 1); m.addPath(fiber); m.fillPath()
            }
            clip(edge)
            paint(deep.cg(0.55))
        }
    }


    // MARK: Other styles

    func plainFront(_ frontStops: [(CGFloat, RGB)], decorated: Bool = true) {
        scoped { clip(A.frontPath); paint(frontStops, angle: -35) }
        if decorated { decorate() }
        lip()
    }

    /// The small details on the front, under the emblem. They keep to the edges, where the emblem isn't.
    func decorate() {
        let light = t.front[1].r + t.front[1].g + t.front[1].b > 2.2      // a pale folder needs darker details
        let pale = light ? t.back.mix(t.front[1], 0.35) : RGB.white, gold = light ? RGB(240, 170, 30) : RGB(255, 224, 90)
        let spots: [(x: CGFloat, y: CGFloat, k: CGFloat)] = [
            (140, 830, 1), (880, 310, 1), (872, 835, 1.1), (135, 345, 0.95), (330, 880, 0.65), (690, 878, 0.7),
            (330, 305, 0.6), (690, 318, 0.65), (905, 575, 0.75), (112, 590, 0.7),
        ]
        var rng = Rng(t.seed &+ 101)
        scoped {
            clip(A.frontPath)
            switch t.decoration {
            case .none: break
            case .sparkles:
                spark(140, 830, pale.cg(220.0 / 255), 12); spark(880, 300, pale.cg(230.0 / 255), 12); spark(870, 830, gold.cg(), 12)
            case .stars:
                for (i, s) in spots.enumerated() {
                    PhotoArt.star(ctx, s.x, s.y, 40 * s.k, i % 3 == 2 ? gold : pale, alpha: 0.92)
                    ctx.setFillColor(pale.cg(0.8)); ctx.fillEllipse(in: CGRect(x: s.x + 44, y: s.y - 46, width: 10, height: 10))
                }
            case .hearts:
                let kept = ink
                for (i, s) in spots.enumerated() {
                    ink = i % 3 == 2 ? (light ? RGB(255, 92, 130) : RGB(255, 214, 224)) : pale
                    scoped {
                        ctx.concatenate(rotation(CGPoint(x: s.x, y: s.y), i % 2 == 0 ? -16 : 14))
                        symbol("heart.fill", center: CGPoint(x: s.x, y: s.y), box: CGSize(width: 62 * s.k, height: 58 * s.k), alpha: 0.8)
                    }
                }
                ink = kept
            case .confetti:
                let colours = [RGB.white, RGB(255, 224, 90), RGB(70, 235, 205), RGB(255, 120, 160), RGB(120, 200, 255)]
                for i in 0..<64 {
                    let x = rng.uniform(70, 955), y = rng.uniform(262, 930), turn = rng.uniform(0, 180), round = rng.unit() < 0.3
                    // leave the middle clear for the emblem
                    if pow((x - 512) / 270, 2) + pow((y - 594) / 200, 2) < 1 { continue }
                    scoped {
                        ctx.concatenate(rotation(CGPoint(x: x, y: y), turn))
                        let r = round ? CGRect(x: x - 9, y: y - 9, width: 18, height: 18) : CGRect(x: x - 16, y: y - 6, width: 32, height: 12)
                        ctx.addPath(CGPath(roundedRect: r, cornerWidth: round ? 9 : 4, cornerHeight: round ? 9 : 4, transform: nil))
                        ctx.setFillColor(colours[i % colours.count].cg(0.95)); ctx.fillPath()
                    }
                }
            case .bubbles:
                for (i, s) in spots.enumerated() {
                    let r = (i % 2 == 0 ? 44 : 26) * s.k + rng.uniform(0, 8)
                    let o = CGRect(x: s.x - r, y: s.y - r, width: 2 * r, height: 2 * r)
                    ctx.setFillColor(pale.cg(0.16)); ctx.fillEllipse(in: o)
                    ctx.setStrokeColor(pale.cg(0.7)); ctx.setLineWidth(5); ctx.strokeEllipse(in: o)
                    ctx.setFillColor(pale.cg(0.85)); ctx.fillEllipse(in: CGRect(x: s.x - r * 0.5, y: s.y - r * 0.55, width: r * 0.34, height: r * 0.34))
                }
            case .snow:
                let kept = ink
                ink = pale
                for s in spots { symbol("snowflake", center: CGPoint(x: s.x, y: s.y), box: CGSize(width: 74 * s.k, height: 74 * s.k), alpha: 0.75) }
                ink = kept
                for _ in 0..<26 {
                    let x = rng.uniform(70, 955), y = rng.uniform(265, 925), r = rng.uniform(4, 8)
                    ctx.setFillColor(pale.cg(0.7)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                }
            case .dots:
                // printed dots, large in the bottom right corner and fading out towards the middle
                for y in stride(from: CGFloat(270), through: 950, by: 34) {
                    for x in stride(from: CGFloat(70), through: 980, by: 34) {
                        let near = 1 - hypot(x - 970, y - 942) / 640
                        guard near > 0.02 else { continue }
                        let r = 13 * near + 1.5
                        ctx.setFillColor(pale.cg(Double(0.34 * near + 0.06))); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                    }
                }
            case .waves:
                for (i, w) in [CGFloat(20), 15, 10].enumerated() {
                    let y = 800 + CGFloat(i) * 50
                    ctx.move(to: CGPoint(x: 40, y: y + 46))
                    ctx.addCurve(to: CGPoint(x: 990, y: y - 18), control1: CGPoint(x: 360, y: y + 70), control2: CGPoint(x: 620, y: y - 60))
                    ctx.setStrokeColor(pale.cg(0.4 - Double(i) * 0.08)); ctx.setLineWidth(w); ctx.strokePath()
                }
            case .rays:
                let c = CGPoint(x: 512, y: 594)
                for i in 0..<14 {
                    let a = CGFloat(i) / 14 * 2 * .pi, half = CGFloat.pi / 28
                    ctx.move(to: c)
                    ctx.addLine(to: CGPoint(x: c.x + 900 * cos(a - half), y: c.y + 900 * sin(a - half)))
                    ctx.addLine(to: CGPoint(x: c.x + 900 * cos(a + half), y: c.y + 900 * sin(a + half)))
                    ctx.closePath()
                }
                ctx.setFillColor(pale.cg(0.13)); ctx.fillPath()
            }
        }
    }

    func lip() { scoped { clip(A.frontPath); ctx.setFillColor(RGB.white.cg(70.0 / 255)); ctx.fill(A.lipRect) } }

    /// A soft shadow of `path`, moved down by `dy`, painted only outside the path itself.
    func dropShadow(_ path: CGPath, dy: CGFloat, blur: CGFloat, _ color: CGColor) {
        let m = mask(blur: blur) { m in
            m.translateBy(x: 0, y: dy); m.addPath(path); m.fillPath()
        }
        scoped { clip(A.frontPath); clipOutside(path); clip(m); paint(color) }
    }

    /// A white paper label on the front with the emblem printed on it in a dark ink.
    func drawLabel(_ frontStops: [(CGFloat, RGB)]) {
        plainFront(frontStops)
        let r = CGRect(x: 512 - 280, y: 440, width: 560, height: 310)
        let label = CGPath(roundedRect: r, cornerWidth: 46, cornerHeight: 46, transform: nil)
        dropShadow(label, dy: 12, blur: 12, t.back.darker(0.6).cg(0.35))
        scoped {
            clip(label)
            paint([(0, RGB(255, 255, 255)), (1, RGB(240, 240, 247))], angle: 90)
            // a coloured strip along the top of the label
            ctx.setFillColor(t.front[1].cg(0.9)); ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 34))
        }
        ink = darkInk()
        scoped { clip(label); drawPeek(center: CGPoint(x: 512, y: 612), box: CGSize(width: 460, height: 236), fillRect: CGRect(x: 250, y: 492, width: 524, height: 240), badgeCell: 9) }
        ink = nil
    }

    /// A round cut-out in the front: the emblem sits on the dark inside of the folder.
    func drawWindow(_ frontStops: [(CGFloat, RGB)], deep: RGB) {
        let c = CGPoint(x: 512, y: 596), r: CGFloat = 222
        let hole = CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
        scoped { clip(A.frontPath); clipOutside(hole); paint(frontStops, angle: -35); decorate() }
        lip()
        scoped {
            clip(hole)
            paint([(0, t.back.darker(0.55)), (1, t.back.darker(0.2))], angle: 90)
            if t.decoration == .sparkles && t.peek != .image {
                spark(c.x - 140, c.y - 60, RGB(205, 205, 220).cg(230.0 / 255), 9)
                spark(c.x + 130, c.y + 90, RGB(245, 210, 85).cg(), 9)
            }
            drawPeek(center: c, box: CGSize(width: 270, height: 250), fillRect: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), badgeCell: 10)
            // shadow under the top edge of the cut, so it reads as a hole
            let edge = mask(blur: 12) { m in
                m.fill(everything)
                m.translateBy(x: 0, y: 18)
                m.setFillColor(gray: 0, alpha: 1); m.addPath(hole); m.fillPath()
            }
            clip(edge)
            paint(deep.cg(0.6))
        }
        // a light rim round the cut
        scoped {
            ctx.addPath(hole); ctx.setLineWidth(16); ctx.setStrokeColor(RGB.white.cg(0.55)); ctx.strokePath()
        }
    }

    /// A pocket sewn onto the front, edged with a dashed stitch.
    func drawStitched(_ frontStops: [(CGFloat, RGB)]) {
        plainFront(frontStops)
        // a stitch all round the front's edge
        let frontR = A.frontPath.boundingBox.insetBy(dx: 30, dy: 30)
        let edgeStitch = CGPath(roundedRect: CGRect(x: frontR.minX, y: frontR.minY + 14, width: frontR.width, height: frontR.height - 14),
                                cornerWidth: 26, cornerHeight: 26, transform: nil)
        stitch(edgeStitch, alpha: 0.55, width: 7)
        let pocketR = CGRect(x: 150, y: 470, width: 724, height: 430)
        let pocket = CGPath(roundedRect: pocketR, cornerWidth: 54, cornerHeight: 54, transform: nil)
        dropShadow(pocket, dy: -10, blur: 10, t.back.darker(0.5).cg(0.35))
        scoped { clip(pocket); paint(frontStops.map { ($0.0, $0.1.darker(0.12)) }, angle: -35) }
        scoped { clip(pocket); ctx.setFillColor(RGB.white.cg(0.22)); ctx.fill(CGRect(x: pocketR.minX, y: pocketR.minY, width: pocketR.width, height: 6)) }
        stitch(CGPath(roundedRect: pocketR.insetBy(dx: 26, dy: 26), cornerWidth: 34, cornerHeight: 34, transform: nil), alpha: 0.85, width: 8)
        let inside = CGPath(roundedRect: pocketR.insetBy(dx: 44, dy: 44), cornerWidth: 22, cornerHeight: 22, transform: nil)
        scoped { clip(t.peek == .image && picture()?.cutout == nil ? inside : pocket); drawPeek(center: CGPoint(x: pocketR.midX, y: pocketR.midY + 6), box: CGSize(width: 420, height: 240), fillRect: pocketR.insetBy(dx: 44, dy: 44), badgeCell: 8.5) }
    }

    func stitch(_ path: CGPath, alpha: CGFloat, width: CGFloat) {
        scoped {
            ctx.addPath(path)
            ctx.setLineWidth(width); ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [22, 18])
            ctx.setStrokeColor(RGB.white.cg(alpha)); ctx.strokePath()
        }
    }

    /// A bold diagonal band across the front in the back's colour, the emblem in the band.
    func drawStripe(_ frontStops: [(CGFloat, RGB)]) {
        plainFront(frontStops)
        let tilt: CGFloat = 150
        let top: CGFloat = 430, h: CGFloat = 300
        let band = A.poly([CGPoint(x: -100, y: top + tilt), CGPoint(x: 1124, y: top - tilt * 0.2),
                           CGPoint(x: 1124, y: top - tilt * 0.2 + h), CGPoint(x: -100, y: top + tilt + h)])
        dropShadow(band, dy: 12, blur: 12, t.back.darker(0.6).cg(0.3))
        scoped {
            clip(A.frontPath); clip(band)
            paint([(0, t.back.mix(t.front[0], 0.15)), (1, t.back.darker(0.2))], angle: -35)
        }
        // thin light edges along the band
        scoped {
            clip(A.frontPath)
            ctx.setLineWidth(9); ctx.setStrokeColor(RGB.white.cg(0.8))
            ctx.move(to: CGPoint(x: -100, y: top + tilt)); ctx.addLine(to: CGPoint(x: 1124, y: top - tilt * 0.2))
            ctx.move(to: CGPoint(x: -100, y: top + tilt + h)); ctx.addLine(to: CGPoint(x: 1124, y: top - tilt * 0.2 + h))
            ctx.strokePath()
        }
        // the band's middle at x = 512
        let midY = top + tilt - (tilt * 1.2) * (612 / 1224) + h / 2
        if t.peek == .image, let pic = picture(), pic.cutout == nil {
            if let cut = pic.cut(t.art) {
                // the subject rises out of the band, over its top edge
                let below = A.poly([CGPoint(x: -100, y: -200), CGPoint(x: 1124, y: -200), CGPoint(x: 1124, y: top - tilt * 0.2 + h - 5), CGPoint(x: -100, y: top + tilt + h - 5)])
                scoped { clip(A.frontPath); clip(below); stand(cut, in: CGRect(x: 54, y: 262, width: 916, height: 640)) }
            } else {
                scoped { clip(A.frontPath); clip(band); fillPhoto(pic, CGRect(x: 54, y: 395, width: 916, height: 490)) }
            }
            return
        }
        scoped { clip(A.frontPath); clip(band); drawPeek(center: CGPoint(x: 512, y: midY), box: CGSize(width: 400, height: 210), fillRect: nil, badgeCell: 8) }
    }

    /// The user's own picture covers the front. Without one, a placeholder.
    func drawArt(_ frontStops: [(CGFloat, RGB)]) {
        guard let pic = picture() else {
            plainFront(frontStops)
            ink = RGB.white
            scoped { clip(A.frontPath); symbol("photo.on.rectangle.angled", center: CGPoint(x: 512, y: 590), box: CGSize(width: 300, height: 220), alpha: 0.75) }
            ink = nil
            return
        }
        let box = A.frontPath.boundingBox
        scoped {
            clip(A.frontPath)
            paint(t.back.cg())
            drawImage(shown(pic), in: cover(pic, box))
            decorate()
            // a light sheen at the top and a gentle shade at the bottom, so it still reads as a folder front
            paint([(0, RGB.white), (0.35, RGB.white)], angle: 90, alphas: [0.18, 0])
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [RGB(0, 0, 0).cg(0), RGB(0, 0, 0).cg(0.22)] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: box.midY), end: CGPoint(x: 0, y: box.maxY), options: [])
        }
        lip()
        scoped { ctx.addPath(A.frontPath); ctx.setLineWidth(6); ctx.setStrokeColor(RGB.white.cg(0.35)); ctx.strokePath() }
    }

    /// The emblem's colour on white paper: a light tint is swapped for a dark shade of the folder.
    func darkInk() -> RGB {
        t.tint.r + t.tint.g + t.tint.b > 2.4 ? t.back.mix(t.front[1], 0.25).darker(0.1) : t.tint
    }

    func rotation(_ c: CGPoint, _ deg: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: c.x, y: c.y).rotated(by: deg * .pi / 180).translatedBy(x: -c.x, y: -c.y)
    }

    func picture() -> Picture? { Picture.at(t.imagePath) }

    /// How much room a logo gets in each style: it's the whole point of the folder, so as much as fits.
    func logoBox(_ box: CGSize, shape: CGFloat) -> CGSize {
        switch t.style {
        case .plain: return CGSize(width: 730, height: 470)
        case .papers, .split: return CGSize(width: 720, height: 450)
        case .ribbon: return CGSize(width: 500, height: 420)
        case .sticker: return CGSize(width: 640, height: 400)
        case .embossed: return CGSize(width: 700, height: 440)
        case .torn: return CGSize(width: 700, height: 230)
        case .stitched: return CGSize(width: 600, height: 290)
        case .stripe: return CGSize(width: 560, height: 200)
        case .label: return CGSize(width: 480, height: 220)
        case .pattern: return CGSize(width: 142, height: 92)
        case .window:   // the widest box of this shape inside the circle
            let w = 2 * 186 / (1 + 1 / (shape * shape)).squareRoot()
            return CGSize(width: w, height: w / shape)
        default: return box
        }
    }

    /// A photo used as the emblem. Each style has its own way, so it's never just a small box on the front.
    func photoPeek(_ pic: Picture, center: CGPoint, fillRect: CGRect?) {
        if let fillRect {
            if t.style == .label {
                scoped { clip(CGPath(roundedRect: fillRect, cornerWidth: 24, cornerHeight: 24, transform: nil)); fillPhoto(pic, fillRect) }
            } else { fillPhoto(pic, fillRect, trim: t.style == .torn ? 44 : 0) }
            return
        }       // an opening, a label or a pocket: fill it
        let front = A.frontPath.boundingBox
        switch t.style {
        case .pattern:
            if let cut = pic.cut(t.art) {
                drawImage(cut.image, in: aspect(CGSize(width: cut.image.width, height: cut.image.height), in: CGRect(x: center.x - 66, y: center.y - 62, width: 132, height: 124), fill: false))
            } else { printed(pic, center: center, size: CGSize(width: 120, height: 92), border: 5) }
        case .sticker:
            if let cut = pic.cut(t.art) {
                drawImage(cut.image, in: aspect(CGSize(width: cut.image.width, height: cut.image.height), in: CGRect(x: 512 - 330, y: 594 - 275, width: 660, height: 550), fill: false))
            } else { printed(pic, center: center, size: CGSize(width: 620, height: 450), border: 0) }
        case .embossed:
            if let cut = pic.cut(t.art), let s = pic.stencil(t.art) { stand(cut, in: front, drawing: s) }
            else if let s = PhotoArt.stencil(shown(pic)) { printed(pic, center: center, size: CGSize(width: 680, height: 560), border: 0, drawing: s) }
        default:
            let room = t.style == .ribbon ? CGRect(x: front.minX, y: front.minY, width: 700 - front.minX, height: front.height) : front
            // a subject cut off on the right runs on behind the ribbon to the folder's edge
            if let cut = pic.cut(t.art) { stand(cut, in: cut.right ? front : room) }
            else { printed(pic, center: CGPoint(x: room.midX, y: room.midY), size: CGSize(width: room.width * 0.74, height: 500), border: 16) }
        }
    }

    /// Fills a space with the photo. Where that would crop a face, the person is shown head and shoulders instead.
    /// `trim` is how much of the top and bottom the opening's own edge hides (a tear).
    func fillPhoto(_ pic: Picture, _ r: CGRect, trim: CGFloat = 0) {
        var d = cover(pic, r)
        let seen = r.insetBy(dx: 0, dy: trim)
        // never cut the top of the head (or of any subject) off
        if d.height > r.height, let box = pic.cut(t.art)?.box {
            let top = d.minY + box.minY * d.height, want = seen.minY + seen.height * 0.07
            if top < want { d.origin.y = min(r.minY, d.minY + want - top) }
        }
        if let f = pic.face, f.height * d.height * 1.6 > seen.height, let cut = pic.cut(t.art) {
            if let sky = t.art?.sky, !sky.isEmpty {
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: sky.map { $0.cg() } as CFArray, locations: [0, 0.55, 1])!
                scoped { ctx.clip(to: r); ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.maxY), options: [])
                    if t.art != .painted, let light = t.art?.light {
                        for (i, p) in [(0.46, 0.3), (0.58, 0.68), (0.66, 0.24), (0.76, 0.52), (0.85, 0.28), (0.92, 0.7), (0.07, 0.25), (0.52, 0.5), (0.7, 0.8)].enumerated() {
                            let x = r.minX + CGFloat(p.0) * r.width, y = seen.minY + CGFloat(p.1) * seen.height
                            if i % 3 == 0 { PhotoArt.star(ctx, x, y, r.height * 0.075, light) }
                            else { ctx.setFillColor(light.cg(0.9)); let q = r.height * 0.012; ctx.fillEllipse(in: CGRect(x: x - q, y: y - q, width: 2 * q, height: 2 * q)) }
                        }
                    }
                }
            }
            let whole = seen.height / (f.height * 1.75)                 // the photo's height at this size
            let s = whole * cut.box.height / CGFloat(cut.image.height)
            let size = CGSize(width: CGFloat(cut.image.width) * s, height: CGFloat(cut.image.height) * s)
            var x = r.midX - ((f.midX - cut.box.minX) / cut.box.width) * size.width
            if cut.left { x = min(x, r.minX) }
            if cut.right { x = max(x, r.maxX - size.width) }
            scoped { ctx.clip(to: r); drawImage(cut.image, in: CGRect(origin: CGPoint(x: x, y: seen.minY + seen.height * 0.04), size: size)) }
        } else {
            scoped { ctx.clip(to: r); drawImage(shown(pic), in: d) }
        }
    }

    /// Stands a cut-out subject in `r`, as large as fits. Sides the photo cut off meet the same side of `r`.
    func stand(_ c: PhotoArt.Cut, in r: CGRect, drawing: CGImage? = nil) {
        let w = CGFloat(c.image.width), h = CGFloat(c.image.height)
        var s = min(r.height * 0.93 / h, r.width * 0.94 / w)
        if c.left && c.right { s = r.width / w }
        if c.top { s = max(s, r.height / h) }
        let size = CGSize(width: w * s, height: h * s)
        let x = c.left ? r.minX : c.right ? r.maxX - size.width : r.midX - size.width / 2
        // too tall: keep the head and let the rest run off the bottom
        let y = c.top ? r.minY : size.height > r.height * 0.93 ? r.minY + r.height * 0.07 : c.bottom ? r.maxY - size.height : r.midY - size.height / 2
        drawImage(drawing ?? c.image, in: CGRect(origin: CGPoint(x: x, y: y), size: size))
    }

    /// A photo without a clear subject (a landscape, say), as a print with rounded corners and a white border.
    func printed(_ pic: Picture, center: CGPoint, size: CGSize, border: CGFloat, drawing: CGImage? = nil) {
        let r = aspect(CGSize(width: pic.image.width, height: pic.image.height), in: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height), fill: false)
        let round = min(r.width, r.height) * 0.07
        if border > 0 {
            ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -border, dy: -border), cornerWidth: round + border, cornerHeight: round + border, transform: nil))
            ctx.setFillColor(RGB.white.cg()); ctx.fillPath()
        }
        scoped { clip(CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil)); drawImage(drawing ?? shown(pic), in: r) }
    }

    /// The picture itself, or its illustration.
    func shown(_ p: Picture) -> CGImage { t.art.flatMap { p.art($0) } ?? p.image }

    func drawImage(_ cg: CGImage, in r: CGRect, recolour: RGB? = nil) {
        scoped {
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.saveGState()
            ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
            ctx.draw(cg, in: CGRect(origin: .zero, size: r.size))
            ctx.restoreGState()
            if let c = recolour { ctx.setBlendMode(.sourceIn); ctx.setFillColor(c.cg()); ctx.fill(r.insetBy(dx: -8, dy: -8)) }
            ctx.endTransparencyLayer()
        }
    }

    /// Where to draw a picture so it fills `r` with its subject as near the middle as the edges allow.
    func cover(_ p: Picture, _ r: CGRect) -> CGRect {
        var d = aspect(CGSize(width: p.image.width, height: p.image.height), in: r, fill: true)
        d.origin.x = min(r.minX, max(r.maxX - d.width, r.midX - p.focus.x * d.width))
        d.origin.y = min(r.minY, max(r.maxY - d.height, r.midY - p.focus.y * d.height))
        return d
    }

    /// A one-colour logo that would be lost on this style's surface is redrawn white or dark.
    func logoInk(_ p: Picture) -> RGB? {
        guard p.mono else { return nil }
        func lum(_ c: RGB) -> Double { 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
        let ground: Double
        switch t.style {
        case .torn, .window, .stripe: ground = lum(t.back.darker(0.35))
        case .label, .sticker: ground = 1
        case .polaroid, .stamp: ground = p.background.map(lum) ?? lum(t.back.darker(0.3))
        default: ground = lum(t.front[1])
        }
        guard abs(lum(p.logoColour) - ground) < 0.3 else { return nil }
        return ground > 0.5 ? t.back.darker(0.7) : .white
    }

    /// Fills `r` like a photo: the picture (cropped to fill) or the emblem on a dark backdrop.
    /// The caller has already clipped to `r` (and rotated, if the photo is tilted).
    func photo(_ r: CGRect) {
        paint([(0, t.back.darker(0.45)), (1, t.back.mix(t.front[1], 0.35))], angle: 90)
        if t.peek == .image, let pic = picture() {
            if let cut = pic.cutout {
                if let bg = pic.background { paint(bg.cg()) }
                drawImage(cut, in: aspect(CGSize(width: cut.width, height: cut.height), in: r.insetBy(dx: r.width * 0.1, dy: r.height * 0.1), fill: false), recolour: logoInk(pic))
            } else {
                fillPhoto(pic, r)
            }
        } else {
            drawPeek(center: CGPoint(x: r.midX, y: r.midY), box: CGSize(width: r.width * 0.74, height: r.height * 0.6),
                     fillRect: nil, badgeCell: min(r.width, r.height) * 0.62 / 26)
        }
    }

    // MARK: Shape tools: the emblem's own outline, through Core Image

    /// The emblem drawn alone on a transparent canvas, in the same grid, for styles that need its shape.
    func emblemLayer(center: CGPoint, box: CGSize, badgeCell: CGFloat) -> CGImage? {
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        applyBase(c); c.interpolationQuality = .high
        let saved = ctx
        ctx = c
        drawPeek(center: center, box: box, fillRect: nil, badgeCell: badgeCell)
        ctx = saved
        return c.makeImage()
    }

    /// Draws a full-canvas image made by `emblemLayer` back onto the icon.
    func drawLayer(_ img: CGImage) {
        scoped { ctx.concatenate(ctx.ctm.inverted()); ctx.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n)) }
    }

    var canvas: CGRect { CGRect(x: 0, y: 0, width: n, height: n) }

    /// A layer's coverage as grey (white = emblem) on black.
    func coverage(_ img: CGImage) -> CIImage {
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0), a = CIVector(x: 0, y: 0, z: 0, w: 1)
        return CIImage(cgImage: img).applyingFilter("CIColorMatrix", parameters: ["inputRVector": a, "inputGVector": a, "inputBVector": a,
                                                                     "inputAVector": zero, "inputBiasVector": a]).cropped(to: canvas)
    }

    func opaque(_ ci: CIImage) -> CIImage { ci.composited(over: CIImage(color: .black).cropped(to: canvas)).cropped(to: canvas) }

    /// Moved by (dx, dy) in the grid (y down).
    func shifted(_ ci: CIImage, _ dx: CGFloat, _ dy: CGFloat) -> CIImage {
        opaque(ci.transformed(by: CGAffineTransform(translationX: px(dx), y: -px(dy))))
    }

    /// Where `a` is and `b` isn't.
    func minus(_ a: CIImage, _ b: CIImage) -> CIImage {
        opaque(b).applyingFilter("CISubtractBlendMode", parameters: [kCIInputBackgroundImageKey: opaque(a)]).cropped(to: canvas)
    }

    /// Grown outwards by `r` (grid units): the white border of a die-cut sticker.
    func grown(_ ci: CIImage, _ r: CGFloat) -> CIImage {
        opaque(opaque(ci).applyingFilter("CIMorphologyMaximum", parameters: ["inputRadius": max(1, px(r))]))
    }

    /// The same shape with its corners and notches smoothed, as a cutter would leave it.
    func rounded(_ ci: CIImage, _ r: CGFloat) -> CIImage {
        let k: CGFloat = 7
        return opaque(opaque(ci).clampedToExtent().applyingGaussianBlur(sigma: Double(px(r))).cropped(to: canvas)
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                                                          "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputBiasVector": CIVector(x: -k * 0.4, y: -k * 0.4, z: -k * 0.4, w: 0)])
            .applyingFilter("CIColorClamp"))
    }

    /// A clip mask from a grey Core Image image.
    func ciMask(_ ci: CIImage, blur: CGFloat = 0) -> CGImage {
        var img = opaque(ci)
        if blur > 0 { img = img.clampedToExtent().applyingGaussianBlur(sigma: Double(px(blur))).cropped(to: canvas) }
        let g = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        if let out = Painter.ci.createCGImage(img, from: canvas, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()) {
            g.draw(out, in: canvas)
        }
        return g.makeImage()!
    }

    // MARK: More styles

    /// The emblem on an instant photo, tilted, held on with two strips of tape.
    func drawPolaroid(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        let c = CGPoint(x: 512, y: 600)
        var rot = rotation(c, -6)
        let frame = CGRect(x: c.x - 205, y: c.y - 238, width: 410, height: 476)
        let photoR = CGRect(x: frame.minX + 28, y: frame.minY + 28, width: frame.width - 56, height: frame.width - 56)
        let framePath = CGPath(roundedRect: frame, cornerWidth: 12, cornerHeight: 12, transform: &rot)
        dropShadow(framePath, dy: 14, blur: 14, t.back.darker(0.6).cg(0.4))
        scoped { clip(framePath); paint([(0, RGB(255, 255, 255)), (1, RGB(236, 236, 243))], angle: 90) }
        scoped {
            ctx.concatenate(rot); ctx.clip(to: photoR)
            photo(photoR)
            // a faint inner edge, like a print
            ctx.setStrokeColor(RGB(0, 0, 0).cg(0.12)); ctx.setLineWidth(4); ctx.stroke(photoR.insetBy(dx: 2, dy: 2))
        }
        for (corner, deg) in [(CGPoint(x: frame.minX + 26, y: frame.minY + 12), -42.0), (CGPoint(x: frame.maxX - 26, y: frame.minY + 12), 42.0)] {
            let tc = corner.applying(rot)
            var tr = rotation(tc, CGFloat(deg) - 6)
            let tape = CGPath(rect: CGRect(x: tc.x - 82, y: tc.y - 25, width: 164, height: 50), transform: &tr)
            scoped { ctx.addPath(tape); ctx.setFillColor(RGB(255, 251, 236).cg(0.66)); ctx.fillPath() }
            scoped { ctx.addPath(tape); ctx.setStrokeColor(RGB(255, 255, 255).cg(0.5)); ctx.setLineWidth(2); ctx.strokePath() }
        }
    }

    /// The emblem as a die-cut sticker: its own outline grown into a white border, with a soft shadow.
    func drawSticker(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        ink = darkInk()
        defer { ink = nil }
        guard t.peek != .none, let layer = emblemLayer(center: CGPoint(x: 512, y: 596), box: CGSize(width: 400, height: 290), badgeCell: 10) else { return }
        let cut = rounded(grown(coverage(layer), 40), 13)
        scoped { clip(A.frontPath); clip(ciMask(shifted(cut, 0, 12), blur: 12)); paint(t.back.darker(0.6).cg(0.42)) }
        scoped { clip(ciMask(cut, blur: 1.2)); paint([(0, RGB.white), (1, RGB(234, 234, 242))], angle: 90) }
        drawLayer(layer)
    }

    /// The emblem repeated small across the front, like wrapping paper.
    func drawPattern(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        let colourful = t.peek == .emoji || t.peek == .image || t.peek == .badge
        scoped {
            clip(A.frontPath)
            ctx.setAlpha(colourful ? (t.peek == .image ? 0.9 : 0.7) : 0.42)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.concatenate(rotation(CGPoint(x: 512, y: 594), -14))
            let step: CGFloat = 178
            for (row, y) in stride(from: CGFloat(120), through: 1080, by: step * 0.86).enumerated() {
                for x in stride(from: CGFloat(-80) + (row % 2 == 0 ? 0 : step / 2), through: 1110, by: step) {
                    if t.peek == .none {
                        ctx.setFillColor(RGB.white.cg()); ctx.fillEllipse(in: CGRect(x: x - 24, y: y - 24, width: 48, height: 48))
                    } else {
                        drawPeek(center: CGPoint(x: x, y: y), box: CGSize(width: 112, height: 84), fillRect: nil, badgeCell: 3.6)
                    }
                }
            }
            ctx.endTransparencyLayer()
        }
    }

    /// The emblem pressed into the front: no colour of its own, only light and shadow.
    func drawEmbossed(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        ink = RGB.white
        let layer = t.peek == .none ? nil : emblemLayer(center: CGPoint(x: 512, y: 596), box: CGSize(width: 460, height: 300), badgeCell: 10.5)
        ink = nil
        guard let layer else { return }
        let m = coverage(layer)
        // a portrait has far more detail than a symbol, so it needs more than its edges to read
        let photo = t.peek == .image && picture()?.cutout == nil
        scoped { clip(A.frontPath); clip(ciMask(m, blur: 1)); paint(photo ? t.back.darker(0.45).cg(0.5) : RGB(0, 0, 0).cg(0.14)) }
        // light comes from the top left: the upper inner walls fall in shadow, the lower ones catch the light
        scoped { clip(A.frontPath); clip(ciMask(minus(m, shifted(m, 9, 9)), blur: 3)); paint(t.back.darker(0.5).cg(0.7)) }
        scoped { clip(A.frontPath); clip(ciMask(minus(m, shifted(m, -6, -6)), blur: 2.5)); paint(RGB.white.cg(0.55)) }
        scoped { clip(A.frontPath); clip(ciMask(minus(shifted(m, 3, 3), m), blur: 2)); paint(RGB.white.cg(0.22)) }
    }

    /// Sheets of paper fanned out of the top of the folder; the emblem on the front.
    func drawPapers(_ fs: [(CGFloat, RGB)]) {
        let sheets: [(CGFloat, CGFloat, CGFloat, RGB)] = [
            (390, 92, -9, RGB.white.mix(t.front[0], 0.28)),
            (640, 76, 8, RGB.white.mix(t.front[2], 0.28)),
            (515, 128, -2, RGB.white),
        ]
        for (x, top, deg, colour) in sheets {
            let r = CGRect(x: x - 225, y: top, width: 450, height: 640)
            let rot = rotation(CGPoint(x: x, y: top + 640), deg)
            var tr = rot
            let p = CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: &tr)
            let sm = mask(blur: 8) { m in m.translateBy(x: 0, y: 6); m.addPath(p); m.fillPath() }
            scoped { clipOutside(p); clip(sm); paint(t.back.darker(0.6).cg(0.25)) }
            scoped { clip(p); paint(colour.cg()) }
            scoped {
                clip(p); ctx.concatenate(rot)
                ctx.setStrokeColor(t.front[1].cg(0.3)); ctx.setLineWidth(5)
                for i in 0..<14 {
                    let y = top + 44 + CGFloat(i) * 34
                    ctx.move(to: CGPoint(x: r.minX + 34, y: y)); ctx.addLine(to: CGPoint(x: r.maxX - 34, y: y))
                }
                ctx.strokePath()
            }
        }
        // the front's shadow falls on the sheets
        let fsh = mask(blur: 12) { m in m.translateBy(x: 0, y: -10); m.addPath(A.frontPath); m.fillPath() }
        scoped { clipOutside(A.frontPath); clip(fsh); paint(t.back.darker(0.6).cg(0.3)) }
        plainFront(fs)
        scoped { clip(A.frontPath); drawPeek(center: CGPoint(x: 512, y: 600), box: CGSize(width: 450, height: 280), fillRect: nil, badgeCell: 10) }
    }

    /// The emblem on a postage stamp with a perforated edge, and a faint postmark.
    func drawStamp(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        let c = CGPoint(x: 492, y: 606)
        var rot = rotation(c, 4)
        let w: CGFloat = 400, h: CGFloat = 450, hr: CGFloat = 13
        let r = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
        let holes = CGMutablePath()
        let nx = Int((w / 38).rounded()), ny = Int((h / 38).rounded())
        for i in 0...nx {
            let x = r.minX + w * CGFloat(i) / CGFloat(nx)
            for y in [r.minY, r.maxY] { holes.addEllipse(in: CGRect(x: x - hr, y: y - hr, width: 2 * hr, height: 2 * hr)) }
        }
        for j in 1..<ny {
            let y = r.minY + h * CGFloat(j) / CGFloat(ny)
            for x in [r.minX, r.maxX] { holes.addEllipse(in: CGRect(x: x - hr, y: y - hr, width: 2 * hr, height: 2 * hr)) }
        }
        let stampP = CGPath(rect: r, transform: &rot)
        let holesP = holes.copy(using: &rot)!
        let big = everything
        func stampShape(_ m: CGContext) { m.addPath(stampP); m.clip(); m.addRect(big); m.addPath(holesP); m.clip(using: .evenOdd) }
        let sm = mask(blur: 10) { m in m.translateBy(x: 0, y: 10); stampShape(m); m.fill(big) }
        scoped { clip(A.frontPath); clip(sm); paint(t.back.darker(0.6).cg(0.38)) }
        scoped { stampShape(ctx); paint([(0, RGB(255, 253, 247)), (1, RGB(240, 236, 228))], angle: 90) }
        let inner = r.insetBy(dx: 34, dy: 34)
        scoped { ctx.concatenate(rot); ctx.clip(to: inner); photo(inner) }
        // the postmark: two rings over the stamp's corner and wavy lines across the folder
        let pm = CGPoint(x: r.maxX + 6, y: r.minY + 70)
        scoped {
            clip(A.frontPath)
            let ink = RGB(25, 25, 40).cg(0.32)
            ctx.setStrokeColor(ink); ctx.setLineCap(.round)
            ctx.setLineWidth(7); ctx.strokeEllipse(in: CGRect(x: pm.x - 90, y: pm.y - 90, width: 180, height: 180))
            ctx.setLineWidth(4); ctx.strokeEllipse(in: CGRect(x: pm.x - 70, y: pm.y - 70, width: 140, height: 140))
            ctx.setLineWidth(6)
            for k in 0..<4 {
                let y0 = pm.y - 45 + CGFloat(k) * 30
                var first = true
                for x in stride(from: pm.x + 100, through: pm.x + 250, by: 6) {
                    let pt = CGPoint(x: x, y: y0 + 9 * sin((x - pm.x) / 22))
                    if first { ctx.move(to: pt); first = false } else { ctx.addLine(to: pt) }
                }
            }
            ctx.strokePath()
        }
    }

    /// A ribbon hanging down over the front edge, like a bookmark; the emblem beside it.
    func drawRibbon(_ fs: [(CGFloat, RGB)]) {
        plainFront(fs)
        scoped { clip(A.frontPath); drawPeek(center: CGPoint(x: 445, y: 600), box: CGSize(width: 390, height: 270), fillRect: nil, badgeCell: 9.5) }
        let x0: CGFloat = 712, w: CGFloat = 104, edge = A.Y(A.frontTop), top = edge - 34, bottom: CGFloat = 790, notch: CGFloat = 48
        let ribbon = A.poly([CGPoint(x: x0, y: top), CGPoint(x: x0 + w, y: top), CGPoint(x: x0 + w, y: bottom),
                             CGPoint(x: x0 + w / 2, y: bottom - notch), CGPoint(x: x0, y: bottom)])
        // a ribbon that stands out from the folder: gold, coral or white, whichever is furthest from the front
        func dist(_ a: RGB, _ b: RGB) -> Double { (a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b) }
        let colour = [RGB(255, 196, 60), RGB(255, 92, 110), RGB(245, 245, 250)].max { dist($0, t.front[2]) < dist($1, t.front[2]) }!
        let sm = mask(blur: 10) { m in m.translateBy(x: 6, y: 10); m.addPath(ribbon); m.fillPath() }
        scoped { clipOutside(ribbon); clip(sm); paint(t.back.darker(0.6).cg(0.35)) }
        scoped { clip(ribbon); paint([(0, colour.mix(.white, 0.14)), (1, colour.darker(0.14))], angle: 0) }
        scoped {
            clip(ribbon)
            ctx.setStrokeColor(RGB.white.cg(0.4)); ctx.setLineWidth(4)
            for x in [x0 + 16, x0 + w - 16] { ctx.move(to: CGPoint(x: x, y: top)); ctx.addLine(to: CGPoint(x: x, y: bottom)) }
            ctx.strokePath()
            // above the edge the ribbon goes over into the folder, in shade
            ctx.setFillColor(RGB(0, 0, 0).cg(0.24)); ctx.fill(CGRect(x: x0, y: top, width: w, height: edge - top))
        }
    }

    /// The front cut diagonally into two colours, the emblem sitting on the line.
    func drawSplit(_ fs: [(CGFloat, RGB)]) {
        let a = CGPoint(x: -60, y: 880), b = CGPoint(x: 1084, y: 320)
        let lower = A.poly([a, b, CGPoint(x: 1084, y: 1100), CGPoint(x: -60, y: 1100)])
        let upper = A.poly([a, b, CGPoint(x: 1084, y: -100), CGPoint(x: -60, y: -100)])
        plainFront(fs, decorated: false)
        scoped { clip(A.frontPath); clip(lower); paint([(0, t.back.mix(t.front[0], 0.4)), (1, t.back.mix(t.front[2], 0.25))], angle: -35) }
        let sm = mask(blur: 10) { m in m.translateBy(x: 0, y: 12); m.addPath(upper); m.fillPath() }
        scoped { clip(A.frontPath); clip(lower); clip(sm); paint(RGB(0, 0, 0).cg(0.22)) }
        scoped { clip(A.frontPath); ctx.setStrokeColor(RGB.white.cg(0.7)); ctx.setLineWidth(7); ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath() }
        decorate()
        lip()
        let midY = a.y + (b.y - a.y) * (512 - a.x) / (b.x - a.x)
        scoped {
            clip(A.frontPath)
            // a shadow would smudge a printed logo
            if t.peek != .image || picture()?.cutout == nil { ctx.setShadow(offset: CGSize(width: 0, height: -px(10)), blur: px(16), color: RGB(0, 0, 0).cg(0.3)) }
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawPeek(center: CGPoint(x: 512, y: midY), box: CGSize(width: 440, height: 280), fillRect: nil, badgeCell: 10)
            ctx.endTransparencyLayer()
        }
    }

    // MARK: foicon's app icon

    /// Colours of Foicon's own icon: its own vivid palette, not Doddy's.
    enum IconPalette {
        static let front: [(CGFloat, RGB)] = [(0, RGB(255, 150, 30)), (0.5, RGB(255, 40, 125)), (1, RGB(125, 60, 255))]
        static let back = RGB(95, 30, 185)
        static let tileTop = RGB(255, 247, 238), tileBottom = RGB(255, 226, 238)
        static let cards: [(CGFloat, [RGB])] = [
            (-22, [RGB(255, 120, 150), RGB(255, 55, 95), RGB(220, 20, 70)]),
            (-11, [RGB(255, 220, 90), RGB(255, 170, 20), RGB(250, 115, 0)]),
            (0, [RGB(160, 245, 110), RGB(60, 215, 90), RGB(0, 170, 95)]),
            (11, [RGB(110, 230, 255), RGB(0, 190, 250), RGB(0, 120, 235)]),
            (22, [RGB(210, 150, 255), RGB(160, 80, 255), RGB(110, 40, 230)]),
        ]
    }

    func drawAppIcon(tile drawTile: Bool) -> CGImage? {
        let back = IconPalette.back
        let frontStops = IconPalette.front
        // rounder than the folder-icon shape: softer corners everywhere
        let frontPath = A.rr(14, A.frontTop, 232, 221, 24)
        let backPath = A.poly(A.backOutline(tabLeft: 14, tabRight: 12, concave: 9, backRight: 18).map { CGPoint(x: A.X($0.x), y: A.Y($0.y)) })
        let lipRect = CGRect(x: A.X(36), y: A.Y(A.frontTop), width: A.X(210) - A.X(36), height: A.Y(A.frontTop + 1.6) - A.Y(A.frontTop))

        // the tile: Apple's macOS icon grid, 824 of 1024 with rounded corners, drawn in canvas space
        if drawTile { scoped {
            let saved = ctx.ctm
            ctx.concatenate(saved.inverted())
            let s = CGFloat(n) / 1024
            ctx.scaleBy(x: s, y: s)
            let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
            ctx.addPath(tile); ctx.clip()
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                               colors: [IconPalette.tileTop.cg(), IconPalette.tileBottom.cg()] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
        } }

        // soft shadow under the folder, then the back panel
        let sh = mask(blur: 16) { m in
            m.translateBy(x: 0, y: 10)
            m.addPath(backPath); m.fillPath()
            m.addPath(frontPath); m.fillPath()
        }
        scoped { clip(sh); paint(back.darker(0.7).cg(0.28)) }
        paintBack(backPath, back, front: frontStops)

        // the swatch fan: paint-chip cards pinned at one point low in the folder
        let pivot = CGPoint(x: 512, y: 880)
        let cards = IconPalette.cards
        let w: CGFloat = 190, h: CGFloat = 1060, pad: CGFloat = 16, band: CGFloat = 108, gap: CGFloat = 10
        for (deg, shades) in cards {
            scoped {
                ctx.clip(to: CGRect(x: -2048, y: -2048, width: 6144, height: 2048 + 880))   // never below the folder
                ctx.translateBy(x: pivot.x, y: pivot.y)
                ctx.rotate(by: deg * .pi / 180)
                let card = CGRect(x: -w / 2, y: -h, width: w, height: h + 60)
                // a faint edge so overlapping white cards stay apart
                ctx.addPath(CGPath(roundedRect: card.insetBy(dx: -3, dy: -3), cornerWidth: 44, cornerHeight: 44, transform: nil))
                ctx.setFillColor(RGB(90, 20, 90).cg(0.16)); ctx.fillPath()
                ctx.addPath(CGPath(roundedRect: card, cornerWidth: 42, cornerHeight: 42, transform: nil))
                ctx.setFillColor(RGB.white.cg()); ctx.fillPath()
                for (i, c) in shades.enumerated() {
                    let r = CGRect(x: -w / 2 + pad, y: -h + pad + CGFloat(i) * (band + gap), width: w - 2 * pad, height: band)
                    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 26, cornerHeight: 26, transform: nil))
                    ctx.setFillColor(c.cg()); ctx.fillPath()
                }
            }
        }

        // the front panel on top
        let frontShadow = mask(blur: 12) { m in
            m.translateBy(x: 0, y: -6)
            m.addPath(frontPath); m.fillPath()
            m.setFillColor(gray: 0, alpha: 1)
            m.translateBy(x: 0, y: 6)
            m.addPath(frontPath); m.fillPath()
        }
        scoped { clip(frontShadow); paint(RGB(70, 15, 80).cg(0.30)) }
        scoped { clip(frontPath); paint(frontStops, angle: -35) }
        scoped { clip(frontPath); ctx.setFillColor(RGB.white.cg(80.0 / 255)); ctx.fill(lipRect) }
        spark(180, 820, RGB.white.cg(220.0 / 255), 16)
        spark(850, 330, RGB.white.cg(230.0 / 255), 16)
        spark(830, 810, RGB(255, 224, 90).cg(), 16)
        return ctx.makeImage()
    }

    // MARK: What peeks out

    func drawPeek(center: CGPoint, box: CGSize, fillRect: CGRect?, badgeCell: CGFloat) {
        switch t.peek {
        case .none: break
        case .badge: badge(center, cell: badgeCell)
        case .symbol: symbol(t.symbol, center: center, box: box)
        case .emoji: text(t.emoji, center: center, height: box.height)
        case .text: words(t.text, center: center, box: box)
        case .image:
            guard let pic = picture() else { return }
            if let cut = pic.cutout {
                let b = logoBox(box, shape: CGFloat(cut.width) / CGFloat(cut.height))
                let x = center.x - (t.style == .ribbon ? 48 : 0)      // clear of the ribbon
                let r = CGRect(x: x - b.width / 2, y: center.y - b.height / 2, width: b.width, height: b.height)
                drawImage(cut, in: aspect(CGSize(width: cut.width, height: cut.height), in: r, fill: false), recolour: logoInk(pic))
            } else {
                photoPeek(pic, center: center, fillRect: fillRect)
            }
        }
    }

    func aspect(_ s: CGSize, in r: CGRect, fill: Bool) -> CGRect {
        let k = fill ? max(r.width / s.width, r.height / s.height) : min(r.width / s.width, r.height / s.height)
        let w = s.width * k, h = s.height * k
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    func withAppKit(_ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    func symbol(_ name: String, center: CGPoint, box: CGSize, alpha: CGFloat = 1) {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
        let img = base.withSymbolConfiguration(.init(pointSize: box.height, weight: .semibold)) ?? base
        let r = aspect(img.size, in: CGRect(x: center.x - box.width / 2, y: center.y - box.height / 2, width: box.width, height: box.height), fill: false)
        scoped {
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            withAppKit { img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor((ink ?? t.tint).cg(Double(alpha)))
            ctx.fill(r.insetBy(dx: -8, dy: -8))
            ctx.endTransparencyLayer()
        }
    }

    func text(_ s: String, center: CGPoint, height: CGFloat) {
        let str = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !str.isEmpty else { return }
        let size = height * 0.82
        let font = NSFont.systemFont(ofSize: size, weight: .heavy)
        let tint = NSColor(cgColor: (ink ?? t.tint).cg()) ?? .white
        let a = NSAttributedString(string: str, attributes: [.font: font, .foregroundColor: tint])
        var b = a.size()
        // keep long text inside the folder
        let maxW: CGFloat = 640
        var drawn = a
        if b.width > maxW {
            let k = maxW / b.width
            drawn = NSAttributedString(string: str, attributes: [.font: NSFont.systemFont(ofSize: size * k, weight: .heavy), .foregroundColor: tint])
            b = drawn.size()
        }
        withAppKit { drawn.draw(at: CGPoint(x: center.x - b.width / 2, y: center.y - b.height / 2)) }
    }

    /// A short word or year in a heavy rounded type, as big as fits the box on one line.
    func words(_ s: String, center: CGPoint, box: CGSize) {
        let str = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !str.isEmpty else { return }
        let base = NSFont.systemFont(ofSize: 100, weight: .black)
        let desc = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let probe = NSAttributedString(string: str, attributes: [.font: NSFont(descriptor: desc, size: 100) ?? base])
        let sz = probe.size()
        let k = min(box.width / sz.width, box.height * 1.05 / sz.height)
        let font = NSFont(descriptor: desc, size: 100 * k) ?? base
        let tint = NSColor(cgColor: (ink ?? t.tint).cg()) ?? .white
        let d = NSAttributedString(string: str, attributes: [.font: font, .foregroundColor: tint])
        let b = d.size()
        withAppKit { d.draw(at: CGPoint(x: center.x - b.width / 2, y: center.y - b.height / 2)) }
    }

    /// The pixel download badge from Doddy's icon.
    func badge(_ c: CGPoint, cell: CGFloat) {
        let N = 26
        let ox = c.x - CGFloat(N) * cell / 2, oy = c.y - CGFloat(N) * cell / 2
        var layers: [(RGB, CGMutablePath)] = []
        func path(_ color: RGB) -> CGMutablePath {
            if let p = layers.first(where: { $0.0 == color })?.1 { return p }
            let p = CGMutablePath(); layers.append((color, p)); return p
        }
        func pix(_ x: Int, _ y: Int, _ color: RGB) {
            path(color).addRect(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell))
        }
        let ring = RGB.white, light = RGB(112, 240, 172), dark = RGB(28, 160, 96), mid = RGB(52, 214, 132)
        for y in 0..<N {
            for x in 0..<N {
                let r = hypot(Double(x) + 0.5 - 13, Double(y) + 0.5 - 13)
                if r > 12.6 { continue }
                if r > 11.6 { pix(x, y, ring) }
                else if r > 9.4 && x + y < 15 { pix(x, y, light) }
                else if r > 9.4 && x + y > 36 { pix(x, y, dark) }
                else { pix(x, y, mid) }
            }
        }
        var cells: [(Int, Int)] = []
        for y in 6..<14 { for x in 11..<15 { cells.append((x, y)) } }
        for (i, y) in (14..<20).enumerated() { for x in (7 + i)..<(19 - i) { cells.append((x, y)) } }
        let shadowRGB = RGB(20, 130, 80)
        for (x, y) in cells { pix(x + 1, y + 1, shadowRGB) }
        // arrow drawn last, on top of its shadow
        let arrow = CGMutablePath()
        for (x, y) in cells { arrow.addRect(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell)) }
        for (color, p) in layers { ctx.addPath(p); ctx.setFillColor(color.cg()); ctx.fillPath() }
        ctx.addPath(arrow); ctx.setFillColor(RGB.white.cg()); ctx.fillPath()
    }

    /// A small pixel plus sign.
    func spark(_ cx: CGFloat, _ cy: CGFloat, _ color: CGColor, _ s: CGFloat) {
        let p = CGMutablePath()
        for (dx, dy) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] as [(CGFloat, CGFloat)] {
            p.addRect(CGRect(x: cx + dx * s, y: cy + dy * s, width: s, height: s))
        }
        ctx.addPath(p); ctx.setFillColor(color); ctx.fillPath()
    }
}
