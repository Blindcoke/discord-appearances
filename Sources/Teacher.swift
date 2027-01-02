import AppKit
import simd

/// The fourth look: a small Chud standing at a whiteboard. His head is the drawing from `Chud.swift`; the rest is painted here.
enum TeacherArt {
    private static let ink = NSColor(white: 0.16, alpha: 1)
    private static let wood = NSColor(red: 0.36, green: 0.20, blue: 0.13, alpha: 1)
    private static let men = NSColor(red: 0.68, green: 0.10, blue: 0.26, alpha: 1)
    private static let women = NSColor(red: 0.12, green: 0.60, blue: 0.78, alpha: 1)

    private static func paint(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
        let c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setLineCap(.round)
        c.setLineJoin(.round)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()!
    }
    private static func text(
        _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ fonts: [String] = ["MarkerFelt-Wide"], _ col: NSColor = ink
    ) {
        let f = fonts.lazy.compactMap { NSFont(name: $0, size: size) }.first ?? NSFont.boldSystemFont(ofSize: size)
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: col])
        a.draw(at: CGPoint(x: x - a.size().width / 2, y: y))
    }
    private static func shape(_ c: CGContext, _ p: CGPath, _ fill: NSColor, _ line: CGFloat = 4) {
        c.addPath(p)
        c.setFillColor(fill.cgColor)
        c.fillPath()
        c.addPath(p)
        c.setStrokeColor(ink.cgColor)
        c.setLineWidth(line)
        c.strokePath()
    }

    /// The classroom, without the lecturer: wall, whiteboard, desk.
    static func room() -> CGImage {
        paint(W, H) { c in
            c.setFillColor(CGColor(red: 0.95, green: 0.945, blue: 0.92, alpha: 1))
            c.fill(full)
            c.setFillColor(CGColor(red: 0.87, green: 0.84, blue: 0.78, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: W, height: 130))
            c.setStrokeColor(ink.cgColor)
            c.setLineWidth(3)
            c.move(to: CGPoint(x: 0, y: 130))
            c.addLine(to: CGPoint(x: W, y: 130))
            c.strokePath()
            shape(c, CGPath(rect: CGRect(x: 636, y: 316, width: 1228, height: 738), transform: nil), wood)
            shape(c, CGPath(rect: CGRect(x: 664, y: 344, width: 1172, height: 682), transform: nil), .white, 3)
            shape(c, CGPath(rect: CGRect(x: 1120, y: 300, width: 260, height: 18), transform: nil), wood, 3)
            // desk, apple, mug
            shape(c, CGPath(rect: CGRect(x: 1380, y: -20, width: 600, height: 190), transform: nil), wood)
            shape(
                c, CGPath(rect: CGRect(x: 1360, y: 165, width: 620, height: 24), transform: nil),
                wood.blended(withFraction: 0.18, of: .white)!)
            shape(c, CGPath(ellipseIn: CGRect(x: 1700, y: 205, width: 44, height: 46), transform: nil), .clear, 9)
            shape(
                c, CGPath(roundedRect: CGRect(x: 1600, y: 189, width: 118, height: 84), cornerWidth: 8, cornerHeight: 8, transform: nil),
                .white)
            text("#1", 1659, 231, 28)
            text("Teacher", 1659, 202, 26)
            let red = NSColor(red: 0.85, green: 0.12, blue: 0.12, alpha: 1)
            let apple = CGMutablePath()
            apple.move(to: CGPoint(x: 1480, y: 246))
            apple.addCurve(to: CGPoint(x: 1480, y: 191), control1: CGPoint(x: 1535, y: 276), control2: CGPoint(x: 1522, y: 180))
            apple.addCurve(to: CGPoint(x: 1480, y: 246), control1: CGPoint(x: 1438, y: 180), control2: CGPoint(x: 1425, y: 276))
            shape(c, apple, red)
            c.setLineWidth(5)
            c.move(to: CGPoint(x: 1480, y: 244))
            c.addQuadCurve(to: CGPoint(x: 1490, y: 272), control: CGPoint(x: 1480, y: 262))
            c.strokePath()
            shape(
                c, CGPath(ellipseIn: CGRect(x: 1490, y: 258, width: 30, height: 14), transform: nil),
                NSColor(red: 0.3, green: 0.6, blue: 0.2, alpha: 1), 3)
        }
    }

    private static func person(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ col: NSColor, dress: Bool) {
        c.setFillColor(col.cgColor)
        c.fillEllipse(in: CGRect(x: x - 5.5, y: y + 10, width: 11, height: 11))
        if dress {
            c.addLines(between: [
                CGPoint(x: x - 5, y: y + 8), CGPoint(x: x + 5, y: y + 8), CGPoint(x: x + 12, y: y - 10), CGPoint(x: x - 12, y: y - 10),
            ])
            c.fillPath()
        } else {
            c.fill(CGRect(x: x - 10, y: y - 6, width: 20, height: 14))
        }
        c.fill(CGRect(x: x - 6, y: y - 23, width: 5, height: 18))
        c.fill(CGRect(x: x + 1, y: y - 23, width: 5, height: 18))
    }
    /// The lesson. Arrows are revealed from where they start, so each half is drawn on the board as he talks.
    static func chart() -> CGImage {
        paint(W, H) { c in
            text("HYPERGAMY", 1250, 922, 84)
            text("WHOM MEN WOULD HAPPILY PARTNER WITH", 925, 884, 23)
            text("WHOM WOMEN WOULD HAPPILY PARTNER WITH", 1575, 884, 23)
            func row(_ i: Int) -> CGFloat { 848 - CGFloat(i) * 53 }
            func arrow(_ x0: CGFloat, _ i: Int, _ x1: CGFloat, _ j: Int, _ col: NSColor) {
                let a = CGPoint(x: x0, y: row(i))
                let b = CGPoint(x: x1, y: row(j))
                let n = atan2(b.y - a.y, b.x - a.x)
                c.setStrokeColor(col.cgColor)
                c.setFillColor(col.cgColor)
                c.setLineWidth(2.6)
                c.move(to: a)
                c.addLine(to: b)
                c.strokePath()
                c.addLines(between: [b] + [2.75, -2.75].map { CGPoint(x: b.x + cos(n + $0) * 15, y: b.y + sin(n + $0) * 15) })
                c.fillPath()
            }
            for i in 0..<8 {
                person(c, 730, row(i), men, dress: false)
                person(c, 1120, row(i), ink, dress: true)
                person(c, 1380, row(i), ink, dress: false)
                person(c, 1770, row(i), women, dress: true)
                for j in max(0, i - 2)...min(7, i + 1) { arrow(755, i, 1095, j, men) }
                for j in 0...1 { arrow(1745, i, 1405, j, women) }
            }
            text("Anything above the arrow is a catch,", 1250, 396, 29)
            text("anything below is settling", 1250, 358, 29)
        }
    }
    static func nothing() -> CGImage {
        paint(W, H) { _ in
            let hand = ["BradleyHandITCTT-Bold", "MarkerFelt-Wide"]
            text("Nothing", 1090, 800, 150, hand)
            text("Ever", 1180, 610, 150, hand)
            text("happens", 1360, 420, 150, hand)
        }
    }

    /// A soft little body, 640 x 640 for half a frame height: feet at y 40, neck at 550. The pointing arm is drawn by the shader.
    static func body() -> CGImage {
        paint(640, 640) { c in
            func soft(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ a: CGFloat) {
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.scaleBy(x: rx, y: ry)
                let g = CGGradient(
                    colorsSpace: rgb, colors: [CGColor(gray: 0.45, alpha: a), CGColor(gray: 0.45, alpha: 0)] as CFArray, locations: nil)!
                c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
                c.restoreGState()
            }
            func part(_ p: CGPath, _ shade: () -> Void) {
                shape(c, p, NSColor(white: 0.965, alpha: 1), 9)
                c.saveGState()
                c.addPath(p)
                c.clip()
                shade()
                c.restoreGState()
            }
            for s in [-1.0, 1] as [CGFloat] {  // stubby legs with round feet
                let leg = CGMutablePath()
                leg.addRoundedRect(in: CGRect(x: 320 + s * 62 - 48, y: 48, width: 96, height: 170), cornerWidth: 44, cornerHeight: 44)
                part(leg) { soft(320 + s * 62 + 40, 120, 60, 110, 0.5) }
                let foot = CGPath(ellipseIn: CGRect(x: 320 + s * 78 - 66, y: 40, width: 132, height: 64), transform: nil)
                part(foot) { soft(320 + s * 78 + 20, 44, 90, 34, 0.5) }
            }
            let t = CGMutablePath()  // a pear
            t.move(to: CGPoint(x: 262, y: 556))
            t.addCurve(to: CGPoint(x: 158, y: 270), control1: CGPoint(x: 252, y: 450), control2: CGPoint(x: 168, y: 410))
            t.addCurve(to: CGPoint(x: 320, y: 128), control1: CGPoint(x: 150, y: 160), control2: CGPoint(x: 220, y: 128))
            t.addCurve(to: CGPoint(x: 482, y: 270), control1: CGPoint(x: 420, y: 128), control2: CGPoint(x: 490, y: 160))
            t.addCurve(to: CGPoint(x: 378, y: 556), control1: CGPoint(x: 472, y: 410), control2: CGPoint(x: 388, y: 450))
            t.closeSubpath()
            part(t) {
                soft(470, 260, 110, 230, 0.55)
                soft(175, 230, 70, 180, 0.35)
                soft(320, 120, 190, 70, 0.5)
                soft(320, 560, 90, 70, 0.55)
            }
            c.setStrokeColor(ink.cgColor)
            c.setLineWidth(6)
            c.addArc(center: CGPoint(x: 322, y: 236), radius: 9, startAngle: .pi * 1.1, endAngle: .pi * 1.9, clockwise: false)  // belly button
            c.strokePath()
            let arm = CGMutablePath()  // the other hand rests on his belly
            arm.move(to: CGPoint(x: 212, y: 420))
            arm.addCurve(to: CGPoint(x: 262, y: 262), control1: CGPoint(x: 120, y: 350), control2: CGPoint(x: 150, y: 258))
            arm.addCurve(to: CGPoint(x: 268, y: 318), control1: CGPoint(x: 312, y: 258), control2: CGPoint(x: 312, y: 318))
            arm.addCurve(to: CGPoint(x: 232, y: 376), control1: CGPoint(x: 222, y: 318), control2: CGPoint(x: 212, y: 340))
            c.addPath(arm)
            c.setFillColor(gray: 0.965, alpha: 1)
            c.fillPath()
            c.addPath(arm)
            c.setLineWidth(8)
            c.strokePath()
        }
    }
    static func bow() -> CGImage {
        paint(200, 120) { c in
            let red = NSColor(red: 0.80, green: 0.10, blue: 0.12, alpha: 1)
            for s in [-1.0, 1] as [CGFloat] {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: 100, y: 60))
                p.addQuadCurve(to: CGPoint(x: 100 + s * 84, y: 104), control: CGPoint(x: 100 + s * 40, y: 96))
                p.addQuadCurve(to: CGPoint(x: 100 + s * 84, y: 16), control: CGPoint(x: 100 + s * 98, y: 60))
                p.addQuadCurve(to: CGPoint(x: 100, y: 60), control: CGPoint(x: 100 + s * 40, y: 24))
                shape(c, p, red, 7)
            }
            shape(c, CGPath(ellipseIn: CGRect(x: 80, y: 40, width: 40, height: 40), transform: nil), red, 7)
        }
    }

    // MARK: Movement, in frame heights

    static let feet = SIMD2<Float>(0.33, 0.075), headSize: Float = 0.098
    /// Where he points when the wearer's hands are down: along with what is being drawn, then back and forth.
    static func pointing(_ t: Double, page: Int) -> SIMD2<Float> {
        let steps: [(Double, Float, Float)] =
            page == 1
            ? [
                (0, 0.78, 0.80), (0.4, 0.82, 0.80), (1.4, 1.20, 0.80), (1.7, 0.96, 0.62), (2.5, 1.24, 0.62), (2.8, 1.02, 0.45),
                (4, 1.50, 0.45), (5, 1.22, 0.60),
            ]
            : [
                (0, 0.90, 0.86), (0.4, 0.92, 0.87), (1.2, 1.40, 0.87), (1.6, 0.70, 0.76), (2.9, 0.94, 0.58), (4.2, 1.00, 0.44),
                (4.8, 1.62, 0.74),
                (6.2, 1.44, 0.66), (7.5, 1.31, 0.79), (8.2, 0.88, 0.37), (9.4, 1.42, 0.37), (11, 1.31, 0.77), (13, 0.84, 0.66),
            ]
        var at = steps.last!
        if t < at.0, let k = steps.lastIndex(where: { $0.0 <= t }) {
            let (a, b) = (steps[k], steps[k + 1])
            let m = Float(smooth(a.0, b.0, t))
            at = (t, a.1 + (b.1 - a.1) * m, a.2 + (b.2 - a.2) * m)
        } else if page == 0 {  // the lecture goes on
            let side = Float(0.5 + 0.5 * tanh(3 * sin((t - 13) * 0.5 - .pi / 2)))
            at = (t, 0.84 + 0.50 * side, 0.66 + 0.10 * side)
        }
        return SIMD2(at.1, at.2 + 0.012 * Float(sin(t * 5)))
    }
}

/// Compiled together with the other shaders.
let teacherShaderSource = """

    // teach: pointer tip xy, seconds since the lesson began, page | teacher: feet xy, stretch, lean
    fragment PO teacherFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> room [[texture(0)]], texture2d<float> lesson [[texture(1)]], texture2d<float> body [[texture(2)]],
       texture2d<float> bow [[texture(3)]], texture2d<float> head [[texture(4)]], texture2d<float> headM [[texture(5)]]){
      float2 p=in.uv*float2(ASPECT,1); float3 c=room.sample(smp,in.uv).rgb; float t=u.teach.z, T=u.time.y; PO o;
      // the lesson is written on the board: title, then each half from where its arrows start, then the moral
      float seen; if(u.teach.w>.5){ float line=p.y>.72?0.:p.y>.55?1.:2.; seen=smoothstep(0.,.03,(t-.4-1.2*line)*.62-(p.x-.72-.10*line)); }
      else if(p.y>.852) seen=smoothstep(0.,.03,(t-.4)*.75-(p.x-.88)); else if(p.y<.405) seen=smoothstep(0.,.03,(t-8.2)*.6-(p.x-.80));
      else if(p.x<1.157) seen=p.y>.81?smoothstep(1.2,1.6,t):max(smoothstep(0.,.03,(t-1.6)*.16-(p.x-.69)),smoothstep(1.3,1.7,t)*step(1.018,p.x));
      else seen=p.y>.81?smoothstep(4.3,4.7,t):max(smoothstep(0.,.03,(t-4.8)*.16-(1.625-p.x)),smoothstep(4.4,4.8,t)*step(p.x,1.297));
      float4 l=lesson.sample(smp,in.uv)*seen; c=c*(1-l.a)+l.rgb;
      // body: feet stay planted while he breathes, bounces and leans
      float2 f=u.teacher.xy; float2 q=p-f; c*=1-.28*smoothstep(1.,.3,length(q/float2(.15,.022)));
      q.y/=u.teacher.z; q.x=(q.x-u.teacher.w*q.y)*sqrt(u.teacher.z); float2 buv=(q*1280.+float2(320,40))/640.;
      float cover=0; if(all(buv>0.)&&all(buv<1.)){ float4 b=body.sample(smp,buv); c=c*(1-b.a)+b.rgb; cover=b.a; }
      float2 chest=f+float2(u.teacher.w*.30,.302*u.teacher.z); 
      float hm=headM.sample(smp,in.uv).r; c=mix(c,head.sample(smp,in.uv).rgb,hm); cover=max(cover,hm);
      float2 w=(p-chest-float2(0,.012))*1280./float2(200,120)*1.15+.5; if(all(w>0.)&&all(w<1.)){ float4 b=bow.sample(smp,w); c=c*(1-b.a)+b.rgb; cover=max(cover,b.a); }
      // the arm and the long grey pointer
      float2 a=chest+float2(.062,-.03), d=u.teach.xy-a; float2 dir=normalize(d+1e-4); float2 h=a+dir*min(.115,length(d)*.5)+float2(0,-.01); float2 e=h-a; float k=saturate(dot(p-a,e)/dot(e,e));
      float2 s=u.teach.xy-h; float sk=saturate(dot(p-h,s)/max(dot(s,s),1e-5)); float stick=length(p-h-s*sk); c=mix(c,float3(.30,.30,.32),smoothstep(.0038,.0022,stick)); c=mix(c,float3(.85,.12,.10),smoothstep(.0085,.0065,length(p-u.teach.xy)));
      float2 back=h-normalize(s+1e-4)*.045; float2 bs=h-back; float bk=saturate(dot(p-back,bs)/dot(bs,bs)); c=mix(c,float3(.30,.30,.32),smoothstep(.0045,.003,length(p-back-bs*bk)));
      float arm=length(p-a-e*k)-mix(.030,.024,k), mitt=length(p-h)-.031; float both=min(arm,mitt); float inA=smoothstep(.001,-.001,both); float3 skin=PAPER-.20*smoothstep(.0,-.03,p.y-a.y-e.y*k+.004);
      float open=smoothstep(.0,.03,length(p-a)); c=mix(c,skin,inA); c=mix(c,INK,smoothstep(.0044,.0026,abs(both))*open); cover=max(cover,inA);
      float2 th=rot(p-h,atan2(s.y,s.x))-float2(.006,.016); float thumb=(length(th/float2(.019,.010))-1)*.010; c=mix(c,PAPER,smoothstep(.001,-.001,thumb)); c=mix(c,INK,smoothstep(.0034,.0018,abs(thumb)));
      o.c=float4(saturate(c),1); o.m=saturate(cover); return o; }
    """
