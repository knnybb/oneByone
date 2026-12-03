import Foundation

// MARK: - TutorRuntime · Guarded Education Agent Kernel (Phase 1)

enum LessonTurnKind: String, Codable {
    case explain
    case grade
    case nodeQuiz
}

enum LessonNextAction: String, Codable {
    case listen
    case advance
    case hold
}

/// Incremental chalkboard payload. The tutor "writes while talking": lines are revealed
/// progressively (`revealIndex`) and can be highlighted / emphasised / struck through.
struct BoardAction: Codable {
    var lines: [String]
    var revealIndex: Int = 0
    var highlightLineIndexes: [Int] = []
    var emphasisTerms: [String] = []
    var strikeLineIndexes: [Int] = []

    init(
        lines: [String],
        revealIndex: Int = 0,
        highlightLineIndexes: [Int] = [],
        emphasisTerms: [String] = [],
        strikeLineIndexes: [Int] = []
    ) {
        self.lines = lines
        self.revealIndex = revealIndex
        self.highlightLineIndexes = highlightLineIndexes
        self.emphasisTerms = emphasisTerms
        self.strikeLineIndexes = strikeLineIndexes
    }

    enum CodingKeys: String, CodingKey {
        case lines, revealIndex, highlightLineIndexes, emphasisTerms, strikeLineIndexes
    }

    /// Backward compatible: older payloads / persisted turns only carry `lines`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lines = try c.decodeIfPresent([String].self, forKey: .lines) ?? []
        revealIndex = try c.decodeIfPresent(Int.self, forKey: .revealIndex) ?? lines.count
        highlightLineIndexes = try c.decodeIfPresent([Int].self, forKey: .highlightLineIndexes) ?? []
        emphasisTerms = try c.decodeIfPresent([String].self, forKey: .emphasisTerms) ?? []
        strikeLineIndexes = try c.decodeIfPresent([Int].self, forKey: .strikeLineIndexes) ?? []
    }

    /// First line index the student should already be able to see.
    var visibleLineCount: Int {
        revealIndex <= 0 ? lines.count : min(max(1, revealIndex), lines.count)
    }
}

struct MasteryDelta: Codable {
    var nodeID: String
    var state: MasteryState
}

struct TTSDirectives: Codable {
    var rate: Double
    var pitchSemitones: Double
    var intonation: Double
    var volume: Double
    var colloquialRewrite: Bool

    static func from(_ settings: VoiceSettings) -> TTSDirectives {
        TTSDirectives(
            rate: settings.speechRate,
            pitchSemitones: settings.pitchSemitones,
            intonation: settings.intonation,
            volume: settings.volume,
            colloquialRewrite: settings.colloquialRewrite
        )
    }
}

struct LessonTurn: Codable {
    var kind: LessonTurnKind
    var speech: String
    var board: BoardAction?
    var nextAction: LessonNextAction
    var masteryDeltas: [MasteryDelta]
    var expectedConcepts: [String]
    var confidence: Double
    var tts: TTSDirectives
    var evidence: [String]
    var clearWrongQuestion: Bool
    var clearCustomQuiz: Bool
    var advanceDelay: TimeInterval
    var estimatedTokens: Int = 0
    var providerName: String = "scripted"
    var accepted: Bool? = nil
    var partialHits: [String] = []
    var missingConcepts: [String] = []
    var rStage: String = ""
    var errorType: String = ""
    var scaffoldLevel: Int = 0
    var replaced: Bool = false
    /// Contract v2: `"explain"` / `"ask"` / `"transition"` / `"recap"` (empty = unclassified).
    var mode: String = ""
    /// Contract v2: optional line-reveal schedule for streaming chalkboard playback.
    var revealPlan: [Int] = []

    init(
        kind: LessonTurnKind,
        speech: String,
        board: BoardAction?,
        nextAction: LessonNextAction,
        masteryDeltas: [MasteryDelta],
        expectedConcepts: [String],
        confidence: Double,
        tts: TTSDirectives,
        evidence: [String],
        clearWrongQuestion: Bool,
        clearCustomQuiz: Bool,
        advanceDelay: TimeInterval,
        estimatedTokens: Int = 0,
        providerName: String = "scripted",
        accepted: Bool? = nil,
        partialHits: [String] = [],
        missingConcepts: [String] = [],
        rStage: String = "",
        errorType: String = "",
        scaffoldLevel: Int = 0,
        replaced: Bool = false,
        mode: String = "",
        revealPlan: [Int] = []
    ) {
        self.kind = kind
        self.speech = speech
        self.board = board
        self.nextAction = nextAction
        self.masteryDeltas = masteryDeltas
        self.expectedConcepts = expectedConcepts
        self.confidence = confidence
        self.tts = tts
        self.evidence = evidence
        self.clearWrongQuestion = clearWrongQuestion
        self.clearCustomQuiz = clearCustomQuiz
        self.advanceDelay = advanceDelay
        self.estimatedTokens = estimatedTokens
        self.providerName = providerName
        self.accepted = accepted
        self.partialHits = partialHits
        self.missingConcepts = missingConcepts
        self.rStage = rStage
        self.errorType = errorType
        self.scaffoldLevel = scaffoldLevel
        self.replaced = replaced
        self.mode = mode
        self.revealPlan = revealPlan
    }

    /// Contract v2 alias: the wire/backend name for the chalkboard payload is `boardAction`;
    /// Swift keeps the historical `board` field, so both names stay in sync.
    var boardAction: BoardAction? {
        get { board }
        set { board = newValue }
    }

    enum CodingKeys: String, CodingKey {
        case kind, speech, board, nextAction, masteryDeltas, expectedConcepts, confidence, tts
        case evidence, clearWrongQuestion, clearCustomQuiz, advanceDelay, estimatedTokens
        case providerName, accepted, partialHits, missingConcepts, rStage, errorType, scaffoldLevel, replaced
        case mode, revealPlan
    }

    /// Contract v2 wire alias used only while decoding the backend payload.
    private enum WireAliasKeys: String, CodingKey {
        case boardAction
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(LessonTurnKind.self, forKey: .kind)
        speech = try c.decode(String.self, forKey: .speech)
        board = try c.decodeIfPresent(BoardAction.self, forKey: .board)
        if board == nil {
            // Contract v2 wire alias: the backend emits `boardAction`.
            let alias = try decoder.container(keyedBy: WireAliasKeys.self)
            board = try alias.decodeIfPresent(BoardAction.self, forKey: .boardAction)
        }
        nextAction = try c.decode(LessonNextAction.self, forKey: .nextAction)
        masteryDeltas = try c.decodeIfPresent([MasteryDelta].self, forKey: .masteryDeltas) ?? []
        expectedConcepts = try c.decodeIfPresent([String].self, forKey: .expectedConcepts) ?? []
        confidence = try c.decode(Double.self, forKey: .confidence)
        tts = try c.decode(TTSDirectives.self, forKey: .tts)
        evidence = try c.decodeIfPresent([String].self, forKey: .evidence) ?? []
        clearWrongQuestion = try c.decodeIfPresent(Bool.self, forKey: .clearWrongQuestion) ?? false
        clearCustomQuiz = try c.decodeIfPresent(Bool.self, forKey: .clearCustomQuiz) ?? false
        advanceDelay = try c.decodeIfPresent(TimeInterval.self, forKey: .advanceDelay) ?? 0.85
        estimatedTokens = try c.decodeIfPresent(Int.self, forKey: .estimatedTokens) ?? 0
        providerName = try c.decodeIfPresent(String.self, forKey: .providerName) ?? "scripted"
        accepted = try c.decodeIfPresent(Bool.self, forKey: .accepted)
        partialHits = try c.decodeIfPresent([String].self, forKey: .partialHits) ?? []
        missingConcepts = try c.decodeIfPresent([String].self, forKey: .missingConcepts) ?? []
        rStage = try c.decodeIfPresent(String.self, forKey: .rStage) ?? ""
        errorType = try c.decodeIfPresent(String.self, forKey: .errorType) ?? ""
        scaffoldLevel = try c.decodeIfPresent(Int.self, forKey: .scaffoldLevel) ?? 0
        replaced = try c.decodeIfPresent(Bool.self, forKey: .replaced) ?? false
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? ""
        revealPlan = try c.decodeIfPresent([Int].self, forKey: .revealPlan) ?? []
    }
}

struct DialogueEntry: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var role: String // "tutor" | "student"
    var content: String
    var timestamp: String = TutorEventLog.isoString()
}

enum StudentClassroomIntent: String, Equatable {
    case substantive
    case confusion
    case analogyRequest
    case repeatRequest
    case tutorIdentity
    case skipRequest

    /// Classifies conversational classroom intents (confusion, analogy request, meta chat, skip)
    /// before treating an utterance as a wrong rubric attempt.
    static func detect(from rawAnswer: String) -> StudentClassroomIntent {
        let lower = rawAnswer
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !lower.isEmpty else { return .confusion }

        let skipSignals = ["跳过", "下一题", "下一节", "先过", "换一题"]
        if skipSignals.contains(where: { lower.contains($0) }) && lower.count <= 32 {
            return .skipRequest
        }
        let repeatSignals = ["重复", "再说一遍", "再念一遍", "没听清", "刚刚问什么", "问题是什么"]
        if repeatSignals.contains(where: { lower.contains($0) }) && lower.count <= 36 {
            return .repeatRequest
        }
        let analogySignals = ["举个例子", "打个比方", "类比", "具体例子", "举个生活", "换个说法"]
        if analogySignals.contains(where: { lower.contains($0) }) && lower.count <= 42 {
            return .analogyRequest
        }
        let identitySignals = ["你是谁", "你叫什么", "在吗", "你好老师", "老师你好"]
        if identitySignals.contains(where: { lower.contains($0) }) && lower.count <= 24 {
            return .tutorIdentity
        }
        let confusionSignals = [
            "没听懂", "听不懂", "看不懂", "不懂", "不知道", "我不会", "还不会", "不太会",
            "真不会", "不会做", "不会写", "不会答", "不会算", "没理解", "好难", "太抽象",
            "再讲讲", "讲慢", "提示一下", "给个提示"
        ]
        let longHelpSignals = ["再讲讲", "讲慢", "提示一下", "给个提示", "还是没听懂", "能再解释"]
        if (lower == "不会" || lower.hasSuffix("不会") || (confusionSignals.contains(where: { lower.contains($0) }) && lower.count <= 24) || (longHelpSignals.contains(where: { lower.contains($0) }) && lower.count <= 42)) {
            return .confusion
        }
        return .substantive
    }
}

struct LessonContext: Codable {
    var courseID: String
    var courseName: String
    var subjectCategory: String = ""
    var stepIndex: Int
    var stepCount: Int
    var step: LessonStep?
    var visualLines: [String]
    var studentAnswer: String
    var customQuiz: CustomQuizContext?
    var dueWrongQuestionID: String? = nil
    var useDynamicLLM: Bool
    var dialogueHistory: [DialogueEntry] = []
    var attemptCount: Int = 1
    var masterySummary: String = ""
    var materialExcerpt: String = ""
    /// Contract v2: `"explain"` / `"ask"` / `"transition"` / `"recap"`.
    var mode: String = "ask"
    /// Contract v2: what is already on the chalkboard (so the tutor writes incrementally).
    var boardLines: [String] = []
    /// Contract v2: carried forward from the previous turn so the tutor does not re-probe solved concepts.
    var recentPartialHits: [String] = []
    var recentMissingConcepts: [String] = []
    /// Contract v2: how many hint rungs the student already consumed (0 = none, 3 = answer revealed).
    var hitHintRungs: Int = 0
    /// Contract v4: recurring error-type histogram for the current course (`errorType` → count).
    var errorGene: [String: Int] = [:]

    init(
        courseID: String,
        courseName: String,
        subjectCategory: String = "",
        stepIndex: Int,
        stepCount: Int,
        step: LessonStep?,
        visualLines: [String],
        studentAnswer: String,
        customQuiz: CustomQuizContext?,
        dueWrongQuestionID: String? = nil,
        useDynamicLLM: Bool,
        dialogueHistory: [DialogueEntry] = [],
        attemptCount: Int = 1,
        masterySummary: String = "",
        materialExcerpt: String = "",
        mode: String = "ask",
        boardLines: [String] = [],
        recentPartialHits: [String] = [],
        recentMissingConcepts: [String] = [],
        hitHintRungs: Int = 0,
        errorGene: [String: Int] = [:]
    ) {
        self.courseID = courseID
        self.courseName = courseName
        self.subjectCategory = subjectCategory
        self.stepIndex = stepIndex
        self.stepCount = stepCount
        self.step = step
        self.visualLines = visualLines
        self.studentAnswer = studentAnswer
        self.customQuiz = customQuiz
        self.dueWrongQuestionID = dueWrongQuestionID
        self.useDynamicLLM = useDynamicLLM
        self.dialogueHistory = dialogueHistory
        self.attemptCount = max(1, attemptCount)
        self.masterySummary = masterySummary
        self.materialExcerpt = materialExcerpt
        self.mode = mode
        self.boardLines = boardLines
        self.recentPartialHits = recentPartialHits
        self.recentMissingConcepts = recentMissingConcepts
        self.hitHintRungs = hitHintRungs
        self.errorGene = errorGene
    }

    enum CodingKeys: String, CodingKey {
        case courseID, courseName, subjectCategory, stepIndex, stepCount, step, visualLines
        case studentAnswer, customQuiz, dueWrongQuestionID, useDynamicLLM, dialogueHistory
        case attemptCount, masterySummary, materialExcerpt
        case mode, boardLines, recentPartialHits, recentMissingConcepts, hitHintRungs
        case errorGene
    }

    /// Backward compatible decoding: every contract-v2/v4 field is optional on the wire.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        courseID = try c.decode(String.self, forKey: .courseID)
        courseName = try c.decode(String.self, forKey: .courseName)
        subjectCategory = try c.decodeIfPresent(String.self, forKey: .subjectCategory) ?? ""
        stepIndex = try c.decode(Int.self, forKey: .stepIndex)
        stepCount = try c.decodeIfPresent(Int.self, forKey: .stepCount) ?? 0
        step = try c.decodeIfPresent(LessonStep.self, forKey: .step)
        visualLines = try c.decodeIfPresent([String].self, forKey: .visualLines) ?? []
        studentAnswer = try c.decodeIfPresent(String.self, forKey: .studentAnswer) ?? ""
        customQuiz = try c.decodeIfPresent(CustomQuizContext.self, forKey: .customQuiz)
        dueWrongQuestionID = try c.decodeIfPresent(String.self, forKey: .dueWrongQuestionID)
        useDynamicLLM = try c.decodeIfPresent(Bool.self, forKey: .useDynamicLLM) ?? false
        dialogueHistory = try c.decodeIfPresent([DialogueEntry].self, forKey: .dialogueHistory) ?? []
        attemptCount = max(1, try c.decodeIfPresent(Int.self, forKey: .attemptCount) ?? 1)
        masterySummary = try c.decodeIfPresent(String.self, forKey: .masterySummary) ?? ""
        materialExcerpt = try c.decodeIfPresent(String.self, forKey: .materialExcerpt) ?? ""
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "ask"
        boardLines = try c.decodeIfPresent([String].self, forKey: .boardLines) ?? []
        recentPartialHits = try c.decodeIfPresent([String].self, forKey: .recentPartialHits) ?? []
        recentMissingConcepts = try c.decodeIfPresent([String].self, forKey: .recentMissingConcepts) ?? []
        hitHintRungs = try c.decodeIfPresent(Int.self, forKey: .hitHintRungs) ?? 0
        errorGene = try c.decodeIfPresent([String: Int].self, forKey: .errorGene) ?? [:]
    }
}

struct CustomQuizContext: Codable {
    var question: String = ""
    var expectedKeywords: [String]
    var rightResponse: String
    var wrongResponse: String
    var nodeID: String?
    var sampleAnswers: [String]

    init(
        question: String = "",
        expectedKeywords: [String],
        rightResponse: String,
        wrongResponse: String,
        nodeID: String?,
        sampleAnswers: [String]
    ) {
        self.question = question
        self.expectedKeywords = expectedKeywords
        self.rightResponse = rightResponse
        self.wrongResponse = wrongResponse
        self.nodeID = nodeID
        self.sampleAnswers = sampleAnswers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        question = try c.decodeIfPresent(String.self, forKey: .question) ?? ""
        expectedKeywords = try c.decodeIfPresent([String].self, forKey: .expectedKeywords) ?? []
        rightResponse = try c.decode(String.self, forKey: .rightResponse)
        wrongResponse = try c.decode(String.self, forKey: .wrongResponse)
        nodeID = try c.decodeIfPresent(String.self, forKey: .nodeID)
        sampleAnswers = try c.decodeIfPresent([String].self, forKey: .sampleAnswers) ?? []
    }
}

struct LessonRuntimeEvent: Codable {
    var id: String
    var timestamp: String
    var courseID: String
    var courseName: String
    var stepIndex: Int
    var stepCount: Int
    var kind: String
    var policy: String
    var accepted: Bool?
    var confidence: Double
    var nextAction: String
    var speech: String
    var boardLines: [String]
    var expectedConcepts: [String]
    var evidence: [String]
    var masteryDeltas: [MasteryDelta]
    var latencyMs: Double
    var fallbackReason: String
    var visualLines: [String]
    var studentAnswer: String
    var tts: TTSDirectives
    var estimatedTokens: Int = 0

    init(
        id: String,
        timestamp: String,
        courseID: String,
        courseName: String,
        stepIndex: Int,
        stepCount: Int,
        kind: String,
        policy: String,
        accepted: Bool?,
        confidence: Double,
        nextAction: String,
        speech: String,
        boardLines: [String],
        expectedConcepts: [String],
        evidence: [String],
        masteryDeltas: [MasteryDelta],
        latencyMs: Double,
        fallbackReason: String,
        visualLines: [String],
        studentAnswer: String,
        tts: TTSDirectives,
        estimatedTokens: Int = 0
    ) {
        self.id = id
        self.timestamp = timestamp
        self.courseID = courseID
        self.courseName = courseName
        self.stepIndex = stepIndex
        self.stepCount = stepCount
        self.kind = kind
        self.policy = policy
        self.accepted = accepted
        self.confidence = confidence
        self.nextAction = nextAction
        self.speech = speech
        self.boardLines = boardLines
        self.expectedConcepts = expectedConcepts
        self.evidence = evidence
        self.masteryDeltas = masteryDeltas
        self.latencyMs = latencyMs
        self.fallbackReason = fallbackReason
        self.visualLines = visualLines
        self.studentAnswer = studentAnswer
        self.tts = tts
        self.estimatedTokens = estimatedTokens
    }

    enum CodingKeys: String, CodingKey {
        case id, timestamp, courseID, courseName, stepIndex, stepCount, kind, policy
        case accepted, confidence, nextAction, speech, boardLines, expectedConcepts, evidence
        case masteryDeltas, latencyMs, fallbackReason, visualLines, studentAnswer, tts, estimatedTokens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        timestamp = try c.decode(String.self, forKey: .timestamp)
        courseID = try c.decode(String.self, forKey: .courseID)
        courseName = try c.decode(String.self, forKey: .courseName)
        stepIndex = try c.decode(Int.self, forKey: .stepIndex)
        stepCount = try c.decode(Int.self, forKey: .stepCount)
        kind = try c.decode(String.self, forKey: .kind)
        policy = try c.decode(String.self, forKey: .policy)
        accepted = try c.decodeIfPresent(Bool.self, forKey: .accepted)
        confidence = try c.decode(Double.self, forKey: .confidence)
        nextAction = try c.decode(String.self, forKey: .nextAction)
        speech = try c.decode(String.self, forKey: .speech)
        boardLines = try c.decodeIfPresent([String].self, forKey: .boardLines) ?? []
        expectedConcepts = try c.decodeIfPresent([String].self, forKey: .expectedConcepts) ?? []
        evidence = try c.decodeIfPresent([String].self, forKey: .evidence) ?? []
        masteryDeltas = try c.decodeIfPresent([MasteryDelta].self, forKey: .masteryDeltas) ?? []
        latencyMs = try c.decodeIfPresent(Double.self, forKey: .latencyMs) ?? 0
        fallbackReason = try c.decodeIfPresent(String.self, forKey: .fallbackReason) ?? ""
        visualLines = try c.decodeIfPresent([String].self, forKey: .visualLines) ?? []
        studentAnswer = try c.decodeIfPresent(String.self, forKey: .studentAnswer) ?? ""
        tts = try c.decode(TTSDirectives.self, forKey: .tts)
        estimatedTokens = try c.decodeIfPresent(Int.self, forKey: .estimatedTokens) ?? 0
    }
}

protocol LessonPolicy {
    var policyID: String { get }
    func decide(context: LessonContext) -> LessonTurn
}

protocol Grader {
    func grade(answer: String, expectedKeywords: [String]) -> Bool
}

protocol Planner {
    func buildSteps(materials: [PreparedCourseMaterial]) -> [LessonStep]
}

protocol Curriculum {
    func nextAction(for turn: LessonTurn) -> LessonNextAction
    func scheduleReview(item: WrongQuestionItem, accepted: Bool, now: Date) -> WrongQuestionItem
    func prioritizeDue(_ items: [WrongQuestionItem], now: Date) -> [WrongQuestionItem]
}

protocol VoiceDirector {
    func directives(for turn: LessonTurn) -> TTSDirectives
}

protocol Guardian {
    func validate(_ turn: LessonTurn) -> LessonTurn
    func validate(_ turn: LessonTurn, context: LessonContext) -> LessonTurn
}

struct GradingEvaluation: Equatable {
    let accepted: Bool
    let positiveHits: [String]
    let negatedHits: [String]
    let partialHits: [String]
    let missingConcepts: [String]
    let carriedHits: [String]

    init(
        accepted: Bool,
        positiveHits: [String],
        negatedHits: [String],
        partialHits: [String]? = nil,
        missingConcepts: [String] = [],
        carriedHits: [String] = []
    ) {
        self.accepted = accepted
        self.positiveHits = positiveHits
        self.negatedHits = negatedHits
        self.partialHits = partialHits ?? (accepted ? [] : positiveHits)
        self.missingConcepts = missingConcepts
        self.carriedHits = carriedHits
    }
}

struct ScriptedGrader: Grader {
    private static let ignoranceMarkers = [
        "不懂", "不知道", "不清楚", "不了解", "不明白",
        "没听懂", "没理解", "没记住", "记不清", "不记得",
        "忘了", "忘记", "不会写", "不会算", "不会答", "不会用", "不掌握",
        "don't know", "do not know", "no idea", "not sure", "don't understand"
    ]

    private static let causalDenialPrefixes = [
        "不会打到", "不会打", "不打到", "不经过", "不会触发", "不触发",
        "不需要", "不用", "不是因为", "并不是", "并没有", "并不", "并未",
        "完全不", "根本没", "根本不是", "绝对不是", "绝不", "不可能", "不存在",
        "毫无", "没有", "不能", "无法", "不会", "并非",
        "不具备", "不构成", "不满足", "不包含"
    ]

    private static let tightDenialPrefixes = [
        "不是", "并非", "非得", "不走", "不到", "不进", "没用到", "没走", "没有用", "不对"
    ]

    private static let protectivePrefixes = [
        "避免", "防止", "杜绝", "以免", "免于", "不至于"
    ]

    private static let denialSuffixes = [
        "无关", "没关系", "没啥关系", "没用", "没有用", "不需要", "不用", "不存在", "无效",
        "不具备", "不构成", "不满足", "不包含", "不成立", "不对", "有误", "是错的", "不重要"
    ]

    private static let waterStopKeywords: Set<String> = [
        "是", "的", "了", "呢", "啊", "能", "会", "有", "在", "和", "与", "把", "被", "对", "向", "从", "到",
        "因为", "所以", "可以", "能够", "核心", "原理", "概念", "就是", "这个", "那个",
        "什么", "如何", "怎么", "以及", "或者", "如果", "虽然", "但是", "不过", "而且",
        "问题", "方法", "过程", "结果", "内容", "主要", "一般", "通常", "基本", "机制",
        "条件", "原因", "情况", "作用", "影响", "特点", "表现", "部分", "方面", "之间",
        "觉得", "认为", "知道", "例子",
        "is", "are", "was", "were", "the", "a", "an", "and", "or", "to", "of", "in",
        "on", "for", "with", "that", "this", "it"
    ]

    private static let fillerTokens: [String] = [
        "必须", "一定要", "应该", "需要", "这个", "那个", "这些", "那些",
        "的", "了", "是", "会", "能", "要", "就", "都", "也", "而", "且", "并",
        "把", "被", "对于", "关于", "我们", "它", "其"
    ]

    private static let conceptSynonyms: [String: [String]] = [
        "幂等": ["幂等性", "idempotent", "删一次和删两次一样", "执行多次结果一样", "重复删除一致"],
        "写多读少": ["读少写多", "没人查", "没人读", "无人读取", "懒加载", "按需回源", "推迟到有人读", "无效写"],
        "先改库": ["先更新数据库", "先写库", "先改数据库", "更新数据库", "先写数据库"],
        "再删缓存": ["再删除缓存", "删除缓存", "删缓存"],
        "并发读": ["读请求夹在中间", "并发读取", "读回填", "并发读请求"],
        "没人查": ["没人读", "没人看", "无人读取", "没人来查", "没有读"],
        "没人读": ["没人查", "没人看", "无人读取", "没人来查"],
        "无人读取": ["没人读", "没人查", "没人看"],
        "旧缓存": ["旧值", "旧数据", "脏数据", "脏值"],
        "旧值覆盖": ["回填旧值", "旧数据写回", "脏数据", "脏值", "覆盖新值", "覆盖缓存", "写回旧值"],
        "能力错觉": ["能力幻觉", "假性学会", "看着眼熟"],
        "识别流利感": ["看着眼熟", "流利感", "识别流利", "fluency"],
        "主动回忆": ["主动提取", "active recall", "自己回忆"],
        "费力提取": ["费力思考", "绞尽脑汁", "struggle", "挣扎思考"],
        "向后看": ["往回看", "回头看", "向后", "retro"],
        "g不发音": ["g 不发音", "字母g不发音", "字母 g 不发音"],
        "细致审查": ["逐字审查", "严格审查", "挑刺检查", "放大镜", "审视", "核查"],
        "极少孤立产生": ["很少孤立", "极少在孤立", "很少单打独斗", "不能闭门造车", "rarely"],
        "大三和弦": ["大三", "c大三", "c major"],
        "小三和弦": ["小三", "a小三", "a minor"],
        "紧张张力": ["紧张", "张力", "悬念"],
        "解决回家": ["解决", "回家", "回主音", "回主和弦"],
        "do mi sol": ["1-3-5", "1 3 5", "c e g", "c4 e4 g4"],
        "三音": ["中间那个音", "mi", "降mi", "三度音", "第三音"],
        "降半音": ["降低半音", "往下挪半个音", "小三度", "3个半音"],
        "左右变号": ["异号", "符号变化", "一正一负", "左右异号", "符号翻转", "变号", "导数变号"],
        "导数不变号": ["没有符号变化", "未变号", "同号", "恒大于零", "一直在上升"],
        "必要不充分": ["不是极值点", "只是驻点", "不一定", "拐点"],
        "静摩擦力变小": ["摩擦力变小", "摩擦力减小", "静摩擦减小", "变小", "减小"],
        "二力平衡": ["平衡", "mg sin", "下滑分力"],
        "善意": ["不知情", "无重大过失"],
        "合理价格": ["合理对价", "市场价", "市价"],
        "已交付": ["交付", "登记", "现实交付", "拿到手"],
        "不能要回": ["不能向李四要回", "不能向", "要不回来", "无法要回", "不得要求返还", "不能直接要回", "不能要"],
        "找张三赔偿": ["找张三索赔", "向张三索赔", "找张三", "张三赔偿"],
        "可以要回": ["能要回", "能要回来", "可以追回", "有权要回", "要回来"],
        "未实际交付": ["没交付", "未交付", "仍在张三", "还在张三", "没有真实交付", "不算交付"]
    ]

    private static func normalizeMatchText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "³", with: "^3")
            .replacingOccurrences(of: "²", with: "^2")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
    }

    private static func compactForMatch(_ text: String) -> String {
        var compact = text
        for token in fillerTokens {
            compact = compact.replacingOccurrences(of: token, with: "")
        }
        return compact
    }

    func grade(answer: String, expectedKeywords: [String]) -> Bool {
        evaluate(answer: answer, expectedKeywords: expectedKeywords).accepted
    }

    func evaluate(answer: String, expectedKeywords: [String], priorHits: [String] = []) -> GradingEvaluation {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = Self.normalizeMatchText(trimmed)
        if expectedKeywords.isEmpty {
            let meaningful = trimmed.count >= 2 && !Self.ignoranceMarkers.contains(where: { lower.contains($0) })
            return GradingEvaluation(
                accepted: meaningful,
                positiveHits: meaningful ? [trimmed] : [],
                negatedHits: [],
                partialHits: [],
                missingConcepts: [],
                carriedHits: []
            )
        }

        var seenKeywords = Set<String>()
        let meaningfulKeywords = expectedKeywords.filter { raw in
            let clean = Self.normalizeMatchText(raw)
            guard clean.count >= 2, !Self.waterStopKeywords.contains(clean) else { return false }
            return seenKeywords.insert(clean).inserted
        }
        guard !meaningfulKeywords.isEmpty else {
            return GradingEvaluation(
                accepted: false,
                positiveHits: [],
                negatedHits: [],
                partialHits: [],
                missingConcepts: expectedKeywords,
                carriedHits: []
            )
        }

        let priorNorm = Set(priorHits.map { Self.normalizeMatchText($0) }.filter { !$0.isEmpty })
        let clauses = Self.splitClauses(lower)
        let compactClauses = clauses.map { Self.compactForMatch($0) }
        var positiveHits: [String] = []
        var carriedHits: [String] = []
        var negatedHits: [String] = []

        for keyword in meaningfulKeywords {
            let kw = Self.normalizeMatchText(keyword)
            var variants = [kw]
            for syn in (Self.conceptSynonyms[keyword] ?? Self.conceptSynonyms[kw] ?? []) {
                let normSyn = Self.normalizeMatchText(syn)
                if !normSyn.isEmpty && !variants.contains(normSyn) {
                    variants.append(normSyn)
                }
            }
            var foundPositive = false
            var foundNegated = false

            for clause in clauses {
                for term in variants where clause.contains(term) {
                    if Self.isKeywordNegated(term, in: clause) {
                        foundNegated = true
                    } else {
                        foundPositive = true
                    }
                }
            }

            if !foundPositive && !foundNegated {
                for term in variants {
                    let termCompact = Self.compactForMatch(term)
                    guard !termCompact.isEmpty else { continue }
                    for (idx, clause) in clauses.enumerated() where compactClauses[idx].contains(termCompact) {
                        if Self.isKeywordNegated(term, in: clause) {
                            foundNegated = true
                        } else {
                            foundPositive = true
                        }
                    }
                }
            }

            if foundPositive {
                positiveHits.append(keyword)
            } else if priorNorm.contains(kw) {
                carriedHits.append(keyword)
            } else if foundNegated {
                negatedHits.append(keyword)
            }
        }

        let total = meaningfulKeywords.count
        let hitCount = positiveHits.count + carriedHits.count
        let requiredHits: Int
        if total <= 1 {
            requiredHits = 1
        } else if total == 2 {
            requiredHits = 2
        } else {
            requiredHits = max(2, Int(ceil(Double(total) * 0.6)))
        }

        let accepted = hitCount >= requiredHits
            && (negatedHits.isEmpty || hitCount == total)
        let missing = meaningfulKeywords.filter { !positiveHits.contains($0) && !carriedHits.contains($0) }
        let combinedHits = positiveHits + carriedHits
        let partial = accepted ? [] : combinedHits

        return GradingEvaluation(
            accepted: accepted,
            positiveHits: positiveHits,
            negatedHits: negatedHits,
            partialHits: partial,
            missingConcepts: missing,
            carriedHits: carriedHits
        )
    }

    private static func splitClauses(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "而是", with: "|")
            .replacingOccurrences(of: "但是", with: "|")
            .replacingOccurrences(of: "不过", with: "|")
            .replacingOccurrences(of: "反而", with: "|")
        return normalized
            .components(separatedBy: CharacterSet(charactersIn: "，,。.;；!！?？\n|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func isKeywordNegated(_ kw: String, in clause: String) -> Bool {
        if ignoranceMarkers.contains(where: { clause.contains($0) }) {
            return true
        }
        // Legitimate negative-polarity keywords (e.g. "不能要回", "未实际交付", "g不发音") bypass prefix negation guard.
        if kw.count <= 1 || kw.hasPrefix("不") || kw.hasPrefix("没") || kw.hasPrefix("非") || kw.hasPrefix("无") || kw.hasPrefix("未") {
            return false
        }
        guard let kwRange = clause.range(of: kw) else { return false }

        let beforeSlice = String(clause[..<kwRange.lowerBound])
        let protectiveWindow = beforeSlice.count > 6 ? String(beforeSlice.suffix(6)) : beforeSlice
        if protectivePrefixes.contains(where: { protectiveWindow.hasSuffix($0) || protectiveWindow.contains($0) }) {
            let denyGuard = beforeSlice.count > 10 ? String(beforeSlice.suffix(10)) : beforeSlice
            if !denyGuard.contains("不能") && !denyGuard.contains("无法") && !denyGuard.contains("没有") {
                return false
            }
        }

        let prefixWindow = beforeSlice.count > 10 ? String(beforeSlice.suffix(10)) : beforeSlice
        if causalDenialPrefixes.contains(where: { prefixWindow.contains($0) }) {
            return true
        }
        let tightPrefix = beforeSlice.count > 5 ? String(beforeSlice.suffix(5)) : beforeSlice
        if tightDenialPrefixes.contains(where: { tightPrefix.hasSuffix($0) || tightPrefix.contains($0) }) {
            return true
        }

        let afterSlice = String(clause[kwRange.upperBound...])
        let suffixWindow = afterSlice.count > 8 ? String(afterSlice.prefix(8)) : afterSlice
        return denialSuffixes.contains(where: { suffixWindow.contains($0) })
    }
}

struct MaterialPlanner: Planner {
    private static let stopWords: Set<String> = [
        "核心", "概念", "原理", "理解", "分析", "学习", "问题", "方法", "说明", "介绍",
        "我们", "什么", "如何", "工程", "场景", "天然", "方面", "可以", "因为", "所以",
        "之所以", "具备", "避免", "例子", "比如", "通过", "进行", "以及", "这个", "那个",
        "就是", "已经", "函数", "操作", "一个", "一种", "主要", "基本", "重要", "一点"
    ]

    private static let proseNoiseFragments: [String] = [
        "天然", "操作", "方面", "问题", "可以", "因为", "所以", "进行", "通过", "一个", "一种"
    ]

    private static let delimiterChars = CharacterSet(
        charactersIn: " ·/\\|：:、，,；;（）()「」《》【】[]—_-\n\r\t\"'。.!?！？"
    )

    private static func splitPhraseParts(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        if trimmed.count <= 10 {
            return [trimmed]
        }
        // Split overly long phrases on whole connector words rather than chopping at char index 3
        let connectors = ["以及", "或者", "并且", "而且", "但是", "之所以", "因为", "所以", "天然具备", "具备", "避免", "必存在", "下的", "与", "和", "且", "再", "时", "在"]
        var working = trimmed
        for conn in connectors {
            working = working.replacingOccurrences(of: conn, with: "\u{1F}")
        }
        let parts = working
            .components(separatedBy: "\u{1F}")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        if parts.isEmpty {
            return [String(trimmed.prefix(12))]
        }
        var output: [String] = []
        for part in parts {
            if part.count <= 12 {
                output.append(part)
            } else if part.contains("的") {
                let sub = part.components(separatedBy: "的").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 && $0.count <= 12 }
                output.append(contentsOf: sub.isEmpty ? [String(part.prefix(12))] : sub)
            } else {
                output.append(String(part.prefix(12)))
            }
        }
        return output
    }

    private static func rankCandidates(_ candidates: [String]) -> [String] {
        candidates.sorted { lhs, rhs in
            let lNoise = proseNoiseFragments.contains { lhs.contains($0) }
            let rNoise = proseNoiseFragments.contains { rhs.contains($0) }
            if lNoise != rNoise { return !lNoise }
            let lIdeal = (3...6).contains(lhs.count)
            let rIdeal = (3...6).contains(rhs.count)
            if lIdeal != rIdeal { return lIdeal }
            return lhs.count < rhs.count
        }
    }

    private static func extractCandidates(from text: String, maxLength: Int = 12) -> [String] {
        let stripped = text.replacingOccurrences(
            of: "^(?:第\\s*[0-9一二三四五六七八九十]+\\s*[章节讲课步]\\s*[：:·.\\-]?|[0-9]+[.)、:：\\s]+|[A-Za-z][.)、]\\s+)",
            with: "",
            options: .regularExpression
        )
        let rawTokens = stripped
            .components(separatedBy: delimiterChars)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }

        var candidates: [String] = []
        for raw in rawTokens {
            for part in splitPhraseParts(raw) {
                let clean = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard clean.count >= 2,
                      clean.count <= maxLength,
                      !stopWords.contains(clean),
                      !candidates.contains(clean) else { continue }
                candidates.append(clean)
            }
        }
        return candidates
    }

    static func extractKeywords(from title: String) -> [String] {
        let stripped = title.replacingOccurrences(
            of: "^(?:第\\s*[0-9一二三四五六七八九十]+\\s*[章节讲课步]\\s*[：:·.\\-]?|[0-9]+[.)、:：\\s]+|[A-Za-z][.)、]\\s+)",
            with: "",
            options: .regularExpression
        )
        let rawCandidates = extractCandidates(from: stripped)
        let ordered = stripped.count > 20 ? rankCandidates(rawCandidates) : rawCandidates
        var keywords = Array(ordered.prefix(3))
        if keywords.isEmpty {
            let fallback = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            if fallback.count >= 2 {
                keywords.append(String(fallback.prefix(12)))
            }
        }
        return keywords
    }

    static func extractKeywords(from title: String, contentExcerpt: String) -> [String] {
        let rawTitleCandidates = extractCandidates(from: title)
        let titleOrdered = title.trimmingCharacters(in: .whitespacesAndNewlines).count > 20
            ? rankCandidates(rawTitleCandidates)
            : rawTitleCandidates

        var excerptCandidates: [String] = []
        if !contentExcerpt.isEmpty {
            let rawExcerpt = extractCandidates(from: contentExcerpt, maxLength: 10)
            for tok in rawExcerpt {
                let overlapsTitle = titleOrdered.contains { $0.contains(tok) || tok.contains($0) }
                let overlapsExcerpt = excerptCandidates.contains { $0.contains(tok) }
                guard !overlapsTitle, !overlapsExcerpt else { continue }
                excerptCandidates.append(tok)
            }
            excerptCandidates = rankCandidates(excerptCandidates)
        }

        // Reserve at least one rubric slot for grounded excerpt anchors when present alongside prose titles
        let maxFromTitle = excerptCandidates.isEmpty ? 3 : 2
        var keywords: [String] = Array(titleOrdered.prefix(maxFromTitle))
        for tok in excerptCandidates where keywords.count < 3 {
            keywords.append(tok)
        }
        for tok in titleOrdered.dropFirst(maxFromTitle) where keywords.count < 3 {
            if !keywords.contains(tok) {
                keywords.append(tok)
            }
        }
        if keywords.isEmpty {
            return extractKeywords(from: title)
        }
        return keywords
    }

    func buildSteps(materials: [PreparedCourseMaterial]) -> [LessonStep] {
        var steps: [LessonStep] = []
        var stepID = 0
        for material in materials {
            for (chapterIndex, chapter) in material.chapters.enumerated() {
                for (sectionIndex, section) in chapter.sections.enumerated() {
                    let label = "第 \(chapterIndex + 1) 章 · \(chapter.title) / 第 \(sectionIndex + 1) 节"
                    let excerpt = MaterialKnowledgeParser.sectionExcerpt(
                        content: material.content,
                        chapterTitle: chapter.title,
                        sectionTitle: section
                    )
                    let groundedContext = excerpt.isEmpty ? chapter.summary : excerpt
                    let shortContext = groundedContext.count > 78
                        ? String(groundedContext.prefix(76)) + "…"
                        : groundedContext
                    let keywords = Self.extractKeywords(from: section, contentExcerpt: groundedContext)
                    let linkedID = MaterialKnowledgeParser.stableNodeID(
                        fileName: material.name,
                        chapterIndex: chapterIndex,
                        sectionIndex: sectionIndex
                    )
                    let speech: String
                    if !shortContext.isEmpty && !shortContext.hasPrefix("第 ") && shortContext != section {
                        speech = "我们来看《\(material.name)》的「\(section)」。资料提到：\(shortContext)。用你自己的话讲讲，它成立的前提和解决的核心矛盾是什么？"
                    } else {
                        speech = "我们来看《\(material.name)》里「\(section)」这一节。先别急着记结论，你先说说：它到底想解决什么问题、前置条件是什么？"
                    }
                    var boardLines = [
                        "📄 \(material.name)",
                        label,
                        "本节核心：\(section)"
                    ]
                    if !shortContext.isEmpty {
                        boardLines.append("资料依据：\(shortContext)")
                    }
                    boardLines.append("要求：讲清因果链（\(keywords.prefix(3).joined(separator: " / "))）+ 举一个反例")
                    let keySummary = keywords.prefix(3).joined(separator: "、")
                    steps.append(LessonStep(
                        id: stepID,
                        phase: label,
                        speech: speech,
                        analogySpeech: "把「\(section)」放进日常场景来想：\(chapter.title) 相当于游戏规则，「\(keySummary.isEmpty ? section : keySummary)」决定边界在哪。",
                        prerequisiteTitle: "前置脉络：\(chapter.title)",
                        prerequisiteSpeech: "先确认上一层的背景「\(chapter.title)」：\(chapter.summary.isEmpty ? "先把因果链地基接上再往前走。" : chapter.summary)",
                        caption: "由资料《\(material.name)》第 \(chapterIndex + 1) 章自动编排 · 已绑定知识图谱节点",
                        board: boardLines,
                        mode: "ask",
                        expectedKeywords: keywords,
                        sampleVoiceAnswers: [
                            "核心是先明确 \(section) 的前置条件，并抓住 \(keySummary.isEmpty ? section : keySummary) 带来的结果变化"
                        ],
                        rightResponse: "抓得很准！「\(section)」这条因果链你已经能自己讲通了，对应知识点已点亮，我们继续下一节。",
                        wrongResponse: "方向接近了，再对照刚才的资料要点，把「\(section)」的前提条件和最终结果连起来说一遍。",
                        linkedNodeID: linkedID,
                        sourceExcerpt: groundedContext
                    ))
                    stepID += 1
                }
            }
        }
        return steps
    }
}

struct GuardedCurriculum: Curriculum {
    func nextAction(for turn: LessonTurn) -> LessonNextAction {
        if turn.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .hold }
        return turn.nextAction
    }

    func scheduleReview(item: WrongQuestionItem, accepted: Bool, now: Date = Date()) -> WrongQuestionItem {
        SpacedRepetitionScheduler.review(item, accepted: accepted, now: now)
    }

    func prioritizeDue(_ items: [WrongQuestionItem], now: Date = Date()) -> [WrongQuestionItem] {
        SpacedRepetitionScheduler.prioritizeDueQuestions(items, now: now)
    }
}

struct SettingsVoiceDirector: VoiceDirector {
    func directives(for turn: LessonTurn) -> TTSDirectives { turn.tts }
}

struct LessonGuardian: Guardian {
    private static func appendUnique(_ tag: String, to evidence: inout [String]) {
        if !evidence.contains(tag) {
            evidence.append(tag)
        }
    }

    static func stripThinkingTags(_ raw: String) -> String {
        var cleaned = raw.replacingOccurrences(
            of: "<think>[\\s\\S]*?</think>",
            with: "",
            options: .regularExpression
        )
        if let openRange = cleaned.range(of: "<think>") {
            cleaned = String(cleaned[..<openRange.lowerBound])
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func validate(_ turn: LessonTurn) -> LessonTurn {
        var validated = turn
        validated.speech = Self.stripThinkingTags(validated.speech)
        if validated.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validated.nextAction = .hold
            validated.confidence = 0
            Self.appendUnique("guardian:empty-speech", to: &validated.evidence)
        }
        // Keep oral output concise (max ~4 sentences / 240 chars) to prevent AI text walls
        let trimmed = validated.speech.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 240 {
            let prefix = String(trimmed.prefix(236)).trimmingCharacters(in: .whitespacesAndNewlines)
            validated.speech = prefix + "。"
            Self.appendUnique("guardian:clamped-speech-length", to: &validated.evidence)
        }
        validated.confidence = max(0, min(1, validated.confidence))
        return validated
    }

    func validate(_ turn: LessonTurn, context: LessonContext) -> LessonTurn {
        var validated = validate(turn)

        // Chapter/step boundary gate: clamp .advance when step index exceeds bounds
        if context.stepCount > 0 && context.stepIndex >= context.stepCount && validated.nextAction == .advance {
            validated.nextAction = .hold
            Self.appendUnique("guardian:step-boundary-clamped", to: &validated.evidence)
        }

        // Anti-leak gate: applies to EVERY provider, including the scripted default engine.
        // The scripted path used to be exempt (`providerName != "scripted"`), which let the
        // out-of-the-box experience hand over the whole answer on attempt 3 and push forward.
        let expected = (context.customQuiz?.expectedKeywords ?? context.step?.expectedKeywords ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        let isSkipIntent = StudentClassroomIntent.detect(from: context.studentAnswer) == .skipRequest
        let turnMode = validated.mode.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTeachingMode = turnMode == "explain" || turnMode == "transition" || turnMode == "recap"
        if !isTeachingMode, validated.accepted != true, !isSkipIntent, !expected.isEmpty {
            let lowerSpeech = validated.speech.lowercased()
            let explicitSpoilerPhrases = [
                "标准答案是", "正确答案是", "参考答案是",
                "直接帮你串通", "先帮你收束", "我先帮你收束", "帮你把答案"
            ]
            let explicitSpoiler = explicitSpoilerPhrases.contains { lowerSpeech.contains($0) }
            // Symmetric gate across ALL attempts & providers: on an unpassed attempt
            // no provider (remote or scripted) may mention >= 2 unhit rubric concepts.
            let studentLower = context.studentAnswer.lowercased()
            let notYetHit = expected.filter { !studentLower.contains($0.lowercased()) }
            let leakedUnhit = notYetHit.filter { lowerSpeech.contains($0.lowercased()) }
            let fullRubricDump = leakedUnhit.count >= 2 || (notYetHit.count == 1 && explicitSpoiler)
            if explicitSpoiler || fullRubricDump {
                let firstAnchor = notYetHit.first ?? expected.first ?? "前提条件"
                validated.speech = "别急着记现成结论，我只给你一个方向线索：想想「\(firstAnchor)」在这里起什么前提作用？顺着因果链再试一次。"
                validated.nextAction = .listen
                validated.replaced = true
                Self.appendUnique("guardian:anti-leak-rewritten", to: &validated.evidence)
            }
        }

        // Strict-subject evidence gate must run BEFORE mastery permission check
        let strictCategories: Set<String> = [
            SubjectCategory.coding.rawValue,
            SubjectCategory.science.rawValue,
            SubjectCategory.humanities.rawValue
        ]
        let meaningfulEvidence = validated.evidence.filter { !$0.hasPrefix("guardian:") }
        if strictCategories.contains(context.subjectCategory) && validated.providerName != "scripted" && meaningfulEvidence.isEmpty {
            validated.confidence = min(validated.confidence, 0.5)
            Self.appendUnique("guardian:missing-evidence", to: &validated.evidence)
        }

        // Mastery permission gate: never mark .mastered on low-confidence or unverified remote turns
        let hasMasteryWrite = validated.masteryDeltas.contains { $0.state == .mastered }
        if hasMasteryWrite && (validated.confidence < 0.75 || meaningfulEvidence.isEmpty) {
            validated.masteryDeltas.removeAll { $0.state == .mastered }
            Self.appendUnique("guardian:blocked-unverified-mastery", to: &validated.evidence)
        }
        return validated
    }
}

struct ScriptedLessonPolicy: LessonPolicy {
    var policyID: String { "scripted" }
    let grader: Grader
    let guardian: Guardian

    /// Contract v2 fallback for `explain` / `transition` modes: deterministic, never throws.
    static func explainTurn(context: LessonContext, tts: TTSDirectives) -> LessonTurn {
        let requestedMode = context.mode.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = requestedMode.isEmpty ? "explain" : requestedMode
        guard let step = context.step else {
            return LessonTurn(
                kind: .explain, speech: "", board: nil, nextAction: .hold,
                masteryDeltas: [], expectedConcepts: [], confidence: 0, tts: tts,
                evidence: ["missing-step"], clearWrongQuestion: false,
                clearCustomQuiz: false, advanceDelay: 0.9, mode: mode
            )
        }

        let previousLines = context.boardLines
        var lines: [String] = []
        if mode == "recap" {
            lines = [
                "🧾 本课收束：\(step.phase)",
                "🔗 主线：\(step.expectedKeywords.prefix(3).joined(separator: " · "))",
                "🎯 下一步：把这条链带去下一个场景"
            ]
        } else if mode == "transition" {
            lines = [
                "✅ 已收束：\(step.phase)",
                "➡️ 下一步：\(step.prerequisiteTitle)",
                "🎯 目标：\(step.expectedKeywords.prefix(3).joined(separator: " · "))"
            ]
        } else {
            lines = ["🎙️ 开讲：\(step.phase)"]
            lines.append(contentsOf: step.board.prefix(3))
            if !step.expectedKeywords.isEmpty {
                lines.append("🔑 关键点：\(step.expectedKeywords.prefix(3).joined(separator: " · "))")
            }
        }
        // Incremental board: only append what is not already on the chalkboard.
        let freshLines = lines.filter { !previousLines.contains($0) }
        let boardLines = freshLines.isEmpty ? Array(lines.prefix(2)) : Array(freshLines.prefix(6))

        let speech: String
        if mode == "recap" {
            speech = "今天这节《\(context.courseName)》我们先收个尾：\(step.expectedKeywords.prefix(2).joined(separator: "、")) 这条主线你已经走过一遍。下次课我们把它接到更难的场景里，今晚可以先用一句话自测：它去掉前提还成立吗？"
        } else if mode == "transition" {
            speech = step.mode == "speak" || context.stepIndex + 1 >= context.stepCount
                ? "我们把刚才这条因果链收一下：\(step.expectedKeywords.prefix(2).joined(separator: "、")) 是这一步的主轴。接下来换个角度，我把下一问交给你。"
                : "这一步先讲到这。下一节我们接着推「\(step.prerequisiteTitle)」，先想一想它会怎么接力。"
        } else {
            speech = step.speech
        }

        return LessonTurn(
            kind: .explain,
            speech: speech,
            board: BoardAction(
                lines: boardLines,
                // Progressive reveal: the chalkboard must not spoil the whole derivation at once.
                revealIndex: min(1, boardLines.count),
                highlightLineIndexes: boardLines.isEmpty ? [] : [max(0, min(1, boardLines.count) - 1)],
                emphasisTerms: Array(step.expectedKeywords.prefix(3)),
                strikeLineIndexes: []
            ),
            nextAction: mode == "recap" ? .hold : (step.mode == "speak" ? .advance : .listen),
            masteryDeltas: [],
            expectedConcepts: step.expectedKeywords,
            confidence: 1.0,
            tts: tts,
            evidence: ["scripted-lesson-step", "mode:\(step.mode)", "turn-mode:\(mode)"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.9,
            mode: mode,
            // Contract v3: `revealPlan` = the sequence of *revealed line counts* (1,2,3…),
            // identical in shape to what the backend emits so the UI needs one code path.
            revealPlan: boardLines.isEmpty ? [] : Array(1...boardLines.count)
        )
    }

    func explain(context: LessonContext, tts: TTSDirectives) -> LessonTurn {
        guard let guardian = guardian as? LessonGuardian else {
            return Self.explainTurn(context: context, tts: tts)
        }
        return guardian.validate(Self.explainTurn(context: context, tts: tts), context: context)
    }

    func decide(context: LessonContext) -> LessonTurn {
        let tts = TTSDirectives(
            rate: 1.0, pitchSemitones: 0, intonation: 0.85,
            volume: 1.0, colloquialRewrite: true
        )
        var base = LessonTurn(
            kind: .grade,
            speech: "",
            board: nil,
            nextAction: .hold,
            masteryDeltas: [],
            expectedConcepts: [],
            confidence: 1.0,
            tts: tts,
            evidence: ["scripted-rules"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.85
        )

        let intent = StudentClassroomIntent.detect(from: context.studentAnswer)
        let attempt = max(1, context.attemptCount)

        if let quiz = context.customQuiz {
            base.kind = .nodeQuiz
            base.expectedConcepts = quiz.expectedKeywords
            if intent != .substantive {
                return handleMetaIntent(
                    intent: intent,
                    base: base,
                    context: context,
                    question: quiz.question,
                    analogy: "",
                    keywords: quiz.expectedKeywords,
                    sampleAnswer: quiz.sampleAnswers.first ?? "",
                    isCustomQuiz: true,
                    nodeID: quiz.nodeID
                )
            }

            let evaluation = evaluateGrading(
                answer: context.studentAnswer,
                expectedKeywords: quiz.expectedKeywords,
                priorHits: context.recentPartialHits
            )
            let accepted = evaluation.accepted
            base.accepted = accepted
            base.partialHits = evaluation.partialHits
            base.missingConcepts = evaluation.missingConcepts
            base.confidence = accepted ? 0.95 : 0.9
            base.scaffoldLevel = accepted ? 0 : min(3, attempt)
            if accepted {
                base.rStage = "R6"
                base.evidence.append("keyword-match")
            } else if !evaluation.partialHits.isEmpty {
                base.rStage = "R4"
                base.errorType = "partial_omission"
                base.evidence.append("partial-match:\(evaluation.partialHits.prefix(2).joined(separator: ","))")
            } else {
                base.rStage = "R4"
                base.errorType = evaluation.negatedHits.isEmpty ? "concept_miss" : "causal_reversal"
                base.evidence.append("keyword-miss")
            }
            if !evaluation.positiveHits.isEmpty {
                base.evidence.append("hit:\(evaluation.positiveHits.prefix(2).joined(separator: ","))")
            }
            if !evaluation.negatedHits.isEmpty && !accepted {
                base.evidence.append("negated:\(evaluation.negatedHits.prefix(2).joined(separator: ","))")
            }

            if accepted {
                if !evaluation.positiveHits.isEmpty && quiz.rightResponse.hasPrefix("抓得很准") {
                    let hitLabel = evaluation.positiveHits.prefix(2).joined(separator: "、")
                    base.speech = "抓得很准！你刚才点出了「\(hitLabel)」，\(quiz.rightResponse.replacingOccurrences(of: "抓得很准！", with: ""))"
                } else {
                    base.speech = quiz.rightResponse
                }
                base.nextAction = .hold
                base.clearCustomQuiz = true
                if let nodeID = quiz.nodeID {
                    base.masteryDeltas.append(MasteryDelta(nodeID: nodeID, state: .mastered))
                }
            } else if attempt == 1 {
                if !evaluation.negatedHits.isEmpty {
                    let rev = evaluation.negatedHits.prefix(2).joined(separator: "、")
                    base.speech = "注意听：你刚才提到了「\(rev)」，但因果方向或理解似乎反了——它恰恰是这道题的关键机制。先结合前提再顺一遍看看？"
                } else if !evaluation.partialHits.isEmpty {
                    let hitText = evaluation.partialHits.prefix(2).joined(separator: "、")
                    let missingCue = evaluation.missingConcepts.first ?? "下一环条件"
                    base.speech = "你把「\(hitText)」这块儿说对了，方向很准！不过完整因果链还差「\(missingCue)」——顺着刚才的话把这半句补全？"
                } else {
                    let cue = (evaluation.missingConcepts.first ?? quiz.expectedKeywords.first).map { "提示你聚焦在「\($0)」附近的因果关系，" } ?? ""
                    base.speech = "\(quiz.wrongResponse) \(cue)别急，再试着说一遍看看。"
                }
                base.nextAction = .listen
                base.clearCustomQuiz = false
                base.evidence.append("scaffold:attempt-1")
            } else if attempt == 2 {
                let focusConcepts = evaluation.missingConcepts.isEmpty ? quiz.expectedKeywords : evaluation.missingConcepts
                let anchor = focusConcepts.first ?? "核心条件"
                if !evaluation.negatedHits.isEmpty {
                    base.speech = "我给你拉正一下方向：「\(anchor)」在这里不是被排除，而是直接触发后续结果的原因。用自己的话重新串一下？"
                } else if !evaluation.partialHits.isEmpty {
                    let hitText = evaluation.partialHits.prefix(2).joined(separator: "、")
                    base.speech = "「\(hitText)」已经抓住了，我再搭半步台阶：想想「\(anchor)」是怎么和它连起来的？再说一次。"
                } else {
                    base.speech = "我给你搭个台阶：先抓住「\(anchor)」这个关键前提，再往后推结果，用自己的话串起来再答一次。"
                }
                base.nextAction = .listen
                base.clearCustomQuiz = false
                base.evidence.append("scaffold:attempt-2")
            } else {
                // Attempt 3+ must NOT dump the take-away answer and push forward.
                // Same policy as the backend: switch to a higher-order verification probe naming at most 1 anchor.
                let focusConcepts = evaluation.missingConcepts.isEmpty ? quiz.expectedKeywords : evaluation.missingConcepts
                let anchor = focusConcepts.first ?? "这个前提"
                base.rStage = "R5"
                if !evaluation.negatedHits.isEmpty {
                    base.speech = "先不急着给结论，我们换验真：如果「\(anchor)」的因果真像你说的那样反着来，会观察到什么反例？说出一个反例，我们再对正确方向。"
                } else {
                    base.speech = "最后一步不背答案，改成二选一验真：A「\(anchor)」是触发结果的必要条件；B 它只是伴随现象、去掉也照样成立。你选哪个，理由是什么？"
                }
                base.nextAction = .listen
                base.clearCustomQuiz = false
                base.evidence.append("scaffold:attempt-bridge")
                base.evidence.append("verify:binary-or-counterexample")
                if let nodeID = quiz.nodeID {
                    base.masteryDeltas.append(MasteryDelta(nodeID: nodeID, state: .needsReview))
                }
            }
            return guardian.validate(base, context: context)
        }

        guard let step = context.step else {
            base.evidence.append("missing-step")
            return guardian.validate(base, context: context)
        }

        base.kind = .grade
        base.expectedConcepts = step.expectedKeywords
        if intent != .substantive {
            return handleMetaIntent(
                intent: intent,
                base: base,
                context: context,
                question: step.speech,
                analogy: step.analogySpeech,
                keywords: step.expectedKeywords,
                sampleAnswer: step.sampleVoiceAnswers.first ?? "",
                isCustomQuiz: false,
                nodeID: step.linkedNodeID
            )
        }

        let evaluation = evaluateGrading(
            answer: context.studentAnswer,
            expectedKeywords: step.expectedKeywords,
            priorHits: context.recentPartialHits
        )
        let accepted = evaluation.accepted
        base.accepted = accepted
        base.partialHits = evaluation.partialHits
        base.missingConcepts = evaluation.missingConcepts
        base.confidence = accepted ? 0.95 : 0.9
        base.clearWrongQuestion = accepted
        base.scaffoldLevel = accepted ? 0 : min(3, attempt)
        if accepted {
            base.rStage = "R6"
            base.evidence.append("keyword-match")
        } else if !evaluation.partialHits.isEmpty {
            base.rStage = "R4"
            base.errorType = "partial_omission"
            base.evidence.append("partial-match:\(evaluation.partialHits.prefix(2).joined(separator: ","))")
        } else {
            base.rStage = "R4"
            base.errorType = evaluation.negatedHits.isEmpty ? "concept_miss" : "causal_reversal"
            base.evidence.append("keyword-miss")
        }
        if !evaluation.positiveHits.isEmpty {
            base.evidence.append("hit:\(evaluation.positiveHits.prefix(2).joined(separator: ","))")
        }
        if !evaluation.negatedHits.isEmpty && !accepted {
            base.evidence.append("negated:\(evaluation.negatedHits.prefix(2).joined(separator: ","))")
        }

        if accepted {
            if !evaluation.positiveHits.isEmpty && step.rightResponse.hasPrefix("抓得很准") {
                let hitLabel = evaluation.positiveHits.prefix(2).joined(separator: "、")
                base.speech = "漂亮！你刚刚点到了「\(hitLabel)」，\(step.rightResponse.replacingOccurrences(of: "抓得很准！", with: ""))"
            } else {
                base.speech = step.rightResponse
            }
            base.nextAction = .advance
            if let nodeID = step.linkedNodeID {
                base.masteryDeltas.append(MasteryDelta(nodeID: nodeID, state: .mastered))
            }
        } else if attempt == 1 {
            if !evaluation.negatedHits.isEmpty {
                let rev = evaluation.negatedHits.prefix(2).joined(separator: "、")
                base.speech = "慢一点，你刚说到的「\(rev)」因果关系好像说反了，或者还不太确定。想一想如果前提成立，会怎么一步步推到它？"
            } else if !evaluation.partialHits.isEmpty {
                let hitText = evaluation.partialHits.prefix(2).joined(separator: "、")
                let missingCue = evaluation.missingConcepts.first ?? "关键机制"
                base.speech = "你把「\(hitText)」点对了！但这条因果链还缺「\(missingCue)」那一环，顺着你刚才的思路补全看看？"
            } else {
                let leadKeyword = (evaluation.missingConcepts.first ?? step.expectedKeywords.first).map { "提示：想想看它和「\($0)」有什么关系？" } ?? ""
                base.speech = "\(step.wrongResponse) \(leadKeyword)你再组织一下语言说一遍。"
            }
            base.nextAction = .listen
            base.evidence.append("scaffold:attempt-1")
        } else if attempt == 2 {
            let analogy = step.analogySpeech.isEmpty
                ? "我们换个生活例子来想：先把前置条件说出来，再推后面的结果。"
                : step.analogySpeech
            let focusConcepts = evaluation.missingConcepts.isEmpty ? step.expectedKeywords : evaluation.missingConcepts
            let keyHint = focusConcepts.first ?? "前因后果"
            if !evaluation.partialHits.isEmpty {
                let hitText = evaluation.partialHits.prefix(2).joined(separator: "、")
                base.speech = "你已经稳住了「\(hitText)」，再借个类比搭半步台阶：\(analogy) 试着把「\(keyHint)」接上去？"
            } else {
                base.speech = "\(analogy) 试着围绕「\(keyHint)」再答一次？"
            }
            base.nextAction = .listen
            base.evidence.append("scaffold:attempt-2")
        } else {
            // Attempt 3+ must NOT reveal the sample answer and advance. Higher-order verification naming at most 1 anchor.
            let focusConcepts = evaluation.missingConcepts.isEmpty ? step.expectedKeywords : evaluation.missingConcepts
            let anchor = focusConcepts.first ?? "剩余那一环"
            base.rStage = "R5"
            if !evaluation.negatedHits.isEmpty {
                base.speech = "我们最后做一次验真，不背答案：假设你说的因果方向才是对的，那它在什么反例下会立刻站不住？举出一个反例，我再帮你把正确方向钉死。"
            } else if !evaluation.partialHits.isEmpty {
                let hitText = evaluation.partialHits.prefix(2).joined(separator: "、")
                base.speech = "你已经拿到了「\(hitText)」，最后换个验证方式：把「\(anchor)」放进一个反例里推演，看结果还成不成立。"
            } else {
                base.speech = "这题我们改用对比验真：对比「\(anchor)」出现和不出现两种情形，各推一步结果，看差异出在哪。"
            }
            base.nextAction = .listen
            base.evidence.append("scaffold:attempt-bridge")
            base.evidence.append("verify:binary-or-counterexample")
            if let nodeID = step.linkedNodeID {
                base.masteryDeltas.append(MasteryDelta(nodeID: nodeID, state: .needsReview))
            }
        }
        return guardian.validate(base, context: context)
    }

    private func evaluateGrading(answer: String, expectedKeywords: [String], priorHits: [String] = []) -> GradingEvaluation {
        if let scripted = grader as? ScriptedGrader {
            return scripted.evaluate(answer: answer, expectedKeywords: expectedKeywords, priorHits: priorHits)
        }
        let ok = grader.grade(answer: answer, expectedKeywords: expectedKeywords)
        let lower = answer.lowercased()
        let hits = expectedKeywords.filter { lower.contains($0.lowercased()) }
        let missing = expectedKeywords.filter { !hits.contains($0) }
        return GradingEvaluation(accepted: ok, positiveHits: ok ? hits : [], negatedHits: [], partialHits: ok ? [] : hits, missingConcepts: missing)
    }

    private func handleMetaIntent(
        intent: StudentClassroomIntent,
        base: LessonTurn,
        context: LessonContext,
        question: String,
        analogy: String,
        keywords: [String],
        sampleAnswer: String,
        isCustomQuiz: Bool,
        nodeID: String?
    ) -> LessonTurn {
        var turn = base
        turn.accepted = false
        turn.confidence = 0.92
        switch intent {
        case .tutorIdentity:
            turn.speech = "我是你的 1 对 1「同桌老师」，专门陪你把《\(context.courseName)》逐点讲透。刚才的问题你想先试着用大白话猜一下吗？"
            turn.nextAction = .listen
            turn.clearCustomQuiz = false
            turn.evidence.append("meta-intent:greeting")
        case .repeatRequest:
            let shortQuestion = question.count > 90 ? String(question.prefix(88)) + "…" : question
            turn.speech = "好，我放慢重说一遍重点：\(shortQuestion)"
            turn.nextAction = .listen
            turn.clearCustomQuiz = false
            turn.evidence.append("meta-intent:repeat")
        case .confusion, .analogyRequest:
            let hintCore = analogy.isEmpty
                ? "我们把它拆成两步想：先看前提条件，再看「\(keywords.first ?? "核心机制")」是怎么起作用的。"
                : analogy
            turn.speech = "没关系，这个点本来就容易绕。\(hintCore) 按这个思路，你试着用自己的话讲前半句看看？"
            turn.board = BoardAction(lines: context.visualLines + ["💡 降维引导：\(hintCore)"])
            turn.nextAction = .listen
            turn.clearCustomQuiz = false
            turn.evidence.append("scaffold:analogy")
        case .skipRequest:
            let anchor = sampleAnswer.isEmpty ? keywords.joined(separator: "、") : sampleAnswer
            turn.speech = "好，我们先记下这一步的核心结论「\(anchor)」，已放进错题队列等待回炉，我们接着往下看。"
            turn.nextAction = isCustomQuiz ? .hold : .advance
            turn.clearCustomQuiz = isCustomQuiz
            turn.evidence.append("meta-intent:skip")
            if let nodeID {
                turn.masteryDeltas.append(MasteryDelta(nodeID: nodeID, state: .needsReview))
            }
        case .substantive:
            break
        }
        return guardian.validate(turn, context: context)
    }
}

struct RemoteTurnPayload: Codable {
    var speech: String
    var boardLines: [String]?
    var nextAction: String?
    var expectedConcepts: [String]?
    var confidence: Double?
    var evidence: [String]?
    var accepted: Bool?
    var masteryDeltas: [MasteryDelta]?
    var modelUsed: String?
    var totalTokens: Int?
    var partialHits: [String]?
    var missingConcepts: [String]?
    var rStage: String?
    var errorType: String?
    var scaffoldLevel: Int?
    var replaced: Bool?
    /// Contract v2: `"explain"` / `"ask"` / `"transition"` / `"recap"`.
    var mode: String?
    /// Contract v2: optional chalkboard payload (supersedes `boardLines` when present).
    var boardAction: BoardAction?
    var revealPlan: [Int]?
    var revealIndex: Int?
    var highlightLineIndexes: [Int]?
    var emphasisTerms: [String]?
    var strikeLineIndexes: [Int]?
}

/// Incrementally extracts spoken clauses from an LLM SSE stream (either JSON `{"speech":"..."}` or plain text)
/// so BreezeVoice / AVSpeechSynthesizer can start speaking the first clause while the LLM is still generating tokens.
struct StreamingSpeechExtractor {
    private(set) var rawContent: String = ""
    private(set) var latestSpeech: String = ""
    private var emittedCount: Int = 0
    let expectJSON: Bool

    init(expectJSON: Bool = true) {
        self.expectJSON = expectJSON
    }

    mutating func ingest(delta: String) -> [String] {
        guard !delta.isEmpty else { return [] }
        rawContent += delta
        let (speech, isClosed) = Self.extractSpeech(from: rawContent, expectJSON: expectJSON)
        latestSpeech = speech
        return drainReadyClauses(from: speech, forceFlushAll: isClosed)
    }

    mutating func finalize() -> [String] {
        let (speech, _) = Self.extractSpeech(from: rawContent, expectJSON: expectJSON)
        latestSpeech = speech
        return drainReadyClauses(from: speech, forceFlushAll: true)
    }

    private mutating func drainReadyClauses(from speech: String, forceFlushAll: Bool) -> [String] {
        let chars = Array(speech)
        guard emittedCount < chars.count else { return [] }
        let strongPunct: Set<Character> = ["。", "！", "？", "；", "!", "?", ";", "\n"]
        let softPunct: Set<Character> = ["，", "、", "：", ",", ":"]
        var clauses: [String] = []
        var cursor = emittedCount
        var i = emittedCount

        while i < chars.count {
            let ch = chars[i]
            let spanLen = i - cursor + 1
            let isStrong = strongPunct.contains(ch)
            let isSoft = softPunct.contains(ch)
            // First clause flushes as soon as >= 6 chars hit any comma/sentence mark; subsequent clauses flush at >= 8 chars on strong punct or >= 12 on soft punct
            let shouldCut = (isStrong && spanLen >= 4)
                || (isSoft && ((emittedCount == 0 && spanLen >= 6) || spanLen >= 12))
                || (spanLen >= 22 && (isStrong || isSoft || ch == " "))
            if shouldCut {
                let piece = String(chars[cursor...i]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty {
                    clauses.append(piece)
                }
                cursor = i + 1
                emittedCount = cursor
            }
            i += 1
        }

        if forceFlushAll && cursor < chars.count {
            let tail = String(chars[cursor..<chars.count]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                clauses.append(tail)
            }
            emittedCount = chars.count
        }
        return clauses
    }

    private static func findSpeechValueStart(in raw: String) -> String.Index? {
        var idx = raw.startIndex
        var inString = false
        var escaped = false
        var braceDepth = 0
        var bracketDepth = 0
        var currentString = ""
        var capturingKey = false

        while idx < raw.endIndex {
            let ch = raw[idx]
            if escaped {
                if capturingKey { currentString.append(ch) }
                escaped = false
                idx = raw.index(after: idx)
                continue
            }
            if inString {
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                    if capturingKey && currentString == "speech" {
                        var look = raw.index(after: idx)
                        while look < raw.endIndex && raw[look].isWhitespace {
                            look = raw.index(after: look)
                        }
                        if look < raw.endIndex && raw[look] == ":" {
                            look = raw.index(after: look)
                            while look < raw.endIndex && raw[look].isWhitespace {
                                look = raw.index(after: look)
                            }
                            if look < raw.endIndex && raw[look] == "\"" {
                                return raw.index(after: look)
                            }
                            return nil
                        }
                    }
                    capturingKey = false
                    currentString = ""
                } else if capturingKey {
                    currentString.append(ch)
                }
                idx = raw.index(after: idx)
                continue
            }

            if ch == "\"" {
                inString = true
                capturingKey = (braceDepth == 1 && bracketDepth == 0)
                currentString = ""
            } else if ch == "{" {
                braceDepth += 1
            } else if ch == "}" && braceDepth > 0 {
                braceDepth -= 1
            } else if ch == "[" {
                bracketDepth += 1
            } else if ch == "]" && bracketDepth > 0 {
                bracketDepth -= 1
            }
            idx = raw.index(after: idx)
        }
        return nil
    }

    private static func readHex4(from raw: String, startingAt idx: String.Index) -> (codeUnit: UInt16, nextIndex: String.Index)? {
        var cursor = idx
        var hex = ""
        for _ in 0..<4 {
            guard cursor < raw.endIndex else { return nil }
            hex.append(raw[cursor])
            cursor = raw.index(after: cursor)
        }
        guard let value = UInt16(hex, radix: 16) else { return nil }
        return (value, cursor)
    }

    static func extractSpeech(from raw: String, expectJSON: Bool) -> (speech: String, isClosed: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !expectJSON && !trimmed.hasPrefix("{") && !trimmed.hasPrefix("```") {
            return (trimmed, false)
        }
        guard var idx = findSpeechValueStart(in: raw) else {
            return ("", false)
        }

        var result = ""
        var escaped = false
        while idx < raw.endIndex {
            let ch = raw[idx]
            if escaped {
                switch ch {
                case "n": result.append("\n")
                case "t": result.append(" ")
                case "r": break
                case "\"": result.append("\"")
                case "\\": result.append("\\")
                case "/": result.append("/")
                case "u":
                    let afterU = raw.index(after: idx)
                    if let first = readHex4(from: raw, startingAt: afterU) {
                        if (0xD800...0xDBFF).contains(first.codeUnit) {
                            // Attempt UTF-16 surrogate pair decode
                            let nextIdx = first.nextIndex
                            if nextIdx < raw.endIndex && raw[nextIdx] == "\\" {
                                let afterSlash = raw.index(after: nextIdx)
                                if afterSlash < raw.endIndex && raw[afterSlash] == "u" {
                                    let afterSecondU = raw.index(after: afterSlash)
                                    if let second = readHex4(from: raw, startingAt: afterSecondU),
                                       (0xDC00...0xDFFF).contains(second.codeUnit) {
                                        let combined = 0x10000
                                            + ((UInt32(first.codeUnit) - 0xD800) << 10)
                                            + (UInt32(second.codeUnit) - 0xDC00)
                                        if let scalar = UnicodeScalar(combined) {
                                            result.append(Character(scalar))
                                        }
                                        escaped = false
                                        idx = second.nextIndex
                                        continue
                                    }
                                }
                            }
                            escaped = false
                            idx = first.nextIndex
                            continue
                        } else if let scalar = UnicodeScalar(first.codeUnit) {
                            result.append(Character(scalar))
                        }
                        escaped = false
                        idx = first.nextIndex
                        continue
                    }
                    // Wait for incomplete \uXXXX at end of stream
                    return (result, false)
                default:
                    result.append(ch)
                }
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                return (result, true)
            } else {
                result.append(ch)
            }
            idx = raw.index(after: idx)
        }
        return (result, false)
    }
}

private final class SSEGatewayStreamDelegate: NSObject, URLSessionDataDelegate {
    private var lineBuffer = ""
    private var rawNonSSEData = Data()
    private var statusCode = 0
    private var isSSE = false
    private var currentEventName = ""
    private var pendingDataLines: [String] = []
    private let protocolKind: CloudLLMProtocol
    private let onDelta: (String) -> Void
    private let onEvent: ((String, String) -> Void)?
    private let onComplete: (Int, Data, Error?) -> Void

    init(
        protocolKind: CloudLLMProtocol = .openAICompatible,
        onDelta: @escaping (String) -> Void,
        onEvent: ((String, String) -> Void)? = nil,
        onComplete: @escaping (Int, Data, Error?) -> Void
    ) {
        self.protocolKind = protocolKind
        self.onDelta = onDelta
        self.onEvent = onEvent
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            statusCode = http.statusCode
            let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            isSSE = ctype.contains("event-stream")
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard statusCode == 200 else {
            rawNonSSEData.append(data)
            return
        }
        guard let chunkStr = String(data: data, encoding: .utf8) else {
            rawNonSSEData.append(data)
            return
        }
        if !isSSE
            && !chunkStr.contains("data:")
            && !chunkStr.contains("event:")
            && !chunkStr.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(":") {
            rawNonSSEData.append(data)
            return
        }
        isSSE = true
        lineBuffer += chunkStr
        while let newlineRange = lineBuffer.range(of: "\n") {
            let line = String(lineBuffer[..<newlineRange.lowerBound]).trimmingCharacters(in: .newlines)
            lineBuffer = String(lineBuffer[newlineRange.upperBound...])
            processSSELine(line)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let remaining = lineBuffer.trimmingCharacters(in: .newlines)
        if !remaining.isEmpty {
            processSSELine(remaining)
        }
        flushPendingSSEEvent()
        onComplete(statusCode, rawNonSSEData, error)
        session.finishTasksAndInvalidate()
    }

    private func processSSELine(_ rawLine: String) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty {
            flushPendingSSEEvent()
            return
        }
        if line.hasPrefix(":") {
            return
        }
        if line.hasPrefix("event:") {
            let ev = line.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)
            if !pendingDataLines.isEmpty {
                flushPendingSSEEvent()
            }
            currentEventName = ev
            return
        }
        if line.hasPrefix("data:") {
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            pendingDataLines.append(payload)
            if onEvent == nil {
                // Standard OpenAI/Anthropic single-line data: delta
                flushPendingSSEEvent()
            }
        }
    }

    private func flushPendingSSEEvent() {
        guard !pendingDataLines.isEmpty else {
            currentEventName = ""
            return
        }
        let payload = pendingDataLines.joined(separator: "\n")
        let evName = currentEventName
        pendingDataLines.removeAll(keepingCapacity: false)
        currentEventName = ""

        if let onEvent {
            onEvent(evName, payload)
        }
        if evName != "turn",
           let delta = RemoteAgentLessonPolicy.extractSSEDelta(fromPayload: payload, protocolKind: protocolKind) {
            onDelta(delta)
        }
    }
}

final class RemoteAgentLessonPolicy: LessonPolicy {
    var policyID: String { "remote_agent" }
    let fallbackPolicy: ScriptedLessonPolicy
    let guardian: Guardian

    init(fallbackPolicy: ScriptedLessonPolicy, guardian: Guardian) {
        self.fallbackPolicy = fallbackPolicy
        self.guardian = guardian
    }

    func decide(context: LessonContext) -> LessonTurn {
        fallbackPolicy.decide(context: context)
    }

    func decideAsync(
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        let agentURLString = settings.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: agentURLString),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           isSecureOrLoopback(url) {
            if TutorBackendServer.isManagedLoopbackURL(url) {
                TutorBackendServer.shared.whenReady(endpointURL: url, settings: settings) { [weak self] status in
                    guard let self else { return }
                    guard status.healthy else {
                        var fb = self.fallbackPolicy.decide(context: context)
                        fb.tts = tts
                        fb.providerName = "scripted-fallback"
                        completion(self.guardian.validate(fb, context: context), "backend-network-error")
                        return
                    }
                    self.requestBackendTurn(
                        url: url,
                        context: context,
                        settings: settings,
                        tts: tts,
                        onSpeechClause: onSpeechClause,
                        completion: completion
                    )
                }
            } else {
                requestBackendTurn(
                    url: url,
                    context: context,
                    settings: settings,
                    tts: tts,
                    onSpeechClause: onSpeechClause,
                    completion: completion
                )
            }
            return
        }

        let gatewayURLString = settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: gatewayURLString),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           isSecureOrLoopback(url) {
            requestModelGatewayTurn(
                url: url,
                context: context,
                settings: settings,
                tts: tts,
                onSpeechClause: onSpeechClause,
                completion: completion
            )
            return
        }

        var fb = fallbackPolicy.decide(context: context)
        fb.tts = tts
        fb.providerName = "scripted-fallback"
        completion(guardian.validate(fb, context: context), "remote-unconfigured")
    }

    private func requestBackendTurn(
        url: URL,
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        let useStream = onSpeechClause != nil
        var req = URLRequest(url: url, timeoutInterval: 14.5)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if useStream {
            req.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        }
        let token = TutorBackendServer.shared.authToken(for: url, explicitSessionToken: settings.sessionToken)
        if !token.isEmpty && isSecureOrLoopback(url) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let activeQuestion = context.customQuiz.flatMap { $0.question.isEmpty ? nil : $0.question }
            ?? context.step?.speech
            ?? ""
        let historyPayload: [[String: String]] = context.dialogueHistory.suffix(10).map {
            ["role": $0.role, "content": String($0.content.prefix(400))]
        }
        let configuredModel = settings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestMode = context.mode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "ask" : context.mode
        var payload: [String: Any] = [
            "course_id": context.courseID,
            "course_name": context.courseName,
            "subject_category": context.subjectCategory,
            "step_index": context.stepIndex,
            "step_count": context.stepCount,
            "question": activeQuestion,
            "expected_keywords": context.customQuiz?.expectedKeywords ?? context.step?.expectedKeywords ?? [],
            "student_answer": context.studentAnswer,
            "visual_lines": context.visualLines,
            "dialogue_history": historyPayload,
            "attempt_count": max(1, context.attemptCount),
            "mastery_summary": context.masterySummary,
            "material_excerpt": String(context.materialExcerpt.prefix(1200)),
            "model_tier": configuredModel.isEmpty ? "glm-4.7-flash" : configuredModel,
            // Contract v2: explain / ask / transition / recap + incremental chalkboard context
            "mode": requestMode,
            "board_lines": context.boardLines,
            "recent_partial_hits": context.recentPartialHits,
            "recent_missing_concepts": context.recentMissingConcepts,
            "hit_hint_rungs": context.hitHintRungs,
            // Contract v4: cross-session error-gene histogram for targeted probing
            "error_gene": context.errorGene
        ]
        if useStream {
            payload["stream"] = true
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        let finishWithFallback: (String) -> Void = { [weak self] reason in
            guard let self else { return }
            var fb = self.fallbackPolicy.decide(context: context)
            fb.tts = tts
            fb.providerName = "scripted-fallback"
            DispatchQueue.main.async {
                completion(self.guardian.validate(fb, context: context), reason)
            }
        }

        if useStream {
            var extractor: StreamingSpeechExtractor? = nil
            var finalTurnJSONData: Data? = nil
            let delegate = SSEGatewayStreamDelegate(
                protocolKind: .localBackendGateway,
                onDelta: { delta in
                    let trimmed = delta.trimmingCharacters(in: .whitespacesAndNewlines)
                    if extractor == nil && !trimmed.isEmpty {
                        let looksJSON = trimmed.hasPrefix("{") || trimmed.hasPrefix("```")
                        extractor = StreamingSpeechExtractor(expectJSON: looksJSON)
                    }
                    guard var activeExtractor = extractor else { return }
                    let clauses = activeExtractor.ingest(delta: delta)
                    let partial = activeExtractor.latestSpeech
                    extractor = activeExtractor
                    if !clauses.isEmpty {
                        DispatchQueue.main.async {
                            for clause in clauses {
                                onSpeechClause?(clause, partial)
                            }
                        }
                    }
                },
                onEvent: { eventName, payloadText in
                    if eventName == "turn", let data = payloadText.data(using: .utf8) {
                        finalTurnJSONData = data
                    }
                },
                onComplete: { [weak self] statusCode, nonSSEData, error in
                    guard let self else { return }
                    if let error {
                        let code = (error as NSError).code
                        finishWithFallback(code == NSURLErrorTimedOut ? "backend-timeout" : "backend-network-error")
                        return
                    }
                    guard statusCode == 200 else {
                        finishWithFallback("backend-http-\(statusCode)")
                        return
                    }
                    if var activeExtractor = extractor {
                        let tailClauses = activeExtractor.finalize()
                        let finalPartial = activeExtractor.latestSpeech
                        extractor = activeExtractor
                        if !tailClauses.isEmpty {
                            DispatchQueue.main.async {
                                for clause in tailClauses {
                                    onSpeechClause?(clause, finalPartial)
                                }
                            }
                        }
                    }
                    let turnData: Data
                    if let eventTurnData = finalTurnJSONData {
                        turnData = eventTurnData
                    } else if !nonSSEData.isEmpty {
                        turnData = nonSSEData
                    } else if let raw = extractor?.rawContent, !raw.isEmpty {
                        let cleaned = Self.extractJSONObject(from: raw)
                        turnData = Data(cleaned.utf8)
                    } else {
                        finishWithFallback("backend-invalid-json")
                        return
                    }
                    guard let turn = self.parseTurnJSON(
                        data: turnData,
                        context: context,
                        tts: tts,
                        providerName: "backend-turn-api",
                        estimatedTokens: max(80, turnData.count / 3)
                    ) else {
                        finishWithFallback("backend-invalid-json")
                        return
                    }
                    let guarded = self.guardian.validate(turn, context: context)
                    if guarded.confidence < 0.55 {
                        finishWithFallback("guardian-low-confidence")
                        return
                    }
                    DispatchQueue.main.async {
                        completion(guarded, "")
                    }
                }
            )
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 14.5
            config.timeoutIntervalForResource = 14.5
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            session.dataTask(with: req).resume()
            return
        }

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                let code = (error as NSError).code
                finishWithFallback(code == NSURLErrorTimedOut ? "backend-timeout" : "backend-network-error")
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data else {
                finishWithFallback("backend-http-\(status)")
                return
            }
            guard let turn = self.parseTurnJSON(data: data, context: context, tts: tts, providerName: "backend-turn-api", estimatedTokens: max(80, data.count / 3)) else {
                finishWithFallback("backend-invalid-json")
                return
            }
            let guarded = self.guardian.validate(turn, context: context)
            if guarded.confidence < 0.55 {
                finishWithFallback("guardian-low-confidence")
                return
            }
            DispatchQueue.main.async {
                completion(guarded, "")
            }
        }.resume()
    }

    static func formatErrorGenePromptNote(_ errorGene: [String: Int]) -> String {
        let sorted = errorGene
            .filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
        guard !sorted.isEmpty else { return "" }
        let items = sorted.prefix(3).map { tag, count -> String in
            let guidance: String
            switch tag {
            case "causal_reversal":
                guidance = "反复出现因果反转，追问时必须用反例核对先后前提"
            case "partial_omission":
                guidance = "容易只答半截漏前提，须提示补全缺失条件"
            case "concept_miss", "concept_confusion":
                guidance = "易混淆关键概念边界，优先做辨析对比"
            default:
                guidance = "需结合前提反例重点确认"
            }
            return "\(tag)(×\(count)：\(guidance))"
        }
        return "\n学生历史错因基因：\(items.joined(separator: "；"))"
    }

    static func resolvedModelName(rawModel: String, url: URL, preset: CloudLLMProviderPreset) -> String {
        let trimmed = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return preset.defaultModelID.isEmpty ? "glm-4.7-flash" : preset.defaultModelID
        }
        // Zhipu retired glm-4.5-flash (2026-01-30) and routes legacy aliases to glm-4.7-flash.
        if trimmed == "glm-4.5" {
            return "glm-4.7-flash"
        }
        // DeepSeek's API identifier for DeepSeek-V4.1-Flash is "deepseek-flash".
        if (url.host ?? "").lowercased().contains("deepseek.com"),
           trimmed.lowercased() == "deepseek-v4.1-flash" {
            return "deepseek-flash"
        }
        return trimmed
    }

    static func usesMaxCompletionTokens(forModel modelName: String) -> Bool {
        let lower = modelName.lowercased()
        return lower.hasPrefix("gpt-5")
            || lower.hasPrefix("gpt-6")
            || lower.hasPrefix("o1")
            || lower.hasPrefix("o3")
            || lower.hasPrefix("o4")
    }

    static func makeAnthropicMessages(from dialogueHistory: [DialogueEntry], userPrompt: String) -> [[String: String]] {
        var combined: [[String: String]] = []
        let appendMerged: (String, String) -> Void = { role, content in
            let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            if let last = combined.last, last["role"] == role {
                combined[combined.count - 1]["content"] = (last["content"] ?? "") + "\n" + clean
            } else {
                combined.append(["role": role, "content": clean])
            }
        }
        for item in dialogueHistory.suffix(10) {
            let role = item.role == "tutor" ? "assistant" : "user"
            appendMerged(role, String(item.content.prefix(400)))
        }
        appendMerged("user", userPrompt)
        while let first = combined.first, first["role"] != "user" {
            combined.removeFirst()
        }
        return combined
    }

    static func makeGatewayURLRequest(
        url: URL,
        context: LessonContext,
        settings: VoiceSettings,
        apiKey: String,
        stream: Bool
    ) -> (request: URLRequest, modelName: String, userPrompt: String, protocolKind: CloudLLMProtocol) {
        let matchedPreset = CloudLLMProviderCatalog.matchingPreset(
            agentTurnEndpoint: settings.agentTurnEndpoint,
            llmEndpoint: url.absoluteString,
            llmProviderID: settings.llmProviderID
        )
        let protocolKind = CloudLLMProviderCatalog.resolvedProtocol(
            agentTurnEndpoint: settings.agentTurnEndpoint,
            llmEndpoint: url.absoluteString,
            llmProviderID: settings.llmProviderID
        )
        let modelName = resolvedModelName(rawModel: settings.llmModel, url: url, preset: matchedPreset)

        let expected = (context.customQuiz?.expectedKeywords ?? context.step?.expectedKeywords ?? []).joined(separator: "、")
        let masteryNote = context.masterySummary.isEmpty ? "" : "\n当前学情：\(context.masterySummary)"
        let materialNote = context.materialExcerpt.isEmpty ? "" : "\n课程资料片段：\(String(context.materialExcerpt.prefix(1200)))"
        let errorGeneNote = Self.formatErrorGenePromptNote(context.errorGene)
        let attemptNote = "\n当前同一问题已作答第 \(max(1, context.attemptCount)) 次（若 >= 2 次仍卡住，需降维打比方引导，严禁重复相同话术或直接泄题）。"
        let sysPrompt = """
        你是「同桌老师」1对1语音私教。当前学科：\(context.courseName)（\(context.subjectCategory)）。\(masteryNote)\(materialNote)\(errorGeneNote)\(attemptNote)
        请严格只输出一个 JSON 对象，且第一个字段必须是 "speech"：
        {"speech":"2句简练自然口语点评加追问(<=140字)","boardLines":["板书1","板书2"],"nextAction":"advance或listen或hold","expectedConcepts":["词1"],"confidence":0.0到1.0,"evidence":["依据片段"],"accepted":true或false}
        规则：口语极简干脆，首句直接给反馈；若学生听不懂/要例子，用生活类比把问题拆小再设 nextAction="listen"；若学生只答对一半，先肯定命中点再顺势追问缺失部分；答对先肯定再点因果词（\(expected)）；严格科目必须填 evidence；未通过且尝试 < 3 次时严禁直接泄露完整标准答案。
        """
        let activeQuestion = context.customQuiz.flatMap { $0.question.isEmpty ? nil : $0.question }
            ?? context.step?.speech
            ?? "节点抽查"
        let errorBrief = context.errorGene
            .filter { $0.value >= 2 }
            .sorted { $0.value > $1.value }
            .map { "\($0.key)×\($0.value)" }
            .joined(separator: ", ")
        let userErrorSuffix = errorBrief.isEmpty ? "" : "\n历史高频错因基因：\(errorBrief)"
        let userPrompt = "老师当前问题：\(activeQuestion)\n学生最新回答（第\(max(1, context.attemptCount))次尝试）：\(context.studentAnswer)\(userErrorSuffix)"

        var req = URLRequest(url: url, timeoutInterval: 14.5)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String: Any]

        if protocolKind == .anthropicMessages {
            if !cleanKey.isEmpty && isSecureOrLoopback(url) {
                req.setValue(cleanKey, forHTTPHeaderField: "x-api-key")
            }
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = [
                "model": modelName,
                "max_tokens": 680,
                "temperature": 0.35,
                "system": sysPrompt,
                "messages": makeAnthropicMessages(from: context.dialogueHistory, userPrompt: userPrompt),
                "stream": stream
            ]
        } else {
            if !cleanKey.isEmpty && isSecureOrLoopback(url) {
                req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
            }
            var messages: [[String: String]] = [["role": "system", "content": sysPrompt]]
            for item in context.dialogueHistory.suffix(10) {
                let role = item.role == "tutor" ? "assistant" : "user"
                let clean = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    messages.append(["role": role, "content": String(clean.prefix(400))])
                }
            }
            messages.append(["role": "user", "content": userPrompt])
            body = [
                "model": modelName,
                "messages": messages,
                "stream": stream
            ]
            if usesMaxCompletionTokens(forModel: modelName) {
                body["max_completion_tokens"] = 768
            } else {
                body["temperature"] = 0.35
                body["max_tokens"] = 680
            }
            if modelName.hasPrefix("glm-4.5") || modelName.hasPrefix("glm-4.7") || modelName.hasPrefix("glm-5") {
                body["thinking"] = ["type": "disabled"]
            }
        }

        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return (req, modelName, userPrompt, protocolKind)
    }

    static func extractSSEDelta(fromPayload payload: String, protocolKind: CloudLLMProtocol) -> String? {
        guard !payload.isEmpty, payload != "[DONE]" else { return nil }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        if protocolKind == .localBackendGateway {
            if let delta = json["delta"] as? String, !delta.isEmpty {
                return delta
            }
            if let text = json["text"] as? String, !text.isEmpty {
                return text
            }
            if let content = json["content"] as? String, !content.isEmpty {
                return content
            }
        }

        if protocolKind == .anthropicMessages {
            let eventType = (json["type"] as? String) ?? ""
            if eventType == "content_block_delta",
               let delta = json["delta"] as? [String: Any] {
                let deltaType = delta["type"] as? String
                if (deltaType == nil || deltaType == "text_delta"),
                   let text = delta["text"] as? String,
                   !text.isEmpty {
                    return text
                }
            } else if eventType == "content_block_start",
                      let block = json["content_block"] as? [String: Any],
                      (block["type"] as? String) == "text",
                      let text = block["text"] as? String,
                      !text.isEmpty {
                return text
            }
            return nil
        }

        guard let choices = json["choices"] as? [[String: Any]],
              let first = choices.first else { return nil }
        if let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String,
           !content.isEmpty {
            return content
        }
        if let msg = first["message"] as? [String: Any],
           let content = msg["content"] as? String,
           !content.isEmpty {
            return content
        }
        return nil
    }

    static func extractGatewayTextAndTokens(from data: Data, protocolKind: CloudLLMProtocol) -> (text: String, totalTokens: Int?)? {
        guard let outer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let usage = outer["usage"] as? [String: Any]

        if protocolKind == .anthropicMessages {
            guard let blocks = outer["content"] as? [[String: Any]] else { return nil }
            let textParts: [String] = blocks.compactMap { block in
                let blockType = block["type"] as? String
                guard blockType == nil || blockType == "text" else { return nil }
                return block["text"] as? String
            }
            let joined = textParts.joined()
            guard !joined.isEmpty else { return nil }
            let inputTokens = usage?["input_tokens"] as? Int ?? 0
            let outputTokens = usage?["output_tokens"] as? Int ?? 0
            let sum = inputTokens + outputTokens
            return (joined, sum > 0 ? sum : nil)
        }

        guard let choices = outer["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String,
              !content.isEmpty else {
            return nil
        }
        let totalTokens = usage?["total_tokens"] as? Int
        return (content, totalTokens)
    }

    private func requestModelGatewayTurn(
        url: URL,
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        let trimmedKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = settings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = !trimmedKey.isEmpty ? trimmedKey : trimmedToken
        let hostLower = url.host?.lowercased() ?? ""
        let isLoopbackHost = hostLower == "127.0.0.1" || hostLower == "localhost" || hostLower == "::1"
        if !isLoopbackHost && effectiveKey.isEmpty {
            var fb = fallbackPolicy.decide(context: context)
            fb.tts = tts
            fb.providerName = "scripted-fallback"
            DispatchQueue.main.async {
                completion(self.guardian.validate(fb, context: context), "gateway-http-401")
            }
            return
        }

        let useStream = onSpeechClause != nil
        let built = Self.makeGatewayURLRequest(
            url: url,
            context: context,
            settings: settings,
            apiKey: effectiveKey,
            stream: useStream
        )
        let req = built.request
        let modelName = built.modelName
        let userPrompt = built.userPrompt
        let protocolKind = built.protocolKind

        let finishWithFallback: (String) -> Void = { [weak self] reason in
            guard let self else { return }
            var fb = self.fallbackPolicy.decide(context: context)
            fb.tts = tts
            fb.providerName = "scripted-fallback"
            DispatchQueue.main.async {
                completion(self.guardian.validate(fb, context: context), reason)
            }
        }

        if useStream {
            var extractor = StreamingSpeechExtractor(expectJSON: true)
            let delegate = SSEGatewayStreamDelegate(
                protocolKind: protocolKind,
                onDelta: { delta in
                    let clauses = extractor.ingest(delta: delta)
                    let partial = extractor.latestSpeech
                    if !clauses.isEmpty {
                        DispatchQueue.main.async {
                            for clause in clauses {
                                onSpeechClause?(clause, partial)
                            }
                        }
                    }
                },
                onComplete: { [weak self] statusCode, nonSSEData, error in
                    guard let self else { return }
                    if let error {
                        let code = (error as NSError).code
                        finishWithFallback(code == NSURLErrorTimedOut ? "gateway-timeout" : "gateway-network-error")
                        return
                    }
                    guard statusCode == 200 else {
                        finishWithFallback("gateway-http-\(statusCode)")
                        return
                    }
                    let tailClauses = extractor.finalize()
                    let finalPartial = extractor.latestSpeech
                    if !tailClauses.isEmpty {
                        DispatchQueue.main.async {
                            for clause in tailClauses {
                                onSpeechClause?(clause, finalPartial)
                            }
                        }
                    }
                    let fullContent: String
                    var reportedTokens: Int? = nil
                    if !extractor.rawContent.isEmpty {
                        fullContent = extractor.rawContent
                    } else if let extracted = Self.extractGatewayTextAndTokens(from: nonSSEData, protocolKind: protocolKind) {
                        fullContent = extracted.text
                        reportedTokens = extracted.totalTokens
                    } else {
                        finishWithFallback("gateway-invalid-envelope")
                        return
                    }
                    let totalTokens = reportedTokens ?? max(90, (userPrompt.count + fullContent.count) / 2)
                    let cleanedJSON = Self.extractJSONObject(from: fullContent)
                    guard let payloadData = cleanedJSON.data(using: .utf8),
                          let turn = self.parseTurnJSON(data: payloadData, context: context, tts: tts, providerName: "gateway:\(modelName)", estimatedTokens: totalTokens) else {
                        finishWithFallback("gateway-invalid-turn-json")
                        return
                    }
                    let guarded = self.guardian.validate(turn, context: context)
                    guard guarded.confidence >= 0.55 else {
                        finishWithFallback("guardian-low-confidence")
                        return
                    }
                    DispatchQueue.main.async {
                        completion(guarded, "")
                    }
                }
            )
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 14.5
            config.timeoutIntervalForResource = 14.5
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            session.dataTask(with: req).resume()
            return
        }

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                let code = (error as NSError).code
                finishWithFallback(code == NSURLErrorTimedOut ? "gateway-timeout" : "gateway-network-error")
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data else {
                finishWithFallback("gateway-http-\(status)")
                return
            }
            guard let extracted = Self.extractGatewayTextAndTokens(from: data, protocolKind: protocolKind) else {
                finishWithFallback("gateway-invalid-envelope")
                return
            }
            let totalTokens = extracted.totalTokens ?? max(90, (userPrompt.count + extracted.text.count) / 2)
            let cleanedJSON = Self.extractJSONObject(from: extracted.text)
            guard let payloadData = cleanedJSON.data(using: .utf8),
                  let turn = self.parseTurnJSON(data: payloadData, context: context, tts: tts, providerName: "gateway:\(modelName)", estimatedTokens: totalTokens) else {
                finishWithFallback("gateway-invalid-turn-json")
                return
            }
            let guarded = self.guardian.validate(turn, context: context)
            if guarded.confidence < 0.55 {
                finishWithFallback("guardian-low-confidence")
                return
            }
            DispatchQueue.main.async {
                completion(guarded, "")
            }
        }.resume()
    }

    static func extractJSONObject(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var inString = false
        var escaped = false
        var depth = 0
        var objectStart: String.Index?

        for idx in trimmed.indices {
            let ch = trimmed[idx]
            if escaped {
                escaped = false
                continue
            }
            if inString {
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                continue
            }
            if ch == "\"" {
                inString = true
            } else if ch == "{" {
                if depth == 0 {
                    objectStart = idx
                }
                depth += 1
            } else if ch == "}" {
                if depth > 0 {
                    depth -= 1
                    if depth == 0, let start = objectStart {
                        let candidate = String(trimmed[start...idx])
                        if let data = candidate.data(using: .utf8),
                           (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
                            return candidate
                        }
                        objectStart = nil
                    }
                }
            }
        }
        return trimmed
    }

    private func parseTurnJSON(
        data: Data,
        context: LessonContext,
        tts: TTSDirectives,
        providerName: String,
        estimatedTokens: Int
    ) -> LessonTurn? {
        guard let payload = try? JSONDecoder().decode(RemoteTurnPayload.self, from: data) else { return nil }
        let speech = payload.speech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !speech.isEmpty else { return nil }
        let action = LessonNextAction(rawValue: payload.nextAction ?? "") ?? (context.customQuiz != nil ? .hold : .advance)
        let accepted = payload.accepted ?? ((payload.confidence ?? 0.8) >= 0.75)
        let expected = payload.expectedConcepts ?? context.customQuiz?.expectedKeywords ?? context.step?.expectedKeywords ?? []
        let evidence = payload.evidence ?? []
        var deltas = payload.masteryDeltas ?? []
        if deltas.isEmpty, accepted, let nodeID = context.customQuiz?.nodeID ?? context.step?.linkedNodeID {
            deltas = [MasteryDelta(nodeID: nodeID, state: .mastered)]
        }
        let resolvedProvider = payload.modelUsed.map { "\(providerName):\($0)" } ?? providerName
        let resolvedTokens = payload.totalTokens ?? estimatedTokens
        let resolvedMode = (payload.mode ?? context.mode).trimmingCharacters(in: .whitespacesAndNewlines)
        let isExplainMode = resolvedMode == "explain" || resolvedMode == "transition" || resolvedMode == "recap"
        // Explain / transition turns are not graded: `accepted` is meaningless there.
        let finalAccepted: Bool? = isExplainMode ? nil : accepted
        let shouldClearQuiz = !isExplainMode
            && context.customQuiz != nil
            && (accepted || action != .listen || context.attemptCount >= 3)
        let finalAction: LessonNextAction = isExplainMode ? (action == .advance ? .advance : .listen) : action
        var finalDeltas = deltas
        if isExplainMode { finalDeltas = [] }
        let resolvedBoard: BoardAction?
        if let boardAction = payload.boardAction {
            var board = boardAction
            if let revealIndex = payload.revealIndex {
                board.revealIndex = revealIndex
            }
            if let highlights = payload.highlightLineIndexes, !highlights.isEmpty {
                board.highlightLineIndexes = highlights
            }
            if let emphasis = payload.emphasisTerms, !emphasis.isEmpty {
                board.emphasisTerms = emphasis
            }
            if let strikes = payload.strikeLineIndexes, !strikes.isEmpty {
                board.strikeLineIndexes = strikes
            }
            resolvedBoard = board
        } else if let lines = payload.boardLines, !lines.isEmpty {
            resolvedBoard = BoardAction(
                lines: lines,
                highlightLineIndexes: payload.highlightLineIndexes ?? [],
                emphasisTerms: payload.emphasisTerms ?? [],
                strikeLineIndexes: payload.strikeLineIndexes ?? []
            )
        } else {
            resolvedBoard = nil
        }
        return LessonTurn(
            kind: isExplainMode ? .explain : (context.customQuiz != nil ? .nodeQuiz : .grade),
            speech: speech,
            board: resolvedBoard,
            nextAction: finalAction,
            masteryDeltas: finalDeltas,
            expectedConcepts: expected,
            confidence: payload.confidence ?? (accepted ? 0.88 : 0.72),
            tts: tts,
            evidence: evidence,
            clearWrongQuestion: !isExplainMode && context.customQuiz == nil && accepted,
            clearCustomQuiz: shouldClearQuiz,
            advanceDelay: 0.85,
            estimatedTokens: resolvedTokens,
            providerName: resolvedProvider,
            accepted: finalAccepted,
            partialHits: payload.partialHits ?? [],
            missingConcepts: payload.missingConcepts ?? [],
            rStage: payload.rStage ?? "",
            errorType: payload.errorType ?? "",
            scaffoldLevel: payload.scaffoldLevel ?? 0,
            replaced: payload.replaced ?? false,
            mode: resolvedMode,
            revealPlan: payload.revealPlan ?? []
        )
    }
}

struct TutorRuntime {
    var policy: LessonPolicy
    var remotePolicy: RemoteAgentLessonPolicy
    var grader: Grader
    var planner: Planner
    var curriculum: Curriculum
    var voiceDirector: VoiceDirector
    var guardian: Guardian

    func decide(context: LessonContext, tts: TTSDirectives) -> (turn: LessonTurn, event: LessonRuntimeEvent) {
        let startedAt = Date()
        var turn = policy.decide(context: context)
        turn.tts = tts
        turn = guardian.validate(turn, context: context)
        turn.nextAction = curriculum.nextAction(for: turn)
        turn.tts = voiceDirector.directives(for: turn)
        let event = makeEvent(turn: turn, context: context, startedAt: startedAt, accepted: turn.kind == .explain ? nil : (turn.accepted ?? turn.clearWrongQuestion))
        return (turn, event)
    }

    func decideAsync(
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, LessonRuntimeEvent) -> Void
    ) {
        let startedAt = Date()
        if settings.lessonProviderMode == .remoteAgent {
            remotePolicy.decideAsync(
                context: context,
                settings: settings,
                tts: tts,
                onSpeechClause: onSpeechClause
            ) { turn, fallbackReason in
                var finalTurn = guardian.validate(turn, context: context)
                finalTurn.nextAction = curriculum.nextAction(for: finalTurn)
                finalTurn.tts = voiceDirector.directives(for: finalTurn)
                let accepted = finalTurn.kind == .explain ? nil : (finalTurn.accepted ?? finalTurn.clearWrongQuestion)
                var event = makeEvent(turn: finalTurn, context: context, startedAt: startedAt, accepted: accepted)
                event.policy = fallbackReason.isEmpty ? finalTurn.providerName : "remote_agent->scripted"
                event.fallbackReason = fallbackReason
                event.estimatedTokens = finalTurn.estimatedTokens
                completion(finalTurn, event)
            }
            return
        }
        let syncResult = decide(context: context, tts: tts)
        completion(syncResult.turn, syncResult.event)
    }

    /// Contract v2 · step opening. Runs the remote agent in `.remoteAgent` mode (streaming when
    /// `onSpeechClause` is provided) and always falls back to the scripted explain turn.
    /// Never throws and never reports an error to the UI.
    func decideOpening(
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        decideScaffolded(mode: "explain", context: context, settings: settings, tts: tts, onSpeechClause: onSpeechClause, completion: completion)
    }

    /// Contract v2 · step transition / recap. Same fallback guarantees as `decideOpening`.
    /// Pass `mode: "recap"` for lesson closing (R7 wrap-up) — both are non-grading modes.
    func decideTransition(
        mode: String = "transition",
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)? = nil,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        let requested = mode.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = requested == "recap" ? "recap" : "transition"
        decideScaffolded(mode: resolved, context: context, settings: settings, tts: tts, onSpeechClause: onSpeechClause, completion: completion)
    }

    private func decideScaffolded(
        mode: String,
        context: LessonContext,
        settings: VoiceSettings,
        tts: TTSDirectives,
        onSpeechClause: ((String, String) -> Void)?,
        completion: @escaping (LessonTurn, String) -> Void
    ) {
        var scoped = context
        scoped.mode = mode
        if scoped.studentAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            scoped.studentAnswer = ""
        }
        if settings.lessonProviderMode == .remoteAgent {
            remotePolicy.decideAsync(
                context: scoped,
                settings: settings,
                tts: tts,
                onSpeechClause: onSpeechClause
            ) { [guardian, curriculum, voiceDirector] turn, fallbackReason in
                // Contract v2: opening/transition failures must fall back to the scripted
                // *explain* turn, never to a scripted grade turn (the remote policy's own
                // fallback is grade-shaped, which would ask a question before teaching).
                let needsExplainFallback = !fallbackReason.isEmpty
                    || turn.providerName.hasPrefix("scripted")
                    || turn.kind != .explain
                var finalTurn = needsExplainFallback
                    ? ScriptedLessonPolicy.explainTurn(context: scoped, tts: tts)
                    : turn
                if finalTurn.mode.isEmpty { finalTurn.mode = mode }
                finalTurn = guardian.validate(finalTurn, context: scoped)
                finalTurn.nextAction = curriculum.nextAction(for: finalTurn)
                finalTurn.tts = voiceDirector.directives(for: finalTurn)
                completion(finalTurn, needsExplainFallback ? (fallbackReason.isEmpty ? "explain-fallback" : fallbackReason) : "")
            }
            return
        }
        let local = explain(context: scoped, tts: tts)
        completion(local.turn, "")
    }

    /// Synchronous explain fallback (scripted engine). Keeps the legacy `step.speech`
    /// wording, but now emits an incremental `BoardAction` with highlight/emphasis metadata.
    func explain(context: LessonContext, tts: TTSDirectives) -> (turn: LessonTurn, event: LessonRuntimeEvent) {
        let startedAt = Date()
        var turn = ScriptedLessonPolicy.explainTurn(context: context, tts: tts)
        turn = guardian.validate(turn, context: context)
        turn.nextAction = curriculum.nextAction(for: turn)
        turn.tts = voiceDirector.directives(for: turn)
        let event = makeEvent(turn: turn, context: context, startedAt: startedAt, accepted: nil)
        return (turn, event)
    }

    private func makeEvent(turn: LessonTurn, context: LessonContext, startedAt: Date, accepted: Bool?) -> LessonRuntimeEvent {
        LessonRuntimeEvent(
            id: UUID().uuidString,
            timestamp: TutorEventLog.isoString(),
            courseID: context.courseID,
            courseName: context.courseName,
            stepIndex: context.stepIndex,
            stepCount: context.stepCount,
            kind: turn.kind.rawValue,
            policy: policy.policyID,
            accepted: accepted,
            confidence: turn.confidence,
            nextAction: turn.nextAction.rawValue,
            speech: turn.speech,
            boardLines: turn.board?.lines ?? [],
            expectedConcepts: turn.expectedConcepts,
            evidence: turn.evidence,
            masteryDeltas: turn.masteryDeltas,
            latencyMs: Date().timeIntervalSince(startedAt) * 1000,
            fallbackReason: "",
            visualLines: context.visualLines,
            studentAnswer: context.studentAnswer,
            tts: turn.tts,
            estimatedTokens: turn.estimatedTokens
        )
    }

    static func scripted() -> TutorRuntime {
        let grader = ScriptedGrader()
        let guardian = LessonGuardian()
        let scriptedPolicy = ScriptedLessonPolicy(grader: grader, guardian: guardian)
        return TutorRuntime(
            policy: scriptedPolicy,
            remotePolicy: RemoteAgentLessonPolicy(fallbackPolicy: scriptedPolicy, guardian: guardian),
            grader: grader,
            planner: MaterialPlanner(),
            curriculum: GuardedCurriculum(),
            voiceDirector: SettingsVoiceDirector(),
            guardian: guardian
        )
    }
}

struct TutorTelemetrySummary {
    var totalTurns: Int
    var scriptedTurns: Int
    var remoteTurns: Int
    var fallbackCount: Int
    var avgScriptedLatencyMs: Double
    var avgRemoteLatencyMs: Double
    var passRate: Double
    var totalEstimatedTokens: Int

    var fallbackRate: Double {
        let attemptedRemote = remoteTurns + fallbackCount
        guard attemptedRemote > 0 else { return 0 }
        return Double(fallbackCount) / Double(attemptedRemote)
    }
}

enum TutorEventLog {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/events.jsonl")
    }

    private static var tombstoneURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/events-tombstone.json")
    }

    private static let ioQueue = DispatchQueue(label: "local.tutorvoice.eventlog")

    private struct EventTombstone: Codable {
        var isDeleted: Bool
        var deletedAt: String
    }

    static func isoString(_ date: Date = Date()) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.string(from: date)
    }

    static func maskPII(_ text: String) -> String {
        var result = text
        let patterns: [(String, String)] = [
            ("(?<!\\d)(1[3-9]\\d)(\\d{4})(\\d{4})(?!\\d)", "$1****$3"),
            ("(?<!\\d)(\\d{6})\\d{8}(\\d{3}[0-9Xx])(?!\\d)", "$1********$2"),
            ("([A-Za-z0-9._%+-])[A-Za-z0-9._%+-]*(@[A-Za-z0-9.-]+\\.[A-Za-z]{2,})", "$1***$2")
        ]
        for (pattern, template) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
            }
        }
        return result
    }

    static func loadAll(from customFileURL: URL? = nil, tombstone customTombstoneURL: URL? = nil) -> [LessonRuntimeEvent] {
        let targetFile = customFileURL ?? fileURL
        let targetTombstone = customTombstoneURL ?? tombstoneURL
        return ioQueue.sync {
            guard let text = try? String(contentsOf: targetFile, encoding: .utf8) else { return [] }
            let clearedAt: String? = {
                guard let tData = try? Data(contentsOf: targetTombstone),
                      let t = try? JSONDecoder().decode(EventTombstone.self, from: tData),
                      t.isDeleted else { return nil }
                return t.deletedAt
            }()
            let decoder = JSONDecoder()
            return text
                .split(whereSeparator: \.isNewline)
                .compactMap { line in
                    guard let data = String(line).data(using: .utf8),
                          let ev = try? decoder.decode(LessonRuntimeEvent.self, from: data) else { return nil }
                    if let clearedAt, ev.timestamp <= clearedAt {
                        return nil
                    }
                    return ev
                }
        }
    }

    static func summarize(from customFileURL: URL? = nil) -> TutorTelemetrySummary {
        let events = loadAll(from: customFileURL)
        let gradeEvents = events.filter { $0.kind != LessonTurnKind.explain.rawValue }
        let scripted = gradeEvents.filter { $0.policy == "scripted" }
        let remoteSuccess = gradeEvents.filter { $0.fallbackReason.isEmpty && $0.policy != "scripted" }
        let fallbacks = gradeEvents.filter { !$0.fallbackReason.isEmpty }
        let acceptedCount = gradeEvents.filter { $0.accepted == true }.count
        let avgS = scripted.isEmpty ? 0 : scripted.map(\.latencyMs).reduce(0, +) / Double(scripted.count)
        let avgR = remoteSuccess.isEmpty ? 0 : remoteSuccess.map(\.latencyMs).reduce(0, +) / Double(remoteSuccess.count)
        let pass = gradeEvents.isEmpty ? 0 : Double(acceptedCount) / Double(gradeEvents.count)
        let tokens = events.map(\.estimatedTokens).reduce(0, +)
        return TutorTelemetrySummary(
            totalTurns: events.count,
            scriptedTurns: scripted.count,
            remoteTurns: remoteSuccess.count,
            fallbackCount: fallbacks.count,
            avgScriptedLatencyMs: avgS,
            avgRemoteLatencyMs: avgR,
            passRate: pass,
            totalEstimatedTokens: tokens
        )
    }

    static func clear(file customFileURL: URL? = nil, tombstone customTombstoneURL: URL? = nil) {
        let targetFile = customFileURL ?? fileURL
        let targetTombstone = customTombstoneURL ?? tombstoneURL
        ioQueue.sync {
            let fm = FileManager.default
            if fm.fileExists(atPath: targetFile.path) {
                try? fm.removeItem(at: targetFile)
            }
            if fm.fileExists(atPath: targetTombstone.path) {
                try? fm.removeItem(at: targetTombstone)
            }
        }
    }

    static func dataFootprintSummary() -> String {
        let fm = FileManager.default
        let eventBytes = (try? fm.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
        let stateBytes = (try? fm.attributesOfItem(atPath: PlatformStateStore.fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
        let matBytes = (try? fm.attributesOfItem(atPath: MaterialStore.fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
        let totalBytes = eventBytes + stateBytes + matBytes
        let totalKB = totalBytes == 0 ? 0 : max(1, (totalBytes + 1023) / 1024)
        return "events \(eventBytes / 1024)KB · state \(stateBytes / 1024)KB · materials \(matBytes / 1024)KB（总计约 \(totalKB)KB，麦克风录音不落盘）"
    }

    static func append(_ event: LessonRuntimeEvent, to customFileURL: URL? = nil) {
        let targetFile = customFileURL ?? fileURL
        ioQueue.sync {
            var sanitized = event
            sanitized.studentAnswer = maskPII(event.studentAnswer)
            sanitized.speech = maskPII(event.speech)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard var line = try? encoder.encode(sanitized) else { return }
            let dir = targetFile.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            line.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: targetFile) {
                handle.seekToEndOfFile()
                try? handle.write(contentsOf: line)
                try? handle.close()
            } else {
                try? line.write(to: targetFile, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetFile.path)
            }
        }
    }
}

// MARK: - Remote Agent Connection Diagnostics

enum RemoteAgentDiagnostics {
    struct ConnectionCheckResult {
        let connected: Bool
        let isRuleFallbackOnly: Bool
        let message: String
    }

    static func resolvedPresetLabel(for settings: VoiceSettings, url: URL? = nil) -> String {
        let preset = CloudLLMProviderCatalog.matchingPreset(
            agentTurnEndpoint: settings.agentTurnEndpoint,
            llmEndpoint: settings.llmEndpoint,
            llmProviderID: settings.llmProviderID
        )
        if !CloudLLMProviderCatalog.isCustomPreset(preset.id) {
            return preset.shortName
        }
        if let host = url?.host, !host.isEmpty {
            return host
        }
        if let parsed = URL(string: settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
           let host = parsed.host, !host.isEmpty {
            return host
        }
        return "ModelGateway"
    }

    static func makeProbeRequest(
        url: URL,
        settings: VoiceSettings,
        apiKey: String,
        protocolKind: CloudLLMProtocol,
        modelName: String
    ) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        var payload: [String: Any]
        if protocolKind == .anthropicMessages {
            if !cleanKey.isEmpty && isSecureOrLoopback(url) {
                req.setValue(cleanKey, forHTTPHeaderField: "x-api-key")
            }
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            payload = [
                "model": modelName,
                "max_tokens": 16,
                "messages": [["role": "user", "content": "ping"]]
            ]
        } else {
            if !cleanKey.isEmpty && isSecureOrLoopback(url) {
                req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
            }
            payload = [
                "model": modelName,
                "messages": [["role": "user", "content": "ping"]]
            ]
            if RemoteAgentLessonPolicy.usesMaxCompletionTokens(forModel: modelName) {
                payload["max_completion_tokens"] = 16
            } else {
                payload["max_tokens"] = 16
            }
            if modelName.hasPrefix("glm-4.5") || modelName.hasPrefix("glm-4.7") {
                payload["thinking"] = ["type": "disabled"]
            }
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        return req
    }

    static func formatProbeHTTPError(
        statusCode: Int,
        presetLabel: String,
        endpointURL: String,
        modelName: String,
        responseData: Data?
    ) -> String {
        var upstreamHint = ""
        if let responseData,
           let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any] {
            let errObj = json["error"] as? [String: Any]
            let rawMsg = (errObj?["message"] as? String) ?? (json["message"] as? String) ?? ""
            let cleaned = rawMsg.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            if !cleaned.isEmpty {
                let clipped = cleaned.count > 80 ? String(cleaned.prefix(78)) + "…" : cleaned
                upstreamHint = " [\(clipped)]"
            }
        }
        switch statusCode {
        case 401, 403:
            return "\(presetLabel) 鉴权失败 (HTTP \(statusCode)，\(endpointURL))：请检查 API Key 是否有效\(upstreamHint)"
        case 404:
            return "\(presetLabel) 接口或模型不存在 (HTTP 404，\(endpointURL))：请检查接口路径与模型名 \(modelName)\(upstreamHint)"
        default:
            return "\(presetLabel) 返回 HTTP \(statusCode)（\(endpointURL)）：请检查模型名 \(modelName) 与接口路径\(upstreamHint)"
        }
    }

    static func friendlyReason(_ code: String, settings: VoiceSettings) -> String {
        let llmEndpoint = settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let agentEndpoint = settings.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let presetLabel = resolvedPresetLabel(for: settings)
        switch code {
        case "remote-unconfigured":
            return "未配置 Agent 或 ModelGateway 地址"
        case "gateway-network-error":
            if llmEndpoint.contains("127.0.0.1:11434") || llmEndpoint.contains("localhost:11434") {
                return "本机 Ollama (11434) 未启动；可在右上角设置改填云端 API Key 或切换本地专项网关 (8787)"
            }
            return "\(presetLabel) 无法访问，请检查网络或接口地址"
        case "backend-network-error":
            if agentEndpoint.contains("127.0.0.1:8787") || agentEndpoint.contains("localhost:8787") {
                return "本地专项网关 (8787) 未就绪，请检查设置"
            }
            return "远程专项网关无法连接"
        case "gateway-timeout", "backend-timeout":
            return "\(presetLabel) 响应超时，已回退脚本引擎"
        case "gateway-http-401", "backend-http-401":
            return "\(presetLabel) 鉴权失败 (401)：请检查 API Key 或 Session Token"
        case "gateway-http-403", "backend-http-403":
            return "\(presetLabel) 权限拒绝 (403)：请检查 API Key 权限或账户状态"
        case "gateway-http-404", "backend-http-404":
            return "\(presetLabel) 接口或模型未找到 (404)：请检查 URL 与模型名"
        case "gateway-http-429", "backend-http-429":
            return "\(presetLabel) 上游接口限流或额度不足 (429)"
        case "guardian-low-confidence":
            return "回答未通过 Guardian 严谨性校验，已回退脚本"
        default:
            return code
        }
    }

    static func probeConnection(
        settings: VoiceSettings,
        activeVerifyGateway: Bool = false,
        completion: @escaping (ConnectionCheckResult) -> Void
    ) {
        let agentURLStr = settings.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let agentURL = URL(string: agentURLStr),
           let scheme = agentURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           isSecureOrLoopback(agentURL) {
            TutorBackendServer.shared.whenReady(endpointURL: agentURL, settings: settings) { status in
                if status.healthy {
                    let model = status.defaultModel.isEmpty ? "glm-4.7-flash" : status.defaultModel
                    if status.gatewayConfigured {
                        completion(ConnectionCheckResult(
                            connected: true,
                            isRuleFallbackOnly: false,
                            message: "已连接专项网关 · 大模型就绪 (\(model))"
                        ))
                    } else {
                        completion(ConnectionCheckResult(
                            connected: true,
                            isRuleFallbackOnly: true,
                            message: "本地专项网关已连通（尚未填写上游 API Key，当前为规则引擎模式）"
                        ))
                    }
                } else {
                    completion(ConnectionCheckResult(
                        connected: false,
                        isRuleFallbackOnly: false,
                        message: "无法连接专项网关 \(agentURL.host ?? ""):\(agentURL.port ?? (scheme == "https" ? 443 : 80))"
                    ))
                }
            }
            return
        }

        let llmURLStr = settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let llmURL = URL(string: llmURLStr),
              let scheme = llmURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              isSecureOrLoopback(llmURL) else {
            completion(ConnectionCheckResult(
                connected: false,
                isRuleFallbackOnly: false,
                message: "未配置有效的 Agent 或 ModelGateway 地址"
            ))
            return
        }

        let host = (llmURL.host ?? "").lowercased()
        let isLoopback = host == "127.0.0.1" || host == "localhost" || host == "::1"
        let trimmedAPIKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = settings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = !trimmedAPIKey.isEmpty ? trimmedAPIKey : trimmedToken

        let matchedPreset = CloudLLMProviderCatalog.matchingPreset(
            agentTurnEndpoint: agentURLStr,
            llmEndpoint: llmURLStr,
            llmProviderID: settings.llmProviderID
        )
        let protocolKind = CloudLLMProviderCatalog.resolvedProtocol(
            agentTurnEndpoint: agentURLStr,
            llmEndpoint: llmURLStr,
            llmProviderID: settings.llmProviderID
        )
        let presetLabel = resolvedPresetLabel(for: settings, url: llmURL)
        let effectiveModel = RemoteAgentLessonPolicy.resolvedModelName(
            rawModel: settings.llmModel,
            url: llmURL,
            preset: matchedPreset
        )

        if !isLoopback && effectiveKey.isEmpty {
            completion(ConnectionCheckResult(
                connected: false,
                isRuleFallbackOnly: false,
                message: "直连 \(presetLabel) 请先填写 API Key"
            ))
            return
        }

        if !isLoopback && !activeVerifyGateway {
            completion(ConnectionCheckResult(
                connected: true,
                isRuleFallbackOnly: false,
                message: "已配置 \(presetLabel) (\(effectiveModel))，点击「测试连接」可实测"
            ))
            return
        }

        if isLoopback && !activeVerifyGateway {
            var comps = URLComponents(url: llmURL, resolvingAgainstBaseURL: false)
            comps?.path = "/v1/models"
            comps?.query = nil
            let probeURL = comps?.url ?? llmURL
            var req = URLRequest(url: probeURL, timeoutInterval: 1.2)
            req.httpMethod = "GET"
            URLSession.shared.dataTask(with: req) { _, response, error in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async {
                    if error == nil && (200..<500).contains(code) {
                        completion(ConnectionCheckResult(
                            connected: true,
                            isRuleFallbackOnly: false,
                            message: "本地模型服务已连接 (\(llmURL.port ?? 11434))"
                        ))
                    } else if llmURL.port == 11434 {
                        completion(ConnectionCheckResult(
                            connected: false,
                            isRuleFallbackOnly: false,
                            message: "本机 Ollama (11434) 未启动；可在设置改填云端 API Key 或切换本地专项网关"
                        ))
                    } else {
                        completion(ConnectionCheckResult(
                            connected: false,
                            isRuleFallbackOnly: false,
                            message: "本机网关 (\(llmURL.port ?? 80)) 未响应"
                        ))
                    }
                }
            }.resume()
            return
        }

        // Active ping against chat/completions or Anthropic /v1/messages when user clicks "测试连接"
        let req = makeProbeRequest(
            url: llmURL,
            settings: settings,
            apiKey: effectiveKey,
            protocolKind: protocolKind,
            modelName: effectiveModel
        )
        URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                if let error {
                    let msg = isLoopback && llmURL.port == 11434
                        ? "本机 Ollama (11434) 未启动：\(error.localizedDescription)"
                        : "连接 \(presetLabel) (\(llmURLStr)) 失败：\(error.localizedDescription)"
                    completion(ConnectionCheckResult(connected: false, isRuleFallbackOnly: false, message: msg))
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 {
                    completion(ConnectionCheckResult(
                        connected: true,
                        isRuleFallbackOnly: false,
                        message: "已连通 \(presetLabel)（\(effectiveModel)）"
                    ))
                } else {
                    completion(ConnectionCheckResult(
                        connected: false,
                        isRuleFallbackOnly: false,
                        message: formatProbeHTTPError(
                            statusCode: code,
                            presetLabel: presetLabel,
                            endpointURL: llmURLStr,
                            modelName: effectiveModel,
                            responseData: data
                        )
                    ))
                }
            }
        }.resume()
    }
}

