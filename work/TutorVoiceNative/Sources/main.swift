import SwiftUI
import AppKit
import AVFoundation
import Speech
import PDFKit
import Combine
import Foundation

// MARK: - Project Root & Local Breeze MLX Server Lifecycle

private let projectRoot: URL = {
    return Bundle.main.bundleURL
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}()

final class BreezeServer {
    static let shared = BreezeServer()
    private var process: Process?
    private var ready = false
    private var logHandle: FileHandle?
    private let lock = NSLock()

    private static let healthURL = URL(string: "http://127.0.0.1:8080/health")!

    func ensureRunning() {
        lock.lock()
        let existingProcess = process
        let isReady = ready
        lock.unlock()
        if isReady { return }
        if existingProcess?.isRunning == true {
            waitUntilReady(attempts: 60)
            return
        }
        var request = URLRequest(url: Self.healthURL)
        request.timeoutInterval = 1
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let healthy = (response as? HTTPURLResponse)?.statusCode == 200
                && (data.flatMap { String(data: $0, encoding: .utf8) })?.contains("\"status\":\"ok\"") == true
            DispatchQueue.main.async {
                if healthy {
                    self.lock.lock()
                    self.ready = true
                    self.lock.unlock()
                } else {
                    self.start()
                }
            }
        }.resume()
    }

    func whenReady(completion: @escaping () -> Void) {
        ensureRunning()
        waitUntilReady(attempts: 60, completion: completion)
    }

    private func start() {
        lock.lock()
        if process?.isRunning == true {
            lock.unlock()
            return
        }
        lock.unlock()
        let script = projectRoot.appendingPathComponent("work/BreezeMLX/start.command").path
        guard FileManager.default.fileExists(atPath: script) else {
            NSLog("Breeze MLX service not found at \(projectRoot.path)")
            return
        }
        let logPath = "/private/tmp/breeze-mlx-server.log"
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: logPath) else {
            NSLog("Breeze MLX service log unavailable")
            return
        }
        handle.seekToEndOfFile()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [script]
        task.currentDirectoryURL = projectRoot
        task.standardOutput = handle
        task.standardError = handle
        do {
            try task.run()
            lock.lock()
            process = task
            logHandle = handle
            lock.unlock()
            NSLog("Breeze MLX service launched: \(task.processIdentifier)")
        } catch {
            try? handle.close()
            NSLog("Breeze MLX service failed: \(error.localizedDescription)")
        }
    }

    private func waitUntilReady(attempts: Int, completion: (() -> Void)? = nil) {
        guard attempts > 0 else {
            NSLog("Breeze MLX service startup timed out")
            completion?()
            return
        }
        var request = URLRequest(url: Self.healthURL)
        request.timeoutInterval = 1
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let healthy = (response as? HTTPURLResponse)?.statusCode == 200
                && (data.flatMap { String(data: $0, encoding: .utf8) })?.contains("\"status\":\"ok\"") == true
            DispatchQueue.main.async {
                guard let self else { return }
                if healthy {
                    self.lock.lock()
                    self.ready = true
                    self.lock.unlock()
                    completion?()
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        self.waitUntilReady(attempts: attempts - 1, completion: completion)
                    }
                }
            }
        }.resume()
    }

    func stop() {
        lock.lock()
        let task = process
        process = nil
        ready = false
        lock.unlock()
        task?.terminate()
        try? logHandle?.close()
    }
}

// MARK: - Voice Settings & Breeze MLX Synthesizer

enum OrbStatus { case idle, speaking, listening }

enum VoiceReplyMode: String, CaseIterable, Codable, Identifiable {
    case autoHandsFree = "自动开麦 · 停顿提交"
    case pushToTalk = "按键说话 · 手动提交"
    var id: String { rawValue }
    var shortName: String {
        switch self {
        case .autoHandsFree: return "自动免提"
        case .pushToTalk: return "按键说话"
        }
    }
}

struct VoiceSettings: Codable {
    var style: String = "像一位有耐心的真人一对一家教，用自然、温和、清楚的普通话。不要像播音员或机器人；句子之间有轻微停顿，讲到关键处放慢一点，提问时语气上扬，不夸张、不表演。"
    var baseURL: String = "http://127.0.0.1:8080"
    var providerTrack: String = "local_breeze_mlx" // local_breeze_mlx or cloud_realtime_pro
    var useDynamicLLM: Bool = false
    var llmEndpoint: String = "http://127.0.0.1:11434/v1/chat/completions"
    var llmModel: String = "qwen2.5:7b"
    var llmAPIKey: String = ""
}

enum VoiceSettingsStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/voice-settings.json")
    }

    static func load() -> VoiceSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(VoiceSettings.self, from: data) else {
            return VoiceSettings()
        }
        return decoded
    }

    static func save(_ settings: VoiceSettings) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

final class BreezeVoice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isLoading = false
    @Published var lastError = ""
    private var task: URLSessionDataTask?
    private var player: AVAudioPlayer?
    private var completion: (() -> Void)?
    private var generation = 0

    func speak(text: String, settings: VoiceSettings, completion: @escaping () -> Void) {
        cancel()
        generation += 1
        let currentGeneration = generation
        self.completion = completion
        isLoading = true
        lastError = ""

        let raw = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: raw), let scheme = base.scheme, scheme == "http" || scheme == "https", base.host != nil else {
            lastError = "Breeze MLX 服务地址不合法"
            isLoading = false
            finish()
            return
        }
        let endpoint = base.appendingPathComponent("/v1/audio/speech")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let fields: [(String, String)] = [
            ("text", text),
            ("instruction", settings.style),
            ("cfg_scale", "4"),
            ("seed", "42")
        ]
        var body = Data()
        for (name, value) in fields {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        BreezeServer.shared.whenReady { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            self.task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
                DispatchQueue.main.async {
                    guard let self, self.generation == currentGeneration else { return }
                    self.isLoading = false
                    if let error {
                        self.lastError = error.localizedDescription
                        self.finish()
                        return
                    }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200, let pcm = data, !pcm.isEmpty else {
                        let detail = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        self.lastError = "Breeze MLX 返回 \(status) \(detail.prefix(120))"
                        self.finish()
                        return
                    }
                    do {
                        let wav = try Self.wavData(fromPCM16: pcm, sampleRate: 24000)
                        let player = try AVAudioPlayer(data: wav)
                        player.delegate = self
                        self.player = player
                        player.play()
                    } catch {
                        self.lastError = "Breeze MLX 音频播放失败：\(error.localizedDescription)"
                        self.finish()
                    }
                }
            }
            self.task?.resume()
        }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        isLoading = false
        let completion = self.completion
        self.completion = nil
        completion?()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.player = nil
            self.finish()
        }
    }

    private func finish() {
        let completion = self.completion
        self.completion = nil
        completion?()
    }

    static func wavData(fromPCM16 pcm: Data, sampleRate: Int) throws -> Data {
        var output = Data()
        let dataSize = UInt32(pcm.count)
        let byteRate = UInt32(sampleRate * 1 * 16 / 8)
        let blockAlign = UInt16(1 * 16 / 8)
        func append(_ text: String) { output.append(text.data(using: .ascii)!) }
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

final class MusicSynthPlayer: ObservableObject {
    static let shared = MusicSynthPlayer()
    @Published var isMetronomeRunning = false
    @Published var bpm: Double = 88
    @Published var currentBeat: Int = 0

    private var audioPlayer: AVAudioPlayer?
    private var metronomeTimer: Timer?
    private var melodyWorkItems: [DispatchWorkItem] = []

    func playChord(frequencies: [Double], duration: Double = 1.1) {
        guard !frequencies.isEmpty else { return }
        let sampleRate = 24000
        let totalSamples = Int(Double(sampleRate) * duration)
        var pcm = Data(capacity: totalSamples * 2)

        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            let attack = min(1.0, t / 0.015)
            let decay = exp(-2.6 * t / duration)
            let env = attack * decay

            var sampleSum = 0.0
            for freq in frequencies {
                let fundamental = sin(2.0 * .pi * freq * t)
                let overtone2 = 0.35 * sin(2.0 * .pi * (freq * 2.0) * t)
                let overtone3 = 0.12 * sin(2.0 * .pi * (freq * 3.0) * t)
                sampleSum += (fundamental + overtone2 + overtone3)
            }
            let normalized = (sampleSum / Double(max(1, frequencies.count))) * env * 0.45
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
        bpm = newBPM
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
        currentBeat = (currentBeat % 4) + 1
        let freq = (currentBeat == 1) ? 1080.0 : 760.0
        playChord(frequencies: [freq], duration: 0.06)
    }

    func stopMetronome() {
        metronomeTimer?.invalidate()
        metronomeTimer = nil
        isMetronomeRunning = false
        currentBeat = 0
    }
}

// MARK: - Dual-Mode Speech Recognition Manager

final class SpeechInputManager: NSObject, ObservableObject {
    @Published var isRecording = false
    @Published var liveTranscript = ""
    @Published var audioLevel: CGFloat = 0
    @Published var permissionNote = "默认开启全语音沉浸问答"

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    var onAutoSubmit: ((String) -> Void)?

    func startListening(localeIdentifier: String = "zh-CN", autoSubmitOnSilence: Bool) {
        stopListening()
        liveTranscript = ""

        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .denied || speechStatus == .restricted {
            permissionNote = "语音识别权限未开启，可点下方模拟语音气泡或切打字回答"
            return
        }

        if speechStatus == .notDetermined {
            SFSpeechRecognizer.requestAuthorization { [weak self] status in
                DispatchQueue.main.async {
                    if status == .authorized {
                        self?.beginAudioSession(localeIdentifier: localeIdentifier, autoSubmitOnSilence: autoSubmitOnSilence)
                    } else {
                        self?.permissionNote = "可点击快捷语音气泡模拟说话，或在系统设置开启语音识别"
                    }
                }
            }
            return
        }

        beginAudioSession(localeIdentifier: localeIdentifier, autoSubmitOnSilence: autoSubmitOnSilence)
    }

    private func beginAudioSession(localeIdentifier: String, autoSubmitOnSilence: Bool) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) ?? SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              recognizer.isAvailable else {
            permissionNote = "本机语音识别器就绪中，可直接点击快捷语音回答"
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
            permissionNote = "未检测到麦克风输入设备，可使用快捷语音气泡体验"
            return
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            request.append(buffer)
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameLength = Int(buffer.frameLength)
            if frameLength > 0 {
                var sum: Float = 0
                for i in 0..<frameLength {
                    sum += channelData[i] * channelData[i]
                }
                let rms = sqrt(sum / Float(frameLength))
                let normalized = CGFloat(min(1.0, max(0.05, rms * 14.0)))
                DispatchQueue.main.async {
                    self?.audioLevel = normalized
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            permissionNote = autoSubmitOnSilence ? "正在倾听你说…（说完停顿 1.8 秒自动提交）" : "正在收音中…（说完再次点击麦克风完成）"
        } catch {
            permissionNote = "麦克风启动受限，可点击下方模拟语音气泡直接回答"
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                DispatchQueue.main.async {
                    self.liveTranscript = text
                    if autoSubmitOnSilence && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.resetSilenceTimer()
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async {
                    if self.isRecording {
                        self.stopListening()
                    }
                }
            }
        }
    }

    private func resetSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            guard let self else { return }
            let text = self.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            self.stopListening()
            self.onAutoSubmit?(text)
        }
    }

    func stopListening() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        audioLevel = 0
    }
}

// MARK: - Domain Models for Multi-Subject Universal Platform

enum SubjectCategory: String, CaseIterable, Codable, Identifiable {
    case coding = "计算机与编程"
    case english = "英语语言"
    case music = "音乐与乐理"
    case science = "理科 · 数理化生"
    case humanities = "文科 · 政史地法"
    case art = "艺术与美术"
    case custom = "通识与自定义"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .coding: return "terminal.fill"
        case .english: return "character.book.closed.fill"
        case .music: return "music.quarternote.3"
        case .science: return "function"
        case .humanities: return "building.columns.fill"
        case .art: return "paintpalette.fill"
        case .custom: return "sparkles"
        }
    }

    var defaultModules: [LearningModule] {
        switch self {
        case .coding:
            return [.current, .knowledgeMap, .questions, .notes, .article, .files]
        case .english:
            return [.current, .vocabTest, .englishReading, .knowledgeMap, .questions, .files]
        case .music:
            return [.current, .musicTheory, .songPractice, .knowledgeMap, .questions, .files]
        case .science:
            return [.current, .formulaLab, .knowledgeMap, .questions, .article, .files]
        case .humanities:
            return [.current, .lawLab, .geoLab, .knowledgeMap, .questions, .files]
        case .art:
            return [.current, .artLab, .knowledgeMap, .questions, .article, .files]
        case .custom:
            return [.current, .knowledgeMap, .questions, .article, .notes, .files]
        }
    }
}

enum LearningModule: String, CaseIterable, Codable, Identifiable {
    case current = "当前讲解"
    case knowledgeMap = "知识点梳理"
    case questions = "错题队列"
    case vocabTest = "单词检测"
    case englishReading = "英语文章阅读"
    case musicTheory = "乐理学习"
    case songPractice = "歌曲练习"
    case formulaLab = "公式实验台"
    case lawLab = "法条要件推演"
    case artLab = "色彩构图台"
    case geoLab = "时空沙盘"
    case chineseLab = "意象与作文坊"
    case article = "精讲文章"
    case notes = "板书 / 终端"
    case files = "学习资料"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .current: return "waveform"
        case .knowledgeMap: return "point.3.connected.trianglepath.dotted"
        case .questions: return "checklist"
        case .vocabTest: return "textformat.abc"
        case .englishReading: return "doc.richtext"
        case .musicTheory: return "pianokeys"
        case .songPractice: return "metronome"
        case .formulaLab: return "chart.xyaxis.line"
        case .lawLab: return "scalemass.fill"
        case .artLab: return "paintbrush.pointed.fill"
        case .geoLab: return "globe.asia.australia.fill"
        case .chineseLab: return "textformat.123"
        case .article: return "book.pages"
        case .notes: return "apple.terminal"
        case .files: return "folder"
        }
    }

    var groupTitle: String {
        switch self {
        case .current, .knowledgeMap, .questions, .article, .notes, .files:
            return "通用核心教学模块"
        case .vocabTest, .englishReading:
            return "英语专项模块"
        case .musicTheory, .songPractice:
            return "音乐专项模块"
        case .formulaLab:
            return "理科专项模块"
        case .lawLab, .geoLab:
            return "文科专项模块"
        case .artLab:
            return "美术专项模块"
        case .chineseLab:
            return "语文专项模块"
        }
    }

    var subtitle: String {
        switch self {
        case .current: return "一对一苏格拉底对话状态机、临场换类比与补前置"
        case .knowledgeMap: return "交互式思维导图、掌握度着色、点击节点直接开讲或抽查"
        case .questions: return "1 / 3 / 7 天间隔错题回访队列，只记问题与判分因果链"
        case .vocabTest: return "词根词缀拆解、真题例句、听音辨义与语音拼读抽查"
        case .englishReading: return "外刊双语对照、长难句语法骨架拆解与段落跟读"
        case .musicTheory: return "12 键可弹奏合成器键盘、和弦音程图谱与五线谱/简谱对照"
        case .songPractice: return "可调 BPM 节拍器、简谱视唱换气标记与示范旋律跟练"
        case .formulaLab: return "滑动调节参数实时看函数与切线，先语音预测再一键 R5 验真"
        case .lawLab: return "逐项勾选法定构成要件证据链，反转案情做 What-If 推演"
        case .artLab: return "切换黄金分割/三分法/透视灭点构图，调节冷暖色温对比"
        case .geoLab: return "拖动季节滑块观察太阳直射点移动与气压带、季风偏转"
        case .chineseLab: return "古诗文核心意象卡片与议论文平庸句→思辨升格句对照"
        case .article: return "5 分钟结构化深度讲义：具体人物场景 → 原理 → 边界代价"
        case .notes: return "随讲解同步的终端推导板书与学习成果归属认领"
        case .files: return "导入 Markdown/代码/PDF 自动生成知识图谱与互动课程"
        }
    }
}

enum MasteryState: String, Codable, CaseIterable {
    case unlearned = "未学"
    case needsReview = "待清"
    case mastered = "已掌握"
}

struct KnowledgeNode: Identifiable, Codable {
    var id: String
    var title: String
    var summary: String
    var mastery: MasteryState
    var explainSpeech: String
    var quizPrompt: String
    var expectedKeywords: [String]
    var boardLines: [String]
    var children: [KnowledgeNode]
}

struct LessonStep: Identifiable, Codable {
    var id: Int
    var phase: String
    var speech: String
    var analogySpeech: String
    var prerequisiteTitle: String
    var prerequisiteSpeech: String
    var caption: String
    var board: [String]
    var mode: String // "speak" or "ask"
    var expectedKeywords: [String]
    var sampleVoiceAnswers: [String]
    var rightResponse: String
    var wrongResponse: String

    func accepts(_ answer: String) -> Bool {
        let lower = answer.lowercased()
        if expectedKeywords.isEmpty { return answer.count >= 2 }
        return expectedKeywords.contains { lower.contains($0.lowercased()) }
    }
}

struct WrongQuestionOption: Identifiable, Codable {
    var id: String { letter }
    var letter: String
    var text: String
    var answerValue: String
}

struct WrongQuestionItem: Identifiable, Codable {
    var id: String
    var code: String
    var scheduleBadge: String
    var resolved: Bool
    var question: String
    var gradingCriteria: String
    var options: [WrongQuestionOption]
}

struct ArticleSectionItem: Identifiable, Codable {
    var id: String
    var heading: String
    var body: String
}

struct ArticleContent: Codable {
    var title: String
    var badge: String
    var intro: String
    var sections: [ArticleSectionItem]
    var takeaway: String
    var boundaryNote: String
}

struct VocabCard: Identifiable, Codable {
    var id: String
    var word: String
    var phonetic: String
    var pos: String
    var meaning: String
    var rootNote: String
    var exampleEn: String
    var exampleZh: String
    var explainSpeech: String
    var quizPrompt: String
    var expectedKeywords: [String]
    var mastered: Bool
}

struct EnglishParagraph: Identifiable, Codable {
    var id: String
    var en: String
    var zh: String
    var grammarNote: String
    var highlightWords: [String]
    var explainSpeech: String
    var quizPrompt: String
    var expectedKeywords: [String]
}

struct EnglishPassage: Codable {
    var title: String
    var sourceBadge: String
    var paragraphs: [EnglishParagraph]
}

struct MusicChordItem: Identifiable, Codable {
    var id: String
    var name: String
    var notesLabel: String
    var jianpu: String
    var staffNote: String
    var colorTag: String
    var frequencies: [Double]
    var explainSpeech: String
    var quizPrompt: String
    var expectedKeywords: [String]
}

struct MusicTheoryContent: Codable {
    var title: String
    var subtitle: String
    var chords: [MusicChordItem]
}

struct MelodyNoteCodable: Codable {
    var freq: Double
    var duration: Double
}

struct SongPhraseItem: Identifiable, Codable {
    var id: String
    var barRange: String
    var jianpu: String
    var lyrics: String
    var breathNote: String
    var melody: [MelodyNoteCodable]
    var explainSpeech: String
    var practicePrompt: String
}

struct SongPracticeContent: Codable {
    var title: String
    var keyAndMeter: String
    var defaultBPM: Int
    var phrases: [SongPhraseItem]
}

struct ResourceItem: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var kind: String
    var note: String
    var extractedSummary: String = ""
}

struct OwnershipClaim: Codable {
    var studentClaimedWork: String
    var tutorScaffoldedWork: String
    var verifiedByStudent: Bool
}

struct SubjectCourse: Identifiable, Codable {
    var id: String
    var name: String
    var category: SubjectCategory
    var subtitle: String
    var speechLocale: String
    var steps: [LessonStep]
    var wrongQuestions: [WrongQuestionItem]
    var article: ArticleContent
    var knowledgeRoot: KnowledgeNode
    var vocabItems: [VocabCard]
    var englishPassage: EnglishPassage?
    var musicTheory: MusicTheoryContent?
    var songPractice: SongPracticeContent?
    var resources: [ResourceItem]
    var ownership: OwnershipClaim
}

// MARK: - Local Material Parser & Course Generator

enum MaterialKnowledgeParser {
    static func parseMaterialTree(fileName: String, chapters: [PreparedChapter]) -> KnowledgeNode {
        let baseTitle = (fileName as NSString).deletingPathExtension
        let chapterNodes: [KnowledgeNode] = chapters.enumerated().map { cIdx, chapter in
            let sectionNodes: [KnowledgeNode] = chapter.sections.enumerated().map { sIdx, section in
                KnowledgeNode(
                    id: UUID().uuidString,
                    title: section,
                    summary: "第 \(cIdx + 1) 章 · \(chapter.title) / 第 \(sIdx + 1) 节",
                    mastery: .unlearned,
                    explainSpeech: "我们来看《\(baseTitle)》里「\(chapter.title)」这一章的「\(section)」。先别背结论，先说清它解决什么问题、前置条件是什么。",
                    quizPrompt: "考考你：关于「\(section)」，你能用自己的话讲清它的核心因果链吗？",
                    expectedKeywords: [String(section.prefix(2))],
                    boardLines: ["资料来源：\(fileName)", "章节：\(chapter.title) / \(section)", "要求：讲清因果，并举出一个反例"],
                    children: []
                )
            }
            return KnowledgeNode(
                id: UUID().uuidString,
                title: "第 \(cIdx + 1) 章 · \(chapter.title)",
                summary: chapter.summary,
                mastery: .needsReview,
                explainSpeech: "这一章是《\(baseTitle)》的第 \(cIdx + 1) 章「\(chapter.title)」，一共 \(chapter.sections.count) 节。我们先搭骨架，再逐节攻考点。",
                quizPrompt: "先别急着往下走：你能说出「\(chapter.title)」这一章最想解决的核心问题吗？",
                expectedKeywords: [String(chapter.title.prefix(2))],
                boardLines: ["📄 \(fileName)", "第 \(cIdx + 1) 章：\(chapter.title)", "共 \(chapter.sections.count) 节 · 点击任意节可直接开讲"],
                children: sectionNodes
            )
        }
        return KnowledgeNode(
            id: UUID().uuidString,
            title: "📄 \(baseTitle)",
            summary: "资料先行 · 已解析 \(chapters.count) 章 / \(chapters.reduce(0) { $0 + $1.sections.count }) 节",
            mastery: .needsReview,
            explainSpeech: "我已经把你选的资料《\(baseTitle)》按章节梳理成了 \(chapters.count) 章可视化导图。你可以点任意一节让我开讲，也可以让我按章抽查。",
            quizPrompt: "开课前先热身：你觉得《\(baseTitle)》里哪一章会是最难啃的？为什么？",
            expectedKeywords: [String(baseTitle.prefix(2))],
            boardLines: ["📄 资料导图：\(fileName)", "已解析 \(chapters.count) 章", "提示：在「开课准备台」可随时重选起点"],
            children: chapterNodes
        )
    }

    static func extractText(from url: URL) -> String {
        let lower = url.pathExtension.lowercased()
        if lower == "pdf", let doc = PDFDocument(url: url) {
            var full = ""
            for i in 0..<min(doc.pageCount, 12) {
                if let pageText = doc.page(at: i)?.string {
                    full += pageText + "\n"
                }
            }
            if !full.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return full
            }
        }
        if let str = try? String(contentsOf: url, encoding: .utf8) {
            return str
        }
        if let data = try? Data(contentsOf: url),
           let str = String(data: data, encoding: .ascii) {
            return str
        }
        return ""
    }

    static func parseKnowledgeBranch(fileName: String, content: String) -> KnowledgeNode {
        let baseTitle = (fileName as NSString).deletingPathExtension
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var extractedNodes: [KnowledgeNode] = []

        for line in lines {
            if line.hasPrefix("#") || line.hasPrefix("//") || line.hasPrefix("class ") || line.hasPrefix("struct ") || line.hasPrefix("func ") || line.hasPrefix("public ") || line.hasPrefix("def ") || line.hasPrefix("- ") || line.hasPrefix("1.") || line.hasPrefix("2.") || line.hasPrefix("3.") {
                let clean = line
                    .replacingOccurrences(of: "###", with: "")
                    .replacingOccurrences(of: "##", with: "")
                    .replacingOccurrences(of: "#", with: "")
                    .replacingOccurrences(of: "//", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.count >= 3 && clean.count <= 48 && extractedNodes.count < 5 {
                    let idx = extractedNodes.count + 1
                    extractedNodes.append(
                        KnowledgeNode(
                            id: UUID().uuidString,
                            title: clean,
                            summary: "从资料《\(baseTitle)》提取的核心考点 #\(idx)",
                            mastery: idx == 1 ? .needsReview : .unlearned,
                            explainSpeech: "我们来看你刚导入的资料《\(baseTitle)》里的「\(clean)」。先抓核心因果：它解决什么问题，边界在哪里。",
                            quizPrompt: "考考你刚导入的《\(baseTitle)》：关于「\(clean)」，用你自己的话讲讲它的核心作用是什么？",
                            expectedKeywords: [String(clean.prefix(2))],
                            boardLines: ["资料来源：\(fileName)", "核心节点：\(clean)", "要求：能用一句话复述因果关系并举出一个反例"],
                            children: []
                        )
                    )
                }
            }
        }

        if extractedNodes.isEmpty {
            let preview = lines.first.map { String($0.prefix(32)) } ?? baseTitle
            extractedNodes = [
                KnowledgeNode(
                    id: UUID().uuidString,
                    title: "\(baseTitle) · 核心概念",
                    summary: "摘要：\(preview)",
                    mastery: .needsReview,
                    explainSpeech: "这份资料《\(baseTitle)》的核心主线是：\(preview)。我们先把它拆成具体场景来理解。",
                    quizPrompt: "针对刚导入的《\(baseTitle)》，你能用一句话说出它最关键的结论吗？",
                    expectedKeywords: [String(baseTitle.prefix(2))],
                    boardLines: ["导入资料：\(fileName)", "提取摘要：\(preview)", "状态：待一对一抽查"],
                    children: []
                ),
                KnowledgeNode(
                    id: UUID().uuidString,
                    title: "\(baseTitle) · 易错边界与验证",
                    summary: "先预测结果，再用题目或实例验证",
                    mastery: .unlearned,
                    explainSpeech: "学《\(baseTitle)》最容易踩坑的地方是只背定义、不看反例。我们来推演一下它的边界情形。",
                    quizPrompt: "如果把《\(baseTitle)》里的前提条件去掉一个，结果会发生什么变化？",
                    expectedKeywords: ["变化", "失效", "条件", "如果", "会"],
                    boardLines: ["边界推演：\(baseTitle)", "验证方式：去掉前提条件 → 观察反例"],
                    children: []
                )
            ]
        }

        return KnowledgeNode(
            id: UUID().uuidString,
            title: "📄 \(baseTitle)",
            summary: "本地导入资料自动梳理（共 \(extractedNodes.count) 个考点）",
            mastery: .needsReview,
            explainSpeech: "我已经把你导入的《\(baseTitle)》梳理成了 \(extractedNodes.count) 个可视化考点。你可以点任意一个节点让我单点精讲，或者让我直接抽查你。",
            quizPrompt: "我们先看《\(baseTitle)》的第一个重点：你能先用自己的话说说它的核心逻辑吗？",
            expectedKeywords: [String(baseTitle.prefix(2))],
            boardLines: ["📄 资料导图：\(fileName)", "已自动提取 \(extractedNodes.count) 个子节点", "点击任意节点可开讲或语音抽查"],
            children: extractedNodes
        )
    }

    static func deriveChapters(fileName: String, content: String) -> [PreparedChapter] {
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var chapters: [PreparedChapter] = []
        var currentTitle = (fileName as NSString).deletingPathExtension
        var currentSections: [String] = []

        func flush() {
            if currentSections.isEmpty {
                currentSections = ["\(currentTitle) · 核心概念", "\(currentTitle) · 因果链与边界", "\(currentTitle) · 易错反例验真"]
            }
            chapters.append(PreparedChapter(
                id: UUID().uuidString,
                title: currentTitle,
                sections: currentSections,
                summary: "第 \(chapters.count + 1) 章 · \(currentTitle)（共 \(currentSections.count) 节）"
            ))
            currentSections = []
        }

        for line in lines {
            let isHeading = line.hasPrefix("# ") || line.hasPrefix("## ") || line.hasPrefix("#")
            let clean = line
                .replacingOccurrences(of: "###", with: "")
                .replacingOccurrences(of: "##", with: "")
                .replacingOccurrences(of: "#", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2 && clean.count <= 48 else { continue }
            if isHeading {
                if chapters.count > 0 || !currentSections.isEmpty { flush() }
                currentTitle = clean
            } else if currentSections.count < 8 {
                let bullet = clean.hasPrefix("- ") || clean.hasPrefix("* ") || clean.hasPrefix("• ")
                    ? String(clean.dropFirst(2)) : clean
                currentSections.append(String(bullet.prefix(40)))
            }
            if chapters.count >= 6 { break }
        }
        if chapters.isEmpty || !currentSections.isEmpty { flush() }
        return chapters
    }
}

// MARK: - Material-First Course Readiness Persistence

struct PreparedCourseMaterial: Codable {
    var name: String
    var content: String
    var chapters: [PreparedChapter]
}

enum MaterialStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/materials.json")
    }

    static func load() -> [String: [PreparedCourseMaterial]] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: [PreparedCourseMaterial]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func save(_ dict: [String: [PreparedCourseMaterial]]) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(dict) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Prepared Material Library (资料先行 · 全学科预置资料库)

struct PreparedChapter: Identifiable, Codable {
    var id: String
    var title: String
    var sections: [String]
    var summary: String
}

struct PreparedMaterialPack: Identifiable, Codable {
    var id: String
    var title: String
    var category: SubjectCategory
    var subtitle: String
    var badge: String
    var estimatedMinutes: Int
    var chapters: [PreparedChapter]
}

enum PreparedMaterialLibrary {
    private static func pack(
        _ id: String, _ title: String, _ category: SubjectCategory,
        _ subtitle: String, _ badge: String, _ minutes: Int,
        _ chapters: [(String, [String])]
    ) -> PreparedMaterialPack {
        PreparedMaterialPack(
            id: id, title: title, category: category, subtitle: subtitle,
            badge: badge, estimatedMinutes: minutes,
            chapters: chapters.enumerated().map { idx, item in
                PreparedChapter(
                    id: "\(id)-ch\(idx + 1)",
                    title: item.0,
                    sections: item.1,
                    summary: "第 \(idx + 1) 章 · \(item.0)（共 \(item.1.count) 节）"
                )
            }
        )
    }

    static let all: [PreparedMaterialPack] = [
        // 英语：用户明确点名的四级 / 六级 / 纽约时报，并主动扩到考研、雅思、托福、经济学人
        pack("cet4", "英语四级高频核心词汇", .english, "1500 词按词根与真题语境分组", "四级 · 词汇", 90, [
            ("动词词根与高频搭配", ["词根 spect / dict / duct 家族", "四级真题动词短语 120 组", "易混动词辨析与固定介词"]),
            ("名词与抽象概念", ["教育 / 科技 / 环境三大主题词群", "不可数名词与抽象名词后缀", "阅读同义替换词表"]),
            ("形容词副词与写作升级", ["程度副词与态度形容词", "写作替换：very / good / important", "真题长难句形容词后置定语"]),
            ("真题语境综合检测", ["2023–2025 真题词汇复现", "听音拼写与词义抽查", "错题回炉 1/3/7 天队列"])
        ]),
        pack("cet6", "英语六级高阶词汇与外刊词族", .english, "2000 词 + 外刊高频学术词族", "六级 · 词汇", 120, [
            ("学术词族 AWL", ["AWL 子表 1–3 高频学术动词", "名词化与被动语态词族", "抽象名词的搭配限制"]),
            ("外刊态度与立场词", ["scrutinize / mitigate / ubiquitous 辨析", "经济与监管语境专用词", "反讽与含蓄否定表达"]),
            ("熟词僻义与一词多义", ["六级阅读高频熟词僻义 80 组", "一词多义的语境判定", "长难句中的词性转换"]),
            ("翻译与写作输出", ["中国文化类翻译词库", "图表作文数据描述句式", "观点让步与反驳连接词"])
        ]),
        pack("nyt100", "纽约时报近 100 天文章精读", .english, "按主题归档的 100 篇外刊双语精读", "外刊 · 精读", 150, [
            ("科技与人工智能", ["AI 监管与算力扩张报道", "端侧模型与隐私叙事", "长难句：双重否定与插入语"]),
            ("全球经济与贸易", ["关税与供应链重构专题", "通胀数据与央行措辞", "数字与比较结构的读法"]),
            ("气候与公共健康", ["极端天气归因报道", "公共卫生政策评论", "因果链与让步状语从句"]),
            ("文化与社会观察", ["城市生活与代际专栏", "书评影评的观点态度词", "标题双关与文化典故"])
        ]),
        pack("economist", "经济学人长难句与逻辑骨架", .english, "拆解 60 个经典长难句", "外刊 · 语法", 80, [
            ("倒装与强调结构", ["否定副词置首部分倒装", "Only / Not until 倒装", "It is ... that 强调句"]),
            ("从句嵌套与分隔", ["定语从句套状语从句", "同位语与插入语剥离", "分词短语作后置定语"]),
            ("逻辑连接与态度", ["让步 / 因果 / 对比信号词", "含蓄否定与反讽", "作者立场的动词判定"])
        ]),
        pack("ielts", "雅思口语与写作题库", .english, "当季题库 + 语音一对一模拟", "雅思 · 口语", 100, [
            ("Part 1 高频话题", ["身份 / 爱好 / 家乡三类问答", "自然口语连接词", "避免背诵腔的扩展方式"]),
            ("Part 2 卡片题", ["人物 / 事件 / 物品叙事骨架", "两分钟时间分配", "细节与感受的因果串联"]),
            ("Part 3 深度讨论", ["社会 / 科技 / 教育抽象题", "观点—理由—反例结构", "语音即时追问应对"])
        ]),
        pack("toefl", "托福学术听力与学科词汇", .english, "天文 / 生物 / 地质 / 艺术史词库", "托福 · 学术", 90, [
            ("理科类学术词汇", ["天文与地质过程词群", "生物分类与生态术语", "实验步骤与变量表达"]),
            ("人文学科词汇", ["艺术史流派与技法", "考古与人类学概念", "讲座中的举例信号词"]),
            ("笔记与推断题", ["结构化笔记符号体系", "语气转折与教授态度", "隐含因果推断"])
        ]),

        // 语文 / 古诗文
        pack("tangshi", "唐诗三百首意象与格律", .humanities, "意象系统 + 平仄对仗精讲", "语文 · 古诗文", 90, [
            ("意象与情感编码", ["月 / 柳 / 雁 / 菊 的固定寓意", "边塞诗与闺怨诗意象对照", "时空意象与悲秋传统"]),
            ("格律与声韵", ["近体诗平仄基本格式", "对仗的六类结构", "押韵与换韵规则"]),
            ("杜甫与李白专题", ["沉郁顿挫的句法密度", "浪漫主义的夸张与想象", "《登高》八重悲意拆解"])
        ]),
        pack("wenyan", "文言文虚词与句式精讲", .humanities, "18 个必考虚词 + 特殊句式", "语文 · 文言文", 80, [
            ("高频虚词", ["之 / 其 / 而 / 以 的用法树", "语气副词与推测表达", "虚词一词多义判定"]),
            ("特殊句式", ["判断句 / 被动句 / 倒装句", "省略句成分补全", "固定结构与习惯译法"]),
            ("史传与论说文", ["人物传记叙事线索", "论证结构与作者观点", "断句与文化常识"])
        ]),

        // 数学 / 理科
        pack("gaoshu-math", "高中数学 · 导数与圆锥曲线", .science, "压轴题因果链 + 先预测再验真", "数学 · 压轴", 120, [
            ("导数与单调性", ["f'(x)=0 非极值的反例 x³", "左右导数变号判定", "含参分类讨论边界"]),
            ("极值与最值应用", ["闭区间最值三步法", "构造函数证明不等式", "实际优化问题建模"]),
            ("圆锥曲线", ["椭圆 / 双曲线定义与离心率", "联立方程与韦达定理", "定点定值问题预测验真"])
        ]),
        pack("linealgebra", "线性代数 · 向量空间与特征值", .science, "从几何直觉到矩阵分解", "大学 · 线代", 110, [
            ("向量与线性相关", ["张成空间与基", "秩的几何含义", "线性方程组解的结构"]),
            ("特征值与特征向量", ["特征方程与相似对角化", "实对称矩阵正交对角化", "二次型与正定判定"]),
            ("应用与预测验真", ["PCA 降维的方差解释", "马尔可夫链稳态", "数值验算反例"])
        ]),
        pack("physics-em", "大学物理 · 电磁感应与楞次定律", .science, "磁通量变化与感应方向判定", "物理 · 电磁", 100, [
            ("法拉第定律", ["磁通量定义与变化率", "E=nΔΦ/Δt 的符号约定", "动生与感生电动势"]),
            ("楞次定律", ["增反减同四字口诀", "来拒去留与相对运动", "能量守恒视角验证"]),
            ("自感与互感", ["自感系数与暂态过程", "变压器与涡流损耗", "反例预测验真"])
        ]),
        pack("chemistry-cell", "高中化学 · 原电池与氧化还原", .science, "电极反应式书写与电荷守恒", "化学 · 电化学", 90, [
            ("氧化还原基础", ["化合价升降与电子转移", "氧化剂还原剂判定", "方程式配平三步法"]),
            ("原电池原理", ["负极失电子氧化 / 正极得电子还原", "盐桥与离子迁移方向", "电极反应式书写"]),
            ("电解池与腐蚀", ["电解池阴阳极反转", "金属腐蚀与防护", "反例：无盐桥能否持续放电"])
        ]),
        pack("bio-photo", "高中生物 · 光合作用与遗传定律", .science, "光反应暗反应 + 孟德尔分离比", "生物 · 核心", 100, [
            ("光反应与暗反应", ["类囊体薄膜 ATP / NADPH", "卡尔文循环 C3 还原", "限制因子与曲线预测验真"]),
            ("孟德尔遗传", ["分离定律与自由组合", "概率计算与棋盘法", "致死与连锁异常比例"]),
            ("减数分裂与变异", ["染色体行为时间线", "基因突变与重组", "系谱图推断"])
        ]),

        // 政史地法（用户点到法律，主动扩到政治、历史、地理、法考）
        pack("civilcode", "民法典 · 物权与合同案例精析", .humanities, "善意取得 / 违约 / 侵权三主线", "法律 · 民法", 120, [
            ("物权与善意取得", ["第311条三要件", "无权处分与交易安全", "原权利人救济路径"]),
            ("合同成立与效力", ["要约承诺与格式条款", "效力瑕疵与可撤销", "违约损害赔偿范围"]),
            ("侵权责任", ["过错责任与无过错责任", "因果关系与相当性", "高空抛物与网络侵权"])
        ]),
        pack("criminallaw", "刑法总则 · 犯罪构成与阻却事由", .humanities, "四要件 + 正当防卫专题", "法律 · 刑法", 100, [
            ("犯罪构成", ["主体 / 主观 / 客体 / 客观", "故意与过失的界限", "不作为犯的义务来源"]),
            ("阻却违法与责任", ["正当防卫的限度条件", "紧急避险与避险过当", "责任年龄与刑事责任能力"]),
            ("形态与共犯", ["预备 / 未遂 / 中止", "共同犯罪与主从犯", "罪数与人罪并罚"])
        ]),
        pack("fakao", "法考 · 主观题要件检索训练", .humanities, "请求权基础与要件事实拆解", "法考 · 主观", 110, [
            ("请求权基础方法", ["谁得向谁依何种规范主张什么", "要件事实逐项涵摄", "抗辩与抗辩权检索"]),
            ("民法综合案例", ["多重买卖与物权变动", "担保竞存与优先顺位", "公司对外担保效力"]),
            ("刑法与行政法案例", ["罪名区分与竞合", "行政行为合法性审查", "论证结构与采分词"])
        ]),
        pack("geography", "高三地理 · 大气环流与季风气候", .humanities, "三圈环流 → 气压带移动 → 气候判读", "地理 · 大气", 100, [
            ("三圈环流", ["低 / 中 / 高纬环流成因", "七个气压带六个风带", "地转偏向力北右南左"]),
            ("季风环流", ["东亚季风：海陆热力差异", "南亚夏季风：东南信风越赤道右偏", "气压带风带季节移动"]),
            ("气候判读与农业", ["气温降水图判读三步", "特殊气候非地带性成因", "季风对水稻种植的影响"])
        ]),
        pack("history", "中国近代史 · 时间线与因果链", .humanities, "1840–1949 重大事件的因果推演", "历史 · 近代", 90, [
            ("列强侵华与不平等条约", ["鸦片战争的背景与后果", "条约体系与主权沦丧", "半殖民地化因果链"]),
            ("自救与变革", ["洋务运动 / 戊戌变法 / 清末新政", "制度变革失败的前置条件", "辛亥革命的必然与偶然"]),
            ("新民主主义革命", ["五四运动与思想传播", "国共合作与分裂的因果", "抗战与解放战争转折"])
        ]),
        pack("politics", "政治 · 马克思主义哲学原理", .humanities, "唯物论 / 辩证法 / 认识论", "政治 · 哲学", 90, [
            ("唯物论与意识", ["物质决定意识与能动反作用", "规律客观性与主观能动性", "一切从实际出发"]),
            ("辩证法三大规律", ["对立统一与矛盾主次", "量变质变与度", "否定之否定"]),
            ("认识论与历史观", ["实践—认识—再实践", "真理的绝对性与相对性", "社会存在与社会意识"])
        ]),

        // 艺术与音乐（用户点到音乐 / 美术，主动扩到西方艺术史、色彩、爵士和声、视唱）
        pack("art-song", "中国美术史 · 宋代山水画三远法", .art, "郭熙《林泉高致》与散点透视", "美术 · 山水画", 90, [
            ("三远法", ["高远之势突兀（仰视）", "深远之意重叠（纵深）", "平远之意冲融（俯视散点）"]),
            ("笔墨与皴法", ["斧劈皴 / 披麻皴质感对比", "留白与虚实相生", "诗书画印一体"]),
            ("名作个案精析", ["《千里江山图》青绿设色", "《溪山行旅图》构图张力", "文人画与院体画分野"])
        ]),
        pack("art-west", "西方现代艺术流派与形式分析", .art, "印象派到包豪斯的视觉逻辑", "美术 · 西艺", 100, [
            ("印象派与外光", ["莫奈外光写生与瞬间性", "色彩并置混合与打破固有色", "笔触与视觉混合原理"]),
            ("后印象与立体主义", ["塞尚的结构与多视点", "毕加索解构与重组", "形式自律与再现的决裂"]),
            ("抽象与包豪斯", ["康定斯基的精神性抽象", "构成主义与几何秩序", "形式追随功能"])
        ]),
        pack("art-color", "设计基础 · 色彩构成与视觉心理", .art, "色相环、对比与调和的可操作规则", "美术 · 设计", 80, [
            ("色彩三要素", ["色相 / 明度 / 纯度", "色相环与邻近色互补色", "冷暖与进退感"]),
            ("对比与调和", ["同时对比与补色残像", "面积比与主次秩序", "统一与变化的边界"]),
            ("实践预测验真", ["先预测配色情绪再比对", "可读性与对比度验真", "反例：高纯度等面积冲突"])
        ]),
        pack("music-basic", "乐理基础 · 音程调式与和弦构成", .music, "从半音到七和弦的完整骨架", "音乐 · 乐理", 100, [
            ("音高与音程", ["半音全音与十二平均律", "大 / 小 / 纯 / 增 / 减音程", "音程转位与协和度"]),
            ("调式与音阶", ["大调与三种小调", "五声音阶与民族调式", "首调与固定唱名"]),
            ("三和弦与七和弦", ["大三 4+3 / 小三 3+4 半音", "减三与增三的紧张感", "大小七 / 大七 / 半减七色彩"])
        ]),
        pack("music-jazz", "爵士和声 · 延伸音与 ii-V-I", .music, "听感色彩 + 键盘即时试听", "音乐 · 爵士", 100, [
            ("七和弦家族", ["Cmaj7 的都市悬浮感", "G7 的属功能与导音张力", "Dm7 的柔和铺垫"]),
            ("ii-V-I 进行", ["功能和声 T-S-D-T", "引导音的半音解决", "转调与替代属和弦"]),
            ("听辨与即兴", ["延伸音 9 / 11 / 13 的色彩", "先预测再听和弦验真", "分句视唱与节奏切分"])
        ]),
        pack("music-solfeggio", "视唱练耳 · 节奏与旋律听写", .music, "BPM 节拍器 + 分句模唱反馈", "音乐 · 视唱", 80, [
            ("节拍与节奏型", ["2/4 3/4 4/4 强弱规律", "切分与附点节奏", "60–140 BPM 渐进跟练"]),
            ("单音与音程模唱", ["标准音 A4=440Hz 定弦", "大三度 / 纯五度听辨", "旋律轮廓记忆"]),
            ("分句视唱", ["简谱与五线谱对照", "换气点与喉头稳定", "逐句节奏反馈"])
        ]),

        // 计算机（用户原点 Redis，主动扩到算法、OS、网络、数据库）
        pack("redis", "计算机 · Redis 缓存与双写一致性", .coding, "Cache Aside 时序与并发覆盖推演", "编程 · Redis", 100, [
            ("缓存模式与穿透", ["Cache Aside 读写时序", "缓存穿透 / 击穿 / 雪崩", "布隆过滤器与空对象"]),
            ("双写一致性", ["删缓存 vs 更新缓存", "先改库再删缓存的时序推演", "延迟双删与消息队列补偿"]),
            ("工程落地与验真", ["1/3/7 天错题回炉", "先预测并发结果再跑日志验真", "幂等性与重试边界"])
        ]),
        pack("algorithm", "数据结构与算法 · 高频面试主线", .coding, "复杂度 → 双指针 → 动态规划", "编程 · 算法", 120, [
            ("复杂度与数组", ["时间与空间复杂度推导", "双指针与滑动窗口", "二分边界与循环不变量"]),
            ("树与图", ["DFS / BFS 遍历骨架", "最短路与拓扑排序", "并查集与连通性"]),
            ("动态规划", ["状态定义与转移方程", "背包与子序列模型", "先预测状态再验真反例"])
        ]),
        pack("os-net", "操作系统与计算机网络核心专题", .coding, "进程调度 / 内存 / TCP 三次握手", "编程 · 底层", 110, [
            ("进程与线程", ["调度算法与上下文切换", "锁 / 信号量与死锁条件", "协程与用户态切换"]),
            ("内存与存储", ["虚拟内存与分页", "页面置换与局部性", "缓存一致性与 MESI"]),
            ("TCP/IP", ["三次握手与四次挥手状态机", "拥塞控制与滑动窗口", "先预测丢包行为再验真"])
        ]),

        // 主动外推：医学 / 经济金融 / 小语种 / 教育学
        pack("anatomy", "医学基础 · 系统解剖学总论", .science, "运动 / 循环 / 神经三大系统", "医学 · 解剖", 110, [
            ("运动系统", ["骨 / 关节 / 肌的协同", "重要骨性标志", "关节运动轴与自由度"]),
            ("循环与呼吸", ["体循环肺循环路径", "心腔与瓣膜血流方向", "气体交换与通气/血流比"]),
            ("神经系统", ["中枢与外周划分", "脑神经十二对速记", "反射弧与传导通路"])
        ]),
        pack("microecon", "经济学 · 微观原理与市场结构", .humanities, "供需 / 弹性 / 市场失灵", "经济 · 微观", 100, [
            ("供需与弹性", ["需求曲线移动 vs 沿曲线移动", "价格弹性与总收益", "税收归宿先预测再验真"]),
            ("消费者与生产者", ["边际效用递减", "成本曲线与规模经济", "利润最大化条件"]),
            ("市场结构与失灵", ["完全竞争到寡头", "外部性与公共品", "信息不对称与逆向选择"])
        ]),
        pack("accounting", "财会 · 会计恒等式与报表勾稽", .humanities, "借贷记账 → 三大报表联动", "财会 · 基础", 90, [
            ("借贷记账", ["资产 = 负债 + 所有者权益", "借贷方向与科目性质", "试算平衡与错账更正"]),
            ("三大报表", ["利润表与权责发生制", "资产负债表勾稽关系", "现金流量表三类活动"]),
            ("比率与验真", ["偿债 / 营运 / 盈利能力", "先预测报表影响再核对", "反例：赊销对现金流的影响"])
        ]),
        pack("japanese", "日语 · N3 文法与听解专项", .custom, "助词 / 授受 / 敬语 + 语音跟读", "小语种 · 日语", 90, [
            ("助词与格关系", ["は / が 的主题与主语", "に / で / を 的场景判定", "复合助词与语气"]),
            ("授受与敬语", ["あげる / くれる / もらう 方向", "尊敬 / 谦让 / 丁寧", "商务场景误用反例"]),
            ("听解与跟读", ["音便与缩约形式", "语速适应与影子跟读", "即时问答语音抽查"])
        ]),
        pack("pedagogy", "教育学 · 学习科学与间隔复习", .custom, "检索练习 / 费曼 / 认知负荷", "通识 · 学习法", 80, [
            ("检索练习", ["主动回忆 vs 被动重读", "能力幻觉的成因", "测试效应的实验证据"]),
            ("间隔与交错", ["1 / 3 / 7 / 15 天记忆曲线", "交错练习与辨别学习", "合意困难边界"]),
            ("费曼与认知负荷", ["以教促学的因果链", "内在 / 外在 / 相关负荷", "工作记忆容量与分段"])
        ])
    ]

    static func packs(for category: SubjectCategory) -> [PreparedMaterialPack] {
        all.filter { $0.category == category }
    }

    static var categoryGroups: [(SubjectCategory, [PreparedMaterialPack])] {
        SubjectCategory.allCases.compactMap { cat in
            let items = packs(for: cat)
            return items.isEmpty ? nil : (cat, items)
        }
    }
}

// MARK: - Built-in 5 Flagship Courses & Custom Course Builder

enum BuiltInCourses {
    static func all() -> [SubjectCourse] {
        return [
            redisCourse(),
            englishCourse(),
            musicCourse(),
            scienceCourse(),
            humanitiesCourse()
        ]
    }

    static func redisCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清错题",
                speech: "先不急着往前走。上次「删缓存而不是更新缓存」，你第一个关键词答对了，第二个还差一步。今天我们就把这一条主线走完。",
                analogySpeech: "换个生活类比：就像奶茶店黑板上的今日特价，改了五次价格还没开门营业，与其店员每次都去擦黑板重写，不如先把旧黑板擦掉，等第一个顾客进门问价时再写一次。",
                prerequisiteTitle: "前置补漏：什么是 Cache Aside（旁路缓存）",
                prerequisiteSpeech: "花三十秒补一下地基：应用程序读数据时先看缓存，缓存没有再查数据库并写回缓存；写数据时由应用程序自己负责维护数据库和缓存的一致性，这就叫旁路缓存。",
                caption: "从你上次答错的题开始，而不是问「今天想学什么」。",
                board: ["今天只做一件事：把错题 #02 讲透", "开场不抽新题，只清到期错题"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 1,
                phase: "讲一点",
                speech: "想象运营小 B 把一杯奶茶从 80 块改成 66 块。数据库改完，顺手把缓存删掉。下一位顾客来问价，缓存没了，只好去库里拿 66，再写回缓存。这就是先改库，再删缓存。",
                analogySpeech: "再打个比方：你改了手机通讯录里朋友的电话，把便签纸直接撕掉最省事；下次真要打电话时，再去通讯录看一眼最新号码抄在便签上。",
                prerequisiteTitle: "前置补漏：什么是缓存命中与回源",
                prerequisiteSpeech: "如果在 Redis 里直接查到了数据，叫缓存命中；如果没查到，穿透到 MySQL 数据库去读最新值，就叫回源。",
                caption: "具体人物 + 时间线 + 生活类比，不用抽象符号。",
                board: ["时间线：", "  小 B 改价：DB 80 → 66", "  删除 cache:shop:10", "  顾客来查：未命中 → 读 DB 66 → 写回缓存", "", "为什么删，不是改：", "  ① 幂等：删一次 / 两次，结果一样", "  ② 写多读少：不必每次都算新值"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 2,
                phase: "提问",
                speech: "现在话筒交给你：删缓存而不是更新缓存，两个关键词分别是什么？直接开口说，想不起来也没关系，先把会的那半说出来。",
                analogySpeech: "提示一下：第一个词代表「做一次和做十次效果一样」；第二个词代表「改了很多次但没人来看」。",
                prerequisiteTitle: "前置补漏：什么是幂等性 (Idempotence)",
                prerequisiteSpeech: "幂等在计算机里很简单：同一个操作执行一次，和连续执行十次，系统最终的状态完全一样。比如删除同一个 Key。",
                caption: "老师不问「懂了吗」，只问一个有判分标准的问题。",
                board: ["判分要点（先写好，再问）：", "  结论：幂等 / 写多读少", "  因果：改缓存要算新值；删缓存让下次读回源"],
                mode: "ask",
                expectedKeywords: ["幂等", "写多读少", "重复", "一样", "白算"],
                sampleVoiceAnswers: ["一个是幂等，一个是写多读少", "幂等性，删一次和删两次结果一样"],
                rightResponse: "对，第一个是幂等。删一次和删两次，结果一样。第二个再想一步：价格被改了五次，却一直没人来查，反复更新缓存是不是白算？",
                wrongResponse: "没关系，先记住一个词：幂等。意思是删一次、删两次，结果都一样。再想第二个：改了五次没人看，反复更新缓存是不是白算？"
            ),
            LessonStep(
                id: 3,
                phase: "追问因果",
                speech: "所以第二个关键词是写多读少。别背结论，用你自己的话跟老师说一遍：为什么写多读少时，删缓存比改缓存更划算？",
                analogySpeech: "就像没人看公告栏的时候，没必要每改一次草稿就去重新排版打印贴出来，等有人看时再印最新的一版。",
                prerequisiteTitle: "前置补漏：复杂缓存组装成本",
                prerequisiteSpeech: "真实项目里缓存一个店铺详情往往要查三四张表再拼装成 JSON，每次更新数据库都重算一遍缓存，CPU 和连接池都会被浪费。",
                caption: "顺着你的答案追问因果链，而不是替你总结。",
                board: ["写多读少：", "  更新缓存 = 每次写都算新值（可能没人读）", "  删除缓存 = 等真有人读时再算一次", "代价：第一次读会回源，要防击穿"],
                mode: "ask",
                expectedKeywords: ["没人", "白", "算", "读", "推迟", "划算", "浪费"],
                sampleVoiceAnswers: ["因为改了五次没人查，每次重算新值都白算了", "把计算推迟到真正有人读的时候"],
                rightResponse: "好，这次因果链非常完整。记住老师补的代价：删除后第一次读会回源，所以后面才要接互斥锁。",
                wrongResponse: "换成生活话：黑板改了五次没人看，与其每次擦干净重写，不如等第一个进教室的人来问。这就是按需计算。"
            ),
            LessonStep(
                id: 4,
                phase: "预测改动",
                speech: "打开 ShopServiceImpl 的 update。先别动手改，用语音预测一下：如果把删缓存那一行注释掉，改价为 66 后立刻跑查询，会拿到 80 还是 66？",
                analogySpeech: "账本改成了 66，但旧价签 80 没撕掉，顾客第一眼看的是价签还是账本？",
                prerequisiteTitle: "前置补漏：查询路径优先级",
                prerequisiteSpeech: "在 queryById 里，代码第一行就是 stringRedisTemplate.opsForValue().get(key)，只要非空就直接返回，根本不会去查数据库。",
                caption: "先开口预测，再跑命令核对；运行结果说了算。",
                board: ["// 学生先预测，老师不抢答", "update(shop):", "  updateById(shop);", "  // redisTemplate.delete(key)  ← 假设去掉", "", "预测：再查会拿到 80 还是 66？"],
                mode: "ask",
                expectedKeywords: ["80", "旧", "缓存"],
                sampleVoiceAnswers: ["会拿到旧值 80，因为缓存没删", "拿到 80，直接命中了旧缓存"],
                rightResponse: "你的预测是拿到旧值 80。好，别改口，我们直接跑验证脚本，看运行结果站不站你这边。",
                wrongResponse: "先不下结论。给一个可验证的预测：再查会拿到 80 还是 66？我们让脚本运行结果来判。"
            ),
            LessonStep(
                id: 5,
                phase: "跑验证与认领",
                speech: "结果出来了：去掉删缓存查询是 80，加回 delete 这一行再查就是 66。注意成果认领：delete 这一行是你亲手恢复的，验证脚本是老师搭的。",
                analogySpeech: "就像实验报告里，核心变量是你调的，测量仪器是实验室准备好的，账要算清楚。",
                prerequisiteTitle: "前置补漏：为什么要做代码认领",
                prerequisiteSpeech: "很多同学用 AI 写完代码觉得自己懂了，其实换个地方还是不会写。明确标出哪一行是你自己写的，才能逼出真正的手感。",
                caption: "可重跑的命令 + 代码归属认领，拒绝虚假学会。",
                board: ["$ run VerifyDay5", "  改价 66 → 查询：80   ← 缓存未删，旧值", "  加回 delete(key) → 查询：66 ✅", "", "代码认领：你亲手写了 delete(key)，验证脚手架由老师提供"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 6,
                phase: "三句收尾",
                speech: "第一句：今天打通了错题 02 的因果链。第二句：02 三天后回访，03 明天清。第三句：下次从「缓存删后第一个并发读怎么办」接着走。下课。",
                analogySpeech: "今天收工，留个悬念给明天：价签刚撕掉的那一秒，突然冲进来一千个顾客同时问价，账房先生怎么扛得住？",
                prerequisiteTitle: "下节预告：缓存击穿与互斥锁",
                prerequisiteSpeech: "当热点 Key 失效瞬间大量并发打穿到数据库，就叫缓存击穿。下节课我们用互斥锁和逻辑过期来解决。",
                caption: "30 分钟底线，三句收尾，留下次能接上的钩子。",
                board: ["收尾三句：", "  1. 今天完成了 #02 因果链与代码验证", "  2. #02 三天后回访，#03 明天清", "  3. 下次接：删缓存后的首个高并发读（防击穿）", "", "下课。可一键导出今日 Markdown 学习报告。"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "redis-root",
            title: "Redis 缓存与双写一致性",
            summary: "Day 5 核心主线：Cache Aside 模式、删除策略与并发边界",
            mastery: .needsReview,
            explainSpeech: "这棵知识树围绕一个核心问题展开：当 MySQL 数据库和 Redis 缓存同时存在时，怎么用最小代价保证数据不错乱。",
            quizPrompt: "用一句话总结：Cache Aside 模式在更新数据时的标准动作顺序是什么？",
            expectedKeywords: ["先改库", "再删缓存", "数据库", "删除"],
            boardLines: ["主干：Redis 缓存与双写一致性", "分支：读写流程 / 删 vs 改 / 并发时序边界"],
            children: [
                KnowledgeNode(
                    id: "redis-b1",
                    title: "为什么删缓存而非更新缓存",
                    summary: "两大核心依据：幂等性 + 写多读少按需计算",
                    mastery: .needsReview,
                    explainSpeech: "删缓存有两个决定性优势：第一，删除是幂等的，删一次和删十次结果一样；第二，在写多读少的场景下，删缓存能把计算新值的开销推迟到真正有人来读的时候。",
                    quizPrompt: "考考你这一节点：为什么说写多读少时更新缓存会造成浪费？",
                    expectedKeywords: ["没人读", "白算", "幂等", "推迟", "浪费"],
                    boardLines: ["节点：删缓存 vs 更新缓存", "1. 幂等性：delete(key) 天然幂等", "2. 惰性计算：写多读少时不白算新值"],
                    children: [
                        KnowledgeNode(
                            id: "redis-b1-c1",
                            title: "幂等性 (Idempotence)",
                            summary: "多次重复执行删除，缓存最终状态一致",
                            mastery: .mastered,
                            explainSpeech: "幂等的意思是无论重试多少次删除，那个 Key 都是不存在状态，不会因为网络重试把旧值覆盖新值。",
                            quizPrompt: "如果两个线程先后执行更新缓存，和先后执行删除缓存，哪个更容易因为网络延迟产生旧数据覆盖？",
                            expectedKeywords: ["更新", "改缓存", "覆盖"],
                            boardLines: ["考点：并发写下的幂等安全", "更新缓存：线程 A 旧值可能晚到覆盖线程 B 新值", "删除缓存：两次删除结果依然是空"],
                            children: []
                        ),
                        KnowledgeNode(
                            id: "redis-b1-c2",
                            title: "写多读少惰性回源",
                            summary: "避免无人读取时的无效序列化与联表计算",
                            mastery: .needsReview,
                            explainSpeech: "如果后台一分钟改价十次，但半小时才有一个顾客查询，删除缓存能省掉九次无意义的缓存重算。",
                            quizPrompt: "删缓存策略付出的代价是什么？第一次来读的请求会经历什么？",
                            expectedKeywords: ["回源", "慢", "数据库", "击穿"],
                            boardLines: ["考点：惰性回源的收益与代价", "收益：省去无人访问时的计算", "代价：首次读请求必穿透回源"],
                            children: []
                        )
                    ]
                ),
                KnowledgeNode(
                    id: "redis-b2",
                    title: "先改库还是先删缓存",
                    summary: "六步时序表对比：为什么先删缓存极易永久脏",
                    mastery: .unlearned,
                    explainSpeech: "如果先删缓存再改数据库，一旦在改库完成前有读请求进来，读请求就会把数据库里的旧值重新写回缓存，导致缓存永久停留在旧值。",
                    quizPrompt: "在「先删缓存再改库」的异常时序里，是谁把旧数据重新塞回缓存的？",
                    expectedKeywords: ["读", "顾客", "查询", "并发"],
                    boardLines: ["节点：先后顺序时序对比", "先删缓存：运营删缓存 → 顾客读旧库80并回写缓存 → 运营改库66（缓存永久脏为80）", "先改库：改库66 → 删缓存（安全）"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "redis-day5",
            name: "编程 · Redis 缓存与双写一致性",
            category: .coding,
            subtitle: "hm-dianping 实战提取 · 状态机驱动一对一代码私教",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "rq-2",
                    code: "错题 #02",
                    scheduleBadge: "今天必清 · 1/3/7天队列",
                    resolved: false,
                    question: "删缓存而不是更新缓存，两个关键词分别是什么？写多读少时删有什么额外好处？",
                    gradingCriteria: "判分因果链：① 幂等（多次删除状态一致） ② 写多读少（避免无人读取时反复白算新值）",
                    options: [
                        WrongQuestionOption(letter: "A", text: "幂等；写多读少时不必反复计算新值", answerValue: "幂等，写多读少时不必反复算新值"),
                        WrongQuestionOption(letter: "B", text: "事务；删缓存比改缓存执行更快", answerValue: "事务，删缓存更快"),
                        WrongQuestionOption(letter: "C", text: "原子性；立即节省 Redis 内存占用", answerValue: "原子性，省内存")
                    ]
                ),
                WrongQuestionItem(
                    id: "rq-3",
                    code: "错题 #03",
                    scheduleBadge: "明日回访",
                    resolved: false,
                    question: "先删缓存再改库，什么情况下会永久脏？中间插进来的是哪一步？",
                    gradingCriteria: "判分因果链：运营删缓存后、改库完成前，顾客并发读未命中，从旧库读到 80 并写回缓存。",
                    options: []
                ),
                WrongQuestionItem(
                    id: "rq-9",
                    code: "错题 #09",
                    scheduleBadge: "3 天后回访",
                    resolved: false,
                    question: "逻辑过期的 key 如果误设了 Redis TTL，会发生什么？「先返回旧数据」为什么失效？",
                    gradingCriteria: "判分因果链：TTL 到期会被 Redis 物理删除，导致缓存未命中，无法返回旧数据兜底。",
                    options: []
                )
            ],
            article: ArticleContent(
                title: "为什么「先改库，再删缓存」不是一句死口号",
                badge: "5 分钟深度精讲",
                intro: "缓存不是数据库的镜像副本，而是「某次查询结果的快照暂存」。一旦数据库记录变更，旧快照便立刻失去可信度。",
                sections: [
                    ArticleSectionItem(
                        id: "s1",
                        heading: "用具体业务角色代替 A/B 抽象符号",
                        body: "运营小 B 在管理后台把奶茶单价从 80 改为 66。数据库更新成功后，她顺手将 cache:shop:10 删除。随后顾客小 A 发起查询请求，由于缓存未命中，自动回源到数据库读取最新值 66 并写回缓存。这个「删」的动作，把计算新值的成本推迟到了真正有人关心结果的那一刻。"
                    ),
                    ArticleSectionItem(
                        id: "s2",
                        heading: "方案的边界与代价",
                        body: "删除之后，紧随其后的第一次读请求一定会穿透到数据库；如果该 Key 恰好是高频访问的热点商品，瞬间并发回源就可能引发缓存击穿。因此 Day 6 必须引入互斥锁或逻辑过期补齐防线。"
                    )
                ],
                takeaway: "核心定律：删缓存操作天然幂等（删一次与删十次结果一致）；而更新缓存每次写都必须承担计算成本与并发乱序覆盖风险。",
                boundaryNote: "适用边界：读多写少或写多读少的常规业务均适用；强一致金融账务不可依赖旁路缓存。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "Day5-缓存与双写一致性.md", kind: "讲义", note: "本地 Obsidian 笔记 · 已映射至导图"),
                ResourceItem(name: "ShopServiceImpl.java", kind: "代码", note: "hm-dianping 核心业务类"),
                ResourceItem(name: "Redis-1-3-7天错题队列.md", kind: "错题", note: "艾宾浩斯间隔回访记录")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "ShopServiceImpl.update() 中 stringRedisTemplate.delete(CACHE_SHOP_KEY + id) 事务内恢复与异常回滚判断",
                tutorScaffoldedWork: "VerifyDay5 并发读写压测脚本与时序对比验证工具",
                verifiedByStudent: true
            )
        )
    }

    static func englishCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清生词旧账",
                speech: "Welcome back! 上次阅读里遇到的单词 retrospect，你还记得词根 spect 是什么意思吗？我们先清掉这个词根，再去读今天的外刊段落。",
                analogySpeech: "联想一下：眼镜叫 spectacles，观众叫 spectator，它们中间都有 spect，就是「用眼睛看」的意思。",
                prerequisiteTitle: "前置词根：拉丁词根 spect / spic = 看 (look)",
                prerequisiteSpeech: "英语里只要带有 spect，核心动作都和「看」有关：retro 是向后，向后看就是回顾 retrospect；intro 是向内，向内看就是内省 introspect。",
                caption: "英语课不死背单词表，先抓词根画面感，再放回真题外刊。",
                board: ["今日主线：词根 spect 家族 + 外刊长难句精读", "到期生词 #E01：retrospect = retro(向后) + spect(看) → 回顾"],
                mode: "ask",
                expectedKeywords: ["看", "回顾", "往回看", "look", "回想"],
                sampleVoiceAnswers: ["spect 是看的意思，retrospect 是回顾、往回看", "向后看，也就是回顾过去"],
                rightResponse: "Exactly! spect 就是看，往回看就是回顾 in retrospect。记住这个画面，同族的十几个考研雅思核心词就全通了。",
                wrongResponse: "没关系，记住眼镜 spectacles 是用来「看」的，所以 spect 就是看。加上前缀 retro 向后，向后看就是「回顾」。"
            ),
            LessonStep(
                id: 1,
                phase: "外刊长难句拆解",
                speech: "现在看精读第一段：Why does re-reading textbook chapters create an illusion of competence, whereas active recall rewires neural pathways? 先找主干动词，你觉得 whereas 前后在对比哪两件事？",
                analogySpeech: "就像看别人健身视频觉得自己也会练了（这叫能力错觉），只有自己举起哑铃肌肉才会酸痛生长（这叫主动回忆重塑神经）。",
                prerequisiteTitle: "前置语法：whereas 的强转折对比结构",
                prerequisiteSpeech: "在学术英语里，whereas 就像天平的支点，专门用来把两个截然相反的机制放在一起对比：前半句是反面做法，后半句是正面机制。",
                caption: "长难句先抓逻辑支点（whereas），再切主谓宾，不逐词硬翻。",
                board: ["原句骨架拆解：", "  [主句] Re-reading creates an illusion of competence (重读制造能力错觉)", "  [对比支点] whereas (然而/反观)", "  [从句] active recall rewires neural pathways (主动回忆重塑神经通路)"],
                mode: "ask",
                expectedKeywords: ["重读", "主动回忆", "错觉", "对比", "recall", "神经"],
                sampleVoiceAnswers: ["对比反复重读制造的能力错觉，和主动回忆重塑神经通路", "前半句讲被动重读没用，后半句讲主动回忆有效"],
                rightResponse: "Spot on! 一眼就抓住了 whereas 两端的对比核心。阅读理解的出题点往往就藏在这个对比支点上。",
                wrongResponse: "先看 whereas 这个词，它代表前后打擂台：左边是 re-reading（反复重读制造错觉），右边是 active recall（主动回忆重塑大脑）。"
            ),
            LessonStep(
                id: 2,
                phase: "语音跟读与精翻",
                speech: "轮到你开口读或试着翻译短语 illusion of competence：为什么作者用 illusion 这个词形容「看懂了讲义」的感觉？",
                analogySpeech: "海市蜃楼和魔术幻觉都叫 illusion——书开着的时候觉得自己全懂，合上书却一句话讲不出来，这就是典型的能力幻觉。",
                prerequisiteTitle: "前置辨析：illusion (幻觉/错觉) vs delusion (妄想)",
                prerequisiteSpeech: "illusion 是感官或认知上的错觉，比如把「看着眼熟」误以为是「真正掌握」；外刊极爱用 an illusion of 加抽象名词。",
                caption: "结合「单词检测」与「英语文章阅读」模块，边读边用语音输出。",
                board: ["核心表达认领：", "  illusion of competence → 能力错觉 / 假性学会", "  conspicuous gap → 显眼的差距 (con + spic 看 → 一眼看穿)", "  in retrospect → 回顾往昔"],
                mode: "ask",
                expectedKeywords: ["错觉", "幻觉", "假", "以为会了", "眼熟"],
                sampleVoiceAnswers: ["因为只是看着眼熟，产生了自己已经掌握的能力错觉", "合上书就不会了，所以是能力幻觉"],
                rightResponse: "非常地道！不仅词义准，把背后「眼熟不等于会用」的逻辑也讲透了。已将这组核心词标记为掌握。",
                wrongResponse: "我们可以直接译成「能力错觉」：看着答案觉得全对，自己动手却写不出，这就是 illusion of competence。"
            ),
            LessonStep(
                id: 3,
                phase: "三句收尾",
                speech: "今天我们拿下了 spect 词根家族和 whereas 对比长难句。切到「单词检测」或「英语文章阅读」模块可以随时听发音和双语精读。下课！",
                analogySpeech: "语言不是背出来的，是像这样一问一答用出来的。",
                prerequisiteTitle: "复习钩子：3 天后听音拼写抽查",
                prerequisiteSpeech: "三天后开场我会直接念英文例句，看你能不能听音辨出 retrospect 和 conspicuous。",
                caption: "可随时在顶栏切换「单词检测」与「英语文章阅读」专项模块。",
                board: ["英语课收尾三句：", "  1. 掌握词根 spect (retrospect / conspicuous / perspective)", "  2. 拆解外刊对比长难句 (illusion of competence)", "  3. 3 天后听音辨义回访 #E01"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let vocab: [VocabCard] = [
            VocabCard(
                id: "v1",
                word: "retrospect",
                phonetic: "/ˈretrəspekt/",
                pos: "n.",
                meaning: "回顾，回想（常用于 in retrospect 回想起来）",
                rootNote: "retro- (向后) + spect (看) → 向后看 → 回顾",
                exampleEn: "In retrospect, simply re-reading notes was the least efficient way to study.",
                exampleZh: "回想起来，单纯重读笔记是效率最低的学习方式。",
                explainSpeech: "retrospect，重音在第一音节。retro 是向后，spect 是看，合起来就是回头看、回顾。最常考短语是 In retrospect。",
                quizPrompt: "请用语音回答：in retrospect 是什么意思？其中的词根 spect 代表什么动作？",
                expectedKeywords: ["回顾", "回想", "看", "向后"],
                mastered: false
            ),
            VocabCard(
                id: "v2",
                word: "conspicuous",
                phonetic: "/kənˈspɪkjuəs/",
                pos: "adj.",
                meaning: "显眼的，引人注目的，一目了然的",
                rootNote: "con- (共同/完全) + spic (看) + -uous → 大家一眼都能看到的 → 显眼的",
                exampleEn: "There is a conspicuous gap between passive recognition and active mastery.",
                exampleZh: "在被动眼熟与主动掌握之间，存在着一条显眼的鸿沟。",
                explainSpeech: "conspicuous，中间的 spic 就是 spect 的变体，代表看。所有人都能一眼看到，就是「显眼的、引人注目的」。",
                quizPrompt: "考考你：conspicuous 的中文意思是什么？它和哪个词根同源？",
                expectedKeywords: ["显眼", "明显", "注目", "看", "spect", "spic"],
                mastered: false
            ),
            VocabCard(
                id: "v3",
                word: "paradigm",
                phonetic: "/ˈpærədaɪm/",
                pos: "n.",
                meaning: "范式，典范，思维模式（尾字母 g 不发音）",
                rootNote: "para- (在旁边) + deiknynai (展示) → 摆在旁边作示范的模板 → 范式",
                exampleEn: "Socratic voice tutoring represents a paradigm shift in personalized education.",
                exampleZh: "苏格拉底式语音家教代表了个性化教育的一次范式转移。",
                explainSpeech: "注意发音 paradigm，字母 g 不发音，读作 para-dime。常考搭配 paradigm shift，意思是范式转移、底层模式的彻底改变。",
                quizPrompt: "paradigm shift 在学术文章里通常翻译为什么？注意哪个字母不发音？",
                expectedKeywords: ["范式", "模式", "转移", "g"],
                mastered: true
            ),
            VocabCard(
                id: "v4",
                word: "ubiquitous",
                phonetic: "/juːˈbɪkwɪtəs/",
                pos: "adj.",
                meaning: "无处不在的，普遍存在的",
                rootNote: "源自拉丁语 ubique (everywhere) → 随处可见的",
                exampleEn: "Although AI chatbots are ubiquitous, true one-on-one pedagogical pacing remains rare.",
                exampleZh: "尽管 AI 聊天机器人已无处不在，真正的一对一教学节奏依然罕见。",
                explainSpeech: "ubiquitous 读作 you-BIK-wi-tus，意思是无处不在的，相当于 everywhere 的高级学术替换词。",
                quizPrompt: "请说出 ubiquitous 的中文释义，它相当于哪个常见基础词？",
                expectedKeywords: ["无处不在", "普遍", "到处", "everywhere"],
                mastered: false
            )
        ]

        let passage = EnglishPassage(
            title: "Why Cramming Fails: The Neuroscience of Active Recall",
            sourceBadge: "Cognitive Science · 考研/雅思/托福精读双语篇",
            paragraphs: [
                EnglishParagraph(
                    id: "p1",
                    en: "Why does re-reading textbook chapters create an illusion of competence, whereas active recall rewires neural pathways? In retrospect, most students confuse fluency of recognition with depth of understanding.",
                    zh: "为什么反复重读教材章节会制造一种「能力错觉」，而主动回忆却能重塑神经通路？回想起来，大多数学生都把「识别的流利感」误当成了「理解的深度」。",
                    grammarNote: "【语法骨架】whereas 引导对比状语从句；confuse A with B（把 A 与 B 混淆）。",
                    highlightWords: ["illusion of competence", "active recall", "In retrospect"],
                    explainSpeech: "第一段开门见山：用 whereas 对比了被动重读和主动回忆。核心短语 confuse fluency of recognition with depth of understanding，意思是把看着眼熟当成了真懂。",
                    quizPrompt: "听完第一段：作者认为大多数学生把什么和「理解的深度」搞混了？",
                    expectedKeywords: ["眼熟", "识别", "流利", "fluency", "recognition", "错觉"]
                ),
                EnglishParagraph(
                    id: "p2",
                    en: "When a tutor pauses and asks you to articulate the causal chain in your own words, a conspicuous gap often emerges. That momentary struggle is precisely what triggers long-term memory consolidation.",
                    zh: "当老师停下来让你用自己的话阐述因果链时，一条显眼的差距往往就会浮现。而那一瞬间的绞尽脑汁，恰恰是触发长期记忆巩固的关键。",
                    grammarNote: "【语法骨架】When 引导时间状语从句；what triggers... 为名词性从句作表语，强调「正是那种费力的提取过程促成了记忆巩固」。",
                    highlightWords: ["articulate", "conspicuous gap", "consolidation"],
                    explainSpeech: "第二段解释了为什么老师要停下来追问你：当你努力组织语言回答时，大脑经历的 momentary struggle（短暂费力思考），正是触发长期记忆巩固的开关。",
                    quizPrompt: "根据第二段，真正触发长期记忆巩固（memory consolidation）的是什么过程？",
                    expectedKeywords: ["思考", "费力", "追问", "struggle", "回答", "自己说"]
                )
            ]
        )

        let knowledge = KnowledgeNode(
            id: "eng-root",
            title: "英语 · 词根记忆与外刊长难句系统",
            summary: "词根画面串记 + 逻辑连接词切分法",
            mastery: .needsReview,
            explainSpeech: "英语模块把单词和阅读打通：先在单词检测里攻克词根，立刻去外刊精读里看它在真题长难句里怎么用。",
            quizPrompt: "说说看：词根 spect 和逻辑词 whereas 分别帮我们解决了什么问题？",
            expectedKeywords: ["看", "对比", "词根", "长难句"],
            boardLines: ["英语知识导图：词根 + 语法骨架 + 语境输出"],
            children: [
                KnowledgeNode(
                    id: "eng-b1",
                    title: "词根 spect / spic (看)",
                    summary: "retrospect (回顾) / conspicuous (显眼的) / perspective (视角)",
                    mastery: .needsReview,
                    explainSpeech: "抓住 spect 等于 look，前缀决定看的方向：retro 向后看是回顾，con 大家一起看是显眼，per 穿透看是透视与视角。",
                    quizPrompt: "前缀 retro- 加上 spect 组成 retrospect，字面动作是什么？引申为什么意思？",
                    expectedKeywords: ["向后", "往回", "看", "回顾"],
                    boardLines: ["spect/spic 家族：", "  retrospect (向后看 → 回顾)", "  conspicuous (全都看见 → 显眼的)", "  perspective (看穿 → 视角/透视)"],
                    children: []
                ),
                KnowledgeNode(
                    id: "eng-b2",
                    title: "长难句对比支点 (whereas / while)",
                    summary: "利用正反对比直接推导出未知生词与作者态度",
                    mastery: .mastered,
                    explainSpeech: "遇到 whereas 不用慌，它前后的主干一定是反义对照关系，读懂半句就能推出另外半句。",
                    quizPrompt: "在外刊句中看到 whereas，它的前后两部分通常是什么逻辑关系？",
                    expectedKeywords: ["对比", "反", "转折"],
                    boardLines: ["长难句拆解法：", "  A (被动重读/错觉) whereas B (主动回忆/神经重塑)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "english-core",
            name: "英语 · 核心词根与外刊精读",
            category: .english,
            subtitle: "含「单词检测」与「英语文章阅读」专项模块 · 语音跟读与拆解",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "eq-1",
                    code: "生词 #E01",
                    scheduleBadge: "今天必清 · 听音辨义",
                    resolved: false,
                    question: "In retrospect, passive reading creates an illusion of competence. 句中 in retrospect 与 conspicuous 的词根核心含义是什么？",
                    gradingCriteria: "判分要点：spect/spic = 看 (look)；in retrospect = 回顾往昔；conspicuous = 显眼的。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "spect = 看；in retrospect 意为「回顾起来」", answerValue: "spect是看，回顾起来"),
                        WrongQuestionOption(letter: "B", text: "spect = 说；in retrospect 意为「反驳」", answerValue: "说，反驳"),
                        WrongQuestionOption(letter: "C", text: "spect = 听；in retrospect 意为「旁听」", answerValue: "听，旁听")
                    ]
                )
            ],
            article: ArticleContent(
                title: "为什么背了三遍单词表，进阅读还是看不懂？",
                badge: "外刊精读方法论",
                intro: "孤立背中文释义会产生「词表眼熟」，一旦进入长难句语境，大脑来不及完成二次转换。",
                sections: [
                    ArticleSectionItem(id: "es1", heading: "词根给画面，语境给温度", body: "记住 spect 是「看」，看到 retrospect 脑中直接浮现「回头望」的画面，配合外刊原句脱口而出，才是可提取的主动词汇。")
                ],
                takeaway: "每学一个词根，立刻在「英语文章阅读」模块里读一段含该词的真题段落。",
                boundaryNote: "点击顶栏「单词检测」或「英语文章阅读」即可体验英语专属工作台。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: vocab,
            englishPassage: passage,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "Cognitive-Science-Active-Recall.md", kind: "外刊", note: "双语对照精读语料"),
                ResourceItem(name: "高频拉丁词根谱系图.pdf", kind: "词根表", note: "spect / dict / port /良性循环")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立完成 whereas 长难句主干切分与 retrospect / conspicuous 语音辨义复述",
                tutorScaffoldedWork: "外刊语料筛选、音标切分与词根同源族谱梳理",
                verifiedByStudent: true
            )
        )
    }

    static func musicCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "听感唤醒",
                speech: "今天我们上流行乐理与视唱课。先不开书本，切到「乐理学习」点一下 C 大三和弦和 A 小三和弦：用耳朵听，哪一个像阳光照进窗户，哪一个像深夜独白？",
                analogySpeech: "大三和弦像晴天正午的暖光，明亮坚定；小三和弦像下雨天的街灯，温和带一点忧郁。",
                prerequisiteTitle: "前置乐理：什么是三和弦 (Triad) 与半音数",
                prerequisiteSpeech: "三个音按三度叠起来就叫三和弦：根音、三音、五音。决定它是明亮还是柔和的，全看中间那个「三音」离根音是 4 个半音（大三度）还是 3 个半音（小三度）。",
                caption: "先用耳朵听色彩差异，再记音程公式；点击右侧琴键或和弦可实时发声。",
                board: ["今日主线：大/小三和弦听感色彩 + 4/4 拍流行视唱练习", "大三和弦 (Major)：1 - 3 - 5 (大三度+小三度，明亮开阔)", "小三和弦 (Minor)：6 - 1 - 3 (小三度+大三度，柔和叙事)"],
                mode: "ask",
                expectedKeywords: ["大三", "明亮", "阳光", "小三", "忧郁", "柔和", "三音"],
                sampleVoiceAnswers: ["C大三和弦明亮像阳光，A小三和弦柔和带点忧郁", "决定色彩的是中间的三音，大三和弦明亮"],
                rightResponse: "耳朵很敏锐！音乐里最重要的不是死记谱号，而是先听出「大三明亮、小三柔和」的色彩反差，以及决定色彩的那个三音。",
                wrongResponse: "你可以点一下「乐理学习」里的试听按钮：C 大三和弦（1-3-5）明亮温暖，A 小三和弦（6-1-3）柔和叙事。"
            ),
            LessonStep(
                id: 1,
                phase: "2-5-1 黄金和弦进行",
                speech: "流行歌和爵士乐里最经典的套路叫「二五一进行」：Dm7 到 G7 再回到 Cmaj7。就像一个人出门远行（Dm7），在路口犹豫紧张（G7），最后推门回到温暖的家（Cmaj7）。你来说说：G7 属七和弦在这段故事里扮演什么角色？",
                analogySpeech: "G7 就像拉满的弓弦，悬在半空，听众的耳朵会本能地盼着它落回主和弦 C 这个「家」。",
                prerequisiteTitle: "前置乐理：导音（7/Si）向主音（1/Do）的倾向性",
                prerequisiteSpeech: "G7 里包含 7（Si）和 4（Fa），它们构成极不稳定的三全音，天生想要解决到 C 和弦的 1（Do）和 3（Mi）。",
                caption: "和声不是数学排列，而是「稳定 → 紧张 → 解决回家」的心理张力。",
                board: ["经典 II - V - I 和声叙事：", "  Dm7 (二级：准备出发，温和铺垫)", "  G7  (五级属七：拉满张力，极度渴望回家)", "  Cmaj7 (一级主和弦：推门到家，圆满解决)"],
                mode: "ask",
                expectedKeywords: ["紧张", "张力", "回家", "解决", "过渡", "拉满"],
                sampleVoiceAnswers: ["制造紧张感和张力，推动音乐回到主和弦的家", "像拉满的弓弦，等待解决回主音"],
                rightResponse: "太棒了！你已经听懂和声的呼吸了：有紧张才有释放，G7 就是那个制造悬念、把音乐推回家的引擎。",
                wrongResponse: "记住「出门—紧张—回家」三步：G7 属七和弦负责制造强烈的紧张感，推着旋律回到主和弦 C。"
            ),
            LessonStep(
                id: 2,
                phase: "视唱与换气练习",
                speech: "现在切到「歌曲练习」模块：开启 88 BPM 节拍器，看第一句简谱 3 5 6 | 5 - 3 2 | 1 - - -。注意第二小节末尾的 ∨ 换气记号，唱完体验一下「偷气不抢拍」。",
                analogySpeech: "换气就像蛙泳抬头吸气：快、轻、深，绝不能因为吸气把下一句的第一拍拖慢。",
                prerequisiteTitle: "前置技巧：腹式呼吸与乐句尾音偷气",
                prerequisiteSpeech: "换气点借用前一个长音末尾的四分之一拍快速吸气，保证下一句起拍精准踩在节拍器第一声重音上。",
                caption: "配合右侧内置合成节拍器与示范旋律，完成乐理到开口唱的闭环。",
                board: ["视唱练习曲（1=C 4/4，BPM=88）：", "  第一句：3  5  6  5  |  5  -  3  2  ∨ |  1  -  -  -  |", "  要点：长音保持稳定，∨ 处轻快换气，不拖慢下一小节强拍"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let theory = MusicTheoryContent(
            title: "和弦色彩实验室 · 五线谱与首调简谱对照",
            subtitle: "点击任意琴键或和弦卡片，本机合成器将实时演奏标准泛音音响",
            chords: [
                MusicChordItem(
                    id: "mc1",
                    name: "C 大三和弦 (C Major)",
                    notesLabel: "C4 - E4 - G4",
                    jianpu: "1 - 3 - 5 (Do - Mi - Sol)",
                    staffNote: "五线谱：下加一线(C4) + 第一线(E4) + 第二线(G4)",
                    colorTag: "明亮 · 晴朗 · 稳定主和弦",
                    frequencies: [261.63, 329.63, 392.00],
                    explainSpeech: "听，这是 C 大三和弦，由 Do Mi Sol 组成。根音到三音是大三度（4个半音），听起来像晴朗的正午一样明亮稳定。",
                    quizPrompt: "刚才听到的 C 大三和弦由哪三个简谱唱名组成？听感色彩是什么样的？",
                    expectedKeywords: ["1", "3", "5", "do", "mi", "sol", "明亮", "稳定"]
                ),
                MusicChordItem(
                    id: "mc2",
                    name: "A 小三和弦 (A Minor)",
                    notesLabel: "A3 - C4 - E4",
                    jianpu: "6̣ - 1 - 3 (La - Do - Mi)",
                    staffNote: "五线谱：下加二间(A3) + 下加一线(C4) + 第一线(E4)",
                    colorTag: "柔和 · 叙事 · 温暖微忧",
                    frequencies: [220.00, 261.63, 329.63],
                    explainSpeech: "这是 A 小三和弦，La Do Mi。因为根音 La 到三音 Do 只有 3 个半音（小三度），色彩一下子变得温柔、内敛，是抒情歌最爱的底色。",
                    quizPrompt: "A 小三和弦和 C 大三和弦相比，为什么听起来更柔和内敛？",
                    expectedKeywords: ["小三度", "3个半音", "三音", "la", "柔和"]
                ),
                MusicChordItem(
                    id: "mc3",
                    name: "G7 属七和弦 (G Dominant 7th)",
                    notesLabel: "G3 - B3 - D4 - F4",
                    jianpu: "5̣ - 7̣ - 2 - 4 (Sol - Si - Re - Fa)",
                    staffNote: "五线谱：含 Si(7) 与 Fa(4) 三全音张力音程",
                    colorTag: "紧张 · 悬念 · 渴望回主音",
                    frequencies: [196.00, 246.94, 293.66, 349.23],
                    explainSpeech: "听这个 G7 属七和弦，是不是有一种悬在半空、还没说完话的感觉？因为里面的 Si 和 Fa 互相挤压，迫切想要回到 C 大三和弦。",
                    quizPrompt: "在流行歌里，G7 属七和弦之后最自然想接回哪个和弦？为什么？",
                    expectedKeywords: ["C", "主和弦", "回家", "解决", "稳定"]
                ),
                MusicChordItem(
                    id: "mc4",
                    name: "Fmaj7 大七和弦 (F Major 7th)",
                    notesLabel: "F3 - A3 - C4 - E4",
                    jianpu: "4̣ - 6̣ - 1 - 3 (Fa - La - Do - Mi)",
                    staffNote: "五线谱：大三和弦叠加大七度，爵士/R&B 梦幻感",
                    colorTag: "梦幻 · 漂浮 · 都市爵士色彩",
                    frequencies: [174.61, 220.00, 261.63, 329.63],
                    explainSpeech: "这是 Fmaj7 大七和弦，在 Fa La Do 之上加了一个高音 Mi，听起来像晚霞和云朵一样飘逸浪漫。",
                    quizPrompt: "Fmaj7 大七和弦听起来是什么色彩？它在三和弦基础上多加了第几度音？",
                    expectedKeywords: ["七", "梦幻", "浪漫", "mi", "7"]
                )
            ]
        )

        let song = SongPracticeContent(
            title: "《晴天 · 流行视唱与换气练习曲》",
            keyAndMeter: "1 = C · 4/4 拍 · 抒情中速",
            defaultBPM: 88,
            phrases: [
                SongPhraseItem(
                    id: "sp1",
                    barRange: "第 1–2 小节（起承句）",
                    jianpu: "3   5   6   5   |   5   -   3   2   ∨ |",
                    lyrics: "故  事  的  小  |   黄  花  飘  落  ∨ |",
                    breathNote: "提示：第一音 Mi(3) 轻声切入；第二小节末 ∨ 符号处用半拍轻快腹式换气。",
                    melody: [
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 440.00, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.85),
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 293.66, duration: 0.45)
                    ],
                    explainSpeech: "第一句旋律从 Mi Sol La Sol 级进往上走，注意不要用嗓子硬挤高音 La，肩膀放松，在第二小节末尾 2 后面轻快换一口气。",
                    practicePrompt: "请跟着示范旋律哼唱或读谱第一句：注意第二小节末尾是在哪个音后面换气？"
                ),
                SongPhraseItem(
                    id: "sp2",
                    barRange: "第 3–4 小节（解决句）",
                    jianpu: "1   2   3   5   |   3   -   1   -   ||",
                    lyrics: "从  出  生  那  |   年  就  飘  着  ||",
                    breathNote: "提示：落回主音 Do(1) 时气息托住，保持共鸣位置不掉下来。",
                    melody: [
                        MelodyNoteCodable(freq: 261.63, duration: 0.45),
                        MelodyNoteCodable(freq: 293.66, duration: 0.45),
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 329.63, duration: 0.85),
                        MelodyNoteCodable(freq: 261.63, duration: 0.95)
                    ],
                    explainSpeech: "第二句 Do Re Mi Sol 再落回 Mi Do，最后落在主音 Do 上，有一种叙事落地、回到家的安定感。",
                    practicePrompt: "唱完第二句：最后一个音落在哪个唱名上？给你什么样的稳定感？"
                )
            ]
        )

        let knowledge = KnowledgeNode(
            id: "music-root",
            title: "流行乐理与视唱练耳核心图谱",
            summary: "音程听感色彩 → 2-5-1 和声进行 → 视唱节奏与气息控制",
            mastery: .needsReview,
            explainSpeech: "学音乐不能只看纸面符号：每一个节点都绑定了本机合成器音响，边听边建立耳朵的记忆。",
            quizPrompt: "决定一个三和弦是明亮（大三）还是柔和（小三）的关键音是第几度音？",
            expectedKeywords: ["三音", "三度", "中间"],
            boardLines: ["音乐知识树：和弦听辨 + 简谱五线谱映射 + 视唱呼吸"],
            children: [
                KnowledgeNode(
                    id: "music-b1",
                    title: "大三和弦 vs 小三和弦",
                    summary: "根音到三音：4半音（大三度明亮） vs 3半音（小三度柔和）",
                    mastery: .mastered,
                    explainSpeech: "大三和弦 1-3-5 明亮温暖，小三和弦 6-1-3 柔和叙事，核心差异就在三音的高低差了半个音。",
                    quizPrompt: "C 大三和弦的三个音名和唱名分别是什么？",
                    expectedKeywords: ["C", "E", "G", "1", "3", "5", "do", "mi", "sol"],
                    boardLines: ["C Major: C4-E4-G4 (1-3-5)", "A Minor: A3-C4-E4 (6-1-3)"],
                    children: []
                ),
                KnowledgeNode(
                    id: "music-b2",
                    title: "II - V - I 和声张力与解决",
                    summary: "Dm7(铺垫) → G7(三全音紧张) → Cmaj7(解决回家)",
                    mastery: .needsReview,
                    explainSpeech: "二级准备、五级拉满张力、一级回家，这是现代流行与爵士和声的基石。",
                    quizPrompt: "在 Dm7 - G7 - Cmaj7 进行中，哪一个和弦负责提供最强的不稳定张力？",
                    expectedKeywords: ["G7", "五级", "属七"],
                    boardLines: ["II-V-I 进行：Dm7 → G7 → Cmaj7"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "music-theory",
            name: "音乐 · 流行乐理与视唱练耳",
            category: .music,
            subtitle: "含「乐理学习(12键合成器)」与「歌曲练习(节拍器+视唱)」专项模块",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "mq-1",
                    code: "听辨 #M01",
                    scheduleBadge: "今天必清 · 耳朵验真",
                    resolved: false,
                    question: "为什么 G7 属七和弦听起来总想往 C 大三和弦走？其中哪两个音构成了不稳定的三全音？",
                    gradingCriteria: "判分要点：G7 中的 Si(7) 与 Fa(4) 构成三全音，Si 倾向于上行半音到 Do(1)，Fa 倾向于下行半音到 Mi(3)。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "7(Si) 与 4(Fa) 构成三全音，强烈倾向解决到 1(Do) 与 3(Mi)", answerValue: "Si和Fa构成三全音，倾向解决到Do和Mi"),
                        WrongQuestionOption(letter: "B", text: "因为音量更大，所以听起来紧张", answerValue: "音量更大")
                    ]
                )
            ],
            article: ArticleContent(
                title: "为什么学乐理一定要「耳朵先于公式」",
                badge: "音乐私教笔记",
                intro: "很多人数了半天音程半音数，听到一首歌还是分不清大小调。真正的乐理是给耳朵已经听到的色彩起名字。",
                sections: [
                    ArticleSectionItem(id: "ms1", heading: "把和弦当成有性格的人物", body: "大三和弦是开朗的主角，小三和弦是细腻的倾诉者，属七和弦是制造悬念的推手。先在键盘上弹响它们，记住声音的表情。")
                ],
                takeaway: "切到「乐理学习」弹一弹 12 键钢琴，再切到「歌曲练习」打开节拍器唱两句。",
                boundaryNote: "本机已内置纯正弦泛音与包络音频合成器，无需外接音源即可试听全部和弦与旋律。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: theory,
            songPractice: song,
            resources: [
                ResourceItem(name: "流行和声II-V-I听辨谱例.md", kind: "乐理谱例", note: "五线谱与简谱双对照"),
                ResourceItem(name: "视唱练耳-呼吸与切分训练.md", kind: "练习曲", note: "4/4 拍 88 BPM 标准节拍")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "完成大小三和弦听感辨析、II-V-I 张力回答与 88 BPM 两小节换气视唱",
                tutorScaffoldedWork: "本机 24kHz 泛音和弦合成器、节拍器与示范旋律编排",
                verifiedByStudent: true
            )
        )
    }

    static func scienceCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清数学/物理错题",
                speech: "今天我们看理科核心易错点：导数等于零的点，一定是极值点吗？先别背定义，想想三次函数 y 等于 x 的三次方，在 x 等于 0 处发生了什么？",
                analogySpeech: "就像爬山走到半山腰一块平地歇了一脚，接着继续往上爬——虽然那块平地坡度是 0，但它既不是山顶也不是山谷！",
                prerequisiteTitle: "前置概念：驻点（f'(x0)=0）与极值点的充要条件",
                prerequisiteSpeech: "导数为 0 只代表切线水平（叫驻点）；只有当导数在该点左右两侧「变号」（一正一负，即先升后降或先降后升）时，它才是真正的山顶或山谷（极值点）。",
                caption: "用「半山腰歇脚平台」具象化三次函数驻点，彻底告别死背充要条件。",
                board: ["理科错题 #S01：f'(x0) = 0 是极值点的什么条件？", "反例验证：f(x) = x³  →  f'(x) = 3x²", "  在 x = 0 处：f'(0) = 0（切线水平）", "  但左右两侧 f'(x) ≥ 0 恒成立（未变号，单调递增）", "结论：必要不充分条件！必须检验左右导数是否变号。"],
                mode: "ask",
                expectedKeywords: ["不一定", "变号", "x的三次方", "平地", "必要不充分", "正负"],
                sampleVoiceAnswers: ["不一定，必须导数在左右两侧一正一负变号才是极值点", "比如 x 的三次方在 0 处导数为 0，但一直在上升，不是极值点"],
                rightResponse: "非常漂亮！你不仅答出了「不一定」，还把左右导数变号和三次函数的反例讲出来了，这道压轴小题再也不会掉坑了。",
                wrongResponse: "想想刚刚说的「半山腰平地」：f(x)=x³ 在 0 处切线虽然平了，但左边在爬坡、右边还在爬坡，导数没变号，所以不是极值点。"
            ),
            LessonStep(
                id: 1,
                phase: "物理临界状态建模",
                speech: "再看一道物理斜面模型：木块放在倾角为 θ 的斜面上刚好不下滑。如果把倾角慢慢调小，木块受到的静摩擦力是变大还是变小？先预测！",
                analogySpeech: "坡越陡，木块越想往下溜，摩擦力就得拼命拉住它；如果把木板彻底放平（θ=0），它根本不想滑，摩擦力就变成 0 了！",
                prerequisiteTitle: "前置区别：静摩擦力 vs 滑动摩擦力公式",
                prerequisiteSpeech: "千万别一看到摩擦力就套 μmg cosθ！那是滑动摩擦力。木块静止时是静摩擦力，大小等于重力沿斜面的下滑分力 mg sinθ。",
                caption: "用极限法（放平 θ→0）一秒验真，克制乱套滑动摩擦公式的冲动。",
                board: ["斜面静摩擦受力分析（静止状态）：", "  下滑分力：F_down = mg · sinθ", "  静摩擦力：f_static = mg · sinθ（二力平衡，非 μN！）", "  当 θ 减小时 → sinθ 减小 → 静摩擦力 f 减小 ✅", "  极限检验：θ = 0° 时，f = 0，完全吻合直觉！"],
                mode: "ask",
                expectedKeywords: ["变小", "减小", "sin", "平衡", "静摩擦"],
                sampleVoiceAnswers: ["变小，因为静止时静摩擦力等于 mg sinθ，倾角变小下滑力就变小", "放平的时候摩擦力是 0，所以肯定变小"],
                rightResponse: "满分思维！先判断「静止用平衡、滑动才用 μN」，再用 θ 趋近于 0 的极限法验算，理综选择题三秒就能锁定。",
                wrongResponse: "注意木块还「静止」在斜面上，不能套 μmg cosθ，要用二力平衡 f = mg sinθ，所以角度变小，静摩擦力一定变小。"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们用反例法和极限法打通了导数变号与静摩擦平衡。所有推导过程已同步到「板书 / 终端」和「知识点梳理」。下课！",
                analogySpeech: "数学抓反例，物理抓极限状态，这就是理科开窍的两把钥匙。",
                prerequisiteTitle: "下节预告：含参导数分类讨论与传送带摩擦力突变",
                prerequisiteSpeech: "下次我们看当木块放上传送带、速度相等的那一瞬间，摩擦力是怎么从滑动摩擦突变成静摩擦的。",
                caption: "理科学习核心：反例证伪 + 极限状态检验。",
                board: ["理科收尾三句：", "  1. 导数极值必看左右符号是否改变（x³ 反例）", "  2. 静摩擦力由平衡方程决定（f = mg sinθ）", "  3. 下次接：传送带共速瞬间的摩擦力突变"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "sci-root",
            title: "理科 · 导数极值与力学临界建模",
            summary: "数学反例证伪法 + 物理状态平衡与极限检验法",
            mastery: .needsReview,
            explainSpeech: "理科最怕盲目套公式。这棵知识树帮你建立「先看前提状态、再用反例或极限值验算」的思维习惯。",
            quizPrompt: "总结一下：判断静摩擦力和判断导数极值时，最容易犯的套公式错误分别是什么？",
            expectedKeywords: ["变号", "静摩擦", "平衡", "滑动"],
            boardLines: ["理科思维导图：导数极值充要条件 + 斜面力学平衡"],
            children: [
                KnowledgeNode(
                    id: "sci-b1",
                    title: "导数驻点 vs 极值点",
                    summary: "f'(x0)=0 且左右导数异号 ⇔ 可导函数极值点",
                    mastery: .mastered,
                    explainSpeech: "记住 y=x³ 在 x=0 处的图像，切线虽然水平但两侧导数都大于零，是驻点但不是极值点。",
                    quizPrompt: "为什么 f'(x0)=0 只是可导函数取得极值的必要不充分条件？请举一个反例。",
                    expectedKeywords: ["x的三次方", "变号", "同号"],
                    boardLines: ["反例：f(x) = x³, f'(0) = 0 但无极值"],
                    children: []
                ),
                KnowledgeNode(
                    id: "sci-b2",
                    title: "静摩擦力与极限分析法",
                    summary: "静止先列平衡方程 f = mg sinθ，勿套 μmg cosθ",
                    mastery: .needsReview,
                    explainSpeech: "算摩擦力第一步永远是问自己：物体动没动？没动就是静摩擦，必须用力的平衡来求。",
                    quizPrompt: "木块静止在斜面上，倾角 θ 略微减小时，支持力 N 和静摩擦力 f 分别怎么变？",
                    expectedKeywords: ["摩擦力变小", "支持力变大", "sin", "cos"],
                    boardLines: ["静止斜面：f = mg sinθ (随θ减小而减小), N = mg cosθ (随θ减小而增大)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "science-stem",
            name: "理科 · 导数极值与力学建模",
            category: .science,
            subtitle: "数学/物理/化生通用推导板书 · 反例证伪与极限状态分析",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "sq-1",
                    code: "错题 #S01",
                    scheduleBadge: "今天必清 · 概念辨析",
                    resolved: false,
                    question: "可导函数在某点导数为 0（f'(x0)=0）是该点为极值点的什么条件？斜面静止木块倾角减小时静摩擦力如何变化？",
                    gradingCriteria: "判分要点：① 必要不充分条件（需左右导数变号，反例 y=x³） ② 静摩擦力 f=mg sinθ 随倾角减小而减小。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "必要不充分条件（需变号）；静摩擦力变小（f = mg sinθ）", answerValue: "必要不充分条件，必须变号，静摩擦力变小"),
                        WrongQuestionOption(letter: "B", text: "充要条件；静摩擦力按 μmg cosθ 变大", answerValue: "充要条件，变大")
                    ]
                )
            ],
            article: ArticleContent(
                title: "理科高分的核心秘密：先定状态，再写方程",
                badge: "数理思维方法论",
                intro: "90% 的理科错题不是算错数，而是在条件还不满足的时候机械套用了熟记的公式。",
                sections: [
                    ArticleSectionItem(id: "ss1", heading: "数学找极端反例，物理做极限推演", body: "当你在考场上犹豫不决时，把函数换成 y=x³，把斜面倾角推到 0 度或 90 度，错误选项往往一秒钟就会自我暴露。")
                ],
                takeaway: "每记一个定理，必须在「知识点梳理」里绑定一个反例。",
                boundaryNote: "可在「＋ 新建自定义学科」中继续创建物理、化学、生物、地理等任意专题。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "高考与竞赛导数压轴反例集.md", kind: "数学讲义", note: "极值点/拐点/零点全梳理"),
                ResourceItem(name: "牛顿力学斜面与传送带临界模型.pdf", kind: "物理专题", note: "受力分析六步法")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立举出 y=x³ 驻点反例并推导斜面静摩擦力 f = mg sinθ 随角度变化趋势",
                tutorScaffoldedWork: "临界状态对比板书与极限法验证框架",
                verifiedByStudent: true
            )
        )
    }

    static func humanitiesCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "案例引入",
                speech: "今天我们看文科与法学经典模型：《民法典》第 311 条「善意取得」。张三把借来的相机，以市场价卖给了不知情的李四，并当场把相机交给了李四。请问原主人王五还能向李四要回相机吗？",
                analogySpeech: "想一想交易安全：如果李四按正常市价买东西、东西也拿到手了，还要天天担心卖家的东西是不是借来的，那全社会谁还敢买二手物品？",
                prerequisiteTitle: "前置法理：无权处分与物权变动的区分原则",
                prerequisiteSpeech: "张三没资格卖王五的相机，这叫「无权处分」；但买卖合同本身有效，至于李四能不能拿到所有权，就看满不满足善意取得四大要件。",
                caption: "用「王五借机 → 张三偷卖 → 李四不知情买下」具象化民法典第 311 条。",
                board: ["民法典第 311 条 · 善意取得案情时间线：", "  1. 王五（所有权人）将相机借给张三（占有人）", "  2. 张三无权处分，以合理市价卖给不知情的李四", "  3. 相机已当场交付给李四", "问题：李四是否取得相机所有权？王五该找谁索赔？"],
                mode: "ask",
                expectedKeywords: ["不能", "李四取得", "善意取得", "找张三", "赔偿"],
                sampleVoiceAnswers: ["王五不能向李四要回相机，李四善意取得了所有权，王五只能找张三索赔", "不能要回，因为满足善意、合理价格和已交付"],
                rightResponse: "完全正确！李四依法取得相机所有权，原权利人王五只能向无权处分人张三请求损害赔偿。这就是保护交易安全的善意取得制度。",
                wrongResponse: "记住民法典保护正常交易秩序：只要李四不知情（善意）、付了合理市价、且已经拿到了相机（完成交付），李四就取得了所有权，王五只能找张三赔偿。"
            ),
            LessonStep(
                id: 1,
                phase: "变式追问（占有改定陷阱）",
                speech: "现在老师改一个条件：李四付了钱，但张三说「相机我先替你保管三天」，李四答应了（这叫占有改定，相机还在张三手里）。此时王五还能把相机要回来吗？",
                analogySpeech: "东西根本没挪窝，还攥在骗子张三手里，法律天平这时候还会偏袒还没拿到实物的李四吗？",
                prerequisiteTitle: "前置考点：动产观念交付中的「占有改定」不适用善意取得",
                prerequisiteSpeech: "最高法司法解释明确规定：动产善意取得要求受让人真正取得直接占有或指示交付，单纯签个协议让原占有人继续保管（占有改定），不发生善意取得！",
                caption: "文科与法考的核心不是死背法条，而是抓住「改变一个事实要件后结论如何翻转」。",
                board: ["核心要件边界验证（法考高频陷阱）：", "  善意取得四要件：① 无权处分 ② 受让人善意 ③ 合理价格 ④ 已登记/已交付", "  ⚠️ 变式：若采用「占有改定」（相机仍由张三保管）", "  结论翻转：未完成物理现实交付 → 李四不构成善意取得 → 王五可取回相机 ✅"],
                mode: "ask",
                expectedKeywords: ["能", "可以要回", "占有改定", "没交付", "还在张三"],
                sampleVoiceAnswers: ["能要回来，因为占有改定不算完成善意取得的交付", "相机还在张三手里，李四不能善意取得，王五可以要回"],
                rightResponse: "太精准了！「占有改定不适用动产善意取得」是法考和民法学的黄金考点，你一下就把要件边界捏住了。",
                wrongResponse: "注意这次相机还在张三手里（占有改定），没有真正交到李四手上，所以善意取得的「已交付」要件不满足，王五可以把相机要回来！"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们用相机案把善意取得四要件和占有改定例外彻底讲透了。切到「知识点梳理」可以随时抽查四要件。下课！",
                analogySpeech: "学法律、历史、政治都一样：先画人物关系图，再抠要件边界。",
                prerequisiteTitle: "延伸思考：遗失物与盗赃物能否善意取得？",
                prerequisiteSpeech: "根据民法典 312 条，遗失物原则上不适用善意取得，权利人自知道受让人之日起二年内有权追回。",
                caption: "文科学习利器：案例人物时间线 + 要件拆解 + 变式对比。",
                board: ["文科/法学收尾三句：", "  1. 善意取得四要件：无权处分 + 善意 + 合理对价 + 完成公示(交付/登记)", "  2. 动产「占有改定」不构成善意取得", "  3. 下次接：遗失物与盗赃物的排除规则（民法典第 312 条）"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "hum-root",
            title: "民法典第 311 条 · 善意取得制度体系",
            summary: "基本当事人三角关系 → 构成四要件 → 占有改定与盗赃物例外",
            mastery: .needsReview,
            explainSpeech: "文科知识点最适合用思维导图梳理要件：主干是制度目的（保护交易安全），分支是四个缺一不可的构成要件和两个法定例外。",
            quizPrompt: "请按顺序说出善意取得的四个核心构成要件。",
            expectedKeywords: ["无权处分", "善意", "合理价格", "交付", "登记"],
            boardLines: ["民法典 311 条导图：四要件 + 占有改定例外 + 法律效果"],
            children: [
                KnowledgeNode(
                    id: "hum-b1",
                    title: "善意取得四大构成要件",
                    summary: "无权处分 + 受让人善意 + 合理价格转让 + 不动产已登记/动产已交付",
                    mastery: .mastered,
                    explainSpeech: "四个要件就像四条桌腿，少一条桌子就塌：比如赠与（无合理价格）不能善意取得；明知对方没权卖（恶意）也不能善意取得。",
                    quizPrompt: "如果张三把借来的相机「免费赠送」给不知情的李四，李四能善意取得吗？为什么？",
                    expectedKeywords: ["不能", "合理价格", "免费", "赠与"],
                    boardLines: ["要件检验：免费赠与 → 不满足「以合理的价格转让」 → 不构成善意取得"],
                    children: []
                ),
                KnowledgeNode(
                    id: "hum-b2",
                    title: "交付例外：占有改定排除规则",
                    summary: "物权编解释一第 18 条：占有改定不满足善意取得之交付要件",
                    mastery: .needsReview,
                    explainSpeech: "因为占有改定下动产依然留在无权处分人手里，没有产生足以令第三人信赖的占有转移外观。",
                    quizPrompt: "为什么四种观念交付（简易交付、指示交付、占有改定）里，唯独占有改定不能发生善意取得？",
                    expectedKeywords: ["还在", "原占有人", "外观", "没转移"],
                    boardLines: ["观念交付对比：简易交付(✅) / 指示交付(✅) / 占有改定(❌ 实物未脱离无权处分人)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "humanities-law",
            name: "文科 · 民法典善意取得与案例精析",
            category: .humanities,
            subtitle: "适用法学/历史/政治/语文/艺术等人文社科 · 案例要件剖析与变式追问",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "hq-1",
                    code: "错题 #L01",
                    scheduleBadge: "今天必清 · 要件变式",
                    resolved: false,
                    question: "无权处分人将借来的动产以市价卖给不知情的买受人，双方约定由出卖人继续代为保管三天（占有改定），买受人是否取得所有权？",
                    gradingCriteria: "判分要点：否。动产善意取得要求现实交付、简易交付或指示交付，占有改定不发生善意取得效力。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "不取得所有权；占有改定不满足动产善意取得的交付要件", answerValue: "不取得，占有改定不满足善意取得交付要件"),
                        WrongQuestionOption(letter: "B", text: "取得所有权；因为已经支付了合理价格且买受人不知情", answerValue: "取得所有权")
                    ]
                )
            ],
            article: ArticleContent(
                title: "人文社科与法学怎么学才不靠死记硬背？",
                badge: "案例要件法",
                intro: "无论是法条、历史事件还是政治哲学原理，本质都是为了解决某一个具体的人类社会冲突。",
                sections: [
                    ArticleSectionItem(id: "hs1", heading: "把抽象条文还原为三方利益博弈", body: "在善意取得里，原所有权人代表「静的安全（财产归属）」，不知情买受人代表「动的安全（交易秩序）」。法律要求买受人必须付合理市价且拿到实物，才把天平倾向交易安全。")
                ],
                takeaway: "每学一条规则，自己动手改一个案件事实（如改成免费赠与、改成占有改定），看结论怎么变。",
                boundaryNote: "可在「＋ 新建自定义学科」中创建历史、政治、地理、语文古诗文、美术鉴赏等任意课程。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "民法典物权编-第311条善意取得精析.md", kind: "法条讲义", note: "含物权编司法解释一对照"),
                ResourceItem(name: "主观题三角人物关系图谱.md", kind: "案例库", note: "无权处分 vs 无权代理对比")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立完成相机案基础定性与「占有改定」变式下所有权归属翻转推导",
                tutorScaffoldedWork: "民法典 311 条及司法解释第 18 条要件比对板书",
                verifiedByStudent: true
            )
        )
    }

    static func makeCustomCourse(name: String, category: SubjectCategory, topic: String, keyPointsRaw: String) -> SubjectCourse {
        let points = keyPointsRaw
            .components(separatedBy: CharacterSet(charactersIn: "\n,，;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let effectivePoints = points.isEmpty ? ["\(topic) 的核心概念与产生背景", "\(topic) 的关键判断标准与常见误区", "\(topic) 的实例推演与综合应用"] : points

        let childNodes: [KnowledgeNode] = effectivePoints.enumerated().map { idx, pt in
            KnowledgeNode(
                id: UUID().uuidString,
                title: pt,
                summary: "\(name) 核心考点 #\(idx + 1) · 支持点击开讲与语音抽查",
                mastery: idx == 0 ? .needsReview : .unlearned,
                explainSpeech: "我们来精讲「\(pt)」。先不背死定义，想想在实际场景里，它是为了解决什么问题而出现的，它的核心因果链是什么。",
                quizPrompt: "考考你关于「\(pt)」：你能用自己的话讲讲它的核心判断要点或举一个具体例子吗？",
                expectedKeywords: [String(pt.prefix(2)), "因为", "核心", "例子", "是"],
                boardLines: ["专题：\(name)", "当前考点：\(pt)", "方法：先讲具体场景 → 再立判分要点 → 开口复述验证"],
                children: []
            )
        }

        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "明确主线",
                speech: "欢迎来到《\(name)》一对一课堂。今天我们只围绕「\(topic)」走通一条主线，先把第一个核心点「\(effectivePoints[0])」彻底吃透。",
                analogySpeech: "学《\(name)》最忌讳一上来就背大段术语，我们先把它还原成你熟悉的生活场景。",
                prerequisiteTitle: "前置脉络：为什么要学 \(topic)",
                prerequisiteSpeech: "掌握 \(topic) 的关键是分清它的前提条件与核心结论，知道它在整个《\(name)》知识体系里的坐标。",
                caption: "自定义课程已自动接入苏格拉底教学状态机与知识图谱。",
                board: ["课程：\(name)", "今日主线：\(topic)", "包含考点：\(effectivePoints.joined(separator: " / "))"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 1,
                phase: "互动提问",
                speech: "现在把话筒交给你：针对「\(effectivePoints[0])」，你目前的理解是什么？哪怕只说出一个关键词或一个直觉印象都可以。",
                analogySpeech: "不用追求标准教科书表述，就像给同桌讲题一样，用大白话说出你的第一反应。",
                prerequisiteTitle: "提示要点：抓关键词与因果链",
                prerequisiteSpeech: "回答时可以先说它是什么，再说它会导致什么结果。",
                caption: "默认使用语音直接回答；也可点击下方模拟语音气泡。",
                board: ["互动抽查：\(effectivePoints[0])", "判分标准：能用自己的话阐述核心概念或举出一例"],
                mode: "ask",
                expectedKeywords: [String(effectivePoints[0].prefix(2)), "是", "因为", "核心", "可以"],
                sampleVoiceAnswers: ["我认为 \(effectivePoints[0]) 的核心在于理解它的前提条件和因果关系", "可以通过具体例子来推导 \(effectivePoints[0])"],
                rightResponse: "说得很有条理！你已经抓住了「\(effectivePoints[0])」的主干。我们顺着这个思路往深处推一步。",
                wrongResponse: "没关系，我们先记住「\(effectivePoints[0])」的核心作用，等会儿切到「知识点梳理」导图里还可以单点反复练。"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们搭建了《\(name) · \(topic)》的知识导图。你可以随时导入本地讲义扩充导图节点，或点击任意节点让我单点抽查。下课！",
                analogySpeech: "把厚书读薄画成图，再把薄图讲厚变成你自己的话。",
                prerequisiteTitle: "后续计划：1/3/7 天间隔回访",
                prerequisiteSpeech: "今天标记为待清的节点已自动进入错题队列，明天开场我们会优先回访。",
                caption: "支持在「学习资料」中继续导入本地文档扩充本课导图。",
                board: ["收尾三句：", "  1. 已建立《\(name)》可视化知识导图（共 \(childNodes.count) 个核心分支）", "  2. 点击「知识点梳理」任意节点可单点开讲或语音抽查", "  3. 支持一键导出课程包 (.tutorcourse.json) 或学习报告 (.md)"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        return SubjectCourse(
            id: "custom-\(UUID().uuidString.prefix(8))",
            name: name,
            category: category,
            subtitle: "自定义一对一课程 · \(topic)",
            speechLocale: category == .english ? "en-US" : "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: UUID().uuidString,
                    code: "考点 #01",
                    scheduleBadge: "今天必清",
                    resolved: false,
                    question: "在《\(name)》中，关于「\(effectivePoints[0])」的核心判断依据与常见误区是什么？",
                    gradingCriteria: "能结合具体场景说出因果关系，区分前提条件与结论。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "结合具体场景推导因果链，明确前提条件与适用边界", answerValue: "结合具体场景推导因果链，明确前提条件"),
                        WrongQuestionOption(letter: "B", text: "仅死记硬背表面定义，忽略边界条件", answerValue: "仅死记定义")
                    ]
                )
            ],
            article: ArticleContent(
                title: "《\(name)》核心讲义：\(topic)",
                badge: "结构化精讲",
                intro: "本讲义根据你的学习主题「\(topic)」自动生成，配合右侧「知识点梳理」导图与语音抽查使用。",
                sections: effectivePoints.enumerated().map { idx, pt in
                    ArticleSectionItem(id: "cs-\(idx)", heading: "核心要点 \(idx + 1)：\(pt)", body: "在学习「\(pt)」时，先建立直观类比模型，再通过具体题目或实验证据核对预测，避免落入只看懂字面意思的「能力错觉」。")
                },
                takeaway: "导入本地 Markdown、TXT、代码或 PDF 资料后，系统会自动将新知识点挂载到本课思维导图。",
                boundaryNote: "可在顶栏点击「＋ 模块」自由开启单词检测、乐理实验室、终端板书等任意专项模块。"
            ),
            knowledgeRoot: KnowledgeNode(
                id: UUID().uuidString,
                title: "\(name) · \(topic)",
                summary: "包含 \(childNodes.count) 个核心分支节点 · 点击任意节点可开讲或语音抽查",
                mastery: .needsReview,
                explainSpeech: "这是为《\(name)》生成的知识导图，主干是「\(topic)」，下面拆分为 \(childNodes.count) 个核心考点。",
                quizPrompt: "看着这张导图，你能先说出《\(name)》这节课的几个主要分支吗？",
                expectedKeywords: [String(topic.prefix(2))],
                boardLines: ["知识导图主干：\(name) · \(topic)"],
                children: childNodes
            ),
            vocabItems: category == .english ? BuiltInCourses.englishCourse().vocabItems : [],
            englishPassage: category == .english ? BuiltInCourses.englishCourse().englishPassage : nil,
            musicTheory: category == .music ? BuiltInCourses.musicCourse().musicTheory : nil,
            songPractice: category == .music ? BuiltInCourses.musicCourse().songPractice : nil,
            resources: [
                ResourceItem(name: "\(name)-核心大纲.md", kind: "大纲", note: "自动生成 · 已同步至知识导图")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "自主创建《\(name)》课程结构并完成核心考点语音复述",
                tutorScaffoldedWork: "苏格拉底状态机编排与思维导图自动生成",
                verifiedByStudent: true
            )
        )
    }
}

// MARK: - Platform State Persistence

struct PersistedPlatformState: Codable {
    var selectedCourseID: String
    var voiceReplyMode: VoiceReplyMode
    var enabledModulesByCourse: [String: [LearningModule]]
    var customCourses: [SubjectCourse]
}

enum PlatformStateStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/platform-state.json")
    }

    static func load() -> PersistedPlatformState? {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(PersistedPlatformState.self, from: data) else {
            return nil
        }
        return state
    }

    static func save(_ state: PersistedPlatformState) {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Teacher Brain & Universal Learning Controller

final class Teacher: NSObject, ObservableObject {
    @Published var courses: [SubjectCourse] = []
    @Published var currentCourseIndex: Int = 0
    @Published var enabledModulesByCourse: [String: [LearningModule]] = [:]
    @Published var activeModule: LearningModule = .current

    @Published var stepIndex = 0
    @Published var started = false
    @Published var stateText = "准备就绪 · 点 ▶ 开始一对一语音课"
    @Published var caption = "老师会先清一道到期错题，讲一小段，然后停下来听你用语音回答。"
    @Published var spokenText = ""
    @Published var currentBoard: [String] = []
    @Published var status: OrbStatus = .idle
    @Published var pulse: CGFloat = 0

    // Voice-first reply controls
    @Published var voiceReplyMode: VoiceReplyMode = .autoHandsFree
    @Published var showTypingFallback: Bool = false
    @Published var answerText = ""
    @Published var awaiting = false
    @Published var showingPrerequisiteCard = false

    // Selected items in specialized modules
    @Published var selectedNodeID: String = ""
    @Published var activeNodeQuizID: String? = nil
    @Published var customExpectedKeywords: [String] = []
    @Published var customRightResponse: String = ""
    @Published var customWrongResponse: String = ""
    @Published var customSampleAnswers: [String] = []
    @Published var bilingualMode: Bool = true

    // Sheets & popovers
    @Published var showingModulePicker = false
    @Published var showingNewCourseSheet = false
    @Published var showingVoiceSettings = false
    @Published var showingCourseSetup = false

    // Material-first flow: no lesson content loads before the user picks materials & a start point
    var materialsByCourse: [String: [PreparedCourseMaterial]] = [:]
    @Published var courseMaterials: [PreparedCourseMaterial] = []
    @Published var selectedChapterIndex = 0
    @Published var selectedSectionIndex = 0
    @Published var startFromBeginning = true

    var isCourseReady: Bool { !courseMaterials.isEmpty }
    var materialChapters: [PreparedChapter] { courseMaterials.flatMap { $0.chapters } }

    @Published var toast = ""
    @Published var voiceSettings = VoiceSettingsStore.load()
    @Published var voiceBusy = false
    @Published var voiceError = ""

    let speechInput = SpeechInputManager()
    let musicSynth = MusicSynthPlayer.shared

    private let breezeVoice = BreezeVoice()
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var tick: CGFloat = 0
    private var finishWork: DispatchWorkItem?

    var currentCourse: SubjectCourse {
        get { courses[min(max(0, currentCourseIndex), max(0, courses.count - 1))] }
        set {
            guard courses.indices.contains(currentCourseIndex) else { return }
            courses[currentCourseIndex] = newValue
            persistState()
        }
    }

    var currentSteps: [LessonStep] { currentCourse.steps }
    var current: LessonStep {
        let steps = currentSteps
        guard !steps.isEmpty else {
            return LessonStep(id: 0, phase: "准备", speech: "", analogySpeech: "", prerequisiteTitle: "", prerequisiteSpeech: "", caption: "", board: [], mode: "speak", expectedKeywords: [], sampleVoiceAnswers: [], rightResponse: "", wrongResponse: "")
        }
        return steps[min(max(0, stepIndex), steps.count - 1)]
    }

    var progress: Double {
        let count = max(1, currentSteps.count)
        return Double(min(stepIndex + 1, count)) / Double(count)
    }

    var enabledModules: [LearningModule] {
        let courseID = currentCourse.id
        if let saved = enabledModulesByCourse[courseID], !saved.isEmpty {
            return saved
        }
        return currentCourse.category.defaultModules
    }

    override init() {
        super.init()
        var initialCourses = BuiltInCourses.all()
        var initialEnabled: [String: [LearningModule]] = [:]
        for c in initialCourses {
            initialEnabled[c.id] = c.category.defaultModules
        }

        if let saved = PlatformStateStore.load() {
            voiceReplyMode = saved.voiceReplyMode
            for custom in saved.customCourses {
                if !initialCourses.contains(where: { $0.id == custom.id }) {
                    initialCourses.append(custom)
                }
            }
            for (k, v) in saved.enabledModulesByCourse where !v.isEmpty {
                initialEnabled[k] = v
            }
            self.courses = initialCourses
            self.enabledModulesByCourse = initialEnabled
            if let idx = initialCourses.firstIndex(where: { $0.id == saved.selectedCourseID }) {
                self.currentCourseIndex = idx
            }
        } else {
            self.courses = initialCourses
            self.enabledModulesByCourse = initialEnabled
        }

        self.materialsByCourse = MaterialStore.load()

        syncCourseInitialView()
        VoiceSettingsStore.save(voiceSettings)

        breezeVoice.$lastError
            .filter { !$0.isEmpty }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                self?.voiceError = message
                self?.toast("Breeze MLX 语音提示：\(message.prefix(60))")
            }
            .store(in: &cancellables)

        speechInput.$liveTranscript
            .receive(on: DispatchQueue.main)
            .sink { [weak self] text in
                guard let self, !text.isEmpty else { return }
                self.answerText = text
            }
            .store(in: &cancellables)

        speechInput.$audioLevel
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level in
                guard let self, self.status == .listening, self.speechInput.isRecording else { return }
                self.pulse = level
            }
            .store(in: &cancellables)

        speechInput.onAutoSubmit = { [weak self] recognizedText in
            guard let self else { return }
            self.answerText = recognizedText
            self.submitAnswer()
        }
    }

    func syncCourseInitialView() {
        stopSpeaking()
        speechInput.stopListening()
        musicSynth.stopMetronome()
        started = false
        awaiting = false
        stepIndex = 0
        showingPrerequisiteCard = false
        activeNodeQuizID = nil
        customExpectedKeywords = []
        courseMaterials = materialsByCourse[currentCourse.id] ?? []
        selectedChapterIndex = 0
        selectedSectionIndex = 0
        startFromBeginning = true
        if isCourseReady {
            activeModule = enabledModules.contains(.knowledgeMap) ? .knowledgeMap : (enabledModules.first ?? .current)
            spokenText = ""
            caption = "资料已就绪：\(courseMaterials.count) 份资料，共 \(materialChapters.count) 章。请选择从哪章哪节开始，或点 ▶ 从头开讲。"
            currentBoard = [
                "📚 开课准备台 · \(currentCourse.name)",
                "已预备资料：\(courseMaterials.map { $0.name }.joined(separator: "、"))",
                "共 \(materialChapters.count) 章 / \(materialChapters.reduce(0) { $0 + $1.sections.count }) 节",
                "提示：老师不会自动开讲，等你选定起点。"
            ]
            stateText = "资料已导入 · 等待你选择开课起点"
        } else {
            activeModule = .files
            spokenText = ""
            caption = "《\(currentCourse.name)》还没有任何学习资料。老师不会凭空开讲：请先从预置资料库选择，或导入本地讲义。"
            currentBoard = [
                "📚 开课准备台 · \(currentCourse.name)",
                "当前状态：未加载任何教学内容",
                "① 从预置资料库选择（四级词汇 / 纽约时报 / 乐理 / 民法典…）",
                "② 或导入本地 .md / .txt / .pdf / 代码文件自动解析章节",
                "③ 选好「从头开始」或「自定义从某章某节开始」后再开课"
            ]
            stateText = "等待导入资料 · 暂不加载课程内容"
        }
        selectedNodeID = currentCourse.knowledgeRoot.id
        if !enabledModules.contains(activeModule) {
            activeModule = enabledModules.first ?? .current
        }
    }

    func selectCourse(at index: Int) {
        guard courses.indices.contains(index) else { return }
        finishWork?.cancel()
        currentCourseIndex = index
        syncCourseInitialView()
        persistState()
        toast(isCourseReady ? "已切换学科：\(currentCourse.name)" : "已切换学科：\(currentCourse.name)（请先选择学习资料）")
    }

    func addPreparedMaterial(_ pack: PreparedMaterialPack) {
        let content = pack.chapters.map { chapter in
            "## \(chapter.title)\n" + chapter.sections.map { "- \($0)" }.joined(separator: "\n")
        }.joined(separator: "\n\n")
        let material = PreparedCourseMaterial(
            name: "\(pack.title).md",
            content: content,
            chapters: pack.chapters
        )
        appendMaterial(material, toastText: "已预备《\(pack.title)》· 共 \(pack.chapters.count) 章，等待你选起点")
    }

    func appendMaterial(_ material: PreparedCourseMaterial, toastText: String) {
        var updated = courseMaterials
        updated.removeAll { $0.name == material.name }
        updated.append(material)
        courseMaterials = updated
        materialsByCourse[currentCourse.id] = updated
        MaterialStore.save(materialsByCourse)

        var course = currentCourse
        course.knowledgeRoot.children.removeAll { $0.title == "📄 \((material.name as NSString).deletingPathExtension)" }
        course.knowledgeRoot.children.append(
            MaterialKnowledgeParser.parseMaterialTree(fileName: material.name, chapters: material.chapters)
        )
        if !course.resources.contains(where: { $0.name == material.name }) {
            course.resources.append(ResourceItem(
                name: material.name,
                kind: "预置/本地资料",
                note: "资料先行 · 已解析 \(material.chapters.count) 章",
                extractedSummary: "共 \(material.chapters.reduce(0) { $0 + $1.sections.count }) 节，可选任意章/节作为开课起点"
            ))
        }
        currentCourse = course
        if !enabledModules.contains(.knowledgeMap) { toggleModule(.knowledgeMap) }
        activeModule = .knowledgeMap
        toast(toastText)
    }

    func removeMaterial(named name: String) {
        courseMaterials.removeAll { $0.name == name }
        materialsByCourse[currentCourse.id] = courseMaterials
        MaterialStore.save(materialsByCourse)
        var course = currentCourse
        course.knowledgeRoot.children.removeAll { $0.title == "📄 \((name as NSString).deletingPathExtension)" }
        course.resources.removeAll { $0.name == name }
        currentCourse = course
        if courseMaterials.isEmpty { syncCourseInitialView() }
        toast("已移除《\(name)》")
    }

    func chooseStart(chapterIndex: Int, sectionIndex: Int) {
        guard materialChapters.indices.contains(chapterIndex) else { return }
        selectedChapterIndex = chapterIndex
        let sections = materialChapters[chapterIndex].sections
        selectedSectionIndex = min(max(0, sectionIndex), max(0, sections.count - 1))
        startFromBeginning = false
        let flatIndex = materialChapters.prefix(chapterIndex).reduce(0) { $0 + $1.sections.count } + selectedSectionIndex
        stepIndex = 0
        started = false
        stateText = "起点已选：第 \(chapterIndex + 1) 章 / 第 \(selectedSectionIndex + 1) 节（共 \(flatIndex + 1) 节）"
        toast("将从「\(materialChapters[chapterIndex].sections[selectedSectionIndex])」开讲")
    }

    func chooseStartFromBeginning() {
        startFromBeginning = true
        selectedChapterIndex = 0
        selectedSectionIndex = 0
        stateText = "起点已选：从头开始"
        toast("将从第 1 章第 1 节从头开讲")
    }

    func toggleModule(_ module: LearningModule) {
        let courseID = currentCourse.id
        var list = enabledModules
        if let idx = list.firstIndex(of: module) {
            guard list.count > 1 else {
                toast("至少保留一个功能模块")
                return
            }
            list.remove(at: idx)
        } else {
            // Keep canonical order from LearningModule.allCases
            list.append(module)
            list.sort { LearningModule.allCases.firstIndex(of: $0)! < LearningModule.allCases.firstIndex(of: $1)! }
        }
        enabledModulesByCourse[courseID] = list
        if !list.contains(activeModule) {
            activeModule = list.first ?? .current
        }
        persistState()
    }

    func resetDefaultModules() {
        let courseID = currentCourse.id
        let defaults = currentCourse.category.defaultModules
        enabledModulesByCourse[courseID] = defaults
        if !defaults.contains(activeModule) {
            activeModule = defaults.first ?? .current
        }
        persistState()
        toast("已恢复《\(currentCourse.category.rawValue)》默认模块组合")
    }

    func setVoiceReplyMode(_ mode: VoiceReplyMode) {
        voiceReplyMode = mode
        persistState()
        if status == .listening && awaiting {
            if mode == .autoHandsFree {
                speechInput.startListening(localeIdentifier: currentCourse.speechLocale, autoSubmitOnSilence: true)
            } else {
                speechInput.stopListening()
            }
        }
        toast("语音回复模式已切换为：\(mode.shortName)")
    }

    func createCustomCourse(name: String, category: SubjectCategory, topic: String, keyPointsRaw: String, selectedModules: [LearningModule]) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            toast("请输入学科或课程名称")
            return
        }
        let finalTopic = cleanTopic.isEmpty ? "核心知识点梳理与实战" : cleanTopic
        let newCourse = BuiltInCourses.makeCustomCourse(name: cleanName, category: category, topic: finalTopic, keyPointsRaw: keyPointsRaw)
        courses.append(newCourse)
        let mods = selectedModules.isEmpty ? category.defaultModules : selectedModules
        enabledModulesByCourse[newCourse.id] = mods
        currentCourseIndex = courses.count - 1
        activeModule = mods.first ?? .current
        syncCourseInitialView()
        persistState()
        toast("已创建《\(cleanName)》并生成可视化知识导图")
    }

    func persistState() {
        let builtInIDs = Set(BuiltInCourses.all().map { $0.id })
        let customList = courses.filter { !builtInIDs.contains($0.id) }
        let state = PersistedPlatformState(
            selectedCourseID: currentCourse.id,
            voiceReplyMode: voiceReplyMode,
            enabledModulesByCourse: enabledModulesByCourse,
            customCourses: customList
        )
        PlatformStateStore.save(state)
    }

    // MARK: - Lesson Flow & Socratic Live Actions

    func mainButton() {
        if !started {
            guard isCourseReady else {
                showingCourseSetup = true
                toast("请先选择或导入学习资料，再开始一对一上课")
                return
            }
            startLesson()
            return
        }
        if awaiting { repeatQuestion(); return }
        nextStep()
    }

    func startLesson() {
        finishWork?.cancel()
        speechInput.stopListening()
        guard isCourseReady else {
            showingCourseSetup = true
            toast("还没有学习资料，先从预置资料库或本地文件选一份吧")
            return
        }
        buildStepsFromMaterials()
        started = true
        stepIndex = startFromBeginning ? 0 : max(0, min(selectedChapterIndex, max(0, currentSteps.count - 1)))
        awaiting = false
        activeNodeQuizID = nil
        customExpectedKeywords = []
        answerText = ""
        activeModule = enabledModules.contains(.current) ? .current : activeModule
        stateText = startFromBeginning ? "从头开讲 · 第 1 步" : "从第 \(selectedChapterIndex + 1) 章 / 第 \(selectedSectionIndex + 1) 节开讲"
        showStep()
    }

    func buildStepsFromMaterials() {
        var steps: [LessonStep] = []
        var stepID = 0
        for material in courseMaterials {
            for (cIdx, chapter) in material.chapters.enumerated() {
                for (sIdx, section) in chapter.sections.enumerated() {
                    let label = "第 \(cIdx + 1) 章 · \(chapter.title) / 第 \(sIdx + 1) 节"
                    steps.append(LessonStep(
                        id: stepID,
                        phase: label,
                        speech: "我们来看《\(material.name)》里「\(section)」这一节。先别急着记结论，你先说说：它到底想解决什么问题？",
                        analogySpeech: "把「\(section)」放进具体场景里：\(chapter.title) 就是它的地基。",
                        prerequisiteTitle: "前置脉络：\(chapter.title)",
                        prerequisiteSpeech: "上一节的关键是 \(chapter.title)，我们先把这条因果链接上再往前走。",
                        caption: "由资料《\(material.name)》第 \(cIdx + 1) 章自动编排。",
                        board: ["📄 \(material.name)", label, "本节核心：\(section)", "要求：讲清因果 + 举一个反例"],
                        mode: "ask",
                        expectedKeywords: [String(section.prefix(2))],
                        sampleVoiceAnswers: ["核心是先明确 \(section) 的前提条件，再推导它带来的结果"],
                        rightResponse: "抓得很准！「\(section)」这条因果链你已经能自己讲通了，我们继续下一节。",
                        wrongResponse: "方向接近了，再补一句：把「\(section)」的前提条件和最终结果连起来说一遍。"
                    ))
                    stepID += 1
                }
            }
        }
        guard !steps.isEmpty else { return }
        var updated = currentCourse
        updated.steps = steps
        currentCourse = updated
    }

    func nextStep() {
        finishWork?.cancel()
        stopSpeaking()
        speechInput.stopListening()
        stepIndex += 1
        if stepIndex >= currentSteps.count {
            finishLesson()
            return
        }
        showStep()
    }

    func finishLesson() {
        finishWork?.cancel()
        stopSpeaking()
        speechInput.stopListening()
        started = false
        awaiting = false
        status = .idle
        stateText = "下课了 · 点 ▶ 再上一遍"
        caption = "这节课结束了。你可以切到「知识点梳理」点亮考点，或一键导出今日 Markdown 学习档案。"
        spokenText = caption
        toast("下课！错题排期与板书已保存在右侧。")
    }

    func repeatQuestion() {
        guard started || awaiting else { return }
        stopSpeaking()
        speechInput.stopListening()
        speak(spokenText) { [weak self] in
            self?.enterListeningState()
        }
    }

    // Action 1: 🤔 没听懂，换个生活类比
    func explainWithAnalogy() {
        finishWork?.cancel()
        stopSpeaking()
        speechInput.stopListening()
        started = true
        let analogy = current.analogySpeech.isEmpty ? "我们换个生活中的例子来看：把抽象符号换成具体的人和动作，先看谁改了数据、谁来读取。" : current.analogySpeech
        var updatedBoard = current.board
        updatedBoard.append("")
        updatedBoard.append("💡 老师换个生活类比：")
        updatedBoard.append("  \(analogy)")
        currentBoard = updatedBoard
        speak(analogy) { [weak self] in
            guard let self else { return }
            if self.current.mode == "ask" {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = "类比讲解完毕"
            }
        }
    }

    // Action 2: 🧩 补 10 分钟前置概念
    func triggerPrerequisite() {
        finishWork?.cancel()
        stopSpeaking()
        speechInput.stopListening()
        started = true
        showingPrerequisiteCard = true
        let preTitle = current.prerequisiteTitle.isEmpty ? "前置基础概念补漏" : current.prerequisiteTitle
        let preSpeech = current.prerequisiteSpeech.isEmpty ? "我们先花半分钟把前置概念补齐，地基稳了再回主线。" : current.prerequisiteSpeech
        var updatedBoard = current.board
        updatedBoard.append("")
        updatedBoard.append("🧩 \(preTitle)：")
        updatedBoard.append("  \(preSpeech)")
        currentBoard = updatedBoard
        speak(preSpeech) { [weak self] in
            guard let self else { return }
            if self.current.mode == "ask" {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = "前置概念已补齐 · 可继续主线"
            }
        }
    }

    // Action 3: ✋ 费曼复述（学生主动开口总结）
    func startFeynmanRetell() {
        finishWork?.cancel()
        stopSpeaking()
        started = true
        let prompt = "好，现在换你当老师！把刚才这一个点的核心因果链用你自己的话讲给我听，我在听。"
        spokenText = prompt
        caption = "费曼复述模式：把话筒交给你，用自己的大白话讲透刚才的要点。"
        customExpectedKeywords = current.expectedKeywords
        customRightResponse = "复述得非常清楚！你能用自己的话把因果链串起来，说明真的吃透了，不是死记硬背。"
        customWrongResponse = "整体方向对，如果再把前提条件和最终结果连起来说一遍就更完美了。"
        customSampleAnswers = ["核心是先理解它的触发场景，再看它解决了什么矛盾以及付出了什么代价"]
        enterListeningState()
    }

    // Action 4: R5 先预测再运行验真沙盒
    func runVerificationSandbox(prediction: String) {
        finishWork?.cancel()
        stopSpeaking()
        started = true
        let traceLines: [String]
        let speechSummary: String
        switch currentCourse.category {
        case .coding:
            traceLines = [
                "$ redis-cli & mysql-sandbox --verify-double-write",
                "📌 你的预测：\(prediction)",
                "[00:01.02] Thread-A: UPDATE tb_shop SET price = 200 (DB=200)",
                "[00:01.08] Thread-A: DEL cache:shop:1 -> OK (Cache Miss on next read)",
                "[00:01.15] Thread-B: GET cache:shop:1 -> nil -> SELECT DB(200) -> SET cache=200",
                "✅ 验真结果：最终 DB=200, Redis=200，未发生旧值覆盖，只发生 1 次按需回源！"
            ]
            speechSummary = "验真沙盒跑完了！你看终端最后一行，对比你刚才预测的「\(prediction)」，数据库和缓存最终都稳定在 200，只发生了一次真实的按需回源。眼见为实，这下彻底踏实了吧。"
        case .english:
            traceLines = [
                "$ corpus-analyzer --check-nuance \"scrutinize vs browse\"",
                "📌 你的语境预测：\(prediction)",
                "✅ [The Economist 语料库匹配] Regulators scrutinized the merger clause by clause.",
                "❌ [反例告警] *I scrutinized TikTok videos before sleep. (语域过重，应为 browsed/scrolled)",
                "💡 验真结论：scrutinize 必带「逐字挑刺审查」语义色彩"
            ]
            speechSummary = "语料库验真结果出来了！对比你刚才的预测「\(prediction)」，在经济学人真实语境里，scrutinize 只用于监管机构逐字审查，绝不会用来形容睡前随便刷视频。"
        case .music:
            musicSynth.playChord(frequencies: [261.63, 329.63, 392.00, 493.88], duration: 1.3)
            traceLines = [
                "$ harmonic-analyzer --chord Cmaj7 --notes C4-E4-G4-B4",
                "📌 你的听感预测：\(prediction)",
                "🎹 泛音列实测：根音 C4(261.6Hz) 与七音 B4(493.9Hz) 形成大七度导音张力",
                "✅ 验真结论：既有大三和弦的明亮骨架，又带都市爵士的悬浮柔光感"
            ]
            speechSummary = "仔细听刚才响起的这组 C 大七和弦，再对比你预测的「\(prediction)」。那个 B 音加进来之后，是不是立刻多了一层柔和的悬浮感？"
        case .science:
            traceLines = [
                "$ sympy-verifier --func \"x^3\" --point x=0",
                "📌 你的数学预测：\(prediction)",
                "f'(x) = 3x^2 => f'(0) = 0 (一阶导数为零)",
                "f'(-0.1) = +0.03 > 0  |  f'(+0.1) = +0.03 > 0 (左右同号！)",
                "✅ 验真结论：x=0 处切线水平但单调递增，是拐点而非极值点！"
            ]
            speechSummary = "数值验真算出来了！对比你的预测「\(prediction)」，在 x 等于 0 左右两侧导数都是正数，没有发生符号翻转，所以它真的只是一个水平拐点，不是极值点。"
        default:
            traceLines = [
                "$ civil-code-verifier --article 311 --case \"借用物无权处分\"",
                "📌 你的裁判预测：\(prediction)",
                "要件1：受让人丙不知情且无重大过失 -> ✅ 满足",
                "要件2：二手行情全款合理价格 -> ✅ 满足",
                "要件3：动产已完成现实交付 -> ✅ 满足",
                "✅ 裁判验真：丙善意取得手表所有权，原权利人甲仅可向乙索赔！"
            ]
            speechSummary = "案例要件核对完毕！对照你的预测「\(prediction)」，三项法定要件全部亮绿灯，受让人依法善意取得所有权。"
        }
        currentBoard = traceLines
        speak(speechSummary) { [weak self] in
            guard let self else { return }
            self.status = .idle
            self.stateText = "R5 验真核对完成"
        }
    }

    private func enterListeningState() {
        status = .listening
        awaiting = true
        if voiceReplyMode == .autoHandsFree {
            stateText = "我在听你说（停顿自动提交）"
            speechInput.startListening(localeIdentifier: currentCourse.speechLocale, autoSubmitOnSilence: true)
        } else {
            stateText = "等待你发言（点击麦克风说话）"
            speechInput.stopListening()
        }
    }

    func togglePushToTalkRecording() {
        if speechInput.isRecording {
            speechInput.stopListening()
            if !answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submitAnswer()
            } else {
                stateText = "未检测到语音，可点击模拟语音气泡或重试"
            }
        } else {
            started = true
            awaiting = true
            status = .listening
            stateText = "正在收音…（说完再次点击完成并提交）"
            speechInput.startListening(localeIdentifier: currentCourse.speechLocale, autoSubmitOnSilence: false)
        }
    }

    func simulateVoiceReply(_ text: String) {
        answerText = text
        if !started { started = true }
        if !awaiting { awaiting = true }
        submitAnswer()
    }

    func submitAnswer() {
        let answer = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else {
            toast("请直接开口说话、点模拟语音气泡，或输入几个字回答老师")
            return
        }
        speechInput.stopListening()
        awaiting = false

        // Check if answering a custom node/vocab/chord quiz or lesson step
        let accepted: Bool
        let response: String

        if !customExpectedKeywords.isEmpty || !customRightResponse.isEmpty {
            let lower = answer.lowercased()
            if customExpectedKeywords.isEmpty {
                accepted = answer.count >= 2
            } else {
                accepted = customExpectedKeywords.contains { lower.contains($0.lowercased()) }
            }
            response = accepted ? customRightResponse : customWrongResponse

            if accepted, let nodeID = activeNodeQuizID {
                updateNodeMastery(nodeID: nodeID, to: .mastered)
                toast("恭喜！该知识点节点已点亮为「已掌握」")
            }
            activeNodeQuizID = nil
            customExpectedKeywords = []
            customRightResponse = ""
            customWrongResponse = ""
            customSampleAnswers = []

            answerText = ""
            speak(response) { [weak self] in
                guard let self else { return }
                self.status = .idle
                self.stateText = "点评完成"
            }
            return
        }

        let step = current
        accepted = step.accepts(answer)
        response = accepted ? step.rightResponse : step.wrongResponse

        if accepted && !currentCourse.wrongQuestions.isEmpty {
            var updated = currentCourse
            updated.wrongQuestions[0].resolved = true
            updated.wrongQuestions[0].scheduleBadge = "已掌握 · 3天后回访"
            currentCourse = updated
        }

        answerText = ""
        if voiceSettings.useDynamicLLM {
            requestDynamicSocraticReply(studentAnswer: answer, step: step, fallback: response) { [weak self] dynamicReply in
                guard let self else { return }
                self.speak(dynamicReply) { [weak self] in
                    guard let self else { return }
                    self.scheduleAdvance(after: 0.85)
                }
            }
        } else {
            speak(response) { [weak self] in
                guard let self else { return }
                self.scheduleAdvance(after: 0.85)
            }
        }
    }

    private func requestDynamicSocraticReply(studentAnswer: String, step: LessonStep, fallback: String, completion: @escaping (String) -> Void) {
        guard let url = URL(string: voiceSettings.llmEndpoint) else {
            completion(fallback)
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 3.2)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !voiceSettings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            req.setValue("Bearer \(voiceSettings.llmAPIKey)", forHTTPHeaderField: "Authorization")
        }
        let sys = "你是一位苏格拉底式一对一私教老师。当前课程：\(currentCourse.name)。每次只用2到3句自然口语点评学生的回答，先肯定对的部分，再点出关键因果词（\(step.expectedKeywords.joined(separator: "、"))），绝不长篇大论。"
        let body: [String: Any] = [
            "model": voiceSettings.llmModel,
            "messages": [
                ["role": "system", "content": sys],
                ["role": "user", "content": "老师提问：\(step.speech)\n学生回答：\(studentAnswer)"]
            ],
            "temperature": 0.4,
            "max_tokens": 130
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, _, _ in
            var reply = fallback
            if let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let msg = choices.first?["message"] as? [String: Any],
               let content = msg["content"] as? String,
               !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reply = content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            DispatchQueue.main.async {
                completion(reply)
            }
        }.resume()
    }

    func showStep() {
        let step = current
        showingPrerequisiteCard = false
        caption = step.caption
        spokenText = step.speech
        currentBoard = step.board

        if step.id >= currentSteps.count - 2 && !currentCourse.wrongQuestions.isEmpty {
            var updated = currentCourse
            updated.wrongQuestions[0].resolved = true
            updated.wrongQuestions[0].scheduleBadge = "已掌握 · 3天后回访"
            currentCourse = updated
        }

        if step.mode == "speak" {
            awaiting = false
            speak(step.speech) { [weak self] in
                guard let self else { return }
                self.status = .idle
                self.stateText = "这一小步讲完了"
                self.scheduleAdvance(after: 0.9)
            }
        } else {
            speak(step.speech) { [weak self] in
                guard let self else { return }
                self.enterListeningState()
            }
        }
    }

    private func scheduleAdvance(after delay: Double) {
        finishWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.started, !self.awaiting else { return }
            self.nextStep()
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func speak(_ text: String, completion: @escaping () -> Void) {
        stopSpeaking()
        speechInput.stopListening()
        spokenText = text
        caption = text
        status = .speaking
        stateText = "老师正在讲解 · Breeze MLX"
        startPulse()
        voiceBusy = true
        breezeVoice.speak(text: text, settings: voiceSettings) { [weak self] in
            guard let self else { return }
            self.voiceBusy = false
            self.stopPulse()
            completion()
        }
    }

    func stopSpeaking() {
        breezeVoice.cancel()
        voiceBusy = false
        stopPulse()
    }

    private func startPulse() {
        timer?.invalidate()
        tick = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.tick += 0.09
            let wave = (sin(self.tick * 2.1) + sin(self.tick * 3.7) * 0.5 + sin(self.tick * 1.3) * 0.35) / 1.85
            self.pulse = CGFloat(0.5 + 0.5 * wave)
        }
    }

    private func stopPulse() {
        timer?.invalidate()
        timer = nil
        pulse = 0
    }

    // MARK: - Knowledge Map Interactions

    func findNode(id: String, in node: KnowledgeNode) -> KnowledgeNode? {
        if node.id == id { return node }
        for child in node.children {
            if let found = findNode(id: id, in: child) {
                return found
            }
        }
        return nil
    }

    func explainKnowledgeNode(_ node: KnowledgeNode) {
        finishWork?.cancel()
        started = true
        awaiting = false
        selectedNodeID = node.id
        currentBoard = node.boardLines.isEmpty ? ["知识节点：\(node.title)", node.summary] : node.boardLines
        speak(node.explainSpeech) { [weak self] in
            self?.status = .idle
            self?.stateText = "节点《\(node.title)》精讲完成"
        }
    }

    func quizKnowledgeNode(_ node: KnowledgeNode) {
        finishWork?.cancel()
        started = true
        selectedNodeID = node.id
        activeNodeQuizID = node.id
        customExpectedKeywords = node.expectedKeywords
        customRightResponse = "答对啦！关于「\(node.title)」的因果要点抓得很准，我已经把这个节点标记为绿色「已掌握」。"
        customWrongResponse = "差一点点，记住核心词：\(node.expectedKeywords.joined(separator: "、"))。你可以再试一次或让我换个类比讲。"
        customSampleAnswers = ["核心要点包括 \(node.expectedKeywords.joined(separator: " 和 "))，\(node.summary)"]
        currentBoard = ["🎯 节点语音抽查：\(node.title)", "问题：\(node.quizPrompt)"]
        speak(node.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func updateNodeMastery(nodeID: String, to newState: MasteryState) {
        func mutate(_ node: inout KnowledgeNode) {
            if node.id == nodeID {
                node.mastery = newState
            }
            for i in node.children.indices {
                mutate(&node.children[i])
            }
        }
        var updated = currentCourse
        mutate(&updated.knowledgeRoot)
        currentCourse = updated
    }

    func cycleNodeMastery(nodeID: String) {
        guard let node = findNode(id: nodeID, in: currentCourse.knowledgeRoot) else { return }
        let next: MasteryState
        switch node.mastery {
        case .unlearned: next = .needsReview
        case .needsReview: next = .mastered
        case .mastered: next = .unlearned
        }
        updateNodeMastery(nodeID: nodeID, to: next)
        toast("节点状态已更新为：\(next.rawValue)")
    }

    func knowledgeStats() -> (mastered: Int, review: Int, unlearned: Int) {
        var m = 0, r = 0, u = 0
        func walk(_ node: KnowledgeNode) {
            switch node.mastery {
            case .mastered: m += 1
            case .needsReview: r += 1
            case .unlearned: u += 1
            }
            node.children.forEach(walk)
        }
        walk(currentCourse.knowledgeRoot)
        return (m, r, u)
    }

    // MARK: - English & Music Specialized Interactions

    func speakVocab(_ card: VocabCard) {
        finishWork?.cancel()
        started = true
        currentBoard = ["🇬🇧 单词精讲：\(card.word) \(card.phonetic)", "释义：\(card.meaning)", "词根记忆：\(card.rootNote)", "例句：\(card.exampleEn)"]
        speak(card.explainSpeech) { [weak self] in
            self?.status = .idle
            self?.stateText = "单词《\(card.word)》讲解完毕"
        }
    }

    func quizVocab(_ card: VocabCard) {
        finishWork?.cancel()
        started = true
        customExpectedKeywords = card.expectedKeywords
        customRightResponse = "非常准确！\(card.word) 的词根和语境含义你已经掌握了。"
        customWrongResponse = "再记一下：\(card.word) 的意思是「\(card.meaning)」，词根拆解是 \(card.rootNote)。"
        customSampleAnswers = ["意思是 \(card.expectedKeywords.joined(separator: "，"))"]
        currentBoard = ["🎯 单词语音抽查：\(card.word) \(card.phonetic)", card.quizPrompt]
        speak(card.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func toggleVocabMastered(_ cardID: String) {
        var updated = currentCourse
        if let idx = updated.vocabItems.firstIndex(where: { $0.id == cardID }) {
            updated.vocabItems[idx].mastered.toggle()
            currentCourse = updated
        }
    }

    func speakEnglishParagraph(_ para: EnglishParagraph) {
        finishWork?.cancel()
        started = true
        currentBoard = ["📖 外刊段落精析：", para.en, "", para.grammarNote]
        speak(para.explainSpeech) { [weak self] in
            self?.status = .idle
            self?.stateText = "外刊段落带读完成"
        }
    }

    func quizEnglishParagraph(_ para: EnglishParagraph) {
        finishWork?.cancel()
        started = true
        customExpectedKeywords = para.expectedKeywords
        customRightResponse = "回答得很到位！你已经把这段外刊长难句的逻辑支点抓住了。"
        customWrongResponse = "提示一下：注意段落里的对比词和关键词 \(para.expectedKeywords.joined(separator: " / "))。"
        customSampleAnswers = ["核心是 \(para.expectedKeywords.joined(separator: "、"))"]
        speak(para.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func playAndExplainChord(_ chord: MusicChordItem) {
        finishWork?.cancel()
        started = true
        musicSynth.playChord(frequencies: chord.frequencies, duration: 1.3)
        currentBoard = ["🎵 乐理与听辨：\(chord.name)", "音名：\(chord.notesLabel) | 简谱：\(chord.jianpu)", chord.staffNote, "听感色彩：\(chord.colorTag)"]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.speak(chord.explainSpeech) {
                self?.status = .idle
                self?.stateText = "和弦试听与讲解完成"
            }
        }
    }

    func quizChord(_ chord: MusicChordItem) {
        finishWork?.cancel()
        started = true
        musicSynth.playChord(frequencies: chord.frequencies, duration: 1.2)
        customExpectedKeywords = chord.expectedKeywords
        customRightResponse = "耳朵真准！\(chord.name) 的构成音和色彩特点完全答对了。"
        customWrongResponse = "再听一次：\(chord.name) 的简谱构成是 \(chord.jianpu)，色彩是 \(chord.colorTag)。"
        customSampleAnswers = ["简谱是 \(chord.jianpu)，色彩特点是 \(chord.colorTag)"]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.speak(chord.quizPrompt) {
                self?.enterListeningState()
            }
        }
    }

    func coachSongPhrase(_ phrase: SongPhraseItem) {
        finishWork?.cancel()
        started = true
        let notes = phrase.melody.map { ($0.freq, $0.duration) }
        musicSynth.playMelody(notes: notes)
        let totalMelodyTime = phrase.melody.reduce(0.0) { $0 + $1.duration }
        currentBoard = ["🎤 视唱跟练：\(phrase.barRange)", "简谱：\(phrase.jianpu)", "歌词：\(phrase.lyrics)", phrase.breathNote]
        DispatchQueue.main.asyncAfter(deadline: .now() + min(2.2, totalMelodyTime)) { [weak self] in
            self?.speak(phrase.explainSpeech) {
                self?.enterListeningState()
            }
        }
    }

    // MARK: - Import Materials, Auto Knowledge Graph & Exports

    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = []
        panel.message = "选择讲义(.md/.txt/.pdf)或代码文件，系统将自动提取知识点生成思维导图"
        guard panel.runModal() == .OK else { return }

        var updated = currentCourse
        var lastAddedNodeID = updated.knowledgeRoot.id

        for url in panel.urls {
            let name = url.lastPathComponent
            let kind = fileKind(name)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)??.intValue ?? 0
            let rawText = MaterialKnowledgeParser.extractText(from: url)
            let chapters = MaterialKnowledgeParser.deriveChapters(fileName: name, content: rawText)
            let material = PreparedCourseMaterial(name: name, content: rawText, chapters: chapters)
            appendMaterial(material, toastText: "已解析《\(name)》· \(chapters.count) 章，等待你选开课起点")
            lastAddedNodeID = currentCourse.knowledgeRoot.children.last?.id ?? currentCourse.knowledgeRoot.id
            _ = kind
            _ = size
        }
        selectedNodeID = lastAddedNodeID
        showingCourseSetup = true
        toast("已导入 \(panel.urls.count) 份资料并解析章节 · 请在准备台选择起点")
    }

    func generateLessonFromKnowledgeMap() {
        let root = currentCourse.knowledgeRoot
        let leaves = root.children
        guard !leaves.isEmpty else {
            toast("当前导图暂无分支节点")
            return
        }
        var newSteps: [LessonStep] = []
        for (idx, branch) in leaves.enumerated() {
            newSteps.append(
                LessonStep(
                    id: idx * 2,
                    phase: "导图精讲 #\(idx + 1)",
                    speech: branch.explainSpeech,
                    analogySpeech: "把这个考点放到具体场景里看：\(branch.summary)",
                    prerequisiteTitle: "前置脉络：\(root.title)",
                    prerequisiteSpeech: root.explainSpeech,
                    caption: "由「知识点梳理」导图节点《\(branch.title)》自动编排。",
                    board: branch.boardLines.isEmpty ? ["导图节点：\(branch.title)", branch.summary] : branch.boardLines,
                    mode: "speak",
                    expectedKeywords: [],
                    sampleVoiceAnswers: [],
                    rightResponse: "",
                    wrongResponse: ""
                )
            )
            newSteps.append(
                LessonStep(
                    id: idx * 2 + 1,
                    phase: "节点抽查 #\(idx + 1)",
                    speech: branch.quizPrompt,
                    analogySpeech: "提示关键词：\(branch.expectedKeywords.joined(separator: "、"))",
                    prerequisiteTitle: "判分标准",
                    prerequisiteSpeech: branch.summary,
                    caption: "回答正确后将自动点亮导图节点。",
                    board: ["🎯 导图节点抽查：\(branch.title)", "问题：\(branch.quizPrompt)"],
                    mode: "ask",
                    expectedKeywords: branch.expectedKeywords,
                    sampleVoiceAnswers: ["核心在于 \(branch.expectedKeywords.joined(separator: "，"))，即 \(branch.summary)"],
                    rightResponse: "回答正确！节点《\(branch.title)》已掌握，我们进入下一个导图分支。",
                    wrongResponse: "先记住关键词 \(branch.expectedKeywords.joined(separator: "、"))，课后可以在导图里单点复盘。"
                )
            )
        }
        var updated = currentCourse
        updated.steps = newSteps
        currentCourse = updated
        activeModule = .current
        startLesson()
        toast("已根据当前知识导图生成 \(newSteps.count) 步一对一互动语音课！")
    }

    func exportStudyReportMarkdown() {
        let stats = knowledgeStats()
        let dateStr = ISO8601DateFormatter().string(from: Date()).prefix(10)
        let md = """
        # 同桌老师 · 课后一对一学习报告 (\(dateStr))

        - **学科课程**：\(currentCourse.name)
        - **课程主线**：\(currentCourse.subtitle)
        - **知识导图掌握度**：已掌握 \(stats.mastered) 个 / 待清 \(stats.review) 个 / 未学 \(stats.unlearned) 个

        ## 1. 学习成果归属认领 (Ownership Claim)
        - **学生独立完成 / 亲手实践**：\(currentCourse.ownership.studentClaimedWork)
        - **老师提供脚手架 / 验证工具**：\(currentCourse.ownership.tutorScaffoldedWork)

        ## 2. 1 / 3 / 7 天错题回访队列
        \(currentCourse.wrongQuestions.map { "- [\($0.resolved ? "x" : " ")] **\($0.code)** (\($0.scheduleBadge))：\($0.question)\n  - 判分因果链：\($0.gradingCriteria)" }.joined(separator: "\n"))

        ## 3. 核心板书记录
        ```text
        \(currentBoard.joined(separator: "\n"))
        ```
        """

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(currentCourse.name)-学习报告-\(dateStr).md"
        panel.message = "导出 Obsidian 兼容的 Markdown 课后学习档案"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? md.write(to: url, atomically: true, encoding: .utf8)
        toast("已导出 Markdown 学习档案：\(url.lastPathComponent)")
    }

    func exportCoursePack() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(currentCourse.name).tutorcourse.json"
        panel.message = "导出通用课程包 (.tutorcourse.json)，可用于开源社区分享或跨设备导入"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(currentCourse) {
            try? data.write(to: url, options: .atomic)
            toast("已导出课程包：\(url.lastPathComponent)")
        }
    }

    func importCoursePack() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择 .tutorcourse.json 课程包文件导入平台"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              var imported = try? JSONDecoder().decode(SubjectCourse.self, from: data) else {
            toast("课程包格式解析失败，请选择有效的 .tutorcourse.json 文件")
            return
        }
        imported.id = "imported-\(UUID().uuidString.prefix(6))"
        courses.append(imported)
        enabledModulesByCourse[imported.id] = imported.category.defaultModules
        currentCourseIndex = courses.count - 1
        activeModule = enabledModules.first ?? .current
        syncCourseInitialView()
        persistState()
        toast("成功导入课程包：《\(imported.name)》")
    }

    func shareScreen() {
        toast("屏幕共见：老师正在观察当前板书与知识导图上下文")
    }

    func settings() {
        showingVoiceSettings = true
    }

    func saveVoiceSettings(_ settings: VoiceSettings) {
        voiceSettings = settings
        VoiceSettingsStore.save(settings)
        toast("语音与引擎设置已保存")
    }

    func testVoice(_ settings: VoiceSettings) {
        saveVoiceSettings(settings)
        stopSpeaking()
        let sample = "先不急着往前走。今天我们用一对一问答的方式，把这节课的核心主线和知识导图彻底走通。"
        speak(sample) { [weak self] in
            self?.status = .idle
            self?.stateText = "试听结束"
        }
    }

    func toast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            if self?.toast == message { self?.toast = "" }
        }
    }

    private func fileKind(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "图片" }
        if lower.hasSuffix(".java") || lower.hasSuffix(".swift") || lower.hasSuffix(".js") || lower.hasSuffix(".ts") || lower.hasSuffix(".py") || lower.hasSuffix(".go") { return "代码" }
        if lower.hasSuffix(".pdf") { return "PDF" }
        return "讲义"
    }
}

// MARK: - Codex Design System & Theme

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

enum CodexTheme {
    static let canvasBg = Color(hex: 0xF8F9FA)
    static let stageBgTop = Color(hex: 0xFFFFFF)
    static let stageBgBottom = Color(hex: 0xF1F3F6)
    static let surface = Color.white
    static let surfaceSecondary = Color(hex: 0xF4F4F5)
    static let border = Color(hex: 0xE4E4E7)
    static let borderSubtle = Color(hex: 0xF0F0F2)

    static let textPrimary = Color(hex: 0x18181B)
    static let textSecondary = Color(hex: 0x71717A)
    static let textTertiary = Color(hex: 0xA1A1AA)

    static let accent = Color(hex: 0x10A37F)
    static let accentSoft = Color(hex: 0xECFDF5)

    static let blue = Color(hex: 0x2563EB)
    static let blueSoft = Color(hex: 0xEFF6FF)

    static let violet = Color(hex: 0x7C3AED)
    static let violetSoft = Color(hex: 0xF5F3FF)

    static let amber = Color(hex: 0xD97706)
    static let amberSoft = Color(hex: 0xFFFBEB)

    static let red = Color(hex: 0xDC2626)
    static let redSoft = Color(hex: 0xFEF2F2)
}

// MARK: - Main Window ContentView

struct ContentView: View {
    @StateObject private var teacher = Teacher()

    var body: some View {
        HStack(spacing: 0) {
            StageView(teacher: teacher)
                .frame(width: 490)
            Rectangle()
                .fill(CodexTheme.border)
                .frame(width: 1)
            MaterialView(teacher: teacher)
                .frame(minWidth: 690)
        }
        .frame(minWidth: 1180, minHeight: 760)
        .background(CodexTheme.canvasBg)
        .sheet(isPresented: $teacher.showingVoiceSettings) {
            VoiceSettingsView(teacher: teacher)
        }
        .sheet(isPresented: $teacher.showingNewCourseSheet) {
            NewCourseSheet(teacher: teacher)
        }
        .sheet(isPresented: $teacher.showingModulePicker) {
            ModuleManagerSheet(teacher: teacher)
        }
        .overlay(alignment: .bottom) {
            if !teacher.toast.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13))
                        .foregroundStyle(CodexTheme.accent)
                    Text(teacher.toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(Color(hex: 0x18181B).opacity(0.94))
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                )
                .padding(.bottom, 28)
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Left Tutor StageView

struct StageView: View {
    @ObservedObject var teacher: Teacher

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [CodexTheme.stageBgTop, CodexTheme.stageBgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top header bar with safe space for macOS traffic lights
                HStack(spacing: 10) {
                    Spacer().frame(width: 70)

                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color(hex: 0x18181B))
                                .frame(width: 26, height: 26)
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        Text("同桌老师")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)

                        HStack(spacing: 5) {
                            Circle()
                                .fill(CodexTheme.accent)
                                .frame(width: 6, height: 6)
                            Text("Breeze MLX")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(CodexTheme.accentSoft))
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Button(action: { teacher.importFiles() }) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.85)))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help("导入本地讲义/代码/PDF并自动生成知识导图")

                        Button(action: { teacher.exportStudyReportMarkdown() }) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.85)))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help("导出今日 Markdown 学习档案")

                        Button(action: { teacher.settings() }) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.85)))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help("语音与模型设置")
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 52)

                Spacer(minLength: 8)

                // Center glowing Orb
                OrbView(status: teacher.status, pulse: teacher.pulse)
                    .frame(width: 224, height: 224)

                // Status capsule pill
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                        .shadow(color: statusColor.opacity(0.7), radius: 5)

                    Text(teacher.stateText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(CodexTheme.textPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.94))
                        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 2)
                )
                .overlay(Capsule().stroke(CodexTheme.border, lineWidth: 1))
                .padding(.top, 14)

                // Utterance / Caption
                Text(teacher.caption)
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(CodexTheme.textSecondary)
                    .frame(maxWidth: 400, minHeight: 44)
                    .padding(.horizontal, 22)
                    .padding(.top, 10)

                // Live Socratic Classroom Action Strip (临场救急三键)
                HStack(spacing: 8) {
                    SocraticActionChip(icon: "lightbulb", title: "没听懂·换类比") {
                        teacher.explainWithAnalogy()
                    }
                    SocraticActionChip(icon: "puzzlepiece.extension", title: "补10分钟前置") {
                        teacher.triggerPrerequisite()
                    }
                    SocraticActionChip(icon: "hand.raised", title: "我来费曼复述") {
                        teacher.startFeynmanRetell()
                    }
                }
                .padding(.top, 10)

                Spacer(minLength: 12)

                // Modern Floating Dock
                HStack(spacing: 14) {
                    DockButton(system: "point.3.connected.trianglepath.dotted", label: "查看知识导图") {
                        if !teacher.enabledModules.contains(.knowledgeMap) {
                            teacher.toggleModule(.knowledgeMap)
                        }
                        teacher.activeModule = .knowledgeMap
                    }

                    Button(action: { teacher.mainButton() }) {
                        ZStack {
                            Circle()
                                .fill(Color(hex: 0x18181B))
                                .frame(width: 52, height: 52)
                                .shadow(color: Color.black.opacity(0.20), radius: 10, y: 3)

                            Image(systemName: teacher.started ? "arrow.clockwise" : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: teacher.started ? 0 : 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(teacher.started ? "重播 / 下一步" : "开始一对一上课")

                    Button(action: {
                        if teacher.voiceReplyMode == .pushToTalk {
                            teacher.togglePushToTalkRecording()
                        } else {
                            teacher.startFeynmanRetell()
                        }
                    }) {
                        Image(systemName: teacher.speechInput.isRecording ? "waveform.circle.fill" : "mic.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.textSecondary)
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(teacher.speechInput.isRecording ? CodexTheme.amberSoft : Color(hex: 0xF4F4F6))
                            )
                            .overlay(
                                Circle()
                                    .stroke(teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(teacher.voiceReplyMode == .pushToTalk ? "点击开始/结束语音回答" : "开启麦克风直接对老师说话")

                    DockButton(system: "xmark", danger: true, label: "下课") {
                        teacher.finishLesson()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.96))
                        .shadow(color: Color.black.opacity(0.07), radius: 16, y: 4)
                )
                .overlay(Capsule().stroke(CodexTheme.border, lineWidth: 1))
                .padding(.bottom, 20)
            }
        }
    }

    private var statusColor: Color {
        switch teacher.status {
        case .speaking: return Color(hex: 0x38BDF8)
        case .listening: return Color(hex: 0xF59E0B)
        case .idle: return Color(hex: 0x6366F1)
        }
    }
}

struct SocraticActionChip: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(CodexTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.88)))
            .overlay(Capsule().stroke(CodexTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct OrbView: View {
    let status: OrbStatus
    let pulse: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: ambientColors,
                        center: .center,
                        startRadius: 28,
                        endRadius: 120
                    )
                )
                .frame(width: 230, height: 230)
                .scaleEffect(1 + pulse * 0.13)
                .blur(radius: 24)
                .opacity(status == .idle ? 0.60 : 0.88)

            if status == .speaking || status == .listening {
                Circle()
                    .stroke((status == .speaking ? Color(hex: 0x38BDF8) : Color(hex: 0xF59E0B)).opacity(0.40 - Double(pulse) * 0.18), lineWidth: 1.5)
                    .frame(width: 192, height: 192)
                    .scaleEffect(1 + pulse * 0.24)
                Circle()
                    .stroke((status == .speaking ? Color(hex: 0x818CF8) : Color(hex: 0xFBBF24)).opacity(0.30 - Double(pulse) * 0.14), lineWidth: 1)
                    .frame(width: 210, height: 210)
                    .scaleEffect(1 + pulse * 0.35)
            }

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: coreColors,
                            center: UnitPoint(x: 0.35, y: 0.30),
                            startRadius: 6,
                            endRadius: 96
                        )
                    )

                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.48))
                        .blur(radius: 16)
                        .offset(x: -28, y: -32)
                        .frame(width: 88, height: 74)

                    Circle()
                        .fill(secondaryGlowColor.opacity(0.55))
                        .blur(radius: 18)
                        .offset(x: 32, y: -24)
                        .frame(width: 88, height: 74)

                    Circle()
                        .fill(accentGlowColor.opacity(0.60))
                        .blur(radius: 20)
                        .offset(x: 22, y: 38)
                        .frame(width: 105, height: 88)
                }
                .clipShape(Circle())

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                    )
                    .padding(2)

                Circle()
                    .stroke(Color.white.opacity(0.60), lineWidth: 1)
            }
            .frame(width: 174, height: 174)
            .shadow(color: shadowColor.opacity(status == .idle ? 0.28 : 0.45), radius: 26, x: 0, y: 12)
            .scaleEffect(1 + (status != .idle ? pulse * 0.06 : 0))
            .animation(.easeOut(duration: 0.12), value: pulse)
        }
    }

    private var ambientColors: [Color] {
        switch status {
        case .speaking:
            return [Color(hex: 0x38BDF8).opacity(0.6), Color(hex: 0x6366F1).opacity(0.25), .clear]
        case .listening:
            return [Color(hex: 0xF59E0B).opacity(0.6), Color(hex: 0xEF4444).opacity(0.20), .clear]
        case .idle:
            return [Color(hex: 0x818CF8).opacity(0.45), Color(hex: 0x38BDF8).opacity(0.20), .clear]
        }
    }

    private var coreColors: [Color] {
        switch status {
        case .speaking:
            return [Color(hex: 0xE0F2FE), Color(hex: 0x38BDF8), Color(hex: 0x2563EB), Color(hex: 0x7C3AED), Color(hex: 0x0F172A)]
        case .listening:
            return [Color(hex: 0xFEF3C7), Color(hex: 0xFDE68A), Color(hex: 0xF59E0B), Color(hex: 0xEA580C), Color(hex: 0x451A03)]
        case .idle:
            return [Color(hex: 0xEEF2FF), Color(hex: 0xC7D2FE), Color(hex: 0x818CF8), Color(hex: 0x4F46E5), Color(hex: 0x1E1B4B)]
        }
    }

    private var secondaryGlowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x818CF8)
        case .listening: return Color(hex: 0xFBBF24)
        case .idle: return Color(hex: 0x38BDF8)
        }
    }

    private var accentGlowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x06B6D4)
        case .listening: return Color(hex: 0xF97316)
        case .idle: return Color(hex: 0xC084FC)
        }
    }

    private var shadowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x2563EB)
        case .listening: return Color(hex: 0xD97706)
        case .idle: return Color(hex: 0x4F46E5)
        }
    }
}

struct DockButton: View {
    let system: String
    var danger: Bool = false
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(danger ? CodexTheme.red : CodexTheme.textSecondary)
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(danger ? CodexTheme.redSoft : Color(hex: 0xF4F4F6))
                )
                .overlay(
                    Circle()
                        .stroke(danger ? CodexTheme.red.opacity(0.2) : CodexTheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

// MARK: - Right Pluggable Workspace (MaterialView)

struct MaterialView: View {
    @ObservedObject var teacher: Teacher
    @ObservedObject var synth = MusicSynthPlayer.shared

    var body: some View {
        VStack(spacing: 0) {
            // Top Header: Subject Switcher + Progress + Module Bar
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            // Subject Selector Menu
                            Menu {
                                Section("内置五大学科示范课") {
                                    ForEach(Array(teacher.courses.enumerated()), id: \.element.id) { idx, course in
                                        Button(action: { teacher.selectCourse(at: idx) }) {
                                            HStack {
                                                Image(systemName: course.category.icon)
                                                Text(course.name)
                                                if idx == teacher.currentCourseIndex {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                Divider()
                                Button(action: { teacher.showingNewCourseSheet = true }) {
                                    Label("＋ 新建任意学科课程 (语数英物化生政史地/音乐/美术/法律)…", systemImage: "plus.circle.fill")
                                }
                                Button(action: { teacher.importCoursePack() }) {
                                    Label("📥 导入课程包 (.tutorcourse.json)…", systemImage: "square.and.arrow.down.on.square")
                                }
                                Button(action: { teacher.exportCoursePack() }) {
                                    Label("📤 导出当前课程包 (.tutorcourse.json)…", systemImage: "square.and.arrow.up.on.square")
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: teacher.currentCourse.category.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CodexTheme.accent)
                                    Text(teacher.currentCourse.category.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(CodexTheme.surfaceSecondary))
                                .overlay(Capsule().stroke(CodexTheme.border, lineWidth: 1))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            Text("·")
                                .foregroundStyle(CodexTheme.textTertiary)

                            Text(teacher.current.phase)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)

                            Button(action: { teacher.showingNewCourseSheet = true }) {
                                HStack(spacing: 3) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .bold))
                                    Text("新建学科")
                                        .font(.system(size: 10.5, weight: .medium))
                                }
                                .foregroundStyle(CodexTheme.blue)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.blueSoft))
                            }
                            .buttonStyle(.plain)
                        }

                        Text(teacher.currentCourse.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                    }

                    Spacer()

                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Text(String(format: "%02d", min(teacher.stepIndex + 1, max(1, teacher.currentSteps.count))))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Text("/")
                                .font(.system(size: 12))
                                .foregroundStyle(CodexTheme.textTertiary)
                            Text(String(format: "%02d", max(1, teacher.currentSteps.count)))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color(hex: 0xE4E4E7))
                                    .frame(height: 5)
                                Capsule()
                                    .fill(CodexTheme.accent)
                                    .frame(width: geo.size.width * CGFloat(teacher.progress), height: 5)
                                    .animation(.easeOut(duration: 0.25), value: teacher.progress)
                            }
                        }
                        .frame(width: 84, height: 5)
                    }
                }

                // Configurable Pluggable Module Tab Bar
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(teacher.enabledModules) { mod in
                                Button(action: { teacher.activeModule = mod }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: mod.icon)
                                            .font(.system(size: 11, weight: teacher.activeModule == mod ? .semibold : .regular))
                                        Text(mod.rawValue)
                                            .font(.system(size: 12, weight: teacher.activeModule == mod ? .semibold : .regular))
                                    }
                                    .foregroundStyle(teacher.activeModule == mod ? CodexTheme.textPrimary : CodexTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7)
                                            .fill(teacher.activeModule == mod ? Color.white : Color.clear)
                                            .shadow(color: Color.black.opacity(teacher.activeModule == mod ? 0.05 : 0), radius: 3, y: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                    }
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0xF4F4F5)))

                    Button(action: { teacher.showingModulePicker = true }) {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.below.square.and.square.filled")
                                .font(.system(size: 11, weight: .semibold))
                            Text("＋ 模块")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("勾选或增删当前学科的功能模块")
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .background(Color.white)

            Rectangle()
                .fill(CodexTheme.border)
                .frame(height: 1)

            // Active Module Content Area
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    moduleContent
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(CodexTheme.canvasBg)

            Rectangle()
                .fill(CodexTheme.border)
                .frame(height: 1)

            // Bottom Voice-First Immersive Reply Bar
            ImmersiveVoiceReplyBar(teacher: teacher)
        }
    }

    @ViewBuilder
    private var moduleContent: some View {
        switch teacher.activeModule {
        case .current:
            currentPanel
        case .knowledgeMap:
            KnowledgeGraphView(teacher: teacher)
        case .questions:
            questionsPanel
        case .vocabTest:
            VocabTestView(teacher: teacher)
        case .englishReading:
            EnglishReadingView(teacher: teacher)
        case .musicTheory:
            MusicTheoryView(teacher: teacher)
        case .songPractice:
            SongPracticeView(teacher: teacher)
        case .formulaLab:
            FormulaLabView(teacher: teacher)
        case .lawLab:
            LawLabView(teacher: teacher)
        case .artLab:
            ArtLabView(teacher: teacher)
        case .geoLab:
            GeoLabView(teacher: teacher)
        case .chineseLab:
            ChineseLabView(teacher: teacher)
        case .article:
            articlePanel
        case .notes:
            notesPanel
        case .files:
            filesPanel
        }
    }

    // MARK: - 1. Current Explanation Panel

    private var currentPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                LabelView(
                    text: "当前环节 · \(teacher.current.phase)",
                    badge: teacher.awaiting ? "等待你语音回答" : "一对一进行中",
                    badgeColor: teacher.awaiting ? CodexTheme.amber : CodexTheme.accent
                )

                Text(teacher.spokenText)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)

                Text(teacher.currentCourse.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                HStack(alignment: .top, spacing: 10) {
                    Rectangle()
                        .fill(CodexTheme.accent)
                        .frame(width: 3)
                        .cornerRadius(1.5)

                    Text(teacher.current.caption)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundStyle(CodexTheme.textPrimary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accentSoft))

                HStack(spacing: 10) {
                    Button(action: { teacher.explainWithAnalogy() }) {
                        Label("没听懂，换个生活类比", systemImage: "lightbulb.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CodexTheme.amber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.amberSoft))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.triggerPrerequisite() }) {
                        Label("补 10 分钟前置概念", systemImage: "puzzlepiece.extension.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CodexTheme.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.blueSoft))
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        if !teacher.enabledModules.contains(.knowledgeMap) {
                            teacher.toggleModule(.knowledgeMap)
                        }
                        teacher.activeModule = .knowledgeMap
                    }) {
                        Label("打开知识点梳理导图", systemImage: "point.3.connected.trianglepath.dotted")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CodexTheme.violet)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.violetSoft))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }

            if teacher.showingPrerequisiteCard {
                Card {
                    LabelView(text: "前置概念微课堂 · 10分钟补漏", badge: "已插入主线", badgeColor: CodexTheme.blue)
                    Text(teacher.current.prerequisiteTitle)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text(teacher.current.prerequisiteSpeech)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundStyle(CodexTheme.textSecondary)
                }
            }

            // Live Mini Board Preview
            Card {
                LabelView(text: "实时同步板书", badge: "随语音推进", badgeColor: CodexTheme.textSecondary)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(teacher.currentBoard.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(CodexTheme.textPrimary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
            }

            Card {
                LabelView(text: "一对一教学法状态机 (R1–R7)", badge: "通用底座", badgeColor: CodexTheme.blue)
                TimelineRow(title: "清旧账", detail: "开场只清到期错题（1/3/7 天回访队列），不泛泛问今天学什么")
                TimelineRow(title: "讲一点", detail: "具体人物 + 时间线 + 生活类比，每次开口不超 30 秒")
                TimelineRow(title: "立判分", detail: "提问前先锁定判分因果链；回答后顺着半对答案追问")
                TimelineRow(title: "验真据", detail: "先让学生开口预测结果，再用运行结果/音频/案例核对")
                TimelineRow(title: "认归属", detail: "明确区分「学生亲手完成」与「老师提供脚手架」，三句收尾")
            }
        }
    }

    // MARK: - 2. Wrong Questions Queue Panel

    private var questionsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(teacher.currentCourse.wrongQuestions) { item in
                Card(accent: !item.resolved) {
                    LabelView(
                        text: item.code,
                        badge: item.scheduleBadge,
                        badgeColor: item.resolved ? CodexTheme.accent : CodexTheme.amber
                    )

                    Text(item.question)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(item.gradingCriteria)
                        .font(.system(size: 12.5))
                        .foregroundStyle(CodexTheme.textSecondary)

                    if !item.options.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(item.options) { opt in
                                QuizOptionButton(letter: opt.letter, text: opt.text) {
                                    teacher.simulateVoiceReply(opt.answerValue)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }
            }
        }
    }

    // MARK: - 3. Deep Reading Article Panel

    private var articlePanel: some View {
        let art = teacher.currentCourse.article
        return Card {
            LabelView(text: "配套精讲讲义", badge: art.badge, badgeColor: CodexTheme.accent)

            Text(art.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(CodexTheme.textPrimary)

            VStack(alignment: .leading, spacing: 14) {
                Text(art.intro)
                    .font(.system(size: 14))
                    .lineSpacing(6)
                    .foregroundStyle(CodexTheme.textSecondary)

                ForEach(art.sections) { sec in
                    Text(sec.heading)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text(sec.body)
                        .font(.system(size: 14))
                        .lineSpacing(6)
                        .foregroundStyle(CodexTheme.textSecondary)
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CodexTheme.blue)

                    Text(art.takeaway)
                        .font(.system(size: 13, weight: .medium))
                        .lineSpacing(5)
                        .foregroundStyle(Color(hex: 0x1E40AF))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.blueSoft))

                Text("边界与拓展提示：\(art.boundaryNote)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textTertiary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 4. Terminal Board & Ownership Claim Panel

    private var notesPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: 0xFF5F56)).frame(width: 10, height: 10)
                        Circle().fill(Color(hex: 0xFFBD2E)).frame(width: 10, height: 10)
                        Circle().fill(Color(hex: 0x27C93F)).frame(width: 10, height: 10)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Image(systemName: "terminal")
                            .font(.system(size: 10))
                        Text("tutor-board ~ \(teacher.currentCourse.id)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(Color(hex: 0x94A3B8))

                    Spacer()

                    HStack(spacing: 5) {
                        Circle()
                            .fill(CodexTheme.accent)
                            .frame(width: 6, height: 6)
                        Text("LIVE SYNC")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(CodexTheme.accent)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Color(hex: 0x18181B))

                Divider().background(Color(hex: 0x27272A))

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(teacher.currentBoard.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .top, spacing: 12) {
                            Text(String(format: "%2d", index + 1))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(hex: 0x52525B))
                                .frame(width: 20, alignment: .trailing)

                            Text(styledTerminalLine(line))
                                .font(.system(size: 12.5, design: .monospaced))
                                .lineSpacing(4)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x09090B))
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0x27272A), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)

            Card {
                LabelView(text: "R5 先预测再验真沙盒 (Predict-Then-Verify)", badge: "核心教学法", badgeColor: CodexTheme.blue)
                Text("不直接背结论：先选择或说出你对当前场景运行结果/案例走向的预测，再点击「运行验真」用真实日志或泛音核对。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                HStack(spacing: 8) {
                    ForEach(sandboxPredictions(for: teacher.currentCourse.category), id: \.self) { pred in
                        Button(action: { teacher.runVerificationSandbox(prediction: pred) }) {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10))
                                Text("预测：\(pred)")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(CodexTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(accent: true) {
                LabelView(text: "学习成果归属认领 (Ownership Claim)", badge: "防假性学会", badgeColor: CodexTheme.accent)
                Text("明确区分「你自己独立完成的核心部分」与「老师提供的辅助脚手架」：")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Text("🙋‍♂️ 学生亲手完成")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(CodexTheme.accent)
                            .frame(width: 105, alignment: .leading)
                        Text(teacher.currentCourse.ownership.studentClaimedWork)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                    }
                    Divider()
                    HStack(alignment: .top, spacing: 8) {
                        Text("🤖 老师提供脚手架")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(CodexTheme.textSecondary)
                            .frame(width: 105, alignment: .leading)
                        Text(teacher.currentCourse.ownership.tutorScaffoldedWork)
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
            }
        }
    }

    private func styledTerminalLine(_ line: String) -> AttributedString {
        var str = AttributedString(line)
        if line.hasPrefix("$") {
            str.foregroundColor = Color(hex: 0x38BDF8)
        } else if line.contains("✅") || line.contains("💡") {
            str.foregroundColor = Color(hex: 0x34D399)
        } else if line.hasPrefix("//") {
            str.foregroundColor = Color(hex: 0x71717A)
        } else if line.contains("：") || line.contains("🧩") || line.contains("⚠️") {
            str.foregroundColor = Color(hex: 0xFBBF24)
        } else {
            str.foregroundColor = Color(hex: 0xE4E4E7)
        }
        return str
    }

    private func sandboxPredictions(for category: SubjectCategory) -> [String] {
        switch category {
        case .coding:
            return ["删缓存后下次读才回源，最终一致", "每次改库都写缓存，高并发必串数据"]
        case .english:
            return ["scrutinize 只能用于严肃逐字审查", "scrutinize 可以随便替换 look at"]
        case .music:
            return ["加七音 B4 后带都市爵士悬浮感", "和普通大三和弦听感完全一样"]
        case .science:
            return ["导数为0但左右同号，是拐点非极值", "只要导数为0就一定是极值点"]
        default:
            return ["三要件齐备，丙依法善意取得所有权", "甲可以直接向不知情的丙夺回手表"]
        }
    }

    // MARK: - 5. Resources & Course Pack Panel

    private var filesPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                LabelView(
                    text: "开课准备台 · 预置资料库与章节起点选择",
                    badge: teacher.isCourseReady ? "已就绪 · \(teacher.materialChapters.count) 章" : "请先选资料或导入文件",
                    badgeColor: teacher.isCourseReady ? CodexTheme.accent : CodexTheme.amber
                )
                Text("切换新学科时不自动开讲：你可以先一键装载预置资料包（如四级/六级高频词、纽约时报百日外刊、宋代山水画、民法典案例等）或导入本地讲义，再选择从头开始或指定从某章某节开讲。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PreparedMaterialLibrary.packs(for: teacher.currentCourse.category) + PreparedMaterialLibrary.all.prefix(6)) { pack in
                            Button(action: { teacher.addPreparedMaterial(pack) }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(pack.badge)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(CodexTheme.accent)
                                        Spacer()
                                        Text("\(pack.chapters.count)章")
                                            .font(.system(size: 10))
                                            .foregroundStyle(CodexTheme.textSecondary)
                                    }
                                    Text(pack.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(pack.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(10)
                                .frame(width: 215, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !teacher.materialChapters.isEmpty {
                    Divider()
                    HStack(spacing: 10) {
                        Button(action: { teacher.chooseStartFromBeginning() }) {
                            Text(teacher.startFromBeginning ? "✓ 从第1章从头开讲" : "从第1章从头开讲")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(teacher.startFromBeginning ? .white : CodexTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(teacher.startFromBeginning ? CodexTheme.accent : CodexTheme.surfaceSecondary))
                        }
                        .buttonStyle(.plain)

                        Menu {
                            ForEach(Array(teacher.materialChapters.enumerated()), id: \.element.id) { cIdx, ch in
                                Section("第 \(cIdx + 1) 章 · \(ch.title)") {
                                    ForEach(Array(ch.sections.enumerated()), id: \.offset) { sIdx, sec in
                                        Button("第 \(sIdx + 1) 节 · \(sec)") {
                                            teacher.chooseStart(chapterIndex: cIdx, sectionIndex: sIdx)
                                        }
                                    }
                                }
                            }
                        } label: {
                            Text(teacher.startFromBeginning ? "自定义选择章/节起点 ▾" : "当前起点：第\(teacher.selectedChapterIndex + 1)章第\(teacher.selectedSectionIndex + 1)节 ▾")
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()

                        Button(action: { teacher.startLesson() }) {
                            Text("▶ 按所选起点正式开课")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(accent: true) {
                LabelView(text: "本课学习资料库", badge: "\(teacher.currentCourse.resources.count) 份资料", badgeColor: CodexTheme.accent)

                Text("导入本地讲义（.md / .txt / .pdf）或代码文件后，系统会自动抽取章节与概念，在「知识点梳理」模块生成可视化思维导图。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                VStack(spacing: 8) {
                    ForEach(teacher.currentCourse.resources) { item in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(hex: 0xF4F4F6))
                                    .frame(width: 36, height: 36)
                                Text(icon(for: item.name))
                                    .font(.system(size: 16))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                Text("\(item.kind) · \(item.note)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }

                            Spacer()

                            Button("查看导图") {
                                if !teacher.enabledModules.contains(.knowledgeMap) {
                                    teacher.toggleModule(.knowledgeMap)
                                }
                                teacher.activeModule = .knowledgeMap
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))
                    }
                }

                HStack(spacing: 10) {
                    Button(action: { teacher.importFiles() }) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text("导入资料并自动梳理知识点…")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.generateLessonFromKnowledgeMap() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "waveform.badge.plus")
                                .font(.system(size: 12))
                            Text("将资料导图一键转为语音课")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accentSoft))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
                .padding(.top, 4)
            }

            Card {
                LabelView(text: "开源生态与商业课程包 (.tutorcourse.json)", badge: "跨设备/社区共享", badgeColor: CodexTheme.blue)
                Text("支持将任意学科的知识导图、错题队列与一对一语音脚本打包导出为标准课程包，或导出 Markdown 学习报告至 Obsidian。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                HStack(spacing: 10) {
                    Button("📤 导出当前课程包 (.json)") { teacher.exportCoursePack() }
                        .buttonStyle(.bordered)
                    Button("📥 导入外部课程包 (.json)") { teacher.importCoursePack() }
                        .buttonStyle(.bordered)
                    Button("📝 导出今日学习档案 (.md)") { teacher.exportStudyReportMarkdown() }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    private func icon(for name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") { return "🖼" }
        if lower.hasSuffix(".java") || lower.hasSuffix(".swift") || lower.hasSuffix(".py") { return "⌘" }
        if lower.hasSuffix(".pdf") { return "📕" }
        return "📄"
    }
}

// MARK: - Specialized Module 1: Visual Knowledge Graph View (知识点梳理)

struct KnowledgeGraphView: View {
    @ObservedObject var teacher: Teacher

    private var root: KnowledgeNode { teacher.currentCourse.knowledgeRoot }
    private var selectedNode: KnowledgeNode {
        teacher.findNode(id: teacher.selectedNodeID, in: root) ?? root
    }

    var body: some View {
        let stats = teacher.knowledgeStats()
        return VStack(alignment: .leading, spacing: 14) {
            // Top Mastery Overview Bar
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("可视化知识点梳理导图")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("点击任意知识节点可让老师直接语音精讲、语音抽查，或导入本地资料自动生成新分支。")
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        MasteryStatPill(label: "已掌握", count: stats.mastered, color: CodexTheme.accent, bg: CodexTheme.accentSoft)
                        MasteryStatPill(label: "待清", count: stats.review, color: CodexTheme.amber, bg: CodexTheme.amberSoft)
                        MasteryStatPill(label: "未学", count: stats.unlearned, color: CodexTheme.textSecondary, bg: CodexTheme.surfaceSecondary)
                    }
                }

                HStack(spacing: 10) {
                    Button(action: { teacher.importFiles() }) {
                        Label("导入资料扩充导图…", systemImage: "folder.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.generateLessonFromKnowledgeMap() }) {
                        Label("✨ 按此导图生成一节一对一语音课", systemImage: "sparkles")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CodexTheme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }

            // Interactive Mindmap Tree Canvas (Root -> Branches -> Leaves)
            Card {
                LabelView(text: "思维导图画布 · 主干 → 分支 → 考点", badge: "点击节点互动", badgeColor: CodexTheme.blue)

                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .center, spacing: 36) {
                        // Column 1: Root Course Node
                        MindmapNodeCard(
                            node: root,
                            isRoot: true,
                            isSelected: selectedNode.id == root.id,
                            onSelect: { teacher.selectedNodeID = root.id },
                            onSpeak: { teacher.explainKnowledgeNode(root) },
                            onQuiz: { teacher.quizKnowledgeNode(root) }
                        )
                        .frame(width: 210)

                        // Column 2 & 3: Branches & Leaf Nodes
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(root.children) { branch in
                                HStack(alignment: .center, spacing: 28) {
                                    // Branch connector indicator
                                    HStack(spacing: 0) {
                                        Circle().fill(CodexTheme.accent).frame(width: 6, height: 6)
                                        Rectangle()
                                            .fill(CodexTheme.border)
                                            .frame(width: 22, height: 2)
                                    }

                                    MindmapNodeCard(
                                        node: branch,
                                        isRoot: false,
                                        isSelected: selectedNode.id == branch.id,
                                        onSelect: { teacher.selectedNodeID = branch.id },
                                        onSpeak: { teacher.explainKnowledgeNode(branch) },
                                        onQuiz: { teacher.quizKnowledgeNode(branch) }
                                    )
                                    .frame(width: 230)

                                    if !branch.children.isEmpty {
                                        HStack(spacing: 0) {
                                            Circle().fill(CodexTheme.blue).frame(width: 5, height: 5)
                                            Rectangle()
                                                .fill(CodexTheme.border)
                                                .frame(width: 18, height: 1.5)
                                        }

                                        VStack(alignment: .leading, spacing: 10) {
                                            ForEach(branch.children) { leaf in
                                                MindmapNodeCard(
                                                    node: leaf,
                                                    isRoot: false,
                                                    isSelected: selectedNode.id == leaf.id,
                                                    onSelect: { teacher.selectedNodeID = leaf.id },
                                                    onSpeak: { teacher.explainKnowledgeNode(leaf) },
                                                    onQuiz: { teacher.quizKnowledgeNode(leaf) }
                                                )
                                                .frame(width: 220)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 6)
                }
            }

            // Selected Node Detail & Voice Action Inspector
            Card(accent: true) {
                HStack {
                    LabelView(
                        text: "当前选中节点 · \(selectedNode.title)",
                        badge: selectedNode.mastery.rawValue,
                        badgeColor: masteryColor(selectedNode.mastery)
                    )
                }

                Text(selectedNode.summary)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)

                Text("老师精讲预览：\(selectedNode.explainSpeech)")
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .foregroundStyle(CodexTheme.textSecondary)

                HStack(spacing: 10) {
                    Button(action: { teacher.explainKnowledgeNode(selectedNode) }) {
                        HStack(spacing: 5) {
                            Image(systemName: "speaker.wave.2.fill")
                            Text("🎧 让老师讲透这一点")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.quizKnowledgeNode(selectedNode) }) {
                        HStack(spacing: 5) {
                            Image(systemName: "mic.badge.plus")
                            Text("🎯 语音抽查这一题")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accentSoft))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.cycleNodeMastery(nodeID: selectedNode.id) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("切换状态 (\(selectedNode.mastery.rawValue))")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
                .padding(.top, 4)
            }
        }
    }

    private func masteryColor(_ state: MasteryState) -> Color {
        switch state {
        case .mastered: return CodexTheme.accent
        case .needsReview: return CodexTheme.amber
        case .unlearned: return CodexTheme.textSecondary
        }
    }
}

struct MasteryStatPill: View {
    let label: String
    let count: Int
    let color: Color
    let bg: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(label) \(count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(bg))
    }
}

struct MindmapNodeCard: View {
    let node: KnowledgeNode
    let isRoot: Bool
    let isSelected: Bool
    let onSelect: () -> Void
    let onSpeak: () -> Void
    let onQuiz: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(badgeColor)
                    .frame(width: 7, height: 7)
                Text(node.mastery.rawValue)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(badgeColor)
                Spacer()
                if isRoot {
                    Text("主干")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CodexTheme.blueSoft))
                }
            }

            Text(node.title)
                .font(.system(size: isRoot ? 14 : 13, weight: .bold))
                .foregroundStyle(CodexTheme.textPrimary)
                .lineLimit(2)

            Text(node.summary)
                .font(.system(size: 11))
                .foregroundStyle(CodexTheme.textSecondary)
                .lineLimit(2)

            HStack(spacing: 6) {
                Button(action: onSpeak) {
                    Text("🎧 讲解")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(CodexTheme.surfaceSecondary))
                }
                .buttonStyle(.plain)

                Button(action: onQuiz) {
                    Text("🎯 抽查")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(CodexTheme.accentSoft))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color(hex: 0xF0FDF4) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? CodexTheme.accent : CodexTheme.border, lineWidth: isSelected ? 1.5 : 1)
        )
        .shadow(color: Color.black.opacity(isSelected ? 0.06 : 0.02), radius: 6, y: 2)
        .onTapGesture { onSelect() }
    }

    private var badgeColor: Color {
        switch node.mastery {
        case .mastered: return CodexTheme.accent
        case .needsReview: return CodexTheme.amber
        case .unlearned: return CodexTheme.textTertiary
        }
    }
}

// MARK: - Specialized Module 2: English Vocabulary Test View (单词检测)

struct VocabTestView: View {
    @ObservedObject var teacher: Teacher

    private var cards: [VocabCard] {
        teacher.currentCourse.vocabItems.isEmpty ? BuiltInCourses.englishCourse().vocabItems : teacher.currentCourse.vocabItems
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                LabelView(text: "英语专项 · 核心词根与语境单词检测", badge: "共 \(cards.count) 词", badgeColor: CodexTheme.accent)
                Text("拒绝孤立死背中文词表：每个单词绑定「词根画面 + 真题外刊例句 + 老师语音抽查」。点击「语音抽查」后直接开口回答词义或词根。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)
            }

            ForEach(cards) { card in
                Card {
                    HStack(alignment: .center) {
                        HStack(spacing: 10) {
                            Text(card.word)
                                .font(.system(size: 18, weight: .bold, design: .serif))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Text(card.phonetic)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(CodexTheme.textSecondary)
                            Text(card.pos)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.blue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(CodexTheme.blueSoft))
                        }
                        Spacer()
                        Button(action: { teacher.toggleVocabMastered(card.id) }) {
                            HStack(spacing: 4) {
                                Image(systemName: card.mastered ? "checkmark.circle.fill" : "circle")
                                Text(card.mastered ? "已掌握" : "待巩固")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(card.mastered ? CodexTheme.accent : CodexTheme.amber)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(card.mastered ? CodexTheme.accentSoft : CodexTheme.amberSoft))
                        }
                        .buttonStyle(.plain)
                    }

                    Text(card.meaning)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)

                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.violet)
                        Text("词根拆解：\(card.rootNote)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CodexTheme.violet)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.violetSoft))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.exampleEn)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text(card.exampleZh)
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(.top, 2)

                    HStack(spacing: 10) {
                        Button(action: { teacher.speakVocab(card) }) {
                            Label("🎧 老师发音与词根精讲", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.quizVocab(card) }) {
                            Label("🎯 语音抽查此词", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}

// MARK: - Specialized Module 3: English Reading View (英语文章阅读)

struct EnglishReadingView: View {
    @ObservedObject var teacher: Teacher

    private var passage: EnglishPassage {
        teacher.currentCourse.englishPassage ?? BuiltInCourses.englishCourse().englishPassage!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(passage.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text(passage.sourceBadge)
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()
                    Button(action: { teacher.bilingualMode.toggle() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                            Text(teacher.bilingualMode ? "双语对照模式" : "纯英文沉浸模式")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(CodexTheme.blueSoft))
                    }
                    .buttonStyle(.plain)
                }
            }

            ForEach(Array(passage.paragraphs.enumerated()), id: \.element.id) { idx, para in
                Card {
                    LabelView(text: "Paragraph #0\(idx + 1)", badge: "长难句精析", badgeColor: CodexTheme.blue)

                    Text(para.en)
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .lineSpacing(6)
                        .foregroundStyle(CodexTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if teacher.bilingualMode {
                        Text(para.zh)
                            .font(.system(size: 13.5))
                            .lineSpacing(5)
                            .foregroundStyle(CodexTheme.textSecondary)
                            .padding(.top, 2)
                    }

                    HStack(spacing: 6) {
                        Text("核心词组：")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(CodexTheme.textTertiary)
                        ForEach(para.highlightWords, id: \.self) { w in
                            Text(w)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.accentSoft))
                        }
                    }

                    Text(para.grammarNote)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(hex: 0x1E40AF))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.blueSoft))

                    HStack(spacing: 10) {
                        Button(action: { teacher.speakEnglishParagraph(para) }) {
                            Label("🎧 老师带读并拆解本段", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.quizEnglishParagraph(para) }) {
                            Label("🎯 提问本段核心逻辑", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Specialized Module 4: Music Theory View (乐理学习)

struct MusicTheoryView: View {
    @ObservedObject var teacher: Teacher

    private var theory: MusicTheoryContent {
        teacher.currentCourse.musicTheory ?? BuiltInCourses.musicCourse().musicTheory!
    }

    private let pianoKeys: [(note: String, solfege: String, freq: Double, isBlack: Bool)] = [
        ("C4", "1 Do", 261.63, false),
        ("C#4", "#1", 277.18, true),
        ("D4", "2 Re", 293.66, false),
        ("D#4", "#2", 311.13, true),
        ("E4", "3 Mi", 329.63, false),
        ("F4", "4 Fa", 349.23, false),
        ("F#4", "#4", 369.99, true),
        ("G4", "5 Sol", 392.00, false),
        ("G#4", "#5", 415.30, true),
        ("A4", "6 La", 440.00, false),
        ("A#4", "#6", 466.16, true),
        ("B4", "7 Si", 493.88, false),
        ("C5", "1̇ Do", 523.25, false)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Interactive 13-Key Piano Keyboard
            Card(accent: true) {
                LabelView(text: "互动钢琴与音阶实验室 (24kHz 泛音合成)", badge: "点击琴键即刻发声", badgeColor: CodexTheme.accent)

                Text(theory.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pianoKeys, id: \.note) { key in
                            Button(action: {
                                MusicSynthPlayer.shared.playChord(frequencies: [key.freq], duration: 0.9)
                            }) {
                                VStack(spacing: 6) {
                                    Spacer()
                                    Text(key.note)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(key.isBlack ? .white : CodexTheme.textPrimary)
                                    Text(key.solfege)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(key.isBlack ? Color.white.opacity(0.75) : CodexTheme.textSecondary)
                                }
                                .padding(.bottom, 10)
                                .frame(width: key.isBlack ? 44 : 52, height: key.isBlack ? 86 : 112)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(key.isBlack ? Color(hex: 0x18181B) : Color.white)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(CodexTheme.border, lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            // Chord & Interval Cards
            ForEach(theory.chords) { chord in
                Card {
                    HStack {
                        Text(chord.name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Spacer()
                        Text(chord.colorTag)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CodexTheme.violet)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(CodexTheme.violetSoft))
                    }

                    HStack(spacing: 16) {
                        Label("音名：\(chord.notesLabel)", systemImage: "music.note")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                        Label("首调简谱：\(chord.jianpu)", systemImage: "number")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                    }

                    Text(chord.staffNote)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))

                    HStack(spacing: 10) {
                        Button(action: {
                            MusicSynthPlayer.shared.playChord(frequencies: chord.frequencies, duration: 1.3)
                        }) {
                            Label("🔊 仅弹奏和弦音响", systemImage: "pianokeys")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.playAndExplainChord(chord) }) {
                            Label("🎧 边弹边听老师讲色彩", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.quizChord(chord) }) {
                            Label("🎯 听音辨和弦抽查", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Specialized Module 5: Song Practice & Metronome View (歌曲练习)

struct SongPracticeView: View {
    @ObservedObject var teacher: Teacher
    @ObservedObject var synth = MusicSynthPlayer.shared

    private var song: SongPracticeContent {
        teacher.currentCourse.songPractice ?? BuiltInCourses.musicCourse().songPractice!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Interactive Metronome Card
            Card(accent: true) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(song.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text(song.keyAndMeter)
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()

                    // 4-Beat Visual Indicator
                    HStack(spacing: 8) {
                        ForEach(1...4, id: \.self) { beat in
                            Circle()
                                .fill(synth.isMetronomeRunning && synth.currentBeat == beat
                                      ? (beat == 1 ? CodexTheme.amber : CodexTheme.accent)
                                      : Color(hex: 0xE4E4E7))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Text("\(beat)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(synth.isMetronomeRunning && synth.currentBeat == beat ? .white : CodexTheme.textSecondary)
                                )
                        }
                    }
                }

                HStack(spacing: 14) {
                    Button(action: { synth.toggleMetronome() }) {
                        HStack(spacing: 6) {
                            Image(systemName: synth.isMetronomeRunning ? "stop.fill" : "metronome.fill")
                            Text(synth.isMetronomeRunning ? "停止节拍器" : "启动节拍器 (\(Int(synth.bpm)) BPM)")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(synth.isMetronomeRunning ? CodexTheme.red : Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)

                    Text("BPM 速度：\(Int(synth.bpm))")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .frame(width: 90, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { synth.bpm },
                            set: { synth.updateBPM($0) }
                        ),
                        in: 60...140,
                        step: 2
                    )
                    .frame(width: 180)

                    Spacer()
                }
            }

            // Phrase-by-Phrase Vocal & Solfege Practice
            ForEach(song.phrases) { phrase in
                Card {
                    LabelView(text: phrase.barRange, badge: "简谱 + 换气记号 (∨)", badgeColor: CodexTheme.accent)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("简谱：\(phrase.jianpu)")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundStyle(CodexTheme.blue)
                        Text("唱词：\(phrase.lyrics)")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CodexTheme.textPrimary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))

                    Text(phrase.breathNote)
                        .font(.system(size: 12.5))
                        .foregroundStyle(CodexTheme.textSecondary)

                    HStack(spacing: 10) {
                        Button(action: {
                            let notes = phrase.melody.map { ($0.freq, $0.duration) }
                            synth.playMelody(notes: notes)
                        }) {
                            Label("🎵 播放本句示范旋律", systemImage: "play.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.coachSongPhrase(phrase) }) {
                            Label("🎤 老师示范讲唱法并听我跟练", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Bottom Voice-First Immersive Reply Bar

struct ImmersiveVoiceReplyBar: View {
    @ObservedObject var teacher: Teacher

    private var activeSamples: [String] {
        if !teacher.customSampleAnswers.isEmpty {
            return teacher.customSampleAnswers
        }
        if !teacher.current.sampleVoiceAnswers.isEmpty {
            return teacher.current.sampleVoiceAnswers
        }
        return ["我理解了这步的核心因果链，继续下一步", "我想先听一个生活类比"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top row: Voice Mode Switcher + Live Speech Status + Quick Actions
            HStack(spacing: 10) {
                // Mode toggle pill: Auto Hands-Free vs Push-To-Talk
                Menu {
                    ForEach(VoiceReplyMode.allCases) { mode in
                        Button(action: { teacher.setVoiceReplyMode(mode) }) {
                            HStack {
                                Text(mode.rawValue)
                                if teacher.voiceReplyMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: teacher.voiceReplyMode == .autoHandsFree ? "waveform.badge.mic" : "hand.tap.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                        Text(teacher.voiceReplyMode.shortName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Center Voice Live Transcript Capsule
                HStack(spacing: 8) {
                    Circle()
                        .fill(teacher.speechInput.isRecording ? CodexTheme.amber : (teacher.awaiting ? CodexTheme.accent : CodexTheme.textTertiary))
                        .frame(width: 8, height: 8)

                    if !teacher.answerText.isEmpty {
                        Text("🎙 识别中：「\(teacher.answerText)」")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                            .lineLimit(1)
                    } else if teacher.awaiting {
                        Text(teacher.speechInput.permissionNote)
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                            .lineLimit(1)
                    } else {
                        Text("默认全语音互动：老师提问后直接开口回答，或点右侧语音模拟气泡")
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.textTertiary)
                            .lineLimit(1)
                    }

                    Spacer()

                    // Quick simulated voice reply chips (one-click test voice answer)
                    ForEach(activeSamples.prefix(2), id: \.self) { sample in
                        Button(action: { teacher.simulateVoiceReply(sample) }) {
                            HStack(spacing: 3) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 9.5))
                                Text(sample.count > 15 ? String(sample.prefix(15)) + "…" : sample)
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(CodexTheme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                        .help("模拟用语音说出：「\(sample)」")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(CodexTheme.surfaceSecondary.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))

                // Primary Mic / Submit Button
                if teacher.voiceReplyMode == .pushToTalk {
                    Button(action: { teacher.togglePushToTalkRecording() }) {
                        HStack(spacing: 5) {
                            Image(systemName: teacher.speechInput.isRecording ? "stop.circle.fill" : "mic.fill")
                            Text(teacher.speechInput.isRecording ? "说完提交" : "点击说话")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(teacher.speechInput.isRecording ? CodexTheme.amber : Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)
                } else if !teacher.answerText.isEmpty {
                    Button(action: { teacher.submitAnswer() }) {
                        HStack(spacing: 4) {
                            Text("立即发送")
                            Image(systemName: "arrow.up.circle.fill")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accent))
                    }
                    .buttonStyle(.plain)
                }

                // Optional toggle for typing fallback
                Button(action: { teacher.showTypingFallback.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 12))
                        Text(teacher.showTypingFallback ? "收起键盘" : "打字")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(CodexTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("展开或收起备用文字输入框")
            }

            // Collapsible Typing Fallback (Hidden by default to preserve voice-first immersion)
            if teacher.showTypingFallback {
                HStack(spacing: 8) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textTertiary)
                    TextField("备用文字输入：输入回答后按回车提交…", text: $teacher.answerText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .onSubmit { teacher.submitAnswer() }
                    Button("提交 ↵") { teacher.submitAnswer() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0x18181B))
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 11)
        .background(Color.white)
    }
}

// MARK: - Module Customization Sheet (可插拔功能模块管理)

struct ModuleManagerSheet: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("可插拔功能模块管理 · 《\(teacher.currentCourse.name)》")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("自由勾选当前学科顶栏显示的功能模块；切换学科时会自动挂载该学科预设模块。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("恢复学科默认") {
                    teacher.resetDefaultModules()
                }
                .buttonStyle(.bordered)
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))
            }
            .padding(20)

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(LearningModule.allCases) { mod in
                        let isOn = teacher.enabledModules.contains(mod)
                        Button(action: { teacher.toggleModule(mod) }) {
                            HStack(spacing: 12) {
                                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 16))
                                    .foregroundStyle(isOn ? CodexTheme.accent : CodexTheme.textTertiary)

                                Image(systemName: mod.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(mod.rawValue)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(CodexTheme.textPrimary)
                                        Text(mod.groupTitle)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(CodexTheme.textSecondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(CodexTheme.surfaceSecondary))
                                    }
                                    Text(mod.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 9).fill(isOn ? CodexTheme.accentSoft.opacity(0.45) : Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(isOn ? CodexTheme.accent.opacity(0.5) : CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 560, height: 540)
        .background(CodexTheme.canvasBg)
    }
}

// MARK: - New Custom Subject Course Creator Sheet (新建任意学科课程)

struct NewCourseSheet: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var category: SubjectCategory = .science
    @State private var topic: String = ""
    @State private var keyPointsRaw: String = ""
    @State private var selectedModules: Set<LearningModule> = Set(SubjectCategory.science.defaultModules)

    private let quickPresets: [(title: String, cat: SubjectCategory, topic: String, points: String)] = [
        ("高三地理 · 大气环流与季风气候", .humanities, "三圈环流与东亚季风成因", "气压带风带季节移动, 海陆热力性质差异, 季风气候对农业影响"),
        ("大学物理 · 电磁感应与楞次定律", .science, "磁通量变化与感应电流方向判定", "增反减同四字口诀, 阻碍相对运动(来拒去留), 法拉第电磁感应定律 E=nΔΦ/Δt"),
        ("高中化学 · 原电池与电解池原理", .science, "氧化还原反应与电极反应式书写", "负极失电子氧化反应, 阳离子向正极移动, 盐桥作用与电荷守恒"),
        ("中国美术史 · 宋代山水画三远法", .art, "郭熙《林泉高致》高远、深远、平远", "高远之势突兀(仰视), 深远之意重叠(纵深), 平远之意冲融(俯视散点透视)"),
        ("高中古诗文 · 杜甫沉郁顿挫诗风", .humanities, "《登高》意象组合与平仄对仗精析", "风急天高猿啸哀六重意象, 无边落木萧萧下时空张力, 万里悲秋常作客八重悲意")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("新建学科与一对一语音课程")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("支持语数英物化地生政、音乐、美术、法律、计算机等任意学科，自动生成思维导图与苏格拉底问答脚本。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                Button("创建并进入课堂") {
                    let ordered = LearningModule.allCases.filter { selectedModules.contains($0) }
                    teacher.createCustomCourse(
                        name: name,
                        category: category,
                        topic: topic,
                        keyPointsRaw: keyPointsRaw,
                        selectedModules: ordered
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: 0x18181B))
            }
            .padding(20)

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("一键填充全学科示范模板（点击快速填入）：")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(quickPresets, id: \.title) { preset in
                                    Button(action: {
                                        name = preset.title
                                        category = preset.cat
                                        topic = preset.topic
                                        keyPointsRaw = preset.points
                                        selectedModules = Set(preset.cat.defaultModules)
                                    }) {
                                        Text(preset.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(CodexTheme.blue)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(CodexTheme.blueSoft))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("学科分类")
                                .font(.system(size: 12.5, weight: .semibold))
                            Picker("", selection: $category) {
                                ForEach(SubjectCategory.allCases) { cat in
                                    Text(cat.rawValue).tag(cat)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: category) { newCat in
                                selectedModules = Set(newCat.defaultModules)
                            }
                        }
                        .frame(width: 180)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("课程名称")
                                .font(.system(size: 12.5, weight: .semibold))
                            TextField("例如：高三地理 · 大气环流与季风", text: $name)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("本节核心主线 (Topic)")
                            .font(.system(size: 12.5, weight: .semibold))
                        TextField("例如：三圈环流形成机制与季风气候判读", text: $topic)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("初始知识点列表（用逗号或换行分隔，将自动构建可视化思维导图）")
                            .font(.system(size: 12.5, weight: .semibold))
                        TextEditor(text: $keyPointsRaw)
                            .font(.system(size: 12))
                            .frame(height: 74)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("勾选本课程启用的功能模块：")
                            .font(.system(size: 12.5, weight: .semibold))
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(LearningModule.allCases) { mod in
                                let on = selectedModules.contains(mod)
                                Button(action: {
                                    if on && selectedModules.count > 1 {
                                        selectedModules.remove(mod)
                                    } else {
                                        selectedModules.insert(mod)
                                    }
                                }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(on ? CodexTheme.accent : CodexTheme.textTertiary)
                                        Text(mod.rawValue)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(CodexTheme.textPrimary)
                                        Spacer()
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? CodexTheme.accent : CodexTheme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 620, height: 560)
        .background(CodexTheme.canvasBg)
    }
}

// MARK: - Reusable Codex UI Components

struct QuizOptionButton: View {
    let letter: String
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color(hex: 0xF4F4F5))
                        .frame(width: 24, height: 24)
                    Text(letter)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CodexTheme.textPrimary)
                }

                Text(text)
                    .font(.system(size: 13))
                    .foregroundStyle(CodexTheme.textPrimary)

                Spacer()

                HStack(spacing: 3) {
                    Image(systemName: "waveform")
                        .font(.system(size: 10))
                    Text("语音作答")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(CodexTheme.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct Card<Content: View>: View {
    var accent = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent ? CodexTheme.accent.opacity(0.4) : CodexTheme.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.025), radius: 8, x: 0, y: 2)
    }
}

struct LabelView: View {
    let text: String
    let badge: String
    let badgeColor: Color

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CodexTheme.textTertiary)
            Spacer()
            Text(badge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(badgeColor.opacity(0.12)))
        }
    }
}

struct TimelineRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(CodexTheme.accent)
                .frame(width: 52, alignment: .leading)

            Text(detail)
                .font(.system(size: 12.5))
                .foregroundStyle(CodexTheme.textPrimary)

            Spacer()
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CodexTheme.borderSubtle).frame(height: 1)
        }
    }
}

// MARK: - Voice & Commercial/Open-Source Settings Sheet

struct VoiceSettingsView: View {
    @ObservedObject var teacher: Teacher
    @State private var draft: VoiceSettings
    @Environment(\.dismiss) private var dismiss

    init(teacher: Teacher) {
        self.teacher = teacher
        _draft = State(initialValue: teacher.voiceSettings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("老师声音与平台双轨引擎配置")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("默认使用 Apple Silicon MLX 本机 8-bit Breeze TTS 2 引擎（免 Key 离线）；支持平滑扩展商业级 Realtime 接口。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))
            }
            .padding(22)

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(CodexTheme.accentSoft)
                                .frame(width: 38, height: 38)
                            Image(systemName: "cpu")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Breeze-TTS-2-mlx-8bit + Apple Speech ASR")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Text("本机离线神经语音合成与实时语音转写 · 零 API 成本 · 隐私本地留存")
                                .font(.system(size: 11))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }

                        Spacer()

                        HStack(spacing: 5) {
                            Circle().fill(CodexTheme.accent).frame(width: 6, height: 6)
                            Text("本机离线激活")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(CodexTheme.accentSoft))
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("本机 MLX 语音服务端口")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        TextField("http://127.0.0.1:8080", text: $draft.baseURL)
                            .textFieldStyle(.roundedBorder)
                        Text("应用在首次开口时自动拉起本机 MLX 服务，健康检查地址为 /health。")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("老师音色与语气设计 (Voice Design Prompt)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        TextEditor(text: $draft.style)
                            .font(.system(size: 12))
                            .frame(height: 84)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
                        Text("开源与商业化合规说明：本机 Breeze TTS 2 权重适用于个人学习、研究与开源非商业演示；若未来商业化上线收费，可在服务端一键切换为商用授权语音或 OpenAI Realtime / LiveKit 管线。")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: $draft.useDynamicLLM) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("启用本地 Ollama / OpenAI 兼容大模型动态追问（可选）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                Text("关闭时默认使用内置 R1–R7 零延迟规则判分引擎；开启后可连接本地 Ollama 或云端 API 对任意自由回答做实时苏格拉底追问。")
                                    .font(.system(size: 11))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }
                        }
                        .toggleStyle(.switch)

                        if draft.useDynamicLLM {
                            HStack(spacing: 10) {
                                TextField("接口地址 (如 http://127.0.0.1:11434/v1/chat/completions)", text: $draft.llmEndpoint)
                                    .textFieldStyle(.roundedBorder)
                                TextField("模型名 (如 qwen2.5:7b)", text: $draft.llmModel)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 160)
                            }
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))

                    HStack(spacing: 12) {
                        Button(action: { teacher.testVoice(draft) }) {
                            HStack(spacing: 6) {
                                if teacher.voiceBusy {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "play.circle.fill")
                                }
                                Text(teacher.voiceBusy ? "正在合成语音…" : "试听老师声音")
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)
                        .disabled(teacher.voiceBusy)

                        Button("保存配置") {
                            teacher.saveVoiceSettings(draft)
                            dismiss()
                        }
                        .buttonStyle(.bordered)

                        Spacer()
                    }
                }
                .padding(22)
            }
        }
        .frame(width: 590, height: 540)
        .background(CodexTheme.canvasBg)
    }
}

// MARK: - App Entrypoint

@main
struct TutorVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("同桌老师") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1380, height: 860)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        BreezeServer.shared.ensureRunning()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        BreezeServer.shared.ensureRunning()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MusicSynthPlayer.shared.stopMetronome()
        BreezeServer.shared.stop()
    }
}
