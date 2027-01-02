import AppKit
import CoreImage

// MARK: Offline preview: itachi-cam --render OUTDIR [person.png]
func fakeRoom() -> CIImage {
    let c = CGContext(
        data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: 0.75, green: 0.72, blue: 0.66, alpha: 1))
    c.fill(full)
    c.setFillColor(CGColor(red: 0.5, green: 0.65, blue: 0.8, alpha: 1))
    c.fill(CGRect(x: 1350, y: 500, width: 350, height: 420))
    c.setFillColor(CGColor(red: 0.4, green: 0.28, blue: 0.2, alpha: 1))
    c.fill(CGRect(x: 100, y: 0, width: 420, height: 760))
    return CIImage(cgImage: c.makeImage()!)
}
func fakePerson(_ body: CGColor, _ head: CGColor, bg: CIImage?) -> CIImage {
    let c = CGContext(
        data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if bg == nil {
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(full)
    }
    c.setFillColor(body)
    c.addPath(CGPath(roundedRect: CGRect(x: 610, y: -200, width: 700, height: 620), cornerWidth: 200, cornerHeight: 200, transform: nil))
    c.fillPath()
    c.setFillColor(head)
    c.fillEllipse(in: CGRect(x: 800, y: 380, width: 320, height: 420))
    let i = CIImage(cgImage: c.makeImage()!)
    return bg.map { i.composited(over: $0) } ?? i
}

/// A shaded, drawn face good enough for Apple's face tracker. turn: -1...1, blink: 0...1, talk: 0...1
func testPerson(
    turn: Double = 0, tilt: Double = 0, dx: Double = 0, blink: Double = 0, talk: Double = 0, size: Double = 1,
    bg: CIImage?
) -> CIImage {
    let c = CGContext(
        data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let only = bg == nil
    if only {
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(full)
    }
    func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
        only ? CGColor(red: 1, green: 1, blue: 1, alpha: 1) : CGColor(red: r, green: g, blue: b, alpha: a)
    }
    func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: CGColor) {
        c.setFillColor(k)
        c.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
    }
    func soft(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: (Double, Double, Double, Double)) {
        if only { return }
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: w / 2, y: h / 2)
        let g = CGGradient(
            colorsSpace: rgb,
            colors: [CGColor(red: k.0, green: k.1, blue: k.2, alpha: k.3), CGColor(red: k.0, green: k.1, blue: k.2, alpha: 0)] as CFArray,
            locations: nil)!
        c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        c.restoreGState()
    }
    c.translateBy(x: 960 + dx, y: 590)
    c.scaleBy(x: size, y: size)
    c.setLineCap(.round)
    c.saveGState()
    c.translateBy(x: 0, y: -20)  // shirt and neck
    let sh = CGMutablePath()
    sh.move(to: CGPoint(x: -430, y: -900))
    sh.addCurve(to: CGPoint(x: -95, y: -285), control1: CGPoint(x: -430, y: -400), control2: CGPoint(x: -330, y: -350))
    sh.addLine(to: CGPoint(x: 95, y: -285))
    sh.addCurve(to: CGPoint(x: 430, y: -900), control1: CGPoint(x: 330, y: -350), control2: CGPoint(x: 430, y: -400))
    sh.closeSubpath()
    c.addPath(sh)
    c.setFillColor(col(0.22, 0.36, 0.58))
    c.fillPath()
    soft(-120, -600, 260, 500, (0.1, 0.2, 0.36, 0.7))
    soft(190, -620, 160, 460, (0.12, 0.2, 0.36, 0.7))
    c.setFillColor(col(0.74, 0.55, 0.45))
    c.addPath(CGPath(roundedRect: CGRect(x: -88, y: -330, width: 176, height: 220), cornerWidth: 60, cornerHeight: 60, transform: nil))
    c.fillPath()
    c.restoreGState()
    c.rotate(by: tilt)
    let f = turn * 60
    oval(-172 + f * 0.1, -10, 44, 100, col(0.78, 0.58, 0.47))
    oval(172 + f * 0.1, -10, 44, 100, col(0.78, 0.58, 0.47))
    oval(0, 60, 372, 420, col(0.16, 0.11, 0.08))
    let h = CGMutablePath()
    h.move(to: CGPoint(x: -165, y: 60))
    h.addCurve(to: CGPoint(x: 0, y: -235), control1: CGPoint(x: -165, y: -110), control2: CGPoint(x: -95, y: -235))
    h.addCurve(to: CGPoint(x: 165, y: 60), control1: CGPoint(x: 95, y: -235), control2: CGPoint(x: 165, y: -110))
    h.addCurve(to: CGPoint(x: -165, y: 60), control1: CGPoint(x: 150, y: 240), control2: CGPoint(x: -150, y: 240))
    h.closeSubpath()
    c.addPath(h)
    c.setFillColor(col(0.87, 0.68, 0.57))
    c.fillPath()
    if only { return CIImage(cgImage: c.makeImage()!) }
    soft(-120, -110, 150, 260, (0.62, 0.38, 0.3, 0.45))
    soft(120, -110, 150, 260, (0.62, 0.38, 0.3, 0.45))
    soft(-85 + f, -75, 120, 90, (0.9, 0.5, 0.42, 0.35))
    soft(85 + f, -75, 120, 90, (0.9, 0.5, 0.42, 0.35))
    soft(f, 110, 220, 100, (1, 0.86, 0.76, 0.6))
    for s in [-1.0, 1] {
        let x = s * 72 + f * 0.8
        soft(x, 6, 110, 74, (0.55, 0.33, 0.27, 0.6))
        let e = CGMutablePath()
        let up = 21 * (1 - blink)
        let dn = 13 * (1 - blink * 0.8)
        e.move(to: CGPoint(x: x - 33, y: -1))
        e.addQuadCurve(to: CGPoint(x: x + 33, y: 1), control: CGPoint(x: x, y: up * 1.9))
        e.addQuadCurve(to: CGPoint(x: x - 33, y: -1), control: CGPoint(x: x, y: -dn * 1.8))
        c.saveGState()
        c.addPath(e)
        c.clip()
        c.setFillColor(col(0.95, 0.93, 0.92))
        c.fill(CGRect(x: x - 40, y: -30, width: 80, height: 60))
        oval(x + f * 0.12, 3, 30, 30, col(0.30, 0.19, 0.11))
        oval(x + f * 0.12, 3, 13, 13, col(0.03, 0.03, 0.03))
        oval(x - 5 + f * 0.12, 9, 6, 6, col(1, 1, 1))
        c.restoreGState()
        c.setStrokeColor(col(0.12, 0.07, 0.05))
        c.setLineWidth(5)
        let l = CGMutablePath()
        l.move(to: CGPoint(x: x - 34, y: -1))
        l.addQuadCurve(to: CGPoint(x: x + 34, y: 1), control: CGPoint(x: x, y: up * 1.95))
        c.addPath(l)
        c.strokePath()
        c.setStrokeColor(col(0.17, 0.11, 0.08))
        c.setLineWidth(13)
        let b = CGMutablePath()
        b.move(to: CGPoint(x: x - s * 36, y: 42))
        b.addQuadCurve(to: CGPoint(x: x + s * 44, y: 44), control: CGPoint(x: x + s * 14, y: 64))
        c.addPath(b)
        c.strokePath()
    }
    soft(-18 + f * 1.4, -40, 34, 120, (0.6, 0.38, 0.3, 0.55))
    soft(f * 1.75, -58, 36, 40, (1, 0.84, 0.74, 0.9))
    soft(-17 + f * 1.5, -79, 24, 15, (0.3, 0.13, 0.1, 0.95))
    soft(17 + f * 1.5, -79, 24, 15, (0.3, 0.13, 0.1, 0.95))
    soft(f * 1.5, -90, 70, 18, (0.55, 0.32, 0.26, 0.6))
    let my = -136.0
    let mx = f * 1.1
    let m = CGMutablePath()
    m.move(to: CGPoint(x: mx - 54, y: my))
    m.addCurve(to: CGPoint(x: mx + 54, y: my), control1: CGPoint(x: mx - 16, y: my + 25), control2: CGPoint(x: mx + 16, y: my + 25))
    m.addCurve(to: CGPoint(x: mx - 54, y: my), control1: CGPoint(x: mx + 24, y: my - 34), control2: CGPoint(x: mx - 24, y: my - 34))
    c.addPath(m)
    c.setFillColor(col(0.74, 0.38, 0.35))
    c.fillPath()
    c.setStrokeColor(col(0.4, 0.16, 0.15))
    c.setLineWidth(3.5)
    c.move(to: CGPoint(x: mx - 52, y: my))
    c.addQuadCurve(to: CGPoint(x: mx + 52, y: my), control: CGPoint(x: mx, y: my - 5))
    c.strokePath()
    if talk > 0 { oval(mx, my - 2, 74, 52 * talk, col(0.16, 0.05, 0.05)) }
    soft(mx, -178, 80, 22, (0.6, 0.38, 0.3, 0.5))
    return CIImage(cgImage: c.makeImage()!).composited(over: bg!)
}
/// A drawn hand good enough for Apple's hand tracker. fingers: thumb to little, true when raised.
/// crack: the thumb presses the bent index finger, whatever `fingers` says about those two.
func testHand(
    _ fingers: [Bool], at o: CGPoint, scale k: Double = 1.2, together: Bool = false, crack: Bool = false, over bg: CIImage
) -> CIImage {
    let c = CGContext(
        data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: o.x, y: o.y)
    c.scaleBy(x: k, y: k)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    let skin = CGColor(red: 0.86, green: 0.66, blue: 0.55, alpha: 1)
    let line = CGColor(red: 0.55, green: 0.35, blue: 0.28, alpha: 1)
    let lite = CGColor(red: 0.93, green: 0.76, blue: 0.66, alpha: 1)
    func stroke(_ p: [(Double, Double)], _ w: Double) {
        for (col, width) in [(line, w + 4), (skin, w), (lite, w * 0.4)] {
            c.setStrokeColor(col)
            c.setLineWidth(width)
            c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
            c.strokePath()
        }
    }
    stroke([(0, -190), (0, -80)], 86)
    let lean = together ? [1.55, 1.60, 1.50, 1.36] : [1.70, 1.60, 1.50, 1.36]
    let base = [(-50.0, 48.0, 118.0), (-17, 62, 138), (17, 58, 128), (48, 40, 98)]
    for (i, b) in base.enumerated() where fingers[i + 1] {
        let x = together && i == 0 ? -46 : b.0
        let d = (cos(lean[i]) * b.2, sin(lean[i]) * b.2)
        stroke([(x, b.1 - 10), (x + d.0 / 2, b.1 + d.1 / 2), (x + d.0, b.1 + d.1)], 27)
    }
    let palm = CGPath(roundedRect: CGRect(x: -68, y: -100, width: 136, height: 170), cornerWidth: 46, cornerHeight: 46, transform: nil)
    c.addPath(palm)
    c.setFillColor(skin)
    c.fillPath()
    c.addPath(palm)
    c.setStrokeColor(line)
    c.setLineWidth(2)
    c.strokePath()
    for (i, b) in base.enumerated() where !fingers[i + 1] && !(crack && i == 0) {
        stroke([(b.0, b.1), (b.0, b.1 + 16), (b.0 * 0.9, b.1 - 40)], 28)
    }
    if crack { stroke([(-50, 44), (-66, 112), (-104, 92)], 27) }
    stroke(
        crack
            ? [(-48, -60), (-100, -4), (-106, 62)] : fingers[0] ? [(-48, -60), (-98, -8), (-128, 44)] : [(-52, -60), (-56, -10), (6, 8)], 32
    )
    return CIImage(cgImage: c.makeImage()!).composited(over: bg)
}
/// A fist on each eye, rubbing.
func cryingPerson(_ t: Double, over bg: CIImage, scale k: Double = 0.8, drop: Double = 0) -> CIImage {
    let fist = [false, false, false, false, false]
    let (x, y) = (8 * sin(t * 14), 5 * cos(t * 14))
    return testHand(
        fist, at: CGPoint(x: 1050 + x, y: 560 - drop + y), scale: k,
        over: testHand(fist, at: CGPoint(x: 870 - x, y: 560 - drop + y), scale: k, over: bg))
}
let openHand = [true, true, true, true, true]
let twoFingers = [false, true, true, false, false]
let pointing = [false, true, false, false, false]
let threeFingers = [false, true, true, true, false]

func save(_ fx: Effect, _ i: CIImage, _ path: String) {
    try! fx.ci.writePNGRepresentation(of: i, to: URL(fileURLWithPath: path), format: .RGBA8, colorSpace: rgb)
}
/// Close-up of the head at double size.
func saveHead(_ fx: Effect, _ i: CIImage, _ path: String) {
    let r = CGRect(x: 660, y: 330, width: 600, height: 600)
    let z = i.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY)).transformed(
        by: CGAffineTransform(scaleX: 2, y: 2))
    try! fx.ci.writePNGRepresentation(of: z, to: URL(fileURLWithPath: path), format: .RGBA8, colorSpace: rgb)
}
func grid(_ shots: [CIImage], _ cols: Int) -> CIImage {
    let rows = (shots.count + cols - 1) / cols
    var s = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 640 * cols, height: 360 * rows))
    for (k, i) in shots.enumerated() {
        s = i.transformed(by: CGAffineTransform(scaleX: 1 / 3, y: 1 / 3)).transformed(
            by: CGAffineTransform(translationX: CGFloat(k % cols) * 640, y: CGFloat(rows - 1 - k / cols) * 360)
        ).composited(over: s)
    }
    return s
}
func freeze(_ fx: Effect, _ i: CIImage) -> CIImage {
    CIImage(cgImage: fx.ci.createCGImage(i, from: full, format: .RGBA8, colorSpace: rgb)!)
}

func renderPreview(to dir: String) {
    let fx = Effect()
    let room = fakeRoom()
    let live = testPerson(bg: room)
    let m = testPerson(bg: nil)
    for _ in 0..<12 { fx.tracker.update(live) }
    print("frontal yaw", fx.tracker.face.yaw)
    let times = [0.4, 0.8, 1.2, 1.6, 2.0, 2.3, 2.6, 2.9, 3.2, 3.6, 4.2, 5.0]
    for (name, plate) in [("moon", nil), ("room", room as CIImage?)] {
        fx.reset()
        var shots: [CIImage] = []
        for f in 0...150 {
            let t = Double(f) / 30
            autoreleasepool {
                let i = fx.render(t: t, live: live, mask: m, plate: plate, clock: 20 + t)
                if times.contains(where: { abs($0 - t) < 0.01 }) { shots.append(freeze(fx, i)) }
            }
        }
        save(fx, grid(shots, 3), "\(dir)/\(name).png")
        save(fx, shots[3], "\(dir)/\(name)-swarm.png")
        save(fx, shots[8], "\(dir)/\(name)-burst.png")
        if name == "moon" {
            save(fx, shots[11], "\(dir)/look.png")
            saveHead(fx, shots[11], "\(dir)/head.png")
        }
    }
    var poses: [CIImage] = []  // turning, tilting, blinking, near and far
    for (turn, tilt, dx, blink, size) in [
        (-0.7, 0.0, 0.0, 0.0, 1.0), (0.7, 0, 0, 0, 1), (0, 0.3, 60, 0, 1), (0, -0.25, -300, 0, 0.75), (0, 0, 0, 0.95, 1),
        (0.3, 0.1, 100, 0, 1.3),
    ] {
        let l = testPerson(turn: turn, tilt: tilt, dx: dx, blink: blink, size: size, bg: room)
        let k = testPerson(turn: turn, tilt: tilt, dx: dx, blink: blink, size: size, bg: nil)
        fx.tracker.reset()
        if blink > 0 {
            let o = testPerson(turn: turn, bg: room)
            for _ in 0..<12 { fx.tracker.update(o) }
        }
        for _ in 0..<12 { fx.tracker.update(l) }
        print(
            "yaw", fx.tracker.face.yaw, "roll", fx.tracker.face.roll, "open", fx.tracker.face.shapeL.x, "conf", fx.tracker.face.confidence)
        fx.reset()
        poses.append(freeze(fx, fx.render(t: 9, live: l, mask: k, plate: nil, clock: 25)))
    }
    save(fx, grid(poses, 3), "\(dir)/poses.png")
}

/// Hand signs and the voice power, played through the real trackers.
func renderPowers(to dir: String) {
    let fx = Effect()
    let me = testPerson(bg: fakeRoom())
    let shape = testPerson(bg: nil)
    var clock = 20.0
    func play(_ seconds: Double, _ shots: [Double], _ frame: (Double) -> CIImage) -> [CIImage] {
        var out: [CIImage] = []
        for n in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            autoreleasepool {
                let i = fx.render(t: 9, live: frame(Double(n) / 30), mask: shape, plate: nil, clock: clock)
                if shots.contains(where: { abs($0 * 30 - Double(n)) < 0.5 }) { out.append(freeze(fx, i)) }
            }
        }
        return out
    }
    for _ in 0..<12 { fx.tracker.update(me) }
    let seal = testHand(twoFingers, at: CGPoint(x: 1130, y: 300), scale: 1.05, together: true, over: me)
    let palm = testHand(openHand, at: CGPoint(x: 1440, y: 470), scale: 1.5, over: me)
    let s = play(6.2, [0.3, 0.75, 1.0, 1.25, 1.5, 1.8, 2.6, 3.3, 3.9, 4.3, 4.7, 5.9]) { $0 < 0.9 ? seal : me }
    save(fx, grid(s, 3), "\(dir)/crows.png")
    save(fx, s[0], "\(dir)/seal.png")
    let b = play(3, [0.6, 0.9, 1.2, 1.6, 2.0, 2.4]) { _ in palm }
    save(fx, grid(b, 3), "\(dir)/fireballs.png")
    save(fx, b[4], "\(dir)/fireball.png")
    _ = play(1, []) { _ in me }
    fx.cast(.blackFlames)
    let a = play(8.2, [0.5, 1.0, 1.4, 2.0, 3.0, 4.0, 5.5, 7.0, 8.1]) { _ in me }
    save(fx, grid(a, 3), "\(dir)/flames.png")
    save(fx, a[4], "\(dir)/amaterasu.png")
    _ = play(1, []) { _ in me }
    fx.cast(.redMoon)
    let m = play(9.2, [0.3, 0.8, 1.1, 1.4, 2.2, 3.5, 5.5, 7.9, 8.4]) { _ in me }
    save(fx, grid(m, 3), "\(dir)/moons.png")
    save(fx, m[6], "\(dir)/tsukuyomi.png")
    fx.cast(.eyes)
    let e = play(5.8, [0.3, 0.5, 1.0, 1.8, 2.75, 3.4, 4.5, 5.1, 5.7]) { _ in me }
    save(fx, grid(e, 3), "\(dir)/eyes.png")
    save(fx, e[2], "\(dir)/sharingan.png")
    save(fx, e[5], "\(dir)/mangekyo.png")
    save(fx, grid([b[4], a[4], m[6], e[5]], 2), "\(dir)/powers.png")
}

/// The second look: Ken Kaneki, his crimson shatter entrance, kagune claw, Rinkaku kagune and "1000 minus 7" kakugan.
func renderKaneki(to dir: String) {
    let fx = Effect()
    let room = fakeRoom()
    let me = testPerson(bg: room)
    let shape = testPerson(bg: nil)
    var clock = 20.0
    func play(_ seconds: Double, _ shots: [Double], _ frame: (Double) -> CIImage) -> [CIImage] {
        var out: [CIImage] = []
        for n in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            autoreleasepool {
                let i = fx.render(t: 9, live: frame(Double(n) / 30), mask: shape, plate: nil, clock: clock)
                if shots.contains(where: { abs($0 * 30 - Double(n)) < 0.5 }) { out.append(freeze(fx, i)) }
            }
        }
        return out
    }
    for _ in 0..<12 { fx.tracker.update(me) }
    let palm = testHand(openHand, at: CGPoint(x: 1440, y: 330), scale: 1.2, over: me)
    _ = play(1, []) { _ in me }
    fx.cast(.becomeKaneki)
    let v = play(4.0, [0.06, 0.4, 0.9, 1.2, 1.5, 1.8, 2.3, 3.0, 3.8]) { _ in me }
    save(fx, grid(v, 3), "\(dir)/kaneki-entrance.png")
    save(fx, v[4], "\(dir)/kaneki-break.png")
    save(fx, v[8], "\(dir)/kaneki.png")
    saveHead(fx, v[8], "\(dir)/kaneki-head.png")
    let w = play(3, [0.6, 1.0, 2.4]) { _ in palm }
    save(fx, w[2], "\(dir)/kaneki-claw.png")
    _ = play(1, []) { _ in me }
    fx.cast(.kagune)
    let z = play(9.2, [1.0, 3.0, 5.0]) { _ in me }
    save(fx, z[1], "\(dir)/kaneki-kagune.png")
    fx.cast(.kakugan)
    let k = play(5.8, [1.0, 2.6, 4.0]) { _ in me }
    save(fx, k[1], "\(dir)/kaneki-kakugan.png")
    var poses: [CIImage] = []
    for (turn, tilt) in [(-0.55, 0.0), (0.55, 0.0), (0.0, 0.25)] {
        let l = testPerson(turn: turn, tilt: tilt, bg: room)
        let m = testPerson(turn: turn, tilt: tilt, bg: nil)
        fx.tracker.reset()
        for _ in 0..<12 { fx.tracker.update(l) }
        _ = fx.render(t: 9, live: l, mask: m, plate: nil, clock: clock + 4)  // flush pendingLive
        poses.append(freeze(fx, fx.render(t: 9, live: l, mask: m, plate: nil, clock: clock + 5)))
    }
    save(fx, grid(poses, 3), "\(dir)/kaneki-poses.png")
}

/// The third look: Chud, his entrance and his two phrases. The tracker does not see drawn fists, so the change is started directly.
func renderChud(to dir: String) {
    let fx = Effect()
    let room = fakeRoom()
    let me = testPerson(bg: room)
    let shape = testPerson(bg: nil)
    var clock = 20.0
    func play(_ seconds: Double, _ shots: [Double], _ frame: (Double) -> CIImage) -> [CIImage] {
        var out: [CIImage] = []
        for n in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            autoreleasepool {
                let i = fx.render(t: 9, live: frame(Double(n) / 30), mask: shape, plate: nil, clock: clock)
                if shots.contains(where: { abs($0 * 30 - Double(n)) < 0.5 }) { out.append(freeze(fx, i)) }
            }
        }
        return out
    }
    func crying(_ t: Double) -> CIImage { cryingPerson(t, over: me) }
    for _ in 0..<12 { fx.tracker.update(me) }
    _ = play(1, []) { _ in me }
    let w = play(1.2, [0.1, 0.5]) { crying($0) }
    save(fx, grid(w, 2), "\(dir)/chud-crying.png")
    if !fx.busy { fx.cast(.becomeChud) }
    let v = play(4.5, [0.03, 0.3, 0.6, 0.9, 1.2, 1.5, 2.0, 3.0, 4.2]) { _ in me }
    save(fx, grid(v, 3), "\(dir)/chud-entrance.png")
    save(fx, v[8], "\(dir)/chud.png")
    saveHead(fx, v[8], "\(dir)/chud-head.png")
    save(fx, play(1, [0.8]) { _ in crying(0.6) }[0], "\(dir)/chud-hand.png")
    _ = play(10, []) { _ in me }
    fx.cast(.nothing)
    let n = play(9.2, [0.5, 0.9, 1.6, 3.0, 5.5, 8.3]) { _ in me }
    save(fx, grid(n, 3), "\(dir)/chud-nothings.png")
    save(fx, n[4], "\(dir)/chud-nothing.png")
    fx.cast(.billions)
    let press = testHand(openHand, at: CGPoint(x: 1534, y: 330), scale: 0.9, over: me)
    let wait = play(3, [2.5]) { _ in me }
    let b = wait + play(10.4, [0.17, 0.5, 1.8, 3.0, 3.42, 3.8, 5.9, 9.0]) { $0 < 0.4 ? press : me }
    print("a hand pressed the button:", fx.pressedAt != nil, "over:", !fx.busy)
    save(fx, grid(b, 3), "\(dir)/chud-buttons.png")
    save(fx, b[3], "\(dir)/chud-billions.png")
    var poses: [CIImage] = []
    for (turn, tilt, blink, talk, size) in [
        (-0.6, 0.0, 0.0, 0.0, 1.0), (0.6, 0, 0, 0, 1), (0, 0.25, 0, 0.5, 1), (0, 0, 0.95, 0, 1), (0, 0, 0.4, 1, 1), (0.2, -0.1, 0, 0, 1.3),
    ] {
        let l = testPerson(turn: turn, tilt: tilt, blink: blink, talk: talk, size: size, bg: room)
        let k = testPerson(turn: turn, tilt: tilt, blink: blink, size: size, bg: nil)
        fx.tracker.reset()
        if blink > 0 { for _ in 0..<12 { fx.tracker.update(me) } }
        for _ in 0..<12 { fx.tracker.update(l) }
        print("talk", talk, "mouth", fx.tracker.face.mouth)
        for _ in 0..<2 { _ = fx.render(t: 9, live: l, mask: k, plate: nil, clock: clock) }
        poses.append(freeze(fx, fx.render(t: 9, live: l, mask: k, plate: nil, clock: clock)))
    }
    save(fx, grid(poses, 3), "\(dir)/chud-poses.png")
}

/// One picture that explains every gesture. Each drawn hand goes through the real trackers, and the right-hand picture is what then happened.
func renderGestures(to path: String) -> Bool {
    let fx = Effect()
    let me = testPerson(bg: fakeRoom())
    let shape = testPerson(bg: nil)
    var clock = 20.0
    func play(_ seconds: Double, _ frame: (Double) -> CIImage) -> CIImage {
        var o = me
        for n in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            autoreleasepool { o = fx.render(t: 9, live: frame(Double(n) / 30), mask: shape, plate: nil, clock: clock) }
        }
        return freeze(fx, o)
    }
    func crying(_ t: Double) -> CIImage { cryingPerson(t, over: me) }
    let side = CGPoint(x: 1290, y: 400)
    let seal = testHand(twoFingers, at: CGPoint(x: 1230, y: 400), together: true, over: me)
    let crack = testHand([false, false, true, true, true], at: side, crack: true, over: me)
    let palm = testHand(openHand, at: side, over: me)
    let three = testHand(threeFingers, at: side, over: me)
    let fist = testHand([false, false, false, false, false], at: side, over: me)
    let flat = [false, true, true, true, true]
    let both = testHand(
        flat, at: CGPoint(x: 1075, y: 340), scale: 0.85, over: testHand(flat, at: CGPoint(x: 845, y: 340), scale: 0.85, over: me))

    struct Card {
        let who: String, title: String, how: [String], result: String, seen: CIImage, after: CIImage, hands: [Hand], good: Bool
    }
    var cards: [Card] = []
    /// Holds the gesture for a while, checks what the app made of it, then lets `later` seconds pass.
    func card(
        _ who: String, _ title: String, _ how: [String], _ result: String, as look: Effect.Look, hold: Double = 0.8, later: Double,
        keep: Bool = false, force: Effect.Power? = nil, expect: () -> Bool, _ hand: (Double) -> CIImage
    ) {
        fx.reset()
        fx.tracker.reset()
        for _ in 0..<12 { fx.tracker.update(me) }
        _ = play(0.5) { _ in me }
        if look != .itachi {
            fx.cast(look == .chud ? .becomeChud : .becomeKaneki)
            _ = play(look == .chud ? 11 : 4) { _ in me }
        }
        let still = freeze(fx, hand(0.5))
        let tracker = HandTracker()
        tracker.update(still)
        if let force { fx.cast(force) }  // for hands the tracker cannot see when they are drawn
        _ = play(hold, hand)
        let good = expect()
        print(good ? "ok  " : "FAIL", title, "| poses", tracker.hands.map(\.pose), "| busy", fx.busy, "ball", fx.ballLevel)
        let after = play(later) { keep ? hand($0) : me }
        cards.append(
            Card(
                who: who, title: title, how: how, result: result, seen: still, after: after, hands: tracker.hands, good: good)
        )
    }
    let quiet = { !fx.busy && fx.ballLevel == 0 && fx.look == .itachi }
    card(
        "ANY LOOK", "Cry: two fists on your eyes", ["A fist on each eye, both at once.", "Rub them like a crying baby"], "You become Chud",
        as: .itachi,
        hold: 1, later: 4, force: .becomeChud, expect: { fx.busy }, crying)
    card(
        "ANY LOOK", "Knuckle crack", ["Thumb presses the bent index finger,", "other fingers open. Not on your face"], "You become Kaneki",
        as: .itachi, later: 4, expect: { fx.busy }
    ) { _ in crack }
    card(
        "ANY LOOK", "Two fingers together", ["Index and middle up, touching,", "near your face. Hold half a second"],
        "Crows, then you are Itachi", as: .itachi, later: 0.55, expect: { fx.busy }
    ) { _ in seal }
    card(
        "AS ITACHI", "Open palm", ["All fingers spread, facing the camera.", "Hold it still"], "A fireball in your hand", as: .itachi,
        hold: 1,
        later: 1.5, keep: true, expect: { fx.ballLevel > 0 }
    ) { _ in palm }
    card(
        "AS KANEKI", "Open palm", ["The same open hand"], "A crimson claw over your hand", as: .kaneki, hold: 1, later: 1.5, keep: true,
        expect: { fx.ballLevel > 0 }
    ) { _ in palm }
    card(
        "AS KANEKI", "Three fingers up", ["Index, middle and ring up,", "thumb and little finger folded"], "Kagune tentacles", as: .kaneki,
        later: 3, expect: { fx.busy }
    ) { _ in three }
    card(
        "AS CHUD", "Cry again", ["The same two fists"], "Nothing ever happens", as: .chud, hold: 1, later: 5, force: .becomeChud,
        expect: { fx.busy }, crying)
    card(
        "NOT A GESTURE", "Both hands on your face", ["Open hands, or leaning on them.", "Only two fists on the eyes count"],
        "Nothing changes",
        as: .itachi, hold: 1.5, later: 0.1, keep: true, expect: quiet
    ) { _ in both }
    card(
        "NOT A GESTURE", "Fist", ["Also pointing, waving", "or a peace sign with a gap"], "Nothing changes", as: .itachi, hold: 1.5,
        later: 0.1,
        keep: true, expect: quiet
    ) { _ in fist }

    // the sheet
    let (cw, ch, gap, top) = (900.0, 392.0, 24.0, 130.0)
    let rows = (cards.count + 2) / 2  // the spoken words take the last place
    let size = CGSize(width: cw * 2 + gap * 3, height: top + Double(rows) * (ch + gap))
    let c = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    func text(_ s: String, _ x: Double, _ y: Double, _ pt: CGFloat, _ weight: NSFont.Weight = .regular, _ col: NSColor = .black) {
        (s as NSString).draw(
            at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: pt, weight: weight), .foregroundColor: col])
    }
    let grey = NSColor(white: 0.38, alpha: 1)
    c.setFillColor(gray: 0.93, alpha: 1)
    c.fill(CGRect(origin: .zero, size: size))
    text("Gestures", gap, size.height - 66, 44, .bold)
    text(
        "Left: a drawn hand, with the finger points the app finds (it misses drawn fists). Right: what you get.", gap, size.height - 108,
        24, .regular,
        grey)
    func place(_ k: Int) -> CGRect {
        CGRect(
            x: gap + Double(k % 2) * (cw + gap), y: size.height - top - Double(k / 2) * (ch + gap) - ch, width: cw, height: ch)
    }
    func panel(_ r: CGRect) {
        c.setFillColor(gray: 1, alpha: 1)
        c.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
        c.fillPath()
    }
    let crop = CGRect(x: 620, y: 220, width: 960, height: 540)
    for (k, d) in cards.enumerated() {
        let r = place(k)
        panel(r)
        let no = d.who == "NOT A GESTURE"
        text(d.who, r.minX + 18, r.maxY - 32, 16, .bold, no ? .systemGray : NSColor(red: 0.75, green: 0.08, blue: 0.08, alpha: 1))
        text(d.title, r.minX + 18, r.maxY - 66, 28, .bold)
        for (i, l) in d.how.enumerated() { text(l, r.minX + 18, r.minY + 34 - Double(i) * 24, 18, .regular, grey) }
        text(d.result, r.minX + 462, r.minY + 30, 22, .semibold)
        let a = CGRect(x: r.minX + 18, y: r.minY + 68, width: 426, height: 240)
        let b = a.offsetBy(dx: 438, dy: 0)
        c.draw(fx.ci.createCGImage(d.seen, from: crop, format: .RGBA8, colorSpace: rgb)!, in: a)
        c.draw(fx.ci.createCGImage(d.after, from: full, format: .RGBA8, colorSpace: rgb)!, in: b)
        c.saveGState()
        c.clip(to: a)
        func at(_ p: SIMD2<Float>) -> CGPoint {  // frame heights to the cropped picture
            let s = a.width / crop.width
            return CGPoint(x: a.minX + (Double(p.x) * Double(H) - crop.minX) * s, y: a.minY + (Double(p.y) * Double(H) - crop.minY) * s)
        }
        for h in d.hands {
            c.setStrokeColor(CGColor(red: 0, green: 0.45, blue: 1, alpha: 1))
            c.setLineWidth(2.5)
            for f in Hand.chains {
                let p = f.compactMap { h.joints[$0].map(at) }
                if p.count > 1 {
                    c.addLines(between: p)
                    c.strokePath()
                }
            }
            c.setFillColor(CGColor(red: 1, green: 0.85, blue: 0, alpha: 1))
            for p in h.joints.values.map(at) { c.fillEllipse(in: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)) }
        }
        c.restoreGState()
    }
    let v = place(cards.count)
    panel(v)
    text("NO HANDS NEEDED", v.minX + 18, v.maxY - 32, 16, .bold, NSColor(red: 0.75, green: 0.08, blue: 0.08, alpha: 1))
    text("Or just say it", v.minX + 18, v.maxY - 66, 28, .bold)
    for (i, (say, does)) in [
        ("Nothing ever happens", "Chud, then the flat chart"), ("Billions must die", "Chud, then the red button"),
        ("Hypergamy", "The small teacher"),
        ("Канеки / Я гуль", "Kaneki"), ("1000 минус 7", "Kaneki: red eye close-up"), ("Кагуне", "Kaneki: tentacles"), ("Итачи", "Itachi"),
        ("Amaterasu", "Itachi: black flames"), ("Tsukuyomi", "Itachi: red moon world"), ("Sharingan", "Itachi: eye close-up"),
    ].enumerated() {
        text(say, v.minX + 18, v.maxY - 108 - Double(i) * 31, 20, .semibold)
        text(does, v.minX + 400, v.maxY - 108 - Double(i) * 31, 20, .regular, grey)
    }
    save(fx, CIImage(cgImage: c.makeImage()!), path)
    return cards.allSatisfy(\.good)
}

/// The fourth look: the small teacher, his lesson, the pointer on a real finger, and the other page.
func renderTeacher(to dir: String) {
    let fx = Effect()
    let room = fakeRoom()
    let me = testPerson(bg: room)
    let shape = testPerson(bg: nil)
    var clock = 20.0
    func play(_ seconds: Double, _ shots: [Double], _ frame: (Double) -> CIImage) -> [CIImage] {
        var out: [CIImage] = []
        for n in 0..<Int(seconds * 30) {
            clock += 1.0 / 30
            autoreleasepool {
                let i = fx.render(t: 9, live: frame(Double(n) / 30), mask: shape, plate: nil, clock: clock)
                if shots.contains(where: { abs($0 * 30 - Double(n)) < 0.5 }) { out.append(freeze(fx, i)) }
            }
        }
        return out
    }
    for _ in 0..<12 { fx.tracker.update(me) }
    _ = play(1, []) { _ in me }
    fx.cast(.hypergamy)
    var v = play(4, [0.5, 1.4, 1.9, 2.5, 3.5]) { _ in me }
    save(fx, v[4], "\(dir)/teacher.png")
    let finger = testHand(pointing, at: CGPoint(x: 1500, y: 500), over: me)
    _ = play(0.5, []) { _ in finger }
    v += play(1, [0.9]) { s in testHand(pointing, at: CGPoint(x: 1500 - 150 * s, y: 500 - 150 * s), over: me) }
    let tilted = testPerson(turn: 0.5, tilt: 0.25, dx: -250, talk: 1, bg: room)
    v += play(1, [0.9]) { _ in tilted }
    fx.cast(.nothing)
    v += play(2, [0.1, 1.5]) { _ in me }
    save(fx, grid(v, 3), "\(dir)/teacher-lesson.png")
    save(fx, v[8], "\(dir)/teacher-nothing.png")
}
