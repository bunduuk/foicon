import AppKit
import Vision
import CoreImage

/// Ways to turn an ordinary photo into an illustration for a folder.
enum ArtLook: String, Codable, CaseIterable, Identifiable {
    case night, sunset, mint, candy, painted
    var id: String { rawValue }
    var label: String {
        switch self {
        case .night: return "Starry night"
        case .sunset: return "Sunset"
        case .mint: return "Mint"
        case .candy: return "Candy"
        case .painted: return "Painted"
        }
    }
    /// The sky behind the subject, top to bottom. `painted` keeps the photo's own background.
    var sky: [RGB] {
        switch self {
        case .night: return [RGB(0, 26, 66), RGB(4, 52, 100), RGB(14, 84, 138)]
        case .sunset: return [RGB(88, 34, 110), RGB(232, 84, 98), RGB(255, 176, 92)]
        case .mint: return [RGB(10, 92, 104), RGB(36, 168, 154), RGB(150, 226, 190)]
        case .candy: return [RGB(98, 62, 214), RGB(214, 92, 212), RGB(255, 160, 190)]
        case .painted: return []
        }
    }
    /// The light round the edge of the subject, and the stars.
    var light: RGB {
        switch self {
        case .night: return RGB(255, 222, 128)
        case .sunset: return RGB(255, 232, 170)
        case .mint: return RGB(240, 255, 214)
        case .candy: return RGB(255, 232, 246)
        case .painted: return .white
        }
    }
    var palette: Palette? {
        guard self != .painted else { return nil }
        return Palette(id: "art-" + rawValue, name: label, front: [sky[0].mix(sky[1], 0.5), sky[1], sky[2]], back: sky[0])
    }
}

/// Draws a photo as an illustration: flat painted areas, inked edges, stronger colour, and a drawn sky behind
/// the subject with light round its edge. All on this Mac, with no AI service.
enum PhotoArt {
    private static let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// The subject of a photo on its own, trimmed, so a folder style can place it without a box round it.
    struct Cut {
        let image: CGImage
        /// Edges of the photo that cut the subject off: those sides must meet an edge of the folder too.
        let left: Bool, right: Bool, top: Bool, bottom: Bool
        /// Where the cut sits in the photo, 0...1 from the top left.
        let box: CGRect
    }

    static func make(_ photo: CGImage, _ look: ArtLook) -> CGImage? { draw(photo, look, alone: false)?.page }

    static func cut(_ photo: CGImage, _ look: ArtLook?) -> Cut? {
        if let look { return draw(photo, look, alone: true)?.cut }
        // the photo itself, only cut out
        let k = min(1, 1200 / CGFloat(max(photo.width, photo.height)))
        let w = max(1, Int(CGFloat(photo.width) * k)), h = max(1, Int(CGFloat(photo.height) * k))
        guard let c = context(w, h) else { return nil }
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        c.interpolationQuality = .high
        c.draw(photo, in: full)
        guard let small = c.makeImage(), let m = subject(small, w, h), let g = grey(m, w, h) else { return nil }
        c.clear(full); c.clip(to: full, mask: g); c.draw(small, in: full)
        return c.makeImage().flatMap { trim($0, m, w, h) }
    }

    private static func trim(_ img: CGImage, _ m: [Float], _ w: Int, _ h: Int) -> Cut? {
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where m[y * w + x] > 0.5 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 > x0, y1 > y0 else { return nil }
        let near = max(2, max(w, h) / 80), pad = max(w, h) / 90
        let (l, r, t, b) = (x0 < near, x1 >= w - near, y0 < near, y1 >= h - near)
        // keep the light round the outline, but no gap on a side that's cut off
        let full = CGRect(x: 0, y: 0, width: w, height: h)
        let box = CGRect(x: l ? x0 : x0 - pad, y: t ? y0 : y0 - pad, width: (r ? x1 : x1 + pad) - (l ? x0 : x0 - pad) + 1,
                         height: (b ? y1 : y1 + pad) - (t ? y0 : y0 - pad) + 1).intersection(full)
        guard let out = img.cropping(to: box) else { return nil }
        return Cut(image: out, left: l, right: r, top: t, bottom: b,
                   box: CGRect(x: box.minX / full.width, y: box.minY / full.height, width: box.width / full.width, height: box.height / full.height))
    }

    /// Only the dark parts of a cut-out: what a stamp of it would press in.
    static func stencil(_ cut: CGImage) -> CGImage? {
        let w = cut.width, h = cut.height
        guard let c = context(w, h) else { return nil }
        c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let p = c.data?.bindMemory(to: UInt8.self, capacity: w * h * 4) else { return nil }
        var lum = [Float](repeating: 0, count: w * h), sum: Float = 0, count: Float = 0
        for i in 0..<(w * h) {
            let a = Float(p[i * 4 + 3]) / 255
            guard a > 0.02 else { lum[i] = 1; continue }
            lum[i] = (0.3 * Float(p[i * 4]) + 0.59 * Float(p[i * 4 + 1]) + 0.11 * Float(p[i * 4 + 2])) / 255 / a
            if a > 0.5 { sum += lum[i]; count += 1 }
        }
        let mean = sum / max(1, count), soft = blur(lum, w, h, Float(max(w, h)) / 260)
        for i in 0..<(w * h) {
            let v = byte(smooth(mean * 1.05 - soft[i], -0.03, 0.05) * Float(p[i * 4 + 3]) / 255)
            for ch in 0..<4 { p[i * 4 + ch] = v }
        }
        return c.makeImage()
    }

    private static func draw(_ photo: CGImage, _ look: ArtLook, alone: Bool) -> (page: CGImage, cut: Cut?)? {
        let k = min(1, 1000 / CGFloat(max(photo.width, photo.height)))
        let w = max(1, Int(CGFloat(photo.width) * k)), h = max(1, Int(CGFloat(photo.height) * k))
        guard w > 32, h > 32, let c = context(w, h) else { return nil }
        c.interpolationQuality = .high
        c.draw(photo, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = c.makeImage(), let data = c.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let n = w * h, unit = Float(max(w, h)) / 1000

        var rgb = [[Float]](repeating: [Float](repeating: 0, count: n), count: 3)
        for i in 0..<n { for ch in 0..<3 { rgb[ch][i] = Float(bytes[i * 4 + ch]) / 255 } }

        // ink lines come from the photo, before it's flattened
        var lum = [Float](repeating: 0, count: n)
        for i in 0..<n { lum[i] = 0.3 * rgb[0][i] + 0.59 * rgb[1][i] + 0.11 * rgb[2][i] }
        let fine = blur(lum, w, h, 1.1 * unit), wide = blur(lum, w, h, 2.6 * unit)

        rgb = paint(rgb, w, h, radius: max(2, Int((5 * unit).rounded())))
        rgb = paint(rgb, w, h, radius: max(2, Int((3 * unit).rounded())))

        for ch in 0..<3 { let soft = blur(rgb[ch], w, h, 1.1 * unit); for i in 0..<n { rgb[ch][i] = rgb[ch][i] * 0.35 + soft[i] * 0.65 } }

        let mask = look == .painted && !alone ? nil : subject(small, w, h)
        let sky = look.sky, light = look.light
        let inner = mask.map { blur($0, w, h, 7 * unit) }
        var out = [UInt8](repeating: 0, count: n * 4)
        for i in 0..<n {
            var r = rgb[0][i], g = rgb[1][i], b = rgb[2][i]
            // a few soft steps of light, like flat shading
            let l = max(0.001, 0.3 * r + 0.59 * g + 0.11 * b)
            let steps: Float = 7, v = l * steps, f = v - v.rounded(.down)
            let stepped = (v.rounded(.down) + smooth(f, 0.32, 0.68)) / steps
            var target = l + (stepped - l) * 0.75
            target = target + (smooth(target, 0, 1) - target) * 0.45          // more contrast
            let gain = target / l
            r *= gain; g *= gain; b *= gain
            // stronger colour
            let s: Float = 1.38
            r = target + (r - target) * s; g = target + (g - target) * s; b = target + (b - target) * s
            if mask != nil, !sky.isEmpty {
                // shadows pick up the sky, highlights the light
                let dark = (1 - target) * (1 - target) * 0.34, bright = target * target * 0.16
                r += (Float(sky[1].r) * 0.75 - r) * dark; g += (Float(sky[1].g) * 0.75 - g) * dark; b += (Float(sky[1].b) * 0.75 - b) * dark
                r += (Float(light.r) - r) * bright; g += (Float(light.g) - g) * bright; b += (Float(light.b) - b) * bright
            }
            let line = 1 - smooth(wide[i] - fine[i], 0.018, 0.075) * 0.8
            r *= line; g *= line; b *= line
            if let inner, let mask, look != .painted {
                // light catching the edge, from the inside
                let rim = smooth(1 - inner[i], 0.3, 0.62) * mask[i] * 0.85
                r += (Float(light.r) - r) * rim; g += (Float(light.g) - g) * rim; b += (Float(light.b) - b) * rim
            }
            let a = mask?[i] ?? 1
            out[i * 4] = byte(r * a); out[i * 4 + 1] = byte(g * a); out[i * 4 + 2] = byte(b * a); out[i * 4 + 3] = byte(a)
        }
        let drawn: CGImage? = out.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        guard let drawn else { return nil }
        guard let mask else { return alone ? nil : (drawn, nil) }
        let edge = blur(mask, w, h, 5 * unit).map { smooth($0, 0.03, 0.22) }
        if alone {
            guard let c = context(w, h) else { return nil }
            let full = CGRect(x: 0, y: 0, width: w, height: h)
            if look != .painted, let g = grey(edge, w, h) {
                c.saveGState(); c.clip(to: full, mask: g); c.setFillColor(light.cg(0.95)); c.fill(full); c.restoreGState()
            }
            c.draw(drawn, in: full)
            return c.makeImage().map { ($0, trim($0, mask, w, h)) }
        }

        // the sky, the light round the subject, the stars, then the subject
        guard let page = context(w, h) else { return nil }
        let full = CGRect(x: 0, y: 0, width: w, height: h), W = CGFloat(w), H = CGFloat(h), u = CGFloat(unit)
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: sky.map { $0.cg() } as CFArray, locations: [0, 0.55, 1])!
        page.drawLinearGradient(grad, start: CGPoint(x: 0, y: H), end: .zero, options: [])
        func lit(_ m: [Float], _ alpha: Double) {
            guard let g = grey(m, w, h) else { return }
            page.saveGState(); page.clip(to: full, mask: g); page.setFillColor(light.cg(alpha)); page.fill(full); page.restoreGState()
        }
        lit(blur(mask, w, h, 46 * unit), 0.5)
        var rng = Rng(11)
        var placed: [CGPoint] = []
        for i in 0..<34 {
            // of a few random places, the one furthest from the stars already there
            let tries = (0..<8).map { _ in CGPoint(x: rng.unit() * W, y: H * (0.15 + 0.83 * rng.unit())) }
            func room(_ p: CGPoint) -> CGFloat { placed.map { hypot($0.x - p.x, $0.y - p.y) }.min() ?? 1 }
            let spot = tries.max { room($0) < room($1) }!
            placed.append(spot)
            let x = spot.x, y = spot.y
            if i % 4 == 0 { star(page, x, y, (12 + 12 * rng.unit()) * u, light) }
            else { let r = (1.6 + 2.6 * rng.unit()) * u; page.setFillColor(light.cg(0.9)); page.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        }
        lit(edge, 0.95)       // a crisp light outline
        page.draw(drawn, in: full)
        return page.makeImage().map { ($0, nil) }
    }

    /// A four-pointed star.
    static func star(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ colour: RGB, alpha: Double = 1) {
        let p = CGMutablePath(), tips = [CGPoint(x: x, y: y + r), CGPoint(x: x + r, y: y), CGPoint(x: x, y: y - r), CGPoint(x: x - r, y: y)]
        p.move(to: tips[0])
        for i in 1...4 {
            let a = tips[i - 1], b = tips[i % 4]
            p.addQuadCurve(to: b, control: CGPoint(x: x + (a.x + b.x - 2 * x) * 0.1, y: y + (a.y + b.y - 2 * y) * 0.1))
        }
        c.addPath(p); c.setFillColor(colour.cg(alpha)); c.fillPath()
    }

    // MARK: Pieces

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    private static func byte(_ v: Float) -> UInt8 { UInt8(max(0, min(255, v * 255))) }
    private static func smooth(_ v: Float, _ a: Float, _ b: Float) -> Float { let t = max(0, min(1, (v - a) / (b - a))); return t * t * (3 - 2 * t) }

    private static func grey(_ m: [Float], _ w: Int, _ h: Int) -> CGImage? {
        var b = m.map(byte)
        return b.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        }
    }

    /// The subject (people, animals, things) as 0...1 per pixel, found by macOS. Nil when there isn't a clear one.
    private static func subject(_ cg: CGImage, _ w: Int, _ h: Int) -> [Float]? {
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        var buffer: CVPixelBuffer?
        if #available(macOS 14, *) {
            let r = VNGenerateForegroundInstanceMaskRequest()
            try? handler.perform([r])
            if let o = r.results?.first { buffer = try? o.generateScaledMaskForImage(forInstances: o.allInstances, from: handler) }
        }
        if buffer == nil {
            let r = VNGeneratePersonSegmentationRequest(); r.qualityLevel = .accurate; r.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try? handler.perform([r])
            buffer = r.results?.first?.pixelBuffer
        }
        guard let buffer else { return nil }
        // whatever its size and format, draw it into a grey bitmap of our size
        let img = CIImage(cvPixelBuffer: buffer)
        let scaled = img.transformed(by: CGAffineTransform(scaleX: CGFloat(w) / img.extent.width, y: CGFloat(h) / img.extent.height))
        var f = [Float](repeating: 0, count: w * h * 4)
        f.withUnsafeMutableBytes { ci.render(scaled, toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBAf, colorSpace: nil) }
        let m = (0..<(w * h)).map { max(0, min(1, f[$0 * 4])) }
        let share = m.reduce(0, +) / Float(w * h)
        guard share > 0.04, share < 0.93 else { return nil }
        // a slightly softer edge, pulled in a touch so none of the old background shows
        return blur(m, w, h, 1.2).map { smooth($0, 0.35, 0.8) }
    }

    /// Three box blurs, close to a Gaussian.
    private static func blur(_ src: [Float], _ w: Int, _ h: Int, _ sigma: Float) -> [Float] {
        let r = max(1, Int((sigma * 0.95).rounded()))
        var a = src, b = [Float](repeating: 0, count: src.count)
        let k = 1 / Float(2 * r + 1)
        for _ in 0..<3 {
            a.withUnsafeBufferPointer { a in b.withUnsafeMutableBufferPointer { b in
                for y in 0..<h {
                    let o = y * w; var s: Float = 0
                    for x in -r...r { s += a[o + min(w - 1, max(0, x))] }
                    for x in 0..<w { b[o + x] = s * k; s += a[o + min(w - 1, x + r + 1)] - a[o + max(0, x - r)] }
                }
            } }
            b.withUnsafeBufferPointer { b in a.withUnsafeMutableBufferPointer { a in
                for x in 0..<w {
                    var s: Float = 0
                    for y in -r...r { s += b[min(h - 1, max(0, y)) * w + x] }
                    for y in 0..<h { a[y * w + x] = s * k; s += b[min(h - 1, y + r + 1) * w + x] - b[max(0, y - r) * w + x] }
                }
            } }
        }
        return a
    }

    /// A Kuwahara filter: each pixel takes the average of the calmest of the four squares round it.
    /// Textures melt into flat brush-like areas while edges stay sharp.
    private static func paint(_ c: [[Float]], _ w: Int, _ h: Int, radius r: Int) -> [[Float]] {
        let W = w + 1
        func table(_ f: (Int) -> Double) -> [Double] {
            var t = [Double](repeating: 0, count: W * (h + 1))
            for y in 0..<h { var row = 0.0; for x in 0..<w { row += f(y * w + x); t[(y + 1) * W + x + 1] = t[y * W + x + 1] + row } }
            return t
        }
        let sums = c.map { ch in table { Double(ch[$0]) } }
        let squares = table { let a = Double(c[0][$0]), b = Double(c[1][$0]), d = Double(c[2][$0]); return a * a + b * b + d * d }
        var out = c
        for y in 0..<h {
            for x in 0..<w {
                var best = Double.infinity
                for (x0, y0) in [(x - r, y - r), (x, y - r), (x - r, y), (x, y)] {
                    let ax = max(0, x0), ay = max(0, y0), bx = min(w, x0 + r + 1), by = min(h, y0 + r + 1)
                    let area = Double((bx - ax) * (by - ay))
                    let i = (by * W + bx, ay * W + bx, by * W + ax, ay * W + ax)
                    func box(_ t: [Double]) -> Double { (t[i.0] - t[i.1] - t[i.2] + t[i.3]) / area }
                    let m0 = box(sums[0]), m1 = box(sums[1]), m2 = box(sums[2])
                    let spread = box(squares) - m0 * m0 - m1 * m1 - m2 * m2
                    if spread < best { best = spread; let p = y * w + x; out[0][p] = Float(m0); out[1][p] = Float(m1); out[2][p] = Float(m2) }
                }
            }
        }
        return out
    }
}
