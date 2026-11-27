import Foundation

// MARK: - Classroom Feedback & Session UI Models
//
// A real 1-on-1 tutor gives instant, legible feedback (a nod, "close — think again",
// "let me give you an example") and ends a session with a concrete next-step plan.
// These value types carry that feedback from the runtime into the SwiftUI layer.

enum TurnFeedbackKind: String, Equatable {
    case correct    // 答对，因果链扣住
    case hint       // 第 1 级提示：方向线索
    case scaffold   // 第 2 级提示：类比搭台阶
    case bridge     // 第 3 级：老师代为收束 / 跳过
    case meta       // 没听懂 / 求例子 / 重复等课堂元对话
}

struct TurnFeedback: Equatable, Identifiable {
    let id = UUID()
    var kind: TurnFeedbackKind
    var title: String
    var detail: String
    /// Hint-ladder rung currently used for this question (0 = none, 1...3).
    var rung: Int
    var partialHits: [String] = []
    var missingConcepts: [String] = []

    static func == (lhs: TurnFeedback, rhs: TurnFeedback) -> Bool {
        lhs.id == rhs.id
    }

    /// Derives learner-facing feedback from a graded turn. Returns nil for pure explanations.
    static func from(turn: LessonTurn, attempt: Int) -> TurnFeedback? {
        guard turn.kind != .explain else { return nil }
        let evidence = Set(turn.evidence)
        let litNode = turn.masteryDeltas.contains { $0.state == .mastered }

        if turn.accepted == true {
            return TurnFeedback(
                kind: .correct,
                title: "答对了",
                detail: litNode ? "因果链已扣住 · 知识点已点亮" : "因果链已扣住",
                rung: 0,
                partialHits: [],
                missingConcepts: []
            )
        }
        if evidence.contains("meta-intent:skip") {
            return TurnFeedback(
                kind: .bridge,
                title: "先跳过",
                detail: "已记为待巩固，课后回访",
                rung: 3,
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        }
        if evidence.contains("scaffold:analogy") || evidence.contains(where: { $0.hasPrefix("meta-intent:") }) {
            return TurnFeedback(
                kind: .meta,
                title: "换个讲法",
                detail: "老师把问题拆小了，试着先答前半句",
                rung: max(0, attempt),
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        }
        let rung: Int
        if evidence.contains("scaffold:attempt-bridge") {
            rung = 3
        } else if evidence.contains("scaffold:attempt-2") {
            rung = 2
        } else if evidence.contains("scaffold:attempt-1") {
            rung = 1
        } else {
            rung = min(3, max(1, attempt))
        }
        if !turn.partialHits.isEmpty && rung < 3 {
            let hitSummary = turn.partialHits.prefix(2).joined(separator: "、")
            let missingSummary = turn.missingConcepts.prefix(2).joined(separator: "、")
            let detailText = missingSummary.isEmpty
                ? "已命中「\(hitSummary)」，再补充完整因果"
                : "已命中「\(hitSummary)」· 待补全「\(missingSummary)」"
            return TurnFeedback(
                kind: rung == 2 ? .scaffold : .hint,
                title: "答对一半 · 顺势追问",
                detail: detailText,
                rung: rung,
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        }
        switch rung {
        case 1:
            return TurnFeedback(
                kind: .hint,
                title: "再想想",
                detail: "第 1 级提示 · 抓住老师给的方向线索",
                rung: 1,
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        case 2:
            return TurnFeedback(
                kind: .scaffold,
                title: "搭个台阶",
                detail: "第 2 级提示 · 用类比再答一次",
                rung: 2,
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        default:
            return TurnFeedback(
                kind: .bridge,
                title: "老师帮你收束",
                detail: "记住这条主线，已加入待巩固",
                rung: 3,
                partialHits: turn.partialHits,
                missingConcepts: turn.missingConcepts
            )
        }
    }
}

/// One-tap classroom moves a student would naturally say to a human tutor.
enum QuickClassroomAction: String, CaseIterable, Identifiable {
    case confused
    case example
    case hint
    case repeatQuestion
    case slower
    case skip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .confused: return "没听懂"
        case .example: return "举个例子"
        case .hint: return "给点提示"
        case .repeatQuestion: return "再说一遍"
        case .slower: return "慢一点"
        case .skip: return "先跳过"
        }
    }

    var icon: String {
        switch self {
        case .confused: return "questionmark.bubble"
        case .example: return "lightbulb"
        case .hint: return "wand.and.stars"
        case .repeatQuestion: return "arrow.counterclockwise"
        case .slower: return "tortoise"
        case .skip: return "forward.end"
        }
    }

    /// Natural utterance routed through the same grading/intent pipeline as real speech,
    /// so the dialogue transcript and hint ladder stay consistent. Nil = handled locally.
    var utterance: String? {
        switch self {
        case .confused: return "没听懂，能换个说法吗"
        case .example: return "举个例子吧"
        case .hint: return "给个提示"
        case .skip: return "先跳过这题"
        case .repeatQuestion, .slower: return nil
        }
    }
}

/// Post-class diagnostic snapshot rendered as the "结课诊断" card.
struct SessionSummary: Equatable {
    var courseName: String
    var mastered: Int
    var review: Int
    var unlearned: Int
    var weakNodes: [(id: String, title: String)]
    var dueWrongCount: Int
    var nextPlan: String
    var gradedTurns: Int
    var correctTurns: Int
    var litNodeCount: Int
    var finishedAt: Date = Date()

    var accuracyText: String {
        guard gradedTurns > 0 else { return "—" }
        return "\(Int((Double(correctTurns) / Double(gradedTurns) * 100).rounded()))%"
    }

    static func == (lhs: SessionSummary, rhs: SessionSummary) -> Bool {
        lhs.finishedAt == rhs.finishedAt && lhs.courseName == rhs.courseName
    }
}
