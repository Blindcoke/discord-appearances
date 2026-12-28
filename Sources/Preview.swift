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

/// A shaded, drawn face good enough for Apple's face tracker. turn: -1...1, blink: 0...1
func testPerson(turn: Double = 0, tilt: Double = 0, dx: Double = 0, blink: Double = 0, size: Double = 1, bg: CIImage?) -> CIImage {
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
    soft(mx, -178, 80, 22, (0.6, 0.38, 0.3, 0.5))
    return CIImage(cgImage: c.makeImage()!).composited(over: bg!)
}
/// A drawn hand good enough for Apple's hand tracker. fingers: thumb to little, true when raised.
func testHand(_ fingers: [Bool], at o: CGPoint, scale k: Double = 1.2, together: Bool = false, over bg: CIImage) -> CIImage {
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
    for (i, b) in base.enumerated() where !fingers[i + 1] { stroke([(b.0, b.1), (b.0, b.1 + 16), (b.0 * 0.9, b.1 - 40)], 28) }
    stroke(fingers[0] ? [(-48, -60), (-98, -8), (-128, 44)] : [(-52, -60), (-56, -10), (6, 8)], 32)
    return CIImage(cgImage: c.makeImage()!).composited(over: bg)
}
let openHand = [true, true, true, true, true]
let twoFingers = [false, true, true, false, false]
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
