import Foundation
import simd

struct Vtx {
    var pos: SIMD4<Float>  // xyz, part: 0 body, 1 feather, 2 beak, 3 eye
    var nrm: SIMD4<Float>  // xyz, wing side (-1, 0, 1)
    var uv: SIMD4<Float>
}  // u along feather, v across (-1...1), random, tone

/// A crow with separate feathers. Faces +x, up is +y, wings along +-z, about one unit long.
enum CrowMesh {
    static func feather(
        _ root: SIMD3<Float>, _ dir: SIMD3<Float>, _ len: Float, _ width: Float, droop: Float, side: Float, tone: Float, rnd: Float,
        segs: Int = 4
    ) -> [Vtx] {
        let d = simd_normalize(dir)
        let across = simd_normalize(simd_cross(SIMD3(0, 1, 0), d))
        func p(_ i: Int, _ v: Float) -> Vtx {
            let u = Float(i) / Float(segs)
            var q = root + d * (len * u) + across * (v * width * 0.5)
            q.y -= droop * u * u + abs(v) * width * 0.08
            let n = simd_normalize(SIMD3<Float>(0, 1, 0) + d * (droop * 2 * u / len) + across * (v * 0.35))
            return Vtx(pos: SIMD4(q, 1), nrm: SIMD4(n, side), uv: SIMD4(u, v, rnd, tone))
        }
        var o: [Vtx] = []
        for i in 0..<segs {
            let a = p(i, -1)
            let b = p(i, 1)
            let c = p(i + 1, -1)
            let e = p(i + 1, 1)
            o += [a, b, c, c, b, e]
        }
        return o
    }

    static func build() -> [Vtx] {
        var o: [Vtx] = []
        // body: rings of (x, centre y, half height, half width)
        let r: [(Float, Float, Float, Float)] = [
            (0.58, 0.030, 0.002, 0.002), (0.52, 0.042, 0.014, 0.011), (0.46, 0.052, 0.024, 0.018), (0.415, 0.058, 0.032, 0.026),
            (0.40, 0.060, 0.050, 0.042), (0.35, 0.070, 0.068, 0.056), (0.28, 0.066, 0.072, 0.062), (0.20, 0.042, 0.084, 0.076),
            (0.07, 0.012, 0.108, 0.102),
            (-0.08, 0.000, 0.104, 0.100), (-0.22, 0.004, 0.078, 0.078), (-0.34, 0.012, 0.046, 0.052), (-0.46, 0.018, 0.010, 0.022),
        ]
        let seg = 14
        func ring(_ i: Int, _ j: Int) -> Vtx {
            let a = Float(j) / Float(seg) * 2 * .pi
            let q = r[i]
            let h = r[max(0, i - 1)]
            let k = r[min(r.count - 1, i + 1)]
            let slope = (h.2 - k.2) / max(0.01, h.0 - k.0)
            return Vtx(
                pos: SIMD4(q.0, q.1 + sin(a) * q.2, cos(a) * q.3, i <= 3 ? 2 : 0),
                nrm: SIMD4(simd_normalize(SIMD3(-slope, sin(a), cos(a))), 0), uv: SIMD4(q.0, a, 0.5, 0))
        }
        for i in 0..<(r.count - 1) {
            for j in 0..<seg {
                let a = ring(i, j)
                let b = ring(i, j + 1)
                let c = ring(i + 1, j)
                let e = ring(i + 1, j + 1)
                o += [a, b, c, c, b, e]
            }
        }
        for s in [Float(-1), 1] {  // eyes: small domes
            let c = SIMD3<Float>(0.375, 0.082, 0.047 * s)
            let n = 8
            for j in 0..<n {
                func e(_ k: Int) -> Vtx {
                    let a = Float(k) / Float(n) * 2 * .pi
                    return Vtx(pos: SIMD4(c + SIMD3(cos(a), sin(a), 0) * 0.013, 3), nrm: SIMD4(cos(a) * 0.6, sin(a) * 0.6, s, 0), uv: .zero)
                }
                o += [Vtx(pos: SIMD4(c + SIMD3(0, 0, 0.008 * s), 3), nrm: SIMD4(0, 0, s, 0), uv: .zero), e(j), e(j + 1)]
            }
        }
        var rng = SystemRandomNumberGenerator()
        func rnd(_ a: Float = 0, _ b: Float = 1) -> Float { Float.random(in: a...b, using: &rng) }
        for s in [Float(-1), 1] {
            func lead(_ z: Float) -> Float { z < 0.22 ? 0.12 + z * 0.25 : z < 0.46 ? 0.175 : 0.175 - (z - 0.46) * 0.55 }
            for k in 0..<10 {  // primaries fan out like fingers
                let f = Float(k) / 9
                let a = (10 + 68 * f) * Float.pi / 180
                let z = 0.45 + 0.17 * f
                let len: Float = 0.40 + 0.20 * sin(f * 2.4)
                o += feather(
                    SIMD3(lead(z) - 0.03, 0.004 * f, z * s), SIMD3(-cos(a), 0, sin(a) * s), len + rnd(-0.012, 0.012), 0.082 - 0.022 * f,
                    droop: -0.03 - 0.05 * f, side: s, tone: 0.1 * f, rnd: rnd(), segs: 6)
            }
            for k in 0..<11 {
                let f = Float(k) / 10
                let z = 0.04 + 0.42 * f
                o += feather(
                    SIMD3(lead(z) - 0.05, 0.003 * f, z * s), SIMD3(-1, 0, (0.02 + 0.16 * f) * s), 0.33 + 0.04 * f + rnd(-0.01, 0.01), 0.078,
                    droop: 0.035, side: s, tone: 0.05, rnd: rnd())
            }
            for (row, (n, len, off)) in [(13, Float(0.21), Float(0.03)), (15, 0.13, 0.012), (17, 0.07, -0.006)].enumerated() {
                for k in 0..<n {
                    let f = Float(k) / Float(n - 1)
                    let z = 0.02 + 0.60 * f
                    o += feather(
                        SIMD3(lead(z) - off, 0.012 + 0.007 * Float(row), z * s), SIMD3(-1, 0, (0.05 + 0.5 * f * f) * s), len, 0.075,
                        droop: 0.018, side: s, tone: 0.12 + 0.07 * Float(row), rnd: rnd(), segs: 3)
                }
            }
        }
        for k in -4...4 {
            let f = Float(k) / 4
            o += feather(
                SIMD3(-0.34, 0.016 - 0.004 * abs(f), 0.028 * f), SIMD3(-1, 0, 0.36 * f), 0.29 - 0.035 * abs(f), 0.072, droop: 0.01, side: 0,
                tone: 0.05, rnd: rnd())
        }
        return o
    }
    static func looseFeather() -> [Vtx] {
        feather(SIMD3(-0.5, 0, 0), SIMD3(1, 0, 0), 1, 0.19, droop: 0.16, side: 0, tone: 0.2, rnd: 0.4, segs: 8)
    }
}
