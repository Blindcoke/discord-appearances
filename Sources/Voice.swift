import AVFoundation
import Speech

/// Decides whether a transcript contains "Amaterasu".
enum Spell {
    /// English recognition writes the word many ways ("I'm a terrasu", "Emmaaterasu"), so match its sounds.
    private static let english = try! NSRegularExpression(
        pattern: "(^| )(i|e|a|o|u)+h?m+ ?(a|e|i|o|u)*h? ?t+h? ?(a|e|i)+h? ?r+ ?(a|e|i|o)+h? ?s+h? ?(u|o|oo|ue|ew|uh|you)( |$)")
    static func heard(english s: String) -> Bool {
        let t = String(s.lowercased().compactMap { $0.isLetter || $0 == " " ? $0 : nil })
        return english.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }
    static func heard(japanese s: String) -> Bool {
        let t = s.applyingTransform(.hiraganaToKatakana, reverse: false)!.filter { !$0.isWhitespace && $0 != "ー" && $0 != "・" }
        return ["アマテラス", "アマテラズ", "アマデラス", "アバテラス", "天照", "天テラス"].contains(where: t.contains)
    }
}

/// Listens for the word on this Mac only: Apple's English and Japanese models run side by side, and nothing is recorded.
@available(macOS 26, *)
final class WordSpotter: @unchecked Sendable {  // state is guarded by `lock` or used from one thread
    private let modules: [(DictationTranscriber, (String) -> Bool)]
    private let analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>, feed: AsyncStream<AnalyzerInput>.Continuation
    private var tasks: [Task<Void, Never>] = [], converter: AVAudioConverter?
    let format: AVAudioFormat
    private let lock = NSLock()
    private var usedUpTo = CMTime.zero

    /// Downloads Apple's speech models the first time.
    init?(onWord: @escaping () -> Void, onEnd: @escaping () -> Void = {}) async {
        func make(_ id: String) -> DictationTranscriber {
            DictationTranscriber(
                locale: Locale(identifier: id), contentHints: [.shortForm], transcriptionOptions: [],
                reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        }
        var ready: [(DictationTranscriber, (String) -> Bool)] = []
        for (id, test) in [("en-US", Spell.heard(english:)), ("ja-JP", Spell.heard(japanese:))] {
            let m = make(id)
            do {
                if let r = try await AssetInventory.assetInstallationRequest(supporting: [m]) { try await r.downloadAndInstall() }
                ready.append((m, test))
            } catch { log.error("speech model \(id): \(error)") }
        }
        modules = ready
        guard !ready.isEmpty, let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: ready.map(\.0)) else { return nil }
        format = f
        (input, feed) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(200))
        analyzer = SpeechAnalyzer(modules: ready.map(\.0), options: .init(priority: .userInitiated, modelRetention: .lingering))
        let hints = AnalysisContext()
        hints.contextualStrings[.general] = ["Amaterasu", "アマテラス", "天照"]
        do {
            try await analyzer.setContext(hints)
            try await analyzer.start(inputSequence: input)
        } catch {
            log.error("speech: \(error)")
            return nil
        }
        for (m, test) in modules {
            tasks.append(
                Task { [weak self] in
                    do {
                        for try await r in m.results where test(String(r.text.characters)) {
                            if self?.isNew(r.range) == true { onWord() }
                        }
                    } catch { log.error("speech: \(error)") }
                    if !Task.isCancelled { onEnd() }
                })
        }
    }
    /// The same word is reported again and again while a sentence is refined, and by both languages.
    private func isNew(_ r: CMTimeRange) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard r.start >= usedUpTo else { return false }
        usedUpTo = CMTimeMaximum(r.end, usedUpTo) + CMTime(seconds: 0.3, preferredTimescale: 1000)
        return true
    }

    /// Call from one thread at a time.
    func hear(_ b: AVAudioPCMBuffer) {
        if converter?.inputFormat != b.format {
            converter = AVAudioConverter(from: b.format, to: format)
            converter?.primeMethod = .none
        }
        let room = AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            given = true
            return b
        }
        if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
    }
    /// Waits until everything heard so far has been checked. For tests.
    func finish() async {
        feed.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        for t in tasks { await t.value }
    }
    func stop() {
        tasks.forEach { $0.cancel() }
        feed.finish()
        let a = analyzer
        Task { await a.cancelAndFinishNow() }
    }
}

/// Microphone to `WordSpotter`. The microphone is open only between `start` and `stop`.
@available(macOS 26, *)
final class VoiceListener: @unchecked Sendable {  // state lives on `queue`
    private let queue = DispatchQueue(label: "voice")
    private let onWord: () -> Void
    private var engine: AVAudioEngine?, spotter: WordSpotter?, wanted = false, round = 0, observer: NSObjectProtocol?
    init(onWord: @escaping () -> Void) { self.onWord = onWord }

    func start() {
        queue.async { [self] in
            guard !wanted, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
            wanted = true
            open()
        }
    }
    func stop() {
        queue.async { [self] in
            guard wanted else { return }
            wanted = false
            close()
        }
    }
    private func open() {
        round += 1
        let mine = round
        Task { [weak self] in
            let s = await WordSpotter(onWord: { self?.onWord() }, onEnd: { self?.retry(mine) })
            guard let self else {
                s?.stop()
                return
            }
            queue.async {
                guard self.wanted, self.round == mine, let s else {
                    s?.stop()
                    if s == nil { self.retry(mine) }
                    return
                }
                self.spotter = s
                self.listen(mine)
            }
        }
    }
    private func listen(_ mine: Int) {
        let e = AVAudioEngine()
        let f = e.inputNode.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0, let s = spotter else { return retry(mine) }
        e.inputNode.installTap(onBus: 0, bufferSize: 2048, format: f) { b, _ in s.hear(b) }
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) {
            [weak self] _ in self?.retry(mine, after: 0.5)
        }  // another microphone was chosen
        engine = e
        do {
            try e.start()
            log.notice("listening for Amaterasu")
        } catch {
            log.error("microphone: \(error)")
            retry(mine)
        }
    }
    private func retry(_ mine: Int, after s: Double = 5) {
        queue.asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, wanted, round == mine else { return }
            close()
            open()
        }
    }
    private func close() {
        round += 1
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        spotter?.stop()
        spotter = nil
    }
}
