import Foundation

/// The virtual camera as seen by the session logic; faked in tests.
protocol VirtualCam: AnyObject {
    var isRunning: Bool { get }  // any client (or possibly our own sink) is using it
    func startSink() -> Bool
    func stopSink()
}

/// Decides when somebody is watching. Off -> on starts a new entrance; on -> off releases the real camera.
/// Not thread safe: call from one queue.
final class Session {
    enum Event { case none, appeared, left }
    private let cam: VirtualCam
    /// True if the driver counts our own sink as "running", so we must briefly drop it to see who is left.
    private(set) var countsSelf = false
    private(set) var active = false
    private var offSince: Double?, lastProbe = 0.0
    let wait: (Double) -> Void
    static let probeEvery = 30.0, offGrace = 0.4

    init(_ c: VirtualCam, wait: @escaping (Double) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        cam = c
        self.wait = wait
    }

    /// Run while idle. Returns false if someone is already watching or the sink won't start.
    @discardableResult func calibrate() -> Bool {
        guard !active, !cam.isRunning, cam.startSink() else { return false }
        wait(0.5)
        countsSelf = cam.isRunning
        cam.stopSink()
        wait(0.3)
        return true
    }

    func tick(now: Double) -> Event {
        if !active {
            guard cam.isRunning, cam.startSink() else { return .none }
            active = true
            offSince = nil
            lastProbe = now
            return .appeared
        }
        if countsSelf {
            guard now - lastProbe >= Session.probeEvery else { return .none }
            return probe(now: now)
        }
        if cam.isRunning {
            offSince = nil
            return .none
        }
        if offSince == nil { offSince = now }
        guard now - offSince! >= Session.offGrace else { return .none }
        cam.stopSink()
        active = false
        return .left
    }

    /// Drop our sink for a moment; if nothing else keeps the camera on, we're done.
    func probe(now: Double) -> Event {
        guard active else { return .none }
        lastProbe = now
        cam.stopSink()
        wait(0.004)  // macOS updates the flag in ~1 ms; stay under one 60 fps frame so OBS's placeholder rarely shows
        if cam.isRunning, cam.startSink() { return .none }
        active = false
        return .left
    }
    func forceStop() {
        if active {
            cam.stopSink()
            active = false
        }
    }
}
