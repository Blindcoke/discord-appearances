import AVFoundation
import AppKit
import CoreImage
import CoreMediaIO
import ServiceManagement

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    renderPreview(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--powers"), i + 1 < args.count {
    renderPowers(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--kaneki"), i + 1 < args.count {
    renderKaneki(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--chud"), i + 1 < args.count {
    renderChud(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--teacher"), i + 1 < args.count {
    renderTeacher(to: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--gestures"), i + 1 < args.count { exit(renderGestures(to: args[i + 1]) ? 0 : 1) }
if let i = args.firstIndex(of: "--selftest") { exit(selfTest(i + 1 < args.count ? args[i + 1] : "all") ? 0 : 1) }
if args.contains("--status") {
    if let d = obsDevice() {
        print("OBS virtual camera found, streams \(ids(d, kCMIODevicePropertyStreams).count), in use: \(running(d))")
    } else {
        print("OBS virtual camera not found")
    }
    exit(0)
}

final class RealCam: VirtualCam {
    let device: CMIOObjectID, sink: Sink
    init?() {
        guard let d = obsDevice(), let s = Sink(d) else { return nil }
        device = d
        sink = s
    }
    var isRunning: Bool { running(device) }
    func startSink() -> Bool { sink.start() }
    func stopSink() { sink.stop() }
}

/// Everything below runs on `queue`, except camera frames, which arrive on `frames` and are handed over under a lock.
final class Engine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "engine", qos: .userInteractive),
        frames = DispatchQueue(label: "frames", qos: .userInteractive)
    private let camQueue = DispatchQueue(label: "camera")  // start/stop block for up to a second
    private let discord = DiscordLog.all()
    private var probeAt: Double?
    private var lastOpen = 0.0, released = true
    private var timer: DispatchSourceTimer?, activity: NSObjectProtocol?
    private var devicesWatch: PropertyWatch?, runningWatch: PropertyWatch?, observers: [NSObjectProtocol] = []
    private var frameAt = 0.0, ticks = 0
    private var cam: RealCam?, session: Session?, capture: AVCaptureSession?
    private let fx = Effect(), lock = NSLock()
    private var latest: CVPixelBuffer?, start: Double?, lastCheck = 0.0, lastSearch = -100.0
    private var lead = 0.0  // empty scene first, so friends have time to connect
    private var plate: CIImage? = CIImage(contentsOf: plateURL), plateAt: Double?
    var onStatus: (String) -> Void = { _ in }
    private var voice: AnyObject?, voiceOn = false  // a VoiceListener, on macOS 26 and later
    private var status = "" {
        didSet {
            if status != oldValue {
                log.notice("\(self.status, privacy: .public)")
                let s = status
                DispatchQueue.main.async { self.onStatus(s) }
            }
        }
    }

    func run() {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.setEventHandler { [unowned self] in autoreleasepool { self.step() } }
        timer = t
        pace(fast: false)
        t.resume()
        devicesWatch = PropertyWatch(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices, on: queue) { [unowned self] in
            lastSearch = -100
            wake()
        }
    }

    /// 30 fps while somebody is watching. Otherwise sleep: the driver tells us when the camera is opened, and a slow
    /// tick with plenty of tolerance is only a safety net.
    private func pace(fast: Bool) {
        if fast {
            timer?.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .milliseconds(2))
        } else {
            timer?.schedule(deadline: .now(), repeating: 5, leeway: .seconds(1))
        }
        // Keep App Nap away from live video, but never stop the Mac from sleeping.
        if fast, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Live camera video")
        } else if !fast, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }
    private func wake() {
        if session?.active != true {
            lastCheck = 0
            autoreleasepool { step() }
        }
    }
    private func wentIdle() {
        listen()
        if plateAt == nil {
            closeCamera()
            pace(fast: false)
        }
        status = "Ready"
    }

    private func step() {
        let now = CACurrentMediaTime()
        if session == nil {
            guard now - lastSearch > 1 else { return }
            lastSearch = now
            guard let c = RealCam() else {
                status = "Waiting for the OBS virtual camera"
                return
            }
            cam = c
            session = Session(c)
            session!.calibrate()
            log.notice("driver counts our own feed: \(self.session!.countsSelf)")
            runningWatch = PropertyWatch(c.device, kCMIODevicePropertyDeviceIsRunningSomewhere, on: queue) { [unowned self] in wake() }
            status = "Ready"
        }
        guard let session, let cam else { return }
        for e in discord.flatMap({ $0.poll() }) {
            switch e {
            case .callCameraOn:  // the preview window already used up one entrance; the call gets its own
                if session.active {
                    log.notice("call camera on: replaying")
                    fx.reset()
                    start = nil
                    released = false
                    lead = 0.5
                }
            case .cameraStopped: probeAt = now + 0.4
            }
        }
        if let p = probeAt, now >= p {
            probeAt = nil
            if session.active, session.countsSelf, session.probe(now: now) == .left {
                wentIdle()
                return
            }
        }
        if now - lastCheck > 0.1 {
            lastCheck = now
            switch session.tick(now: now) {
            case .appeared:
                pace(fast: true)
                fx.reset()
                start = nil
                lead = 0.5
                released = false
                lastOpen = now
                if openCamera() { status = "On air" }
                listen()
            case .left: wentIdle()
            case .none:
                if session.active, capture == nil, now - lastOpen > 1 {
                    lastOpen = now
                    if openCamera() { status = "On air" }
                }
                lock.lock()
                let seen = frameAt
                lock.unlock()
                if capture != nil, now - max(seen, lastOpen) > 4 {
                    log.error("camera stopped delivering; reopening")
                    closeCamera()
                    lastOpen = now - 0.5
                }  // unplugged, or back from sleep
                if !session.active, now - lastSearch > 3 {  // driver may be reinstalled or restarted
                    lastSearch = now
                    if obsDevice() != cam.device {
                        self.session = nil
                        self.cam = nil
                        runningWatch = nil
                        lastSearch = -100
                        wake()
                        return
                    }
                }
            }
        }
        lock.lock()
        let pb = latest
        lock.unlock()
        let live = pb.map { fitFill(CIImage(cvPixelBuffer: $0)) }
        if let at = plateAt, now >= at, let live { savePlate(live) }
        guard session.active else { return }
        ticks += 1
        if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue, ticks % 2 == 0 { return }  // hot Mac: 15 fps until it cools
        if start != nil, live == nil {
            start = nil
            fx.reset()
            released = false
        }  // camera lost: back to the opening scene, new entrance when it returns
        if start == nil, live != nil { start = now + lead }  // hold the opening frame until the camera delivers
        if !released, let s = start, now - s > Effect.duration + 1 {
            fx.release()
            released = true
        }
        cam.sink.send(fx.render(t: start.map { max(0, now - $0) } ?? 0, live: live, plate: plate), fx.ci)
    }

    private func openCamera() -> Bool {
        guard capture == nil else { return true }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            status = "Camera permission needed"
            return false
        }
        let wanted = UserDefaults.standard.string(forKey: "camera")
        let all = Engine.cameras()
        guard let d = all.first(where: { $0.uniqueID == wanted }) ?? all.first, let input = try? AVCaptureDeviceInput(device: d) else {
            status = "No camera"
            return false
        }
        let s = AVCaptureSession()
        let out = AVCaptureVideoDataOutput()
        s.beginConfiguration()
        s.sessionPreset = s.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: frames)
        if s.canAddInput(input) { s.addInput(input) }
        if s.canAddOutput(out) { s.addOutput(out) }
        // The camera's own format: no conversion, and far less memory than BGRA (Apple TN3121)
        let native = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        out.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: out.availableVideoPixelFormatTypes.contains(native)
                ? native : kCVPixelFormatType_32BGRA
        ]
        s.commitConfiguration()
        capture = s
        lastOpen = CACurrentMediaTime()
        let lost: (Notification) -> Void = { [unowned self] n in
            log.error("camera lost: \(n.name.rawValue, privacy: .public)")
            queue.async {
                if self.capture === s {
                    self.closeCamera()
                    self.lastOpen = CACurrentMediaTime()
                }
            }  // step() reopens, on another camera if needed
        }
        observers = [
            NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: s, queue: nil, using: lost),
            NotificationCenter.default.addObserver(
                forName: AVCaptureDevice.wasDisconnectedNotification, object: d, queue: nil, using: lost),
        ]
        camQueue.async { s.startRunning() }
        return true
    }
    private func closeCamera() {
        guard let s = capture else { return }
        capture = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        for case let o as AVCaptureVideoDataOutput in s.outputs { o.setSampleBufferDelegate(nil, queue: nil) }
        camQueue.async { s.stopRunning() }
        frames.sync {}
        lock.lock()
        latest = nil
        lock.unlock()
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        lock.lock()
        latest = CMSampleBufferGetImageBuffer(b)
        frameAt = CACurrentMediaTime()
        lock.unlock()
    }
    static func cameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified
        )
        .devices.filter { $0.uniqueID.uppercased() != obsUID }
    }

    private func savePlate(_ live: CIImage) {
        plateAt = nil
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        do {
            try fx.ci.writePNGRepresentation(of: live, to: plateURL, format: .RGBA8, colorSpace: rgb)
            plate = CIImage(contentsOf: plateURL)
            NSSound(named: "Glass")?.play()
        } catch { log.error("could not save room photo: \(error)") }
        if session?.active != true {
            closeCamera()
            pace(fast: false)
        }
    }
    func photographRoom() {
        queue.async {
            if self.openCamera() {
                self.plateAt = CACurrentMediaTime() + 8
                self.pace(fast: true)
            }
        }
    }
    func forgetRoom() {
        queue.async {
            try? FileManager.default.removeItem(at: plateURL)
            self.plate = nil
        }
    }
    func replay() {
        queue.async {
            self.fx.reset()
            self.start = nil
            self.released = false
        }
    }
    /// The microphone is open only while somebody is watching the camera.
    private func listen() {
        guard #available(macOS 26, *) else { return }
        let on = voiceOn && session?.active == true
        if voice == nil, on {
            voice = VoiceListener { [unowned self] word in
                log.notice("heard \(String(describing: word), privacy: .public)")
                cast(word.power)
            }
        }
        guard let v = voice as? VoiceListener else { return }
        if on { v.start() } else { v.stop() }
    }
    func hear(_ on: Bool) {
        queue.async {
            self.voiceOn = on
            self.listen()
        }
    }
    func watchHands(_ on: Bool) { queue.async { self.fx.handSigns = on } }
    func cast(_ p: Effect.Power) { queue.async { self.fx.cast(p) } }
    var current: Effect.Look { queue.sync { fx.look } }
    func wear(_ on: Bool) { queue.async { self.fx.costume = on } }
    func switchCamera() {
        queue.async {
            if self.capture != nil {
                self.closeCamera()
                _ = self.openCamera()
            }
        }
    }
    func shutdown() {
        queue.sync {
            timer?.cancel()
            voiceOn = false
            session?.forceStop()
            listen()
            closeCamera()
            camQueue.sync {}
        }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let engine = Engine(), item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var status = "Starting"
    var signs: Bool { UserDefaults.standard.object(forKey: "handSigns") as? Bool ?? true }
    var voice: Bool { UserDefaults.standard.object(forKey: "voice") as? Bool ?? true }
    var look: Bool { UserDefaults.standard.object(forKey: "itachiLook") as? Bool ?? true }
    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.image = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "Discord Appearances")
        let m = NSMenu()
        m.delegate = self
        item.menu = m
        engine.onStatus = { [unowned self] in self.status = $0 }
        AVCaptureDevice.requestAccess(for: .video) { ok in if !ok { log.error("camera permission denied") } }
        engine.wear(look)
        engine.watchHands(signs)
        useVoice(voice)
        engine.run()
    }
    func applicationWillTerminate(_ n: Notification) { engine.shutdown() }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(withTitle: status, action: nil, keyEquivalent: "")
        m.addItem(.separator())
        func add(_ t: String, _ a: Selector, on: Bool = false, _ obj: Any? = nil) {
            let i = m.addItem(withTitle: t, action: a, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            i.representedObject = obj
        }
        add("Replay Entrance", #selector(replay))
        switch engine.current {
        case .kaneki:
            add("Unleash Kagune", #selector(kagune))
            add("1000 Minus 7", #selector(kakugan))
            add("Become Chud", #selector(becomeChud))
            add("Return to Itachi", #selector(becomeItachi))
        case .chud:
            add("Nothing Ever Happens", #selector(nothing))
            add("Billions Must Die", #selector(billions))
            add("Explain Hypergamy", #selector(hypergamy))
            add("Become Kaneki", #selector(becomeKaneki))
            add("Return to Itachi", #selector(becomeItachi))
        case .teacher:
            add("Explain Hypergamy", #selector(hypergamy))
            add("Nothing Ever Happens", #selector(nothing))
            add("Become Chud", #selector(becomeChud))
            add("Become Kaneki", #selector(becomeKaneki))
            add("Return to Itachi", #selector(becomeItachi))
        case .itachi:
            add("Scatter into Crows", #selector(crows))
            add("Amaterasu", #selector(flames))
            add("Tsukuyomi", #selector(redMoon))
            add("Sharingan", #selector(eyes))
            add("Become Kaneki", #selector(becomeKaneki))
            add("Become Chud", #selector(becomeChud))
            add("Explain Hypergamy", #selector(hypergamy))
        }
        m.addItem(.separator())
        add("Hand Signs", #selector(toggleSigns), on: signs)
        if #available(macOS 26, *) {
            let denied = AVCaptureDevice.authorizationStatus(for: .audio) == .denied
            add(
                denied ? "Voice Spells (allow the microphone in System Settings)" : "Voice Spells", #selector(toggleVoice),
                on: voice && !denied)
        }
        add("Itachi Look", #selector(toggleLook), on: look)
        add("Photograph Empty Room (8 s to step away)", #selector(room))
        if FileManager.default.fileExists(atPath: plateURL.path) { add("Use Red Moon Instead", #selector(moon)) }
        m.addItem(.separator())
        let cams = Engine.cameras()
        let saved = UserDefaults.standard.string(forKey: "camera")
        let cur = cams.first { $0.uniqueID == saved } ?? cams.first
        for c in cams { add(c.localizedName, #selector(pick(_:)), on: c == cur, c.uniqueID) }
        m.addItem(.separator())
        add("Start at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        add("Quit", #selector(quit))
    }
    @objc func replay() { engine.replay() }
    @objc func crows() { engine.cast(.crows) }
    @objc func kagune() { engine.cast(.kagune) }
    @objc func kakugan() { engine.cast(.kakugan) }
    @objc func becomeKaneki() { engine.cast(.becomeKaneki) }
    @objc func becomeChud() { engine.cast(.becomeChud) }
    @objc func nothing() { engine.cast(.nothing) }
    @objc func hypergamy() { engine.cast(.hypergamy) }
    @objc func billions() { engine.cast(.billions) }
    @objc func becomeItachi() { engine.cast(.becomeItachi) }
    @objc func flames() { engine.cast(.blackFlames) }
    @objc func redMoon() { engine.cast(.redMoon) }
    @objc func eyes() { engine.cast(.eyes) }
    @objc func toggleSigns() {
        UserDefaults.standard.set(!signs, forKey: "handSigns")
        engine.watchHands(signs)
    }
    @objc func toggleVoice() {
        UserDefaults.standard.set(!voice, forKey: "voice")
        useVoice(voice)
    }
    func useVoice(_ on: Bool) {
        guard #available(macOS 26, *), on else { return engine.hear(false) }
        AVCaptureDevice.requestAccess(for: .audio) { [engine] ok in
            if !ok { log.error("microphone permission denied") }
            engine.hear(ok)
        }
    }
    @objc func toggleLook() {
        UserDefaults.standard.set(!look, forKey: "itachiLook")
        engine.wear(look)
    }
    @objc func room() { engine.photographRoom() }
    @objc func moon() { engine.forgetRoom() }
    @objc func pick(_ i: NSMenuItem) {
        UserDefaults.standard.set(i.representedObject as? String, forKey: "camera")
        engine.switchCamera()
    }
    @objc func login() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { log.error("login item: \(error)") }
    }
    @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
