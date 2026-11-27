import Foundation

// MARK: - Curated Cloud & Local LLM Provider Catalog

enum CloudLLMProtocol: String, Codable, Equatable {
    case openAICompatible = "openai_compatible"
    case anthropicMessages = "anthropic_messages"
    case localBackendGateway = "local_backend_gateway"
}

struct CloudLLMModelOption: Identifiable, Hashable {
    let id: String
    let displayName: String
    let summary: String
}

struct CloudLLMProviderPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let badge: String
    let protocolKind: CloudLLMProtocol
    let endpointURL: String
    let apiKeyPlaceholder: String
    let requiresAPIKey: Bool
    let models: [CloudLLMModelOption]
    let defaultModelID: String
}

enum CloudLLMProviderCatalog {
    static let customPresetID = "custom"
    static let local8787PresetID = "local-8787"

    static let allPresets: [CloudLLMProviderPreset] = [
        CloudLLMProviderPreset(
            id: "deepseek",
            name: "DeepSeek 深度求索",
            shortName: "DeepSeek",
            badge: "极速高性价比",
            protocolKind: .openAICompatible,
            endpointURL: "https://api.deepseek.com/chat/completions",
            apiKeyPlaceholder: "sk-...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "deepseek-flash",
                    displayName: "DeepSeek-V4.1-Flash (deepseek-flash)",
                    summary: "官方 V4.1-Flash 极速版 · 1M 上下文（默认推荐）"
                ),
                CloudLLMModelOption(
                    id: "deepseek-v4-pro",
                    displayName: "DeepSeek-V4-Pro",
                    summary: "官方旗舰深度推理与代码模型 · 1M 上下文"
                )
            ],
            defaultModelID: "deepseek-flash"
        ),
        CloudLLMProviderPreset(
            id: "anthropic",
            name: "Anthropic Claude",
            shortName: "Claude",
            badge: "原生 Messages",
            protocolKind: .anthropicMessages,
            endpointURL: "https://api.anthropic.com/v1/messages",
            apiKeyPlaceholder: "sk-ant-...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "claude-sonnet-5-5",
                    displayName: "Claude Sonnet 5.5",
                    summary: "均衡主力 · 启发式教学与推理最佳平衡"
                ),
                CloudLLMModelOption(
                    id: "claude-haiku-5-5",
                    displayName: "Claude Haiku 5.5",
                    summary: "极速轻量 · 高频实时语音低延迟"
                ),
                CloudLLMModelOption(
                    id: "claude-opus-5-5",
                    displayName: "Claude Opus 5.5",
                    summary: "顶级旗舰 · 复杂概念深度追问"
                ),
                CloudLLMModelOption(
                    id: "claude-sonnet-4-6",
                    displayName: "Claude Sonnet 4.6",
                    summary: "4.6 世代均衡主力 · 1M 上下文"
                )
            ],
            defaultModelID: "claude-sonnet-5-5"
        ),
        CloudLLMProviderPreset(
            id: "zhipu",
            name: "智谱 BigModel (GLM)",
            shortName: "智谱 GLM",
            badge: "免费/极速",
            protocolKind: .openAICompatible,
            endpointURL: "https://open.bigmodel.cn/api/paas/v4/chat/completions",
            apiKeyPlaceholder: "填入 BigModel API Key",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "glm-4.7-flash",
                    displayName: "GLM-4.7-Flash",
                    summary: "官方免费/极速主力 · 30B-A3B MoE 低延迟"
                ),
                CloudLLMModelOption(
                    id: "glm-5.3-flash",
                    displayName: "GLM-5.3-Flash",
                    summary: "GLM-5 新一代极速多模态 · 1M 上下文"
                ),
                CloudLLMModelOption(
                    id: "glm-4.7",
                    displayName: "GLM-4.7",
                    summary: "均衡高性能推理与编码模型"
                ),
                CloudLLMModelOption(
                    id: "glm-5.3",
                    displayName: "GLM-5.3",
                    summary: "最新旗舰深度思考模型 · 1M 上下文"
                )
            ],
            defaultModelID: "glm-4.7-flash"
        ),
        CloudLLMProviderPreset(
            id: "qwen",
            name: "阿里云通义千问 (DashScope)",
            shortName: "通义千问",
            badge: "百炼兼容",
            protocolKind: .openAICompatible,
            endpointURL: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
            apiKeyPlaceholder: "sk-...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "qwen3.8-flash",
                    displayName: "Qwen3.8-Flash",
                    summary: "最新主力极速版 · 1M 上下文低延迟"
                ),
                CloudLLMModelOption(
                    id: "qwen-plus",
                    displayName: "Qwen-Plus",
                    summary: "经典均衡主力别名 · 中文语境稳健"
                ),
                CloudLLMModelOption(
                    id: "qwen3.8-max",
                    displayName: "Qwen3.8-Max",
                    summary: "2.4T MoE 旗舰 · 深度工程与学科推理"
                ),
                CloudLLMModelOption(
                    id: "qwen4-max",
                    displayName: "Qwen4-Max",
                    summary: "新一代旗舰多模态推理模型"
                )
            ],
            defaultModelID: "qwen3.8-flash"
        ),
        CloudLLMProviderPreset(
            id: "kimi",
            name: "Moonshot Kimi",
            shortName: "Kimi",
            badge: "长上下文",
            protocolKind: .openAICompatible,
            endpointURL: "https://api.moonshot.cn/v1/chat/completions",
            apiKeyPlaceholder: "sk-...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "kimi-k3.1-pro-highspeed",
                    displayName: "Kimi K3.1 Pro Highspeed",
                    summary: "高速版旗舰 · 2-3 倍推理加速适合语音课"
                ),
                CloudLLMModelOption(
                    id: "kimi-k3.1-pro",
                    displayName: "Kimi K3.1 Pro",
                    summary: "最新 1M 上下文多模态旗舰"
                ),
                CloudLLMModelOption(
                    id: "kimi-k3",
                    displayName: "Kimi K3",
                    summary: "经典 K3 长上下文基础旗舰"
                )
            ],
            defaultModelID: "kimi-k3.1-pro-highspeed"
        ),
        CloudLLMProviderPreset(
            id: "openai",
            name: "OpenAI",
            shortName: "OpenAI",
            badge: "GPT 系列",
            protocolKind: .openAICompatible,
            endpointURL: "https://api.openai.com/v1/chat/completions",
            apiKeyPlaceholder: "sk-...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "gpt-6-luna",
                    displayName: "GPT-6 Luna",
                    summary: "极速轻量主力 · 超低延迟低成本"
                ),
                CloudLLMModelOption(
                    id: "gpt-6.1-terra",
                    displayName: "GPT-6.1 Terra",
                    summary: "高速多模态与清晰讲授均衡版"
                ),
                CloudLLMModelOption(
                    id: "gpt-6.1-sol",
                    displayName: "GPT-6.1 Sol",
                    summary: "主力平衡旗舰 · 复杂教学与推理"
                ),
                CloudLLMModelOption(
                    id: "gpt-6-astra",
                    displayName: "GPT-6 Astra",
                    summary: "顶级前沿旗舰 · 深度推理与工程"
                ),
                CloudLLMModelOption(
                    id: "gpt-5.4-mini",
                    displayName: "GPT-5.4 mini",
                    summary: "5.4 世代经典轻量兼容档"
                )
            ],
            defaultModelID: "gpt-6-luna"
        ),
        CloudLLMProviderPreset(
            id: "gemini",
            name: "Google Gemini",
            shortName: "Gemini",
            badge: "OpenAI 兼容",
            protocolKind: .openAICompatible,
            endpointURL: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
            apiKeyPlaceholder: "AIza...",
            requiresAPIKey: true,
            models: [
                CloudLLMModelOption(
                    id: "gemini-3.8-flash",
                    displayName: "Gemini 3.8 Flash",
                    summary: "GA 主力极速模型 · 1M 上下文"
                ),
                CloudLLMModelOption(
                    id: "gemini-3.5-flash-lite",
                    displayName: "Gemini 3.5 Flash-Lite",
                    summary: "超低延迟轻量高频交互版"
                ),
                CloudLLMModelOption(
                    id: "gemini-4-hydrogen",
                    displayName: "Gemini 4 Hydrogen",
                    summary: "Gemini 4 快速均衡推理模型"
                ),
                CloudLLMModelOption(
                    id: "gemini-4-argon",
                    displayName: "Gemini 4 Argon",
                    summary: "Gemini 4 高阶深度推理模型"
                )
            ],
            defaultModelID: "gemini-3.8-flash"
        ),
        CloudLLMProviderPreset(
            id: "ollama",
            name: "本机 Ollama (11434)",
            shortName: "Ollama",
            badge: "免 Key 离线",
            protocolKind: .openAICompatible,
            endpointURL: "http://127.0.0.1:11434/v1/chat/completions",
            apiKeyPlaceholder: "本机免填 API Key",
            requiresAPIKey: false,
            models: [
                CloudLLMModelOption(
                    id: "qwen3:8b",
                    displayName: "Qwen 3 (8B)",
                    summary: "本机新一代中文口语与双语主力"
                ),
                CloudLLMModelOption(
                    id: "qwen2.5:7b",
                    displayName: "Qwen 2.5 (7B)",
                    summary: "经典本机中文轻量模型"
                ),
                CloudLLMModelOption(
                    id: "deepseek-r1:8b",
                    displayName: "DeepSeek-R1 (8B)",
                    summary: "本机轻量蒸馏推理模型"
                ),
                CloudLLMModelOption(
                    id: "gemma4:12b",
                    displayName: "Gemma 4 (12B)",
                    summary: "Google 轻量开源高质模型"
                ),
                CloudLLMModelOption(
                    id: "llama3.2",
                    displayName: "Llama 3.2 (3B)",
                    summary: "极轻量英文对话与边缘推理"
                )
            ],
            defaultModelID: "qwen3:8b"
        ),
        CloudLLMProviderPreset(
            id: local8787PresetID,
            name: "本地专项网关 (8787)",
            shortName: "8787 网关",
            badge: "托管后端",
            protocolKind: .localBackendGateway,
            endpointURL: "http://127.0.0.1:8787/v1/lesson/turn",
            apiKeyPlaceholder: "可选：透传 GLM/OpenAI Key（留空走本地规则兜底）",
            requiresAPIKey: false,
            models: [
                CloudLLMModelOption(
                    id: "glm-4.7-flash",
                    displayName: "GLM-4.7-Flash",
                    summary: "8787 网关默认透传大模型"
                ),
                CloudLLMModelOption(
                    id: "glm-5.3-flash",
                    displayName: "GLM-5.3-Flash",
                    summary: "8787 网关新一代极速多模态透传"
                )
            ],
            defaultModelID: "glm-4.7-flash"
        ),
        CloudLLMProviderPreset(
            id: customPresetID,
            name: "自定义兼容接口",
            shortName: "自定义",
            badge: "手填 URL",
            protocolKind: .openAICompatible,
            endpointURL: "",
            apiKeyPlaceholder: "填入 API Key（如该网关需要）",
            requiresAPIKey: true,
            models: [],
            defaultModelID: ""
        )
    ]

    static var customPreset: CloudLLMProviderPreset {
        allPresets.last ?? CloudLLMProviderPreset(
            id: customPresetID,
            name: "自定义兼容接口",
            shortName: "自定义",
            badge: "手填 URL",
            protocolKind: .openAICompatible,
            endpointURL: "",
            apiKeyPlaceholder: "填入 API Key（如该网关需要）",
            requiresAPIKey: true,
            models: [],
            defaultModelID: ""
        )
    }

    static func isCustomPreset(_ id: String) -> Bool {
        id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == customPresetID
    }

    static func preset(id: String) -> CloudLLMProviderPreset? {
        let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        return allPresets.first { $0.id.lowercased() == normalized }
    }

    static func matchingPreset(
        agentTurnEndpoint: String,
        llmEndpoint: String,
        llmProviderID: String = ""
    ) -> CloudLLMProviderPreset {
        let trimmedID = llmProviderID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedTurn = agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLLM = llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedID == customPresetID {
            return customPreset
        }

        if !trimmedTurn.isEmpty {
            if isLocal8787TurnEndpoint(trimmedTurn), let localPreset = preset(id: local8787PresetID) {
                return localPreset
            }
            return customPreset
        }

        if !trimmedID.isEmpty, let byID = preset(id: trimmedID) {
            if byID.protocolKind != .localBackendGateway {
                if trimmedLLM.isEmpty || endpoint(trimmedLLM, matchesPresetID: byID.id) {
                    return byID
                }
            }
        }

        if let inferred = inferPresetFromLLMEndpoint(trimmedLLM) {
            return inferred
        }

        return customPreset
    }

    static func resolvedProtocol(
        agentTurnEndpoint: String,
        llmEndpoint: String,
        llmProviderID: String = ""
    ) -> CloudLLMProtocol {
        let trimmedTurn = agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTurn.isEmpty {
            return .localBackendGateway
        }
        let trimmedLLM = llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmedLLM), isAnthropicMessagesEndpoint(url, llmProviderID: llmProviderID) {
            return .anthropicMessages
        }
        if let byID = preset(id: llmProviderID), byID.protocolKind == .anthropicMessages {
            return .anthropicMessages
        }
        return .openAICompatible
    }

    static func isAnthropicMessagesEndpoint(_ url: URL, llmProviderID: String = "") -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host == "api.anthropic.com" || host.hasSuffix(".anthropic.com") {
            return true
        }
        if path.hasSuffix("/v1/messages") || path.hasSuffix("/anthropic/v1/messages") {
            return true
        }
        if let byID = preset(id: llmProviderID), byID.protocolKind == .anthropicMessages {
            return !path.contains("chat/completions")
        }
        return false
    }

    private static func isLocal8787TurnEndpoint(_ endpoint: String) -> Bool {
        guard let url = URL(string: endpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost" || host == "::1" else {
            return false
        }
        return url.port == 8787
    }

    private static func inferPresetFromLLMEndpoint(_ endpoint: String) -> CloudLLMProviderPreset? {
        guard let url = URL(string: endpoint),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        for candidate in allPresets where candidate.protocolKind != .localBackendGateway && !isCustomPreset(candidate.id) {
            if Self.endpoint(endpoint, matchesPresetID: candidate.id) {
                return candidate
            }
        }
        return nil
    }

    private static func endpoint(_ endpoint: String, matchesPresetID presetID: String) -> Bool {
        guard let url = URL(string: endpoint),
              let host = url.host?.lowercased() else {
            return false
        }
        switch presetID {
        case "deepseek":
            return host == "api.deepseek.com" || host.hasSuffix(".deepseek.com")
        case "anthropic":
            return host == "api.anthropic.com" || host.hasSuffix(".anthropic.com")
        case "zhipu":
            return host == "open.bigmodel.cn" || host.hasSuffix(".bigmodel.cn") || host == "api.z.ai" || host.hasSuffix(".z.ai")
        case "qwen":
            return host.contains("dashscope") && host.hasSuffix(".aliyuncs.com")
        case "kimi":
            return host == "api.moonshot.cn" || host == "api.moonshot.ai" || host.hasSuffix(".moonshot.cn") || host.hasSuffix(".moonshot.ai")
        case "openai":
            return host == "api.openai.com" || host.hasSuffix(".openai.com")
        case "gemini":
            return host == "generativelanguage.googleapis.com"
        case "ollama":
            let isLoopback = host == "127.0.0.1" || host == "localhost" || host == "::1"
            return isLoopback && url.port == 11434
        default:
            return false
        }
    }
}
