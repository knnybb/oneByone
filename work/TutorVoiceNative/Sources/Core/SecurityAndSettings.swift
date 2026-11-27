import Foundation
import Security

func isSecureOrLoopback(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    if scheme == "https" { return true }
    guard scheme == "http", let host = url.host?.lowercased() else { return false }
    return host == "127.0.0.1" || host == "localhost" || host == "::1"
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

enum LessonProviderMode: String, CaseIterable, Codable, Identifiable {
    case scriptedOffline = "scripted"
    case remoteAgent = "remote_agent"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .scriptedOffline: return "脚本引擎（离线兜底）"
        case .remoteAgent: return "Agent 模式（云端大模型 / 远程网关）"
        }
    }

    var shortBadge: String {
        switch self {
        case .scriptedOffline: return "脚本引擎"
        case .remoteAgent: return "Agent · 云端"
        }
    }
}

struct VoiceSettings: Codable {
    var style: String = "A warm, natural, conversational young tutor speaking casually up close in Mandarin, relaxed pacing, gentle breath pauses, friendly and encouraging, never like a news announcer."
    var baseURL: String = "http://127.0.0.1:8080"
    var providerTrack: String = "local_breeze_mlx" // local_breeze_mlx (research-only) or cloud_realtime_pro (commercial)
    var cloudTTSEndpoint: String = ""
    var anchorVoiceID: String = "tutor_warm"
    var colloquialRewrite: Bool = true
    var cfgScale: String = "1.0"
    var hasCustomCFG: Bool = false
    var temperature: String = "0.85"
    var topP: String = "0.92"
    var speechRate: Double = 1.00
    var pitchSemitones: Double = 0.0
    var intonation: Double = 0.85
    var volume: Double = 1.00
    var tonePresetName: String = "温和同桌"
    var lessonProviderMode: LessonProviderMode = .scriptedOffline
    var agentTurnEndpoint: String = ""
    var sessionToken: String = ""
    var useDynamicLLM: Bool = false
    var llmProviderID: String = ""
    var llmEndpoint: String = "http://127.0.0.1:11434/v1/chat/completions"
    var llmModel: String = "qwen3:8b"
    var llmAPIKey: String = ""
    var voiceModelSource: String = "hf_mirror"
    var voiceModelServerURL: String = ""

    init() {}

    enum CodingKeys: String, CodingKey {
        case style, baseURL, providerTrack, cloudTTSEndpoint, anchorVoiceID, colloquialRewrite
        case cfgScale, hasCustomCFG, temperature, topP, speechRate, pitchSemitones, intonation, volume, tonePresetName
        case lessonProviderMode, agentTurnEndpoint, sessionToken
        case useDynamicLLM, llmProviderID, llmEndpoint, llmModel, llmAPIKey
        case voiceModelSource, voiceModelServerURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VoiceSettings()
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? d.style
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? d.baseURL
        providerTrack = try c.decodeIfPresent(String.self, forKey: .providerTrack) ?? d.providerTrack
        cloudTTSEndpoint = try c.decodeIfPresent(String.self, forKey: .cloudTTSEndpoint) ?? d.cloudTTSEndpoint
        anchorVoiceID = try c.decodeIfPresent(String.self, forKey: .anchorVoiceID) ?? d.anchorVoiceID
        colloquialRewrite = try c.decodeIfPresent(Bool.self, forKey: .colloquialRewrite) ?? d.colloquialRewrite
        let decodedCFG = try c.decodeIfPresent(String.self, forKey: .cfgScale)
        let decodedCustomCFG = try c.decodeIfPresent(Bool.self, forKey: .hasCustomCFG)
        if let decodedCustomCFG {
            hasCustomCFG = decodedCustomCFG
            cfgScale = decodedCFG ?? d.cfgScale
        } else {
            // Migrate legacy pre-audit default ("1.8") once to low-latency streaming ("1.0")
            hasCustomCFG = false
            if let decodedCFG, decodedCFG != "1.8" {
                cfgScale = decodedCFG
                hasCustomCFG = true
            } else {
                cfgScale = d.cfgScale
            }
        }
        temperature = try c.decodeIfPresent(String.self, forKey: .temperature) ?? d.temperature
        topP = try c.decodeIfPresent(String.self, forKey: .topP) ?? d.topP
        speechRate = try c.decodeIfPresent(Double.self, forKey: .speechRate) ?? d.speechRate
        pitchSemitones = try c.decodeIfPresent(Double.self, forKey: .pitchSemitones) ?? d.pitchSemitones
        intonation = try c.decodeIfPresent(Double.self, forKey: .intonation) ?? d.intonation
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? d.volume
        tonePresetName = try c.decodeIfPresent(String.self, forKey: .tonePresetName) ?? d.tonePresetName
        lessonProviderMode = try c.decodeIfPresent(LessonProviderMode.self, forKey: .lessonProviderMode) ?? d.lessonProviderMode
        agentTurnEndpoint = try c.decodeIfPresent(String.self, forKey: .agentTurnEndpoint) ?? d.agentTurnEndpoint
        sessionToken = try c.decodeIfPresent(String.self, forKey: .sessionToken) ?? d.sessionToken
        useDynamicLLM = try c.decodeIfPresent(Bool.self, forKey: .useDynamicLLM) ?? d.useDynamicLLM
        llmProviderID = try c.decodeIfPresent(String.self, forKey: .llmProviderID) ?? d.llmProviderID
        llmEndpoint = try c.decodeIfPresent(String.self, forKey: .llmEndpoint) ?? d.llmEndpoint
        llmModel = try c.decodeIfPresent(String.self, forKey: .llmModel) ?? d.llmModel
        llmAPIKey = try c.decodeIfPresent(String.self, forKey: .llmAPIKey) ?? d.llmAPIKey
        voiceModelSource = try c.decodeIfPresent(String.self, forKey: .voiceModelSource) ?? d.voiceModelSource
        voiceModelServerURL = try c.decodeIfPresent(String.self, forKey: .voiceModelServerURL) ?? d.voiceModelServerURL
    }

    func sanitized() -> VoiceSettings {
        var copy = self
        copy.baseURL = copy.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.baseURL.isEmpty { copy.baseURL = "http://127.0.0.1:8080" }
        copy.cloudTTSEndpoint = copy.cloudTTSEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.agentTurnEndpoint = copy.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.llmProviderID = copy.llmProviderID.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.llmEndpoint = copy.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.llmModel = copy.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.voiceModelSource = copy.voiceModelSource.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.voiceModelSource.isEmpty { copy.voiceModelSource = "hf_mirror" }
        copy.voiceModelServerURL = copy.voiceModelServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.speechRate = min(1.60, max(0.60, copy.speechRate))
        copy.pitchSemitones = min(5.0, max(-5.0, copy.pitchSemitones))
        copy.intonation = min(1.50, max(0.0, copy.intonation))
        copy.volume = min(1.0, max(0.15, copy.volume))
        return copy
    }

    func validationErrors() -> [String] {
        var errors: [String] = []
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.isEmpty || URL(string: trimmedBase)?.scheme == nil {
            errors.append("Breeze MLX 地址格式无效（需包含 http:// 或 https://）")
        }
        if providerTrack == "cloud_realtime_pro" {
            let trimmedCloud = cloudTTSEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedCloud.isEmpty {
                errors.append("已选择商用实时语音轨道，请填写云端 TTS 接口地址")
            } else if let url = URL(string: trimmedCloud), !isSecureOrLoopback(url) {
                errors.append("云端 TTS 接口必须使用 HTTPS（或本机回环调试）")
            } else if URL(string: trimmedCloud) == nil {
                errors.append("云端 TTS 接口地址无效")
            }
        }
        if voiceModelSource == VoiceModelDownloadSource.serverHosted.rawValue
            || voiceModelSource == VoiceModelDownloadSource.githubRelease.rawValue {
            let trimmedModelURL = voiceModelServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedModelURL.isEmpty {
                if let url = URL(string: trimmedModelURL),
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https",
                   url.host != nil {
                    if !isSecureOrLoopback(url) {
                        errors.append("本地模型下载服务器必须使用 HTTPS（或本机回环地址）")
                    }
                } else {
                    errors.append("本地模型下载服务器地址格式无效")
                }
            }
        }
        let hasGatewayKey = !llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !sessionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if lessonProviderMode == .remoteAgent {
            let trimmedTurn = agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLLM = llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedTurn.isEmpty && trimmedLLM.isEmpty {
                errors.append("已选择 Agent 模式，请填写 /v1/lesson/turn 或至少一个 ModelGateway 地址")
            } else {
                if !trimmedTurn.isEmpty {
                    if let url = URL(string: trimmedTurn), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil {
                        if !isSecureOrLoopback(url) {
                            errors.append("远程 Agent 接口必须使用 HTTPS（或本机回环地址）")
                        }
                    } else {
                        errors.append("远程 Agent 接口地址无效")
                    }
                }
                if trimmedTurn.isEmpty && !trimmedLLM.isEmpty {
                    if let url = URL(string: trimmedLLM), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil {
                        if !isSecureOrLoopback(url) {
                            errors.append("ModelGateway 接口必须使用 HTTPS（或本机回环地址）")
                        } else if CloudLLMProviderCatalog.isAnthropicMessagesEndpoint(url, llmProviderID: llmProviderID), !hasGatewayKey {
                            errors.append("已选择 Anthropic Claude (/v1/messages)，请填写 API Key")
                        }
                    } else {
                        errors.append("ModelGateway 地址无效")
                    }
                }
            }
        }
        if useDynamicLLM {
            let trimmedLLM = llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmedLLM), !trimmedLLM.isEmpty,
               let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil {
                if !isSecureOrLoopback(url) {
                    errors.append("LLM 接口仅允许 HTTPS 或本机回环地址")
                } else if CloudLLMProviderCatalog.isAnthropicMessagesEndpoint(url, llmProviderID: llmProviderID), !hasGatewayKey {
                    errors.append("使用 Anthropic Claude (/v1/messages) 时请填写 API Key")
                }
            } else {
                errors.append("LLM 接口地址格式无效")
            }
        }
        if Double(cfgScale) == nil || (Double(cfgScale) ?? 0) <= 0 {
            errors.append("CFG Scale 必须为正数（建议 1.2 - 3.0）")
        }
        if let temp = Double(temperature), !(0.0...2.0).contains(temp) {
            errors.append("Temperature 必须在 0.0 到 2.0 之间")
        } else if Double(temperature) == nil {
            errors.append("Temperature 必须为数字")
        }
        if let top = Double(topP), !(0.05...1.0).contains(top) {
            errors.append("Top-P 必须在 0.05 到 1.0 之间")
        } else if Double(topP) == nil {
            errors.append("Top-P 必须为数字")
        }
        return errors
    }
}


enum KeychainStore {
    private static let service = "local.tutorvoice.native"

    static func save(_ value: String, account: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func load(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            return ""
        }
        return value
    }
}

enum VoiceSettingsStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/voice-settings.json")
    }

    static func load(from customFileURL: URL? = nil, useKeychain: Bool = true) -> VoiceSettings {
        let targetURL = customFileURL ?? fileURL
        var settings: VoiceSettings
        if let data = try? Data(contentsOf: targetURL),
           let decoded = try? JSONDecoder().decode(VoiceSettings.self, from: data) {
            settings = decoded
        } else {
            settings = VoiceSettings()
        }
        let legacySession = settings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyApiKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if useKeychain {
            // Load existing Keychain entries first so partial migration never overwrites sibling secrets
            let existingSession = KeychainStore.load(account: "sessionToken")
            let existingApiKey = KeychainStore.load(account: "llmAPIKey")
            settings.sessionToken = legacySession.isEmpty ? existingSession : legacySession
            settings.llmAPIKey = legacyApiKey.isEmpty ? existingApiKey : legacyApiKey

            if !legacySession.isEmpty || !legacyApiKey.isEmpty {
                save(settings, to: targetURL, useKeychain: true)
            }
        }
        return settings.sanitized()
    }

    static func save(_ settings: VoiceSettings, to customFileURL: URL? = nil, useKeychain: Bool = true) {
        let targetURL = customFileURL ?? fileURL
        var sanitized = settings.sanitized()
        if useKeychain {
            KeychainStore.save(sanitized.sessionToken, account: "sessionToken")
            KeychainStore.save(sanitized.llmAPIKey, account: "llmAPIKey")
        }
        sanitized.sessionToken = ""
        sanitized.llmAPIKey = ""
        try? FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(sanitized) else { return }
        try? data.write(to: targetURL, options: [.atomic])
    }
}

