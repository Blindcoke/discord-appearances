import AppKit
import CoreImage

// MARK: Offline preview: itachi-cam --render OUTDIR [person.png]
func fakeRoom() -> CIImage {
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: 0.75, green: 0.72, blue: 0.66, alpha: 1)); c.fill(full)
    c.setFillColor(CGColor(red: 0.5, green: 0.65, blue: 0.8, alpha: 1)); c.fill(CGRect(x: 1350, y: 500, width: 350, height: 420))
    c.setFillColor(CGColor(red: 0.4, green: 0.28, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 100, y: 0, width: 420, height: 760))
    return CIImage(cgImage: c.makeImage()!)
}
func fakePerson(_ body: CGColor, _ head: CGColor, bg: CIImage?) -> CIImage {
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if bg == nil { c.setFillColor(gray: 0, alpha: 1); c.fill(full) }
    c.setFillColor(body); c.addPath(CGPath(roundedRect: CGRect(x: 610, y: -200, width: 700, height: 620), cornerWidth: 200, cornerHeight: 200, transform: nil)); c.fillPath()
    c.setFillColor(head); c.fillEllipse(in: CGRect(x: 800, y: 380, width: 320, height: 420))
    let i = CIImage(cgImage: c.makeImage()!); return bg.map { i.composited(over: $0) } ?? i
}
func renderPreview(to dir: String) {
    let fx = Effect(), room = fakeRoom()
    let live = fakePerson(CGColor(red: 0.2, green: 0.35, blue: 0.6, alpha: 1), CGColor(red: 0.85, green: 0.65, blue: 0.52, alpha: 1), bg: room)
    let white = CGColor(gray: 1, alpha: 1), m = fakePerson(white, white, bg: nil)
    for (name, plate) in [("room", room as CIImage?), ("moon", nil)] {
        fx.reset(); var sheet = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1440)), worst = 0.0, total = 0.0, n = 0
        let shots = [0.5, 1.0, 1.5, 1.9, 2.2, 2.5, 2.8, 3.1, 3.4, 3.8, 4.3, 5.0]
        for f in 0...150 {
            let t = Double(f) / 30, t0 = CACurrentMediaTime()
            _ = fx.mask(live) // include real segmentation cost in timing
            let cg = fx.ci.createCGImage(fx.render(t: t, live: live, mask: m, plate: plate), from: full)!
            let d = (CACurrentMediaTime() - t0) * 1000; if f > 5 { worst = max(worst, d); total += d; n += 1 }
            if let k = shots.firstIndex(where: { abs($0 - t) < 0.01 }) {
                sheet = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 1 / 3, y: 1 / 3)).transformed(by: CGAffineTransform(translationX: CGFloat(k % 3) * 640, y: CGFloat(3 - k / 3) * 360)).composited(over: sheet)
            }
        }
        try! fx.ci.writePNGRepresentation(of: sheet, to: URL(fileURLWithPath: "\(dir)/\(name).png"), format: .RGBA8, colorSpace: rgb)
        print(name, "avg ms", total / Double(n), "worst ms", worst)
    }
}
