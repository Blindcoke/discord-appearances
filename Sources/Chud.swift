import AppKit
import CoreText
import Metal

/// The third look: a pen drawing traced in layers, so it can turn, blink and talk.
/// Everything is drawn on a 1200 x 1200 sheet (y down) where the point between the eyes is (600, 628) and one eye distance is 240.
enum ChudArt {
    static let side = 1200
    private typealias P = (Double, Double)

    /// One ink layer: 255 where there is ink.
    private final class Layer {
        let c: CGContext
        init() {
            c = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            c.setLineCap(.round)
            c.setLineJoin(.round)
            ink(1)
        }
        func ink(_ v: CGFloat) {
            c.setFillColor(gray: v, alpha: 1)
            c.setStrokeColor(gray: v, alpha: 1)
        }
        /// A smooth pen stroke through the points.
        func pen(_ p: [P], _ width: CGFloat = 6.5) {
            c.setLineWidth(width)
            c.addPath(curve(p))
            c.strokePath()
        }
        /// A filled shape with slightly rough corners, optionally grown by a border.
        func fill(_ p: [P], grow: CGFloat = 0) {
            let path = CGMutablePath()
            path.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            c.addPath(path)
            c.setLineWidth(6 + grow * 2)
            c.drawPath(using: .fillStroke)
        }
        func dot(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) {
            c.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
        }
        /// Centred text, shrunk to the sheet. `halo` strokes it wide instead of filling it.
        func text(_ s: String, fonts: [String], y: CGFloat, width: CGFloat = 1100, halo: CGFloat = 0) {
            func line(_ size: CGFloat) -> CTLine {
                let f = fonts.lazy.compactMap { NSFont(name: $0, size: size) }.first ?? NSFont.boldSystemFont(ofSize: size)
                return CTLineCreateWithAttributedString(
                    NSAttributedString(
                        string: s,
                        attributes: [.font: f, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
            }
            let wide = CTLineGetTypographicBounds(line(100), nil, nil, nil)
            let l = line(100 * width / wide)
            c.saveGState()
            c.translateBy(x: (CGFloat(side) - width) / 2, y: y)
            c.scaleBy(x: 1, y: -1)
            c.textPosition = .zero
            c.setTextDrawingMode(halo > 0 ? .fillStroke : .fill)
            c.setLineWidth(halo * 2)
            CTLineDraw(l, c)
            c.restoreGState()
        }
        private func curve(_ p: [P]) -> CGPath {
            let q = p.map { CGPoint(x: $0.0, y: $0.1) }
            let path = CGMutablePath()
            path.move(to: q[0])
            for i in 0..<q.count - 1 {
                let a = q[max(0, i - 1)]
                let b = q[i]
                let d = q[i + 1]
                let e = q[min(q.count - 1, i + 2)]
                path.addCurve(
                    to: d, control1: CGPoint(x: b.x + (d.x - a.x) / 6, y: b.y + (d.y - a.y) / 6),
                    control2: CGPoint(x: d.x - (e.x - b.x) / 6, y: d.y - (e.y - b.y) / 6))
            }
            return path
        }
    }

    // MARK: Shapes

    private static let bandOuter: [P] = [
        (210, 520), (213, 350), (240, 240), (300, 150), (345, 105), (400, 70), (460, 42), (520, 24), (600, 18), (690, 20), (745, 36),
        (790, 60), (832, 92), (870, 130), (903, 182), (930, 240), (955, 305), (968, 370), (970, 490),
    ]
    private static let bandInner: [P] = [
        (903, 470), (900, 380), (882, 320), (860, 270), (800, 185), (740, 125), (660, 92), (580, 84), (500, 105), (410, 150), (350, 195),
        (300, 290), (270, 380), (265, 465),
    ]
    // the cups run on behind the face, so they stay joined when the head turns
    private static let cupL: [P] = [
        (210, 515), (265, 465), (420, 465), (420, 720), (320, 728), (285, 720), (250, 700), (215, 665), (196, 630), (186, 590), (190, 545),
    ]
    private static let cupR: [P] = [
        (970, 490), (1008, 540), (1012, 650), (962, 704), (922, 724), (875, 722), (780, 720), (780, 470), (903, 470),
    ]
    private static let face: [P] = [
        (318, 420), (306, 560), (302, 640), (316, 730), (325, 820), (345, 890), (375, 935), (437, 977), (510, 1032), (600, 1066),
        (668, 1040), (740, 988), (810, 930), (850, 830), (868, 740), (872, 640), (872, 420), (840, 250), (600, 150), (350, 230),
    ]
    private static let hair: [P] = [
        (300, 470), (298, 380), (315, 300), (350, 205), (395, 165), (440, 142), (510, 134), (575, 124), (640, 134), (720, 156), (800, 190),
        (850, 250), (874, 310), (882, 470), (878, 615), (850, 622), (843, 605), (850, 575), (840, 545), (856, 522), (842, 500), (838, 440),
        (846, 400), (836, 335), (815, 328), (790, 333), (740, 334), (705, 325), (690, 312), (685, 295), (625, 290), (605, 302), (575, 322),
        (545, 314), (520, 312), (515, 300), (475, 310), (470, 330), (440, 347), (395, 345), (390, 330), (365, 325), (360, 297), (328, 365),
        (325, 440), (330, 490), (326, 550), (372, 580), (350, 595), (355, 625), (332, 633), (304, 622),
    ]

    /// Four sheets of four ink layers each, one layer per colour channel:
    /// 0: headphones area, headphones ink, face area, face and hair ink
    /// 1: brows, glasses, nose and wrinkles; eyes; upper lip; lower lip and chin
    /// 2: "I'm a Chud"; captions; the white borders of both
    /// 3: like 0, with ears instead of headphones
    static func sheets(_ d: MTLDevice, _ blit: MTLBlitCommandEncoder) -> [MTLTexture] {
        let phonesArea = Layer()
        let phones = Layer()
        phonesArea.fill(bandOuter + [(970, 620), (210, 620)], grow: 12)  // the gap above the hair is paper too
        for s in [cupL, cupR] { phonesArea.fill(s, grow: 12) }
        for s in [bandOuter + bandInner, cupL, cupR] { phones.fill(s) }

        let faceArea = Layer()
        let faceInk = Layer()
        faceArea.fill(face)
        faceArea.fill(hair)
        faceInk.fill(hair)
        faceInk.pen([(302, 630), (318, 730), (325, 820), (345, 890), (375, 935), (437, 977)])
        faceInk.pen([(872, 620), (870, 740), (850, 830), (810, 930), (740, 988)])

        // the teacher has ears instead of headphones
        let earArea = Layer()
        let ears = Layer()
        for (area, side) in [
            ([(330, 560), (262, 500), (236, 560), (262, 660), (330, 720)], [(330, 560), (262, 500), (236, 560), (262, 660), (330, 720)]),
            ([(850, 560), (922, 500), (946, 560), (920, 660), (850, 720)], [(850, 560), (922, 500), (946, 560), (920, 660), (850, 720)]),
        ] as [([P], [P])] {
            earArea.fill(area, grow: 6)
            ears.pen(side, 7)
        }
        ears.pen([(300, 560), (268, 548), (274, 610), (296, 640)], 5)
        ears.pen([(882, 560), (914, 548), (908, 610), (886, 640)], 5)

        let features = Layer()
        features.fill([(388, 520), (440, 525), (500, 548), (555, 580), (550, 598), (490, 575), (430, 565), (398, 565)])
        features.fill([(660, 578), (710, 560), (760, 556), (835, 545), (832, 565), (790, 580), (720, 586), (665, 590)])
        for side in [
            [(374, 574), (430, 568), (490, 572), (548, 592), (553, 665), (480, 677), (400, 670), (373, 655), (374, 574)],
            [(656, 592), (740, 590), (818, 582), (818, 680), (800, 693), (658, 685), (656, 592)],
        ] as [[P]] {  // glasses: straight-ish sides
            for i in 0..<side.count - 1 { features.pen([side[i], side[i + 1]], 7) }
        }
        features.pen([(330, 556), (372, 588)], 15)
        features.pen([(818, 612), (838, 598), (850, 570)])
        for line in [
            [(578, 600), (600, 592), (630, 598)],
            [(553, 735), (558, 680), (566, 635), (580, 610), (602, 603), (630, 612), (644, 650), (655, 710), (665, 770)],
            [(533, 383), (552, 415), (570, 450), (578, 545)], [(600, 462), (594, 522)], [(697, 370), (680, 435), (658, 495)],
            [(612, 502), (628, 550), (655, 577)], [(555, 582), (588, 556)], [(378, 458), (470, 472), (525, 500)],
            [(682, 503), (740, 508), (780, 475), (828, 460)], [(700, 498), (750, 485)],
            [(538, 755), (527, 795), (545, 816), (570, 818)], [(572, 760), (535, 780), (512, 800), (480, 870), (452, 920), (446, 952)],
            [(660, 765), (675, 795), (662, 818)], [(592, 645), (592, 675), (580, 692)],
            [(667, 775), (700, 850), (735, 920), (739, 958)], [(450, 712), (470, 725), (497, 728)], [(697, 735), (747, 717)],
        ] as [[P]] { features.pen(line) }
        features.dot(578, 811, 21, 13)
        features.dot(642, 813, 21, 13)

        let eyes = Layer()
        eyes.pen([(405, 606), (440, 620), (523, 622)], 14)
        for line in [
            [(418, 650), (470, 650), (523, 640)], [(455, 652), (500, 655), (530, 665)], [(675, 628), (740, 640), (800, 620)],
            [(675, 658), (692, 666), (748, 658)], [(695, 679), (750, 676)],
        ] as [[P]] { eyes.pen(line, 8) }

        let upper = Layer()
        upper.pen([(487, 910), (520, 882), (560, 875), (593, 890), (630, 876), (670, 886), (706, 920)], 7)
        upper.pen([(487, 910), (600, 912), (706, 920)])
        let lower = Layer()
        lower.pen([(487, 910), (600, 912), (706, 920)])
        lower.pen([(487, 910), (530, 950), (600, 963), (650, 955), (672, 938), (706, 920)], 7)
        lower.pen([(522, 990), (590, 967), (655, 982)])
        lower.pen([(510, 1013), (550, 1048), (600, 1060), (645, 1050), (668, 1025)])

        let note = Layer()
        let noteArea = Layer()
        for (l, w) in [(note, 7.5), (noteArea, 30.0)] {
            for line in [
                [(85, 88), (110, 170), (122, 245)], [(142, 75), (147, 95)], [(180, 86), (187, 140), (195, 197)],
                [(183, 118), (206, 82), (248, 138), (274, 90), (292, 65), (310, 120)],
                [(122, 335), (92, 340), (68, 380), (88, 410), (118, 390), (126, 350)], [(122, 305), (126, 360), (130, 406)],
                [(75, 549), (30, 575), (18, 612), (40, 642), (75, 640)], [(135, 612), (118, 665), (100, 714)],
                [(100, 714), (145, 670), (162, 690), (155, 748)], [(212, 748), (186, 780), (205, 800), (242, 772)],
                [(282, 838), (245, 840), (216, 875), (240, 890), (272, 862)], [(300, 788), (274, 850), (278, 908)],
            ] as [[P]] { l.pen(line, w) }
        }
        let captions = Layer()
        let captionArea = Layer()
        for (l, h) in [(captions, CGFloat(0)), (captionArea, 12)] {
            l.text("nothing ever happens.", fonts: ["BradleyHandITCTT-Bold", "MarkerFelt-Wide"], y: 340, halo: h)
            l.text("bonk!", fonts: ["MarkerFelt-Wide"], y: 570, width: 340, halo: h)
            l.text("press it", fonts: ["BradleyHandITCTT-Bold", "MarkerFelt-Wide"], y: 735, width: 360, halo: h)
            l.text("BILLIONS MUST DIE", fonts: ["Impact", "HelveticaNeue-CondensedBlack"], y: 980, halo: h)
        }
        return [
            [phonesArea, phones, faceArea, faceInk], [features, eyes, upper, lower], [note, captions, noteArea, captionArea],
            [earArea, ears, faceArea, faceInk],
        ].map { pack($0, d, blit) }
    }

    /// Drawing in y-down coordinates leaves the bottom of the sheet in row 0, which is how the shaders expect textures.
    private static func pack(_ layers: [Layer], _ d: MTLDevice, _ blit: MTLBlitCommandEncoder) -> MTLTexture {
        let n = side * side
        var px = [UInt8](repeating: 0, count: n * 4)
        for (k, l) in layers.enumerated() {
            let p = l.c.data!.assumingMemoryBound(to: UInt8.self)
            px.withUnsafeMutableBufferPointer { b in for i in 0..<n { b[i * 4 + k] = p[i] } }
        }
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: true)
        t.usage = .shaderRead
        t.storageMode = .shared
        let tex = d.makeTexture(descriptor: t)!
        tex.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: px, bytesPerRow: side * 4)
        blit.generateMipmaps(for: tex)
        return tex
    }
}

/// Compiled together with `shaderSource`, whose helpers it uses.
let chudShaderSource = """

    // ---------- Chud ----------
    // chud: worn (2: with bold lines), mouth open (sheet units), tears, handwriting | chudPlay: seconds since the change began, becoming Chud, "nothing" clock, "billions" clock (-1 if not) | button: seconds since it was pressed (-1 if not), how far down, sinking away, the bonk
    constexpr sampler penS(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float3 INK=float3(.16,.16,.165), PAPER=float3(.965,.963,.95);
    float4 sheet(texture2d<float> t, float2 P, float lod){ if(any(P<2.)||any(P>1198.)) return 0; return t.sample(penS,float2(P.x,1200.-P.y)/1200.,level(lod)); }
    float3 inkAt(float2 uv){ return INK+(hash(floor(uv*float2(960,540)))-.5)*.07; }   // the grain of a cheap paint program
    float penEdge(float v, float w){ return smoothstep(w+.8,w-.8,abs(v-.5)/max(fwidth(v),.0005)); }

    fragment PO chudFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> live [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> cloud [[texture(2)]], texture2d<float> handT [[texture(3)]],
       texture2d<float> A [[texture(4)]], texture2d<float> B [[texture(5)]], texture2d<float> C [[texture(6)]]){
      float3 L=live.sample(smp,in.uv).rgb; float raw=u.flags.z>0?mask.sample(smp,in.uv).r:0.; float m=smoothstep(.35,.62,raw), K=u.headR.z;
      float outline=penEdge(raw,1.6)*step(.02,raw)*step(raw,.98);
      float hand=u.power.w>0?handT.sample(smp,in.uv).r:0.; float handLine=penEdge(hand,1.5)*step(.05,hand)*step(hand,.95); hand=smoothstep(.3,.7,hand);
      PO o; if(K<.01){ o.c=float4(L,1); o.m=m; return o; }
      float2 p=in.uv*float2(ASPECT,1); float S=max(u.head.z,.01), T=u.time.y, yaw=sin(u.headR.x), pitch=u.headR.y; float2 q=rot(p-u.head.xy,u.head.w)/S;
      float3 ink=inkAt(in.uv);

      // body and hands: a live pen sketch of whatever is really there
      float2 s=float2(2.2/1920,2.2/1080); float l[9]; for(int i=0;i<9;i++) l[i]=lum(live.sample(smp,in.uv+float2(i%3-1,i/3-1)*s).rgb);
      float gx=l[2]+2*l[5]+l[8]-l[0]-2*l[3]-l[6], gy=l[6]+2*l[7]+l[8]-l[0]-2*l[1]-l[2];
      float edge=smoothstep(.20,.50,length(float2(gx,gy)));
      float aroundHead=smoothstep(1.,1.12,length((q-float2(0,.35))/float2(1.9,2.3)));
      float hatch=smoothstep(.40,.20,abs(fract((p.x+p.y)*62.+.35*vnoise(p*14.))-.5))*smoothstep(.30,.16,l[4])*.75;
      float3 body=mix(PAPER,ink,max(outline,max(edge,hatch))*aroundHead);
      float3 c=mix(L,body,max(m,outline*aroundHead)*K);

      // the head: layers at different depths slide past each other as it turns
      float boil=floor(T*6.); float2 P=float2(600+q.x*240.,628-q.y*240.);
      P+=(float2(vnoise(P*.022+boil*7.3),vnoise(P*.022+boil*3.1+40.))-.5)*5.;
      P=float2(600,900)+(P-float2(600,900))*float2(1-.13*u.button.w,1+.24*u.button.w);   // squashed by a falling bomb
      float bold=step(1.5,u.chud.x), gain=1+1.5*bold;   // small heads need thicker lines
      float lod=max(0.,log2(240./(S*1080.)))+bold;
      float squeeze=1/max(.72,sqrt(1-yaw*yaw)); float2 Q=float2(600+(P.x-600)*squeeze,P.y);
      float4 ph=sheet(A,float2(P.x+yaw*70.,P.y-pitch*40.),lod);
      float open=u.chud.y, arch=saturate(1-pow((Q.x-yaw*95.*squeeze-597.)/112.,2.));
      float2 F=Q-float2(yaw*12.*squeeze,0); F.y-=open*.7*smoothstep(800.,1000.,F.y);
      float4 fa=sheet(A,F,lod);
      float2 N=Q-float2(yaw*95.*squeeze,pitch*110.);
      float features=sheet(B,N,lod).r, squint=sheet(B,N,lod).g, eyes=0;
      // each eye opens, closes and looks around like the wearer's own; the drawing's squint is what closed eyes look like
      for(int i=0;i<2;i++){ float4 Es=i==0?u.eyeLs:u.eyeRs; float2 e=N-(i==0?float2(460,630):float2(740,636)); if(abs(e.x)>95.||abs(e.y)>70.) continue;
        float op=smoothstep(.12,.30,Es.x+Es.y); const float HW=50.; float x=e.x/HW, y=-e.y, up=min(Es.x*54.,34.)*op, dn=min(Es.y*50.,24.)*op, k=1-x*x*x*x;
        float top=(y-up*k-x*(i==0?-3.:3.))/sqrt(1+pow(4*up*x*x*x/HW,2.)), low=(y+dn*k)/sqrt(1+pow(4*dn*x*x*x/HW,2.)); float in_=smoothstep(1.,-1.,top)*smoothstep(-1.,1.,low)*step(abs(x),1.);
        // a solid black dot, as in the original drawings, half hidden by heavy lids
        float dotR=length((float2(e.x,y)-float2(clamp(Es.z*62.,-26.,26.),Es.w*36.+(up-dn)*.5))/float2(1.12,1.)); float dot_=smoothstep(21.,19.,dotR);
        float lids=max(smoothstep(4.6,2.8,abs(top)),smoothstep(3.2,1.6,abs(low)))*step(abs(x),1.02);
        float2 bag=float2(e.x-6.,y+dn+11.+.004*e.x*e.x); float under=smoothstep(3.,1.5,abs(bag.y))*step(abs(bag.x),24.);
        eyes=max(squint*(1-op),max(max(dot_*in_,lids),under)*op); }
      float drop=open*mix(arch,.8,smoothstep(925.,990.,N.y)); float upper=sheet(B,N,lod).b, lower=sheet(B,N-float2(0,drop),lod).a;
      float seam=912.+max(0.,N.x-600.)*.07; float gape=open>4.?smoothstep(-1.5,1.5,N.y-seam)*smoothstep(1.5,-1.5,N.y-seam-open*arch)*smoothstep(0.,.06,arch):0.;
      float teeth=gape*smoothstep(1.5,-1.5,N.y-seam-min(open*arch*.35,22.))*step(18.,open);
      c=mix(c,mix(PAPER,ink,saturate(ph.g*gain/max(ph.r,.01))),ph.r*K);
      c=mix(c,mix(PAPER,ink,saturate(fa.a*gain/max(fa.b,.01))),fa.b*K);
      float mine=fa.b*K;
      // tears run from under the glasses
      if(u.chud.z>.001){ for(int i=0;i<2;i++){ float x0=i==0?455.:738., y=N.y-(i==0?676.:694.), len=285.*u.chud.z; float x=N.x-x0-7.*sin(y*.035-T*4.+i);
          float w=(10.+3.*sin(y*.06-T*9.+i*2.))*smoothstep(-4.,18.,y)*smoothstep(len+4.,len-16.,y); float in_=smoothstep(1.5,-1.5,abs(x)-w)*step(0.,y)*step(y,len);
          float rim=smoothstep(4.,1.5,abs(abs(x)-w))*step(0.,y)*step(y,len);
          float fall=fract(T*.9+i*.5); float2 d=float2(N.x-x0-7.*sin(i+1.),y-len-10.-150.*fall*fall); d.x/=max(.35,saturate((d.y+22.)/30.)); float dr=length(d)-13.;
          float drop_=smoothstep(1.5,-1.5,dr)*(1-fall)*u.chud.z; rim=max(rim,smoothstep(4.,1.5,abs(dr))*(1-fall)*u.chud.z);
          c=mix(c,float3(.62,.84,.98),max(in_,drop_)*K); c=mix(c,float3(.16,.42,.80),rim*K*.9); } }
      c=mix(c,ink,gape*mine); c=mix(c,PAPER,teeth*mine*.95);
      c=mix(c,ink,max(max(saturate(features*gain),eyes),saturate(max(upper,lower)*gain))*mine);

      // "I'm a Chud", written letter by letter from the top
      float2 W=float2(P.x+35.,P.y); float4 wr=sheet(C,W,lod); float written=smoothstep(0.,40.,min(u.chud.w,1.)*1000.-W.y)*saturate(2.-u.chud.w)*K;
      c=mix(c,PAPER,wr.b*written); c=mix(c,ink,wr.r*written);

      // real hands stay in front, drawn like the body
      float3 palm=mix(PAPER,ink,max(edge,handLine)); c=mix(c,palm,max(hand,handLine)*K);
      o.c=float4(saturate(c),1); o.m=max(m,max(max(ph.r,fa.b),max(wr.b*written,hand))*K); return o; }

    // How much of the screen a quick zigzag scribble has covered (x), and its pen line (y).
    float2 scribble(float2 p, float k){ const float ROWS=11.; float2 s=rot(p-float2(ASPECT*.5,.5),.42); s.y=.95-s.y; s.y+=.014*sin(s.x*9.)+.02*(vnoise(s*6.)-.5);
      float r=s.y*ROWS/1.9, row=floor(r), f=r-row, along=(s.x+1.1)/2.2; if(fmod(abs(row),2.)>.5) along=1-along; float at=k*(ROWS+1.)-row;
      float on=smoothstep(0.,.02,at-along); float line=smoothstep(.10,.05,min(f,1-f))+smoothstep(.05,.02,abs(f-.5+.12*sin(along*40.)))*.8; return float2(on,saturate(line)*on); }
    float4 caption(texture2d<float> C, float2 p, float2 at, float wide, float row){ float2 d=(p-at)/wide*1100.; float2 P=float2(600+d.x,row-d.y); if(abs(d.y)>95.) return 0; return sheet(C,P,0.); }

    fragment float4 chudPlayFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> C [[texture(2)]], texture2d<float> handT [[texture(3)]]){
      float2 uv=in.uv; float T=u.time.y, nt=u.chudPlay.z, bt=u.chudPlay.w, ct=u.chudPlay.x; float2 face=u.headR.z>.1?u.head.xy:float2(ASPECT*.5,.6); float3 ink=inkAt(in.uv);
      const float BONK=3.2; float red=0, b=u.button.x, headTop=face.y+2.5*u.head.z;
      float lower=clamp(headTop-.66,0.,.32)*smoothstep(1.9,2.6,b)*(1-smoothstep(4.,4.9,b));   // look up a little, to see what is coming
      if(b>=0){ red=smoothstep(0.,.06,b)*step(b,BONK);
        float z=1+(.10+.05*b)*red*(1-smoothstep(BONK-.7,BONK-.1,b)); float2 f=face/float2(ASPECT,1); uv=f+(uv-f)/z; uv.y+=lower;
        float shake=red*(.016*exp(-b*2.2)+.0015)+step(BONK,b)*.012*exp(-(b-BONK)*7.); uv+=shake*float2(sin(T*83.),cos(T*97.)); uv=clamp(uv,0.,1.); }
      float2 p=in.uv*float2(ASPECT,1), ps=uv*float2(ASPECT,1); float3 c=scene.sample(smp,uv).rgb; float m=smoothstep(.25,.75,mask.sample(smp,uv).r);

      if(nt>=0){ // "Nothing ever happens": the room becomes a page, and the chart stays perfectly flat
        float k=smoothstep(.1,1.3,nt)*(1-smoothstep(7.8,8.9,nt)); float r=length(ps-face)+.16*(fbm(ps*5.,3)-.5); float on=smoothstep(k*2.5,k*2.5-.02,r);
        float3 page=PAPER; float rule=abs(fract(ps.y*17.)-.5); page=mix(page,float3(.62,.76,.90),smoothstep(.47,.49,rule)*.8); page=mix(page,float3(.90,.45,.45),smoothstep(.0022,.0008,abs(ps.x-.17))*.8);
        float2 w=ps+.004*(float2(vnoise(ps*9.+floor(T*6.)),vnoise(ps*9.+30.+floor(T*6.)))-.5); float t=smoothstep(1.,5.,nt), x0=.24, x1=1.66, y0=.30, yf=.62;
        float a=smoothstep(.0032,.0016,abs(w.x-x0))*step(y0,w.y)*step(w.y,.92); a=max(a,smoothstep(.0032,.0016,abs(w.y-y0))*step(x0,w.x)*step(w.x,x1));
        for(int i=0;i<2;i++){ float2 tip=i==0?float2(x0,.92):float2(x1,y0), d=w-tip; if(i==1) d=d.yx; a=max(a,smoothstep(.0032,.0016,abs(d.y+abs(d.x)*1.3))*step(abs(d.x),.018)); }
        page=mix(page,ink,a); float end=mix(x0,x1-.04,t); page=mix(page,float3(.85,.12,.10),smoothstep(.0048,.0028,abs(w.y-yf))*step(x0,w.x)*step(w.x,end));
        page=mix(page,float3(.85,.12,.10),smoothstep(.012,.009,length(w-float2(end,yf)))*step(.9,nt));
        c=mix(c,page,on*(1-m));
        float4 s=caption(C,p,float2(ASPECT*.5,.13),1.25,300.); float seen=smoothstep(0.,.02,smoothstep(1.,3.6,nt)*1.35-(p.x-.24))*(1-smoothstep(7.8,8.5,nt));
        c=mix(c,PAPER,s.a*seen); c=mix(c,ink,s.g*seen); }

      if(bt>=0){ // "Billions must die": a big red button that waits for the wearer's hand
        float wob=floor(T*6.); float hand=u.power.w>0?smoothstep(.3,.7,handT.sample(smp,uv).r):0.;
        if(b>=0){ float2 d=ps-face; float a=atan2(d.y,d.x), rays=step(.5,fract(a*14./6.2832+T*.06)), siren=.8+.2*sin(T*9.); float3 wall=mix(float3(.80,.05,.04),float3(.62,.02,.03),rays)*siren;
          c=mix(c,wall,red*(1-m)); c=mix(c,c*float3(1.,.80,.77),red*m*.8); c=mix(c,float3(1),exp(-pow((b-.02)/.06,2.))*.8);
          float still=step(BONK,b)*(1-smoothstep(9.2,10.,b)); c=mix(c,float3(lum(c)),still*.55*(1-m)); }   // the colour drains out of the joke
        float up=smoothstep(.05,.5,bt)*(1-u.button.z)*(b>=0?1-smoothstep(.7,1.2,b):1.), push=b>=0?1-smoothstep(.3,.6,b):u.button.y; bool waiting=b<0;
        if(up>.001){ float2 q=p-float2(1.42,mix(-.30,.30,up)); q+=.003*(float2(vnoise(q*20.+wob),vnoise(q*20.+50.+wob))-.5); float3 under=c;
          float2 h=abs(q-float2(0,-.06))-float2(.155,.045); float box=length(max(h,0.))+min(max(h.x,h.y),0.)-.012; c=mix(c,PAPER,smoothstep(.014,.012,box)); c=mix(c,ink,smoothstep(.0035,.0018,abs(box)));
          float tall=mix(.085,.03,push); float dome=(length(float2(q.x/.115,max(q.y,0.)/tall))-1)*min(.115,tall); dome=max(dome,-q.y-.004); float dm=smoothstep(.001,-.001,dome);
          float beat=waiting?.5+.5*sin(T*6.):0.; c+=float3(.9,.10,.05)*exp(-max(dome,0.)*26.)*beat*.35*(1-dm)*smoothstep(0.,.02,box);
          c=mix(c,float3(.84+.16*beat,.10,.08),dm); c=mix(c,float3(1.,.75,.72),dm*smoothstep(.022,.014,length((q-float2(-.045,tall*.55))*float2(1,1.8)))); c=mix(c,ink,smoothstep(.0035,.0018,abs(dome)));
          if(waiting){ float bob=.012*sin(T*6.); float4 s=caption(C,q,float2(0,.262+bob),.78,715.); float2 w=q-float2(0,.118+bob); // "press it", and an arrow
            float ar=max(smoothstep(.0045,.0025,abs(w.x))*step(0.,w.y)*step(w.y,.085),smoothstep(.0045,.0025,abs(w.y-abs(w.x))*.707)*step(abs(w.x),.028)); float arH=max(smoothstep(.011,.009,abs(w.x))*step(-.008,w.y)*step(w.y,.092),smoothstep(.011,.009,abs(w.y-abs(w.x))*.707)*step(abs(w.x),.034));
            float vis=smoothstep(.6,.9,bt); c=mix(c,PAPER,max(s.a,arH)*vis); c=mix(c,ink,max(s.g,ar)*vis); }
          c=mix(c,under,hand); }   // the real hand presses from the front
        if(b>=0){
          // the words are stamped one at a time
          float4 s=0; float gone=1-smoothstep(2.5,2.8,b); const float EDGES[4]={0.,.487,.760,1.};
          for(int i=0;i<3;i++){ float t=b-.35-.38*i; if(t<0) continue; float mid=(EDGES[i]+EDGES[i+1])*.5; float2 at=float2(ASPECT*.5+(mid-.5)*1.4,.13); float z=1+1.1*exp(-t*16.); float2 v=at+(p-at)/z; float x=(v.x-(ASPECT*.5-.7))/1.4;
            if(x<EDGES[i]-(i==0?.03:0.)||x>EDGES[i+1]+(i==2?.03:0.)) continue; s=max(s,caption(C,v,float2(ASPECT*.5,.13),1.4,925.)); }
          c=mix(c,INK*.3,s.a*gone); c=mix(c,float3(1),s.g*gone);
          // the bomb: falls on the headphones, bounces off
          float2 top=float2(face.x,min(headTop-lower,.86)); float k=b-BONK;
          if(b>2.1&&k<1.6){ float fall=saturate((b-2.1)/(BONK-2.1)); float2 at=k<0?float2(top.x+.02*sin(b*17.)*(1-fall),mix(1.16,top.y+.10,pow(fall,1.5))):top+float2(.46*k,.10+.80*k-1.7*k*k);
            float2 q=rot(p-at,k<0?.12*sin(b*13.)*(1-fall):-6.*k); q+=.003*(float2(vnoise(q*25.+wob),vnoise(q*25.+50.+wob))-.5);
            float body=(length(q/float2(.056,.092))-1)*.056; float2 f=abs(q-float2(0,.098))-float2(mix(.022,.058,saturate((q.y-.07)/.055)),.028); float fin=max(f.x,f.y); float all=min(body,fin);
            c=mix(c,PAPER,smoothstep(.012,.010,all)); c=mix(c,ink,smoothstep(.001,-.001,all)); c=mix(c,PAPER,smoothstep(.0025,.0012,abs(body))*step(fin,0.)); c=mix(c,PAPER,smoothstep(.0035,.002,abs(q.x))*step(0.,-fin)*.9);
            c=mix(c,PAPER,smoothstep(.010,.007,length((q-float2(-.022,-.02))*float2(1,.35))));
            if(k<0){ float2 w=p-at; for(int i=-1;i<=1;i++){ float len=.10+.05*hash(float2(i,wob)); float l=smoothstep(.0035,.002,abs(w.x-i*.045))*step(.15,w.y)*step(w.y,.15+len); c=mix(c,PAPER,l); } } }
          if(k>=0&&k<1.3){ float2 w=p-top; float r=length(w), a=atan2(w.y,w.x); float out_=.06+.10*(1-exp(-k*12.)); float ln=step(.72,fract(a*9./6.2832+.1))*smoothstep(out_,out_+.004,r)*smoothstep(out_+.055,out_+.05,r)*step(-.02,w.y)*(1-smoothstep(.25,.4,k));
            c=mix(c,ink,ln); float z=1+.7*exp(-k*14.); float2 at=float2(top.x-.34,min(top.y+.02,.90)); float4 s2=caption(C,at+rot(p-at,.16)/z,at,.95,530.); float v=1-smoothstep(1.,1.25,k); c=mix(c,PAPER,s2.a*v); c=mix(c,ink,s2.g*v); }
          // a tumbleweed, then the truth
          float roll=(b-4.5)/2.6; if(roll>0&&roll<1){ float2 at=float2(mix(-.15,ASPECT+.15,roll),.13+.05*abs(sin(roll*15.))); float2 q=rot(p-at,-roll*26.); float R=.075; if(length(q)<R*1.3){ q+=.012*(float2(vnoise(q*45.),vnoise(q*45.+20.))-.5); float l=0, hl=0;
              for(int i=0;i<7;i++){ float2 e=rot(q,i*.9)-float2(.012*sin(i*2.3),.010*cos(i*3.1)); e.y*=1.15+.28*i; float x=abs(length(e)-R*(.95-.03*i)); l=max(l,smoothstep(.0034,.0016,x)); hl=max(hl,smoothstep(.0075,.006,x)); } c=mix(c,PAPER,hl); c=mix(c,mix(ink,float3(.45,.30,.14),.6),l); } }
          float4 n=caption(C,p,float2(ASPECT*.5,.13),1.25,300.); float seen=smoothstep(0.,.02,smoothstep(6.2,7.8,b)*1.35-(p.x-.24))*(1-smoothstep(9.3,9.9,b));
          c=mix(c,PAPER,n.a*seen); c=mix(c,ink,n.g*seen); } }

      if(ct>=0){ // one look is scribbled over, the next appears as the scribble is rubbed away
        const float BR=1.1; float2 s; float cover; if(ct<BR){ s=scribble(p,ct/BR*1.04); cover=s.x; float g=lum(c); c=mix(c,float3(g),smoothstep(0.,.5,ct)*.9); } 
        else { s=scribble(p,smoothstep(BR+.08,2.3,ct)*1.06); float2 all=scribble(p,2.); cover=1-s.x; s.y=all.y*cover; }
        c=mix(c,mix(PAPER,ink,s.y),cover); }
      return float4(saturate(c),1); }
    """
