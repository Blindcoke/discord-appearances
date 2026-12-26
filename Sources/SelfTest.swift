import CoreImage
import Foundation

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

    if which != "logic" {
        let testFrames = which != "speed"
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
            func run(_ name: String, seconds: Double, costume: Bool, plate: CIImage?, t: @escaping (Double) -> Double) {
                fx.reset()
                fx.costume = costume
                var ms: [Double] = []
                var n = 0
                var late = 0
                let total = Int(seconds * 30)
                let done = DispatchSemaphore(value: 0)
                let q = DispatchQueue(label: "pace", qos: .userInteractive)
                let timer = DispatchSource.makeTimerSource(flags: .strict, queue: q)
                let begin = DispatchTime.now().uptimeNanoseconds
                timer.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .milliseconds(1))
                timer.setEventHandler {
                    autoreleasepool {
                        let s = DispatchTime.now().uptimeNanoseconds
                        fx.ci.render(
                            fx.render(
                                t: t(Double(s - begin) / 1e9), live: fitFill(CIImage(cvPixelBuffer: cams[(n / 3) % 6])), plate: plate),
                            to: out, bounds: full, colorSpace: rgb)
                        let d = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6
                        n += 1
                        if n > 5 {
                            ms.append(d)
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
                let fps = Double(total) / (Double(DispatchTime.now().uptimeNanoseconds - begin) / 1e9)
                print(
                    String(
                        format: "%@ %.1f fps | ms: median %.1f  p95 %.1f  max %.1f | late %d of %d",
                        name.padding(toLength: 20, withPad: " ", startingAt: 0), fps, ms[ms.count / 2], ms[ms.count * 95 / 100], ms.last!,
                        late, ms.count))
                check(fps > 29, "\(name): holds 30 fps")
                check(Double(late) <= Double(ms.count) * 0.03, "\(name): late frames")
            }
            run("entrance, moon", seconds: 5, costume: true, plate: nil) { $0 }
            let base = footprintMB()
            run("entrance, room", seconds: 5, costume: true, plate: room) { $0 }
            run("in call, costume", seconds: 8, costume: true, plate: nil) { _ in 9 }
            run("entrance, no costume", seconds: 5, costume: false, plate: nil) { $0 }
            let grow = footprintMB() - base
            print(String(format: "memory %.0f MB, growth %.1f MB", footprintMB(), grow))
            check(grow < 60, "no leak")
            fx.release()
            print(String(format: "memory after release %.0f MB", footprintMB()))
        }
    }
    print("\(which): \(passed) passed, \(failed) failed")
    return failed == 0
}
