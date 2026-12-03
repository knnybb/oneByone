import Foundation
import AVFoundation
import Speech
import Combine

// MARK: - Colloquial Prosody & Anti-Bookish Rewriter

enum ColloquialProsodyEngine {
    static func isMostlyEnglishOrCode(_ raw: String) -> Bool {
        var asciiLetters = 0
        var cjkChars = 0
        for scalar in raw.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                cjkChars += 1
            } else if (65...90).contains(scalar.value) || (97...122).contains(scalar.value) {
                asciiLetters += 1
            }
        }
        let total = asciiLetters + cjkChars
        guard total > 0 else { return false }
        if raw.contains("`") || raw.contains("();") || raw.contains("=>") {
            return true
        }
        return asciiLetters >= 12 && Double(asciiLetters) / Double(total) > 0.45
    }

    static func rewriteForSpeech(
        _ raw: String,
        isOpeningClause: Bool = true,
        allowMandarinFillers: Bool = true
    ) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return s }

        // 1. Strip bookish brackets & symbols that cause robotic pauses or literal symbol reading
        let replacements: [(String, String)] = [
            ("《", ""), ("》", ""),
            ("「", ""), ("」", ""),
            ("【", ""), ("】", "，"),
            ("1/3/7", "一三七"),
            ("1 / 3 / 7", "一三七"),
            (" -> ", "，接着到"),
            ("->", "，接着到"),
            ("→", "，再到"),
            (" / ", "、还有"),
            (" vs ", "和"),
            ("①", "第一，"), ("②", "第二，"), ("③", "第三，"),
            ("f'(x0)=0", "导数等于零"),
            ("f'(x)=0", "导数等于零"),
            ("x³", " x的三次方 "),
            ("x^3", " x的三次方 ")
        ]
        for (k, v) in replacements {
            s = s.replacingOccurrences(of: k, with: v)
        }
        // Replace slash between CJK characters (e.g. "读/写"), without mangling URLs like "http://"
        if let slashRegex = try? NSRegularExpression(pattern: #"(?<=[\u4e00-\u9fa50-9])/(?=[\u4e00-\u9fa50-9])"#) {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = slashRegex.stringByReplacingMatches(in: s, range: range, withTemplate: "、")
        }

        // 2. Insert natural breath-group breaks only for Mandarin-dominant prose
        if allowMandarinFillers && !isMostlyEnglishOrCode(s) {
            let connectors = ["因为", "所以", "但是", "而是", "其实", "也就是说", "换句话说", "比如"]
            for conn in connectors {
                s = s.replacingOccurrences(of: "，\(conn)", with: "，\(conn)啊，")
            }
        }

        // 3. Inject subtle conversational warmth & Breeze paralinguistic tags only on opening clause
        if isOpeningClause {
            if s.hasPrefix("非常漂亮") || s.hasPrefix("答到点子上") || s.hasPrefix("完全正确") || s.hasPrefix("抓得很准") || s.hasPrefix("太准了") {
                s = "(chuckles) 诶，" + s
            } else if s.hasPrefix("先不急着") || s.hasPrefix("我们来看") || s.hasPrefix("欢迎来到") {
                s = "诶，咱们" + s
            } else if s.hasPrefix("没关系") || s.hasPrefix("接近了") || s.hasPrefix("方向接近") {
                s = "(sighs) 没事儿，" + s
            }
        }

        return s
    }

    static func stripParalinguisticTags(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "(chuckles) ", with: "")
            .replacingOccurrences(of: "(sighs) ", with: "")
            .replacingOccurrences(of: "(chuckles)", with: "")
            .replacingOccurrences(of: "(sighs)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func splitIntoSpeakableSegments(_ raw: String, maxChars: Int = 30) -> [String] {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let effectiveMax = max(16, maxChars)
        if cleaned.count <= effectiveMax + 4 {
            return [cleaned]
        }

        let strongPunct: Set<Character> = ["。", "！", "？", "；", "!", "?", ";", "\n"]
        let softPunct: Set<Character> = ["，", "、", "：", ",", ":"]
        let closingBrackets: Set<Character> = ["”", "」", "』", "）", ")", "\"", "'"]

        func contentCharCount(_ chars: [Character]) -> Int {
            stripParalinguisticTags(String(chars)).count
        }

        let chars = Array(cleaned)
        var segments: [String] = []
        var buf: [Character] = []
        var parenDepth = 0
        var lastStrongCut: Int? = nil
        var lastSoftCut: Int? = nil
        var lastSpaceCut: Int? = nil

        func flush(cutIndex: Int) {
            let head = String(buf[..<cutIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !head.isEmpty {
                segments.append(head)
            }
            buf = Array(buf[cutIndex...])
            while let first = buf.first, first.isWhitespace || first.isNewline {
                buf.removeFirst()
            }
            lastStrongCut = nil
            lastSoftCut = nil
            lastSpaceCut = nil
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            buf.append(ch)
            if ch == "(" || ch == "（" {
                parenDepth += 1
            } else if (ch == ")" || ch == "）") && parenDepth > 0 {
                parenDepth -= 1
            } else if parenDepth == 0 {
                let cCount = contentCharCount(buf)
                if cCount >= 8 {
                    let isDecimalDot = ch == "."
                        && i > 0 && i + 1 < chars.count
                        && chars[i - 1].isNumber && chars[i + 1].isNumber
                    let isSentencePeriod = ch == "." && !isDecimalDot
                        && (i + 1 >= chars.count || chars[i + 1].isWhitespace || chars[i + 1] == "\n")
                    if strongPunct.contains(ch) || isSentencePeriod {
                        while i + 1 < chars.count && closingBrackets.contains(chars[i + 1]) {
                            i += 1
                            buf.append(chars[i])
                        }
                        lastStrongCut = buf.count
                        // Flush the very first segment as soon as 8+ chars hit strong punctuation
                        if segments.isEmpty || cCount >= 12 {
                            flush(cutIndex: buf.count)
                        }
                    } else if softPunct.contains(ch) {
                        while i + 1 < chars.count && closingBrackets.contains(chars[i + 1]) {
                            i += 1
                            buf.append(chars[i])
                        }
                        lastSoftCut = buf.count
                        // Micro-first-segment: flush segment 0 at the first comma once >= 8 chars so TTS starts in ~230ms
                        if segments.isEmpty && cCount >= 8 {
                            flush(cutIndex: buf.count)
                        }
                    } else if ch.isWhitespace && ch != "\n" {
                        lastSpaceCut = buf.count
                    }
                }
            }

            let cCount = contentCharCount(buf)
            let targetMax = segments.isEmpty ? min(effectiveMax, 18) : effectiveMax
            if cCount >= targetMax {
                if let strong = lastStrongCut {
                    flush(cutIndex: strong)
                } else if let soft = lastSoftCut {
                    flush(cutIndex: soft)
                } else if cCount >= effectiveMax + 14 {
                    if let space = lastSpaceCut {
                        flush(cutIndex: space)
                    } else {
                        flush(cutIndex: buf.count)
                    }
                }
            }
            i += 1
        }

        let tail = String(buf).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            segments.append(tail)
        }

        var merged: [String] = []
        for seg in segments {
            let trimmed = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cleanCount = stripParalinguisticTags(trimmed).count
            if cleanCount < 7, let last = merged.popLast() {
                merged.append(last + trimmed)
            } else {
                merged.append(trimmed)
            }
        }
        return merged.isEmpty ? [cleaned] : merged
    }

    static func estimateSpeechDuration(_ raw: String) -> Double {
        let cleaned = stripParalinguisticTags(raw)
        var cjkCount = 0
        var asciiWords = 0
        var inWord = false
        for scalar in cleaned.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                cjkCount += 1
                inWord = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inWord {
                    asciiWords += 1
                    inWord = true
                }
            } else {
                inWord = false
            }
        }
        let est = Double(cjkCount) / 4.4 + Double(asciiWords) * 0.36
        return max(1.2, est)
    }
}

private final class BreezeStreamSessionDelegate: NSObject, URLSessionDataDelegate {
    weak var owner: BreezeVoice?

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        owner?.handleStreamResponse(task: dataTask, response: response)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        owner?.handleStreamData(task: dataTask, chunk: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        owner?.handleStreamComplete(task: task, error: error)
    }
}

final class BreezeVoice: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    @Published var isLoading = false
    @Published var lastError = ""
    /// Contract v3 P1-3: whether acoustic echo cancellation is active on the playback engine's
    /// input side. When false the barge-in hot mic stays disabled so the tutor cannot hear itself.
    @Published private(set) var aecAvailable = false

    private static let pcmSampleRate: Double = 24000.0
    private static let bytesPerSecond: Double = 48000.0
    private static let cacheBytesLimit = 64 * 1024 * 1024

    private var activeTask: URLSessionDataTask?
    private var legacyPlayer: AVAudioPlayer?
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var timePitchNode: AVAudioUnitTimePitch?
    private let pcmFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: BreezeVoice.pcmSampleRate,
        channels: 1,
        interleaved: false
    )!

    private lazy var streamDelegate = BreezeStreamSessionDelegate()
    private var _streamSession: URLSession?
    private func obtainStreamSession() -> URLSession {
        if let existing = _streamSession { return existing }
        streamDelegate.owner = self
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        let created = URLSession(configuration: config, delegate: streamDelegate, delegateQueue: .main)
        _streamSession = created
        return created
    }

    private lazy var pcmCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 80
        cache.totalCostLimit = Self.cacheBytesLimit
        return cache
    }()

    private lazy var systemSynthesizer: AVSpeechSynthesizer = {
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        return synth
    }()

    private var completion: (() -> Void)?
    private var generation = 0
    private var playToken = 0
    private var activeSystemGeneration = 0
    private var notifiedFallbackOnce = false
    private var observedRTF: Double = 0.92
    private var activeQueue: SpeakQueueState?
    private var pendingSystemUtterances = 0
    private var isSystemStreamOpen = false
    private var hasEmittedSystemStreamClause = false

    deinit {
        _streamSession?.invalidateAndCancel()
        audioEngine?.stop()
    }

    private final class SegmentPlaybackState {
        let index: Int
        let text: String
        let estimatedDurationSec: Double
        var prebufferThresholdSec: Double
        var nextPlayThresholdSec: Double
        var receivedAudioSec: Double = 0
        var queuedBuffers: [AVAudioPCMBuffer] = []
        var scheduledInFlight: Int = 0
        var playbackStarted: Bool = false
        var httpCompleted: Bool = false

        init(index: Int, text: String, effectiveRTF: Double) {
            self.index = index
            self.text = text
            let est = ColloquialProsodyEngine.estimateSpeechDuration(text)
            self.estimatedDurationSec = est
            if index == 0 {
                // Ultra-low-latency first syllable: start playing as soon as ~0.14s of PCM arrives
                self.prebufferThresholdSec = 0.14
            } else if effectiveRTF <= 1.12 {
                self.prebufferThresholdSec = 0.20
            } else {
                let target = est * (1.0 - 1.0 / effectiveRTF)
                self.prebufferThresholdSec = min(1.1, max(0.24, target))
            }
            self.nextPlayThresholdSec = self.prebufferThresholdSec
        }
    }

    private final class ActiveRequestContext {
        let generation: Int
        let segmentIndex: Int
        let cacheKey: String
        let useVoiceID: Bool
        let busyRetryCount: Int
        let startedAt: CFAbsoluteTime
        weak var task: URLSessionDataTask?
        var statusCode: Int = 0
        var errorBody = Data()
        var pendingHeaderProbe = Data()
        var headerResolved = false
        var pendingOddByte: UInt8?
        var accumulatedPCM = Data()

        init(
            generation: Int,
            segmentIndex: Int,
            cacheKey: String,
            useVoiceID: Bool,
            busyRetryCount: Int,
            task: URLSessionDataTask
        ) {
            self.generation = generation
            self.segmentIndex = segmentIndex
            self.cacheKey = cacheKey
            self.useVoiceID = useVoiceID
            self.busyRetryCount = busyRetryCount
            self.startedAt = CFAbsoluteTimeGetCurrent()
            self.task = task
        }
    }

    private final class SpeakQueueState {
        let generation: Int
        let settings: VoiceSettings
        let rawBase: String
        let endpoint: URL
        let acousticDirection: String
        let dynamicTemp: String
        let cfgScale: String
        let topP: String
        let effectiveRTF: Double
        var segments: [String]
        var playbackStates: [SegmentPlaybackState]
        var activeSegmentCount: Int
        var isUpstreamComplete: Bool
        var pendingFallbackTail: String?
        var nextFetchIndex: Int = 0
        var playingIndex: Int = 0
        var disableVoiceID: Bool = false
        var hasStartedAnyPlayback: Bool = false
        var activeRequest: ActiveRequestContext?

        init(
            generation: Int,
            settings: VoiceSettings,
            rawBase: String,
            endpoint: URL,
            acousticDirection: String,
            dynamicTemp: String,
            cfgScale: String,
            topP: String,
            segments: [String],
            effectiveRTF: Double,
            isUpstreamComplete: Bool = true
        ) {
            self.generation = generation
            self.settings = settings
            self.rawBase = rawBase
            self.endpoint = endpoint
            self.acousticDirection = acousticDirection
            self.dynamicTemp = dynamicTemp
            self.cfgScale = cfgScale
            self.topP = topP
            self.effectiveRTF = effectiveRTF
            self.segments = segments
            self.activeSegmentCount = segments.count
            self.isUpstreamComplete = isUpstreamComplete
            self.playbackStates = segments.enumerated().map { idx, seg in
                SegmentPlaybackState(index: idx, text: seg, effectiveRTF: effectiveRTF)
            }
        }

        func appendSegments(_ newSegments: [String]) {
            for seg in newSegments {
                let trimmed = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let idx = segments.count
                segments.append(trimmed)
                playbackStates.append(SegmentPlaybackState(index: idx, text: trimmed, effectiveRTF: effectiveRTF))
            }
            activeSegmentCount = segments.count
        }
    }

    /// Starts an open-ended streaming TTS session that synthesizes and plays clauses as they arrive from the LLM stream.
    func beginStreamingSpeech(settings: VoiceSettings, completion: @escaping () -> Void) {
        cancel()
        generation += 1
        let currentGeneration = generation
        self.completion = completion
        isLoading = true
        lastError = ""

        if settings.providerTrack == "system_instant" {
            activeSystemGeneration = currentGeneration
            pendingSystemUtterances = 0
            isSystemStreamOpen = true
            hasEmittedSystemStreamClause = false
            isLoading = false
            return
        }

        let rawBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: rawBase),
              let scheme = base.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              base.host != nil else {
            activeSystemGeneration = currentGeneration
            pendingSystemUtterances = 0
            isSystemStreamOpen = true
            hasEmittedSystemStreamClause = false
            isLoading = false
            return
        }

        let endpoint = base.appendingPathComponent("v1/audio/speech")
        let acousticDirection = Self.buildAcousticDirection(from: settings)
        let dynamicTemp = String(format: "%.2f", max(0.50, min(1.15, settings.intonation)))
        let cfgScale = settings.cfgScale.isEmpty ? "1.0" : settings.cfgScale
        let topP = settings.topP.isEmpty ? "0.92" : settings.topP

        let session = SpeakQueueState(
            generation: currentGeneration,
            settings: settings,
            rawBase: rawBase,
            endpoint: endpoint,
            acousticDirection: acousticDirection,
            dynamicTemp: dynamicTemp,
            cfgScale: cfgScale,
            topP: topP,
            segments: [],
            effectiveRTF: effectiveRTFEstimate(forCfgScale: cfgScale),
            isUpstreamComplete: false
        )
        activeQueue = session
    }

    /// Appends a newly streamed clause from the LLM directly into the live TTS queue.
    func appendStreamingClause(_ rawClause: String, settings: VoiceSettings) {
        let trimmed = rawClause.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let allowMandarinFillers = settings.style.lowercased().contains("mandarin")
            && !ColloquialProsodyEngine.isMostlyEnglishOrCode(trimmed)

        if isSystemStreamOpen && activeSystemGeneration == generation {
            let isFirst = !hasEmittedSystemStreamClause
            hasEmittedSystemStreamClause = true
            let spoken = settings.colloquialRewrite
                ? ColloquialProsodyEngine.rewriteForSpeech(
                    trimmed,
                    isOpeningClause: isFirst,
                    allowMandarinFillers: allowMandarinFillers
                )
                : trimmed
            enqueueSystemUtterance(spoken, settings: settings, expectedGeneration: generation)
            return
        }

        guard let session = activeQueue, session.generation == generation else { return }
        let isFirstClause = session.segments.isEmpty
        let rewritten = session.settings.colloquialRewrite
            ? ColloquialProsodyEngine.rewriteForSpeech(
                trimmed,
                isOpeningClause: isFirstClause,
                allowMandarinFillers: allowMandarinFillers
            )
            : trimmed
        let pieces = ColloquialProsodyEngine.splitIntoSpeakableSegments(rewritten)
        session.appendSegments(pieces.isEmpty ? [rewritten] : pieces)
        advanceSegmentFetches(in: session)
        pumpPlayback(expectedGeneration: session.generation)
    }

    /// Marks the upstream LLM stream as finished so playback completes once the last buffered clause plays out.
    func finishStreamingSpeech() {
        if isSystemStreamOpen && activeSystemGeneration == generation {
            isSystemStreamOpen = false
            if pendingSystemUtterances <= 0 && !systemSynthesizer.isSpeaking {
                let gen = activeSystemGeneration
                activeSystemGeneration = 0
                finish(expectedGeneration: gen)
            }
            return
        }
        guard let session = activeQueue, session.generation == generation else { return }
        session.isUpstreamComplete = true
        advanceSegmentFetches(in: session)
        pumpPlayback(expectedGeneration: session.generation)
    }

    func speak(text: String, settings: VoiceSettings, completion: @escaping () -> Void) {
        cancel()
        generation += 1
        let currentGeneration = generation
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            DispatchQueue.main.async { completion() }
            return
        }

        self.completion = completion
        isLoading = true
        lastError = ""

        let spokenScript = settings.colloquialRewrite
            ? ColloquialProsodyEngine.rewriteForSpeech(trimmedText)
            : trimmedText

        if settings.providerTrack == "system_instant" {
            speakWithSystemFallback(spokenScript, settings: settings, expectedGeneration: currentGeneration)
            return
        }

        let acousticDirection = Self.buildAcousticDirection(from: settings)

        let rawBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: rawBase),
              let scheme = base.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              base.host != nil else {
            lastError = "Breeze MLX 服务地址无效，已切换系统语音"
            speakWithSystemFallback(spokenScript, settings: settings, expectedGeneration: currentGeneration)
            return
        }

        let endpoint = base.appendingPathComponent("v1/audio/speech")
        let dynamicTemp = String(format: "%.2f", max(0.50, min(1.15, settings.intonation)))
        let cfgScale = settings.cfgScale.isEmpty ? "1.0" : settings.cfgScale
        let topP = settings.topP.isEmpty ? "0.92" : settings.topP

        let startLocalBreeze: () -> Void = { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            let segments = ColloquialProsodyEngine.splitIntoSpeakableSegments(spokenScript)
            let session = SpeakQueueState(
                generation: currentGeneration,
                settings: settings,
                rawBase: rawBase,
                endpoint: endpoint,
                acousticDirection: acousticDirection,
                dynamicTemp: dynamicTemp,
                cfgScale: cfgScale,
                topP: topP,
                segments: segments,
                effectiveRTF: self.effectiveRTFEstimate(forCfgScale: cfgScale)
            )
            self.activeQueue = session
            self.advanceSegmentFetches(in: session)
            self.pumpPlayback(expectedGeneration: currentGeneration)
        }

        let cloudURLStr = settings.cloudTTSEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.providerTrack == "cloud_realtime_pro",
           let cloudURL = URL(string: cloudURLStr),
           let cScheme = cloudURL.scheme?.lowercased(), cScheme == "http" || cScheme == "https" {
            var req = URLRequest(url: cloudURL, timeoutInterval: 10.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let tok = TutorBackendServer.shared.authToken(for: cloudURL, explicitSessionToken: settings.sessionToken)
            if !tok.isEmpty && isSecureOrLoopback(cloudURL) {
                req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            let payload: [String: Any] = [
                "text": spokenScript,
                "voice_id": settings.anchorVoiceID,
                "style": acousticDirection,
                "speech_rate": settings.speechRate,
                "pitch_semitones": settings.pitchSemitones,
                "intonation": settings.intonation,
                "volume": settings.volume,
                "colloquial_rewrite": settings.colloquialRewrite
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
            self.activeTask = URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
                DispatchQueue.main.async {
                    guard let self, self.generation == currentGeneration else { return }
                    if error == nil, (response as? HTTPURLResponse)?.statusCode == 200, let audio = data, !audio.isEmpty {
                        self.isLoading = false
                        self.playLegacyAudioData(audio, settings: settings, spokenFallbackText: spokenScript, expectedGeneration: currentGeneration)
                    } else {
                        startLocalBreeze()
                    }
                }
            }
            self.activeTask?.resume()
            return
        }

        startLocalBreeze()
    }

    private func effectiveRTFEstimate(forCfgScale cfgScale: String) -> Double {
        let parsed = Double(cfgScale) ?? 1.0
        if parsed > 1.05 && observedRTF < 1.95 {
            return max(observedRTF * 1.18, 2.0)
        }
        return observedRTF
    }

    private func cacheKey(for segment: String, session: SpeakQueueState) -> String {
        let voice = session.disableVoiceID ? "" : session.settings.anchorVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            session.rawBase,
            voice,
            session.cfgScale,
            session.dynamicTemp,
            session.topP,
            session.acousticDirection,
            segment
        ].joined(separator: "\u{1E}")
    }

    private func buildLocalBreezeRequest(
        for segmentText: String,
        session: SpeakQueueState,
        useVoiceID: Bool
    ) -> URLRequest {
        var req = URLRequest(url: session.endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        let boundary = "Boundary-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var fields: [(String, String)] = [
            ("text", segmentText),
            ("instruction", session.acousticDirection),
            ("cfg_scale", session.cfgScale),
            ("temperature", session.dynamicTemp),
            ("top_p", session.topP),
            ("seed", "108")
        ]
        let cleanVoice = session.settings.anchorVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        if useVoiceID && !cleanVoice.isEmpty {
            fields.append(("voice_id", cleanVoice))
        }
        var body = Data()
        for (name, value) in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        req.httpBody = body
        return req
    }

    private func advanceSegmentFetches(in session: SpeakQueueState) {
        guard generation == session.generation, activeQueue === session else { return }
        guard session.activeRequest == nil else { return }

        while session.nextFetchIndex < session.activeSegmentCount {
            let idx = session.nextFetchIndex
            let segText = session.segments[idx]
            let key = cacheKey(for: segText, session: session)
            if let cached = pcmCache.object(forKey: key as NSString) {
                let pcmData = cached as Data
                let segState = session.playbackStates[idx]
                segState.queuedBuffers = makeSegmentedPCMBuffers(fromAlignedPCM16: pcmData)
                segState.receivedAudioSec = Double(pcmData.count) / Self.bytesPerSecond
                segState.httpCompleted = true
                session.nextFetchIndex += 1
                continue
            }

            startHTTPFetch(segmentIndex: idx, session: session, useVoiceID: !session.disableVoiceID, busyRetryCount: 0)
            return
        }
    }

    private func startHTTPFetch(
        segmentIndex: Int,
        session: SpeakQueueState,
        useVoiceID: Bool,
        busyRetryCount: Int
    ) {
        guard generation == session.generation, activeQueue === session else { return }
        let expectedGen = session.generation
        BreezeServer.shared.whenReady(baseURL: session.rawBase) { [weak self] serverReady in
            guard let self, self.generation == expectedGen, self.activeQueue === session else { return }
            guard serverReady else {
                if !self.notifiedFallbackOnce {
                    self.notifiedFallbackOnce = true
                    self.lastError = "未检测到 Breeze MLX，已自动使用系统语音代播"
                }
                self.fallbackRemainingSegments(in: session, fromIndex: max(session.playingIndex, segmentIndex))
                return
            }

            let segText = session.segments[segmentIndex]
            let key = self.cacheKey(for: segText, session: session)
            let req = self.buildLocalBreezeRequest(for: segText, session: session, useVoiceID: useVoiceID)
            let dataTask = self.obtainStreamSession().dataTask(with: req)
            let ctx = ActiveRequestContext(
                generation: expectedGen,
                segmentIndex: segmentIndex,
                cacheKey: key,
                useVoiceID: useVoiceID,
                busyRetryCount: busyRetryCount,
                task: dataTask
            )
            session.activeRequest = ctx
            self.activeTask = dataTask
            dataTask.resume()
        }
    }

    fileprivate func handleStreamResponse(task: URLSessionDataTask, response: URLResponse) {
        guard let session = activeQueue,
              let ctx = session.activeRequest,
              ctx.task === task,
              generation == ctx.generation else { return }
        ctx.statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    fileprivate func handleStreamData(task: URLSessionDataTask, chunk: Data) {
        guard let session = activeQueue,
              let ctx = session.activeRequest,
              ctx.task === task,
              generation == ctx.generation,
              !chunk.isEmpty else { return }

        guard ctx.statusCode == 200 else {
            if ctx.errorBody.count < 1024 {
                ctx.errorBody.append(chunk)
            }
            return
        }

        var working = chunk
        if !ctx.headerResolved {
            ctx.pendingHeaderProbe.append(chunk)
            if ctx.pendingHeaderProbe.count >= 4 {
                let magic = String(data: ctx.pendingHeaderProbe.prefix(4), encoding: .ascii)
                if magic == "RIFF" {
                    guard ctx.pendingHeaderProbe.count >= 44 else { return }
                    ctx.headerResolved = true
                    working = ctx.pendingHeaderProbe.dropFirst(44)
                    ctx.pendingHeaderProbe.removeAll(keepingCapacity: false)
                } else {
                    ctx.headerResolved = true
                    working = ctx.pendingHeaderProbe
                    ctx.pendingHeaderProbe.removeAll(keepingCapacity: false)
                }
            } else {
                return
            }
        }

        ingestStreamingPCM(working, context: ctx, session: session)
    }

    fileprivate func handleStreamComplete(task: URLSessionTask, error: Error?) {
        guard let session = activeQueue,
              let ctx = session.activeRequest,
              ctx.task === task,
              generation == ctx.generation else { return }

        if ctx.statusCode == 200 && !ctx.headerResolved && !ctx.pendingHeaderProbe.isEmpty {
            ctx.headerResolved = true
            let probe = ctx.pendingHeaderProbe
            ctx.pendingHeaderProbe.removeAll(keepingCapacity: false)
            ingestStreamingPCM(probe, context: ctx, session: session)
        }

        session.activeRequest = nil
        if activeTask === task {
            activeTask = nil
        }

        if let error {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                return
            }
            BreezeServer.shared.invalidateReadiness()
            lastError = error.localizedDescription
            fallbackAfterStreamFailure(in: session, failedIndex: ctx.segmentIndex)
            return
        }

        if ctx.statusCode == 404 && ctx.useVoiceID {
            session.disableVoiceID = true
            startHTTPFetch(segmentIndex: ctx.segmentIndex, session: session, useVoiceID: false, busyRetryCount: 0)
            return
        }

        if ctx.statusCode == 409 && ctx.busyRetryCount < 3 {
            let expectedGen = session.generation
            let nextRetry = ctx.busyRetryCount + 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.generation == expectedGen, self.activeQueue === session else { return }
                self.startHTTPFetch(
                    segmentIndex: ctx.segmentIndex,
                    session: session,
                    useVoiceID: !session.disableVoiceID,
                    busyRetryCount: nextRetry
                )
            }
            return
        }

        guard ctx.statusCode == 200, !ctx.accumulatedPCM.isEmpty else {
            BreezeServer.shared.invalidateReadiness()
            let detail = String(data: ctx.errorBody, encoding: .utf8) ?? ""
            lastError = "Breeze MLX 返回 \(ctx.statusCode) \(detail.prefix(80))"
            fallbackAfterStreamFailure(in: session, failedIndex: ctx.segmentIndex)
            return
        }

        let audioSec = Double(ctx.accumulatedPCM.count) / Self.bytesPerSecond
        let elapsed = max(0.05, CFAbsoluteTimeGetCurrent() - ctx.startedAt)
        if audioSec >= 1.0 && session.cfgScale == "1.0" {
            let measuredRTF = min(3.5, max(0.5, elapsed / audioSec))
            observedRTF = 0.65 * observedRTF + 0.35 * measuredRTF
        }

        pcmCache.setObject(
            ctx.accumulatedPCM as NSData,
            forKey: ctx.cacheKey as NSString,
            cost: ctx.accumulatedPCM.count
        )

        let segState = session.playbackStates[ctx.segmentIndex]
        segState.httpCompleted = true
        session.nextFetchIndex = max(session.nextFetchIndex, ctx.segmentIndex + 1)

        advanceSegmentFetches(in: session)
        pumpPlayback(expectedGeneration: session.generation)
    }

    private func ingestStreamingPCM(_ rawChunk: Data, context: ActiveRequestContext, session: SpeakQueueState) {
        var bytes = rawChunk
        if let prevOdd = context.pendingOddByte {
            var prefixed = Data([prevOdd])
            prefixed.append(bytes)
            bytes = prefixed
            context.pendingOddByte = nil
        }

        let evenCount = bytes.count & ~1
        if bytes.count > evenCount {
            context.pendingOddByte = bytes.last
        }
        guard evenCount > 0 else { return }

        let aligned = bytes.prefix(evenCount)
        context.accumulatedPCM.append(aligned)

        let segState = session.playbackStates[context.segmentIndex]
        segState.receivedAudioSec += Double(evenCount) / Self.bytesPerSecond
        if let buffer = makePCMBuffer(fromAlignedPCM16: aligned) {
            segState.queuedBuffers.append(buffer)
        }
        if context.segmentIndex == session.playingIndex {
            pumpPlayback(expectedGeneration: session.generation)
        }
    }

    private func fallbackAfterStreamFailure(in session: SpeakQueueState, failedIndex: Int) {
        let segState = session.playbackStates[failedIndex]
        if failedIndex == session.playingIndex,
           (!segState.queuedBuffers.isEmpty || segState.scheduledInFlight > 0) {
            // Let already-received audio of the current segment finish cleanly before system fallback for remaining text
            segState.httpCompleted = true
            session.activeSegmentCount = failedIndex + 1
            session.nextFetchIndex = session.segments.count
            if failedIndex + 1 < session.segments.count {
                session.pendingFallbackTail = session.segments[(failedIndex + 1)...].joined(separator: " ")
            }
            pumpPlayback(expectedGeneration: session.generation)
            return
        }

        if failedIndex > session.playingIndex {
            // Earlier segments are still playing/buffered on Breeze; play them first, then system-speak the remainder
            session.activeSegmentCount = failedIndex
            session.nextFetchIndex = session.segments.count
            session.pendingFallbackTail = session.segments[failedIndex...].joined(separator: " ")
            pumpPlayback(expectedGeneration: session.generation)
            return
        }

        fallbackRemainingSegments(in: session, fromIndex: max(session.playingIndex, failedIndex))
    }

    private func fallbackRemainingSegments(in session: SpeakQueueState, fromIndex: Int) {
        guard generation == session.generation, activeQueue === session else { return }
        let idx = max(0, min(fromIndex, session.segments.count - 1))
        let remaining = session.segments[idx...].joined(separator: " ")
        let settings = session.settings
        let gen = session.generation
        stopStreamingSessionOnly()
        speakWithSystemFallback(remaining, settings: settings, expectedGeneration: gen)
    }

    private func pumpPlayback(expectedGeneration: Int) {
        guard generation == expectedGeneration, let session = activeQueue, session.generation == expectedGeneration else { return }

        while session.playingIndex < session.activeSegmentCount {
            let idx = session.playingIndex
            let segState = session.playbackStates[idx]

            if segState.httpCompleted && segState.queuedBuffers.isEmpty && segState.scheduledInFlight == 0 {
                session.playingIndex += 1
                continue
            }

            if segState.queuedBuffers.isEmpty && segState.scheduledInFlight == 0 && !segState.httpCompleted {
                if segState.playbackStarted {
                    // Brief mid-stream underrun: pause playback until a 0.45s safety cushion accumulates
                    segState.playbackStarted = false
                    segState.nextPlayThresholdSec = segState.receivedAudioSec + 0.45
                    playerNode?.pause()
                }
                return
            }

            let readyToPlay = segState.playbackStarted
                || segState.httpCompleted
                || segState.receivedAudioSec >= segState.nextPlayThresholdSec
            guard readyToPlay, !segState.queuedBuffers.isEmpty else {
                return
            }

            do {
                try ensureAudioEngineReady(settings: session.settings)
            } catch {
                self.lastError = "音频引擎初始化失败：\(error.localizedDescription)"
                fallbackRemainingSegments(in: session, fromIndex: idx)
                return
            }

            guard let playerNode else { return }
            segState.playbackStarted = true
            session.hasStartedAnyPlayback = true
            if isLoading {
                isLoading = false
            }

            let token = playToken
            let buffersToSchedule = segState.queuedBuffers
            segState.queuedBuffers.removeAll(keepingCapacity: false)
            for buffer in buffersToSchedule {
                segState.scheduledInFlight += 1
                playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    DispatchQueue.main.async { [weak self] in
                        guard let self,
                              self.generation == expectedGeneration,
                              self.playToken == token,
                              let currentSession = self.activeQueue,
                              idx < currentSession.playbackStates.count else { return }
                        currentSession.playbackStates[idx].scheduledInFlight = max(
                            0,
                            currentSession.playbackStates[idx].scheduledInFlight - 1
                        )
                        self.pumpPlayback(expectedGeneration: expectedGeneration)
                    }
                }
            }

            if !playerNode.isPlaying {
                playerNode.play()
            }
            return
        }

        // Wait for more clauses if the upstream LLM stream is still open
        guard session.isUpstreamComplete else {
            return
        }

        // All Breeze segments played completely
        let fallbackTail = session.pendingFallbackTail
        let settings = session.settings
        activeQueue = nil
        playerNode?.stop()
        if let fallbackTail, !fallbackTail.isEmpty {
            speakWithSystemFallback(fallbackTail, settings: settings, expectedGeneration: expectedGeneration)
        } else {
            finish(expectedGeneration: expectedGeneration)
        }
    }

    private func ensureAudioEngineReady(settings: VoiceSettings) throws {
        if audioEngine == nil {
            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let pitch = AVAudioUnitTimePitch()
            engine.attach(player)
            engine.attach(pitch)
            engine.connect(player, to: pitch, format: pcmFormat)
            engine.connect(pitch, to: engine.mainMixerNode, format: pcmFormat)
            // Contract v3 P1-3: configure AEC before engine.prepare() on first setup.
            aecAvailable = SpeechInputManager.enableVoiceProcessing(on: engine.inputNode)
            audioEngine = engine
            playerNode = player
            timePitchNode = pitch
        }
        applyEngineParameters(settings: settings)
        if let engine = audioEngine, !engine.isRunning {
            if !engine.inputNode.isVoiceProcessingEnabled {
                aecAvailable = SpeechInputManager.enableVoiceProcessing(on: engine.inputNode)
            } else {
                aecAvailable = true
            }
            engine.prepare()
            try engine.start()
        }
    }

    private func applyEngineParameters(settings: VoiceSettings) {
        timePitchNode?.rate = Float(max(0.50, min(2.00, settings.speechRate)))
        let clampedCents = max(-500.0, min(500.0, settings.pitchSemitones * 100.0))
        timePitchNode?.pitch = Float(clampedCents)
        playerNode?.volume = Float(max(0.15, min(1.0, settings.volume)))
    }

    private func makeSegmentedPCMBuffers(fromAlignedPCM16 data: Data) -> [AVAudioPCMBuffer] {
        let evenTotal = data.count & ~1
        guard evenTotal > 0 else { return [] }
        let chunkSize = 24000 // ~0.5s per scheduled buffer
        var result: [AVAudioPCMBuffer] = []
        var offset = 0
        while offset < evenTotal {
            let end = min(evenTotal, offset + chunkSize)
            if let buf = makePCMBuffer(fromAlignedPCM16: data.subdata(in: offset..<end)) {
                result.append(buf)
            }
            offset = end
        }
        return result
    }

    private func makePCMBuffer(fromAlignedPCM16 data: Data) -> AVAudioPCMBuffer? {
        let frameCount = data.count / 2
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(frameCount)),
              let channelData = buffer.floatChannelData else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        let dst = channelData[0]
        data.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let scale: Float = 1.0 / 32768.0
            for i in 0..<frameCount {
                let lo = UInt16(ptr[i * 2])
                let hi = UInt16(ptr[i * 2 + 1]) << 8
                let sample = Int16(bitPattern: lo | hi)
                dst[i] = Float(sample) * scale
            }
        }
        return buffer
    }

    private static func buildAcousticDirection(from settings: VoiceSettings) -> String {
        var baseDirection = settings.style.contains("A warm")
            ? settings.style
            : "A warm, natural, conversational young tutor speaking casually up close in Mandarin, relaxed pacing, gentle breath pauses, friendly and encouraging, never like a news announcer."
        if settings.pitchSemitones >= 1.0 {
            baseDirection += " Bright, lively, slightly higher-pitched voice."
        } else if settings.pitchSemitones <= -1.0 {
            baseDirection += " Deep, mellow, calm lower-pitched voice."
        }
        if settings.intonation >= 0.95 {
            baseDirection += " Expressive intonation with vivid pitch variation and warm emphasis."
        } else if settings.intonation <= 0.65 {
            baseDirection += " Calm, steady, gentle and even-toned delivery."
        }
        return baseDirection
    }

    private func playLegacyAudioData(_ pcm: Data, settings: VoiceSettings, spokenFallbackText: String, expectedGeneration: Int) {
        guard generation == expectedGeneration else { return }
        do {
            let clampedPitch = max(-5.0, min(5.0, settings.pitchSemitones))
            let pitchFactor = pow(2.0, clampedPitch / 12.0)
            let shiftedSampleRate = max(12000, min(48000, Int((24000.0 * pitchFactor).rounded())))
            let isContainer = pcm.count > 12 && (
                String(data: pcm.prefix(4), encoding: .ascii) == "RIFF" ||
                String(data: pcm.prefix(3), encoding: .ascii) == "ID3" ||
                String(data: pcm.prefix(4), encoding: .ascii) == "fLaC" ||
                String(data: pcm.prefix(4), encoding: .ascii) == "OggS"
            )
            let playableData = isContainer ? pcm : try Self.wavData(fromPCM16: pcm, sampleRate: shiftedSampleRate)
            let audioPlayer = try AVAudioPlayer(data: playableData)
            audioPlayer.delegate = self
            audioPlayer.enableRate = true
            let compensatedRate = settings.speechRate / pitchFactor
            audioPlayer.rate = Float(max(0.50, min(2.00, compensatedRate)))
            audioPlayer.volume = Float(max(0.15, min(1.0, settings.volume)))
            self.legacyPlayer = audioPlayer
            if !audioPlayer.play() {
                self.legacyPlayer = nil
                self.lastError = "音频播放器未能启动，已切换系统语音"
                speakWithSystemFallback(spokenFallbackText, settings: settings, expectedGeneration: expectedGeneration)
            }
        } catch {
            self.legacyPlayer = nil
            self.lastError = "Breeze MLX 音频播放失败：\(error.localizedDescription)"
            speakWithSystemFallback(spokenFallbackText, settings: settings, expectedGeneration: expectedGeneration)
        }
    }

    private static func preferredSystemVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language.prefix(2)) }
        if let premium = voices.first(where: { $0.language == language && $0.quality == .premium }) {
            return premium
        }
        if let enhanced = voices.first(where: { $0.language == language && $0.quality == .enhanced }) {
            return enhanced
        }
        return AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    private func enqueueSystemUtterance(_ rawText: String, settings: VoiceSettings, expectedGeneration: Int) {
        guard generation == expectedGeneration else { return }
        isLoading = false
        let cleanText = ColloquialProsodyEngine.stripParalinguisticTags(rawText)
        guard !cleanText.isEmpty else { return }
        activeSystemGeneration = expectedGeneration
        pendingSystemUtterances += 1

        let utterance = AVSpeechUtterance(string: cleanText)
        let preferredLang = Self.containsChineseCharacters(cleanText) ? "zh-CN" : "en-US"
        utterance.voice = Self.preferredSystemVoice(for: preferredLang)
        let rateScale = Float(max(0.60, min(1.60, settings.speechRate)))
        let rawRate = AVSpeechUtteranceDefaultSpeechRate * rateScale
        utterance.rate = max(AVSpeechUtteranceMinimumSpeechRate, min(AVSpeechUtteranceMaximumSpeechRate, rawRate))
        let pitch = Float(pow(2.0, max(-5.0, min(5.0, settings.pitchSemitones)) / 12.0))
        utterance.pitchMultiplier = max(0.5, min(2.0, pitch))
        utterance.volume = Float(max(0.15, min(1.0, settings.volume)))
        systemSynthesizer.speak(utterance)
    }

    private func speakWithSystemFallback(_ spokenText: String, settings: VoiceSettings, expectedGeneration: Int) {
        guard generation == expectedGeneration else { return }
        isLoading = false
        let cleanText = ColloquialProsodyEngine.stripParalinguisticTags(spokenText)
        guard !cleanText.isEmpty else {
            finish(expectedGeneration: expectedGeneration)
            return
        }

        if systemSynthesizer.isSpeaking {
            systemSynthesizer.stopSpeaking(at: .immediate)
        }
        pendingSystemUtterances = 0
        isSystemStreamOpen = false
        enqueueSystemUtterance(cleanText, settings: settings, expectedGeneration: expectedGeneration)
    }

    private static func containsChineseCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }

    func updateLivePlayback(settings: VoiceSettings) {
        applyEngineParameters(settings: settings)
        guard let legacyPlayer else { return }
        let clampedPitch = max(-5.0, min(5.0, settings.pitchSemitones))
        let pitchFactor = pow(2.0, clampedPitch / 12.0)
        let compensatedRate = settings.speechRate / pitchFactor
        legacyPlayer.enableRate = true
        legacyPlayer.rate = Float(max(0.50, min(2.00, compensatedRate)))
        legacyPlayer.volume = Float(max(0.15, min(1.0, settings.volume)))
    }

    private func stopStreamingSessionOnly() {
        playToken += 1
        activeQueue = nil
        activeTask?.cancel()
        activeTask = nil
        playerNode?.stop()
        playerNode?.reset()
    }

    func cancel() {
        generation += 1
        activeSystemGeneration = 0
        pendingSystemUtterances = 0
        isSystemStreamOpen = false
        hasEmittedSystemStreamClause = false
        stopStreamingSessionOnly()
        legacyPlayer?.delegate = nil
        legacyPlayer?.stop()
        legacyPlayer = nil
        if systemSynthesizer.isSpeaking {
            systemSynthesizer.stopSpeaking(at: .immediate)
        }
        isLoading = false
        self.completion = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.legacyPlayer === player else { return }
            let gen = self.generation
            self.legacyPlayer = nil
            self.finish(expectedGeneration: gen)
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.legacyPlayer === player else { return }
            let gen = self.generation
            self.legacyPlayer = nil
            if let error {
                self.lastError = "音频解码失败：\(error.localizedDescription)"
            }
            self.finish(expectedGeneration: gen)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let gen = self.activeSystemGeneration
            guard gen != 0, gen == self.generation else { return }
            self.pendingSystemUtterances = max(0, self.pendingSystemUtterances - 1)
            if self.pendingSystemUtterances == 0 && !self.isSystemStreamOpen {
                self.activeSystemGeneration = 0
                self.finish(expectedGeneration: gen)
            }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let gen = self.activeSystemGeneration
            guard gen != 0, gen == self.generation else { return }
            self.pendingSystemUtterances = 0
            self.isSystemStreamOpen = false
            self.activeSystemGeneration = 0
            self.finish(expectedGeneration: gen)
        }
    }

    private func finish(expectedGeneration: Int) {
        guard generation == expectedGeneration else { return }
        let completion = self.completion
        self.completion = nil
        completion?()
    }

    static func wavData(fromPCM16 pcm: Data, sampleRate: Int) throws -> Data {
        var output = Data()
        let dataSize = UInt32(pcm.count)
        let byteRate = UInt32(sampleRate * 1 * 16 / 8)
        let blockAlign = UInt16(1 * 16 / 8)
        func append(_ text: String) { output.append(Data(text.utf8)) }
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            output.append(Data(bytes: &little, count: 4))
        }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            output.append(Data(bytes: &little, count: 2))
        }
        append("RIFF"); append32(36 + dataSize); append("WAVE")
        append("fmt "); append32(16); append16(1); append16(1)
        append32(UInt32(sampleRate)); append32(byteRate)
        append16(blockAlign); append16(16)
        append("data"); append32(dataSize)
        output.append(pcm)
        return output
    }
}

// MARK: - Native Harmonic Music & Metronome Synthesizer

public final class MusicSynthPlayer: ObservableObject {
    public static let shared = MusicSynthPlayer()
    @Published var isMetronomeRunning = false
    @Published var bpm: Double = 88
    @Published var currentBeat: Int = 0

    private var audioPlayer: AVAudioPlayer?
    private var metronomeTimer: Timer?
    private var melodyWorkItems: [DispatchWorkItem] = []

    func playChord(frequencies: [Double], duration: Double = 1.1) {
        let validFrequencies = frequencies.filter { $0 > 0 }
        guard !validFrequencies.isEmpty, duration > 0 else { return }
        let sampleRate = 24000
        let totalSamples = max(1, Int(Double(sampleRate) * duration))
        var pcm = Data(capacity: totalSamples * 2)

        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            let attack = min(1.0, t / 0.015)
            let decay = exp(-2.6 * t / duration)
            let env = attack * decay

            var sampleSum = 0.0
            for freq in validFrequencies {
                let fundamental = sin(2.0 * .pi * freq * t)
                let overtone2 = 0.35 * sin(2.0 * .pi * (freq * 2.0) * t)
                let overtone3 = 0.12 * sin(2.0 * .pi * (freq * 3.0) * t)
                sampleSum += (fundamental + overtone2 + overtone3)
            }
            let normalized = (sampleSum / Double(validFrequencies.count)) * env * 0.45
            let clamped = max(-1.0, min(1.0, normalized))
            var intSample = Int16(clamped * Double(Int16.max)).littleEndian
            pcm.append(Data(bytes: &intSample, count: 2))
        }

        if let wav = try? BreezeVoice.wavData(fromPCM16: pcm, sampleRate: sampleRate),
           let player = try? AVAudioPlayer(data: wav) {
            self.audioPlayer = player
            player.play()
        }
    }

    func playMelody(notes: [(freq: Double, duration: Double)]) {
        stopMelody()
        var delay = 0.0
        for item in notes {
            let work = DispatchWorkItem { [weak self] in
                if item.freq > 0 {
                    self?.playChord(frequencies: [item.freq], duration: item.duration * 0.92)
                }
            }
            melodyWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            delay += item.duration
        }
    }

    func stopMelody() {
        melodyWorkItems.forEach { $0.cancel() }
        melodyWorkItems.removeAll()
    }

    func toggleMetronome() {
        if isMetronomeRunning {
            stopMetronome()
        } else {
            startMetronome()
        }
    }

    func startMetronome() {
        stopMetronome()
        isMetronomeRunning = true
        currentBeat = 0
        scheduleMetronomeTimer()
    }

    func updateBPM(_ newBPM: Double) {
        bpm = max(40.0, min(200.0, newBPM))
        if isMetronomeRunning {
            scheduleMetronomeTimer()
        }
    }

    private func scheduleMetronomeTimer() {
        metronomeTimer?.invalidate()
        let interval = 60.0 / max(40.0, min(200.0, bpm))
        tickBeat()
        metronomeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.tickBeat()
        }
    }

    private func tickBeat() {
        guard isMetronomeRunning else { return }
        currentBeat = (currentBeat % 4) + 1
        let freq = (currentBeat == 1) ? 1080.0 : 760.0
        playChord(frequencies: [freq], duration: 0.06)
    }

    public func stopMetronome() {
        metronomeTimer?.invalidate()
        metronomeTimer = nil
        isMetronomeRunning = false
        currentBeat = 0
    }
}

// MARK: - Dual-Mode Speech Recognition Manager

enum EchoIsolationStatus: String, Equatable {
    case voiceProcessingSharedEngine = "已启用 VoiceProcessingIO 回声消除（同引擎安全）"
    case hardwareAECWithExternalPlayback = "已启用输入端 AEC（当前音源不在同引擎参考环，已提高打断门槛）"
    case unavailable = "未检测到回声消除（已自动关闭免自听热麦）"
    case unprobed = "尚未探测回声消除"

    var allowsSafeBargeIn: Bool {
        switch self {
        case .voiceProcessingSharedEngine, .hardwareAECWithExternalPlayback:
            return true
        case .unavailable, .unprobed:
            return false
        }
    }

    /// Short, student-facing label free of audio engineering jargon (`VoiceProcessingIO`, `AEC`, `RMS`).
    var studentFriendlyLabel: String {
        switch self {
        case .voiceProcessingSharedEngine:
            return "支持随时插话 · 免自听保护中"
        case .hardwareAECWithExternalPlayback:
            return "支持随时插话 · 防外放误触"
        case .unavailable:
            return "外放防回声 · 点麦克风或空格插话"
        case .unprobed:
            return "随时可按空格打断"
        }
    }
}

struct BargeInMonitorConfig: Equatable {
    var keywords: [String]
    var rmsThreshold: Float
    var aecAvailable: Bool
    var playbackUsesExternalAudioSource: Bool
    var isolationStatus: EchoIsolationStatus

    var note: String {
        switch isolationStatus {
        case .voiceProcessingSharedEngine:
            return "热麦语音打断已就绪（Breeze 与麦克风均在 VoiceProcessingIO 回声参考环内）"
        case .hardwareAECWithExternalPlayback:
            return "输入端已启用 AEC（AVSpeechSynthesizer / 云端音频独立播放，已抬高 RMS 阈值防回声误触）"
        case .unavailable:
            return "当前外放环境无回声消除，已关闭热麦避免老师自听"
        case .unprobed:
            return "等待音频引擎就绪探测回声隔离状态"
        }
    }
}

final class SpeechInputManager: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var liveTranscript = ""
    @Published var audioLevel: CGFloat = 0
    @Published var permissionNote = "默认开启全语音沉浸问答"
    @Published var silenceProgress: Double = 0
    @Published var isHoldingThought = false
    @Published private(set) var activeSilenceWindowSeconds: TimeInterval = 2.2
    /// Whether acoustic echo cancellation (voice processing) is actually active on the input.
    /// Barge-in monitoring is only allowed when this is true, so the tutor never hears its own TTS.
    @Published private(set) var aecAvailable = false
    /// Hot-mic barge-in state (only true while a monitor session is running).
    @Published private(set) var isBargeInMonitoring = false
    /// Echo isolation state relative to current TTS source (`AVSpeechSynthesizer` / non-VPIO vs Breeze VPIO).
    @Published private(set) var echoIsolationStatus: EchoIsolationStatus = .unprobed
    /// Last utterance captured by the barge-in monitor so UI or next listening session can carry it forward.
    @Published private(set) var lastBargeInUtterance = ""
    /// Whether the active TTS engine is NOT sharing the VoiceProcessingIO engine (e.g. `AVSpeechSynthesizer` or cloud URL playback).
    private(set) var isExternalPlaybackSource = false

    private var audioEngine: AVAudioEngine?
    private var hasInstalledTap = false
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var silenceCountdownTimer: Timer?
    private var silenceStartedAt: Date?
    private var silenceDuration: TimeInterval = 2.2
    private var lastSpeechActivityAt: Date = .distantPast
    private var lastAutoSubmitOnSilence = true
    private var contextualStrings: [String] = []
    private var sessionGeneration = 0
    var onAutoSubmit: ((String) -> Void)?
    /// Called on the main queue when the student interrupts the tutor by voice.
    /// The payload is the recognised utterance (e.g. "等等，这里没听懂").
    var onBargeIn: ((String) -> Void)?

    // Barge-in monitor state (low-power hot mic while the tutor is speaking).
    private var bargeInEngine: AVAudioEngine?
    private var hasBargeInTap = false
    private var bargeInRequest: SFSpeechAudioBufferRecognitionRequest?
    private var bargeInTask: SFSpeechRecognitionTask?
    private var bargeInKeywords: [String] = []
    private var bargeInFireAt: Date = .distantPast
    private let bargeInLock = NSLock()
    private var bargeInLastVoiceAt: Date = .distantPast
    private var bargeInRecentPeakRMS: Float = 0
    /// Carry-over prefix captured during barge-in so restarting `SFSpeechRecognizer` after 0.12s never drops the opening words.
    private var pendingBargeInPrefix = ""
    private var pendingBargeInExpiresAt: Date = .distantPast
    private var activeBargeInPrefix = ""
    /// Minimum RMS level required to consider audio genuine nearby human speech (not residual speaker tail).
    static let bargeInRMSThreshold: Float = 0.015
    /// Higher RMS gate when playback comes from `AVSpeechSynthesizer` or other non-VPIO sources.
    static let bargeInExternalPlaybackRMSThreshold: Float = 0.032
    private static let bargeInDefaultKeywords = ["等等", "停一下", "停", "没听懂", "不对", "听不懂", "打住", "暂停", "先别讲", "等一下"]
    private static let bargeInEnglishKeywords = ["wait", "stop", "hold on", "pause", "don't understand", "repeat", "excuse me"]

    var currentBargeInConfig: BargeInMonitorConfig {
        let keywords = bargeInKeywords.isEmpty ? Self.bargeInDefaultKeywords : bargeInKeywords
        let effectiveRMS = isExternalPlaybackSource
            ? max(Self.bargeInRMSThreshold, Self.bargeInExternalPlaybackRMSThreshold)
            : Self.bargeInRMSThreshold
        return BargeInMonitorConfig(
            keywords: keywords,
            rmsThreshold: effectiveRMS,
            aecAvailable: aecAvailable,
            playbackUsesExternalAudioSource: isExternalPlaybackSource,
            isolationStatus: echoIsolationStatus
        )
    }

    func configureBargeIn(usesExternalPlaybackSource: Bool) {
        isExternalPlaybackSource = usesExternalPlaybackSource
        refreshEchoIsolationStatus()
    }

    private func refreshEchoIsolationStatus(hasProbed: Bool = true) {
        if !aecAvailable {
            echoIsolationStatus = hasProbed ? .unavailable : .unprobed
        } else {
            echoIsolationStatus = isExternalPlaybackSource
                ? .hardwareAECWithExternalPlayback
                : .voiceProcessingSharedEngine
        }
    }

    /// Stores a barge-in utterance briefly (3s TTL) so `startListening` preserves it as the leading prefix.
    func armBargeInPrefix(_ utterance: String, validFor seconds: TimeInterval = 3.0) {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingBargeInPrefix = trimmed
        pendingBargeInExpiresAt = Date().addingTimeInterval(max(0.2, seconds))
        lastBargeInUtterance = trimmed
    }

    func clearBargeInPrefix() {
        pendingBargeInPrefix = ""
        pendingBargeInExpiresAt = .distantPast
        activeBargeInPrefix = ""
    }

    @discardableResult
    func consumePendingBargeInPrefix(now: Date = Date()) -> String {
        guard !pendingBargeInPrefix.isEmpty, now <= pendingBargeInExpiresAt else {
            pendingBargeInPrefix = ""
            pendingBargeInExpiresAt = .distantPast
            return ""
        }
        let value = pendingBargeInPrefix
        pendingBargeInPrefix = ""
        pendingBargeInExpiresAt = .distantPast
        return value
    }

    /// Merges the carried-over barge-in prefix with newly recognized ASR text without duplication.
    static func mergeBargeInPrefix(_ prefix: String, recognized: String) -> String {
        let cleanPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRec = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrefix.isEmpty else { return cleanRec }
        guard !cleanRec.isEmpty else { return cleanPrefix }
        if cleanRec.hasPrefix(cleanPrefix) || cleanRec == cleanPrefix {
            return cleanRec
        }
        if cleanPrefix.hasSuffix(cleanRec) {
            return cleanPrefix
        }
        // Check short overlap suffix of prefix against head of recognized text
        let pChars = Array(cleanPrefix)
        let rChars = Array(cleanRec)
        let maxOverlap = min(pChars.count, rChars.count, 8)
        if maxOverlap >= 2 {
            for len in stride(from: maxOverlap, through: 2, by: -1) {
                if Array(pChars.suffix(len)) == Array(rChars.prefix(len)) {
                    return String(pChars) + String(rChars.dropFirst(len))
                }
            }
        }
        return "\(cleanPrefix) \(cleanRec)"
    }

    /// Enables acoustic echo cancellation on an input node. Returns whether AEC is active;
    /// callers must degrade gracefully (and never run barge-in monitoring) when it fails.
    @discardableResult
    static func enableVoiceProcessing(on node: AVAudioInputNode) -> Bool {
        if node.isVoiceProcessingEnabled {
            return true
        }
        do {
            try node.setVoiceProcessingEnabled(true)
            return node.isVoiceProcessingEnabled
        } catch {
            return false
        }
    }

    static func bufferRMS(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        return sqrt(sum / Float(frameLength))
    }

    /// Pure gate used by the barge-in monitor: requires BOTH active AEC (so the tutor cannot
    /// trigger on its own TTS) AND RMS above threshold AND a matching interruption phrase.
    static func evaluateBargeIn(
        transcript: String,
        keywords: [String] = [],
        recentPeakRMS: Float,
        aecAvailable: Bool,
        rmsThreshold: Float = bargeInRMSThreshold
    ) -> String? {
        guard aecAvailable else { return nil }
        guard recentPeakRMS >= rmsThreshold else { return nil }
        let pool = keywords.isEmpty ? bargeInDefaultKeywords : keywords
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        guard pool.contains(where: { lower.contains($0.lowercased()) }) else { return nil }
        return trimmed
    }

    func setThoughtHold(_ holding: Bool) {
        isHoldingThought = holding
        if holding {
            invalidateSilenceTimers()
            permissionNote = "思考缓冲中… 想好了可继续说，或点手动发送"
        } else {
            permissionNote = lastAutoSubmitOnSilence
                ? "正在倾听你说…（支持思考停顿，讲完自动提交）"
                : "正在收音中…（说完再次点击麦克风完成）"
            let trimmed = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            if isRecording && lastAutoSubmitOnSilence && !trimmed.isEmpty {
                resetSilenceTimer(expectedGeneration: sessionGeneration, isFinal: false, text: trimmed)
            }
        }
    }

    func updateContextualStrings(_ strings: [String]) {
        var seen = Set<String>()
        var cleaned: [String] = []
        for raw in strings {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2, trimmed.count <= 40 else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                cleaned.append(trimmed)
                if cleaned.count >= 60 { break }
            }
        }
        contextualStrings = cleaned
        recognitionRequest?.contextualStrings = cleaned
    }

    static func silenceWindow(for text: String, isFinal: Bool = false) -> TimeInterval {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let chineseContinuationEndings = [
            "因为", "所以", "如果", "但是", "不过", "可是", "而且", "并且", "然后",
            "接着", "就是", "觉得", "我认为", "比如", "例如", "或者", "还是",
            "首先", "其次", "的话", "时候", "就是说", "也就是说", "也就是",
            "，", ",", "、", "：", ":"
        ]
        if chineseContinuationEndings.contains(where: { lower.hasSuffix($0) }) {
            return 3.2
        }
        let englishContinuationWords = ["and", "but", "so", "because", "if", "that", "then", "or", "like", "well", "um", "uh"]
        for word in englishContinuationWords {
            if lower == word || lower.hasSuffix(" " + word) {
                return 3.2
            }
        }
        let endsWithPunct = trimmed.last.map { "。？！.?!".contains($0) } ?? false
        if endsWithPunct {
            return isFinal ? 0.85 : 1.4
        }
        return isFinal ? 1.2 : 2.2
    }

    func startListening(
        localeIdentifier: String = "zh-CN",
        autoSubmitOnSilence: Bool,
        initialPrefix: String = ""
    ) {
        stopListening()
        sessionGeneration += 1
        let currentGen = sessionGeneration
        let explicitPrefix = initialPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let carriedPrefix = explicitPrefix.isEmpty ? consumePendingBargeInPrefix() : explicitPrefix
        activeBargeInPrefix = carriedPrefix
        liveTranscript = carriedPrefix
        lastAutoSubmitOnSilence = autoSubmitOnSilence
        isHoldingThought = false
        silenceProgress = 0
        lastSpeechActivityAt = carriedPrefix.isEmpty ? .distantPast : Date()

        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .denied || micStatus == .restricted {
            permissionNote = "麦克风权限未开启，可在系统设置授权或点快捷语音回答"
            return
        }

        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .denied || speechStatus == .restricted {
            permissionNote = "语音识别权限未开启，可点下方模拟语音气泡或切打字回答"
            return
        }

        let proceedWithSpeechPermission: () -> Void = { [weak self] in
            guard let self, self.sessionGeneration == currentGen else { return }
            let latestSpeech = SFSpeechRecognizer.authorizationStatus()
            if latestSpeech == .notDetermined {
                SFSpeechRecognizer.requestAuthorization { [weak self] status in
                    DispatchQueue.main.async {
                        guard let self, self.sessionGeneration == currentGen else { return }
                        if status == .authorized {
                            self.beginAudioSession(
                                localeIdentifier: localeIdentifier,
                                autoSubmitOnSilence: autoSubmitOnSilence,
                                expectedGeneration: currentGen
                            )
                        } else {
                            self.permissionNote = "可点击快捷语音气泡模拟说话，或在系统设置开启语音识别"
                        }
                    }
                }
            } else if latestSpeech == .authorized {
                self.beginAudioSession(
                    localeIdentifier: localeIdentifier,
                    autoSubmitOnSilence: autoSubmitOnSilence,
                    expectedGeneration: currentGen
                )
            } else {
                self.permissionNote = "语音识别权限未开启，可点下方模拟语音气泡或切打字回答"
            }
        }

        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.sessionGeneration == currentGen else { return }
                    if granted {
                        proceedWithSpeechPermission()
                    } else {
                        self.permissionNote = "麦克风权限被拒绝，可点下方快捷语音回答"
                    }
                }
            }
            return
        }

        proceedWithSpeechPermission()
    }

    private func beginAudioSession(localeIdentifier: String, autoSubmitOnSilence: Bool, expectedGeneration: Int) {
        guard sessionGeneration == expectedGeneration else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) ?? SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              recognizer.isAvailable else {
            permissionNote = "本机语音识别器就绪中，可直接点击快捷语音回答"
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if !contextualStrings.isEmpty {
            request.contextualStrings = contextualStrings
        }
        self.recognitionRequest = request

        let engine = audioEngine ?? {
            let e = AVAudioEngine()
            audioEngine = e
            return e
        }()
        let inputNode = engine.inputNode
        // Contract v3 P1-3: acoustic echo cancellation. Without it the tutor's own TTS
        // leaks into the mic and both ASR and barge-in monitoring mis-fire.
        aecAvailable = Self.enableVoiceProcessing(on: inputNode)
        refreshEchoIsolationStatus()
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
            self.recognitionRequest = nil
            permissionNote = "未检测到麦克风输入设备，可使用快捷语音气泡体验"
            return
        }

        if hasInstalledTap {
            inputNode.removeTap(onBus: 0)
            hasInstalledTap = false
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            request.append(buffer)
            let rms = Self.bufferRMS(buffer)
            if buffer.frameLength > 0 {
                let normalized = CGFloat(min(1.0, max(0.05, rms * 14.0)))
                DispatchQueue.main.async {
                    guard let self, self.isRecording, self.sessionGeneration == expectedGeneration else { return }
                    self.audioLevel = normalized
                    if rms > 0.018 {
                        self.lastSpeechActivityAt = Date()
                    }
                }
            }
        }

        hasInstalledTap = true
        do {
            engine.prepare()
            try engine.start()
            isRecording = true
            permissionNote = autoSubmitOnSilence ? "正在倾听你说…（支持思考停顿，讲完自动提交）" : "正在收音中…（说完再次点击麦克风完成）"
        } catch {
            if hasInstalledTap {
                inputNode.removeTap(onBus: 0)
                hasInstalledTap = false
            }
            engine.reset()
            self.recognitionRequest = nil
            permissionNote = "麦克风启动受限，可点击下方模拟语音气泡直接回答"
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let rawText = result.bestTranscription.formattedString
                let isFinal = result.isFinal
                DispatchQueue.main.async {
                    guard self.isRecording, self.sessionGeneration == expectedGeneration else { return }
                    let merged = Self.mergeBargeInPrefix(self.activeBargeInPrefix, recognized: rawText)
                    self.liveTranscript = merged
                    if autoSubmitOnSilence && !merged.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.resetSilenceTimer(expectedGeneration: expectedGeneration, isFinal: isFinal, text: merged)
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async {
                    guard self.isRecording, self.sessionGeneration == expectedGeneration else { return }
                    self.stopListening()
                }
            }
        }
        if autoSubmitOnSilence && !activeBargeInPrefix.isEmpty {
            resetSilenceTimer(expectedGeneration: expectedGeneration, isFinal: false, text: activeBargeInPrefix)
        }
    }

    private func invalidateSilenceTimers() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        silenceCountdownTimer?.invalidate()
        silenceCountdownTimer = nil
        silenceStartedAt = nil
        silenceProgress = 0
    }

    private func resetSilenceTimer(expectedGeneration: Int, isFinal: Bool = false, text: String = "") {
        invalidateSilenceTimers()
        guard !isHoldingThought else { return }

        let waitInterval = Self.silenceWindow(for: text, isFinal: isFinal)
        scheduleSilenceSubmit(expectedGeneration: expectedGeneration, waitInterval: waitInterval)
    }

    private func scheduleSilenceSubmit(expectedGeneration: Int, waitInterval: TimeInterval) {
        silenceStartedAt = Date()
        silenceDuration = max(0.35, waitInterval)
        activeSilenceWindowSeconds = silenceDuration
        silenceProgress = 0

        silenceCountdownTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self,
                  self.isRecording,
                  self.sessionGeneration == expectedGeneration,
                  !self.isHoldingThought,
                  let started = self.silenceStartedAt else {
                return
            }
            let elapsed = Date().timeIntervalSince(started)
            self.silenceProgress = min(1.0, max(0.0, elapsed / self.silenceDuration))
        }

        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceDuration, repeats: false) { [weak self] _ in
            guard let self, self.isRecording, self.sessionGeneration == expectedGeneration else { return }
            if self.isHoldingThought {
                self.invalidateSilenceTimers()
                return
            }
            if Date().timeIntervalSince(self.lastSpeechActivityAt) < 0.7 {
                self.invalidateSilenceTimers()
                self.scheduleSilenceSubmit(expectedGeneration: expectedGeneration, waitInterval: 0.9)
                return
            }
            let finalTranscript = self.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !finalTranscript.isEmpty else {
                self.invalidateSilenceTimers()
                return
            }
            self.stopListening()
            self.onAutoSubmit?(finalTranscript)
        }
    }

    func stopListening() {
        sessionGeneration += 1
        invalidateSilenceTimers()
        isHoldingThought = false
        if let engine = audioEngine, (hasInstalledTap || engine.isRunning) {
            if engine.isRunning {
                engine.stop()
            }
            if hasInstalledTap {
                engine.inputNode.removeTap(onBus: 0)
                hasInstalledTap = false
            }
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        audioLevel = 0
        activeBargeInPrefix = ""
    }

    /// Starts a low-power hot mic while the tutor is speaking. Recognised speech that
    /// contains an interruption keyword AND exceeds the human-voice RMS threshold fires
    /// `onBargeIn` once per utterance and arms the captured text as prefix for the next turn.
    ///
    /// Safety: probes AEC first; refuses to run when acoustic echo cancellation is unavailable,
    /// because the tutor would otherwise hear its own TTS and interrupt itself.
    @discardableResult
    func beginBargeInMonitor(keywords: [String] = [], localeIdentifier: String = "zh-CN") -> Bool {
        guard bargeInTask == nil else { return true }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return false
        }
        let cleanedLocale = localeIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveLocale = cleanedLocale.isEmpty ? "zh-CN" : cleanedLocale
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: effectiveLocale))
            ?? SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
            ?? SFSpeechRecognizer(),
              recognizer.isAvailable else {
            return false
        }

        let cleaned = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleaned.isEmpty {
            bargeInKeywords = cleaned
        } else if effectiveLocale.lowercased().hasPrefix("en") {
            bargeInKeywords = Self.bargeInEnglishKeywords + Self.bargeInDefaultKeywords
        } else {
            bargeInKeywords = Self.bargeInDefaultKeywords
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let aecOK = Self.enableVoiceProcessing(on: inputNode)
        aecAvailable = aecOK
        refreshEchoIsolationStatus()
        guard aecOK else {
            permissionNote = currentBargeInConfig.note
            return false
        }

        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return false
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if !contextualStrings.isEmpty {
            request.contextualStrings = contextualStrings + bargeInKeywords
        } else {
            request.contextualStrings = bargeInKeywords
        }
        bargeInRequest = request

        let rmsGate = currentBargeInConfig.rmsThreshold
        bargeInLock.lock()
        bargeInLastVoiceAt = .distantPast
        bargeInRecentPeakRMS = 0
        bargeInLock.unlock()

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.bargeInRequest?.append(buffer)
            let rms = Self.bufferRMS(buffer)
            let now = Date()
            self.bargeInLock.lock()
            if now.timeIntervalSince(self.bargeInLastVoiceAt) > 1.5 {
                self.bargeInRecentPeakRMS = rms
            } else {
                self.bargeInRecentPeakRMS = max(self.bargeInRecentPeakRMS, rms)
            }
            if rms >= rmsGate {
                self.bargeInLastVoiceAt = now
            }
            self.bargeInLock.unlock()
        }
        hasBargeInTap = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            hasBargeInTap = false
            bargeInRequest = nil
            return false
        }
        bargeInEngine = engine
        isBargeInMonitoring = true
        bargeInFireAt = .distantPast

        bargeInTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                let now = Date()
                self.bargeInLock.lock()
                let isRecentVoice = now.timeIntervalSince(self.bargeInLastVoiceAt) <= 1.5
                let peakRMS = isRecentVoice ? self.bargeInRecentPeakRMS : 0
                self.bargeInLock.unlock()

                let monitorKeywords = self.bargeInKeywords
                DispatchQueue.main.async {
                    guard self.isBargeInMonitoring, self.aecAvailable else { return }
                    guard Date().timeIntervalSince(self.bargeInFireAt) > 1.2 else { return }
                    if let payload = Self.evaluateBargeIn(
                        transcript: text,
                        keywords: monitorKeywords,
                        recentPeakRMS: peakRMS,
                        aecAvailable: self.aecAvailable,
                        rmsThreshold: rmsGate
                    ) {
                        self.bargeInFireAt = Date()
                        self.armBargeInPrefix(payload)
                        self.onBargeIn?(payload)
                        self.endBargeInMonitor()
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async { self.endBargeInMonitor() }
            }
        }
        return true
    }

    /// Tears down the hot mic. Safe to call at any time (including when not monitoring).
    func endBargeInMonitor() {
        isBargeInMonitoring = false
        bargeInRequest?.endAudio()
        bargeInRequest = nil
        bargeInTask?.cancel()
        bargeInTask = nil
        if let engine = bargeInEngine {
            if engine.isRunning { engine.stop() }
            if hasBargeInTap {
                engine.inputNode.removeTap(onBus: 0)
                hasBargeInTap = false
            }
        } else {
            hasBargeInTap = false
        }
        bargeInEngine = nil
        bargeInLock.lock()
        bargeInLastVoiceAt = .distantPast
        bargeInRecentPeakRMS = 0
        bargeInLock.unlock()
    }
}
