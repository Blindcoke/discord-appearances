import Foundation

/// Follows Discord's own call log. macOS can't tell us which app is watching the virtual camera, but Discord
/// writes a line whenever a call's camera is switched on or off, separately from its preview windows.
final class DiscordLog {
    enum Event { case callCameraOn, cameraStopped }
    private let url: URL
    private var handle: FileHandle?, inode: UInt64 = 0, offset: UInt64 = 0, partial = Data()

    init(_ url: URL) {
        self.url = url
        open(fromEnd: true)
    }

    static func all() -> [DiscordLog] {
        ["discord", "discordptb", "discordcanary"].map {
            DiscordLog(
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                    "Library/Application Support/\($0)/logs/discord-webrtc_0"))
        }
    }

    private func open(fromEnd: Bool) {
        try? handle?.close()
        handle = nil
        partial = Data()
        offset = 0
        var s = stat()
        guard stat(url.path, &s) == 0, let h = try? FileHandle(forReadingFrom: url) else { return }
        handle = h
        inode = UInt64(s.st_ino)
        if fromEnd { offset = UInt64(s.st_size) }
    }

    /// New events since the last call. Cheap enough to call every frame.
    func poll() -> [Event] {
        var s = stat()
        guard stat(url.path, &s) == 0 else { return [] }
        if handle == nil || UInt64(s.st_ino) != inode || UInt64(s.st_size) < offset { open(fromEnd: false) }  // Discord restarted
        guard let handle, UInt64(s.st_size) > offset, (try? handle.seek(toOffset: offset)) != nil,
            let d = try? handle.read(upToCount: 1 << 20), !d.isEmpty
        else { return [] }
        offset += UInt64(d.count)
        partial.append(d)
        guard let end = partial.lastIndex(of: 10) else { return [] }
        let text = String(decoding: partial[partial.startIndex...end], as: UTF8.self)
        partial = Data(partial[partial.index(after: end)...])
        return text.split(separator: "\n").compactMap(DiscordLog.parse)
    }

    static func parse(_ line: Substring) -> Event? {
        if line.contains("Setting video input device: '") { return line.uppercased().contains(obsUID) ? .callCameraOn : .cameraStopped }
        if line.contains("stopCaptureWithCompletionHandler") { return .cameraStopped }
        return nil
    }
}
