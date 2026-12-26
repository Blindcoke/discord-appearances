import CoreImage
import CoreMediaIO

let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/DiscordAppearances")
let plateURL = support.appendingPathComponent("room.png")

// MARK: CoreMediaIO helpers for the OBS virtual camera
let obsUID = "7626645E-4425-469E-9D8B-97E0FA59AC75"
func addr(_ s: Int) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(s), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
}
func ids(_ o: CMIOObjectID, _ s: Int) -> [UInt32] {
    var a = addr(s), n: UInt32 = 0, used: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(o, &a, 0, nil, &n) == 0, n > 0 else { return [] }
    var r = [UInt32](repeating: 0, count: Int(n) / 4)
    CMIOObjectGetPropertyData(o, &a, 0, nil, n, &used, &r); return r
}
func uid(_ d: CMIOObjectID) -> String {
    var a = addr(kCMIODevicePropertyDeviceUID), used: UInt32 = 0
    var s: Unmanaged<CFString>?
    CMIOObjectGetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout.size(ofValue: s)), &used, &s)
    return (s?.takeRetainedValue() as String?) ?? ""
}
func obsDevice() -> CMIOObjectID? {
    ids(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices).first { uid($0).uppercased() == obsUID }
}
func running(_ d: CMIOObjectID) -> Bool { ids(d, kCMIODevicePropertyDeviceIsRunningSomewhere).first ?? 0 != 0 }

final class Sink {
    let device: CMIOObjectID, stream: CMIOStreamID
    private var queue: CMSimpleQueue?, pool: CVPixelBufferPool?
    init?(_ d: CMIOObjectID) {
        let s = ids(d, kCMIODevicePropertyStreams); guard s.count >= 2 else { return nil }
        device = d; stream = s[1]
        CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferWidthKey: W, kCVPixelBufferHeightKey: H,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &pool)
    }
    func start() -> Bool {
        var q: Unmanaged<CMSimpleQueue>?
        guard CMIOStreamCopyBufferQueue(stream, { _, _, _ in }, nil, &q) == 0 else { return false }
        queue = q?.takeRetainedValue()
        return CMIODeviceStartStream(device, stream) == 0
    }
    func stop() { CMIODeviceStopStream(device, stream); queue = nil }
    func send(_ img: CIImage, _ ctx: CIContext) {
        guard let queue, let pool, CMSimpleQueueGetCount(queue) < CMSimpleQueueGetCapacity(queue) else { return }
        var pb: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb); guard let pb else { return }
        ctx.render(img, to: pb, bounds: full, colorSpace: rgb)
        var fd: CMFormatDescription?; CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &fd)
        var ti = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: fd!, sampleTiming: &ti, sampleBufferOut: &sb)
        if let sb { let p = Unmanaged.passRetained(sb); if CMSimpleQueueEnqueue(queue, element: p.toOpaque()) != 0 { p.release() } }
    }
}

