import Foundation
import CoreGraphics
import PDFKit
import Vision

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

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if let exact = SubjectCategory(rawValue: raw) {
            self = exact
            return
        }
        if raw.contains("政史地") || raw.contains("法律") || raw.contains("文科") {
            self = .humanities
        } else if raw.contains("编程") || raw.contains("计算机") {
            self = .coding
        } else if raw.contains("英语") {
            self = .english
        } else if raw.contains("音乐") || raw.contains("乐理") {
            self = .music
        } else if raw.contains("理科") || raw.contains("数学") || raw.contains("物理") || raw.contains("化学") || raw.contains("生物") {
            self = .science
        } else if raw.contains("美术") || raw.contains("艺术") {
            self = .art
        } else {
            self = .custom
        }
    }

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
            return [.current, .knowledgeMap, .notes, .files]
        case .english:
            return [.current, .vocabTest, .englishReading, .knowledgeMap, .notes, .files]
        case .music:
            return [.current, .musicTheory, .songPractice, .knowledgeMap, .notes, .files]
        case .science:
            return [.current, .formulaLab, .knowledgeMap, .notes, .files]
        case .humanities:
            return [.current, .lawLab, .knowledgeMap, .notes, .files]
        case .art:
            return [.current, .artLab, .knowledgeMap, .notes, .files]
        case .custom:
            return [.current, .knowledgeMap, .notes, .files]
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

    var displayTitle: String {
        switch self {
        case .knowledgeMap: return "关系图谱"
        case .notes: return "Markdown 笔记"
        default: return rawValue
        }
    }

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
        case .knowledgeMap: return "内置力导向双链星图、思维导图与反链拓扑，点节点直接阅读/编辑或语音抽查"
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
        case .notes: return "内置 Markdown [[双链]] 笔记台、9节结构化课堂复盘与实时同步板书"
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
    /// SRS: when this node should resurface for spaced review (nil = never scheduled yet).
    var dueAt: Date? = nil
    /// SRS: consecutive successful recalls; drives interval growth.
    var reviewStreak: Int = 0
    /// SRS: current interval in days (1 → 3 → 7 → ease-scaled…).
    var reviewIntervalDays: Int = 1

    enum CodingKeys: String, CodingKey {
        case id, title, summary, mastery, explainSpeech, quizPrompt
        case expectedKeywords, boardLines, children
        case dueAt, reviewStreak, reviewIntervalDays
    }

    init(
        id: String,
        title: String,
        summary: String,
        mastery: MasteryState,
        explainSpeech: String,
        quizPrompt: String,
        expectedKeywords: [String],
        boardLines: [String],
        children: [KnowledgeNode],
        dueAt: Date? = nil,
        reviewStreak: Int = 0,
        reviewIntervalDays: Int = 1
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.mastery = mastery
        self.explainSpeech = explainSpeech
        self.quizPrompt = quizPrompt
        self.expectedKeywords = expectedKeywords
        self.boardLines = boardLines
        self.children = children
        self.dueAt = dueAt
        self.reviewStreak = reviewStreak
        self.reviewIntervalDays = reviewIntervalDays
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        mastery = try c.decodeIfPresent(MasteryState.self, forKey: .mastery) ?? .unlearned
        explainSpeech = try c.decodeIfPresent(String.self, forKey: .explainSpeech) ?? ""
        quizPrompt = try c.decodeIfPresent(String.self, forKey: .quizPrompt) ?? ""
        expectedKeywords = try c.decodeIfPresent([String].self, forKey: .expectedKeywords) ?? []
        boardLines = try c.decodeIfPresent([String].self, forKey: .boardLines) ?? []
        children = try c.decodeIfPresent([KnowledgeNode].self, forKey: .children) ?? []
        dueAt = try c.decodeIfPresent(Date.self, forKey: .dueAt)
        reviewStreak = try c.decodeIfPresent(Int.self, forKey: .reviewStreak) ?? 0
        reviewIntervalDays = try c.decodeIfPresent(Int.self, forKey: .reviewIntervalDays) ?? 1
    }

    func isDueForReview(at now: Date = Date()) -> Bool {
        guard let dueAt else { return false }
        return dueAt <= now
    }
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
    var linkedNodeID: String? = nil
    var sourceExcerpt: String = ""

    init(
        id: Int,
        phase: String,
        speech: String,
        analogySpeech: String,
        prerequisiteTitle: String,
        prerequisiteSpeech: String,
        caption: String,
        board: [String],
        mode: String,
        expectedKeywords: [String],
        sampleVoiceAnswers: [String],
        rightResponse: String,
        wrongResponse: String,
        linkedNodeID: String? = nil,
        sourceExcerpt: String = ""
    ) {
        self.id = id
        self.phase = phase
        self.speech = speech
        self.analogySpeech = analogySpeech
        self.prerequisiteTitle = prerequisiteTitle
        self.prerequisiteSpeech = prerequisiteSpeech
        self.caption = caption
        self.board = board
        self.mode = mode
        self.expectedKeywords = expectedKeywords
        self.sampleVoiceAnswers = sampleVoiceAnswers
        self.rightResponse = rightResponse
        self.wrongResponse = wrongResponse
        self.linkedNodeID = linkedNodeID
        self.sourceExcerpt = sourceExcerpt
    }

    enum CodingKeys: String, CodingKey {
        case id, phase, speech, analogySpeech, prerequisiteTitle, prerequisiteSpeech
        case caption, board, mode, expectedKeywords, sampleVoiceAnswers
        case rightResponse, wrongResponse, linkedNodeID, sourceExcerpt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        phase = try c.decode(String.self, forKey: .phase)
        speech = try c.decode(String.self, forKey: .speech)
        analogySpeech = try c.decode(String.self, forKey: .analogySpeech)
        prerequisiteTitle = try c.decode(String.self, forKey: .prerequisiteTitle)
        prerequisiteSpeech = try c.decode(String.self, forKey: .prerequisiteSpeech)
        caption = try c.decode(String.self, forKey: .caption)
        board = try c.decodeIfPresent([String].self, forKey: .board) ?? []
        mode = try c.decode(String.self, forKey: .mode)
        expectedKeywords = try c.decodeIfPresent([String].self, forKey: .expectedKeywords) ?? []
        sampleVoiceAnswers = try c.decodeIfPresent([String].self, forKey: .sampleVoiceAnswers) ?? []
        rightResponse = try c.decode(String.self, forKey: .rightResponse)
        wrongResponse = try c.decode(String.self, forKey: .wrongResponse)
        linkedNodeID = try c.decodeIfPresent(String.self, forKey: .linkedNodeID)
        sourceExcerpt = try c.decodeIfPresent(String.self, forKey: .sourceExcerpt) ?? ""
    }

    func accepts(_ answer: String) -> Bool {
        ScriptedGrader().grade(answer: answer, expectedKeywords: expectedKeywords)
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
    var dueAt: Date
    var lastReviewedAt: Date?
    var intervalDays: Int
    var easeFactor: Double
    var attemptCount: Int
    var streakCount: Int
    var dismissed: Bool
    var linkedNodeID: String?

    init(
        id: String,
        code: String,
        scheduleBadge: String,
        resolved: Bool,
        question: String,
        gradingCriteria: String,
        options: [WrongQuestionOption],
        dueAt: Date? = nil,
        lastReviewedAt: Date? = nil,
        intervalDays: Int? = nil,
        easeFactor: Double = 2.5,
        attemptCount: Int = 0,
        streakCount: Int? = nil,
        dismissed: Bool = false,
        linkedNodeID: String? = nil
    ) {
        self.id = id
        self.code = code
        self.scheduleBadge = scheduleBadge
        self.resolved = resolved
        self.question = question
        self.gradingCriteria = gradingCriteria
        self.options = options
        let inferredInterval: Int
        if let intervalDays {
            inferredInterval = max(1, intervalDays)
        } else if scheduleBadge.contains("3 天") || scheduleBadge.contains("3天") {
            inferredInterval = 3
        } else if scheduleBadge.contains("7 天") || scheduleBadge.contains("7天") {
            inferredInterval = 7
        } else {
            inferredInterval = 1
        }
        self.intervalDays = inferredInterval
        self.easeFactor = easeFactor
        self.attemptCount = attemptCount
        if let streakCount {
            self.streakCount = max(0, streakCount)
        } else if resolved {
            self.streakCount = 3
        } else if inferredInterval >= 3 {
            self.streakCount = 2
        } else if scheduleBadge.contains("连对 1") {
            self.streakCount = 1
        } else {
            self.streakCount = 0
        }
        self.dismissed = dismissed
        self.linkedNodeID = linkedNodeID
        self.lastReviewedAt = lastReviewedAt
        if let dueAt {
            self.dueAt = dueAt
        } else if resolved {
            self.dueAt = Calendar.current.date(byAdding: .day, value: inferredInterval, to: Date()) ?? Date()
        } else if scheduleBadge.contains("明日") {
            self.dueAt = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        } else if scheduleBadge.contains("3 天") || scheduleBadge.contains("3天") {
            self.dueAt = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
        } else {
            self.dueAt = Date()
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, code, scheduleBadge, resolved, question, gradingCriteria, options
        case dueAt, lastReviewedAt, intervalDays, easeFactor, attemptCount
        case streakCount, dismissed, linkedNodeID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let code = try c.decode(String.self, forKey: .code)
        let scheduleBadge = try c.decode(String.self, forKey: .scheduleBadge)
        let resolved = try c.decode(Bool.self, forKey: .resolved)
        let question = try c.decode(String.self, forKey: .question)
        let gradingCriteria = try c.decode(String.self, forKey: .gradingCriteria)
        let options = try c.decodeIfPresent([WrongQuestionOption].self, forKey: .options) ?? []
        let dueAt = try c.decodeIfPresent(Date.self, forKey: .dueAt)
        let lastReviewedAt = try c.decodeIfPresent(Date.self, forKey: .lastReviewedAt)
        let intervalDays = try c.decodeIfPresent(Int.self, forKey: .intervalDays)
        let easeFactor = try c.decodeIfPresent(Double.self, forKey: .easeFactor) ?? 2.5
        let attemptCount = try c.decodeIfPresent(Int.self, forKey: .attemptCount) ?? 0
        let streakCount = try c.decodeIfPresent(Int.self, forKey: .streakCount)
        let dismissed = try c.decodeIfPresent(Bool.self, forKey: .dismissed) ?? false
        let linkedNodeID = try c.decodeIfPresent(String.self, forKey: .linkedNodeID)
        self.init(
            id: id,
            code: code,
            scheduleBadge: scheduleBadge,
            resolved: resolved,
            question: question,
            gradingCriteria: gradingCriteria,
            options: options,
            dueAt: dueAt,
            lastReviewedAt: lastReviewedAt,
            intervalDays: intervalDays,
            easeFactor: easeFactor,
            attemptCount: attemptCount,
            streakCount: streakCount,
            dismissed: dismissed,
            linkedNodeID: linkedNodeID
        )
    }

    func isDueForReview(at now: Date = Date()) -> Bool {
        !dismissed && dueAt <= now
    }

    func computedScheduleBadge(at now: Date = Date()) -> String {
        if dismissed {
            return "已废除 · 不再考"
        }
        if resolved {
            return "已出队 · 连对 \(max(3, streakCount))/3"
        }
        if isDueForReview(at: now) {
            return "今天必清 · 连对 \(streakCount)/3"
        }
        let daysLeft = max(1, Calendar.current.dateComponents([.day], from: now, to: dueAt).day ?? intervalDays)
        return "\(daysLeft) 天后回访 · 连对 \(streakCount)/3"
    }

    var expectedReviewKeywords: [String] {
        if let firstOption = options.first {
            let tokens = firstOption.answerValue
                .components(separatedBy: CharacterSet(charactersIn: "，,；;、 "))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 }
            if !tokens.isEmpty { return Array(tokens.prefix(3)) }
        }
        let cleaned = gradingCriteria
            .replacingOccurrences(of: "判分因果链：", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "，,；;、①②③（）() "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && $0.count <= 8 }
        return Array(cleaned.prefix(3))
    }
}

enum SpacedRepetitionScheduler {
    /// Base ladder in days for a perfectly recalled item (quality 3).
    static let baseLadder: [Int] = [1, 3, 7]
    /// After the ladder, intervals keep growing by `easeFactor`, never leaving the review pool.
    static let longTermCapDays = 365

    /// Maps the hint ladder the student consumed to an SM-2 style quality grade.
    /// 0 hint rungs = recalled unaided (3), 1 = one hint (2), 2 = two hints (1), 3 = answer revealed / gave up (0).
    static func quality(hitHintRungs: Int) -> Int {
        switch max(0, hitHintRungs) {
        case 0: return 3
        case 1: return 2
        case 2: return 1
        default: return 0
        }
    }

    /// Quality-graded review. `resolved` is now purely a UI badge: graduated items
    /// re-enter long-interval consolidation instead of leaving the queue forever.
    static func review(_ item: WrongQuestionItem, quality: Int, now: Date = Date()) -> WrongQuestionItem {
        let q = max(0, min(3, quality))
        var updated = item
        updated.attemptCount += 1
        updated.lastReviewedAt = now

        guard q > 0 else {
            updated.streakCount = 0
            updated.intervalDays = 1
            updated.easeFactor = max(1.3, updated.easeFactor - 0.2)
            updated.dueAt = now
            updated.resolved = false
            updated.scheduleBadge = "今天必清 · 连对重置 0/3"
            return updated
        }

        updated.streakCount += 1
        let ladderIndex = min(updated.streakCount - 1, baseLadder.count)
        let baseDays: Int
        if ladderIndex < baseLadder.count {
            baseDays = baseLadder[ladderIndex]
        } else {
            let last = max(baseLadder.last ?? 7, updated.intervalDays)
            baseDays = last
        }
        // Scale by ease: quality 3 keeps the ladder, quality 1/2 shrink the jump.
        let easeMultiplier = max(0.6, updated.easeFactor / 2.5)
        let qualityMultiplier = q == 3 ? 1.0 : (q == 2 ? 0.85 : 0.65)
        let scaled = Double(baseDays) * easeMultiplier * qualityMultiplier
        let nextInterval = max(1, min(longTermCapDays, Int(scaled.rounded())))

        updated.intervalDays = nextInterval
        updated.easeFactor = min(3.0, max(1.3, updated.easeFactor + (q == 3 ? 0.1 : -0.05)))
        updated.dueAt = Calendar.current.date(byAdding: .day, value: nextInterval, to: now)
            ?? now.addingTimeInterval(Double(nextInterval) * 86400)
        // Graduated items stay scheduled: `resolved` only marks the UI badge.
        updated.resolved = updated.streakCount >= 3
        updated.scheduleBadge = updated.resolved
            ? "\(nextInterval) 天巩固 · 连对 \(updated.streakCount)/3"
            : "\(nextInterval) 天后回访 · 连对 \(updated.streakCount)/3"
        return updated
    }

    /// Legacy boolean shim (accepted == quality 3, missed == quality 0).
    static func review(_ item: WrongQuestionItem, accepted: Bool, now: Date = Date()) -> WrongQuestionItem {
        review(item, quality: accepted ? 3 : 0, now: now)
    }

    /// Schedules a knowledge node after the tutor lights it up. Graded knowledge is never
    /// permanently "done": it returns at a growing interval.
    static func scheduleNode(_ node: KnowledgeNode, quality: Int, now: Date = Date()) -> KnowledgeNode {
        var updated = node
        let q = max(0, min(3, quality))
        if q == 0 {
            updated.reviewStreak = 0
            updated.reviewIntervalDays = 1
            updated.dueAt = now.addingTimeInterval(86400)
            return updated
        }
        updated.reviewStreak += 1
        let base = baseLadder[min(updated.reviewStreak - 1, baseLadder.count - 1)]
        let extra = updated.reviewStreak > baseLadder.count
            ? Int(pow(1.8, Double(updated.reviewStreak - baseLadder.count - 1)).rounded())
            : 1
        let days = max(1, min(longTermCapDays, base * max(1, extra)))
        updated.reviewIntervalDays = days
        updated.dueAt = Calendar.current.date(byAdding: .day, value: days, to: now)
            ?? now.addingTimeInterval(Double(days) * 86400)
        return updated
    }

    /// Due items worth clearing at lesson start. Previously the lesson only ever picked
    /// the single first due item; a real tutor opens with 2–3 (default 3).
    static func dueReviewQueue(_ items: [WrongQuestionItem], now: Date = Date(), limit: Int = 3) -> [WrongQuestionItem] {
        let ordered = prioritizeDueQuestions(items, now: now)
        let due = ordered.filter { $0.isDueForReview(at: now) }
        let pool = due.isEmpty ? ordered.filter { !$0.dismissed } : due
        return Array(pool.prefix(max(1, limit)))
    }

    /// Builds the R1 opening steps for the whole due queue (2–3 default).
    static func makeR1ReviewSteps(from items: [WrongQuestionItem], now: Date = Date(), limit: Int = 3) -> [LessonStep] {
        dueReviewQueue(items, now: now, limit: limit).enumerated().map { index, item in
            var step = makeR1ReviewStep(from: item)
            step.id = -1 - index
            return step
        }
    }

    /// Collects full due `KnowledgeNode` objects (retaining `expectedKeywords`, `summary`,
    /// `quizPrompt`, and SRS schedule metadata) ordered earliest-due first.
    static func dueKnowledgeNodes(in root: KnowledgeNode, now: Date = Date(), limit: Int = 3) -> [KnowledgeNode] {
        var collected: [KnowledgeNode] = []
        func walk(_ node: KnowledgeNode, isRoot: Bool) {
            if !isRoot, node.children.isEmpty || !node.expectedKeywords.isEmpty {
                if node.isDueForReview(at: now) {
                    collected.append(node)
                }
            }
            for child in node.children {
                walk(child, isRoot: false)
            }
        }
        walk(root, isRoot: true)
        collected.sort { lhs, rhs in
            let lDate = lhs.dueAt ?? .distantFuture
            let rDate = rhs.dueAt ?? .distantFuture
            return lDate < rDate
        }
        return Array(collected.prefix(max(1, limit)))
    }

    /// Builds a grounded node-review `LessonStep` that NEVER passes with empty keywords.
    static func makeNodeReviewStep(from node: KnowledgeNode, stepID: Int = -100) -> LessonStep {
        let nonEmptyKeywords = node.expectedKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        let extracted = nonEmptyKeywords.isEmpty
            ? MaterialPlanner.extractKeywords(from: node.title, contentExcerpt: node.summary)
            : nonEmptyKeywords
        let cleanTitle = node.title
            .replacingOccurrences(of: "📄 ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let guaranteedKeywords: [String]
        if !extracted.isEmpty {
            guaranteedKeywords = extracted
        } else if cleanTitle.count >= 2 {
            guaranteedKeywords = [cleanTitle]
        } else {
            guaranteedKeywords = ["核心机制"]
        }
        let sample = guaranteedKeywords.joined(separator: "、")
        let prompt = node.quizPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "回访知识点「\(cleanTitle)」：用你自己的话讲清它的核心前提与因果链。"
            : node.quizPrompt
        return LessonStep(
            id: stepID,
            phase: "节点回访 · \(cleanTitle)",
            speech: prompt,
            analogySpeech: node.explainSpeech.isEmpty ? "先把「\(cleanTitle)」的前提条件说出来，再推结论。" : node.explainSpeech,
            prerequisiteTitle: "\(cleanTitle) · 回顾要点",
            prerequisiteSpeech: node.summary.isEmpty ? "结合上一轮已点亮的因果链条再回忆一遍。" : node.summary,
            caption: "SRS 节点回访（间隔 \(max(1, node.reviewIntervalDays)) 天 · 连对 \(node.reviewStreak) 次）",
            board: [
                "🔁 知识图谱到期回访：\(cleanTitle)",
                node.summary.isEmpty ? "要求：不靠提示用自己的话讲通因果" : node.summary,
                "🎯 核心核对：\(guaranteedKeywords.prefix(3).joined(separator: " / "))"
            ],
            mode: "ask",
            expectedKeywords: guaranteedKeywords,
            sampleVoiceAnswers: [sample],
            rightResponse: "漂亮！「\(cleanTitle)」回访稳住了，间隔天数继续拉长。",
            wrongResponse: "这里稍微有些生疏了，顺着「\(guaranteedKeywords.first ?? cleanTitle)」的前置条件再顺一遍。",
            linkedNodeID: node.id,
            sourceExcerpt: node.summary
        )
    }

    static func prioritizeDueQuestions(_ items: [WrongQuestionItem], now: Date = Date()) -> [WrongQuestionItem] {
        items.sorted { lhs, rhs in
            if lhs.dismissed != rhs.dismissed { return !lhs.dismissed }
            let lhsDue = lhs.isDueForReview(at: now)
            let rhsDue = rhs.isDueForReview(at: now)
            if lhsDue != rhsDue { return lhsDue }
            if lhs.resolved != rhs.resolved { return !lhs.resolved }
            return lhs.dueAt < rhs.dueAt
        }
    }

    static func makeR1ReviewStep(from item: WrongQuestionItem) -> LessonStep {
        let keywords = item.expectedReviewKeywords
        let sample = item.options.first?.answerValue ?? keywords.joined(separator: "、")
        let clueKeyword = keywords.first ?? "前提与结果"
        return LessonStep(
            id: -1,
            phase: "R1 · 到期错题优先清账 (\(item.code))",
            speech: "开场先清到期错题 \(item.code)：\(item.question) 不看答案，试着用你自己的话讲出来。",
            analogySpeech: "把判断标准拆成因果链来看：想想和「\(clueKeyword)」有关的触发前提和最终结果。",
            prerequisiteTitle: "\(item.code) · 检索线索（先思考再对照）",
            prerequisiteSpeech: "试着先不看原笔记，顺着「原因 -> 机制 -> 结果」回忆核心线索：\(keywords.joined(separator: "、"))。",
            caption: "R1 间隔复习调度：\(item.computedScheduleBadge())（只记问题不看答案，连对 3 次出队）",
            board: [
                "R1 · 到期错题优先清账（只记问题 · 不泄答案）",
                item.code + " · " + item.computedScheduleBadge(),
                item.question,
                "🎯 检索要求：不看原笔记，凭记忆用一句话讲透核心因果链（连对 \(item.streakCount)/3）"
            ],
            mode: "ask",
            expectedKeywords: keywords,
            sampleVoiceAnswers: [sample],
            rightResponse: "漂亮！\(item.code) 这道错题你的因果链讲得很稳（当前连对 \(min(3, item.streakCount + 1))/3），间隔天数已往后推。",
            wrongResponse: "这道旧账方向还差一点，先别看答案——围绕「\(clueKeyword)」的前置触发条件和最终结果再顺一遍看看。",
            linkedNodeID: item.linkedNodeID,
            sourceExcerpt: item.question
        )
    }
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

    /// Contract v4: collects due knowledge nodes (with full keywords/summary/prompt) for review.
    func dueKnowledgeNodes(at now: Date = Date(), limit: Int = 3) -> [KnowledgeNode] {
        SpacedRepetitionScheduler.dueKnowledgeNodes(in: knowledgeRoot, now: now, limit: limit)
    }
}

struct CourseAssessmentRubric: Codable {
    var passingConfidence: Double
    var maxSpeechSentences: Int
    var requireEvidenceForStrictSubjects: Bool
    var causalKeywords: [String]
}

struct CourseModulePolicy: Codable {
    var defaultModules: [LearningModule]
    var enabledModules: [LearningModule]
    var primaryTabLimit: Int
}

struct CourseVoiceProfile: Codable {
    var tonePresetName: String
    var speechRate: Double
    var pitchSemitones: Double
    var intonation: Double
    var colloquialRewrite: Bool
    var providerTrack: String
}

struct TutorCoursePackV1: Codable {
    var schemaVersion: String
    var exportedAt: String
    var course: SubjectCourse
    var materials: [PreparedCourseMaterial]
    var chapters: [PreparedChapter]
    var rubric: CourseAssessmentRubric
    var modulePolicy: CourseModulePolicy
    var voiceProfile: CourseVoiceProfile
    var knowledgeGraph: KnowledgeNode
}

enum TutorCoursePackCodec {
    static let currentSchemaVersion = "1.0.0"

    static func encodeV1(
        course: SubjectCourse,
        materials: [PreparedCourseMaterial],
        enabledModules: [LearningModule],
        voiceSettings: VoiceSettings
    ) throws -> Data {
        let keywords = Array(Set(course.steps.flatMap { $0.expectedKeywords })).sorted()
        let strict = course.category == .coding || course.category == .science || course.category == .humanities
        let pack = TutorCoursePackV1(
            schemaVersion: currentSchemaVersion,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            course: course,
            materials: materials,
            chapters: materials.flatMap { $0.chapters },
            rubric: CourseAssessmentRubric(
                passingConfidence: 0.75,
                maxSpeechSentences: 4,
                requireEvidenceForStrictSubjects: strict,
                causalKeywords: Array(keywords.prefix(24))
            ),
            modulePolicy: CourseModulePolicy(
                defaultModules: course.category.defaultModules,
                enabledModules: enabledModules.isEmpty ? course.category.defaultModules : enabledModules,
                primaryTabLimit: 4
            ),
            voiceProfile: CourseVoiceProfile(
                tonePresetName: voiceSettings.tonePresetName,
                speechRate: voiceSettings.speechRate,
                pitchSemitones: voiceSettings.pitchSemitones,
                intonation: voiceSettings.intonation,
                colloquialRewrite: voiceSettings.colloquialRewrite,
                providerTrack: voiceSettings.providerTrack
            ),
            knowledgeGraph: course.knowledgeRoot
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(pack)
    }

    static func decodeAndMigrate(data: Data) throws -> (pack: TutorCoursePackV1, migratedFromV0: Bool) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let jsonObject = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if jsonObject?["schemaVersion"] != nil {
            var normalized = try decoder.decode(TutorCoursePackV1.self, from: data)
            if normalized.materials.isEmpty && !normalized.chapters.isEmpty {
                normalized.materials = [PreparedCourseMaterial(name: normalized.course.name, content: normalized.course.subtitle, chapters: normalized.chapters)]
            }
            normalized.course.knowledgeRoot = normalized.knowledgeGraph
            return (normalized, false)
        }
        // Fallback: migrate legacy v0 raw SubjectCourse JSON
        let fallbackDecoder = JSONDecoder()
        fallbackDecoder.dateDecodingStrategy = .iso8601
        let v0: SubjectCourse
        if let decodedISO = try? fallbackDecoder.decode(SubjectCourse.self, from: data) {
            v0 = decodedISO
        } else {
            v0 = try JSONDecoder().decode(SubjectCourse.self, from: data)
        }
        let strict = v0.category == .coding || v0.category == .science || v0.category == .humanities
        let keywords = Array(Set(v0.steps.flatMap { $0.expectedKeywords })).sorted()
        let migrated = TutorCoursePackV1(
            schemaVersion: currentSchemaVersion,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            course: v0,
            materials: [],
            chapters: [],
            rubric: CourseAssessmentRubric(
                passingConfidence: 0.75,
                maxSpeechSentences: 4,
                requireEvidenceForStrictSubjects: strict,
                causalKeywords: Array(keywords.prefix(24))
            ),
            modulePolicy: CourseModulePolicy(
                defaultModules: v0.category.defaultModules,
                enabledModules: v0.category.defaultModules,
                primaryTabLimit: 4
            ),
            voiceProfile: CourseVoiceProfile(
                tonePresetName: "温和同桌",
                speechRate: 1.0,
                pitchSemitones: 0.0,
                intonation: 0.85,
                colloquialRewrite: true,
                providerTrack: "local_breeze_mlx"
            ),
            knowledgeGraph: v0.knowledgeRoot
        )
        return (migrated, true)
    }
}

// MARK: - Local Material Parser & Course Generator

enum MaterialKnowledgeParser {
    static func stableNodeID(fileName: String, chapterIndex: Int, sectionIndex: Int) -> String {
        let baseTitle = (fileName as NSString).deletingPathExtension
        let safeStem = baseTitle.replacingOccurrences(of: " ", with: "_")
        return "mat::\(safeStem)::c\(chapterIndex)::s\(sectionIndex)"
    }

    static func parseMaterialTree(fileName: String, chapters: [PreparedChapter]) -> KnowledgeNode {
        let baseTitle = (fileName as NSString).deletingPathExtension
        let chapterNodes: [KnowledgeNode] = chapters.enumerated().map { cIdx, chapter in
            let sectionNodes: [KnowledgeNode] = chapter.sections.enumerated().map { sIdx, section in
                KnowledgeNode(
                    id: stableNodeID(fileName: fileName, chapterIndex: cIdx, sectionIndex: sIdx),
                    title: section,
                    summary: "第 \(cIdx + 1) 章 · \(chapter.title) / 第 \(sIdx + 1) 节",
                    mastery: .unlearned,
                    explainSpeech: "我们来看《\(baseTitle)》里「\(chapter.title)」这一章的「\(section)」。\(chapter.summary)",
                    quizPrompt: "考考你：关于「\(section)」，你能用自己的话讲清它的核心因果链和适用前提吗？",
                    expectedKeywords: MaterialPlanner.extractKeywords(from: section, contentExcerpt: chapter.summary),
                    boardLines: ["资料来源：\(fileName)", "章节：\(chapter.title) / \(section)", "要求：讲清因果，并举出一个反例"],
                    children: []
                )
            }
            return KnowledgeNode(
                id: "mat::\((baseTitle as NSString))::c\(cIdx)",
                title: "第 \(cIdx + 1) 章 · \(chapter.title)",
                summary: chapter.summary,
                mastery: .needsReview,
                explainSpeech: "这一章是《\(baseTitle)》的第 \(cIdx + 1) 章「\(chapter.title)」，一共 \(chapter.sections.count) 节。\(chapter.summary)",
                quizPrompt: "先别急着往下走：你能说出「\(chapter.title)」这一章最想解决的核心问题吗？",
                expectedKeywords: MaterialPlanner.extractKeywords(from: chapter.title, contentExcerpt: chapter.summary),
                boardLines: ["📄 \(fileName)", "第 \(cIdx + 1) 章：\(chapter.title)", "共 \(chapter.sections.count) 节 · 点击任意节可直接开讲"],
                children: sectionNodes
            )
        }
        return KnowledgeNode(
            id: "mat::\(baseTitle)::root",
            title: "📄 \(baseTitle)",
            summary: "资料先行 · 已解析 \(chapters.count) 章 / \(chapters.reduce(0) { $0 + $1.sections.count }) 节",
            mastery: .needsReview,
            explainSpeech: "我已经把你选的资料《\(baseTitle)》按章节梳理成了 \(chapters.count) 章可视化导图。你可以点任意一节让我开讲，也可以让我按章抽查。",
            quizPrompt: "开课前先热身：你觉得《\(baseTitle)》里哪一章会是最难啃的？为什么？",
            expectedKeywords: MaterialPlanner.extractKeywords(from: baseTitle),
            boardLines: ["📄 资料导图：\(fileName)", "已解析 \(chapters.count) 章", "提示：在「开课准备台」可随时重选起点"],
            children: chapterNodes
        )
    }

    /// Full-document text extraction result. Never silently returns empty: a scanned PDF
    /// without a text layer triggers Apple Vision offline OCR (`ocrApplied`/`ocrPageCount`),
    /// and documents with no recognizable text still report `needsOCR`.
    struct MaterialTextExtraction {
        var text: String = ""
        var pageCount: Int = 0
        var extractedPageCount: Int = 0
        var truncatedForBudget: Bool = false
        var needsOCR: Bool = false
        var ocrApplied: Bool = false
        var ocrPageCount: Int = 0
        var softCharacterBudget: Int = MaterialKnowledgeParser.textSoftCharacterBudget
    }

    /// 400k characters ≈ a 600-page textbook; anything beyond is truncated with an explicit flag.
    static let textSoftCharacterBudget = 400_000
    /// Page cap for offline Vision OCR so massive scanned books stay responsive.
    static let defaultMaxOCRPages = 20

    static func recognizeTextWithVision(
        cgImage: CGImage,
        languages: [String] = ["zh-Hans", "en-US"]
    ) -> String {
        var lines: [String] = []
        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            for obs in observations {
                if let candidate = obs.topCandidates(1).first?.string {
                    let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        lines.append(clean)
                    }
                }
            }
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return lines.joined(separator: "\n")
    }

    private static func renderPDFPageForOCR(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        let maxDim: CGFloat = 1800
        let rawScale: CGFloat = 2.0
        let cappedScale = min(rawScale, maxDim / max(bounds.width, bounds.height))
        let width = max(1, Int((bounds.width * cappedScale).rounded()))
        let height = max(1, Int((bounds.height * cappedScale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.saveGState()
        ctx.scaleBy(x: cappedScale, y: cappedScale)
        ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func extract(
        from url: URL,
        enableVisionOCR: Bool = true,
        maxOCRPages: Int = MaterialKnowledgeParser.defaultMaxOCRPages
    ) -> MaterialTextExtraction {
        let lower = url.pathExtension.lowercased()
        var result = MaterialTextExtraction()

        if lower == "pdf", let doc = PDFDocument(url: url) {
            result.pageCount = doc.pageCount
            var full = ""
            var extractedPages = 0
            var hitBudget = false
            for i in 0..<doc.pageCount {
                guard let pageText = doc.page(at: i)?.string,
                      !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                extractedPages += 1
                full += pageText + "\n"
                if full.count >= textSoftCharacterBudget {
                    hitBudget = true
                    break
                }
            }
            if extractedPages == 0, enableVisionOCR {
                // No selectable text layer: run offline Vision OCR within a bounded page budget.
                let pageCap = min(doc.pageCount, max(1, maxOCRPages))
                var ocrPages = 0
                var ocrFull = ""
                for i in 0..<pageCap {
                    guard let page = doc.page(at: i),
                          let image = renderPDFPageForOCR(page) else { continue }
                    let recognized = recognizeTextWithVision(cgImage: image)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !recognized.isEmpty else { continue }
                    ocrPages += 1
                    ocrFull += recognized + "\n"
                    if ocrFull.count >= textSoftCharacterBudget {
                        hitBudget = true
                        break
                    }
                }
                if ocrPages > 0 {
                    full = ocrFull
                    extractedPages = ocrPages
                    result.ocrApplied = true
                    result.ocrPageCount = ocrPages
                }
            }
            result.extractedPageCount = extractedPages
            if hitBudget {
                full = String(full.prefix(textSoftCharacterBudget)) + "\n…（资料超出长度预算，已按 400k 字符截断）"
                result.truncatedForBudget = true
            }
            if extractedPages == 0 {
                // Still no text even after Vision OCR (e.g. blank pages): report needsOCR explicitly.
                result.needsOCR = true
                result.text = ""
                return result
            }
            result.text = full
            return result
        }

        var raw = ""
        if let str = try? String(contentsOf: url, encoding: .utf8) {
            raw = str
        } else if let data = try? Data(contentsOf: url),
                  let str = String(data: data, encoding: .ascii) {
            raw = str
        }
        if raw.count > textSoftCharacterBudget {
            result.text = String(raw.prefix(textSoftCharacterBudget)) + "\n…（资料超出长度预算，已按 400k 字符截断）"
            result.truncatedForBudget = true
        } else {
            result.text = raw
        }
        return result
    }

    /// Backward-compatible text-only entry point used by existing import flows.
    static func extractText(from url: URL) -> String {
        extract(from: url).text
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
                            expectedKeywords: MaterialPlanner.extractKeywords(from: clean),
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
                    expectedKeywords: MaterialPlanner.extractKeywords(from: baseTitle),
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
            expectedKeywords: MaterialPlanner.extractKeywords(from: baseTitle),
            boardLines: ["📄 资料导图：\(fileName)", "已自动提取 \(extractedNodes.count) 个子节点", "点击任意节点可开讲或语音抽查"],
            children: extractedNodes
        )
    }

    /// Locates grounded prose around a section heading or chapter inside raw material text.
    static func sectionExcerpt(content: String, chapterTitle: String, sectionTitle: String) -> String {
        let lines = content.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }

        let anchor = sectionTitle
            .replacingOccurrences(of: "^[0-9]+[.、]\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let anchorHead = String(anchor.prefix(12))

        var collected: [String] = []
        if let idx = lines.firstIndex(where: { $0.localizedCaseInsensitiveContains(anchorHead) && !anchorHead.isEmpty }) {
            for offset in 0..<4 where idx + offset < lines.count {
                let candidate = lines[idx + offset]
                    .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate != sectionTitle && !candidate.hasPrefix("- \(sectionTitle)") && candidate.count >= 4 {
                    collected.append(candidate)
                }
            }
        }
        if collected.isEmpty,
           let cIdx = lines.firstIndex(where: { $0.localizedCaseInsensitiveContains(chapterTitle) }) {
            for offset in 1..<4 where cIdx + offset < lines.count {
                let candidate = lines[cIdx + offset]
                    .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 6 {
                    collected.append(candidate)
                }
            }
        }
        let joined = collected.joined(separator: " ")
        return joined.count > 180 ? String(joined.prefix(178)) + "…" : joined
    }

    static func deriveChapters(
        fileName: String,
        content: String,
        maxChapters: Int = 24,
        maxSectionsPerChapter: Int = 24
    ) -> [PreparedChapter] {
        let rawLines = content.components(separatedBy: .newlines)
        // Keep blank-line adjacency so we can tell a standalone heading line from a prose line.
        let trimmedLines = rawLines.map { $0.trimmingCharacters(in: .whitespaces) }
        let chapterCap = max(1, maxChapters)
        let sectionCap = max(1, maxSectionsPerChapter)

        var chapters: [PreparedChapter] = []
        var currentTitle = (fileName as NSString).deletingPathExtension
        var currentSections: [String] = []
        var currentProse: [String] = []

        func flush() {
            if currentSections.isEmpty {
                currentSections = ["\(currentTitle) · 核心概念", "\(currentTitle) · 因果链与边界", "\(currentTitle) · 易错反例验真"]
            }
            let proseText = currentProse.joined(separator: " ")
            let summary: String
            if proseText.isEmpty {
                summary = "第 \(chapters.count + 1) 章 · \(currentTitle)（共 \(currentSections.count) 节）"
            } else {
                let trimmedProse = proseText.count > 140 ? String(proseText.prefix(138)) + "…" : proseText
                summary = trimmedProse
            }
            chapters.append(PreparedChapter(
                id: UUID().uuidString,
                title: currentTitle,
                sections: currentSections,
                summary: summary
            ))
            currentSections = []
            currentProse = []
        }

        let sentencePunctuation = CharacterSet(charactersIn: "。；;！!？?，,、：:")

        /// A short line only reads as a section heading when it is standalone:
        /// no sentence-final punctuation, 4–40 chars, and surrounded by blank lines.
        func isStandaloneHeading(at index: Int, clean: String) -> Bool {
            guard clean.count >= 4, clean.count <= 40 else { return false }
            guard clean.rangeOfCharacter(from: sentencePunctuation) == nil else { return false }
            let previousIsBlank = index == 0 || trimmedLines[index - 1].isEmpty
            let nextIsBlank = index + 1 >= trimmedLines.count || trimmedLines[index + 1].isEmpty
            return previousIsBlank || nextIsBlank
        }

        for (index, line) in trimmedLines.enumerated() {
            guard !line.isEmpty else { continue }
            let isMarkdownHeading = line.hasPrefix("#")
            let isCodeDeclaration = line.hasPrefix("func ")
                || line.hasPrefix("class ")
                || line.hasPrefix("struct ")
                || line.hasPrefix("def ")
            let isChapterHeading = line.range(of: "^第\\s*[0-9一二三四五六七八九十]+\\s*[章节讲]\\s*", options: .regularExpression) != nil
            let clean = line
                .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2 else { continue }

            if (isMarkdownHeading || isChapterHeading) && clean.count <= 64 {
                if !currentSections.isEmpty || !currentProse.isEmpty {
                    flush()
                }
                currentTitle = clean
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") || isCodeDeclaration {
                let bullet = (line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• "))
                    ? String(clean.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    : clean
                if currentSections.count < sectionCap && bullet.count >= 2 {
                    currentSections.append(String(bullet.prefix(48)))
                }
            } else if isStandaloneHeading(at: index, clean: clean), currentSections.count < sectionCap {
                // Only a truly standalone short line becomes a section heading.
                currentSections.append(clean)
            } else {
                // Keep rich prose paragraphs instead of discarding >48 char lines so tutor stays grounded
                if currentProse.joined(separator: " ").count < 1200 {
                    currentProse.append(clean)
                }
                if currentSections.isEmpty, currentProse.count == 1 {
                    // No headings at all in this chapter: fall back to a prose-derived anchor.
                    let headClause = clean
                        .components(separatedBy: CharacterSet(charactersIn: "。；;.!?"))
                        .first?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if headClause.count >= 8 {
                        currentSections.append(String(headClause.prefix(36)))
                    }
                }
            }
            if chapters.count >= chapterCap { break }
        }
        if chapters.isEmpty || !currentSections.isEmpty || !currentProse.isEmpty { flush() }
        return Array(chapters.prefix(chapterCap))
    }

    /// Extracts grounded core propositions (causal chains, definitions, contrasting boundaries)
    /// from imported study text for dynamic lab modules and Socratic probes.
    static func extractKeyPropositions(from text: String, limit: Int = 8) -> [String] {
        let cap = max(1, limit)
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawSegments = normalized
            .components(separatedBy: CharacterSet(charactersIn: "\n。！？；.!?;"))
        let causalMarkers = [
            "因为", "所以", "导致", "前提", "核心", "如果", "必须", "对比", "反而",
            "而", "虽然", "但是", "避免", "才能", "决定了", "本质", "whereas", "although",
            "despite", "because", "therefore", "unless", "->", "=>"
        ]
        var scored: [(text: String, score: Int, order: Int)] = []
        var seen = Set<String>()

        for (idx, raw) in rawSegments.enumerated() {
            let clean = raw
                .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "^[-*•]\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "^[0-9]+[.、)]\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[[", with: "")
                .replacingOccurrences(of: "]]", with: "")
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 8, clean.count <= 120 else { continue }
            guard !clean.hasPrefix("http://"), !clean.hasPrefix("https://"), !clean.hasPrefix("> ") else { continue }
            let lower = clean.lowercased()
            let dedupKey = String(lower.prefix(24))
            guard seen.insert(dedupKey).inserted else { continue }

            var score = (14...68).contains(clean.count) ? 2 : 1
            for marker in causalMarkers where lower.contains(marker) {
                score += 3
            }
            if clean.contains("：") || clean.contains(":") { score += 1 }
            scored.append((clean, score, idx))
        }

        let top = scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.order < rhs.order
            }
            .prefix(cap)
            .sorted { $0.order < $1.order }
        return top.map(\.text)
    }

    /// Extracts key English vocabulary or technical terms paired with their surrounding context sentence.
    static func extractVocabCandidates(from text: String, limit: Int = 12) -> [(term: String, context: String)] {
        let cap = max(1, limit)
        let stopWords: Set<String> = [
            "this", "that", "with", "from", "they", "them", "their", "there", "these", "those",
            "have", "has", "had", "been", "were", "will", "would", "could", "should", "which",
            "when", "where", "what", "while", "into", "about", "after", "before", "under", "over",
            "between", "through", "during", "because", "therefore", "however", "http", "https",
            "true", "false", "null", "none", "func", "struct", "class", "import", "return",
            "const", "void", "string", "bool", "markdown", "json", "swift", "python"
        ]
        let lines = text.components(separatedBy: CharacterSet(charactersIn: "\n。！？；.!?;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 4 }

        var results: [(term: String, context: String)] = []
        var seen = Set<String>()

        func appendCandidate(_ term: String, sentence: String) {
            let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleanTerm.count >= 2, cleanTerm.count <= 32 else { return }
            let key = cleanTerm.lowercased()
            guard !stopWords.contains(key), seen.insert(key).inserted else { return }
            let cleanCtx = sentence
                .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "^[-*•]\\s*", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let clipped = cleanCtx.count > 90 ? String(cleanCtx.prefix(88)) + "…" : cleanCtx
            results.append((term: cleanTerm, context: clipped))
        }

        // 1. Prefer rich English terms and hyphenated technical expressions
        let enRegex = try? NSRegularExpression(pattern: "\\b([A-Za-z][A-Za-z0-9\\-']{3,24})\\b")
        for sentence in lines {
            if results.count >= cap { break }
            guard let enRegex else { continue }
            let nsRange = NSRange(sentence.startIndex..<sentence.endIndex, in: sentence)
            for match in enRegex.matches(in: sentence, range: nsRange) {
                guard match.numberOfRanges >= 2,
                      let range = Range(match.range(at: 1), in: sentence) else { continue }
                let token = String(sentence[range])
                guard !token.allSatisfy(\.isNumber) else { continue }
                appendCandidate(token, sentence: sentence)
                if results.count >= cap { break }
            }
        }

        // 2. Supplement with bracketed/highlighted domain terms (`[[...]]`, `「...」`, `` `...` ``, **...**)
        if results.count < cap {
            let termRegex = try? NSRegularExpression(pattern: "(?:\\[\\[([^\\]\\n]{2,24})\\]\\]|「([^」\\n]{2,24})」|`([^`\\n]{2,24})`|\\*\\*([^*\\n]{2,24})\\*\\*)")
            for sentence in lines {
                if results.count >= cap { break }
                guard let termRegex else { continue }
                let nsRange = NSRange(sentence.startIndex..<sentence.endIndex, in: sentence)
                for match in termRegex.matches(in: sentence, range: nsRange) {
                    for g in 1..<match.numberOfRanges {
                        if let range = Range(match.range(at: g), in: sentence) {
                            appendCandidate(String(sentence[range]), sentence: sentence)
                            break
                        }
                    }
                    if results.count >= cap { break }
                }
            }
        }
        return Array(results.prefix(cap))
    }
}

/// Student-friendly Chinese labels and targeted practice prompts for cross-session error genes.
enum ErrorGeneCatalog {
    static func localizedTitle(for key: String) -> String {
        let normalized = key
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "causal_reversal", "reversed_causality":
            return "因果说反"
        case "concept_confusion", "concept_miss", "misconception":
            return "概念混淆"
        case "missing_prerequisite", "missing_premise":
            return "前置断层"
        case "incomplete_recall", "partial_omission", "partial":
            return "要点遗漏"
        case "negation_slip":
            return "否定逻辑失误"
        case "overgeneralization":
            return "以偏概全"
        case "confusion":
            return "概念待拆解"
        case "off_topic":
            return "偏离核心问题"
        case "", "none":
            return "待巩固误区"
        default:
            return key.contains("_") ? "逻辑易混点" : key
        }
    }

    static func practicePrompt(for key: String, courseName: String) -> String {
        let label = localizedTitle(for: key)
        let title = courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "这门课" : "《\(courseName)》"
        let normalized = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "causal_reversal", "reversed_causality":
            return "我在\(title)里经常犯「\(label)」，请出一组对比正反例带我重新捋清谁先谁后、谁触发谁。"
        case "concept_confusion", "concept_miss", "misconception":
            return "我在\(title)里容易出现「\(label)」，请用生活类比帮我把两个易混概念的边界彻底分开并抽查我。"
        case "missing_prerequisite", "missing_premise":
            return "我在\(title)里总是「\(label)」，请帮我退回上一步补齐前提条件，再让我自己复述。"
        case "incomplete_recall", "partial_omission", "partial":
            return "我在\(title)里老是「\(label)」，只记住半截，请带我串一遍完整因果链条的缺失环节。"
        case "negation_slip":
            return "我在\(title)里经常「\(label)」，请出几个带否定约束的反例考考我判断有没有翻转。"
        case "overgeneralization":
            return "我在\(title)里容易「\(label)」，请给我一个极端反例，带我定位结论失效的边界条件。"
        default:
            return "我在\(title)里最近容易卡在「\(label)」，请针对这个薄弱点单独出题带我过一遍。"
        }
    }

    static func summary(from histogram: [String: Int], limit: Int = 2) -> String {
        let ranked = histogram
            .filter { $0.value > 0 && $0.key.lowercased() != "none" }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(max(1, limit))
        return ranked
            .map { "\(localizedTitle(for: $0.key))×\($0.value)" }
            .joined(separator: " · ")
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


// MARK: - Platform State Persistence

/// Per-node SRS schedule snapshot persisted inside `PersistedCourseProgress` so built-in
/// and custom courses retain their due dates and intervals across app restarts (contract v4).
struct PersistedNodeSchedule: Codable, Equatable {
    var dueAt: Date? = nil
    var reviewStreak: Int = 0
    var reviewIntervalDays: Int = 1
    var lastReviewedAt: Date? = nil

    init(
        dueAt: Date? = nil,
        reviewStreak: Int = 0,
        reviewIntervalDays: Int = 1,
        lastReviewedAt: Date? = nil
    ) {
        self.dueAt = dueAt
        self.reviewStreak = reviewStreak
        self.reviewIntervalDays = max(1, reviewIntervalDays)
        self.lastReviewedAt = lastReviewedAt
    }

    enum CodingKeys: String, CodingKey {
        case dueAt, reviewStreak, reviewIntervalDays, lastReviewedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dueAt = try c.decodeIfPresent(Date.self, forKey: .dueAt)
        reviewStreak = try c.decodeIfPresent(Int.self, forKey: .reviewStreak) ?? 0
        reviewIntervalDays = max(1, try c.decodeIfPresent(Int.self, forKey: .reviewIntervalDays) ?? 1)
        lastReviewedAt = try c.decodeIfPresent(Date.self, forKey: .lastReviewedAt)
    }
}

struct PersistedCourseProgress: Codable {
    var masteryByNodeID: [String: MasteryState] = [:]
    var wrongQuestions: [WrongQuestionItem]? = nil
    var vocabMasteredIDs: [String] = []
    var importedResources: [ResourceItem] = []
    /// Contract v4: persisted per-node SRS due dates/streaks/intervals (backward-compatible optional).
    var nodeScheduleByID: [String: PersistedNodeSchedule]? = nil

    init(
        masteryByNodeID: [String: MasteryState] = [:],
        wrongQuestions: [WrongQuestionItem]? = nil,
        vocabMasteredIDs: [String] = [],
        importedResources: [ResourceItem] = [],
        nodeScheduleByID: [String: PersistedNodeSchedule]? = nil
    ) {
        self.masteryByNodeID = masteryByNodeID
        self.wrongQuestions = wrongQuestions
        self.vocabMasteredIDs = vocabMasteredIDs
        self.importedResources = importedResources
        self.nodeScheduleByID = nodeScheduleByID
    }

    enum CodingKeys: String, CodingKey {
        case masteryByNodeID, wrongQuestions, vocabMasteredIDs, importedResources, nodeScheduleByID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        masteryByNodeID = try c.decodeIfPresent([String: MasteryState].self, forKey: .masteryByNodeID) ?? [:]
        wrongQuestions = try c.decodeIfPresent([WrongQuestionItem].self, forKey: .wrongQuestions)
        vocabMasteredIDs = try c.decodeIfPresent([String].self, forKey: .vocabMasteredIDs) ?? []
        importedResources = try c.decodeIfPresent([ResourceItem].self, forKey: .importedResources) ?? []
        nodeScheduleByID = try c.decodeIfPresent([String: PersistedNodeSchedule].self, forKey: .nodeScheduleByID)
    }
}

/// Cross-session memory record (contract v3). Persisted per course so the tutor can recall
/// what was said in previous sessions and accumulate recurring error types.
struct TranscriptEntry: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var role: String
    var content: String
    var timestamp: String = ISO8601DateFormatter().string(from: Date())

    init(id: String = UUID().uuidString, role: String, content: String, timestamp: String? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp ?? ISO8601DateFormatter().string(from: Date())
    }

    enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? "student"
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        timestamp = try c.decodeIfPresent(String.self, forKey: .timestamp) ?? ""
    }
}

struct PersistedPlatformState: Codable {
    var selectedCourseID: String
    var voiceReplyMode: VoiceReplyMode
    var enabledModulesByCourse: [String: [LearningModule]]
    var customCourses: [SubjectCourse]
    var progressByCourse: [String: PersistedCourseProgress]
    var obsidianVaultPath: String?
    /// Contract v3: cross-session dialogue memory per course (truncated to the latest 30 turns).
    var dialogueByCourse: [String: [TranscriptEntry]]
    /// Contract v3: recurring error-type counters per course (`errorType` → count).
    var errorGeneByCourse: [String: [String: Int]]
    /// Contract v3: last server-side state version acknowledged by `/v1/state/sync`.
    var stateSyncVersion: Int

    static let maxTranscriptsPerCourse = 30

    init(
        selectedCourseID: String,
        voiceReplyMode: VoiceReplyMode,
        enabledModulesByCourse: [String: [LearningModule]],
        customCourses: [SubjectCourse],
        progressByCourse: [String: PersistedCourseProgress] = [:],
        obsidianVaultPath: String? = nil,
        dialogueByCourse: [String: [TranscriptEntry]] = [:],
        errorGeneByCourse: [String: [String: Int]] = [:],
        stateSyncVersion: Int = 0
    ) {
        self.selectedCourseID = selectedCourseID
        self.voiceReplyMode = voiceReplyMode
        self.enabledModulesByCourse = enabledModulesByCourse
        self.customCourses = customCourses
        self.progressByCourse = progressByCourse
        self.obsidianVaultPath = obsidianVaultPath
        self.dialogueByCourse = dialogueByCourse
        self.errorGeneByCourse = errorGeneByCourse
        self.stateSyncVersion = stateSyncVersion
    }

    enum CodingKeys: String, CodingKey {
        case selectedCourseID, voiceReplyMode, enabledModulesByCourse, customCourses
        case progressByCourse, obsidianVaultPath
        case dialogueByCourse, errorGeneByCourse, stateSyncVersion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedCourseID = try c.decode(String.self, forKey: .selectedCourseID)
        voiceReplyMode = try c.decode(VoiceReplyMode.self, forKey: .voiceReplyMode)
        enabledModulesByCourse = try c.decodeIfPresent([String: [LearningModule]].self, forKey: .enabledModulesByCourse) ?? [:]
        customCourses = try c.decodeIfPresent([SubjectCourse].self, forKey: .customCourses) ?? []
        progressByCourse = try c.decodeIfPresent([String: PersistedCourseProgress].self, forKey: .progressByCourse) ?? [:]
        obsidianVaultPath = try c.decodeIfPresent(String.self, forKey: .obsidianVaultPath)
        dialogueByCourse = try c.decodeIfPresent([String: [TranscriptEntry]].self, forKey: .dialogueByCourse) ?? [:]
        errorGeneByCourse = try c.decodeIfPresent([String: [String: Int]].self, forKey: .errorGeneByCourse) ?? [:]
        stateSyncVersion = try c.decodeIfPresent(Int.self, forKey: .stateSyncVersion) ?? 0
    }

    /// Appends a dialogue turn, keeping only the most recent `maxTranscriptsPerCourse` entries.
    mutating func recordTranscript(courseID: String, role: String, content: String) {
        guard !courseID.isEmpty else { return }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var entries = dialogueByCourse[courseID] ?? []
        entries.append(TranscriptEntry(role: role, content: String(trimmed.prefix(600))))
        if entries.count > Self.maxTranscriptsPerCourse {
            entries = Array(entries.suffix(Self.maxTranscriptsPerCourse))
        }
        dialogueByCourse[courseID] = entries
    }

    /// Accumulates a recurring error type so cross-session weak spots can be surfaced.
    mutating func recordErrorType(courseID: String, errorType: String) {
        let tag = errorType.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !courseID.isEmpty, !tag.isEmpty else { return }
        var genes = errorGeneByCourse[courseID] ?? [:]
        genes[tag, default: 0] += 1
        errorGeneByCourse[courseID] = genes
    }
}

enum PlatformStateStore {
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("同桌老师/platform-state.json")
    }

    static func load(from customFileURL: URL? = nil) -> PersistedPlatformState? {
        let url = customFileURL ?? fileURL
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let state = try? decoder.decode(PersistedPlatformState.self, from: data) {
            return state
        }
        return try? JSONDecoder().decode(PersistedPlatformState.self, from: data)
    }

    static func save(_ state: PersistedPlatformState, to customFileURL: URL? = nil) {
        let url = customFileURL ?? fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

