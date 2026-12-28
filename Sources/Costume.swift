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
        if kaneki {  // Kaneki Ken: sleek, sharp-layered platinum-white anime haircut with sweeping pointed bangs
            let part: Float = 0.24
            for s in [Float(-1), 1] {
                for i in 0..<104 {  // sleek, masculine layered crown covering the temples/ears cleanly
                    let ph = (-72 + 130 * Float(i) / 103 + rnd(-3, 3)) * Float.pi / 180
                    let k = rnd(1.05, 1.14)
                    let wide: Float = r.x * k * 1.04 * (0.78 + 0.22 * cos(ph))
                    let tall: Float = r.y * k * cos(ph)
                    let deep: Float = r.z * k * sin(ph)
                    let overlap = rnd(0.08, 0.22)
                    var p: [SIMD3<Float>] = []
                    for th in stride(from: Float(0), through: 88, by: 14) {
                        let a: Float = th * .pi / 180
                        let x0 = s * (wide * sin(a) - (th < 5 ? overlap : 0)) + part * cos(a) * cos(a)
                        p.append(c + SIMD3<Float>(x0, tall * cos(a), deep))
                    }
                    let ear = abs(p.last!.x)
                    let z = p.last!.z
                    if ph > 0.14 {  // sharp layered cheek/temple locks hugging the face cleanly over the ears
                        p.append(SIMD3(s * ear * rnd(0.92, 1.00), rnd(-0.55, -0.25), z + 0.16))
                        p.append(SIMD3(s * ear * rnd(0.76, 0.90), rnd(-1.24, -0.78), z + 0.24))
                    } else {  // sharp spiky nape tufts behind the ears/jaw
                        p.append(SIMD3(s * ear * rnd(0.90, 1.02), rnd(-0.82, -0.45), z * 0.62 - 0.55))
                        p.append(SIMD3(s * rnd(0.58, 0.98), rnd(-1.60, -1.08), z * 0.45 - 0.95))
                    }
                    lock(p, rnd(0.20, 0.30), shade: rnd(0.84, 1.16), hairs: 14, taper: 0.88)
                }
                for i in 0..<15 {  // razor-tapered cheek sideburns framing the mask edges
                    let j = Float(i) / 14
                    let d = rnd(-0.05, 0.05)
                    let tipY = rnd(-1.32, -0.70)
                    let x: [Float] = [
                        part * 0.5 + s * (0.12 + 0.18 * j), s * (0.78 + 0.18 * j) + d, s * (1.16 + 0.08 * j) + d,
                        s * (1.10 + 0.02 * j) + d, s * (0.88 + 0.06 * j) + d,
                    ]
                    let y: [Float] = [2.04 - 0.10 * j, 1.58 - 0.10 * j, 0.68 + d, -0.18 + d, tipY]
                    let z: [Float] = [-0.52 + 0.34 * j, -0.08 + 0.22 * j, 0.16 + 0.16 * j, 0.28 + 0.12 * j, 0.30 + rnd(-0.04, 0.06)]
                    lock((0..<5).map { SIMD3<Float>(x[$0], y[$0], z[$0]) }, rnd(0.15, 0.24), shade: rnd(0.88, 1.18), hairs: 18, taper: 0.94)
                }
            }
            // Full sculpted upper hairline underlayer so no awkward flat forehead seam ever shows
            for i in 0..<24 {
                let f = Float(i) / 23
                let xEnd = -1.12 + f * 2.24
                let sweep: Float = xEnd < 0.22 ? -0.24 : 0.26
                let px: [Float] = [part + (xEnd - part) * 0.08, xEnd * 0.55 + part * 0.45, xEnd * 0.85 + sweep * 0.35, xEnd + sweep]
                let py: [Float] = [2.06, 1.72, 1.24, 0.68 + rnd(-0.10, 0.12)]
                let zF: Float = 0.42 - 0.14 * min(1, abs(xEnd) / 1.15)
                let pz: [Float] = [-0.55, -0.05, 0.28, zF]
                lock((0..<4).map { SIMD3<Float>(px[$0], py[$0], pz[$0]) }, 0.30, shade: 1.05, hairs: 12, taper: 0.85)
            }
            // Iconic asymmetrical sweeping Kaneki anime bangs: sharp V-pointed locks sweeping diagonally across the right eyepatch and framing the left kakugan
            let bangs: [(x0: Float, x1: Float, tipY: Float, w: Float)] = [
                (-1.02, -1.18, -0.05, 0.24), (-0.84, -1.04, 0.10, 0.26), (-0.64, -0.88, 0.04, 0.28), (-0.42, -0.72, 0.12, 0.30),
                (-0.22, -0.54, 0.02, 0.30), (-0.06, -0.34, 0.16, 0.29), (0.08, -0.18, 0.12, 0.28), (0.20, -0.02, 0.24, 0.26),
                (0.28, 0.14, 0.32, 0.24), (0.36, 0.46, 0.48, 0.25), (0.48, 0.72, 0.44, 0.27), (0.62, 0.92, 0.32, 0.28),
                (0.76, 1.08, 0.14, 0.27), (0.90, 1.18, -0.04, 0.25),
            ]
            for (idx, b) in bangs.enumerated() {
                for layer in 0..<2 {
                    let j = Float(layer) * 0.04 + rnd(-0.03, 0.03)
                    let xEnd = b.x1 + j
                    let tipY = b.tipY + Float(layer) * 0.14 + rnd(-0.04, 0.04)
                    let zF: Float = 0.46 - 0.14 * min(1, abs(xEnd) / 1.18) + Float(layer) * 0.04
                    let px: [Float] = [
                        part + (b.x0 - part) * 0.12,
                        part + (b.x0 - part) * 0.52,
                        (b.x0 + xEnd) * 0.50,
                        xEnd * 0.94 + b.x0 * 0.06,
                        xEnd,
                    ]
                    let py: [Float] = [2.06 + Float(layer) * 0.02, 1.80, 1.28 + rnd(-0.05, 0.05), (1.16 + tipY) * 0.52, tipY]
                    let pz: [Float] = [-0.58, -0.10, 0.30, zF + 0.05, zF + 0.08]
                    lock(
                        (0..<5).map { SIMD3<Float>(px[$0], py[$0], pz[$0]) }, b.w * (layer == 0 ? 1.0 : 0.80),
                        shade: rnd(0.92, 1.20), hairs: idx % 2 == 0 ? 22 : 18, taper: 0.94)
                }
            }
            return (o, fine)
        }
        // Itachi Uchiha: sleek, glossy raven-black anime hair with tight sculpted crown and razor-tapered face-framing bangs
        for s in [Float(-1), 1] {
            for i in 0..<112 {  // sleek crown hugging the skull cleanly, covering the ears and swept back into Itachi's low tie
                let ph = (-74 + 126 * Float(i) / 111 + rnd(-2, 2)) * Float.pi / 180
                let k = rnd(1.04, 1.12)
                var p: [SIMD3<Float>] = []
                let wide: Float = r.x * k * 1.045 * (0.76 + 0.24 * cos(ph))
                let tall: Float = r.y * k * cos(ph)
                let deep: Float = r.z * k * sin(ph)
                let part = rnd(0.02, 0.14)
                for th in stride(from: Float(0), through: 90, by: 15) {
                    let a: Float = th * .pi / 180
                    p.append(c + SIMD3<Float>(s * (wide * sin(a) - (th < 5 ? part : 0)), tall * cos(a), deep))
                }
                if ph > 0.24 {
                    let ear = abs(p.last!.x)
                    p.append(SIMD3(s * ear * rnd(0.88, 0.96), rnd(-0.68, -0.42), p.last!.z + 0.12))
                    p.append(SIMD3(s * rnd(0.92, 1.14), rnd(-1.72, -1.25), p.last!.z + 0.14))
                } else {
                    p.append(SIMD3(s * abs(p.last!.x) * rnd(0.84, 0.93), -0.75, p.last!.z * 0.5 - 1.0))
                    p.append(SIMD3(s * rnd(0.42, 0.76), -1.88, -1.85))
                }
                lock(p, rnd(0.17, 0.26), shade: rnd(0.70, 1.05), hairs: 16, taper: 0.82)
            }
            for i in 0..<24 {  // sleek, razor-tapered face-framing bangs hugging the cheekbones and curving inward by the jaw
                let j = Float(i) / 23
                let d = rnd(-0.04, 0.04)
                let x: [Float] = [
                    -0.02, 0.44 + d, 0.94 - 0.10 * j + d, 1.14 - 0.16 * j + d, 1.12 - 0.22 * j + d, 0.96 - 0.24 * j + rnd(-0.08, 0.08),
                ]
                let y: [Float] = [1.96 - 0.14 * j, 1.72 - 0.08 * j + d, 1.18 + d, 0.34, -0.68, rnd(-2.05, -1.38)]
                let z: [Float] = [-0.90 + 0.58 * j, -0.34 + 0.24 * j, -0.06 + 0.22 * j, 0.06 + 0.20 * j, 0.14 + 0.16 * j, 0.24]
                lock((0..<6).map { SIMD3<Float>(s * x[$0], y[$0], z[$0]) }, rnd(0.11, 0.20), shade: rnd(0.85, 1.22), hairs: 34, taper: 0.94)
            }
            for i in 0..<5 {  // sharp pointed central bangs grazing the top of the headband (classic Itachi detail)
                let j = Float(i) / 4
                let x0 = 0.04 + 0.14 * j
                let px: [Float] = [0.0, x0 * 0.65, x0 * 1.15, x0 * 1.35 + rnd(-0.04, 0.04)]
                let py: [Float] = [1.98, 1.70, 1.24, rnd(0.76, 1.02)]
                let pz: [Float] = [-0.65, -0.18, 0.24, 0.44]
                lock((0..<4).map { SIMD3<Float>(s * px[$0], py[$0], pz[$0]) }, 0.12, shade: 0.95, hairs: 14, taper: 0.96)
            }
            for i in 0..<8 {  // delicate tapered wisps across the temples and cheeks
                let d = rnd(-0.05, 0.05)
                let x = 0.72 + 0.04 * Float(i)
                let px: [Float] = [-0.02, 0.40 + d, x - 0.05 + d, x + 0.08, x + 0.09 + d, x + rnd(-0.10, 0.04)]
                let py: [Float] = [1.84, 1.60 + d, 1.12, 0.32, -0.50, rnd(-1.55, -0.80)]
                let pz: [Float] = [-0.42, -0.10, 0.16, 0.30, 0.32, 0.28]
                lock((0..<6).map { SIMD3<Float>(s * px[$0], py[$0], pz[$0]) }, rnd(0.05, 0.09), shade: 0, hairs: 11, taper: 0.92)
            }
        }
        return (o, fine)
    }
    /// Kaneki's contoured 3D leather mask + right-eye eyepatch surface, sculpted for a sharp V-tapered jawline.
    static func ghoulMask() -> [Vtx] {
        func pos(_ u: Float, _ v: Float) -> SIMD3<Float> {
            let a = (u - 0.5) * 3.0
            let y = -1.86 + v * 2.42
            let h = (y - c.y) / r.y
            let ell = sqrt(max(0.0, 1 - h * h))
            let tJaw = min(1, max(0, (-y - 0.25) / 1.55))
            // Sleek V-tapered jawline contour (slims the jaw cleanly instead of puffing out)
            let rx = max(r.x * ell * 1.055, 1.24 * (1 - 0.50 * pow(tJaw, 1.48)))
            let rz = max(r.z * ell * 1.055, 1.58 * (1 - 0.22 * pow(tJaw, 1.45)))
            let nose: Float = 0.17 * exp(-pow(a / 0.20, 2)) * exp(-pow((y + 0.48) / 0.32, 2))
            let patch: Float = 0.042 * exp(-pow((a + 0.42) / 0.28, 2)) * exp(-pow((y + 0.02) / 0.22, 2))
            let chin: Float = 0.08 * exp(-pow(a / 0.36, 2)) * exp(-pow((y + 1.54) / 0.28, 2))
            return SIMD3(rx * sin(a), y, c.z + (rz + nose + patch + chin) * cos(a))
        }
        let nu = 28
        let nv = 20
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

    /// Kaneki's sleek matte-black leather ghoul mask: angled low-profile eyepatch, sculpted V-jaw seams, and menacing narrow zipper grin.
    static func maskImage() -> CGImage {
        let w = 1024
        let h = 768
        let c = context(w, h)
        var g = SplitMix(seed: 23)

        // Mask silhouette: sharp sculpted lower face + low-profile angled eyepatch under the right eyebrow, leaving left kakugan wide open
        let mask = CGMutablePath()
        mask.move(to: CGPoint(x: 34, y: 472))
        mask.addQuadCurve(to: CGPoint(x: 248, y: 492), control: CGPoint(x: 138, y: 486))
        // Sleek angled eyepatch (right eye center x ~ 371, y ~ 590) with slim temple strap — leaves right eyebrow visible above!
        mask.addLine(to: CGPoint(x: 256, y: 558))
        mask.addQuadCurve(to: CGPoint(x: 42, y: 632), control: CGPoint(x: 150, y: 600))
        mask.addLine(to: CGPoint(x: 46, y: 666))
        mask.addQuadCurve(to: CGPoint(x: 274, y: 626), control: CGPoint(x: 160, y: 652))
        // Sleek angled top edge of the eyepatch hugging just beneath the right eyebrow
        mask.addCurve(
            to: CGPoint(x: 472, y: 608), control1: CGPoint(x: 326, y: 672), control2: CGPoint(x: 428, y: 664))
        // Sharp diagonal swoop over the nose bridge, curving sleekly beneath the left kakugan eye (center x = 653, y = 590)
        mask.addCurve(
            to: CGPoint(x: 544, y: 512), control1: CGPoint(x: 496, y: 562), control2: CGPoint(x: 514, y: 530))
        mask.addCurve(
            to: CGPoint(x: 758, y: 492), control1: CGPoint(x: 608, y: 470), control2: CGPoint(x: 696, y: 468))
        mask.addQuadCurve(to: CGPoint(x: 990, y: 474), control: CGPoint(x: 875, y: 510))
        mask.addLine(to: CGPoint(x: 984, y: 224))
        // Sharp V-tapered jawline and chin contour
        mask.addCurve(
            to: CGPoint(x: 512, y: 42), control1: CGPoint(x: 865, y: 152), control2: CGPoint(x: 652, y: 48))
        mask.addCurve(
            to: CGPoint(x: 40, y: 224), control1: CGPoint(x: 372, y: 48), control2: CGPoint(x: 159, y: 152))
        mask.closeSubpath()

        c.saveGState()
        c.addPath(mask)
        c.clip()

        // Rich matte-carbon black leather shading
        let leather = CGGradient(
            colorsSpace: rgb,
            colors: [
                CGColor(red: 0.022, green: 0.022, blue: 0.028, alpha: 1),
                CGColor(red: 0.062, green: 0.062, blue: 0.072, alpha: 1),
                CGColor(red: 0.032, green: 0.032, blue: 0.040, alpha: 1),
            ] as CFArray,
            locations: [0, 0.56, 1])!
        c.drawLinearGradient(leather, start: CGPoint(x: 512, y: 38), end: CGPoint(x: 512, y: 675), options: [])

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
        softSpot(512, 430, 62, 105, 0.24, 0.36)  // sharp nose-bridge highlight
        softSpot(368, 582, 92, 62, 0.22, 0.32)  // eyepatch contour highlight
        softSpot(320, 392, 110, 68, 0.15, 0.20)  // right cheekbone
        softSpot(704, 392, 110, 68, 0.15, 0.20)  // left cheekbone
        softSpot(512, 132, 95, 58, 0.17, 0.24)  // sharp chin ridge
        softSpot(512, 286, 235, 62, 0.0, 0.72)  // deep shadow recess around the zipper mouth

        // Fine leather grain
        for _ in 0..<4200 {
            let x = Double.random(in: 30...994, using: &g)
            let y = Double.random(in: 40...672, using: &g)
            let s = Double.random(in: 1.8...4.6, using: &g)
            c.setFillColor(gray: Bool.random(using: &g) ? 0.19 : 0.0, alpha: .random(in: 0.03...0.09, using: &g))
            c.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s * 0.85))
        }

        // Crisp tailored panel seams & subtle dark stitching
        func stitch(_ path: CGPath, width: Double = 2.4) {
            c.saveGState()
            c.addPath(path)
            c.setStrokeColor(gray: 0.0, alpha: 0.70)
            c.setLineWidth(width + 3)
            c.strokePath()
            c.addPath(path)
            c.setStrokeColor(gray: 0.22, alpha: 0.65)
            c.setLineWidth(width)
            c.setLineDash(phase: 0, lengths: [8, 8])
            c.strokePath()
            c.restoreGState()
        }
        let centerSeam = CGMutablePath()
        centerSeam.move(to: CGPoint(x: 512, y: 536))
        centerSeam.addLine(to: CGPoint(x: 512, y: 342))
        centerSeam.move(to: CGPoint(x: 512, y: 228))
        centerSeam.addLine(to: CGPoint(x: 512, y: 46))
        stitch(centerSeam, width: 2.2)

        // Sleek contoured eyepatch border
        let patchRim = CGMutablePath()
        patchRim.addEllipse(in: CGRect(x: 266, y: 514, width: 200, height: 138))
        c.saveGState()
        c.addPath(patchRim)
        c.setStrokeColor(gray: 0.008, alpha: 0.88)
        c.setLineWidth(11)
        c.strokePath()
        c.restoreGState()
        stitch(patchRim, width: 2.2)

        // Sleek angled cheek panel seams tapering toward the V-chin
        for sgn in [-1.0, 1.0] {
            let cheek = CGMutablePath()
            cheek.move(to: CGPoint(x: 512 + sgn * 255, y: 488))
            cheek.addQuadCurve(to: CGPoint(x: 512 + sgn * 210, y: 108), control: CGPoint(x: 512 + sgn * 242, y: 300))
            stitch(cheek, width: 2.1)
        }

        // Subtle brushed dark-gunmetal rivets (sleek, understated — not giant cartoon polka dots)
        func rivet(_ x: Double, _ y: Double, _ r: Double) {
            c.setFillColor(gray: 0.0, alpha: 0.88)
            c.fillEllipse(in: CGRect(x: x - r * 1.2, y: y - r * 1.25, width: r * 2.4, height: r * 2.4))
            let metal = CGGradient(
                colorsSpace: rgb,
                colors: [
                    CGColor(red: 0.62, green: 0.65, blue: 0.70, alpha: 1),
                    CGColor(red: 0.24, green: 0.26, blue: 0.30, alpha: 1),
                ] as CFArray, locations: [0, 1])!
            c.saveGState()
            c.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            c.clip()
            c.drawRadialGradient(
                metal, startCenter: CGPoint(x: x - r * 0.3, y: y + r * 0.35), startRadius: 0, endCenter: CGPoint(x: x, y: y),
                endRadius: r * 1.1, options: [])
            c.restoreGState()
            c.setFillColor(gray: 0.95, alpha: 0.65)
            c.fillEllipse(in: CGRect(x: x - r * 0.42, y: y + r * 0.14, width: r * 0.48, height: r * 0.36))
        }
        rivet(222, 608, 8.5)  // sleek temple strap stud
        rivet(214, 212, 12.5)  // subtle right side bolt
        rivet(810, 212, 12.5)  // subtle left side bolt

        // ---- Menacing, realistically proportioned grinning teeth & fine metallic zipper (centered at x = 512, y = 286) ----
        func smileY(_ x: Double) -> Double {
            let dx = (x - 512.0) / 215.0
            return 282.0 + 40.0 * dx * dx
        }
        func halfOpen(_ x: Double) -> Double {
            let dx = (x - 512.0) / 172.0
            return abs(dx) >= 1.0 ? 0.0 : 33.0 * pow(max(0.0, 1.0 - dx * dx), 0.76)
        }

        let grin = CGMutablePath()
        for i in 0...60 {
            let x = 340.0 + Double(i) * (344.0 / 60.0)
            let p = CGPoint(x: x, y: smileY(x) + halfOpen(x))
            if i == 0 { grin.move(to: p) } else { grin.addLine(to: p) }
        }
        for i in (0...60).reversed() {
            let x = 340.0 + Double(i) * (344.0 / 60.0)
            grin.addLine(to: CGPoint(x: x, y: smileY(x) - halfOpen(x)))
        }
        grin.closeSubpath()

        c.saveGState()
        c.addPath(grin)
        c.clip()
        c.setFillColor(CGColor(red: 0.02, green: 0.004, blue: 0.008, alpha: 1))
        c.fill(CGRect(x: 332, y: 230, width: 360, height: 130))

        // 12 slimmer, realistically scaled sculpted clenched teeth nestled deep in shadow
        let toothCount = 12
        let leftX = 346.0
        let rightX = 678.0
        let stepX = (rightX - leftX) / Double(toothCount)
        for row in [1.0, -1.0] {
            for i in 0..<toothCount {
                let x0 = leftX + Double(i) * stepX + 1.4
                let x1 = leftX + Double(i + 1) * stepX - 1.4
                let xm = (x0 + x1) * 0.5
                let wT = x1 - x0
                let midY = smileY(xm)
                let open = max(10.0, halfOpen(xm) + 6.0)
                let gumY = midY + row * open
                let biteY = midY + row * 1.4
                let inset = wT * 0.13
                let tooth = CGMutablePath()
                tooth.move(to: CGPoint(x: x0 + inset * 0.4, y: gumY))
                tooth.addLine(to: CGPoint(x: x1 - inset * 0.4, y: gumY))
                tooth.addQuadCurve(
                    to: CGPoint(x: x1 - inset, y: biteY), control: CGPoint(x: x1 + 0.8, y: (gumY + biteY) * 0.5))
                tooth.addLine(to: CGPoint(x: x0 + inset, y: biteY))
                tooth.addQuadCurve(
                    to: CGPoint(x: x0 + inset * 0.4, y: gumY), control: CGPoint(x: x0 - 0.8, y: (gumY + biteY) * 0.5))
                tooth.closeSubpath()

                let sideShade = 1.0 - 0.34 * pow((xm - 512.0) / 172.0, 2)
                c.saveGState()
                c.addPath(tooth)
                c.clip()
                let tg = CGGradient(
                    colorsSpace: rgb,
                    colors: [
                        CGColor(red: 0.34 * sideShade, green: 0.14 * sideShade, blue: 0.15 * sideShade, alpha: 1),
                        CGColor(red: 0.82 * sideShade, green: 0.79 * sideShade, blue: 0.73 * sideShade, alpha: 1),
                        CGColor(red: 0.90 * sideShade, green: 0.88 * sideShade, blue: 0.81 * sideShade, alpha: 1),
                    ] as CFArray, locations: [0, 0.38, 1])!
                c.drawLinearGradient(
                    tg, start: CGPoint(x: xm, y: gumY), end: CGPoint(x: xm, y: biteY), options: [])
                c.restoreGState()
                c.addPath(tooth)
                c.setStrokeColor(CGColor(red: 0.05, green: 0.015, blue: 0.02, alpha: 0.95))
                c.setLineWidth(2.6)
                c.strokePath()
            }
        }
        let biteLine = CGMutablePath()
        for i in 0...40 {
            let x = leftX + Double(i) * (rightX - leftX) / 40.0
            let pt = CGPoint(x: x, y: smileY(x))
            if i == 0 { biteLine.move(to: pt) } else { biteLine.addLine(to: pt) }
        }
        c.addPath(biteLine)
        c.setStrokeColor(CGColor(red: 0.02, green: 0.006, blue: 0.01, alpha: 0.94))
        c.setLineWidth(3.6)
        c.strokePath()
        c.addPath(grin)
        c.setStrokeColor(CGColor(red: 0.015, green: 0.004, blue: 0.008, alpha: 0.90))
        c.setLineWidth(12)
        c.strokePath()
        c.restoreGState()

        // Sleek, fine metallic silver zipper framing the grin
        let zipTape = CGMutablePath()
        zipTape.move(to: CGPoint(x: 286, y: smileY(286)))
        for i in 0...50 {
            let x = 286.0 + Double(i) * (452.0 / 50.0)
            zipTape.addLine(to: CGPoint(x: x, y: smileY(x) + halfOpen(x)))
        }
        for i in (0...50).reversed() {
            let x = 286.0 + Double(i) * (452.0 / 50.0)
            zipTape.addLine(to: CGPoint(x: x, y: smileY(x) - halfOpen(x)))
        }
        zipTape.closeSubpath()
        c.addPath(zipTape)
        c.setStrokeColor(CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1))
        c.setLineWidth(18)
        c.strokePath()

        func drawZipTooth(_ x: Double, _ y: Double, _ angle: Double, _ dir: Double) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: angle)
            let rect = CGRect(x: -3.2, y: dir > 0 ? -1.0 : -8.5, width: 6.4, height: 9.5)
            c.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 0.95))
            c.fill(rect.insetBy(dx: -1.1, dy: -1.1))
            c.setFillColor(CGColor(red: 0.72, green: 0.75, blue: 0.80, alpha: 1))
            c.fill(rect)
            c.setFillColor(CGColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 0.80))
            c.fill(CGRect(x: rect.minX + 1.0, y: rect.maxY - 2.6, width: rect.width - 2.0, height: 2.0))
            c.restoreGState()
        }
        for i in 0..<52 {
            let x = 294.0 + Double(i) * (436.0 / 51.0)
            let dy = (smileY(x + 2) - smileY(x - 2)) / 4.0
            let open = halfOpen(x)
            if open > 2.0 {
                let dOpen = (halfOpen(x + 2) - halfOpen(x - 2)) / 4.0
                drawZipTooth(x, smileY(x) + open + 1.5, atan2(dy + dOpen, 1), 1)
                drawZipTooth(x, smileY(x) - open - 1.5, atan2(dy - dOpen, 1), -1)
            } else {
                drawZipTooth(x, smileY(x) + (i % 2 == 0 ? 2.6 : -2.6), atan2(dy, 1), i % 2 == 0 ? 1 : -1)
            }
        }
        // Sleek metallic zipper slider & pull tab
        c.saveGState()
        c.translateBy(x: 734, y: smileY(734))
        c.rotate(by: 0.28)
        let slider = CGPath(roundedRect: CGRect(x: -10, y: -9, width: 20, height: 18), cornerWidth: 5, cornerHeight: 5, transform: nil)
        c.addPath(slider)
        c.setFillColor(CGColor(red: 0.68, green: 0.71, blue: 0.77, alpha: 1))
        c.fillPath()
        c.addPath(slider)
        c.setStrokeColor(gray: 0.12, alpha: 0.9)
        c.setLineWidth(2.0)
        c.strokePath()
        let pull = CGPath(roundedRect: CGRect(x: -5.5, y: -32, width: 11, height: 26), cornerWidth: 4, cornerHeight: 4, transform: nil)
        c.addPath(pull)
        c.setFillColor(CGColor(red: 0.74, green: 0.77, blue: 0.83, alpha: 1))
        c.fillPath()
        c.addPath(pull)
        c.setStrokeColor(gray: 0.12, alpha: 0.9)
        c.setLineWidth(1.8)
        c.strokePath()
        c.restoreGState()

        c.restoreGState()
        c.addPath(mask)
        c.setStrokeColor(CGColor(red: 0.012, green: 0.012, blue: 0.018, alpha: 0.92))
        c.setLineWidth(5)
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
            colors: [0.36, 0.56, 0.44, 0.66].map { CGColor(red: $0 * 0.94, green: $0 * 0.97, blue: $0 * 1.04, alpha: 1) } as CFArray,
            locations: [0, 0.38, 0.68, 1])!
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
