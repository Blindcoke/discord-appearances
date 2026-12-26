import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import Vision

let W = 1920, H = 1080
let full = CGRect(x: 0, y: 0, width: W, height: H)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)
}
func fitFill(_ i: CIImage) -> CIImage {
    let s = max(CGFloat(W) / i.extent.width, CGFloat(H) / i.extent.height)
    let j = i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY))
        .transformed(by: CGAffineTransform(scaleX: s, y: s))
    return j.transformed(by: CGAffineTransform(translationX: (CGFloat(W) - j.extent.width) / 2, y: (CGFloat(H) - j.extent.height) / 2)).cropped(to: full)
}

struct Crow {
    var start: CGPoint, target: CGPoint, exit: CGPoint
    var from: CGPoint? = nil
    var delay: Double, size: Double, flap: Double, phase: Double, swirl: Double, leave: Double
}

/// Timeline (seconds): crows gather 0-2.3, body forms 1.7-3.0, swarm bursts 2.5-4.6.
final class Effect {
    static let duration = 5.0
    let ci = CIContext(options: [.workingColorSpace: rgb, .cacheIntermediates: false])
    private var crows: [Crow] = []
    private var feathers: [(x: Double, y: Double, vx: Double, vy: Double, spin: Double, s: Double)] = []
    private(set) var retargetedAt: Double?
    private lazy var noise = makeNoise()
    private lazy var moonSky = makeSky()
    private let layer = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 1280 * 4, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    private let seg: VNGeneratePersonSegmentationRequest = {
        let r = VNGeneratePersonSegmentationRequest()
        r.qualityLevel = .balanced; r.outputPixelFormat = kCVPixelFormatType_OneComponent8; return r
    }()
    private let seq = VNSequenceRequestHandler()

    func reset() {
        retargetedAt = nil
        crows = (0..<150).map { i in
            let a = Double.random(in: 0..<(2 * .pi)), left = Bool.random()
            let start = CGPoint(x: left ? -250 : Double(W) + 250, y: .random(in: 100...1200))
            let r = Double.random(in: 0...1).squareRoot()
            let target = CGPoint(x: 960 + cos(a) * 260 * r, y: 430 + sin(a) * 430 * r)
            let b = atan2(target.y - 430, target.x - 960) + .random(in: -0.5...0.5)
            let exit = CGPoint(x: 960 + cos(b) * 1900, y: 540 + sin(b) * 1500 + 250)
            return Crow(start: start, target: target, exit: exit, delay: .random(in: 0...0.9),
                        size: i % 12 == 0 ? .random(in: 150...230) : .random(in: 55...115), flap: .random(in: 13...20), phase: .random(in: 0...6),
                        swirl: .random(in: 120...420) * (left ? 1 : -1), leave: 2.45 + .random(in: 0...0.75))
        }
        feathers = (0..<45).map { _ in (960 + .random(in: -350...350), .random(in: 300...900), .random(in: -220...220),
                                       .random(in: -40...160), .random(in: -4...4), .random(in: 12...30)) }
    }

    /// Give GPU caches back once the entrance is over.
    func release() { ci.clearCaches() }

    func mask(_ frame: CIImage) -> CIImage? {
        try? seq.perform([seg], on: frame)
        guard let pb = seg.results?.first?.pixelBuffer else { return nil }
        let m = CIImage(cvPixelBuffer: pb, options: [.colorSpace: NSNull()])
        return m.transformed(by: CGAffineTransform(scaleX: CGFloat(W) / m.extent.width, y: CGFloat(H) / m.extent.height))
    }

    /// Move gather points onto the actual silhouette.
    private func retarget(_ m: CIImage, _ t: Double) {
        let w = 96, h = 54
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let small = m.transformed(by: CGAffineTransform(scaleX: CGFloat(w) / CGFloat(W), y: CGFloat(h) / CGFloat(H)))
        ci.render(small, toBitmap: &px, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: nil)
        var pts: [CGPoint] = []
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4] > 128 {
            pts.append(CGPoint(x: (Double(x) + 0.5) * 20, y: Double(H) - (Double(y) + 0.5) * 20)) } }
        guard pts.count > 60 else { return }
        for i in crows.indices { crows[i].from = crows[i].target; crows[i].target = pts.randomElement()! }
        retargetedAt = t
    }

    func render(t: Double, live: CIImage?, mask given: CIImage? = nil, plate: CIImage?) -> CIImage {
        if t >= Effect.duration, let live { return live }
        let bg0 = plate ?? moonSky
        var out = bg0
        if let live, t < 4 {
            let m = given ?? mask(live)
            if let m, retargetedAt == nil, t < 1.7 { retarget(m, t) }
            let bgMix = plate == nil ? smooth(2.7, 3.9, t) : smooth(2.6, 3.6, t)
            out = blend(live, over: bg0, alpha: bgMix)
            if let m {
                // noise-threshold reveal, black silhouette first, then colour
                let k = 5.0, p = smooth(1.7, 2.8, t) * (1 + 1 / k)
                let th = noise.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: -k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: -k, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: -k, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: p * k, y: p * k, z: p * k, w: 0)
                ]).applyingFilter("CIColorClamp")
                let reveal = m.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: th])
                let light = smooth(2.3, 3.2, t)
                let body = live.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: light, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: light, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: light, w: 0), "inputBiasVector": CIVector(x: 0.02, y: 0.015, z: 0.02, w: 0)])
                out = body.applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: out, kCIInputMaskImageKey: reveal])
            }
        } else if let live { out = live }
        drawCrows(t)
        if let cg = layer.makeImage() { out = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 1.5, y: 1.5)).composited(over: out) }
        return out.cropped(to: full)
    }

    private func blend(_ a: CIImage, over b: CIImage, alpha: Double) -> CIImage {
        if alpha <= 0 { return b }; if alpha >= 1 { return a }
        return b.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: a, kCIInputTimeKey: alpha])
    }

    private func position(_ crow: Crow, _ t: Double) -> CGPoint {
        var c = crow
        if let f = c.from, let r = retargetedAt { // glide to the new target instead of jumping
            let k = smooth(r, r + 0.6, t)
            c.target = CGPoint(x: f.x + (c.target.x - f.x) * k, y: f.y + (c.target.y - f.y) * k)
        }
        if t < c.leave {
            let u = smooth(c.delay, c.delay + 1.5, t), s = sin(u * .pi) * c.swirl
            let hover = u * 14
            return CGPoint(x: c.start.x + (c.target.x - c.start.x) * u + sin(t * 5 + c.phase) * hover,
                           y: c.start.y + (c.target.y - c.start.y) * u + s + cos(t * 6 + c.phase) * hover)
        }
        let v = (t - c.leave) / 1.35, e = v * v * 0.6 + v * 0.5
        return CGPoint(x: c.target.x + (c.exit.x - c.target.x) * e, y: c.target.y + (c.exit.y - c.target.y) * e + sin(v * 3) * 60)
    }

    private func drawCrows(_ t: Double) {
        layer.saveGState(); defer { layer.restoreGState() }
        layer.scaleBy(x: 1280 / 1920, y: 720 / 1080)
        layer.clear(full)
        for c in crows where t >= c.delay {
            let p = position(c, t), q = position(c, t + 0.03)
            let grow = t > c.leave ? 1 + (t - c.leave) * 1.3 : 1
            if p.x < -500 || p.x > 2420 || p.y < -500 || p.y > 1600 { continue }
            let dx = q.x - p.x, dy = q.y - p.y
            layer.saveGState()
            layer.translateBy(x: p.x, y: p.y)
            layer.scaleBy(x: dx < 0 ? -1 : 1, y: 1)
            layer.rotate(by: max(-0.8, min(0.8, atan2(dy, max(abs(dx), 6)))))
            layer.scaleBy(x: c.size * grow / 100, y: c.size * grow / 100)
            crow(sin(t * c.flap + c.phase))
            layer.restoreGState()
        }
        let ft = t - 2.5
        if ft > 0 {
            let a = 1 - smooth(1.6, 2.4, ft)
            for f in feathers {
                layer.saveGState(); layer.setAlpha(a)
                layer.translateBy(x: f.x + f.vx * ft + sin(ft * 3 + f.spin) * 30, y: f.y + f.vy * ft - 130 * ft * ft)
                layer.rotate(by: f.spin * ft)
                let p = CGMutablePath(); p.move(to: CGPoint(x: -f.s, y: 0))
                p.addQuadCurve(to: CGPoint(x: f.s, y: 0), control: CGPoint(x: 0, y: f.s * 0.55))
                p.addQuadCurve(to: CGPoint(x: -f.s, y: 0), control: CGPoint(x: 0, y: -f.s * 0.35))
                layer.setFillColor(CGColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1)); layer.addPath(p); layer.fillPath()
                layer.restoreGState()
            }
        }
    }

    /// Side-view crow facing +x, roughly 100 units long. f is wing position, -1...1.
    private func crow(_ f: Double) {
        func wing(_ lift: Double, _ shade: Double) {
            let p = CGMutablePath(), l = lift
            p.move(to: CGPoint(x: 20, y: 5))
            p.addQuadCurve(to: CGPoint(x: 8, y: 78 * l), control: CGPoint(x: 34, y: 48 * l))
            for (x, y) in [(-6.0, 82.0), (-19, 76), (-30, 65), (-37, 51), (-38, 36)] {
                p.addLine(to: CGPoint(x: x, y: y * l)); p.addLine(to: CGPoint(x: x + 5, y: (y - 14) * l))
            }
            p.addQuadCurve(to: CGPoint(x: -18, y: 2), control: CGPoint(x: -28, y: 14 * l))
            p.closeSubpath()
            layer.setFillColor(CGColor(red: shade, green: shade, blue: shade * 1.35, alpha: 1)); layer.addPath(p); layer.fillPath()
        }
        let lift = f * 0.85 + 0.15
        wing(lift * 0.8 + 0.12, 0.085)
        let b = CGMutablePath()
        b.move(to: CGPoint(x: 62, y: 6))
        b.addQuadCurve(to: CGPoint(x: 38, y: 15), control: CGPoint(x: 50, y: 17))
        b.addQuadCurve(to: CGPoint(x: -28, y: 5), control: CGPoint(x: 5, y: 15))
        b.addLine(to: CGPoint(x: -62, y: 7)); b.addLine(to: CGPoint(x: -58, y: 0)); b.addLine(to: CGPoint(x: -64, y: -5))
        b.addLine(to: CGPoint(x: -28, y: -5))
        b.addQuadCurve(to: CGPoint(x: 38, y: 0), control: CGPoint(x: 10, y: -18))
        b.addQuadCurve(to: CGPoint(x: 62, y: 6), control: CGPoint(x: 48, y: 1))
        layer.setFillColor(CGColor(red: 0.03, green: 0.03, blue: 0.045, alpha: 1)); layer.addPath(b); layer.fillPath()
        wing(lift, 0.045)
        layer.setFillColor(CGColor(red: 0.85, green: 0.05, blue: 0.05, alpha: 1)); layer.fillEllipse(in: CGRect(x: 43, y: 7, width: 4, height: 4))
    }

    private func context() -> CGContext {
        CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    private func makeNoise() -> CIImage {
        let c = context()
        c.setFillColor(gray: 0.5, alpha: 1); c.fill(full)
        for _ in 0..<1400 { // feather-like flecks, biased so the body builds upward
            let x = Double.random(in: 0...1920), y = Double.random(in: 0...1080)
            let v = min(1, max(0, y / 1080 * 0.6 + .random(in: 0...0.4)))
            c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: .random(in: 0...6))
            c.setFillColor(gray: v, alpha: 1); c.fillEllipse(in: CGRect(x: -70, y: -22, width: 140, height: 44)); c.restoreGState()
        }
        return CIImage(cgImage: c.makeImage()!, options: [.colorSpace: NSNull()])
    }
    private func makeSky() -> CIImage {
        let c = context()
        func grad(_ cs: [(Double, Double, Double)]) -> CGGradient {
            CGGradient(colorsSpace: rgb, colors: cs.map { CGColor(red: $0.0, green: $0.1, blue: $0.2, alpha: 1) } as CFArray, locations: nil)!
        }
        let m = CGPoint(x: 960, y: 650)
        c.drawRadialGradient(grad([(0.62, 0.04, 0.05), (0.28, 0.01, 0.03), (0.05, 0, 0.01)]), startCenter: m, startRadius: 300, endCenter: m, endRadius: 1250, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.addEllipse(in: CGRect(x: m.x - 330, y: m.y - 330, width: 660, height: 660)); c.clip()
        c.drawRadialGradient(grad([(0.95, 0.2, 0.14), (0.75, 0.07, 0.07)]), startCenter: m, startRadius: 0, endCenter: m, endRadius: 330, options: [])
        return CIImage(cgImage: c.makeImage()!)
    }
}
