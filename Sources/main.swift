import AVFoundation
import AppKit
import CoreImage
import CoreMediaIO
import ServiceManagement

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render"), i + 1 < args.count { renderPreview(to: args[i + 1]); exit(0) }
if let i = args.firstIndex(of: "--selftest") { exit(selfTest(i + 1 < args.count ? args[i + 1] : "all") ? 0 : 1) }
if args.contains("--status") {
    if let d = obsDevice() { print("OBS virtual camera found, streams \(ids(d, kCMIODevicePropertyStreams).count), in use: \(running(d))") }
    else { print("OBS virtual camera not found") }
    exit(0)
}

final class RealCam: VirtualCam {
    let device: CMIOObjectID, sink: Sink
    init?() { guard let d = obsDevice(), let s = Sink(d) else { return nil }; device = d; sink = s }
    var isRunning: Bool { running(device) }
    func startSink() -> Bool { sink.start() }
    func stopSink() { sink.stop() }
}

/// Everything below runs on `queue`, except camera frames, which arrive on `frames` and are handed over under a lock.
final class Engine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "engine", qos: .userInteractive), frames = DispatchQueue(label: "frames", qos: .userInteractive)
    private let camQueue = DispatchQueue(label: "camera") // start/stop block for up to a second
    private let discord = DiscordLog.all()
    private var probeAt: Double?
    private var lastOpen = 0.0, released = true
    private var timer: DispatchSourceTimer?
    private var cam: RealCam?, session: Session?, capture: AVCaptureSession?
    private let fx = Effect(), lock = NSLock()
    private var latest: CVPixelBuffer?, start: Double?, lastCheck = 0.0, lastSearch = -100.0
    private var lead = 0.0 // empty scene first, so friends have time to connect
    private var plate: CIImage? = CIImage(contentsOf: plateURL), plateAt: Double?
    var onStatus: (String) -> Void = { _ in }
    private var status = "" { didSet { if status != oldValue { print(status); let s = status; DispatchQueue.main.async { self.onStatus(s) } } } }

    func run() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .milliseconds(2))
        t.setEventHandler { [unowned self] in autoreleasepool { self.step() } }
        timer = t; t.resume()
    }

    private func step() {
        let now = CACurrentMediaTime()
        if session == nil {
            guard now - lastSearch > 3 else { return }
            lastSearch = now
            guard let c = RealCam() else { status = "Waiting for the OBS virtual camera"; return }
            cam = c; session = Session(c)
            session!.calibrate(); print("driver counts our own feed:", session!.countsSelf)
            status = "Ready"
        }
        guard let session, let cam else { return }
        for e in discord.flatMap({ $0.poll() }) {
            switch e {
            case .callCameraOn: // the preview window already used up one entrance; the call gets its own
                if session.active { print("call camera on: replaying"); fx.reset(); start = nil; released = false; lead = 0.5 }
            case .cameraStopped: probeAt = now + 0.4
            }
        }
        if let p = probeAt, now >= p {
            probeAt = nil
            if session.active, session.countsSelf, session.probe(now: now) == .left { if plateAt == nil { closeCamera() }; status = "Ready"; return }
        }
        if now - lastCheck > 0.1 {
            lastCheck = now
            switch session.tick(now: now) {
            case .appeared: fx.reset(); start = nil; lead = 0.5; released = false; lastOpen = now; if openCamera() { status = "On air" }
            case .left: if plateAt == nil { closeCamera() }; status = "Ready"
            case .none:
                if session.active, capture == nil, now - lastOpen > 1 { lastOpen = now; if openCamera() { status = "On air" } }
                if !session.active, now - lastSearch > 3 { // driver may be reinstalled or restarted
                    lastSearch = now
                    if obsDevice() != cam.device { self.session = nil; self.cam = nil; lastSearch = -100; return }
                }
            }
        }
        lock.lock(); let pb = latest; lock.unlock()
        let live = pb.map { fitFill(CIImage(cvPixelBuffer: $0)) }
        if let at = plateAt, now >= at, let live { savePlate(live) }
        guard session.active else { return }
        if start == nil, live != nil { start = now + lead } // hold the opening frame until the camera delivers
        if !released, let s = start, now - s > Effect.duration + 1 { fx.release(); released = true }
        cam.sink.send(fx.render(t: start.map { max(0, now - $0) } ?? 0, live: live, plate: plate), fx.ci)
    }

    private func openCamera() -> Bool {
        guard capture == nil else { return true }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { status = "Camera permission needed"; return false }
        let wanted = UserDefaults.standard.string(forKey: "camera")
        let all = Engine.cameras()
        guard let d = all.first(where: { $0.uniqueID == wanted }) ?? all.first, let input = try? AVCaptureDeviceInput(device: d) else { status = "No camera"; return false }
        let s = AVCaptureSession(), out = AVCaptureVideoDataOutput()
        s.beginConfiguration()
        s.sessionPreset = s.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        out.alwaysDiscardsLateVideoFrames = true; out.setSampleBufferDelegate(self, queue: frames)
        if s.canAddInput(input) { s.addInput(input) }; if s.canAddOutput(out) { s.addOutput(out) }
        s.commitConfiguration(); capture = s
        camQueue.async { s.startRunning() }
        return true
    }
    private func closeCamera() {
        guard let s = capture else { return }
        capture = nil
        for case let o as AVCaptureVideoDataOutput in s.outputs { o.setSampleBufferDelegate(nil, queue: nil) }
        camQueue.async { s.stopRunning() }
        frames.sync {}
        lock.lock(); latest = nil; lock.unlock()
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        lock.lock(); latest = CMSampleBufferGetImageBuffer(b); lock.unlock()
    }
    static func cameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified)
            .devices.filter { $0.uniqueID.uppercased() != obsUID }
    }

    private func savePlate(_ live: CIImage) {
        plateAt = nil
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        do {
            try fx.ci.writePNGRepresentation(of: live, to: plateURL, format: .RGBA8, colorSpace: rgb)
            plate = CIImage(contentsOf: plateURL); NSSound(named: "Glass")?.play()
        } catch { print("could not save room photo:", error) }
        if session?.active != true { closeCamera() }
    }
    func photographRoom() { queue.async { if self.openCamera() { self.plateAt = CACurrentMediaTime() + 8 } } }
    func forgetRoom() { queue.async { try? FileManager.default.removeItem(at: plateURL); self.plate = nil } }
    func replay() { queue.async { self.fx.reset(); self.start = nil; self.released = false } }
    func wear(_ on: Bool) { queue.async { self.fx.costume = on } }
    func switchCamera() { queue.async { if self.capture != nil { self.closeCamera(); _ = self.openCamera() } } }
    func shutdown() { queue.sync { timer?.cancel(); session?.forceStop(); closeCamera(); camQueue.sync {} } }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let engine = Engine(), item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var status = "Starting"
    var look: Bool { UserDefaults.standard.object(forKey: "itachiLook") as? Bool ?? true }
    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.image = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "Discord Appearances")
        let m = NSMenu(); m.delegate = self; item.menu = m
        engine.onStatus = { [unowned self] in self.status = $0 }
        AVCaptureDevice.requestAccess(for: .video) { ok in if !ok { print("camera permission denied") } }
        engine.wear(look); engine.run()
    }
    func applicationWillTerminate(_ n: Notification) { engine.shutdown() }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(withTitle: status, action: nil, keyEquivalent: ""); m.addItem(.separator())
        func add(_ t: String, _ a: Selector, on: Bool = false, _ obj: Any? = nil) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = obj }
        add("Replay Entrance", #selector(replay))
        add("Itachi Look", #selector(toggleLook), on: look)
        add("Photograph Empty Room (8 s to step away)", #selector(room))
        if FileManager.default.fileExists(atPath: plateURL.path) { add("Use Red Moon Instead", #selector(moon)) }
        m.addItem(.separator())
        let cams = Engine.cameras(), saved = UserDefaults.standard.string(forKey: "camera"), cur = cams.first { $0.uniqueID == saved } ?? cams.first
        for c in cams { add(c.localizedName, #selector(pick(_:)), on: c == cur, c.uniqueID) }
        m.addItem(.separator())
        add("Start at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        add("Quit", #selector(quit))
    }
    @objc func replay() { engine.replay() }
    @objc func toggleLook() { UserDefaults.standard.set(!look, forKey: "itachiLook"); engine.wear(look) }
    @objc func room() { engine.photographRoom() }
    @objc func moon() { engine.forgetRoom() }
    @objc func pick(_ i: NSMenuItem) { UserDefaults.standard.set(i.representedObject as? String, forKey: "camera"); engine.switchCamera() }
    @objc func login() { let s = SMAppService.mainApp; do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { print("login item:", error) } }
    @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared, delegate = App()
app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
