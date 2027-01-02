import AVFoundation
import CoreImage
import Foundation
import Vision
import simd

final class FakeCam: VirtualCam {
    var clients = 0, sink = false, countsSink: Bool, failStart = false, starts = 0, stops = 0
    init(countsSink: Bool) { self.countsSink = countsSink }
    var isRunning: Bool { clients > 0 || (countsSink && sink) }
    func startSink() -> Bool {
        if failStart { return false }
        starts += 1
        sink = true
        return true
    }
    func stopSink() {
        stops += 1
        sink = false
    }
}

func footprintMB() -> Double {
    var i = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &i) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
    }
    return Double(i.phys_footprint) / 1e6
}

func selfTest(_ which: String) -> Bool {
    var failed = 0
    var passed = 0
    func check(_ ok: Bool, _ name: String) {
        if ok {
            passed += 1
        } else {
            failed += 1
            if failed < 10 { print("FAIL", name) }
        }
    }

    if which == "logic" || which == "all" {
        for counts in [false, true] {
            let c = FakeCam(countsSink: counts)
            let s = Session(c, wait: { _ in })
            check(s.calibrate() && s.countsSelf == counts && !c.sink, "calibrate \(counts)")
            check(s.tick(now: 0) == .none, "idle stays idle")
            var now = 1.0
            for round in 0..<50 {  // camera on/off, over and over
                c.clients = 1
                check(s.tick(now: now) == .appeared && c.sink, "appear \(counts) \(round)")
                for _ in 0..<100 {
                    now += 0.1
                    check(s.tick(now: now) == .none, "no re-trigger")
                }
                c.clients = 0
                var left = 0
                for _ in 0..<400 {
                    now += 0.1
                    if s.tick(now: now) == .left { left += 1 }
                }
                check(left == 1 && !c.sink && !s.active, "leaves exactly once \(counts) \(round)")
            }
            c.clients = 1
            _ = s.tick(now: now)
            c.clients = 2
            for _ in 0..<700 {
                now += 0.1
                check(s.tick(now: now) == .none, "second viewer / probes don't restart")
            }
            s.forceStop()
            check(!c.sink && !s.active, "force stop")
        }
        let hair = HeadMesh.hair().strands
        let (corners, order) = Mesh.index(hair)
        check(
            order.count == hair.count
                && zip(order, hair).allSatisfy {
                    corners[Int($0)].pos == $1.pos && corners[Int($0)].nrm == $1.nrm && corners[Int($0)].uv == $1.uv
                }, "indexed hair is identical")
        check(corners.count * 2 < hair.count, "indexing shares corners")
        // Discord log following: lines copied from a real call
        let on =
            "[2026-12-26 16:02:20.468] [111203] (engine.cpp:2502): Setting video input device: '7626645E-4425-469E-9D8B-97E0FA59AC75'\n"
        let off = "[2026-12-26 16:02:22.424] [111203] (engine.cpp:2502): Setting video input device: 'disabled'\n"
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("da-\(UUID().uuidString).log")
        func add(_ t: String) {
            let h = try! FileHandle(forWritingTo: f)
            h.seekToEndOfFile()
            h.write(Data(t.utf8))
            try! h.close()
        }
        try! Data(on.utf8).write(to: f)
        let log = DiscordLog(f)
        check(log.poll().isEmpty, "ignores old calls")
        add("noise\n" + on)
        check(log.poll() == [.callCameraOn], "call on")
        add(off)
        check(log.poll() == [.cameraStopped] && log.poll().isEmpty, "call off, once")
        add(String(on.prefix(90)))
        check(log.poll().isEmpty, "waits for full line")
        add(String(on.dropFirst(90)))
        check(log.poll() == [.callCameraOn], "joins split line")
        try! FileManager.default.removeItem(at: f)
        check(log.poll().isEmpty, "missing log")
        try! Data(on.utf8).write(to: f)
        check(log.poll() == [.callCameraOn], "new log after Discord restart")
        check(
            DiscordLog.parse("Setting video input device: '6C707041-05AC-0010-000D-000000000001'") == .cameraStopped,
            "other camera is not ours")
        try? FileManager.default.removeItem(at: f)

        let c = FakeCam(countsSink: false)
        let s = Session(c, wait: { _ in })
        c.clients = 1
        check(!s.calibrate(), "no calibration while watched")
        c.failStart = true
        check(s.tick(now: 0) == .none && !s.active, "sink failure is retried")
        c.failStart = false
        check(s.tick(now: 0.1) == .appeared, "recovers after failure")
        c.clients = 0
        _ = s.tick(now: 1)
        c.clients = 1
        check(s.tick(now: 1.2) == .none && s.tick(now: 9) == .none, "short blip ignored")
    }

    if which == "logic" || which == "all" {
        // hand signs, from made-up joints
        func hand(_ up: [Bool], spread: Float, at c: SIMD2<Float> = SIMD2(0.9, 0.4)) -> Hand {
            var j: [VNHumanHandPoseObservation.JointName: SIMD2<Float>] = [.wrist: c - SIMD2(0, 0.08)]
            let names: [[VNHumanHandPoseObservation.JointName]] = [
                [.indexMCP, .indexPIP, .indexDIP, .indexTip], [.middleMCP, .middlePIP, .middleDIP, .middleTip],
                [.ringMCP, .ringPIP, .ringDIP, .ringTip], [.littleMCP, .littlePIP, .littleDIP, .littleTip],
            ]
            for (i, n) in names.enumerated() {
                let x = (Float(i) - 1.5) * 0.03
                let a = (Float(i) - 1.5) * spread
                for (k, name) in n.enumerated() {
                    let r = up[i + 1] ? Float(k) * 0.04 : [0, 0.03, 0.005, -0.02][k]
                    j[name] = c + SIMD2(x + sin(a) * r, 0.06 + cos(a) * r)
                }
            }
            j[.thumbCMC] = c + SIMD2(-0.03, -0.05)
            j[.thumbMP] = c + SIMD2(-0.05, -0.02)
            j[.thumbIP] = c + SIMD2(up[0] ? -0.09 : -0.03, 0.01)
            j[.thumbTip] = c + SIMD2(up[0] ? -0.13 : 0.0, 0.03)
            return Hand(j)!
        }
        let seal = hand(twoFingers, spread: 0.03)
        let three = hand(threeFingers, spread: 0.08)
        let palm = hand(openHand, spread: 0.15)
        // One-handed Kaneki finger crack: index curled, thumb pressing against bent index knuckle, middle/ring/little open
        func crackHand(at c: SIMD2<Float> = SIMD2(0.9, 0.4)) -> Hand {
            var h = hand([false, false, true, true, true], spread: 0.10, at: c)
            h.joints[.thumbTip] = h.joints[.indexDIP]! + SIMD2(-0.008, 0.004)
            return Hand(h.joints)!
        }
        let crack = crackHand()
        check(seal.pose == .seal, "two fingers together is the Itachi sign")
        check(three.pose == .kagune, "three fingers up is the kagune sign")
        check(crack.pose == .crack, "thumb pressing bent index is the Kaneki knuckle-crack sign")
        check(palm.pose == .palm, "open hand is the fire / claw sign")
        check(hand(twoFingers, spread: 0.45).pose == .other, "peace sign is not the crow sign")
        check(hand([false, false, false, false, false], spread: 0).pose == .other, "fist is nothing")
        check(hand([false, true, false, false, false], spread: 0).pose == .other, "pointing is nothing")
        var s = SignReader()
        var now = 0.0
        func run(_ seconds: Double, _ h: (Double) -> [Hand]) -> [SignReader.Sign] {
            var out: [SignReader.Sign] = []
            for f in 0..<Int(seconds * 30) {
                now += 1.0 / 30
                if let fired = s.read(h(Double(f) / 30), face: Face(), at: now) { out.append(fired) }
            }
            return out
        }
        check(run(0.3) { _ in [seal] }.isEmpty, "a passing pose does nothing")
        _ = run(1) { _ in [] }
        check(run(5) { _ in [seal] } == [.seal], "held seal sign fires once")
        _ = run(1) { _ in [] }
        check(run(1.5) { Int($0 * 30) % 4 == 0 ? [] : [seal] } == [.seal], "tracker dropouts are forgiven")
        _ = run(1) { _ in [] }
        check(run(1.0) { _ in [crack] } == [.crack], "one-handed knuckle crack fires once")
        _ = run(1) { _ in [] }
        // Two-handed knuckle crack: second hand's thumb pressing first hand's index knuckle
        let h1 = hand([false, true, false, false, false], spread: 0.05, at: SIMD2(0.85, 0.4))
        var h2 = hand([false, false, false, false, false], spread: 0.05, at: SIMD2(0.95, 0.4))
        h2.joints[.thumbTip] = h1.joints[.indexPIP]! + SIMD2(0.01, 0)
        let h2c = Hand(h2.joints)!
        check(run(1.0) { _ in [h1, h2c] } == [.crack], "two-handed knuckle crack fires once")
        _ = run(1) { _ in [] }
        check(run(1.0) { _ in [three] } == [.kagune], "three fingers fire kagune once")
        _ = run(1) { _ in [] }
        _ = run(3) { [hand(openHand, spread: 0.15, at: SIMD2(0.9 + 0.2 * Float(sin($0 * 9)), 0.4))] }
        check(s.ball == nil, "waving is not a fireball")
        _ = run(1) { _ in [] }
        _ = run(0.6) { _ in [palm] }
        check(s.ball != nil, "open palm holds a fireball")
        _ = run(1) { [hand(openHand, spread: 0.15, at: SIMD2(0.9 + 0.3 * Float($0), 0.4))] }
        check(s.ball.map { abs($0.at.x - 1.19) < 0.05 } == true, "fireball follows the hand")
        _ = run(0.2) { _ in [] }
        check(s.ball != nil, "short dropout keeps the fireball")
        _ = run(0.5) { _ in [] }
        check(s.ball == nil, "fireball goes out when the hand is gone")
        // Crying: a fist on each eye of a face that is being tracked
        var facing = Face()
        facing.confidence = 1
        let closed = [false, false, false, false, false]
        /// Where each hand's knuckles are, in eye distances from between the eyes.
        func cries(_ seconds: Double, _ shape: [Bool] = closed, hidden: Bool = false, _ at: (Float) -> [SIMD2<Float>]) -> Int {
            var n = 0
            _ = s.read([], face: facing, at: now)
            var f = facing
            if hidden { f.confidence = 0 }
            for k in 0..<Int(seconds * 30) {
                now += 1.0 / 30
                let hands = at(Float(k) / 30).map { hand(shape, spread: 0.05, at: f.centre + $0 * f.scale - SIMD2(0, 0.06)) }
                if s.read(hands, face: f, at: now) == .cry { n += 1 }
            }
            for _ in 0..<60 {
                now += 1.0 / 30
                _ = s.read([], face: facing, at: now)
            }
            return n
        }
        let eyes = [SIMD2<Float>(-0.6, -0.1), SIMD2(0.6, -0.1)]
        check(cries(2) { _ in eyes } == 1, "two fists on the eyes fire once")
        check(cries(2) { t in eyes.map { $0 + SIMD2(0.25 * sin(t * 14), 0.1 * cos(t * 14)) } } == 1, "rubbing both eyes fires once")
        check(cries(2, hidden: true) { _ in eyes } == 1, "fists that hide the face still count")
        check(cries(2) { Int($0 * 30) % 3 == 0 ? [eyes[0]] : eyes } == 1, "losing one fist for a moment is forgiven")
        check(cries(0.2) { _ in eyes } == 0, "fists passing the eyes do nothing")
        check(cries(2) { _ in [eyes[1]] } == 0, "one fist is not crying")
        check(cries(2) { _ in eyes.map { $0 - SIMD2(0, 1.9) } } == 0, "leaning your chin on your fists is not crying")
        check(cries(2) { _ in eyes.map { $0 * SIMD2(5, 1) } } == 0, "fists beside the head are not crying")
        check(cries(2, openHand) { _ in eyes } == 0, "covering your face with open hands is not crying")
        // Hands on the face touch each other by accident; the same touch in front of the chest is a real knuckle crack
        func cracks(at y: Float, x: Float = 0, hidden: Bool = false) -> Int {
            let move = facing.centre + SIMD2(x, y) * facing.scale - SIMD2(0.9, 0.4)
            func moved(_ h: Hand) -> Hand { Hand(h.joints.mapValues { $0 + move })! }
            var n = 0
            for pair in [[moved(h1), moved(h2c)], [moved(crack)]] {
                var f = facing
                _ = s.read([], face: f, at: now)
                if hidden { f.confidence = 0 }
                for _ in 0..<60 {
                    now += 1.0 / 30
                    if s.read(pair, face: f, at: now) == .crack { n += 1 }
                }
                for _ in 0..<90 {
                    now += 1.0 / 30
                    _ = s.read([], face: facing, at: now)
                }
            }
            return n
        }
        check(cracks(at: -0.8) == 0, "hands on the face are not a knuckle crack")
        check(cracks(at: -0.8, hidden: true) == 0, "hands hiding the face are not a knuckle crack")
        check(cracks(at: -2) == 0, "hands under the chin are not a knuckle crack")
        check(cracks(at: -1, x: 2.4) == 2 && cracks(at: -1, x: -2.4) == 2, "knuckle cracks beside the face still work")
        check(cracks(at: -4.6) == 2, "knuckle cracks in front of the chest still work")
        facing.confidence = 0
        now += 11  // long enough to forget where the face was
        check(cries(2) { _ in eyes } == 0, "no face, no crying")
        for t in ["Nothing ever happens.", "bro, nothing ever happens"] { check(Spell.heard(english: t) == [.nothing], "hears \(t)") }
        for t in ["Billions must die!", "the west has fallen, billions must die"] {
            check(Spell.heard(english: t) == [.billions], "hears \(t)")
        }
        for t in ["Nothing happened", "nothing ever works", "billions of dollars", "he must die in the game", "it happens"] {
            check(Spell.heard(english: t).isEmpty, "ignores \(t)")
        }
        do {  // the teacher's stick: joints only
            func hand(_ x: Float, _ y: Float, tip: Bool = true) -> Stick.Joints {
                var j: Stick.Joints = [
                    .wrist: [x, y], .thumbTip: [x - 0.05, y + 0.08], .middlePIP: [x, y + 0.12], .ringPIP: [x + 0.03, y + 0.11],
                ]
                if tip { j[.indexTip] = [x - 0.02, y + 0.2] }
                return j
            }
            var s = Stick()
            let start = SIMD2<Float>(1.1, 0.6)
            var now = 0.0
            func go(_ h: [Stick.Joints]) {
                now += 1.0 / 30
                s.follow(h, from: start, at: now)
            }
            for k in 0..<60 { go([hand(0.3 + (k % 2 == 0 ? 0.004 : 0), 0.05)]) }
            check(!s.held, "stick: a trembling hand does not take it")
            for k in 0...30 { go([hand(0.3 + Float(k) * 0.005, 0.05, tip: k % 3 != 0)]) }  // low, and the finger comes and goes
            check(s.held && s.target.x > 1.3 && abs(s.target.y - 0.6) < 0.02, "stick: a low, half-seen hand moves it \(s.target)")
            let before = s.target
            go([])
            go([hand(0.45, 0.05)])
            check(simd_distance(s.target, before) < 0.02, "stick: losing the hand for a frame changes nothing")
            for _ in 0..<30 { go([]) }
            for _ in 0..<5 { go([hand(1.5, 0.5)]) }
            check(simd_distance(s.target, before) < 0.02, "stick: another hand picks it up without a jump")
            for k in 0...5 { go([hand(1.5, 0.5 - Float(k) * 0.01), hand(0.3, 0.3)]) }
            check(s.target.y < before.y - 0.08 && abs(s.target.x - before.x) < 0.02, "stick: a second hand does not pull it \(s.target)")
            for k in 0...60 { go([hand(1.5 - Float(k) * 0.02, 0.45 + Float(k) * 0.01)]) }
            check(s.target == SIMD2(Stick.low.x, Stick.high.y), "stick: it never leaves the board \(s.target)")
        }
        for t in ["Hypergamy", "let me explain hypergamy", "hyper gamy"] { check(Spell.heard(english: t) == [.hypergamy], "hears \(t)") }
        for t in ["hyper gaming chair", "a hyper game", "gaming", "hypertension"] { check(Spell.heard(english: t).isEmpty, "ignores \(t)") }
        check(Spell.heard(russian: "Гипергамия") == [.hypergamy], "hears hypergamy in Russian")
        check(Spell.heard(russian: "Ничего никогда не происходит") == [.nothing], "hears nothing ever happens in Russian")
        check(Spell.heard(russian: "Миллиарды должны умереть!") == [.billions], "hears billions must die in Russian")
        check(Spell.heard(russian: "ничего не происходит").isEmpty, "ignores ordinary Russian")
        for t in ["Amaterasu", "OK guys watch this I'm a terrasu.", "Emmaaterasu"] {
            check(Spell.heard(english: t) == [.amaterasu], "hears \(t)")
        }
        for t in [
            "I'm at a restaurant so what", "it matters so I'm at the race sue me", "a mattress so", "I'm a terrible singer", "amateur",
        ] {
            check(Spell.heard(english: t).isEmpty, "ignores \(t)")
        }
        for t in ["アマテラス", "天照", "あまてらす！", "アマテラスー"] { check(Spell.heard(japanese: t) == [.amaterasu], "hears \(t)") }
        for t in ["雨ですね", "寺", "甘いテラス席", "照らす"] { check(Spell.heard(japanese: t).isEmpty, "ignores \(t)") }
        for t in ["Are you sharing again stop sharing your screen", "She was sharing an apartment and sharing a gun", "excuse me"] {
            check(Spell.heard(english: t).isEmpty, "ignores \(t)")
        }
        for t in ["Sharingan stomp", "ICシャリンガン", "車輪が外れました", "月曜日に本を読みます"] { check(Spell.heard(japanese: t).isEmpty, "ignores \(t)") }
        check(Spell.heard(english: "Now Sharingan") == [.sharingan] && Spell.heard(japanese: "写輪眼") == [.sharingan], "hears Sharingan")
        check(Spell.heard(english: "Tsukuyomi") == [.tsukuyomi] && Spell.heard(japanese: "月読") == [.tsukuyomi], "hears Tsukuyomi")
        check(Spell.heard(english: "Sharingan Tsukuyomi") == [.tsukuyomi, .sharingan], "hears two words in one breath")
        check(Spell.heard(english: "Itachi") == [.itachi] && Spell.heard(russian: "Итачи") == [.itachi], "hears Itachi")
        for t in ["Я гуль", "Токийский гуль", "Канеки Кен", "Канеки!"] {
            check(Spell.heard(russian: t) == [.kaneki], "hears Russian \(t)")
        }
        for t in ["я гуляю в парке", "каникулы скоро", "гуляем сегодня"] {
            check(Spell.heard(russian: t).isEmpty, "ignores Russian \(t)")
        }
        for t in ["Канеки", "カネキ", "金木研", "東京喰種"] {
            check(Spell.heard(japanese: t) == [.kaneki] || Spell.heard(russian: t) == [.kaneki], "hears \(t)")
        }
        for t in ["Кагуне!", "Кагунэ", "Ринкаку"] { check(Spell.heard(russian: t) == [.kagune], "hears Russian \(t)") }
        for t in ["カグネ", "赫子"] { check(Spell.heard(japanese: t) == [.kagune], "hears \(t)") }
        for t in ["1000 минус 7", "Сколько будет тысяча минус семь", "1,000 − 7", "Ошиете йо", "Ошиете ё"] {
            check(Spell.heard(russian: t) == [.countdown], "hears Russian \(t)")
        }
        for t in ["Oshiete yo", "Oshiete"] { check(Spell.heard(english: t) == [.countdown], "hears \(t)") }
        for t in ["тысяча рублей", "семь часов вечера", "минус пять градусов"] {
            check(Spell.heard(russian: t).isEmpty, "ignores Russian \(t)")
        }
        for t in ["千引く七", "1000引く7", "1000マイナス7", "1,000 − 7", "教えてよ"] {
            check(Spell.heard(japanese: t) == [.countdown], "hears \(t)")
        }
        for t in ["教えてください", "千円です", "七時です"] {
            check(Spell.heard(japanese: t).isEmpty, "ignores \(t)")
        }
    }

    if which == "voice" {
        guard #available(macOS 26, *) else {
            print("voice needs macOS 26")
            return true
        }
        let done = DispatchSemaphore(value: 0)
        Task {
            await voiceTest(check)
            done.signal()
        }
        done.wait()
    } else if which != "logic" {
        let testFrames = !which.hasPrefix("speed")
        let testSpeed = which != "frames"
        let fx = Effect()
        let room = fakeRoom()
        let white = CGColor(gray: 1, alpha: 1)
        let live = fakePerson(
            CGColor(red: 0.2, green: 0.35, blue: 0.6, alpha: 1), CGColor(red: 0.85, green: 0.65, blue: 0.52, alpha: 1), bg: room)
        let m = fakePerson(white, white, bg: nil)
        let empty = CIImage(color: .black).cropped(to: full)
        func px(_ i: CIImage) -> [UInt8] {  // 64x36 thumbnail
            var b = [UInt8](repeating: 0, count: 64 * 36 * 4)
            fx.ci.render(
                i.transformed(by: CGAffineTransform(scaleX: 1 / 30, y: 1 / 30)), toBitmap: &b, rowBytes: 256,
                bounds: CGRect(x: 0, y: 0, width: 64, height: 36), format: .RGBA8, colorSpace: rgb)
            return b
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { zip(a, b).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) }
        let liveP = px(live)
        let roomP = px(room)
        /// Smallest alpha anywhere in the full-resolution frame.
        func minAlpha(_ i: CIImage) -> UInt8 {
            var b = [UInt8](repeating: 0, count: W * H * 4)
            fx.ci.render(i, toBitmap: &b, rowBytes: W * 4, bounds: full, format: .RGBA8, colorSpace: rgb)
            var lo: UInt8 = 255
            for k in stride(from: 3, to: b.count, by: 4) where b[k] < lo { lo = b[k] }
            return lo
        }
        if testFrames {
            for (n, plate) in [("room", room as CIImage?), ("moon", nil)] {
                fx.reset()
                check(n == "moon" || diff(px(fx.render(t: 0, live: live, mask: m, plate: plate)), roomP) < 1, "person hidden at start")
                for f in 1...30 { _ = px(fx.render(t: Double(f) / 30, live: live, mask: m, plate: plate)) }
                check(fx.retargetedAt != nil, "crows aim at the person")
                check(diff(px(fx.render(t: 2.0, live: live, mask: m, plate: plate)), liveP) > 8, "crows visible mid-effect")
                check(
                    diff(px(fx.render(t: Effect.duration, live: live, mask: m, plate: plate)), liveP) < 0.5,
                    "ends on the untouched camera image")
                check(diff(px(fx.render(t: Effect.duration - 0.03, live: live, mask: m, plate: plate)), liveP) < 1.5, "no jump at the end")
                for (k, l, mk) in [("no camera", nil, nil), ("nobody in frame", live, empty)] as [(String, CIImage?, CIImage?)] {
                    fx.reset()
                    for f in 0..<55 {
                        let a = minAlpha(fx.render(t: Double(f) / 10, live: l, mask: mk, plate: plate))
                        check(a == 255, "opaque frames: \(k) \(n) f\(f) alpha \(a)")
                    }
                }
            }
            do {  // costume
                let me = testPerson(bg: room)
                let shape = testPerson(bg: nil)
                let meP = px(me)
                func settle(_ i: CIImage, _ n: Int = 40) -> CIImage {
                    var o = i
                    for _ in 0..<n { o = fx.render(t: 9, live: i, mask: shape, plate: nil, clock: 25) }
                    return o
                }
                fx.costume = true
                fx.reset()
                fx.tracker.reset()
                let worn = settle(me)
                check(fx.tracker.face.confidence == 1, "finds the face")
                check(diff(px(worn), meP) > 10, "costume is visible")
                check(minAlpha(worn) == 255, "costume frame is opaque")
                check(abs(fx.tracker.face.yaw) < 0.1 && abs(fx.tracker.face.roll) < 0.05, "straight ahead reads as straight ahead")
                for turn in [-0.6, 0.6] {
                    fx.tracker.reset()
                    for _ in 0..<15 { fx.tracker.update(testPerson(turn: turn, bg: room)) }
                    check(Double(fx.tracker.face.yaw) * turn > 0.1, "turns with the head \(turn)")
                }
                fx.tracker.reset()
                for _ in 0..<15 { fx.tracker.update(me) }
                check(fx.tracker.face.shapeL.x > 0.3, "eyes open")
                for _ in 0..<8 { fx.tracker.update(testPerson(blink: 0.95, bg: room)) }
                check(fx.tracker.face.shapeL.x < 0.1, "Sharingan hides during a blink")
                fx.reset()
                check(diff(px(settle(room, 60)), roomP) < 0.5, "costume fades when nobody is there")
                fx.costume = false
                check(diff(px(settle(me, 2)), meP) < 0.01, "costume off leaves the camera untouched")
                fx.costume = true
            }
            for costume in [true, false] {  // powers
                let name = costume ? "costume" : "no costume"
                let me = testPerson(bg: room)
                let shape = testPerson(bg: nil)
                let palm = testHand(openHand, at: CGPoint(x: 1440, y: 470), scale: 1.5, over: me)
                let two = testHand(twoFingers, at: CGPoint(x: 1130, y: 300), scale: 1.05, together: true, over: me)
                var clock = 22.0
                func play(_ i: CIImage, _ seconds: Double, t: Double = 9, fps: Double = 30) -> CIImage {
                    var o = i
                    for _ in 0..<Int((seconds * fps).rounded()) {
                        clock += 1 / fps
                        autoreleasepool { o = fx.render(t: t, live: i, mask: shape, plate: nil, clock: clock) }
                    }
                    return o
                }
                fx.reset()
                fx.costume = costume
                let calm = px(play(me, 1.5))
                fx.cast(.crows)
                _ = play(me, 0.2, t: 1)
                check(!fx.busy, "\(name): powers wait for the entrance to finish")
                check(diff(px(play(me, 0.5)), calm) < 0.6, "\(name): a skipped power does not start later")
                _ = play(two, 0.7)
                check(fx.busy, "\(name): two fingers scatter you into crows")
                let gone = play(me, 1.2)
                check(diff(px(gone), calm) > 25 && minAlpha(gone) == 255, "\(name): you are gone")
                check(diff(px(play(me, 4.5)), calm) < 0.6 && !fx.busy, "\(name): and back exactly as before")
                let lit = play(palm, 2)
                let ballNow = px(lit)
                func spot(_ b: [UInt8], _ x: Int, _ y: Int) -> (Int, Int) {
                    let i = ((35 - y / 30) * 64 + x / 30) * 4
                    return (Int(b[i]), Int(b[i + 2]))
                }
                let (red, blue) = spot(ballNow, 1450, 560)
                check(red > 200 && blue < 110, "\(name): fireball burns in the palm \(red) \(blue)")
                check(minAlpha(lit) == 255 && !fx.busy, "\(name): fireball frame")
                check(diff(px(play(me, 1.5)), calm) < 0.6, "\(name): fireball goes out")
                fx.cast(.blackFlames)
                let dark = play(me, 3)
                check(diff(px(dark), calm) > 25 && minAlpha(dark) == 255, "\(name): black flames")
                fx.cast(.crows)
                _ = play(me, 0.2)
                check(diff(px(play(me, 5.3)), calm) < 0.6 && !fx.busy, "\(name): flames die down, nothing queued")
                fx.cast(.blackFlames)
                _ = play(me, 2)
                clock += 1.0 / 30
                _ = fx.render(t: 9, live: nil, plate: nil, clock: clock)
                check(!fx.busy, "\(name): losing the camera ends the power")
                for (p, seconds) in [(Effect.Power.redMoon, 9.0), (.eyes, 5.6)] {
                    fx.cast(p)
                    let mid = play(me, 3.4)
                    check(diff(px(mid), calm) > 25 && minAlpha(mid) == 255 && fx.busy, "\(name): \(p) shows")
                    check(diff(px(play(me, seconds - 3.2)), calm) < 0.6 && !fx.busy, "\(name): \(p) ends cleanly")
                    fx.cast(p)
                    check(minAlpha(play(room, 2)) == 255, "\(name): \(p) works without a face")
                    _ = play(me, seconds)
                }
                fx.cast(.kagune)
                check(diff(px(play(me, 1)), calm) < 0.6 && !fx.busy, "\(name): kagune belongs to Kaneki")
                fx.cast(.kakugan)
                check(diff(px(play(me, 1)), calm) < 0.6 && !fx.busy, "\(name): kakugan belongs to Kaneki")
                fx.cast(.becomeKaneki)
                check(minAlpha(play(me, 0.9)) == 255 && !fx.kaneki, "\(name): cracks spread over the old look")
                check(minAlpha(play(me, 0.6)) == 255 && fx.kaneki, "\(name): glass shatters into Kaneki")
                let ghoul = px(play(me, 2.6))
                check(diff(ghoul, calm) > 5 && !fx.busy, "\(name): Kaneki appears")
                fx.cast(.blackFlames)
                check(diff(px(play(me, 1)), ghoul) < 1.5 && !fx.busy, "\(name): Kaneki has no black flames")
                let (r2, b2) = spot(px(play(palm, 2)), 1450, 860)
                check(r2 > b2 + 40, "\(name): crimson kagune claw stands over the palm \(r2) \(b2)")
                _ = play(me, 1.5)
                // Repeating becomeKaneki while already Kaneki does NOT toggle back — it triggers Kakugan surge
                fx.cast(.becomeKaneki)
                let zoom = play(me, 2.8)
                check(
                    diff(px(zoom), ghoul) > 20 && minAlpha(zoom) == 255 && fx.busy && fx.kaneki,
                    "\(name): repeat Kaneki plays kakugan, stays Kaneki")
                check(diff(px(play(me, 3.2)), ghoul) < 1.5 && !fx.busy && fx.kaneki, "\(name): kakugan surge ends cleanly")
                // Kagune power in Kaneki mode (also triggered by 3-finger gesture, tested in logic)
                fx.cast(.kagune)
                let wild = play(me, 3)
                check(diff(px(wild), ghoul) > 25 && minAlpha(wild) == 255 && fx.busy && fx.kaneki, "\(name): kagune shows")
                check(diff(px(play(me, 6.5)), ghoul) < 1.5 && !fx.busy, "\(name): kagune ends cleanly")
                // Two fingers in Kaneki mode return to Itachi via Itachi's own 3D crow swarm (not Kaneki's glass shatter)
                _ = play(two, 0.7)
                check(fx.busy && fx.kaneki, "\(name): two fingers summon Itachi's crows over Kaneki")
                check(minAlpha(play(room, 1.8)) == 255 && !fx.kaneki, "\(name): crows swallow Kaneki and reveal Itachi")
                check(diff(px(play(me, 3.8)), calm) < 0.6 && !fx.kaneki && !fx.busy, "\(name): Itachi returns cleanly")
                fx.cast(.becomeKaneki)
                _ = play(me, 2)
                fx.reset()
                check(!fx.kaneki && !fx.busy, "\(name): a new entrance starts without Kaneki")
                _ = play(me, 1.5)
                fx.handSigns = false
                check(diff(px(play(palm, 1.5)), px(play(palm, 0.1))) < 1 && !fx.busy, "\(name): signs can be turned off")
                fx.handSigns = true
                // Chud
                fx.reset()
                _ = play(me, 1)
                fx.cast(.nothing)
                check(minAlpha(play(me, 0.9)) == 255 && !fx.chud && fx.busy, "\(name): a phrase scribbles over the old look")
                _ = play(me, 1.7)
                check(fx.chud && !fx.busy, "\(name): Chud appears")
                let drawn = px(play(me, 10, fps: 10))  // tears dried, handwriting gone
                print("\(name): Chud differs from before by", diff(drawn, calm))
                check(diff(drawn, calm) > 8, "\(name): Chud is a drawing \(diff(drawn, calm))")
                check(diff(px(play(palm, 2)), drawn) < 12 && fx.ballLevel == 0, "\(name): Chud has no fireball")
                _ = play(me, 1)
                for p in [Effect.Power.blackFlames, .kagune, .crows] {
                    fx.cast(p)
                    _ = play(me, 0.1)
                    check(!fx.busy && fx.chud, "\(name): Chud has no \(p)")
                }
                for (p, seconds) in [(Effect.Power.nothing, 9.0), (.becomeChud, 9.0)] {
                    fx.cast(p)
                    let mid = play(me, 2.2)
                    check(diff(px(mid), drawn) > 20 && minAlpha(mid) == 255 && fx.busy && fx.chud, "\(name): \(p) plays as Chud")
                    check(diff(px(play(me, seconds - 2, fps: 10)), drawn) < 1.5 && !fx.busy && fx.chud, "\(name): \(p) ends cleanly")
                }
                let press = testHand(openHand, at: CGPoint(x: 1534, y: 330), scale: 0.9, over: me)
                fx.cast(.billions)
                let waiting = play(me, 6, fps: 10)
                check(fx.busy && fx.pressedAt == nil && diff(px(waiting), drawn) > 1, "\(name): the button waits for a hand")
                _ = play(press, 0.4)
                check(fx.pressedAt != nil, "\(name): a hand presses the button")
                let alarm = play(me, 1.5)
                check(diff(px(alarm), drawn) > 20 && minAlpha(alarm) == 255, "\(name): pressing it sets off the alarm")
                check(diff(px(play(me, 8.6, fps: 10)), drawn) < 1.5 && !fx.busy && fx.chud, "\(name): and then nothing ever happens")
                fx.cast(.billions)
                _ = play(press, 3)
                check(fx.pressedAt == nil, "\(name): a hand already there does not press it")
                _ = play(me, 18, fps: 10)
                check(!fx.busy && fx.pressedAt == nil, "\(name): an ignored button goes away")
                fx.handSigns = false
                fx.cast(.billions)
                _ = play(me, 2)
                check(fx.pressedAt != nil, "\(name): without hand signs it presses itself")
                _ = play(me, 10, fps: 10)
                fx.handSigns = true
                // the teacher
                fx.cast(.hypergamy)
                _ = play(me, 1)
                check(fx.chud && fx.busy, "\(name): the teacher is scribbled in")
                func colour(_ i: CIImage) -> Int {  // the chart's blue arrows: how much less red than blue that part of the board is
                    var b = [UInt8](repeating: 0, count: 4)
                    let r = CGRect(x: 1420, y: 700, width: 60, height: 150)
                    fx.ci.render(
                        i.cropped(to: r).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: r)]),
                        toBitmap: &b,
                        rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: rgb)
                    return Int(b[2]) - Int(b[0])
                }
                let first = play(me, 1.5)  // the scribble has just gone
                check(fx.teacher && !fx.busy && colour(first) > 25, "\(name): the board is full from the start")
                let lesson = play(me, 3, fps: 10)
                check(fx.pointer == TeacherArt.rest, "\(name): the stick is still until a hand moves it")
                let lessonPx = px(lesson)
                let lessonBlue = colour(lesson)
                check(fx.teacher && !fx.busy && minAlpha(lesson) == 255, "\(name): the teacher appears")
                check(diff(px(play(room, 2)), lessonPx) < 3, "\(name): the class goes on, and shows nothing of your room, without a face")
                func sweep(_ from: CGPoint, _ to: CGPoint, _ seconds: Double) {
                    let n = Int(seconds * 30)
                    for k in 1...n {
                        let m = Double(k) / Double(n)
                        let at = CGPoint(x: from.x + (to.x - from.x) * m, y: from.y + (to.y - from.y) * m)
                        _ = play(testHand(pointing, at: at, over: me), 1.0 / 30)
                    }
                }
                let (a, b) = (CGPoint(x: 350, y: 350), CGPoint(x: 560, y: 480))  // far from the board
                _ = play(testHand(pointing, at: a, over: me), 1)
                check(!fx.stick.held, "\(name): a resting hand leaves the stick alone")
                sweep(a, b, 1)
                let up = fx.pointer
                check(fx.stick.held, "\(name): a moving hand takes the stick")
                sweep(b, a, 1)
                let down = fx.pointer
                check(up.x - down.x > 0.25 && up.y - down.y > 0.12, "\(name): the stick follows the hand \(up) \(down)")
                _ = play(me, 1)
                let left = fx.pointer
                _ = play(me, 2)
                check(fx.stick.held && simd_distance(left, fx.pointer) < 0.01, "\(name): the stick stays where it is left")
                fx.cast(.nothing)
                let other = play(me, 1)
                check(simd_distance(left, fx.pointer) < 0.01, "\(name): a new page leaves the stick alone")
                check(
                    fx.page == 1 && !fx.busy && lessonBlue > 25 && abs(colour(other)) < 8,
                    "\(name): nothing ever happens on the board too \(lessonBlue) \(colour(other))")
                fx.cast(.hypergamy)
                _ = play(me, 1)
                check(fx.page == 0 && fx.teacher && !fx.busy, "\(name): the lesson can be repeated")
                check(play(palm, 1).extent == full && fx.ballLevel == 0, "\(name): the teacher has no fireball")
                fx.cast(.becomeKaneki)
                _ = play(me, 4, fps: 10)
                check(fx.kaneki && !fx.busy, "\(name): the teacher can become Kaneki")
                fx.cast(.hypergamy)
                _ = play(me, 3, fps: 10)
                fx.cast(.becomeChud)
                let back = play(me, 13, fps: 10)
                check(fx.chud && !fx.busy && diff(px(back), drawn) < 1.5, "\(name): the teacher can become Chud again")
                func pupils(_ i: CIImage) -> [Bool] {  // is there a dark pupil in the left and right eye?
                    [CGPoint(x: 875, y: 604), CGPoint(x: 1043, y: 602)].map { p in
                        var b = [UInt8](repeating: 0, count: 4)
                        let r = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
                        fx.ci.render(
                            i.cropped(to: r).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: r)]),
                            toBitmap: &b, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: rgb)
                        return b[0] < 90
                    }
                }
                check(pupils(play(me, 1)) == [true, true], "\(name): Chud's eyes are open when yours are")
                check(pupils(play(testPerson(blink: 0.95, bg: room), 1)) == [false, false], "\(name): Chud closes his eyes with you")
                check(pupils(play(me, 1)) == [true, true], "\(name): Chud's eyes open again")
                check(minAlpha(play(room, 1)) == 255, "\(name): Chud works without a face")
                _ = play(me, 1)
                fx.cast(.becomeKaneki)
                _ = play(me, 4, fps: 10)
                check(fx.kaneki && !fx.busy, "\(name): Chud can become Kaneki")
                fx.cast(.becomeChud)
                _ = play(me, 3, fps: 10)
                check(fx.chud && !fx.busy, "\(name): Kaneki can become Chud")
                _ = play(two, 0.7)
                check(fx.busy, "\(name): two fingers summon the crows over Chud")
                check(diff(px(play(me, 5.8, fps: 10)), calm) < 0.6 && fx.look == .itachi && !fx.busy, "\(name): Chud returns to Itachi")
            }
            do {  // the camera's native 420v format must look the same as RGB
                var p: CVPixelBuffer?
                CVPixelBufferCreate(
                    nil, W, H, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                    [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &p)
                let me = testPerson(bg: room)
                fx.ci.render(me, to: p!, bounds: full, colorSpace: rgb)
                check(diff(px(fitFill(CIImage(cvPixelBuffer: p!))), px(me)) < 2, "native camera format keeps colours")
                check(fx.mask(fitFill(CIImage(cvPixelBuffer: p!))) != nil, "person detection accepts it")
            }
            fx.costume = true
            fx.reset()
            let gone = fx.render(t: 9, live: nil, plate: room, clock: 25)
            check(minAlpha(gone) == 255 && diff(px(gone), liveP) > 3, "camera lost mid-call shows the scene, not a stale frame")
            for (w, h) in [(640, 480), (1280, 720), (1080, 1920), (1920, 1080), (1552, 1552)] {
                check(
                    fitFill(CIImage(color: .red).cropped(to: CGRect(x: 7, y: -9, width: w, height: h))).extent == full,
                    "fills frame from \(w)x\(h)")
            }
        }
        if testSpeed {
            // Paced like the real app: a 30 fps timer on a high-priority queue, camera-style buffers, real face and person detection.
            func buffer(_ f: OSType = kCVPixelFormatType_32BGRA) -> CVPixelBuffer {
                var p: CVPixelBuffer?
                CVPixelBufferCreate(nil, W, H, f, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &p)
                return p!
            }
            let out = buffer()
            let cams = (0..<6).map { k -> CVPixelBuffer in
                let p = buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                fx.ci.render(testPerson(turn: Double(k) * 0.06, dx: Double(k) * 8, bg: room), to: p, bounds: full, colorSpace: rgb)
                return p
            }
            func run(
                _ name: String, seconds: Double, costume: Bool, plate: CIImage?, power: Effect.Power? = nil, then: Effect.Power? = nil,
                from cams: [CVPixelBuffer],
                t: @escaping (Double) -> Double
            ) {
                fx.reset()
                fx.costume = costume
                var ms: [Double] = []
                var n = 0
                var late = 0
                var active = 0
                var gpu: [Double] = []
                var wait: [Double] = []
                let total = Int(seconds * 30)
                let done = DispatchSemaphore(value: 0)
                let q = DispatchQueue(label: "pace", qos: .userInteractive)
                let timer = DispatchSource.makeTimerSource(flags: .strict, queue: q)
                let begin = DispatchTime.now().uptimeNanoseconds
                timer.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .milliseconds(1))
                timer.setEventHandler {
                    autoreleasepool {
                        let s = DispatchTime.now().uptimeNanoseconds
                        if n == 8, let power { fx.cast(power) }
                        if n == 105, let then { fx.cast(then) }
                        fx.ci.render(
                            fx.render(
                                t: t(Double(s - begin) / 1e9), live: fitFill(CIImage(cvPixelBuffer: cams[(n / 3) % 6])), plate: plate),
                            to: out, bounds: full, colorSpace: rgb)
                        let d = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6
                        if fx.busy || fx.ballLevel > 0 { active += 1 }
                        n += 1
                        if n > 5 {
                            ms.append(d)
                            gpu.append(fx.gpuTime * 1000)
                            wait.append(fx.visionWait * 1000)
                            if d > 33.3 { late += 1 }
                        }
                        if n == total {
                            timer.cancel()
                            done.signal()
                        }
                    }
                }
                timer.resume()
                done.wait()
                ms.sort()
                gpu.sort()
                wait.sort()
                let fps = Double(total) / (Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e9)
                print(
                    String(
                        format: "%@ %.1f fps | ms: median %.1f  p95 %.1f  max %.1f | late %d of %d",
                        name.padding(toLength: 20, withPad: " ", startingAt: 0), fps, ms[ms.count / 2], ms[ms.count * 95 / 100], ms.last!,
                        late, ms.count) + (active > 0 ? " | power on screen \(active * 100 / total)%" : ""))
                print(
                    String(
                        format: "%21@gpu: median %.1f p95 %.1f | waiting for Vision: median %.1f p95 %.1f", "", gpu[gpu.count / 2],
                        gpu[gpu.count * 95 / 100], wait[wait.count / 2], wait[wait.count * 95 / 100]))
                check(active == 0 || active * 2 > total, "\(name): power really runs")
                check(fps > 29, "\(name): holds 30 fps")
                check(Double(late) <= Double(ms.count) * 0.03, "\(name): late frames")
            }
            if which == "speed-chud" {
                run("scribble + nothing", seconds: 11, costume: true, plate: nil, power: .becomeChud, then: .nothing, from: cams) { _ in 9 }
                run("scribble + teacher", seconds: 9, costume: true, plate: nil, power: .becomeChud, then: .hypergamy, from: cams) { _ in 9
                }
                run("scribble + billions", seconds: 9, costume: true, plate: nil, power: .becomeChud, then: .billions, from: cams) { _ in 9
                }
                print("\(which): \(passed) passed, \(failed) failed")
                return failed == 0
            }
            if which == "speed-kaneki" {
                let palms = cams.map { c -> CVPixelBuffer in
                    let p = buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                    let hand = testHand(openHand, at: CGPoint(x: 1440, y: 330), scale: 1.2, over: CIImage(cvPixelBuffer: c))
                    fx.ci.render(hand, to: p, bounds: full, colorSpace: rgb)
                    return p
                }
                run("shatter + kagune", seconds: 11, costume: true, plate: nil, power: .becomeKaneki, then: .kagune, from: cams) { _ in 9 }
                run("claw + kagune", seconds: 11, costume: true, plate: nil, power: .becomeKaneki, then: .kagune, from: palms) { _ in 9 }
                run("shatter + kakugan", seconds: 9, costume: true, plate: nil, power: .becomeKaneki, then: .kakugan, from: cams) { _ in 9 }
                print("\(which): \(passed) passed, \(failed) failed")
                return failed == 0
            }
            run("entrance, moon", seconds: 5, costume: true, plate: nil, from: cams) { $0 }
            let base = footprintMB()
            run("entrance, room", seconds: 5, costume: true, plate: room, from: cams) { $0 }
            run("in call, costume", seconds: 8, costume: true, plate: nil, from: cams) { _ in 9 }
            run("entrance, no costume", seconds: 5, costume: false, plate: nil, from: cams) { $0 }
            let palms = (0..<6).map { k -> CVPixelBuffer in
                let p = buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                let me = testPerson(bg: room)
                fx.ci.render(
                    testHand(openHand, at: CGPoint(x: 1440 + Double(k), y: 470), scale: 1.5, over: me), to: p, bounds: full, colorSpace: rgb
                )
                return p
            }
            run("fireball", seconds: 5, costume: true, plate: nil, from: palms) { _ in 9 }
            run("black flames", seconds: 8, costume: true, plate: nil, power: .blackFlames, from: cams) { _ in 9 }
            run("flames + fireball", seconds: 5, costume: true, plate: nil, power: .blackFlames, from: palms) { _ in 9 }
            run("Tsukuyomi", seconds: 5, costume: true, plate: nil, power: .redMoon, from: cams) { _ in 9 }
            run("Sharingan", seconds: 5, costume: true, plate: nil, power: .eyes, from: cams) { _ in 9 }
            run("crow scatter", seconds: 5.5, costume: true, plate: nil, power: .crows, from: cams) { _ in 9 }
            print(String(format: "memory growth from hand tracking and powers %.0f MB", footprintMB() - base))
            let warm = footprintMB()  // everything is loaded now, so repeating it must not add more
            for _ in 0..<2 { run("again", seconds: 4, costume: true, plate: nil, power: .crows, from: palms) { _ in 9 } }
            let grow = footprintMB() - warm
            print(String(format: "memory %.0f MB, growth %.1f MB", footprintMB(), grow))
            check(grow < 40, "no leak")
            fx.release()
            print(String(format: "memory after release %.0f MB", footprintMB()))
        }
    }
    print("\(which): \(passed) passed, \(failed) failed")
    return failed == 0
}

/// Synthetic voices saying the word and near misses, through the real recogniser.
@available(macOS 26, *)
func voiceTest(_ check: (Bool, String) -> Void) async {
    let en = ["Samantha", "Daniel", "Moira", "Rishi", "Flo (English (UK))"]
    let ja = ["Kyoko", "Eddy (Japanese (Japan))", "Reed (Japanese (Japan))"]
    var yes: [(String, String, Spell)] = []
    for (word, latin, kana, ukrainian, russian) in [
        (Spell.amaterasu, "Amaterasu!", "アマテラス！", "Аматерасу!", "Аматерасу!"),
        (.tsukuyomi, "Tsukuyomi!", "ツクヨミ！", "Цукуйомі!", "Цукуёми!"),
        (.sharingan, "Sharingan!", "シャリンガン！", "Шарінган!", "Шаринган!"),
        (.itachi, "Itachi!", "イタチ！", "Ітачі!", "Итачи!"),
    ] {
        yes += en.map { ($0, latin, word) } + ja.map { ($0, kana, word) } + [("Lesya", ukrainian, word), ("Milena", russian, word)]
        yes.append(("Karen", "Okay guys, watch this. " + latin, word))
    }
    // Kaneki phrases: Russian + iconic Japanese ("oshiete yo", "kaneki", "kagune")
    yes += [
        ("Milena", "Я гуль!", .kaneki), ("Milena", "Токийский гуль!", .kaneki), ("Milena", "Канеки Кен!", .kaneki),
        ("Lesya", "Канекі!", .kaneki), ("Kyoko", "カネキ！", .kaneki), ("Eddy (Japanese (Japan))", "カネキ！", .kaneki),
        ("Milena", "Кагуне!", .kagune), ("Milena", "Выпусти кагуне!", .kagune), ("Milena", "Ринкаку!", .kagune),
        ("Kyoko", "カグネ！", .kagune), ("Samantha", "Kagune!", .kagune), ("Daniel", "Kagune!", .kagune),
        ("Milena", "Тысяча минус семь!", .countdown), ("Milena", "Сколько будет тысяча минус семь?", .countdown),
        ("Milena", "Ошиете йо!", .countdown), ("Lesya", "Ошіете йо!", .countdown),
        ("Samantha", "Oshiete yo!", .countdown), ("Kyoko", "千引く七！", .countdown),
        ("Milena", "Ничего никогда не происходит!", .nothing), ("Milena", "Миллиарды должны умереть!", .billions),
        ("Milena", "Гипергамия!", .hypergamy),
    ]
    yes += en.flatMap { [($0, "Nothing ever happens.", .nothing), ($0, "Billions must die!", .billions), ($0, "Hypergamy!", .hypergamy)] }
    let no = [
        ("Daniel", "Nothing happened yesterday, it never works."), ("Samantha", "They spent billions, so it must be good."),
        ("Milena", "Я гуляю в парке с друзьями."), ("Milena", "Скоро летние каникулы и тысяча рублей."),
        ("Milena", "Сегодня минус пять градусов, встретимся в семь."),
        ("Daniel", "Can you keep the candy in the kitchen?"), ("Karen", "I am a fool, Tokyo is really cool in spring."),
        ("Samantha", "A thousand dollars minus five is still a lot."), ("Daniel", "Please tell me what time seven o'clock is."),
        ("Samantha", "I must tell her a story about the material we used, it matters."),
        ("Daniel", "I'm at a restaurant with a mattress, so what?"), ("Karen", "The meters are a mess, I am at her resort so come over."),
        ("Moira", "What is the matter, Sue? I'm a terrible singer."), ("Rishi", "A master, a monster and a terrace. Amateurs, sure."),
        ("Samantha", "It matters, so I'm at the race. Sue me."), ("Daniel", "I'm a tourist, so I took the camera to Syria."),
        ("Lesya", "Привіт, як справи? Я зараз на терасі, а мама вдома."), ("Kyoko", "雨ですね。甘いお茶をテラスで飲みましょう。"),
        ("Daniel", "Are you sharing again?"), ("Samantha", "Why is he sharing again?"), ("Moira", "Okay, I am sharing again."),
        ("Samantha", "You can tell me. Excuse me, so could you help me?"), ("Karen", "Are you sharing again? Stop sharing your screen."),
        ("Daniel", "Is anyone sharing? I am sharing again now."),
        ("Samantha", "She was sharing an apartment, and sharing a gun is illegal."),
        ("Moira", "Sugar for you and me, the scooter is yummy."),
        ("Kyoko", "次の駅で車輪が外れました。"), ("Kyoko", "月曜日に本を読みます。続きを読みたい。"),
        ("Kyoko", "教えてください。千円払いました。"),
    ]
    var heard: [Spell: Int] = [:]
    let all = yes.map { ($0.0, $0.1, Optional($0.2)) } + no.map { ($0.0, $0.1, nil) }
    for (voice, text, word) in all {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("da-voice-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: f) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", voice, "-o", f.path, "[[slnc 500]] \(text) [[slnc 900]]"]
        try? say.run()
        say.waitUntilExit()
        let count = Counter()
        guard let file = try? AVAudioFile(forReading: f), let s = await WordSpotter(onWord: { count.add($0) }) else {
            print("skipped (voice not installed): \(voice)")
            continue
        }
        while file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048) {
            guard (try? file.read(into: b)) != nil, b.frameLength > 0 else { break }
            s.hear(b)
        }
        await s.finish()
        if let word {
            print(count.words == [word] ? "heard " : count.words.isEmpty ? "MISSED" : "WRONG ", voice, text, count.words)
            if count.words.contains(word) { heard[word, default: 0] += 1 }
            check(count.words.isEmpty || count.words == [word], "the right word, once: \(voice) \(text)")
        } else {
            // "camera to Syria" really does sound like the word, so it is reported but allowed
            if !count.words.isEmpty { print("false alarm:", voice, text, count.words) }
            check(count.words.isEmpty || text.contains("camera to Syria"), "stays quiet: \(voice) \(text)")
        }
    }
    for w in Spell.allCases {
        let n = yes.filter { $0.2 == w }.count
        print("\(w): heard \(heard[w] ?? 0) of \(n)")
        check((heard[w] ?? 0) * 10 >= n * 6, "hears most voices: \(w)")
    }
}
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Spell] = []
    func add(_ w: Spell) { lock.withLock { list.append(w) } }
    var words: [Spell] { lock.withLock { list } }
}
