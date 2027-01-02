import CoreImage
import Metal
import MetalPerformanceShaders
import QuartzCore
import Vision
import simd

let W = 1920
let H = 1080
let full = CGRect(x: 0, y: 0, width: W, height: H)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}
func fitFill(_ i: CIImage) -> CIImage {
    let s = max(CGFloat(W) / i.extent.width, CGFloat(H) / i.extent.height)
    let j = i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)).transformed(
        by: CGAffineTransform(scaleX: s, y: s))
    return j.transformed(by: CGAffineTransform(translationX: (CGFloat(W) - j.extent.width) / 2, y: (CGFloat(H) - j.extent.height) / 2))
        .cropped(to: full)
}

private struct Uniforms {
    var time, env, env2, flags, head, headR, eyeL, eyeR, shapeL, shapeR, skin, light, power, ball, spell, view, kaneki, claw, chud,
        chudPlay, button, teach, teacher: SIMD4<Float>
}

/// A shape in GPU memory.
struct Mesh {
    let vertices, indices: MTLBuffer, count: Int
    func draw(_ e: MTLRenderCommandEncoder, _ copies: Int = 1) {
        e.setVertexBuffer(vertices, offset: 0, index: 0)
        e.drawIndexedPrimitives(
            type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0, instanceCount: copies)
    }
    /// Strips repeat most corners right after each other, so looking back a few vertices finds nearly all of them.
    static func index(_ v: [Vtx]) -> ([Vtx], [UInt32]) {
        var u: [Vtx] = []
        var out: [UInt32] = []
        out.reserveCapacity(v.count)
        for x in v {
            if let k = u.indices.suffix(8).last(where: { u[$0].pos == x.pos && u[$0].nrm == x.nrm && u[$0].uv == x.uv }) {
                out.append(UInt32(k))
            } else {
                out.append(UInt32(u.count))
                u.append(x)
            }
        }
        return (u, out)
    }
}

/// Timeline (seconds): crows gather 0-2.3, the body knits together 1.7-2.9, the flock bursts 2.5-4.5.
final class Effect {
    static let duration = 5.0, blurSteps = [2, 4, 2]  // back, front, near the lens
    let ci: CIContext
    var costume = true, handSigns = true
    private(set) var retargetedAt: Double?
    let tracker = FaceTracker(), hands = HandTracker()
    private var signs = SignReader()
    private var burstAt: Double?, returning = false, returnToItachi = false, spell: (kind: Power, at: Double)?, ballAge = 0.0,
        lastClock: Double?
    private var ball = SIMD4<Float>.zero, focus: SIMD2<Float>?
    private(set) var gpuTime = 0.0, visionWait = 0.0  // seconds spent on the last frame
    private(set) var ballLevel = 0.0  // 0 no fireball, 1 full size
    private var flock = Flock()
    private let dev: MTLDevice, queue: MTLCommandQueue
    private let skyP, crowP, copyP, dressP, hideP, headP, strandP, finalP, handP, blackP, ballP, powerP, kanekiP, ghoulP,
        ghoulSkyP, chudP, chudPlayP, teacherP: MTLRenderPipelineState
    private let depthOn, depthOff: MTLDepthStencilState
    private let crow, plume, occluder, cap, band, hair, strands, kanekiHair, kanekiStrands, ghoulMask: Mesh, instances: MTLBuffer
    private let liveT, maskT, plateT, skyT, dressT, dressM, softT, softIn, tmp, nearBlur, msColor, msDress, msMask, depth, cloudT,
        badgeT, kanekiMaskT, handT, blackT, fireT, brokenT: MTLTexture
    private let layers, chudSheets, classroom: [MTLTexture]  // classroom: room, chart, "nothing", body, bow
    private let headM, white: MTLTexture
    private var outs: [MTLTexture] = [], turn = 0, frame = 0
    private let shrink: MPSImageBilinearScale
    private let softBlur, lensBlur: MPSImageGaussianBlur
    private var plateID: ObjectIdentifier?, skin = SIMD4<Float>(0.15, 0.1, 0.6, 0)
    private let seg: VNGeneratePersonSegmentationRequest = {
        let r = VNGeneratePersonSegmentationRequest()
        r.qualityLevel = .balanced
        r.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return r
    }()
    private let seq = VNSequenceRequestHandler()

    init() {
        dev = MTLCreateSystemDefaultDevice()!
        queue = dev.makeCommandQueue()!
        ci = CIContext(mtlCommandQueue: queue, options: [.workingColorSpace: rgb, .cacheIntermediates: false])
        let d = dev
        let lib: MTLLibrary
        do { lib = try d.makeLibrary(source: shaderSource + chudShaderSource + teacherShaderSource, options: nil) } catch {
            fatalError("shader: \(error)")
        }
        func pipe(
            _ v: String, _ f: String, _ fmts: [MTLPixelFormat], samples: Int = 1, depth: Bool = false, cover: Bool = false,
            add: Bool = false, over: Bool = false, write: Bool = true
        ) -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: v)
            p.fragmentFunction = lib.makeFunction(name: f)
            p.rasterSampleCount = samples
            for (i, m) in fmts.enumerated() {
                let c = p.colorAttachments[i]!
                c.pixelFormat = m
                if !write { c.writeMask = [] }
                if over {
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .sourceAlpha
                    c.sourceAlphaBlendFactor = .one
                    c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                if add {
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one
                    c.sourceAlphaBlendFactor = .one
                    c.destinationRGBBlendFactor = .one
                    c.destinationAlphaBlendFactor = .one
                }
            }
            if depth { p.depthAttachmentPixelFormat = .depth32Float }
            p.isAlphaToCoverageEnabled = cover
            p.isAlphaToOneEnabled = cover
            return try! d.makeRenderPipelineState(descriptor: p)
        }
        let c8 = MTLPixelFormat.bgra8Unorm
        let c16 = MTLPixelFormat.rgba16Float
        skyP = pipe("fullVS", "skyFS", [c8])
        crowP = pipe("crowVS", "crowFS", [c16], samples: 4, depth: true, cover: true)
        copyP = pipe("fullVS", "copyFS", [c16], add: true)
        dressP = pipe("fullVS", "dressFS", [c8, .r8Unorm], samples: 4, depth: true)
        hideP = pipe("headVS", "headFS", [c8, .r8Unorm], samples: 4, depth: true, write: false)
        headP = pipe("headVS", "headFS", [c8, .r8Unorm], samples: 4, depth: true, cover: true)
        strandP = pipe("headVS", "strandFS", [c8, .r8Unorm], samples: 4, depth: true, over: true)
        finalP = pipe("fullVS", "finalFS", [c8])
        handP = pipe("fullVS", "handFS", [.r8Unorm])
        blackP = pipe("fullVS", "blackFireFS", [c16])
        ballP = pipe("fullVS", "fireballFS", [c16])
        powerP = pipe("fullVS", "powerFS", [c8])
        kanekiP = pipe("fullVS", "kanekiFS", [c8, .r8Unorm], samples: 4, depth: true)
        ghoulP = pipe("fullVS", "ghoulFS", [c8])
        chudP = pipe("fullVS", "chudFS", [c8, .r8Unorm], samples: 4, depth: true)
        chudPlayP = pipe("fullVS", "chudPlayFS", [c8])
        teacherP = pipe("fullVS", "teacherFS", [c8, .r8Unorm])
        ghoulSkyP = pipe("fullVS", "ghoulSkyFS", [c8])
        func ds(_ on: Bool) -> MTLDepthStencilState {
            let s = MTLDepthStencilDescriptor()
            s.depthCompareFunction = on ? .less : .always
            s.isDepthWriteEnabled = on
            return d.makeDepthStencilState(descriptor: s)!
        }
        depthOn = ds(true)
        depthOff = ds(false)
        // Static shapes: share repeated corners through an index list, and keep them in GPU-only memory.
        let load = queue.makeCommandBuffer()!
        let blit = load.makeBlitCommandEncoder()!
        func upload(_ p: UnsafeRawBufferPointer) -> MTLBuffer {
            let a = d.makeBuffer(bytes: p.baseAddress!, length: p.count)!
            let b = d.makeBuffer(length: p.count, options: .storageModePrivate)!
            blit.copy(from: a, sourceOffset: 0, to: b, destinationOffset: 0, size: p.count)
            return b
        }
        func buf(_ v: [Vtx]) -> Mesh {
            let (u, i) = Mesh.index(v)
            return Mesh(vertices: u.withUnsafeBytes(upload), indices: i.withUnsafeBytes(upload), count: i.count)
        }
        crow = buf(CrowMesh.build())
        plume = buf(CrowMesh.looseFeather())
        occluder = buf(HeadMesh.occluder())
        cap = buf(HeadMesh.occluder(1.03, kind: 4))
        band = buf(HeadMesh.band())
        let wig = HeadMesh.hair()
        hair = buf(wig.under)
        strands = buf(wig.strands)
        let ghoulWig = HeadMesh.hair(kaneki: true)
        kanekiHair = buf(ghoulWig.under)
        kanekiStrands = buf(ghoulWig.strands)
        ghoulMask = buf(HeadMesh.ghoulMask())
        chudSheets = ChudArt.sheets(d, blit)
        blit.endEncoding()
        load.commit()
        instances = d.makeBuffer(length: 12000 * MemoryLayout<Inst>.stride, options: .storageModeShared)!
        func tex(_ f: MTLPixelFormat, _ w: Int = W, _ h: Int = H, samples: Int = 1) -> MTLTexture {
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            t.usage = [.renderTarget, .shaderRead, .shaderWrite]
            t.storageMode = .private
            if samples > 1 {
                t.textureType = .type2DMultisample
                t.sampleCount = samples
                t.usage = .renderTarget
                t.storageMode = .memoryless
            }
            return d.makeTexture(descriptor: t)!
        }
        liveT = tex(c8)
        maskT = tex(.r8Unorm, 960, 540)
        plateT = tex(c8)
        skyT = tex(c8, 960, 540)
        dressT = tex(c8)
        dressM = tex(.r8Unorm)
        softT = tex(.r8Unorm, 240, 135)
        softIn = tex(.r8Unorm, 240, 135)
        headM = tex(.r8Unorm)
        white = tex(c8, 4, 4)
        tmp = tex(c16)
        handT = tex(.r8Unorm, 960, 540)
        blackT = tex(c16, 960, 540)
        fireT = tex(c16, 960, 540)
        brokenT = tex(c8)
        nearBlur = tex(c16)
        layers = (0..<3).map { _ in tex(c16) }
        outs = [tex(c8), tex(c8), tex(c8)]
        msColor = tex(c16, samples: 4)
        msDress = tex(c8, samples: 4)
        msMask = tex(.r8Unorm, samples: 4)
        depth = tex(.depth32Float, samples: 4)
        let badge = HeadMesh.plateImage()
        let cloud = HeadMesh.cloudImage()
        let ghoulMaskImg = HeadMesh.maskImage()
        badgeT = tex(c8, badge.width, badge.height)
        cloudT = tex(c8, cloud.width, cloud.height)
        kanekiMaskT = tex(c8, ghoulMaskImg.width, ghoulMaskImg.height)
        let lessons = [TeacherArt.room(), TeacherArt.chart(), TeacherArt.nothing(), TeacherArt.body(), TeacherArt.bow()]
        classroom = lessons.map { tex(c8, $0.width, $0.height) }
        shrink = MPSImageBilinearScale(device: d)
        softBlur = MPSImageGaussianBlur(device: d, sigma: 13)
        lensBlur = MPSImageGaussianBlur(device: d, sigma: 11)
        softBlur.edgeMode = .clamp
        for (g, t) in [(badge, badgeT), (cloud, cloudT), (ghoulMaskImg, kanekiMaskT)] + zip(lessons, classroom) {
            ci.render(
                CIImage(cgImage: g), to: t, commandBuffer: nil, bounds: CGRect(x: 0, y: 0, width: g.width, height: g.height),
                colorSpace: rgb)
        }
    }

    /// Vision work started on the previous frame, so it can overlap with drawing.
    private let vision = DispatchGroup()
    private var pendingMask: CIImage?, pendingLive: CIImage?

    func reset() {
        vision.wait()
        pendingMask = nil
        pendingLive = nil
        retargetedAt = nil
        flock = Flock()
        burstAt = nil
        returning = false
        returnToItachi = false
        spell = nil
        pressedAt = nil
        squash = 0
        look = .itachi
        changeAt = nil
        ballLevel = 0
        hands.reset()
        signs = SignReader()
    }

    // MARK: Powers

    enum Power {
        case crows, blackFlames, redMoon, eyes, kagune, kakugan, becomeKaneki, becomeItachi, becomeChud, nothing, billions, hypergamy
    }
    enum Look { case itachi, kaneki, chud, teacher }
    /// Every new entrance starts as Itachi.
    private(set) var look = Look.itachi
    var kaneki: Bool { look == .kaneki }
    var chud: Bool { look == .chud }
    var teacher: Bool { look == .teacher }
    private(set) var page = 0  // what is on the teacher's board: the chart, or "nothing ever happens"
    private var lessonAt = 0.0
    private(set) var pointer = SIMD2<Float>(0.9, 0.86)
    /// The pointer follows a raised finger, and points by itself when there is none.
    private func teach(_ clock: Double) {
        let finger = handSigns ? hands.hands.compactMap { $0.joints[.indexTip] }.filter { $0.y > 0.3 }.max { $0.y < $1.y } : nil
        let to =
            finger.map { SIMD2(max(0.66, min(1.68, $0.x)), max(0.34, min(0.93, $0.y))) }
            ?? TeacherArt.pointing(clock - lessonAt, page: page)
        pointer += (to - pointer) * (finger == nil ? 0.16 : 0.4)
    }
    private var changeAt: Double?, changeTo = Look.kaneki, chudAt = 0.0, shattered = false, clawLean: Float = 0
    /// Anime impact & crimson cracks spread, then the picture shatters and the new look emerges behind it.
    static let breakAt = 1.1, changeLength = 3.6, scribbleLength = 2.4
    static let vanish = 1.5, burstLength = vanish + (duration - 0.25) / 1.25
    static let lengths: [Power: Double] = [.blackFlames: 8, .redMoon: 9, .eyes: 5.6, .kagune: 9, .kakugan: 5.6, .nothing: 9]
    /// The big red button waits for a real hand. Seconds after the press: the bomb lands at `bonk`, all is over at `buttonShow`.
    static let buttonAt = SIMD2<Float>(1.42, 0.30), buttonWait = 20.0, bonk = 3.2, buttonShow = 10.0
    private(set) var pressedAt: Double?
    private var squash: Float = 0, pressing = 0.0, handAway = false
    private func watchButton(_ clock: Double, _ dt: Double) {
        guard let s = spell, s.kind == .billions, pressedAt == nil else {
            squash = max(0, squash - Float(dt) * 4)
            return
        }
        guard handSigns else {  // nobody is watching the hands, so it presses itself
            if clock - s.at > 1.5 { pressedAt = clock }
            return
        }
        let b = Effect.buttonAt
        let depth = hands.points.filter { abs($0.x - b.x) < 0.13 && $0.y > b.y - 0.12 }.map { (b.y + 0.085 - $0.y) / 0.085 }.max() ?? 0
        if depth <= 0 { handAway = true }  // a hand that was already there when it came up does not count
        let down = handAway && clock - s.at > 0.5 ? min(1, max(0, depth)) : 0
        squash += (down - squash) * 0.5
        pressing = down > 0.5 ? pressing + dt : 0
        if pressing > 0.08 { pressedAt = clock }
    }
    private func spellOver(_ s: (kind: Power, at: Double), _ clock: Double) -> Bool {
        guard s.kind == .billions else { return clock - s.at >= Effect.lengths[s.kind]! }
        return pressedAt.map { clock - $0 >= Effect.buttonShow } ?? (clock - s.at >= Effect.buttonWait + 0.6)
    }
    private var wantedPower: Power?, lastBreak: Double?, handsLogged = 0.0
    /// Starts at the next frame, unless another one (or the entrance) is still playing.
    func cast(_ p: Power) { wantedPower = p }
    var busy: Bool { burstAt != nil || spell != nil || changeAt != nil }

    /// Moves the powers forward and returns where the crow timeline is: backwards while you scatter, forwards while you return.
    private func powers(_ t: Double, _ clock: Double, live: Bool) -> (t: Double, backwards: Bool) {
        let dt = min(0.1, max(0, clock - (lastClock ?? clock)))
        lastClock = clock
        if handSigns, live, hands.found > 0, clock - handsLogged > 0.5 {  // positions only, to see why a gesture was missed
            handsLogged = clock
            let f = tracker.face
            let list = hands.hands.map { h -> String in
                let p = (h.palm - f.centre) / f.scale
                return String(format: "%@%@ %.1f,%.1f", "\(h.pose)", h.fist ? " fist" : "", p.x, p.y)
            }
            log.info("hands \(self.hands.found) face \(f.confidence): \(list.joined(separator: " | "), privacy: .public)")
        }
        if handSigns, live, let sign = signs.read(hands.hands, face: tracker.face, at: clock), wantedPower == nil {
            log.notice("gesture \(String(describing: sign), privacy: .public)")
            switch sign {
            case .seal: wantedPower = .becomeItachi
            case .crack: wantedPower = .becomeKaneki
            case .kagune: wantedPower = .kagune
            case .cry: wantedPower = .becomeChud
            }
        }
        if let b = burstAt, clock - b >= Effect.burstLength { burstAt = nil }
        if let s = spell, spellOver(s, clock) { spell = nil }
        watchButton(clock, dt)
        shattered = false
        if let c = changeAt {
            if clock - c >= Effect.breakAt, lastBreak != c {
                lastBreak = c
                look = changeTo
                chudAt = clock
                lessonAt = clock + 0.9  // when the scribble is gone
                shattered = true  // keep the last picture of the old look: its pieces fly away
            }
            if clock - c >= (changeTo == .kaneki ? Effect.changeLength : Effect.scribbleLength) { changeAt = nil }
        }
        if !live || t < Effect.duration {
            burstAt = nil
            spell = nil
            changeAt = nil
            ballLevel = 0
            wantedPower = nil
            return (t, false)
        }
        if let w = wantedPower, !busy {
            if w == .becomeKaneki {
                if !kaneki {
                    changeTo = .kaneki
                    changeAt = clock
                    if !costume { tracker.reset() }
                } else {
                    // Already Kaneki: do NOT toggle back — play Kaneki's Kakugan surge instead
                    spell = (.kakugan, clock)
                    focus = nil
                }
            } else if w == .becomeItachi {
                // Switching from Kaneki to Itachi uses Itachi's own 3D crow swarm & blood-moon burst (never Kaneki's glass shatter)
                returnToItachi = look != .itachi
                burstAt = clock
                flock = Flock()
                retargetedAt = nil
                returning = false
            } else if w == .hypergamy || (w == .nothing && teacher) {
                page = w == .nothing ? 1 : 0
                if teacher {
                    lessonAt = clock
                } else {
                    changeTo = .teacher
                    changeAt = clock
                    if !costume { tracker.reset() }
                }
            } else if w == .becomeChud || w == .nothing || w == .billions {
                if chud {  // already here: play the phrase instead
                    spell = (w == .billions ? .billions : .nothing, clock)
                    pressedAt = nil
                    squash = 0
                    pressing = 0
                    handAway = false
                } else {
                    changeTo = .chud
                    changeAt = clock
                    if !costume { tracker.reset() }
                }
            } else if look != .itachi || w == .kagune || w == .kakugan {  // each look has its own powers
                if kaneki {
                    if w == .kagune {
                        spell = (.kagune, clock)
                    } else if w == .kakugan {
                        spell = (.kakugan, clock)
                        focus = nil
                    }
                }
            } else if w == .crows {
                burstAt = clock
                flock = Flock()
                retargetedAt = nil
                returning = false
            } else {
                spell = (w, clock)
                focus = nil
                if !costume { tracker.reset() }  // it has not been following the face
            }
        }
        wantedPower = nil
        if let b = signs.ball, handSigns, burstAt == nil, !chud, !teacher {
            if ballLevel == 0 { ballAge = 0 }
            ballLevel = min(1, ballLevel + dt / 0.9)
            ball = SIMD4(b.at.x, b.at.y + b.size * 0.3, b.size, 0)
            if let h = hands.hands.min(by: { simd_distance($0.palm, b.at) < simd_distance($1.palm, b.at) }), let w = h.joints[.wrist] {
                let d = h.palm - w
                clawLean += (max(-0.9, min(0.9, atan2(d.x, max(d.y, 0.001)))) - clawLean) * 0.25
            }
        } else {
            ballLevel = max(0, ballLevel - dt / 0.35)
        }
        ballAge += dt
        if let b = burstAt.map({ clock - $0 }) {
            if b < Effect.vanish { return (4.7 - 4.45 * smooth(0, 1, b / Effect.vanish), true) }
            if !returning {
                returning = true
                retargetedAt = nil
                if returnToItachi {
                    look = .itachi
                    returnToItachi = false
                }
            }
            return (0.25 + (b - Effect.vanish) * 1.25, false)
        }
        return (t, false)
    }
    /// Seconds since a spoken power began, nil if it is not playing.
    private func since(_ p: Power, _ clock: Double) -> Double? { spell.flatMap { $0.kind == p ? clock - $0.at : nil } }
    /// Give GPU caches back once the entrance is over.
    func release() {
        vision.wait()
        ci.clearCaches()
    }

    func mask(_ frame: CIImage) -> CIImage? {
        try? seq.perform([seg], on: frame)
        guard let pb = seg.results?.first?.pixelBuffer else { return nil }
        let m = CIImage(cvPixelBuffer: pb, options: [.colorSpace: NSNull()])
        return m.transformed(by: CGAffineTransform(scaleX: CGFloat(W) / m.extent.width, y: CGFloat(H) / m.extent.height))
    }

    /// Send the birds to the person's actual outline.
    private func retarget(_ m: CIImage, _ t: Double, settled: Bool = false) {
        let w = 96
        let h = 54
        var px = [UInt8](repeating: 0, count: w * h * 4)
        ci.render(
            m.transformed(by: CGAffineTransform(scaleX: CGFloat(w) / CGFloat(W), y: CGFloat(h) / CGFloat(H))), toBitmap: &px,
            rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: nil)
        var pts: [SIMD2<Float>] = []
        for y in 0..<h {
            for x in 0..<w where px[(y * w + x) * 4] > 128 {
                pts.append(SIMD2((Float(x) + 0.5) / 48 * 1.7778 - 1.7778, 1 - (Float(y) + 0.5) / 27))
            }
        }
        if pts.count > 60 {
            flock.aim(pts, at: settled ? -9 : Float(t))
            retargetedAt = t
        }
    }
    /// Room brightness and skin tone, so the costume is lit like the room and hands stay visible.
    private func sampleLight(_ live: CIImage, _ face: Face) {
        var px = [UInt8](repeating: 0, count: 64 * 36 * 4)
        ci.render(
            live.transformed(by: CGAffineTransform(scaleX: 1 / 30, y: 1 / 30)), toBitmap: &px, rowBytes: 256,
            bounds: CGRect(x: 0, y: 0, width: 64, height: 36), format: .RGBA8, colorSpace: rgb)
        func at(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let i = (min(35, max(0, y)) * 64 + min(63, max(0, x))) * 4
            return SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2])) / 255
        }
        var sum = SIMD3<Float>.zero
        for y in 0..<36 { for x in 0..<64 { sum += at(x, y) } }
        let k = SIMD3<Float>(0.299, 0.587, 0.114)
        let s = at(Int(face.cheek.x * 36), 35 - Int(face.cheek.y * 36))
        let amb = 0.35 + 0.35 * simd_dot(sum / 2304, k) + 0.55 * simd_dot(s, k)
        let new = SIMD4(s.x - s.y, s.y - s.z, min(1, amb), s.x - s.y > 0.03 ? 1 : 0)
        skin = skin.w == 0 ? new : skin + (new - skin) * 0.4
    }

    func render(t: Double, live input: CIImage?, mask given: CIImage? = nil, plate: CIImage?, clock: Double = CACurrentMediaTime())
        -> CIImage
    {
        let asked = CACurrentMediaTime()
        vision.wait()
        visionWait = CACurrentMediaTime() - asked
        let (moved, backwards) = powers(t, clock, live: input != nil)
        let flamesFor = since(.blackFlames, clock)
        let moonFor = since(.redMoon, clock)
        let eyesFor = since(.eyes, clock)
        let flames = flamesFor.map { smooth(0.35, 2.0, $0) * (1 - smooth(6.4, 8, $0)) } ?? 0
        let changeFor = changeAt.map { clock - $0 }
        let kaguneFor = since(.kagune, clock)
        let kakuganFor = since(.kakugan, clock)
        let costume = self.costume || look != .itachi
        let nothingFor = since(.nothing, clock)
        let billionsFor = since(.billions, clock)
        let pressFor = billionsFor == nil ? nil : pressedAt.map { clock - $0 }
        let scribbling = changeFor != nil && changeTo != .kaneki
        let casting = spell != nil || changeFor != nil
        let follow =
            costume || moonFor != nil || eyesFor != nil || kakuganFor != nil || changeFor != nil  // needs the face
            || (handSigns && !hands.hands.isEmpty)  // to tell where a hand is on it
        let power = casting || ballLevel > 0
        let intro = moved < Effect.duration || input == nil
        let t = input == nil ? min(moved, 1) : moved
        var live = input
        if !intro, !costume, !power, let live {  // nothing to draw, but keep watching for hand signs
            pendingLive = nil
            pendingMask = nil
            if handSigns { DispatchQueue.global(qos: .userInteractive).async(group: vision) { [self] in hands.update(live) } }
            if follow { DispatchQueue.global(qos: .userInteractive).async(group: vision) { [self] in tracker.update(live) } }
            return live
        }
        var m = given
        var f = tracker.face
        var fingers: [Hand.Bone] = []
        let needMask = given == nil && (costume || t < 4.75 || casting)
        if live != nil, costume || needMask || power {
            // Vision studies the newest frame while the GPU draws the one before it: 33 ms of delay, but always aligned.
            let newest = live!
            let q = DispatchQueue.global(qos: .userInteractive)
            func study() {
                pendingLive = newest
                let at = tracker.face
                tracker.covered = hands.hands.contains { h in  // keep the look on while hands hide the face
                    h.joints.values.contains { simd_distance($0, at.centre) < at.scale * 1.3 }
                }
                if needMask { q.async(group: vision) { [self] in pendingMask = mask(newest) } }
                if follow { q.async(group: vision) { [self] in tracker.update(newest) } }
                if handSigns, !intro { q.async(group: vision) { [self] in hands.update(newest) } }
            }
            if pendingLive == nil || (needMask && pendingMask == nil) {
                study()
                vision.wait()
            }
            live = pendingLive
            if needMask { m = pendingMask }
            f = tracker.face
            fingers = handSigns && !intro && costume ? hands.hands.flatMap(\.bones) : []
            frame += 1
            if costume, skin.w == 0 || frame % 6 == 0 { sampleLight(live!, f) }
            study()
        } else {
            pendingLive = nil
            pendingMask = nil
        }
        if live != nil, let m, intro, retargetedAt == nil, t < 1.7 || backwards { retarget(m, t, settled: backwards) }
        if !intro, !power, !teacher, f.confidence < 0.01, let live { return live }
        if teacher { teach(clock) }

        let cb = queue.makeCommandBuffer()!
        let wear: Float = costume && live != nil ? 1 : 0
        if let live { ci.render(live, to: liveT, commandBuffer: cb, bounds: full, colorSpace: rgb) }
        if let m {
            ci.render(
                m.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)), to: maskT, commandBuffer: cb,
                bounds: CGRect(x: 0, y: 0, width: 960, height: 540), colorSpace: rgb)
        }
        let gen = smooth(0.1, 0.8, t) * (1 - smooth(2.9, 4.1, t))
        let burst = smooth(2.0, 2.5, t) * (1 - smooth(3.2, 4.5, t))
        let idle = clock.truncatingRemainder(dividingBy: 11)
        let spun =
            flamesFor.map { smooth(0, 6.5, $0) * 8 * .pi } ?? moonFor.map { smooth(0, 7.5, $0) * 8 * .pi } ?? eyesFor.map {
                smooth(0.2, 2.7, $0) * 10 * .pi
            } ?? 0
        // Sharingan / Kakugan: push in on the eyes, hold, pull back
        let zoomFor = eyesFor ?? kakuganFor
        let push = zoomFor.map { smooth(0.15, 0.75, $0) * (1 - smooth(4.8, 5.5, $0)) } ?? 0
        let speed =
            zoomFor.map { smooth(0.15, 0.4, $0) * (1 - smooth(0.5, 0.8, $0)) + smooth(4.8, 5.1, $0) * (1 - smooth(5.2, 5.5, $0)) } ?? 0
        let target =
            kakuganFor != nil && f.eyeR.z > 0
            ? f.centre * 0.65 + SIMD2(f.eyeR.x, f.eyeR.y) * 0.35
            : f.centre
        focus = focus.map { $0 + (target - $0) * 0.2 } ?? (f.confidence > 0.2 ? target : nil)  // steadier than the tracker
        let near = Double(f.confidence) * push
        let zoom = 1 + (max(1.5, min(3.6, 0.58 / Double(f.scale))) - 1) * near + 0.05 * near * sin(clock * 0.9)
        let aim = focus ?? SIMD2(0.889, 0.5)
        func framed(_ c: Float, _ size: Float) -> Float {  // stay inside the picture
            let half = Float(0.5 / zoom)
            return max(half, min(1 - half, 0.5 + (c / size - 0.5) * Float(near)))
        }
        let spin = t < 4.5 ? -pow(4.5 - t, 2) * 1.5 : -smooth(0, 1.6, idle) * 2 * .pi - spun
        let red = SIMD3<Float>(1.0, 0.15, 0.085)
        let light = simd_mix(SIMD3(0.42, 0.42, 0.46), red, SIMD3(repeating: plate == nil ? Float(1 - smooth(2.9, 3.9, t)) : Float(gen)))
        let T = Float(clock.truncatingRemainder(dividingBy: 600))
        var u = Uniforms(
            time: SIMD4(Float(t), T, Float(smooth(1.65, 2.9, t)), Float(smooth(2.45, 3.0, t))),
            env: SIMD4(
                Float(gen), Float(smooth(0.8, 1.9, t) * (1 - smooth(2.8, 4.2, t))),
                live == nil ? 0 : Float(plate == nil ? smooth(2.8, 3.9, t) : smooth(2.6, 3.7, t)),
                Float(0.10 + burst + 0.25 * flames + (moonFor == nil ? 0 : 0.3) + 0.2 * push)),
            env2: SIMD4(
                Float(smooth(0, 0.6, t) * (1 - smooth(3.3, 4.7, t))) * (plate == nil ? 0.6 : 1), Float(1 - smooth(2.8, 3.3, t)),
                Float(spin), f.sway),
            flags: SIMD4(plate == nil ? 0 : 1, wear, m == nil ? 0 : 1, live == nil ? 2 : 1),
            head: SIMD4(f.centre.x, f.centre.y, f.scale, f.roll), headR: SIMD4(f.yaw, f.pitch, f.confidence, f.bodyRoll), eyeL: f.eyeL,
            eyeR: f.eyeR, shapeL: f.shapeL, shapeR: f.shapeR, skin: skin,
            light: SIMD4(light, plate == nil ? Float(1 - smooth(2.9, 3.9, t)) : 0.35 + 0.65 * Float(gen)),
            power: SIMD4(
                Float(flames), Float(flamesFor ?? 0), intro ? 0 : Float(smooth(0, 1, ballLevel)), fingers.isEmpty ? 0 : 1),
            ball: SIMD4(ball.x, ball.y, ball.z * (0.22 + 0.66 * Float(smooth(0, 1, ballLevel))), Float(ballAge)),
            spell: SIMD4(
                Float(moonFor.map { 2.3 * pow(smooth(0.35, 1.9, $0), 1.5) * (1 - smooth(7.7, 8.9, $0)) } ?? 0), Float(moonFor ?? 0),
                Float(eyesFor != nil ? push : 0), Float(eyesFor.map { smooth(2.5, 3.0, $0) } ?? 0)),
            view: SIMD4(framed(aim.x, 1.77777778), framed(aim.y, 1), Float(1 / zoom), Float(speed * Double(f.confidence))),
            kaneki: SIMD4(
                kaneki ? 1 : 0, Float(changeFor ?? -1),
                Float(kaguneFor.map { smooth(0, 1.5, $0) * (1 - smooth(7.6, 9, $0)) } ?? 0), Float(kaguneFor ?? 0)),
            claw: SIMD4(kaneki && !intro ? Float(ballLevel) : 0, clawLean, ball.z, Float(kakuganFor != nil ? push : 0)),
            chud: SIMD4(
                chud ? 1 : 0, 130 * min(1, max(0, (f.mouth - 0.07) / 0.3)),
                Float(
                    max(
                        smooth(0.9, 2.2, clock - chudAt) * (1 - smooth(6.5, 7.5, clock - chudAt)),
                        nothingFor.map { smooth(0.3, 1.5, $0) * (1 - smooth(7.8, 8.9, $0)) } ?? pressFor.map {
                            smooth(4.6, 5.8, $0) * (1 - smooth(9, 9.8, $0))
                        } ?? 0)),
                Float(smooth(0.9, 3.0, clock - chudAt) + smooth(9, 10, clock - chudAt))),
            chudPlay: SIMD4(Float(changeFor ?? -1), scribbling ? 1 : 0, Float(nothingFor ?? -1), Float(billionsFor ?? -1)),
            button: SIMD4(
                Float(pressFor ?? -1), squash,
                pressFor == nil ? Float(billionsFor.map { smooth(Effect.buttonWait, Effect.buttonWait + 0.6, $0) } ?? 0) : 0,
                Float(pressFor.map { $0 < Effect.bonk ? 0 : exp(-($0 - Effect.bonk) * 4) * cos(($0 - Effect.bonk) * 20) } ?? 0)),
            teach: SIMD4(pointer.x, pointer.y, Float(clock - lessonAt), Float(page)), teacher: .zero)
        // the teacher is small and stays put: the wearer's moves become a lean, a bounce and the head
        let seat = TeacherArt.feet
        let lean = max(-0.28, min(0.28, (f.centre.x - 0.889) * 0.45))
        let stretch = 1 + 0.010 * Float(sin(clock * 2.6)) + 0.05 * min(1, max(0, (f.mouth - 0.07) / 0.3))
        u.teacher = SIMD4(seat.x, seat.y, stretch, lean)
        var h = u  // the head of the big drawing, moved onto the small body
        let tall = 0.535 * stretch
        h.head = SIMD4(seat.x + lean * tall, seat.y + tall, TeacherArt.headSize, f.roll * 0.9 - lean * 0.25)
        h.headR.z = 1
        h.flags.z = 0
        h.power.w = 0
        h.chud = SIMD4(2, u.chud.y, 0, 0)
        h.button = .zero
        let ub = MemoryLayout<Uniforms>.stride
        func pass(
            _ targets: [(MTLTexture, MTLTexture?)], clear: Bool, depth z: Bool = false, colour: Double = 0,
            _ body: (MTLRenderCommandEncoder) -> Void
        ) {
            let d = MTLRenderPassDescriptor()
            for (i, x) in targets.enumerated() {
                let a = d.colorAttachments[i]!
                a.texture = x.0
                a.loadAction = clear ? .clear : .load
                a.clearColor = MTLClearColor(red: colour, green: colour, blue: colour, alpha: colour)
                a.storeAction = .store
                if let r = x.1 {
                    a.resolveTexture = r
                    a.storeAction = .multisampleResolve
                }
            }
            if z {
                d.depthAttachment.texture = depth
                d.depthAttachment.loadAction = .clear
                d.depthAttachment.clearDepth = 1
                d.depthAttachment.storeAction = .dontCare
            }
            let e = cb.makeRenderCommandEncoder(descriptor: d)!
            body(e)
            e.endEncoding()
        }
        if shattered {
            let b = cb.makeBlitCommandEncoder()!
            b.copy(from: dressT, to: brokenT)
            b.endEncoding()
        }
        if teacher { pass([(white, nil)], clear: true, colour: 1) { _ in } }
        turn = (turn + 1) % outs.count
        let out = outs[turn]

        if live != nil, wear > 0, !fingers.isEmpty {
            pass([(handT, nil)], clear: true) { e in
                e.setRenderPipelineState(handP)
                e.setFragmentBytes(&u, length: ub, index: 0)
                e.setFragmentBytes(fingers, length: fingers.count * MemoryLayout<Hand.Bone>.stride, index: 1)
                var n = Int32(fingers.count)
                e.setFragmentBytes(&n, length: 4, index: 2)
                e.setFragmentTexture(liveT, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        func outline() {  // blurred silhouette
            if live != nil, m != nil {
                shrink.encode(commandBuffer: cb, sourceTexture: maskT, destinationTexture: softIn)
            } else {
                pass([(softIn, nil)], clear: true) { _ in }
            }
            softBlur.encode(commandBuffer: cb, sourceTexture: softIn, destinationTexture: softT)
        }
        if live != nil, teacher {
            pass([(msDress, brokenT), (msMask, headM)], clear: true, depth: true) { e in
                e.setRenderPipelineState(chudP)
                e.setDepthStencilState(depthOff)
                e.setFragmentBytes(&h, length: ub, index: 0)
                e.setFragmentTextures([white, maskT, cloudT, handT, chudSheets[3], chudSheets[1], chudSheets[2]], range: 0..<7)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            pass([(intro || power ? dressT : out, nil), (dressM, nil)], clear: true) { e in
                e.setRenderPipelineState(teacherP)
                e.setFragmentBytes(&u, length: ub, index: 0)
                e.setFragmentTextures([classroom[0], classroom[1 + page], classroom[3], classroom[4], brokenT, headM], range: 0..<6)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        } else if live != nil {  // the person, in costume
            pass([(msDress, intro || power ? dressT : out), (msMask, dressM)], clear: true, depth: true) { e in
                e.setRenderPipelineState(chud ? chudP : kaneki ? kanekiP : dressP)
                e.setDepthStencilState(depthOff)
                e.setFragmentBytes(&u, length: ub, index: 0)
                e.setFragmentTextures([liveT, maskT, cloudT, handT] + chudSheets[0..<3], range: 0..<7)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                guard !chud, wear > 0, f.confidence > 0.01, !intro || t > 1.6 else { return }
                e.setDepthStencilState(depthOn)
                e.setVertexBytes(&u, length: ub, index: 1)
                e.setFragmentTextures([kaneki ? kanekiMaskT : badgeT, handT], range: 0..<2)
                let parts =
                    kaneki
                    ? [(occluder, hideP), (cap, headP), (ghoulMask, headP), (kanekiHair, headP), (kanekiStrands, strandP)]
                    : [(occluder, hideP), (cap, headP), (band, headP), (hair, headP), (strands, strandP)]
                for (b, p) in parts {
                    e.setRenderPipelineState(p)
                    b.draw(e)
                }
            }
        }
        if intro {
            if let plate, plateID != ObjectIdentifier(plate) {
                ci.render(plate, to: plateT, commandBuffer: cb, bounds: full, colorSpace: rgb)
                plateID = ObjectIdentifier(plate)
            }
            if plate == nil, u.env.z < 1 {
                pass([(skyT, nil)], clear: true) { e in
                    e.setRenderPipelineState(skyP)
                    e.setFragmentBytes(&u, length: ub, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
            }
            outline()

            // motion blur: average several moments inside one shutter opening
            let ptr = instances.contents().bindMemory(to: Inst.self, capacity: 12000)
            var used = 0
            var runs: [[(Int, Int, Int, Int)]] = Array(repeating: [], count: 3)
            for n in Set(Effect.blurSteps) {
                for s in 0..<n {
                    let st = Float(t) + Float(s) / Float(n) * 0.0105
                    let b = flock.birds(st, layerTime: Float(t), backwards: backwards)
                    let p = flock.feathers(st, layerTime: Float(t))
                    for l in 0..<3 where Effect.blurSteps[l] == n {
                        let a = used
                        for i in b[l] {
                            ptr[used] = i
                            used += 1
                        }
                        let c = used
                        for i in p[l] {
                            ptr[used] = i
                            used += 1
                        }
                        runs[l].append((a, c - a, c, used - c))
                    }
                }
            }
            for l in 0..<3 {
                pass([(layers[l], nil)], clear: true) { _ in }
                for (a, na, c, nc) in runs[l] where na + nc > 0 {
                    pass([(msColor, tmp)], clear: true, depth: true) { e in
                        e.setRenderPipelineState(crowP)
                        e.setDepthStencilState(depthOn)
                        e.setFragmentBytes(&u, length: ub, index: 0)
                        for (mesh, first, count) in [(crow, a, na), (plume, c, nc)] where count > 0 {
                            e.setVertexBuffer(instances, offset: first * MemoryLayout<Inst>.stride, index: 1)
                            mesh.draw(e, count)
                        }
                    }
                    pass([(layers[l], nil)], clear: false) { e in
                        var k = 1 / Float(Effect.blurSteps[l])
                        e.setRenderPipelineState(copyP)
                        e.setFragmentBytes(&k, length: 4, index: 0)
                        e.setFragmentTexture(tmp, index: 0)
                        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    }
                }
            }
            let close = runs[2].contains { $0.1 + $0.3 > 0 }
            if close { lensBlur.encode(commandBuffer: cb, sourceTexture: layers[2], destinationTexture: nearBlur) }
            pass([(out, nil)], clear: true) { e in
                e.setRenderPipelineState(finalP)
                e.setFragmentBytes(&u, length: ub, index: 0)
                e.setFragmentTextures(
                    [dressT, dressM, plate == nil ? skyT : plateT, layers[0], layers[1], close ? nearBlur : layers[2], softT], range: 0..<7)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        if power, !intro {
            func quad(_ to: MTLTexture, _ p: MTLRenderPipelineState, _ from: [MTLTexture]) {
                pass([(to, nil)], clear: true) { e in
                    e.setRenderPipelineState(p)
                    e.setFragmentBytes(&u, length: ub, index: 0)
                    if !from.isEmpty { e.setFragmentTextures(from, range: 0..<from.count) }
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
            }
            if flames > 0 {
                outline()
                quad(blackT, blackP, [softT])
            }
            if ballLevel > 0, !kaneki { quad(fireT, ballP, []) }
            if moonFor != nil { quad(skyT, skyP, []) }
            if scribbling || ((chud || teacher) && changeFor == nil) {
                quad(out, chudPlayP, [dressT, dressM, chudSheets[2], handT])
            } else if kaneki || changeFor != nil {
                if kaguneFor != nil || (kaneki && changeFor.map({ $0 >= Effect.breakAt }) == true) {
                    quad(skyT, ghoulSkyP, [])
                }
                quad(out, ghoulP, [dressT, dressM, brokenT, skyT])
            } else {
                quad(out, powerP, [dressT, dressM, blackT, fireT, skyT])
            }
        }
        cb.commit()
        cb.waitUntilCompleted()
        gpuTime = cb.gpuEndTime - cb.gpuStartTime
        if let e = cb.error { log.error("gpu: \(e)") }
        return CIImage(mtlTexture: out, options: [.colorSpace: rgb])!.cropped(to: full)
    }
}
