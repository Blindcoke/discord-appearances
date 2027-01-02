import AppKit
import CoreImage
import Vision
import simd

/// Head pose and eye shapes in "frame heights" (y up), smoothed over time.
struct Face {
    var centre = SIMD2<Float>(0.889, 0.6), scale: Float = 0.12, roll: Float = 0, yaw: Float = 0, pitch: Float = 0, bodyRoll: Float = 0
    var eyeL = SIMD4<Float>.zero, eyeR = SIMD4<Float>.zero, shapeL = SIMD4<Float>.zero, shapeR = SIMD4<Float>.zero
    var cheek = SIMD2<Float>(0.889, 0.5), confidence: Float = 0, sway: Float = 0, swaySpeed: Float = 0
    var mouth: Float = 0  // gap between the lips, in eye distances
}

final class FaceTracker {
    private(set) var face = Face()
    private let seq = VNSequenceRequestHandler()
    private let req = VNDetectFaceLandmarksRequest()
    private var openEye: Float = 0  // how open the eyes normally are, to spot blinks for any eye shape
    private var seen = false, misses = 0
    var covered = false  // hands are in front of the face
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
            if misses > (covered ? 150 : 8) { face.confidence = max(0, face.confidence - 0.08) }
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
        face.mouth += (f.mouth - face.mouth) * 0.6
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
        if let p = l.innerLips.map(pts)?.map({ simd_dot($0, up) }), let hi = p.max(), let lo = p.min() { f.mouth = (hi - lo) / f.scale }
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
                var p = on(a, 0.90 + v * 0.255, 1.06 + 0.010 * (1 - v * v))
                p.pos.w = 2
                p.uv = SIMD4(a, v, 0, 0)
                return p
            }, 40, 4)
        let plate = quad(
            { i, j in
                let u = Float(i) / 24
                let v = Float(j) / 4 * 2 - 1
                let a = (u - 0.5) * 1.38
                var p = on(a, 0.90 + v * 0.215, 1.095)
                p.pos.w = 3
                p.uv = SIMD4(u, v, 0, 0)
                return p
            }, 24, 4)
        return cloth + plate
    }
    /// Underlayer locks and fine individual hairs on top, with sharp anime tip tapering.
    static func hair(kaneki: Bool = false) -> (under: [Vtx], strands: [Vtx]) {
        var g = SplitMix(seed: kaneki ? 41 : 17)
        var o: [Vtx] = []
        var fine: [Vtx] = []
        func rnd(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &g) }
        func lock(_ p: [SIMD3<Float>], _ width: Float, shade: Float, hairs: Int, taper: Float = 0.72) {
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
                        let grow: Float = 0.52 + 0.48 * sin(min(1, t * 1.8) * .pi / 2)
                        let wide: Float = width * grow * max(0.04, 1 - taper * pow(t, 1.45))
                        var pos: SIMD3<Float> = q + w * (v * wide / 2)
                        pos -= out * (v * v * wide * 0.14)
                        return Vtx(
                            pos: SIMD4(pos, 1), nrm: SIMD4(simd_normalize(out + w * (v * 0.55)), 0), uv: SIMD4(t, v, id, shade * 0.5))
                    }, n, 2)
            }
            guard hairs > 0 else { return }
            let steps = 16
            let wave = rnd(0, 6.28)
            let bend = rnd(0.006, 0.022)
            for _ in 0..<hairs {
                let side = (rnd(-1, 1) + rnd(-1, 1)) * 0.52
                let lift = rnd(-0.008, 0.036)
                let end: Float = 1 - rnd(0, 1) * rnd(0, 1) * 0.34
                let gather = min(0.92, 0.38 + taper * 0.52)
                let tone = rnd(0.55, 1.35)
                let hid = rnd(0, 1)
                let stray: Float = rnd(0, 1) < 0.05 ? rnd(0.02, 0.07) : 0
                let ph = rnd(0, 6.28)
                var line: [SIMD3<Float>] = []
                for i in 0...steps {
                    let t = Float(i) / Float(steps) * end
                    let q = at(t)
                    let tan = simd_normalize(at(min(1, t + 0.02)) - at(max(0, t - 0.02)))
                    let radial: SIMD3<Float> = (q - c) / (r * r)
                    let out = simd_normalize(radial + SIMD3<Float>(0, 0, q.y < 0.4 ? 0.5 : 0))
                    let w = simd_normalize(simd_cross(tan, out))
                    let spread: Float = side * width * 0.56 * max(0.05, 1 - gather * pow(t, 1.5))
                    let curl: Float = sin(t * 7 + wave) * bend * t * 1.8 + sin(t * 11 + ph) * 0.005 + stray * t * t * (hid - 0.3)
                    var p: SIMD3<Float> = q + w * (spread + curl)
                    p += out * (lift * (1 - 0.5 * t) + 0.012 + stray * t * 0.6)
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
        if kaneki {  // Kaneki Ken: lush, windswept, multi-tiered platinum-white anime hair with full choppy bangs and tousled spikes
            let part: Float = 0.22
            for s in [Float(-1), 1] {
                for i in 0..<112 {  // full sculpted crown with natural volume and sharp tapered sides/nape
                    let ph = (-74 + 132 * Float(i) / 111 + rnd(-3, 3)) * Float.pi / 180
                    let k = rnd(1.05, 1.15)
                    let wide: Float = r.x * k * 1.05 * (0.78 + 0.22 * cos(ph))
                    let tall: Float = r.y * k * cos(ph)
                    let deep: Float = r.z * k * sin(ph)
                    let overlap = rnd(0.10, 0.24)
                    var p: [SIMD3<Float>] = []
                    for th in stride(from: Float(0), through: 88, by: 11) {
                        let a: Float = th * .pi / 180
                        let x0 = s * (wide * sin(a) - (th < 6 ? overlap : 0)) + part * cos(a) * cos(a)
                        p.append(c + SIMD3<Float>(x0, tall * cos(a), deep))
                    }
                    let ear = abs(p.last!.x)
                    let z = p.last!.z
                    if ph > 0.12 {  // shaggy tapered temple/cheek locks framing the mask cleanly
                        let flare = rnd(0.92, 1.05)
                        p.append(SIMD3(s * ear * flare, rnd(-0.52, -0.22), z + 0.16))
                        p.append(SIMD3(s * ear * rnd(0.76, 0.94), rnd(-1.28, -0.78), z + 0.24))
                    } else {  // edgy tousled anime nape tufts flaring slightly behind the ears/jaw
                        p.append(SIMD3(s * ear * rnd(0.92, 1.12), rnd(-0.80, -0.42), z * 0.62 - 0.50))
                        p.append(SIMD3(s * rnd(0.68, 1.18), rnd(-1.68, -1.08), z * 0.45 - 0.88))
                    }
                    lock(p, rnd(0.20, 0.30), shade: rnd(0.76, 1.12), hairs: 13, taper: 0.90)
                }
                for i in 0..<16 {  // layered sharp cheek-framing locks curving gently along the mask edges
                    let j = Float(i) / 15
                    let d = rnd(-0.05, 0.05)
                    let tipY = rnd(-1.38, -0.72)
                    let x: [Float] = [
                        part * 0.5 + s * (0.12 + 0.18 * j), s * (0.80 + 0.18 * j) + d, s * (1.18 + 0.10 * j) + d,
                        s * (1.12 + 0.02 * j) + d, s * (0.88 + 0.08 * j) + d,
                    ]
                    let y: [Float] = [2.04 - 0.10 * j, 1.58 - 0.10 * j, 0.68 + d, -0.18 + d, tipY]
                    let z: [Float] = [-0.52 + 0.34 * j, -0.08 + 0.22 * j, 0.16 + 0.16 * j, 0.28 + 0.12 * j, 0.32 + rnd(-0.04, 0.06)]
                    lock((0..<5).map { SIMD3<Float>(x[$0], y[$0], z[$0]) }, rnd(0.16, 0.24), shade: rnd(0.84, 1.16), hairs: 18, taper: 0.94)
                }
            }
            // Tier 1: dense shadowed inner forehead bang layer — eliminates any bald hairline gap and adds deep anime shadow crevices
            for i in 0..<28 {
                let f = Float(i) / 27
                let x0 = -1.10 + f * 2.20
                let sweep: Float = x0 < 0.26 ? -0.22 : 0.24
                let xEnd = x0 + sweep
                let eyeGap = exp(-pow((xEnd - 0.52) / 0.30, 2))
                let tipY = 0.38 + eyeGap * 0.20 + rnd(-0.08, 0.08)
                let px: [Float] = [part + (x0 - part) * 0.06, x0 * 0.52 + part * 0.48, x0 * 0.88 + sweep * 0.35, xEnd]
                let py: [Float] = [2.04, 1.66, 1.08, tipY]
                let zF: Float = 0.40 - 0.14 * min(1, abs(xEnd) / 1.15)
                let pz: [Float] = [-0.55, -0.02, 0.32, zF]
                lock((0..<4).map { SIMD3<Float>(px[$0], py[$0], pz[$0]) }, 0.34, shade: 0.68, hairs: 10, taper: 0.88)
            }
            // Tier 2: iconic sweeping Kaneki anime outer bangs — dramatic pointed locks over eyepatch, nose-bridge spike, open over Kakugan
            let bangs: [(x0: Float, x1: Float, tipY: Float, w: Float)] = [
                (-1.06, -1.24, -0.14, 0.26), (-0.88, -1.08, 0.02, 0.28), (-0.70, -0.94, -0.04, 0.30), (-0.50, -0.78, 0.08, 0.32),
                (-0.30, -0.60, -0.08, 0.32), (-0.12, -0.40, 0.12, 0.31), (0.04, -0.22, 0.04, 0.30), (0.16, -0.04, 0.16, 0.28),
                (0.24, 0.06, -0.02, 0.25),  // Kaneki's signature sharp pointed lock dipping down across the nose bridge!
                (0.30, 0.24, 0.28, 0.24), (0.38, 0.52, 0.36, 0.25), (0.48, 0.74, 0.32, 0.28), (0.62, 0.94, 0.20, 0.29),
                (0.76, 1.10, 0.04, 0.28), (0.92, 1.22, -0.16, 0.26),
            ]
            for (idx, b) in bangs.enumerated() {
                for layer in 0..<2 {
                    let j = Float(layer) * 0.035 + rnd(-0.025, 0.025)
                    let xEnd = b.x1 + j
                    let tipY = b.tipY + Float(layer) * 0.12 + rnd(-0.03, 0.03)
                    let zF: Float = 0.48 - 0.14 * min(1, abs(xEnd) / 1.20) + Float(layer) * 0.045
                    let px: [Float] = [
                        part + (b.x0 - part) * 0.10,
                        part + (b.x0 - part) * 0.48,
                        (b.x0 + xEnd) * 0.52,
                        xEnd * 0.94 + b.x0 * 0.06,
                        xEnd,
                    ]
                    let py: [Float] = [2.06 + Float(layer) * 0.02, 1.78, 1.22 + rnd(-0.04, 0.04), (1.06 + tipY) * 0.50, tipY]
                    let pz: [Float] = [-0.58, -0.08, 0.34, zF + 0.05, zF + 0.08]
                    lock(
                        (0..<5).map { SIMD3<Float>(px[$0], py[$0], pz[$0]) }, b.w * (layer == 0 ? 1.0 : 0.78),
                        shade: layer == 0 ? rnd(0.96, 1.18) : rnd(1.08, 1.28), hairs: idx % 2 == 0 ? 22 : 18, taper: 0.95)
                }
            }
            return (o, fine)
        }
        // Itachi Uchiha: photorealistic silky raven-black anime hair — smooth volumetric crown, clean center part, iconic long tapered face-framing locks
        for s in [Float(-1), 1] {
            for i in 0..<118 {  // smooth volumetric crown with natural layering (zero flat seam at the top)
                let ph = (-74 + 128 * Float(i) / 117 + rnd(-2.5, 2.5)) * Float.pi / 180
                let k = rnd(1.045, 1.135)
                var p: [SIMD3<Float>] = []
                let wide: Float = r.x * k * 1.055 * (0.76 + 0.24 * cos(ph))
                let tall: Float = r.y * k * cos(ph)
                let deep: Float = r.z * k * sin(ph)
                let part = rnd(0.02, 0.14)
                for th in stride(from: Float(0), through: 90, by: 10) {
                    let a: Float = th * .pi / 180
                    p.append(c + SIMD3<Float>(s * (wide * sin(a) - (th < 5 ? part : 0)), tall * cos(a), deep))
                }
                if ph > 0.22 {
                    let ear = abs(p.last!.x)
                    p.append(SIMD3(s * ear * rnd(0.90, 0.98), rnd(-0.68, -0.40), p.last!.z + 0.12))
                    p.append(SIMD3(s * rnd(0.92, 1.16), rnd(-1.82, -1.30), p.last!.z + 0.16))
                } else {
                    p.append(SIMD3(s * abs(p.last!.x) * rnd(0.84, 0.94), -0.78, p.last!.z * 0.5 - 1.0))
                    p.append(SIMD3(s * rnd(0.42, 0.78), -1.92, -1.85))
                }
                lock(p, rnd(0.18, 0.27), shade: rnd(0.72, 1.08), hairs: 16, taper: 0.84)
            }
            for i in 0..<28 {  // iconic sleek center-parted Itachi bangs sweeping smoothly over headband sides and tapering past the jaw
                let j = Float(i) / 27
                let d = rnd(-0.04, 0.04)
                let x: [Float] = [
                    -0.02, 0.42 + d, 0.92 - 0.14 * j + d, 1.12 - 0.20 * j + d, 1.08 - 0.24 * j + d, 0.92 - 0.26 * j + rnd(-0.08, 0.08),
                ]
                let y: [Float] = [1.98 - 0.12 * j, 1.74 - 0.06 * j + d, 1.18 + d, 0.30, -0.72, rnd(-2.18, -1.48)]
                let z: [Float] = [-0.88 + 0.56 * j, -0.32 + 0.24 * j, -0.02 + 0.22 * j, 0.10 + 0.20 * j, 0.18 + 0.16 * j, 0.26]
                lock((0..<6).map { SIMD3<Float>(s * x[$0], y[$0], z[$0]) }, rnd(0.12, 0.22), shade: rnd(0.88, 1.24), hairs: 32, taper: 0.95)
            }
            for i in 0..<10 {  // ultra-fine silky stray wisps framing the temples and cheekbones
                let d = rnd(-0.05, 0.05)
                let x = 0.68 + 0.045 * Float(i)
                let px: [Float] = [-0.02, 0.38 + d, x - 0.06 + d, x + 0.07, x + 0.08 + d, x + rnd(-0.10, 0.04)]
                let py: [Float] = [1.86, 1.62 + d, 1.10, 0.28, -0.56, rnd(-1.70, -0.88)]
                let pz: [Float] = [-0.42, -0.10, 0.18, 0.32, 0.34, 0.30]
                lock((0..<6).map { SIMD3<Float>(s * px[$0], py[$0], pz[$0]) }, rnd(0.05, 0.09), shade: 0, hairs: 12, taper: 0.94)
            }
        }
        return (o, fine)
    }
    /// Kaneki's contoured 3D leather mask + integrated right eyepatch + left-eye cutout wrap, sculpted for a sharp V-jaw.
    static func ghoulMask() -> [Vtx] {
        func pos(_ u: Float, _ v: Float) -> SIMD3<Float> {
            let a = (u - 0.5) * 3.05
            let y = -1.88 + v * 2.46
            let h = (y - c.y) / r.y
            let ell = sqrt(max(0.0, 1 - h * h))
            let tJaw = min(1, max(0, (-y - 0.25) / 1.55))
            // Sharp masculine V-tapered jawline contour
            let rx = max(r.x * ell * 1.055, 1.24 * (1 - 0.50 * pow(tJaw, 1.48)))
            let rz = max(r.z * ell * 1.055, 1.58 * (1 - 0.22 * pow(tJaw, 1.45)))
            let nose: Float = 0.18 * exp(-pow(a / 0.19, 2)) * exp(-pow((y + 0.48) / 0.32, 2))
            let patch: Float = 0.050 * exp(-pow((a + 0.42) / 0.28, 2)) * exp(-pow((y + 0.02) / 0.22, 2))
            let chin: Float = 0.085 * exp(-pow(a / 0.34, 2)) * exp(-pow((y + 1.56) / 0.28, 2))
            return SIMD3(rx * sin(a), y, c.z + (rz + nose + patch + chin) * cos(a))
        }
        let nu = 32
        let nv = 24
        return quad(
            { i, j in
                let u = Float(i) / Float(nu)
                let v = Float(j) / Float(nv)
                let p = pos(u, v)
                let du = pos(min(1, u + 0.01), v) - pos(max(0, u - 0.01), v)
                let dv = pos(u, min(1, v + 0.01)) - pos(u, max(0, v - 0.01))
                let n = simd_normalize(simd_cross(du, dv))
                return Vtx(pos: SIMD4(p, 6), nrm: SIMD4(n, 0), uv: SIMD4(u, v, 0, 0))
            }, nu, nv)
    }

    /// True anime Kaneki Ken leather mask (Uta's design): contoured right eyepatch + strap buckle, dramatic left-eye cutout wrap,
    /// heavy stitched calfskin leather, exposed crimson gums + anatomically sculpted human teeth, heavy silver zipper & side neck bolts.
    static func maskImage() -> CGImage {
        let w = 1024
        let h = 768
        let c = context(w, h)
        var g = SplitMix(seed: 31)

        // True Tokyo Ghoul silhouette: lower face + nose bridge + integrated right eyepatch + dramatic outer-left wrap framing the Kakugan cutout!
        let mask = CGMutablePath()
        mask.move(to: CGPoint(x: 28, y: 486))
        mask.addQuadCurve(to: CGPoint(x: 244, y: 504), control: CGPoint(x: 135, y: 498))
        // Integrated right-eye eyepatch + angled upper temple strap
        mask.addLine(to: CGPoint(x: 252, y: 562))
        mask.addQuadCurve(to: CGPoint(x: 34, y: 642), control: CGPoint(x: 145, y: 608))
        mask.addLine(to: CGPoint(x: 38, y: 682))
        mask.addQuadCurve(to: CGPoint(x: 274, y: 638), control: CGPoint(x: 155, y: 666))
        // Angled aggressive eyepatch dome curving smoothly down the nose bridge
        mask.addCurve(
            to: CGPoint(x: 492, y: 612), control1: CGPoint(x: 334, y: 688), control2: CGPoint(x: 444, y: 678))
        // Dramatic Kakugan eyehole cutout window: curves tightly around the bridge, under the left eye (center x ~ 653, y ~ 590),
        // then sweeps UP along the outer left temple/cheekbone to frame the Kakugan like the real anime mask!
        mask.addCurve(
            to: CGPoint(x: 556, y: 508), control1: CGPoint(x: 514, y: 564), control2: CGPoint(x: 526, y: 526))
        mask.addCurve(
            to: CGPoint(x: 742, y: 516), control1: CGPoint(x: 614, y: 472), control2: CGPoint(x: 696, y: 474))
        mask.addCurve(
            to: CGPoint(x: 806, y: 632), control1: CGPoint(x: 786, y: 552), control2: CGPoint(x: 794, y: 598))
        mask.addQuadCurve(to: CGPoint(x: 996, y: 646), control: CGPoint(x: 902, y: 650))
        mask.addLine(to: CGPoint(x: 988, y: 214))
        // Sharp V-tapered jawline and sculpted chin
        mask.addCurve(
            to: CGPoint(x: 512, y: 38), control1: CGPoint(x: 868, y: 148), control2: CGPoint(x: 646, y: 42))
        mask.addCurve(
            to: CGPoint(x: 36, y: 214), control1: CGPoint(x: 378, y: 42), control2: CGPoint(x: 156, y: 148))
        mask.closeSubpath()

        c.saveGState()
        c.addPath(mask)
        c.clip()

        // Heavy weathered matte-black calfskin leather base
        let leather = CGGradient(
            colorsSpace: rgb,
            colors: [
                CGColor(red: 0.018, green: 0.018, blue: 0.024, alpha: 1),
                CGColor(red: 0.064, green: 0.065, blue: 0.076, alpha: 1),
                CGColor(red: 0.026, green: 0.027, blue: 0.034, alpha: 1),
            ] as CFArray,
            locations: [0, 0.54, 1])!
        c.drawLinearGradient(leather, start: CGPoint(x: 512, y: 34), end: CGPoint(x: 512, y: 690), options: [])

        func softSpot(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ gray: Double, _ alpha: Double) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.scaleBy(x: rx, y: ry)
            let gr = CGGradient(
                colorsSpace: rgb,
                colors: [CGColor(gray: gray, alpha: alpha), CGColor(gray: gray, alpha: 0)] as CFArray, locations: nil)!
            c.drawRadialGradient(gr, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            c.restoreGState()
        }
        softSpot(512, 438, 56, 112, 0.28, 0.42)  // sharp 3D nose-bridge specular ridge
        softSpot(368, 588, 96, 66, 0.24, 0.36)  // contoured eyepatch dome highlight
        softSpot(315, 396, 115, 68, 0.16, 0.22)  // right cheekbone leather sheen
        softSpot(720, 410, 115, 76, 0.16, 0.22)  // left cheekbone / cutout wrap sheen
        softSpot(512, 126, 92, 54, 0.19, 0.28)  // sculpted chin ridge
        softSpot(512, 286, 248, 72, 0.0, 0.78)  // deep shadow recess around mouth zipper

        // Realistic weathered leather tension creases radiating from mouth corners & nose bridge
        c.setLineCap(.round)
        for crease in [
            (315.0, 315.0, 215.0, 355.0), (305.0, 275.0, 225.0, 240.0), (709.0, 315.0, 809.0, 355.0), (719.0, 275.0, 799.0, 240.0),
            (476.0, 470.0, 395.0, 420.0), (548.0, 470.0, 635.0, 425.0),
        ] {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: crease.0, y: crease.1))
            p.addQuadCurve(
                to: CGPoint(x: crease.2, y: crease.3),
                control: CGPoint(x: (crease.0 + crease.2) * 0.5, y: (crease.1 + crease.3) * 0.5 + 14))
            c.addPath(p)
            c.setStrokeColor(gray: 0.0, alpha: 0.55)
            c.setLineWidth(5)
            c.strokePath()
            c.saveGState()
            c.translateBy(x: 0, y: 3)
            c.addPath(p)
            c.setStrokeColor(gray: 0.22, alpha: 0.22)
            c.setLineWidth(2)
            c.strokePath()
            c.restoreGState()
        }

        // Rich pebbled leather micro-grain
        for _ in 0..<5200 {
            let x = Double.random(in: 28...996, using: &g)
            let y = Double.random(in: 38...685, using: &g)
            let s = Double.random(in: 1.6...4.4, using: &g)
            c.setFillColor(gray: Bool.random(using: &g) ? 0.22 : 0.0, alpha: .random(in: 0.03...0.10, using: &g))
            c.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s * 0.82))
        }

        // Crisp tailored leather seams & double-needle stitching
        func stitch(_ path: CGPath, width: Double = 2.4) {
            c.saveGState()
            c.addPath(path)
            c.setStrokeColor(gray: 0.0, alpha: 0.78)
            c.setLineWidth(width + 3.5)
            c.strokePath()
            c.addPath(path)
            c.setStrokeColor(gray: 0.25, alpha: 0.68)
            c.setLineWidth(width)
            c.setLineDash(phase: 0, lengths: [8, 7])
            c.strokePath()
            c.restoreGState()
        }
        let centerSeam = CGMutablePath()
        centerSeam.move(to: CGPoint(x: 512, y: 556))
        centerSeam.addLine(to: CGPoint(x: 512, y: 348))
        centerSeam.move(to: CGPoint(x: 512, y: 222))
        centerSeam.addLine(to: CGPoint(x: 512, y: 42))
        stitch(centerSeam, width: 2.3)

        // Heavy contoured stitched eyepatch border
        let patchRim = CGMutablePath()
        patchRim.addEllipse(in: CGRect(x: 262, y: 514, width: 212, height: 146))
        c.saveGState()
        c.addPath(patchRim)
        c.setStrokeColor(gray: 0.005, alpha: 0.90)
        c.setLineWidth(12)
        c.strokePath()
        c.restoreGState()
        stitch(patchRim, width: 2.4)

        // Side cheek seams tapering cleanly toward the V-chin
        for sgn in [-1.0, 1.0] {
            let cheek = CGMutablePath()
            cheek.move(to: CGPoint(x: 512 + sgn * 260, y: 500))
            cheek.addQuadCurve(to: CGPoint(x: 512 + sgn * 204, y: 102), control: CGPoint(x: 512 + sgn * 246, y: 300))
            stitch(cheek, width: 2.2)
        }

        // Brushed dark-steel temple strap buckle + iconic Uta side neck/jaw bolts
        func bolt(_ x: Double, _ y: Double, _ r: Double) {
            c.setFillColor(gray: 0.0, alpha: 0.90)
            c.fillEllipse(in: CGRect(x: x - r * 1.32, y: y - r * 1.36, width: r * 2.64, height: r * 2.64))
            c.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 1))
            c.fillEllipse(in: CGRect(x: x - r * 1.12, y: y - r * 1.12, width: r * 2.24, height: r * 2.24))
            let metal = CGGradient(
                colorsSpace: rgb,
                colors: [
                    CGColor(red: 0.82, green: 0.85, blue: 0.90, alpha: 1),
                    CGColor(red: 0.30, green: 0.33, blue: 0.38, alpha: 1),
                ] as CFArray, locations: [0, 1])!
            c.saveGState()
            c.addEllipse(in: CGRect(x: x - r * 0.86, y: y - r * 0.86, width: r * 1.72, height: r * 1.72))
            c.clip()
            c.drawRadialGradient(
                metal, startCenter: CGPoint(x: x - r * 0.28, y: y + r * 0.32), startRadius: 0, endCenter: CGPoint(x: x, y: y),
                endRadius: r * 0.95, options: [])
            c.restoreGState()
            c.setStrokeColor(gray: 0.10, alpha: 0.85)
            c.setLineWidth(2.6)
            c.move(to: CGPoint(x: x - r * 0.52, y: y - r * 0.12))
            c.addLine(to: CGPoint(x: x + r * 0.52, y: y + r * 0.12))
            c.strokePath()
        }
        // Sleek brushed-steel strap buckle on the right temple strap
        c.saveGState()
        c.translateBy(x: 204, y: 616)
        c.rotate(by: -0.22)
        let buckle = CGPath(roundedRect: CGRect(x: -16, y: -22, width: 32, height: 44), cornerWidth: 6, cornerHeight: 6, transform: nil)
        c.addPath(buckle)
        c.setStrokeColor(CGColor(red: 0.58, green: 0.62, blue: 0.68, alpha: 0.95))
        c.setLineWidth(6.5)
        c.strokePath()
        c.addPath(buckle)
        c.setStrokeColor(CGColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 0.9))
        c.setLineWidth(1.8)
        c.strokePath()
        c.restoreGState()

        bolt(206, 204, 15.5)  // iconic right jaw/neck bolt
        bolt(818, 204, 15.5)  // iconic left jaw/neck bolt

        // ---- ICONIC ANIME KANEKI UNZIPPED GRIN: exposed crimson gums + sculpted human teeth + heavy silver zipper ----
        func smileY(_ x: Double) -> Double {
            let dx = (x - 512.0) / 215.0
            return 282.0 + 44.0 * dx * dx
        }
        func halfOpen(_ x: Double) -> Double {
            let dx = (x - 512.0) / 182.0
            return abs(dx) >= 1.0 ? 0.0 : 40.0 * pow(max(0.0, 1.0 - dx * dx), 0.72)
        }

        let grin = CGMutablePath()
        for i in 0...60 {
            let x = 330.0 + Double(i) * (364.0 / 60.0)
            let p = CGPoint(x: x, y: smileY(x) + halfOpen(x))
            if i == 0 { grin.move(to: p) } else { grin.addLine(to: p) }
        }
        for i in (0...60).reversed() {
            let x = 330.0 + Double(i) * (364.0 / 60.0)
            grin.addLine(to: CGPoint(x: x, y: smileY(x) - halfOpen(x)))
        }
        grin.closeSubpath()

        c.saveGState()
        c.addPath(grin)
        c.clip()
        // Realistic dark blood-crimson exposed gum flesh behind the teeth
        let gums = CGGradient(
            colorsSpace: rgb,
            colors: [
                CGColor(red: 0.34, green: 0.045, blue: 0.065, alpha: 1),
                CGColor(red: 0.12, green: 0.012, blue: 0.022, alpha: 1),
                CGColor(red: 0.32, green: 0.040, blue: 0.060, alpha: 1),
            ] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(gums, start: CGPoint(x: 512, y: 240), end: CGPoint(x: 512, y: 345), options: [])

        // Anatomically proportioned clenched human teeth (wider central incisors, sharper canines, receding molars in shadow)
        let widths: [Double] = [20, 23, 27, 30, 34, 34, 30, 27, 23, 20]
        let totalW = widths.reduce(0, +)
        let leftX = 336.0
        let span = 352.0
        for row in [1.0, -1.0] {
            var cur = leftX
            for (i, rawW) in widths.enumerated() {
                let tw = rawW / totalW * span
                let x0 = cur + 1.5
                let x1 = cur + tw - 1.5
                cur += tw
                let xm = (x0 + x1) * 0.5
                let midY = smileY(xm)
                let open = max(10.0, halfOpen(xm))
                let gumMargin = max(4.0, open * 0.24)
                let gumY = midY + row * max(8.0, open - gumMargin)
                let isCanine = (i == 2 || i == 7)
                let biteY = midY + row * (isCanine ? 0.5 : 1.6)
                let tooth = CGMutablePath()
                tooth.move(to: CGPoint(x: x0 + tw * 0.10, y: gumY))
                tooth.addQuadCurve(to: CGPoint(x: x1 - tw * 0.10, y: gumY), control: CGPoint(x: xm, y: gumY + row * 5.0))
                if isCanine {
                    tooth.addQuadCurve(to: CGPoint(x: xm, y: biteY - row * 2.5), control: CGPoint(x: x1, y: (gumY + biteY) * 0.5))
                    tooth.addQuadCurve(to: CGPoint(x: x0 + tw * 0.10, y: gumY), control: CGPoint(x: x0, y: (gumY + biteY) * 0.5))
                } else {
                    tooth.addQuadCurve(to: CGPoint(x: x1 - tw * 0.12, y: biteY), control: CGPoint(x: x1 + 0.8, y: (gumY + biteY) * 0.5))
                    tooth.addLine(to: CGPoint(x: x0 + tw * 0.12, y: biteY))
                    tooth.addQuadCurve(to: CGPoint(x: x0 + tw * 0.10, y: gumY), control: CGPoint(x: x0 - 0.8, y: (gumY + biteY) * 0.5))
                }
                tooth.closeSubpath()

                let sideShade = 1.0 - 0.44 * pow((xm - 512.0) / 178.0, 2)
                c.saveGState()
                c.addPath(tooth)
                c.clip()
                let tg = CGGradient(
                    colorsSpace: rgb,
                    colors: [
                        CGColor(red: 0.48 * sideShade, green: 0.26 * sideShade, blue: 0.24 * sideShade, alpha: 1),
                        CGColor(red: 0.90 * sideShade, green: 0.87 * sideShade, blue: 0.79 * sideShade, alpha: 1),
                        CGColor(red: 0.96 * sideShade, green: 0.94 * sideShade, blue: 0.87 * sideShade, alpha: 1),
                    ] as CFArray, locations: [0, 0.42, 1])!
                c.drawLinearGradient(tg, start: CGPoint(x: xm, y: gumY), end: CGPoint(x: xm, y: biteY), options: [])
                c.setFillColor(CGColor(red: 1.0, green: 0.99, blue: 0.96, alpha: 0.45 * sideShade))
                c.fillEllipse(in: CGRect(x: xm - tw * 0.24, y: (gumY + biteY) * 0.5 - 3.5, width: tw * 0.32, height: 7.0))
                c.restoreGState()
                c.addPath(tooth)
                c.setStrokeColor(CGColor(red: 0.08, green: 0.015, blue: 0.025, alpha: 0.95))
                c.setLineWidth(2.6)
                c.strokePath()
            }
        }
        let biteLine = CGMutablePath()
        for i in 0...40 {
            let x = leftX + Double(i) * span / 40.0
            let pt = CGPoint(x: x, y: smileY(x))
            if i == 0 { biteLine.move(to: pt) } else { biteLine.addLine(to: pt) }
        }
        c.addPath(biteLine)
        c.setStrokeColor(CGColor(red: 0.02, green: 0.004, blue: 0.008, alpha: 0.95))
        c.setLineWidth(3.8)
        c.strokePath()
        c.addPath(grin)
        c.setStrokeColor(CGColor(red: 0.015, green: 0.003, blue: 0.006, alpha: 0.92))
        c.setLineWidth(14)
        c.strokePath()
        c.restoreGState()

        // Heavy 3D stitched leather lip rim + brushed-steel zipper framing the grin
        let zipTape = CGMutablePath()
        zipTape.move(to: CGPoint(x: 274, y: smileY(274)))
        for i in 0...50 {
            let x = 274.0 + Double(i) * (476.0 / 50.0)
            zipTape.addLine(to: CGPoint(x: x, y: smileY(x) + halfOpen(x)))
        }
        for i in (0...50).reversed() {
            let x = 274.0 + Double(i) * (476.0 / 50.0)
            zipTape.addLine(to: CGPoint(x: x, y: smileY(x) - halfOpen(x)))
        }
        zipTape.closeSubpath()
        c.addPath(zipTape)
        c.setStrokeColor(CGColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1))
        c.setLineWidth(22)
        c.strokePath()

        func drawZipTooth(_ x: Double, _ y: Double, _ angle: Double, _ dir: Double) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: angle)
            let rect = CGRect(x: -3.5, y: dir > 0 ? -1.0 : -9.5, width: 7.0, height: 10.5)
            c.setFillColor(CGColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 0.96))
            c.fill(rect.insetBy(dx: -1.2, dy: -1.2))
            c.setFillColor(CGColor(red: 0.76, green: 0.79, blue: 0.85, alpha: 1))
            c.fill(rect)
            c.setFillColor(CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.88))
            c.fill(CGRect(x: rect.minX + 1.0, y: rect.maxY - 3.0, width: rect.width - 2.0, height: 2.3))
            c.restoreGState()
        }
        for i in 0..<50 {
            let x = 282.0 + Double(i) * (460.0 / 49.0)
            let dy = (smileY(x + 2) - smileY(x - 2)) / 4.0
            let open = halfOpen(x)
            if open > 2.0 {
                let dOpen = (halfOpen(x + 2) - halfOpen(x - 2)) / 4.0
                drawZipTooth(x, smileY(x) + open + 1.8, atan2(dy + dOpen, 1), 1)
                drawZipTooth(x, smileY(x) - open - 1.8, atan2(dy - dOpen, 1), -1)
            } else {
                drawZipTooth(x, smileY(x) + (i % 2 == 0 ? 3.0 : -3.0), atan2(dy, 1), i % 2 == 0 ? 1 : -1)
            }
        }
        // Metallic zipper slider & pull tab
        c.saveGState()
        c.translateBy(x: 748, y: smileY(748))
        c.rotate(by: 0.28)
        let slider = CGPath(roundedRect: CGRect(x: -11, y: -10, width: 22, height: 20), cornerWidth: 5, cornerHeight: 5, transform: nil)
        c.addPath(slider)
        c.setFillColor(CGColor(red: 0.72, green: 0.76, blue: 0.82, alpha: 1))
        c.fillPath()
        c.addPath(slider)
        c.setStrokeColor(gray: 0.10, alpha: 0.92)
        c.setLineWidth(2.2)
        c.strokePath()
        let pull = CGPath(roundedRect: CGRect(x: -6, y: -36, width: 12, height: 30), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
        c.addPath(pull)
        c.setFillColor(CGColor(red: 0.78, green: 0.82, blue: 0.88, alpha: 1))
        c.fillPath()
        c.addPath(pull)
        c.setStrokeColor(gray: 0.10, alpha: 0.92)
        c.setLineWidth(2.0)
        c.strokePath()
        c.restoreGState()

        c.restoreGState()
        c.addPath(mask)
        c.setStrokeColor(CGColor(red: 0.010, green: 0.010, blue: 0.016, alpha: 0.94))
        c.setLineWidth(6)
        c.strokePath()
        return c.makeImage()!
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
            colors: [0.24, 0.46, 0.34, 0.56].map { CGColor(red: $0 * 0.93, green: $0 * 0.96, blue: $0 * 1.05, alpha: 1) } as CFArray,
            locations: [0, 0.36, 0.68, 1])!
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
        c.translateBy(x: 2.5, y: -3.5)
        c.addPath(leaf)
        c.setStrokeColor(gray: 1, alpha: 0.52)
        c.setLineWidth(13)
        c.strokePath()
        c.restoreGState()
        c.addPath(leaf)
        c.setStrokeColor(gray: 0.07, alpha: 0.95)
        c.setLineWidth(11.5)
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
        scratch(0, 22, 0.10)
        scratch(-11, 5.5, 0.96)
        scratch(4, 7, 0.34)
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
