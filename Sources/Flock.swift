import Foundation
import simd

struct Inst { var pos: SIMD4<Float>, fwd: SIMD4<Float>, up: SIMD4<Float>, misc: SIMD4<Float> }

/// Where every bird and feather is at time t. World units: the camera image spans y -1...1 at z = 0, the lens is at z = 3.2.
struct Flock {
    struct Bird {
        var start, target, from, exit: SIMD3<Float>
        var delay, dur, size, rate, phase, swirl, spin, leave, speed, seed: Float
    }
    struct Plume {
        var p, v, axis: SIMD3<Float>
        var size, spin, seed, t0: Float
    }
    private(set) var birds: [Bird] = [], plumes: [Plume] = []
    private var retargeted: Float = 99
    static let heart = SIMD3<Float>(0, -0.25, 0)

    init() {
        func r(_ a: Float, _ b: Float) -> Float { .random(in: a...b) }
        birds = (0..<230).map { i in
            let left: Float = i % 2 == 0 ? -1 : 1
            let near = i % 7 == 0
            let a = r(0, 2 * .pi)
            let q = sqrt(r(0, 1))
            let start = near ? SIMD3(left * r(2.0, 3.0), r(-0.6, 1.4), r(0.9, 1.9)) : SIMD3(left * r(2.6, 9), r(-0.4, 4.2), r(-11, -1.5))
            let target = SIMD3(cos(a) * 0.5 * q, -0.25 + sin(a) * 0.75 * q, r(0.02, 0.22))
            let toward = i % 9 == 0
            let out = simd_normalize(
                SIMD3(target.x * 1.7 + r(-0.6, 0.6), (target.y + 0.35) * 1.1 + r(-0.15, 0.95), toward ? r(1.4, 2.4) : r(-1.0, 0.75)))
            return Bird(
                start: start, target: target, from: target, exit: out, delay: near ? r(0.25, 0.9) : r(-0.25, 0.75), dur: r(1.25, 1.75),
                size: r(0.27, 0.42), rate: r(15, 22), phase: r(0, 6.28),
                swirl: r(0.35, 1.15) * left, spin: r(3.4, 6.2), leave: 2.42 + r(0, 0.55), speed: r(0.85, 1.35), seed: r(0, 1))
        }
        plumes = (0..<110).map { i in
            let b = i < 40
            let a = r(0, 2 * .pi)
            return Plume(
                p: SIMD3(r(-0.7, 0.7), r(-0.7, 0.7), r(0, 0.4)),
                v: b
                    ? SIMD3(cos(a) * r(0.2, 0.8), r(-0.1, 0.5), r(-0.3, 0.4))
                    : SIMD3(cos(a) * r(0.5, 1.6), sin(a) * r(0.3, 1.3) + 0.3, r(-0.6, 1.5)),
                axis: simd_normalize(SIMD3(r(-1, 1), r(-1, 1), r(-1, 1))), size: r(0.05, 0.15), spin: r(-5, 5), seed: r(0, 1),
                t0: b ? r(1.3, 2.4) : r(2.5, 3.0))
        }
    }
    mutating func aim(_ pts: [SIMD2<Float>], at t: Float) {
        for i in birds.indices {
            let p = pts.randomElement()!
            birds[i].from = birds[i].target
            birds[i].target = SIMD3(p, birds[i].target.z)
            birds[i].exit = simd_normalize(birds[i].exit + SIMD3(p.x, 0, 0) * 0.35)
        }
        retargeted = t
    }

    private func ease(_ x: Float) -> Float {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
    private func place(_ b: Bird, _ t: Float) -> SIMD3<Float> {
        let goal = simd_mix(b.from, b.target, SIMD3(repeating: ease((t - retargeted) / 0.6)))
        if t < b.leave {
            let x = min(1, max(0, (t - b.delay) / b.dur))
            let u = x * x * (3 - 2 * x) * 0.55 + x * 0.45
            let ring = 4 * u * (1 - u) * b.swirl * 1.15 + (1 - u) * u * u * b.swirl * 2
            let a = b.phase + b.spin * u
            var p = simd_mix(b.start, goal, SIMD3(repeating: u)) + SIMD3(cos(a) * ring, sin(a * 0.8 + 1) * ring * 0.38, sin(a) * ring * 0.8)
            p += SIMD3(sin(t * 9 + b.phase), cos(t * 11 + b.phase * 2), 0) * 0.018 * u
            p.z = min(p.z, 2.1)
            return p
        }
        let v = (t - b.leave) * b.speed
        let d = 0.9 * v + 3.6 * v * v
        return goal + b.exit * d + SIMD3(sin(v * 4 + b.phase), cos(v * 3.3 + b.phase), 0) * 0.13 * min(1, v * 2)
    }

    enum Layer: Int { case back, front, near }
    /// Layer 0 is behind the person, 1 in front, 2 close to the lens (drawn out of focus).
    func birds(_ t: Float, layerTime lt: Float, backwards: Bool = false) -> [[Inst]] {
        var out: [[Inst]] = [[], [], []]
        for b in birds where t > b.delay {
            let p = place(b, t)
            let q = place(b, t + 0.02)
            let z = place(b, lt).z
            let w = (3.2 - p.z) / 3.2
            if p.z > 2.95 || abs(p.x) > 1.78 * w + b.size || abs(p.y) > w + b.size { continue }
            var v = backwards ? p - q : q - p  // always beak first
            let sp = simd_length(v) / 0.02
            v = sp > 0.05 ? v / (sp * 0.02) : SIMD3(1, 0, 0)
            let settled = t < b.leave ? ease((t - b.delay) / b.dur * 3 - 2) : 0
            let face = simd_normalize(SIMD3<Float>(b.swirl > 0 ? -1 : 1, 0.35, 0.25))
            v = simd_normalize(simd_mix(v, face, SIMD3(repeating: settled * 0.85)))
            let r = place(b, t - 0.03)
            let turn = (q - p) / 0.02 - (p - r) / 0.03
            let up = simd_normalize(SIMD3<Float>(0, 1, 0.12) + turn * 0.10)
            let amp = 0.72 + 0.28 * sin(t * 1.7 + b.seed * 9)
            let i = Inst(
                pos: SIMD4(p, b.size * (1 - 0.22 * settled)), fwd: SIMD4(v, t * b.rate + b.phase),
                up: SIMD4(abs(simd_dot(up, v)) > 0.98 ? SIMD3(0, 0, 1) : up, amp), misc: SIMD4(min(1, (t - b.delay) * 6), b.seed, 0, 0))
            out[z > 1.15 ? 2 : z < -0.03 ? 0 : 1].append(i)
        }
        return out
    }
    func feathers(_ t: Float, layerTime lt: Float) -> [[Inst]] {
        var out: [[Inst]] = [[], [], []]
        for f in plumes where t > f.t0 && t < 4.95 {
            func at(_ t: Float) -> SIMD3<Float> {
                let a = t - f.t0
                let k = (1 - exp(-a * 1.5)) / 1.5
                return f.p + f.v * k * 1.6 + SIMD3(sin(a * 2.6 + f.seed * 6) * 0.10, -0.26 * max(0, a - k), 0)
            }
            let p = at(t)
            let a = f.spin * (t - f.t0) + f.seed * 6
            let q = simd_quatf(angle: a, axis: f.axis)
            out[at(lt).z > 1.15 ? 2 : 1].append(
                Inst(
                    pos: SIMD4(p, f.size), fwd: SIMD4(q.act(SIMD3(1, 0, 0)), 0), up: SIMD4(q.act(SIMD3(0, 1, 0)), 0),
                    misc: SIMD4(min(1, (t - f.t0) * 5) * (1 - ease((t - 4.1) / 0.8)), f.seed, 1, 0)))
        }
        return out
    }
}
