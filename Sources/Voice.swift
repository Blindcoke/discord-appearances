import AVFoundation
import Speech

/// The words that can be spoken, and how to find them in a transcript.
enum Spell: CaseIterable {
    case amaterasu, tsukuyomi, sharingan, itachi, kaneki, kagune, countdown, nothing, billions, hypergamy
    var power: Effect.Power {
        switch self {
        case .amaterasu: .blackFlames
        case .tsukuyomi: .redMoon
        case .sharingan: .eyes
        case .itachi: .becomeItachi
        case .kaneki: .becomeKaneki
        case .kagune: .kagune
        case .countdown: .kakugan
        case .nothing: .nothing
        case .billions: .billions
        case .hypergamy: .hypergamy
        }
    }
    static let hints = [
        "Amaterasu", "アマテラス", "天照", "Tsukuyomi", "ツクヨミ", "月読", "Sharingan", "シャリンガン", "写輪眼",
        "Itachi", "イタチ", "Итачи",
        "Kaneki", "カネキ", "金木", "Я гуль", "Токийский гуль", "Канеки", "Канеки Кен",
        "Kagune", "カグネ", "赫子", "Кагуне", "Кагунэ", "Ринкаку",
        "Oshiete yo", "教えてよ", "千引く七", "1000 минус 7", "тысяча минус семь", "Ошиете йо",
        "nothing ever happens", "billions must die", "ничего никогда не происходит", "миллиарды должны умереть", "hypergamy", "гипергамия",
    ]

    /// English recognition writes the word many ways ("I'm a terrasu", "Emmaaterasu"), so match its sounds.
    private static let burning = try! NSRegularExpression(
        pattern: "(^| )(i|e|a|o|u)+h?m+ ?(a|e|i|o|u)*h? ?t+h? ?(a|e|i)+h? ?r+ ?(a|e|i|o)+h? ?s+h? ?(u|o|oo|ue|ew|uh|you)( |$)")
    private static let subtractRu = try! NSRegularExpression(pattern: "(1000|тысяч[аиу]?|тыщ[аиу]?) ?(минус|-) ?(7|семь)")
    private static let subtractEn = try! NSRegularExpression(pattern: "(1000|thousand) ?(minus|-) ?(7|seven)")
    static func heard(english s: String) -> [Spell] {
        let cleaned = s.lowercased().replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "−", with: "-")
        let t = String(cleaned.compactMap { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" ? $0 : nil })
        let words = t.replacingOccurrences(of: "-", with: " ")
        var out: [Spell] = []
        if burning.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) != nil { out.append(.amaterasu) }
        if ["tsukuyomi", "tsukiyomi", "sukuyomi", "tsukoyomi"].contains(where: words.contains) { out.append(.tsukuyomi) }
        // not "sharing an" or "sharing again", which people say all the time
        if ["sharingan", "sharinghan", "sharin gan", "shareen gan", "shareen han", "sharingon"].contains(where: words.contains) {
            out.append(.sharingan)
        }
        if ["itachi", "hitachi", "etachi", "itachee"].contains(where: { " \(words) ".contains(" \($0) ") }) {
            out.append(.itachi)
        }
        if ["kaneki", "kanaki", "kaneky", "kaneke", "keneki", "conneki", "koneki", "kaniki", "caneki"].contains(where: words.contains) {
            out.append(.kaneki)
        }
        if ["kagune", "kagunay", "kaguni", "kaguna", "cagune", "cagunay", "kagoonay", "kagoon", "kagu nay", "kagone", "rinkaku"]
            .contains(where: words.contains)
        {
            out.append(.kagune)
        }
        if ["oshiete", "oshiyete", "oshite yo", "oshieteyo", "oshete yo"].contains(where: words.contains)
            || subtractEn.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
        {
            out.append(.countdown)
        }
        if ["nothing ever happens", "nothing ever happen", "nothing never happens"].contains(where: words.contains) {
            out.append(.nothing)
        }
        if ["hypergam", "hyper gam", "hypergami", "hyper gummy"].contains(where: words.contains), !words.contains("hyper gaming"),
            !words.contains("hyper game")
        {
            out.append(.hypergamy)
        }
        if ["billion must die", "billions must die", "billions must dye", "billions most die"].contains(where: words.contains) {
            out.append(.billions)
        }
        return out
    }
    static func heard(japanese s: String) -> [Spell] {
        let t = s.applyingTransform(.hiraganaToKatakana, reverse: false)!.filter { !$0.isWhitespace && $0 != "ー" && $0 != "・" }
            .replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "−", with: "-")
        let spellings: [Spell: [String]] = [
            .amaterasu: ["アマテラス", "アマテラズ", "アマデラス", "アバテラス", "天照", "天テラス"],
            .tsukuyomi: ["ツクヨミ", "ツキヨミ", "ツクユミ", "月読", "月詠"],
            // this model also writes "sharing again" as "Sharingan" or シャリンガン, so only the real spelling counts
            .sharingan: ["写輪眼"],
            .itachi: ["イタチ", "鼬"],
            .kaneki: ["カネキ", "金木", "東京喰種", "東京グル"],
            .kagune: ["カグネ", "赫子", "カグネイ", "リンカク"],
            .countdown: ["1000引ク7", "千引ク七", "1000マイナス7", "千マイナス七", "センヒクナナ", "1000-7", "教エテヨ", "オシエテヨ"],
        ]
        return allCases.filter { spellings[$0]?.contains(where: t.contains) == true }
    }
    static func heard(russian s: String) -> [Spell] {
        let cleaned = s.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "–", with: "-")
        let t = String(cleaned.compactMap { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" ? $0 : nil })
        let words = t.replacingOccurrences(of: "-", with: " ")
        var out: [Spell] = []
        if ["аматерасу", "аматэрасу"].contains(where: words.contains) { out.append(.amaterasu) }
        if ["цукуеми", "цукуйоми", "цукиями", "цукиеми"].contains(where: words.contains) { out.append(.tsukuyomi) }
        if ["шаринган", "сяринган"].contains(where: words.contains) { out.append(.sharingan) }
        if ["итачи", "итати"].contains(where: { " \(words) ".contains(" \($0) ") }) { out.append(.itachi) }
        if ["канеки", "канэки", "конеки", "каники", "токийский гуль", "токийского гуля"].contains(where: words.contains)
            || ["я гуль", "я же гуль", "я настоящий гуль"].contains(where: { " \(words) ".contains(" \($0) ") })
        {
            out.append(.kaneki)
        }
        if ["кагуне", "кагунэ", "кагуни", "кагуна", "кагуны", "ринкаку", "ринкака"].contains(where: words.contains) {
            out.append(.kagune)
        }
        if subtractRu.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
            || ["ошиете", "осиете", "ошиэтэ", "осиэтэ", "ошиета", "ошиетее"].contains(where: words.contains)
        {
            out.append(.countdown)
        }
        if ["ничего никогда не происходит", "никогда ничего не происходит"].contains(where: words.contains) { out.append(.nothing) }
        if ["гипергами", "гипер гами", "хайпергами", "хайпергеми"].contains(where: words.contains) { out.append(.hypergamy) }
        if ["миллиарды должны умереть", "миллиарды должны погибнуть"].contains(where: words.contains) { out.append(.billions) }
        return out
    }
}

/// Listens for the word on this Mac only: Apple's English, Japanese and Russian models run side by side, and nothing is recorded.
@available(macOS 26, *)
final class WordSpotter: @unchecked Sendable {  // state is guarded by `lock` or used from one thread
    private let modules: [(DictationTranscriber, (String) -> [Spell])]
    private let analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>, feed: AsyncStream<AnalyzerInput>.Continuation
    private var tasks: [Task<Void, Never>] = [], converter: AVAudioConverter?
    let format: AVAudioFormat
    private let lock = NSLock()
    private var usedUpTo: [Spell: CMTime] = [:]

    /// Downloads Apple's speech models the first time.
    init?(onWord: @escaping (Spell) -> Void, onEnd: @escaping () -> Void = {}) async {
        func make(_ id: String) -> DictationTranscriber {
            DictationTranscriber(
                locale: Locale(identifier: id), contentHints: [.shortForm], transcriptionOptions: [],
                reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        }
        var ready: [(DictationTranscriber, (String) -> [Spell])] = []
        for (id, test) in [("en-US", Spell.heard(english:)), ("ja-JP", Spell.heard(japanese:)), ("ru-RU", Spell.heard(russian:))] {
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
        hints.contextualStrings[.general] = Spell.hints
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
                        for try await r in m.results {
                            for word in test(String(r.text.characters)) where self?.isNew(word, r.range) == true { onWord(word) }
                        }
                    } catch { log.error("speech: \(error)") }
                    if !Task.isCancelled { onEnd() }
                })
        }
    }
    /// The same word is reported again and again while a sentence is refined, and by both languages.
    private func isNew(_ word: Spell, _ r: CMTimeRange) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let used = usedUpTo[word] ?? .zero
        guard r.start >= used else { return false }
        usedUpTo[word] = CMTimeMaximum(r.end, used) + CMTime(seconds: 0.3, preferredTimescale: 1000)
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
    private let onWord: (Spell) -> Void
    private var engine: AVAudioEngine?, spotter: WordSpotter?, wanted = false, round = 0, observer: NSObjectProtocol?
    init(onWord: @escaping (Spell) -> Void) { self.onWord = onWord }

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
            let s = await WordSpotter(onWord: { self?.onWord($0) }, onEnd: { self?.retry(mine) })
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
            log.notice("listening for spells")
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
