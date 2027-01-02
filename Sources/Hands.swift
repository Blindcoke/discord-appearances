import CoreImage
import Vision
import simd

/// One hand in "frame heights" (y up), the same space as `Face`.
struct Hand {
    /// Open palm; two fingers together (Itachi); three fingers up (Kagune); thumb pressing bent index finger (Kaneki knuckle crack).
    enum Pose { case other, palm, seal, kagune, crack }
    var joints: [VNHumanHandPoseObservation.JointName: SIMD2<Float>] = [:]
    var palm = SIMD2<Float>.zero, size: Float = 0, pose = Pose.other, fist = false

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
        fist = up.filter { $0 }.count <= 1  // one finger is often misread when a fist faces the camera
        if up.allSatisfy({ $0 }) {
            let spread = simd_distance(joints[.indexTip]!, joints[.littleTip]!) / size
            let thumbOut = joints[.thumbTip].map { simd_distance($0, index) / size > 0.45 } ?? false
            if spread > 0.6, thumbOut { pose = .palm }
        } else if up[0], up[1], up[2], !up[3] {
            let a = simd_normalize(joints[.indexTip]! - joints[.indexMCP]!)
            if a.y > 0.45 { pose = .kagune }
        } else if up[0], up[1], down[2], down[3] {
            // together, unlike a peace sign
            let a = simd_normalize(joints[.indexTip]! - joints[.indexMCP]!)
            let b = simd_normalize(joints[.middleTip]! - joints[.middleMCP]!)
            if simd_dot(a, b) > cos(0.24), a.y > 0.6 { pose = .seal }
        } else if !up[0], let thumbTip = joints[.thumbTip] {
            // Kaneki one-handed finger crack: thumb pressing against the bent index finger while other fingers stay open
            let othersUp = (up[1] ? 1 : 0) + (up[2] ? 1 : 0) + (up[3] ? 1 : 0)
            let targets = [joints[.indexPIP], joints[.indexDIP], joints[.indexTip]].compactMap { $0 }
            let pressing = targets.contains { simd_distance(thumbTip, $0) < size * 0.44 }
            if othersUp >= 2, pressing { pose = .crack }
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

    /// Wrist to fingertip, for drawing what the tracker sees.
    static let chains = ([thumb] + fingers).map { [.wrist] + $0 }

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
    enum Sign { case seal, crack, kagune, cry }
    static let hold = 0.4
    private(set) var ball: (at: SIMD2<Float>, size: Float)?  // open palm being held up
    private var last: Double?, palmFor = 0.0, palmGone = 0.0
    private var held: [Sign: Double] = [:], armed: [Sign: Bool] = [.seal: true, .crack: true, .kagune: true]
    private var lastPalm: SIMD2<Float>?
    private var fists = SIMD2<Double>.zero, fistsArmed = true  // seconds each eye has been covered
    private var lastFace: (face: Face, at: Double)?  // hands can hide the face from the tracker

    /// Crying: a fist on each eye at the same time. Each side counts on its own, so losing one hand for a moment is forgiven.
    private mutating func crying(_ hands: [Hand], _ now: Double, _ dt: Double) -> Bool {
        var seen = [false, false]
        if let (face, at) = lastFace, now - at < 10 {  // fists hide the face, so use where it last was
            let c: Float = cos(face.roll)
            let s: Float = sin(face.roll)
            func onFace(_ p: SIMD2<Float>) -> SIMD2<Float> {  // eye distances from between the eyes, upright
                let d: SIMD2<Float> = (p - face.centre) / face.scale
                return SIMD2<Float>(c * d.x + s * d.y, c * d.y - s * d.x)
            }
            for h in hands where h.fist {
                let side = onFace(h.palm).x < 0 ? 0 : 1  // each hand on its own side
                let eye = SIMD2<Float>(side == 0 ? -0.55 : 0.55, -0.05)
                if h.joints.contains(where: { $0.key != .wrist && simd_distance(onFace($0.value), eye) < 0.7 }) { seen[side] = true }
            }
        }
        for i in 0..<2 {
            let next: Double = fists[i] + (seen[i] ? dt : -dt * 0.6)
            fists[i] = min(0.6, max(0, next))
        }
        if fists == .zero { fistsArmed = true }
        guard fistsArmed, fists.min() >= 0.3 else { return false }
        fistsArmed = false
        return true
    }

    /// Returns which gesture just fired (if any): two fists on the eyes (Chud), two fingers (Itachi), knuckle crack (Kaneki), or three fingers (Kagune).
    mutating func read(_ hands: [Hand], face: Face, at now: Double) -> Sign? {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        func nearFace(_ h: Hand) -> Bool {
            guard face.confidence > 0.3, let tip = h.joints[.indexTip] ?? h.joints[.middleTip] else { return true }
            let d = (tip - face.centre) / face.scale
            return abs(d.x) < 4.5 && d.y > -5.5 && d.y < 3.5
        }
        if face.confidence > 0.3 { lastFace = (face, now) }
        /// Hands resting on the face (crying, rubbing, leaning) touch each other by accident, so they never count as a crack.
        func onFace(_ h: Hand) -> Bool {
            guard let (f, seen) = lastFace, now - seen < 10 else { return false }
            return [h.palm, h.joints[.indexTip], h.joints[.indexPIP], h.joints[.thumbTip]].compactMap { $0 }.contains {
                let d = ($0 - f.centre) / f.scale
                return simd_length(SIMD2(d.x / 1.3, (d.y + 0.5) / 2.1)) < 1  // the face itself, down to just under the chin
            }
        }
        // Two-handed Kaneki finger crack: one hand's thumb/index pressing the other hand's index knuckle/tip
        var twoHandCrack = false
        if hands.count >= 2 {
            let a = hands[0]
            let b = hands[1]
            let reach = max(a.size, b.size) * 0.46
            func presses(_ pusher: Hand, _ target: Hand) -> Bool {
                let pPts = [pusher.joints[.thumbTip], pusher.joints[.indexTip]].compactMap { $0 }
                let tPts = [target.joints[.indexPIP], target.joints[.indexDIP], target.joints[.indexTip]].compactMap { $0 }
                return pPts.contains { p in tPts.contains { simd_distance(p, $0) < reach } }
            }
            twoHandCrack = !onFace(a) && !onFace(b) && (nearFace(a) || nearFace(b)) && (presses(a, b) || presses(b, a))
        }
        let active: [(Sign, Bool)] = [
            (.crack, twoHandCrack || hands.contains { $0.pose == .crack && nearFace($0) && !onFace($0) }),
            (.kagune, !twoHandCrack && hands.contains { $0.pose == .kagune }),
            (.seal, !twoHandCrack && hands.contains { $0.pose == .seal && nearFace($0) }),
        ]
        var fired: Sign? = crying(hands, now, dt) ? .cry : nil
        for (sign, on) in active {
            var dur = held[sign] ?? 0
            dur = on ? dur + dt : max(0, dur - dt)
            if dur == 0 { armed[sign] = true }
            dur = min(dur, SignReader.hold + 0.2)
            held[sign] = dur
            if fired == nil, armed[sign] == true, dur >= SignReader.hold {
                armed[sign] = false
                fired = sign
            }
        }

        // the hand already holding the ball keeps it
        let near = lastPalm ?? .zero
        let open = hands.filter { $0.pose == .palm }.min {
            lastPalm == nil ? $0.size > $1.size : simd_distance($0.palm, near) < simd_distance($1.palm, near)
        }
        if let open, !twoHandCrack {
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

/// The teacher's pointer, moved by a hand the way a trackpad moves a cursor: it follows how the hand moves, not where it is.
/// So either hand works, anywhere in the picture, in any pose and even when it is half out of the frame.
struct Stick {
    typealias Joints = [VNHumanHandPoseObservation.JointName: SIMD2<Float>]
    static let gain: Float = 2, low = SIMD2<Float>(0.64, 0.34), high = SIMD2<Float>(1.68, 0.93)
    private(set) var held = false  // a hand has taken it, and it stays where the hand leaves it
    private(set) var target = SIMD2<Float>.zero
    private var last: (joints: Joints, at: Double)?, travel = SIMD2<Float>.zero

    /// How far a hand went between two frames, nil if these do not look like the same hand.
    private static func step(_ a: Joints, _ b: Joints) -> SIMD2<Float>? {
        let moves = b.compactMap { k, p in a[k].map { p - $0 } }
        guard moves.count >= 3 else { return nil }
        let mid = SIMD2(moves.map(\.x).sorted()[moves.count / 2], moves.map(\.y).sorted()[moves.count / 2])
        guard simd_length(mid) < 0.3 else { return nil }
        if let p = a[.indexTip], let q = b[.indexTip], simd_distance(q - p, mid) < 0.08 { return q - p }  // the finger leads, unless it was misread
        return mid
    }
    mutating func follow(_ hands: [Joints], from pointer: SIMD2<Float>, at now: Double) {
        if let l = last, now - l.at > 0.6 { last = nil }  // gone: the next hand picks it up where it is
        if last == nil { travel = .zero }
        guard let l = last else {
            last = hands.filter { $0.count >= 3 }.max { $0.count < $1.count }.map { ($0, now) }
            return
        }
        let steps = hands.compactMap { h in Stick.step(l.joints, h).map { (h, $0) } }
        guard let (joints, d) = steps.min(by: { simd_length($0.1) < simd_length($1.1) }) else { return }
        last = (joints, now)
        travel += d
        if !held {  // a hand that only rests in view does not take it
            guard simd_length(travel) > 0.03 else { return }
            held = true
            target = pointer
        }
        target = simd_clamp(target + d * Stick.gain, Stick.low, Stick.high)
    }
}

final class HandTracker {
    private(set) var hands: [Hand] = []
    private(set) var joints: [Stick.Joints] = []  // the same hands, unread
    private(set) var points: [SIMD2<Float>] = []  // every point of every hand, even of hands too cut off to read
    private(set) var found = 0  // hands the tracker reported, including ones with too few points to use
    private let seq = VNSequenceRequestHandler()
    private let req: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    func reset() {
        hands = []
        joints = []
        points = []
    }
    func update(_ frame: CIImage) {
        try? seq.perform([req], on: frame)
        found = req.results?.count ?? 0
        let all = (req.results ?? []).compactMap { o in
            try? o.recognizedPoints(.all).filter { $0.value.confidence > 0.2 }
                .mapValues { SIMD2(Float($0.x) * Float(W) / Float(H), Float($0.y)) }
        }
        hands = all.compactMap { Hand($0) }
        joints = all
        points = all.flatMap(\.values)
    }
}
