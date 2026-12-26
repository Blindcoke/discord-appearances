import CoreImage
import Vision
import simd

/// One hand in "frame heights" (y up), the same space as `Face`.
struct Hand {
    enum Pose { case other, palm, seal }  // open hand; index and middle finger raised together
    var joints: [VNHumanHandPoseObservation.JointName: SIMD2<Float>] = [:]
    var palm = SIMD2<Float>.zero, size: Float = 0, pose = Pose.other

    private static let fingers: [[VNHumanHandPoseObservation.JointName]] = [
        [.indexMCP, .indexPIP, .indexDIP, .indexTip], [.middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.ringMCP, .ringPIP, .ringDIP, .ringTip], [.littleMCP, .littlePIP, .littleDIP, .littleTip],
    ]
    private static let thumb: [VNHumanHandPoseObservation.JointName] = [.thumbCMC, .thumbMP, .thumbIP, .thumbTip]

    init?(_ joints: [VNHumanHandPoseObservation.JointName: SIMD2<Float>]) {
        guard let wrist = joints[.wrist], let index = joints[.indexMCP], let middle = joints[.middleMCP], let little = joints[.littleMCP]
        else { return nil }
        self.joints = joints
        palm = (wrist + index + middle + little) / 4
        // palm length, or its width when the hand points at the camera
        size = max(simd_distance(wrist, middle), simd_distance(index, little) * 1.3)
        guard size > 0.03 else { return nil }
        let up = Hand.fingers.map { straight($0, wrist) }
        let down = Hand.fingers.map { folded($0, wrist) }
        if up.allSatisfy({ $0 }) {
            let spread = simd_distance(joints[.indexTip]!, joints[.littleTip]!) / size
            let thumbOut = joints[.thumbTip].map { simd_distance($0, index) / size > 0.45 } ?? false
            if spread > 0.6, thumbOut { pose = .palm }
        } else if up[0], up[1], down[2], down[3] {
            // together, unlike a peace sign
            let a = simd_normalize(joints[.indexTip]! - joints[.indexMCP]!)
            let b = simd_normalize(joints[.middleTip]! - joints[.middleMCP]!)
            if simd_dot(a, b) > cos(0.24), a.y > 0.6 { pose = .seal }
        }
    }
    private func straight(_ f: [VNHumanHandPoseObservation.JointName], _ wrist: SIMD2<Float>) -> Bool {
        guard let m = joints[f[0]], let p = joints[f[1]], let t = joints[f[3]] else { return false }
        return simd_dot(simd_normalize(t - p), simd_normalize(p - m)) > 0.75
            && simd_distance(t, wrist) > simd_distance(p, wrist) + size * 0.3
    }
    private func folded(_ f: [VNHumanHandPoseObservation.JointName], _ wrist: SIMD2<Float>) -> Bool {
        guard let p = joints[f[1]], let t = joints[f[3]] else { return true }  // hidden behind the hand
        return simd_distance(t, wrist) < simd_distance(p, wrist) + size * 0.2
    }

    struct Bone { var ends: SIMD4<Float>, radius: SIMD4<Float> }
    /// The hand's outline as capsules, so the real hand can be shown in front of the costume.
    var bones: [Bone] {
        var out: [Bone] = []
        func add(_ a: VNHumanHandPoseObservation.JointName, _ b: VNHumanHandPoseObservation.JointName, _ r: Float, _ s: Float) {
            if let p = joints[a], let q = joints[b] {
                out.append(Bone(ends: SIMD4(lowHalf: p, highHalf: q), radius: SIMD4(r * size, s * size, 0, 0)))
            }
        }
        for f in Hand.fingers {
            add(.wrist, f[0], 0.24, 0.17)
            add(f[0], f[1], 0.135, 0.115)
            add(f[1], f[2], 0.115, 0.105)
            add(f[2], f[3], 0.105, 0.09)
        }
        add(.wrist, Hand.thumb[0], 0.24, 0.22)
        add(Hand.thumb[0], Hand.thumb[1], 0.22, 0.15)
        add(Hand.thumb[1], Hand.thumb[2], 0.14, 0.12)
        add(Hand.thumb[2], Hand.thumb[3], 0.12, 0.10)
        add(.indexMCP, .littleMCP, 0.18, 0.17)
        if let w = joints[.wrist], let m = joints[.middleMCP] {  // bare forearm; a sleeve is filtered out by colour
            out.append(Bone(ends: SIMD4(lowHalf: w, highHalf: w + (w - palm) * 2.2), radius: SIMD4(0.27 * size, 0.30 * size, 1, 0)))
            out.append(Bone(ends: SIMD4(lowHalf: w, highHalf: m), radius: SIMD4(0.27 * size, 0.25 * size, 0, 0)))
        }
        return out
    }
}

/// Turns noisy poses into deliberate signs: a pose must be held, and let go before it counts again.
struct SignReader {
    static let hold = 0.4
    private(set) var ball: (at: SIMD2<Float>, size: Float)?  // open palm being held up
    private var last: Double?, sealFor = 0.0, palmFor = 0.0, palmGone = 0.0, armed = true
    private var lastPalm: SIMD2<Float>?

    /// Returns true at the moment the two-finger sign is recognised.
    mutating func read(_ hands: [Hand], face: Face, at now: Double) -> Bool {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        func nearFace(_ h: Hand) -> Bool {
            guard face.confidence > 0.3, let tip = h.joints[.indexTip] else { return true }
            let d = (tip - face.centre) / face.scale
            return abs(d.x) < 3.2 && d.y > -5 && d.y < 3
        }
        let seal = hands.contains { $0.pose == .seal && nearFace($0) }
        sealFor = seal ? sealFor + dt : max(0, sealFor - dt)
        if sealFor == 0 { armed = true }
        sealFor = min(sealFor, SignReader.hold + 0.2)
        let fired = armed && sealFor >= SignReader.hold
        if fired { armed = false }

        // the hand already holding the ball keeps it
        let near = lastPalm ?? .zero
        let open = hands.filter { $0.pose == .palm }.min {
            lastPalm == nil ? $0.size > $1.size : simd_distance($0.palm, near) < simd_distance($1.palm, near)
        }
        if let open {
            let speed = lastPalm.map { simd_distance($0, open.palm) / open.size / Float(max(dt, 0.01)) } ?? 0
            if ball != nil {
                let k = min(1, 0.45 + speed * 0.08)
                ball!.at += (open.palm - ball!.at) * k
                ball!.size += (open.size - ball!.size) * 0.2
            } else {
                palmFor = speed < 2.5 ? palmFor + dt : 0  // a wave is not a fireball
                if palmFor >= SignReader.hold { ball = (open.palm, open.size) }
            }
            lastPalm = open.palm
            palmGone = 0
        } else {
            palmGone += dt
            if palmGone > 0.3 {
                ball = nil
                lastPalm = nil
                palmFor = 0
            }
        }
        return fired
    }
}

final class HandTracker {
    private(set) var hands: [Hand] = []
    private let seq = VNSequenceRequestHandler()
    private let req: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    func reset() { hands = [] }
    func update(_ frame: CIImage) {
        try? seq.perform([req], on: frame)
        hands = (req.results ?? []).compactMap { o in
            guard let p = try? o.recognizedPoints(.all) else { return nil }
            return Hand(
                p.filter { $0.value.confidence > 0.2 }.mapValues { SIMD2(Float($0.x) * Float(W) / Float(H), Float($0.y)) })
        }
    }
}
