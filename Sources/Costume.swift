import AppKit
import CoreImage
import Vision
import simd

/// Head pose and eye shapes in "frame heights" (y up), smoothed over time.
struct Face {
    var centre = SIMD2<Float>(0.889, 0.6), scale: Float = 0.12, roll: Float = 0, yaw: Float = 0, pitch: Float = 0, bodyRoll: Float = 0
    var eyeL = SIMD4<Float>.zero, eyeR = SIMD4<Float>.zero, shapeL = SIMD4<Float>.zero, shapeR = SIMD4<Float>.zero
    var cheek = SIMD2<Float>(0.889, 0.5), confidence: Float = 0, sway: Float = 0, swaySpeed: Float = 0
}

final class FaceTracker {
    private(set) var face = Face()
    private let seq = VNSequenceRequestHandler()
    private let req = VNDetectFaceLandmarksRequest()
    private var openEye: Float = 0  // how open the eyes normally are, to spot blinks for any eye shape
    private var seen = false, misses = 0
    func reset() {
        face = Face()
        seen = false
        misses = 0
        openEye = 0
    }

    func update(_ frame: CIImage) {
        try? seq.perform([req], on: frame)
        guard let o = req.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }), o.boundingBox.width > 0.04, var f = measure(o)
        else {
            misses += 1  // ride out short dropouts, then fade the costume away
            if misses > 8 { face.confidence = max(0, face.confidence - 0.08) }
            if misses > 25 { seen = false }
            return
        }
        misses = 0
        let open = (f.shapeL.x + f.shapeL.y + f.shapeR.x + f.shapeR.y) / 2
        openEye = openEye == 0 ? open : max(open, openEye * 0.998)
        let lid = min(1, max(0, (open / max(0.05, openEye) - 0.45) / 0.2))
        f.shapeL.x *= lid
        f.shapeL.y *= lid
        f.shapeR.x *= lid
        f.shapeR.y *= lid
        guard seen else {
            let c = face.confidence
            face = f
            face.confidence = min(1, c + 0.12)
            seen = true
            return
        }
        // follow fast moves closely, hold still when the change is just tracker noise
        let move = simd_length(f.centre - face.centre) / face.scale + abs(f.roll - face.roll) * 1.5 + abs(f.scale / face.scale - 1) * 2
        let shove = (f.centre.x - face.centre.x) / face.scale + (f.yaw - face.yaw) * 0.5 - (f.roll - face.roll) * 0.6
        face.swaySpeed = (face.swaySpeed - max(-0.4, min(0.4, shove)) * 0.35 - face.sway * 0.14) * 0.84
        face.sway = max(-0.45, min(0.45, face.sway + face.swaySpeed))
        let k = min(1, 0.30 + move * 5)
        let slow = min(Float(0.6), 0.16 + move * 1.5)
        face.centre += (f.centre - face.centre) * k
        face.roll += (f.roll - face.roll) * k
        face.scale += (f.scale - face.scale) * slow
        face.yaw += (f.yaw - face.yaw) * slow
        face.pitch += (f.pitch - face.pitch) * slow * 0.7
        face.bodyRoll += (f.roll * 0.2 - face.bodyRoll) * 0.1
        face.cheek = f.cheek
        func eye(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, a.z + (b.z - a.z) * slow, a.w + (b.w - a.w) * k)
        }
        face.eyeL = eye(face.eyeL, f.eyeL)
        face.eyeR = eye(face.eyeR, f.eyeR)
        face.shapeL += (f.shapeL - face.shapeL) * 0.6
        face.shapeR += (f.shapeR - face.shapeR) * 0.6
        face.confidence = min(1, face.confidence + 0.12)
    }

    private func measure(_ o: VNFaceObservation) -> Face? {
        guard let l = o.landmarks, let e1 = l.leftEye, let e2 = l.rightEye, let nose = l.noseCrest, let lips = l.outerLips else {
            return nil
        }
        let size = CGSize(width: W, height: H)
        func pts(_ r: VNFaceLandmarkRegion2D) -> [SIMD2<Float>] {
            r.pointsInImage(imageSize: size).map { SIMD2(Float($0.x), Float($0.y)) / Float(H) }
        }
        func mean(_ p: [SIMD2<Float>]) -> SIMD2<Float> { p.reduce(.zero, +) / Float(p.count) }
        var a = pts(e1)
        var b = pts(e2)
        if mean(a).x > mean(b).x { swap(&a, &b) }
        let pupils = [l.leftPupil, l.rightPupil].compactMap { $0.map { mean(pts($0)) } }.sorted { $0.x < $1.x }
        let axis = simd_normalize(mean(b) - mean(a))
        let up = SIMD2(-axis.y, axis.x)
        let iod = simd_length(mean(b) - mean(a))
        guard iod > 0.015 else { return nil }
        var f = Face()
        f.centre = (mean(a) + mean(b)) / 2
        f.roll = atan2(axis.y, axis.x)
        let tip = pts(nose).min { simd_dot($0, up) < simd_dot($1, up) }! - f.centre
        // the whole nose region averages out lopsided landmarks; a single tip point does not
        let middle = l.nose.map { mean(pts($0)) } ?? tip + f.centre
        f.yaw = asin(max(-0.75, min(0.75, simd_dot(middle - f.centre, axis) / iod / 0.32)))
        f.scale = iod / max(0.6, cos(f.yaw))
        f.pitch = max(-0.35, min(0.35, -(simd_dot(tip, up) / f.scale + 0.66) * 0.7))
        func eye(_ p: [SIMD2<Float>], _ pupil: SIMD2<Float>?) -> (SIMD4<Float>, SIMD4<Float>) {
            let l = p.min { simd_dot($0, axis) < simd_dot($1, axis) }!
            let r = p.max { simd_dot($0, axis) < simd_dot($1, axis) }!
            let c = (l + r) / 2
            let hw = simd_length(r - l) / 2
            let x = simd_normalize(r - l)
            let y = SIMD2(-x.y, x.x)
            let hi = p.map { simd_dot($0 - c, y) }.max()! / hw
            let lo = -(p.map { simd_dot($0 - c, y) }.min()!) / hw
            let q = (pupil ?? mean(p)) - c
            return (
                SIMD4(c.x, c.y, hw * 1.04, atan2(x.y, x.x)),
                SIMD4(
                    max(0, hi) * 1.08, max(0, lo) * 1.08, max(-0.5, min(0.5, simd_dot(q, x) / hw)), max(-0.3, min(0.3, simd_dot(q, y) / hw))
                )
            )
        }
        (f.eyeL, f.shapeL) = eye(a, pupils.count == 2 ? pupils[0] : nil)
        (f.eyeR, f.shapeR) = eye(b, pupils.count == 2 ? pupils[1] : nil)
        let mouth = mean(pts(lips))
        f.cheek = (f.yaw > 0 ? mean(a) : mean(b)) * 0.5 + mouth * 0.5
        return f
    }
}

/// Wig and headband geometry, in eye-distance units with the point between the eyes at the origin.
enum HeadMesh {
    static let c = SIMD3<Float>(0, 0.15, -1.25), r = SIMD3<Float>(1.22, 1.85, 1.55)
    private static func on(_ a: Float, _ y: Float, _ k: Float) -> Vtx {
        let h: Float = (y - c.y) / r.y
        let w: Float = sqrt(max(0.02, 1 - h * h)) * k
        let n = SIMD3<Float>(sin(a), (y - c.y) * 0.25, cos(a))
        let x: Float = c.x + r.x * w * sin(a)
        let z: Float = c.z + r.z * w * cos(a)
        return Vtx(pos: SIMD4(x, y, z, 0), nrm: SIMD4(simd_normalize(n), 0), uv: .zero)
    }
    private static func quad(_ f: (Int, Int) -> Vtx, _ n: Int, _ m: Int) -> [Vtx] {
        var o: [Vtx] = []
        for i in 0..<n {
            for j in 0..<m {
                let a = f(i, j)
                let b = f(i + 1, j)
                let d = f(i, j + 1)
                let e = f(i + 1, j + 1)
                o += [a, b, d, d, b, e]
            }
        }
        return o
    }
    /// Invisible head that hides whatever is behind it.
    static func occluder(_ k: Float = 1, kind: Float = 0) -> [Vtx] {
        quad(
            { i, j in
                let t: Float = Float(i) / 24 * 2 * .pi
                let p: Float = (Float(j) / 16 - 0.5) * .pi
                let d = SIMD3<Float>(cos(p) * sin(t), sin(p), cos(p) * cos(t))
                let q: SIMD3<Float> = c + r * d * k
                return Vtx(pos: SIMD4(q, kind), nrm: SIMD4(d, 0), uv: SIMD4(q.y, q.z, 0, 0))
            }, 24, 16)
    }
    static func band() -> [Vtx] {
        let cloth = quad(
            { i, j in
                let a = (Float(i) / 40 - 0.5) * 4.0
                let v = Float(j) / 4 * 2 - 1
                var p = on(a, 0.86 + v * 0.31, 1.075 + 0.012 * (1 - v * v))
                p.pos.w = 2
                p.uv = SIMD4(a, v, 0, 0)
                return p
            }, 40, 4)
        let plate = quad(
            { i, j in
                let u = Float(i) / 24
                let v = Float(j) / 4 * 2 - 1
                let a = (u - 0.5) * 1.42
                var p = on(a, 0.86 + v * 0.265, 1.115)
                p.pos.w = 3
                p.uv = SIMD4(u, v, 0, 0)
                return p
            }, 24, 4)
        return cloth + plate
    }
    /// Dark underlayer strips, and the individual hairs on top.
    static func hair() -> (under: [Vtx], strands: [Vtx]) {
        var g = SplitMix(seed: 7)
        var o: [Vtx] = []
        var fine: [Vtx] = []
        func rnd(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &g) }
        func lock(_ p: [SIMD3<Float>], _ width: Float, shade: Float, hairs: Int) {
            let n = 14
            let id = rnd(0, 1)
            func at(_ t: Float) -> SIMD3<Float> {  // Catmull-Rom
                let x = min(Float(p.count - 1) - 0.0001, max(0, t * Float(p.count - 1)))
                let i = Int(x)
                let f = x - Float(i)
                let a = p[max(0, i - 1)]
                let b = p[i]
                let d = p[i + 1]
                let e = p[min(p.count - 1, i + 2)]
                let c1: SIMD3<Float> = d - a
                let c3: SIMD3<Float> = (b - d) * 3 + e - a
                var c2: SIMD3<Float> = a * 2 - b * 5
                c2 += d * 4 - e
                var v: SIMD3<Float> = b * 2 + c1 * f
                v += c2 * (f * f)
                v += c3 * (f * f * f)
                return v * 0.5
            }
            if shade > 0 {
                o += quad(
                    { i, j in
                        let t: Float = Float(i) / Float(n)
                        let q = at(t)
                        let tan = simd_normalize(at(min(1, t + 0.02)) - at(max(0, t - 0.02)))
                        let radial: SIMD3<Float> = (q - c) / (r * r)
                        let out = simd_normalize(radial + SIMD3<Float>(0, 0, q.y < 0.4 ? 0.5 : 0))
                        let w = simd_normalize(simd_cross(tan, out))
                        let v = Float(j - 1)
                        let grow: Float = 0.5 + 0.4 * sin(min(1, t * 1.6) * .pi / 2)
                        let wide: Float = width * grow * (1 - 0.35 * t)
                        var pos: SIMD3<Float> = q + w * (v * wide / 2)
                        pos -= out * (v * v * wide * 0.12)
                        return Vtx(
                            pos: SIMD4(pos, 1), nrm: SIMD4(simd_normalize(out + w * (v * 0.55)), 0), uv: SIMD4(t, v, id, shade * 0.5))
                    }, n, 2)
            }  // dark underlayer
            guard hairs > 0 else { return }
            let steps = 17
            let wave = rnd(0, 6.28)
            let bend = rnd(0.008, 0.028)
            for _ in 0..<hairs {
                // each hair keeps its place in the lock, drifts a little, and gathers towards the tip
                let side = (rnd(-1, 1) + rnd(-1, 1)) * 0.55
                let lift = rnd(-0.01, 0.045)
                let end: Float = 1 - rnd(0, 1) * rnd(0, 1) * 0.42
                let gather = rnd(0.25, 0.75)
                let tone = rnd(0.55, 1.35)
                let hid = rnd(0, 1)
                let stray: Float = rnd(0, 1) < 0.07 ? rnd(0.03, 0.10) : 0
                let ph = rnd(0, 6.28)
                var line: [SIMD3<Float>] = []
                for i in 0...steps {
                    let t = Float(i) / Float(steps) * end
                    let q = at(t)
                    let tan = simd_normalize(at(min(1, t + 0.02)) - at(max(0, t - 0.02)))
                    let radial: SIMD3<Float> = (q - c) / (r * r)
                    let out = simd_normalize(radial + SIMD3<Float>(0, 0, q.y < 0.4 ? 0.5 : 0))
                    let w = simd_normalize(simd_cross(tan, out))
                    let spread: Float = side * width * 0.62 * (1 - gather * t * t)
                    let curl: Float = sin(t * 7 + wave) * bend * t * 2 + sin(t * 11 + ph) * 0.006 + stray * t * t * (hid - 0.3)
                    var p: SIMD3<Float> = q + w * (spread + curl)
                    p += out * (lift * (1 - 0.5 * t) + 0.012 + stray * t * 0.7)
                    line.append(p)
                }
                func v(_ i: Int, _ s: Float) -> Vtx {
                    let d = simd_normalize(line[min(steps, i + 1)] - line[max(0, i - 1)])
                    return Vtx(pos: SIMD4(line[i], 5), nrm: SIMD4(d, 0), uv: SIMD4(Float(i) / Float(steps), s, hid, tone))
                }
                for i in 0..<steps {
                    let a = v(i, -1)
                    let b = v(i, 1)
                    let d = v(i + 1, -1)
                    let e = v(i + 1, 1)
                    fine += [a, b, d, d, b, e]
                }
            }
        }
        for s in [Float(-1), 1] {
            for i in 0..<130 {  // scalp, combed from the centre part to the sides
                let ph = (-75 + 128 * Float(i) / 129 + rnd(-2, 2)) * Float.pi / 180
                let k = rnd(1.06, 1.15)
                var p: [SIMD3<Float>] = []
                let wide: Float = r.x * k * 1.05 * (0.72 + 0.28 * cos(ph))
                let tall: Float = r.y * k * cos(ph)
                let deep: Float = r.z * k * sin(ph)
                let part = rnd(0.0, 0.13)
                for th in stride(from: Float(1), through: 92, by: 13) {
                    let a: Float = th * .pi / 180
                    p.append(c + SIMD3<Float>(s * (wide * sin(a) - (th < 2 ? part : 0)), tall * cos(a), deep))
                }
                if ph > 0.25 {
                    let ear = abs(p.last!.x)
                    p.append(SIMD3(s * ear * rnd(0.93, 0.99), rnd(-0.7, -0.5), p.last!.z + 0.1))
                    p.append(SIMD3(s * rnd(1.02, 1.28), rnd(-1.75, -1.25), p.last!.z + 0.1))
                } else {
                    p.append(SIMD3(s * abs(p.last!.x) * rnd(0.86, 0.94), -0.75, p.last!.z * 0.5 - 1.0))
                    p.append(SIMD3(s * rnd(0.45, 0.8), -1.9, -1.85))
                }  // tied back
                lock(p, rnd(0.16, 0.27), shade: rnd(0.65, 1.05), hairs: 19)
            }
            for i in 0..<30 {  // long face-framing bangs over the headband
                let j = Float(i) / 29
                let d = rnd(-0.05, 0.05)
                let x: [Float] = [
                    -0.03, 0.46 + d, 0.95 - 0.10 * j + d, 1.20 - 0.16 * j + d, 1.25 - 0.20 * j + d, 1.12 - 0.24 * j + rnd(-0.10, 0.10),
                ]
                let y: [Float] = [1.98 - 0.16 * j, 1.73 - 0.08 * j + d, 1.20 + d, 0.36, -0.62, rnd(-2.0, -1.3)]
                let z: [Float] = [-0.95 + 0.62 * j, -0.36 + 0.24 * j, -0.10 + 0.22 * j, 0.02 + 0.20 * j, 0.10 + 0.18 * j, 0.20]
                lock((0..<6).map { SIMD3<Float>(s * x[$0], y[$0], z[$0]) }, rnd(0.09, 0.20), shade: rnd(0.8, 1.25), hairs: 44)
            }
            for i in 0..<9 {
                let d = rnd(-0.06, 0.06)
                let x = 0.72 + 0.045 * Float(i)  // loose wisps across the temples and cheeks
                let px: [Float] = [-0.02, 0.40 + d, x - 0.06 + d, x + 0.10, x + 0.13 + d, x + rnd(-0.12, 0.06)]
                let py: [Float] = [1.84, 1.60 + d, 1.12, 0.34, -0.45, rnd(-1.5, -0.7)]
                let pz: [Float] = [-0.42, -0.10, 0.16, 0.30, 0.32, 0.28]
                lock((0..<6).map { SIMD3<Float>(s * px[$0], py[$0], pz[$0]) }, rnd(0.04, 0.09), shade: 0, hairs: 13)
            }
            for _ in 0..<14 {
                let x = rnd(0.9, 1.3)
                let d = rnd(-0.08, 0.08)  // flyaways
                let px: [Float] = [-0.02, 0.62 + d, x + d, x + 0.12, x - 0.05]
                let py: [Float] = [1.98, 1.86 + d, 0.9, -0.3 + d, rnd(-1.6, -0.8)]
                let pz: [Float] = [-0.7, -0.3, 0.08, 0.2, 0.25]
                lock((0..<5).map { SIMD3<Float>(s * px[$0], py[$0], pz[$0]) }, 0.06, shade: 0, hairs: 5)
            }
        }
        return (o, fine)
    }
    struct SplitMix: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// Steel plate with the Leaf symbol and the rogue ninja's scratch through it.
    static func plateImage() -> CGImage {
        let c = context(1400, 440)
        var g = SplitMix(seed: 3)
        let shape = CGPath(roundedRect: CGRect(x: 6, y: 6, width: 1388, height: 428), cornerWidth: 46, cornerHeight: 46, transform: nil)
        c.addPath(shape)
        c.clip()
        let grad = CGGradient(
            colorsSpace: rgb,
            colors: [0.50, 0.70, 0.60, 0.80].map { CGColor(red: $0 * 0.96, green: $0 * 0.98, blue: $0 * 1.03, alpha: 1) } as CFArray,
            locations: [0, 0.4, 0.7, 1])!
        c.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 440), options: [])
        for _ in 0..<2600 {
            c.setStrokeColor(gray: Bool.random(using: &g) ? 1 : 0, alpha: .random(in: 0.02...0.09, using: &g))
            c.setLineWidth(1)
            let y = CGFloat.random(in: 0...440, using: &g)
            let x = CGFloat.random(in: -200...1400, using: &g)
            c.move(to: CGPoint(x: x, y: y))
            c.addLine(to: CGPoint(x: x + .random(in: 60...420, using: &g), y: y + .random(in: -2...2, using: &g)))
            c.strokePath()
        }
        c.addPath(shape)
        c.setStrokeColor(gray: 0.15, alpha: 0.9)
        c.setLineWidth(14)
        c.strokePath()
        c.addPath(CGPath(roundedRect: CGRect(x: 16, y: 16, width: 1368, height: 408), cornerWidth: 38, cornerHeight: 38, transform: nil))
        c.setStrokeColor(gray: 1, alpha: 0.45)
        c.setLineWidth(4)
        c.strokePath()
        for x in [70.0, 1330] {
            for y in [80.0, 220, 360] {
                c.setFillColor(gray: 0.12, alpha: 0.8)
                c.fillEllipse(in: CGRect(x: x - 21, y: y - 24, width: 42, height: 42))
                c.setFillColor(gray: 0.74, alpha: 1)
                c.fillEllipse(in: CGRect(x: x - 17, y: y - 17, width: 34, height: 34))
                c.setFillColor(gray: 1, alpha: 0.7)
                c.fillEllipse(in: CGRect(x: x - 9, y: y, width: 12, height: 10))
            }
        }
        let leaf = CGMutablePath()  // spiral, then the leaf outline with its stem and tip
        for i in 0...110 {
            let t = Double(i) / 110
            let a = -0.6 + t * 4.35 * .pi / 1.35
            let r = 12 + 98 * t
            let p = CGPoint(x: 700 + cos(a) * r * 1.12, y: 216 + sin(a) * r)
            if i == 0 { leaf.move(to: p) } else { leaf.addLine(to: p) }
        }
        let e = leaf.currentPoint
        leaf.move(to: e)
        leaf.addQuadCurve(to: CGPoint(x: 893, y: 330), control: CGPoint(x: 790, y: e.y + (e.y < 216 ? -40 : 60)))
        leaf.addQuadCurve(to: CGPoint(x: 800, y: 142), control: CGPoint(x: 872, y: 214))
        leaf.addQuadCurve(to: CGPoint(x: 612, y: 118), control: CGPoint(x: 712, y: 62))
        leaf.move(to: CGPoint(x: 596, y: 186))
        leaf.addLine(to: CGPoint(x: 520, y: 92))
        leaf.addLine(to: CGPoint(x: 640, y: 104))
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.saveGState()
        c.translateBy(x: 700, y: 220)
        c.scaleBy(x: 1.42, y: 1.42)
        c.translateBy(x: -705, y: -208)
        c.saveGState()
        c.translateBy(x: 3, y: -4)
        c.addPath(leaf)
        c.setStrokeColor(gray: 1, alpha: 0.6)
        c.setLineWidth(19)
        c.strokePath()
        c.restoreGState()
        c.addPath(leaf)
        c.setStrokeColor(gray: 0.09, alpha: 0.95)
        c.setLineWidth(17)
        c.strokePath()
        c.restoreGState()
        func scratch(_ dy: Double, _ w: Double, _ col: Double) {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 250, y: 204 + dy))
            for i in 1...22 {
                p.addLine(to: CGPoint(x: 250 + Double(i) * 41, y: 204 + dy + Double(i) * 1.6 + .random(in: -4...4, using: &g)))
            }
            c.addPath(p)
            c.setStrokeColor(gray: col, alpha: 0.95)
            c.setLineWidth(w)
            c.strokePath()
        }
        scratch(0, 30, 0.13)
        scratch(-15, 7, 1)
        scratch(5, 9, 0.40)
        return c.makeImage()!
    }

    /// One red Akatsuki cloud with a white outline.
    static func cloudImage() -> CGImage {
        let c = context(1024, 712)
        let p = CGMutablePath()
        for (x, y, r) in [
            (310.0, 400.0, 128.0), (470, 470, 150), (650, 420, 142), (770, 330, 104), (560, 330, 150), (400, 310, 122), (240, 312, 84),
        ] { p.addEllipse(in: CGRect(x: x - r, y: y - r * 0.92, width: 2 * r, height: r * 1.84)) }
        for (x, y, w) in [(120.0, 236.0, 470.0), (380, 196, 520)] {
            p.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: 74), cornerWidth: 37, cornerHeight: 37, transform: nil))
        }
        c.setLineJoin(.round)
        c.addPath(p)
        c.setStrokeColor(CGColor(red: 0.93, green: 0.91, blue: 0.88, alpha: 1))
        c.setLineWidth(52)
        c.strokePath()
        c.addPath(p)
        c.setFillColor(CGColor(red: 0.62, green: 0.018, blue: 0.035, alpha: 1))
        c.fillPath()
        c.setStrokeColor(CGColor(red: 0.93, green: 0.91, blue: 0.88, alpha: 1))
        c.setLineCap(.round)
        c.setLineWidth(17)
        let curl = CGMutablePath()  // one inward curl
        for i in 0...60 {
            let t = Double(i) / 60
            let a = 0.2 + t * 7.2
            let r = 128 * (1 - t * 0.78)
            let q = CGPoint(x: 500 + cos(a) * r * 1.15, y: 372 + sin(a) * r * 0.9)
            if i == 0 { curl.move(to: q) } else { curl.addLine(to: q) }
        }
        c.addPath(curl)
        c.strokePath()
        return c.makeImage()!
    }
}
