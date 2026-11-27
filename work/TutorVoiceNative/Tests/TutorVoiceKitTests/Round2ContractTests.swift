import XCTest
import CoreText
import PDFKit
@testable import TutorVoiceKit

/// Phase 2 门禁：锁定第 2 轮契约 v2（真 Agent 开讲 / 增量板书 / 资料全量解析 / SRS 真调度）
/// 的对外行为，防止后续重构悄悄退回「静态脚本 + 一次性整块板书」。
final class Round2ContractTests: XCTestCase {

    // MARK: - 契约 2 · BoardAction 向后兼容 + 递增揭示

    func testBoardActionDecodesLegacyPayloadWithLinesOnly() throws {
        let legacy = Data(#"{"lines":["第一步","第二步","第三步"]}"#.utf8)
        let board = try JSONDecoder().decode(BoardAction.self, from: legacy)
        XCTAssertEqual(board.lines.count, 3)
        // 旧 payload 无 revealIndex 时必须整块可见，否则老课程会「只剩一行」
        XCTAssertEqual(board.visibleLineCount, 3)
        XCTAssertTrue(board.highlightLineIndexes.isEmpty)
        XCTAssertTrue(board.emphasisTerms.isEmpty)
        XCTAssertTrue(board.strikeLineIndexes.isEmpty)
    }

    func testBoardActionDecodesFullMetadataAndClampsReveal() throws {
        let payload = Data(#"""
        {"lines":["L1","L2","L3","L4"],
         "revealIndex":2,
         "highlightLineIndexes":[0,1],
         "emphasisTerms":["幂等","写多读少"],
         "strikeLineIndexes":[3]}
        """#.utf8)
        let board = try JSONDecoder().decode(BoardAction.self, from: payload)
        XCTAssertEqual(board.revealIndex, 2)
        XCTAssertEqual(board.visibleLineCount, 2, "revealIndex=2 表示已写到第 2 行")
        XCTAssertEqual(board.highlightLineIndexes, [0, 1])
        XCTAssertEqual(board.emphasisTerms, ["幂等", "写多读少"])
        XCTAssertEqual(board.strikeLineIndexes, [3])

        // 越界 revealIndex 必须被收敛，不能抛错也不能露空板
        let overrevealed = BoardAction(lines: ["A", "B"], revealIndex: 99)
        XCTAssertEqual(overrevealed.visibleLineCount, 2)
        let zero = BoardAction(lines: ["A", "B"], revealIndex: 0)
        XCTAssertEqual(zero.visibleLineCount, 2, "0 视为「未指定」，保持旧行为整块可见")
    }

    func testBoardActionRoundTripsThroughCodable() throws {
        let original = BoardAction(
            lines: ["① 先改库", "② 再删缓存"],
            revealIndex: 1,
            highlightLineIndexes: [0],
            emphasisTerms: ["幂等"],
            strikeLineIndexes: []
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(BoardAction.self, from: data)
        XCTAssertEqual(decoded.lines, original.lines)
        XCTAssertEqual(decoded.revealIndex, original.revealIndex)
        XCTAssertEqual(decoded.highlightLineIndexes, original.highlightLineIndexes)
        XCTAssertEqual(decoded.emphasisTerms, original.emphasisTerms)
    }

    // MARK: - 契约 3/4 · 开讲与换节不再原样吐静态脚本

    func testScriptedExplainTurnIsNonGradingAndRevealsIncrementally() {
        let step = LessonStep(
            id: 0,
            phase: "讲一点",
            speech: "想象运营把价格从 80 改成 66，数据库改完顺手把缓存删掉。",
            analogySpeech: "像撕掉旧价签。",
            prerequisiteTitle: "缓存回源",
            prerequisiteSpeech: "没命中就去库里读。",
            caption: "具体人物 + 时间线",
            board: ["时间线：改价 80 → 66", "删除 cache:shop:10", "顾客来查：未命中 → 回源"],
            mode: "speak",
            expectedKeywords: ["先改库", "再删缓存"],
            sampleVoiceAnswers: [],
            rightResponse: "",
            wrongResponse: "",
            linkedNodeID: "redis-root"
        )
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 3,
            step: step,
            visualLines: [],
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            mode: "explain",
            boardLines: [],
            recentPartialHits: [],
            recentMissingConcepts: [],
            hitHintRungs: 0
        )

        let turn = TutorRuntime.scripted().explain(context: context, tts: TTSDirectives.from(VoiceSettings())).turn
        XCTAssertEqual(turn.kind, .explain)
        XCTAssertEqual(turn.mode, "explain")
        XCTAssertNil(turn.accepted, "explain 阶段不判分，accepted 必须无意义")
        XCTAssertTrue(turn.masteryDeltas.isEmpty, "讲解阶段不得写掌握度")
        XCTAssertFalse(turn.speech.isEmpty)
        XCTAssertFalse(turn.evidence.contains("scaffold:attempt-bridge"))

        let board = try? XCTUnwrap(turn.board)
        XCTAssertEqual(board?.revealIndex, 1, "开讲只揭示首行，禁止一次性剧透整块推导")
        XCTAssertEqual(board?.lines.isEmpty, false)
        XCTAssertLessThanOrEqual(board?.lines.count ?? 0, 6)
        XCTAssertEqual(board?.emphasisTerms, ["先改库", "再删缓存"])
        XCTAssertFalse(turn.revealPlan.isEmpty, "必须给出逐行揭示计划供 UI 边讲边写")
    }

    func testTransitionTurnChangesModeAndCarriesPreviousBoard() {
        let step = LessonStep(
            id: 1, phase: "提问", speech: "现在话筒交给你。", analogySpeech: "",
            prerequisiteTitle: "幂等性", prerequisiteSpeech: "删一次和删十次一样。",
            caption: "", board: ["判分要点：幂等 / 写多读少"], mode: "ask",
            expectedKeywords: ["幂等", "写多读少"], sampleVoiceAnswers: [],
            rightResponse: "好", wrongResponse: "再想", linkedNodeID: "redis-root"
        )
        let context = LessonContext(
            courseID: "redis", courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 1, stepCount: 3, step: step, visualLines: [],
            studentAnswer: "", customQuiz: nil, dueWrongQuestionID: nil,
            useDynamicLLM: false, mode: "transition",
            boardLines: ["时间线：改价 80 → 66"], recentPartialHits: ["幂等"],
            recentMissingConcepts: ["写多读少"], hitHintRungs: 1
        )
        let turn = TutorRuntime.scripted().explain(context: context, tts: TTSDirectives.from(VoiceSettings())).turn
        XCTAssertEqual(turn.kind, .explain)
        XCTAssertEqual(turn.mode, "transition")
        XCTAssertNil(turn.accepted)
        XCTAssertTrue(turn.masteryDeltas.isEmpty)
        XCTAssertEqual(turn.board?.revealIndex, 1)
        XCTAssertFalse(turn.speech.isEmpty)
    }

    func testDecideOpeningFallsBackToScriptedExplainWhenRemoteUnconfigured() {
        let settings = remoteSettingsWithoutEndpoints()
        let context = openingContext()
        let exp = expectation(description: "decideOpening completes")
        TutorRuntime.scripted().decideOpening(
            context: context,
            settings: settings,
            tts: TTSDirectives.from(settings)
        ) { turn, fallbackReason in
            XCTAssertEqual(turn.kind, .explain, "远端不可用时必须回落到「开讲」而不是判分提问")
            XCTAssertEqual(turn.mode, "explain")
            XCTAssertFalse(turn.speech.isEmpty, "回落也必须有真实台词，UI 不能空白")
            XCTAssertNil(turn.accepted)
            XCTAssertTrue(turn.masteryDeltas.isEmpty)
            XCTAssertFalse(fallbackReason.isEmpty, "回落原因必须透出以便诊断")
            exp.fulfill()
        }
        wait(for: [exp], timeout: 8)
    }

    func testDecideTransitionFallsBackToScriptedTransitionWhenRemoteUnconfigured() {
        let settings = remoteSettingsWithoutEndpoints()
        let context = openingContext()
        let exp = expectation(description: "decideTransition completes")
        TutorRuntime.scripted().decideTransition(
            context: context,
            settings: settings,
            tts: TTSDirectives.from(settings)
        ) { turn, fallbackReason in
            XCTAssertEqual(turn.kind, .explain)
            XCTAssertEqual(turn.mode, "transition")
            XCTAssertFalse(turn.speech.isEmpty)
            XCTAssertNil(turn.accepted)
            XCTAssertFalse(fallbackReason.isEmpty)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 8)
    }

    // MARK: - 脚本路径防泄题（第 3 轮不得给答案 + 不得 advance）

    func testScriptedThirdAttemptNeverDumpsAnswerNorAdvances() {
        let step = LessonStep(
            id: 2, phase: "提问",
            speech: "删缓存而不是更新缓存，两个关键词分别是什么？",
            analogySpeech: "像撕旧价签。",
            prerequisiteTitle: "幂等性", prerequisiteSpeech: "删一次和删十次一样。",
            caption: "", board: [], mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: ["幂等，而且写多读少时不会白算新值"],
            rightResponse: "抓得很准！", wrongResponse: "还差一个。",
            linkedNodeID: "redis-root"
        )
        let context = LessonContext(
            courseID: "redis", courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 2, stepCount: 7, step: step, visualLines: [],
            studentAnswer: "大概是为了省点空间吧", customQuiz: nil,
            dueWrongQuestionID: nil, useDynamicLLM: false, attemptCount: 3
        )
        let policy = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian())
        let turn = policy.decide(context: context)

        XCTAssertNotEqual(turn.accepted, true)
        XCTAssertEqual(turn.nextAction, .listen, "第 3 轮必须留在 listen，禁止强推下一节")
        XCTAssertTrue(turn.evidence.contains("scaffold:attempt-bridge"))
        XCTAssertTrue(turn.evidence.contains("verify:binary-or-counterexample"), "应切换为高阶验真而非剧透")
        XCTAssertFalse(turn.masteryDeltas.contains { $0.state == .mastered })
        // 不得把 sampleVoiceAnswers / 完整答案原样念给学生
        XCTAssertFalse(turn.speech.contains(step.sampleVoiceAnswers[0]), "禁止把标准答案整句念出")
        XCTAssertLessThan(turn.speech.count, 240)
        XCTAssertEqual(turn.replaced, false, "脚本自身已合规，不需要 Guardian 二次改写")
    }

    func testScriptedThirdAttemptCustomQuizAlsoStaysInListen() {
        let quiz = CustomQuizContext(
            question: "讲讲双写策略的核心顺序",
            expectedKeywords: ["先改库", "再删缓存"],
            rightResponse: "过关",
            wrongResponse: "再想想",
            nodeID: "redis-root",
            sampleAnswers: ["先更新数据库，再删除缓存"]
        )
        let context = LessonContext(
            courseID: "redis", courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 3, stepCount: 7, step: nil, visualLines: [],
            studentAnswer: "反正就是先写后删吧", customQuiz: quiz,
            dueWrongQuestionID: nil, useDynamicLLM: false, attemptCount: 3
        )
        let turn = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian())
            .decide(context: context)
        XCTAssertNotEqual(turn.accepted, true)
        XCTAssertEqual(turn.nextAction, .listen)
        XCTAssertTrue(turn.evidence.contains("verify:binary-or-counterexample"))
        XCTAssertFalse(turn.speech.contains("先更新数据库，再删除缓存"))
    }

    // MARK: - 契约 3 · 资料解析不再硬截断 12 页 / 无文本层必须报 needsOCR

    func testPDFExtractionReadsBeyondTwelvePages() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("round2-pdf-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try makeTextPDF(pageCount: 20, url: url)

        let extraction = MaterialKnowledgeParser.extract(from: url)
        XCTAssertEqual(extraction.pageCount, 20)
        XCTAssertEqual(extraction.extractedPageCount, 20, "不得再硬截断到 12 页")
        XCTAssertFalse(extraction.needsOCR)
        XCTAssertFalse(extraction.truncatedForBudget)
        XCTAssertTrue(extraction.text.contains("page-1"))
        XCTAssertTrue(extraction.text.contains("page-20"), "第 20 页内容必须进入解析结果")

        // 旧 API 必须保持可用（只是拿不到 flags）
        let legacy = MaterialKnowledgeParser.extractText(from: url)
        XCTAssertEqual(legacy, extraction.text)
    }

    func testScannedPDFWithoutTextLayerReportsNeedsOCR() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("round2-scan-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try makeBlankPDF(pageCount: 3, url: url)

        let extraction = MaterialKnowledgeParser.extract(from: url)
        XCTAssertEqual(extraction.pageCount, 3)
        XCTAssertTrue(extraction.needsOCR, "无文本层必须显式报 needsOCR，不能静默返回空文本")
        XCTAssertTrue(extraction.text.isEmpty)
        XCTAssertEqual(extraction.extractedPageCount, 0)
    }

    func testLongMarkdownIsExtractedWithoutPageCap() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("round2-md-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: url) }
        let body = (1...40).map { "# 第\($0)章 缓存专题\n删除缓存具备幂等性，写多读少时不必白算新值。\n" }.joined()
        try body.write(to: url, atomically: true, encoding: .utf8)

        let extraction = MaterialKnowledgeParser.extract(from: url)
        XCTAssertFalse(extraction.needsOCR)
        XCTAssertFalse(extraction.truncatedForBudget)
        XCTAssertEqual(extraction.text.count, body.count)

        let chapters = MaterialKnowledgeParser.deriveChapters(fileName: url.lastPathComponent, content: body)
        XCTAssertGreaterThan(chapters.count, 6, "章节上限必须可配置（默认 24），不得再硬卡 6 章")
        XCTAssertLessThanOrEqual(chapters.count, 24)
    }

    func testDeriveChaptersRespectsConfigurableCapsAndAvoidsProseFalseHeadings() {
        let body = (1...30).map { "# 第\($0)章 专题\n这一章用来说明缓存一致性的因果链与边界条件，正文较长因此不应被当作小节标题。\n" }.joined()
        let capped = MaterialKnowledgeParser.deriveChapters(fileName: "x.md", content: body, maxChapters: 5, maxSectionsPerChapter: 3)
        XCTAssertLessThanOrEqual(capped.count, 5)
        XCTAssertTrue(capped.allSatisfy { $0.sections.count <= 3 })

        let prose = """
        缓存一致性是分布式系统里最容易被忽略的边界问题，它会在并发读写时以极低概率暴露出来，而且往往只在高峰期才被观察到导致排查非常困难。
        删除比更新更稳妥的原因在于删除天然幂等并且把计算推迟到真正有人读取的时刻。
        """
        let chapters = MaterialKnowledgeParser.deriveChapters(fileName: "prose.md", content: prose)
        XCTAssertFalse(chapters.isEmpty)
        for chapter in chapters {
            for section in chapter.sections {
                XCTAssertFalse(
                    section.hasSuffix("。"),
                    "带句末标点的散文行不得被误判成小节标题：\(section)"
                )
            }
        }
    }

    // MARK: - 契约 4 · SRS 4+ 轮按 ease 缩放，且永不永久出队

    func testSRSFourthRoundAndBeyondKeepsGrowingWithoutLeavingPool() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var item = WrongQuestionItem(
            id: "wq-srs", code: "S", scheduleBadge: "今天必清", resolved: false,
            question: "q", gradingCriteria: "c", options: [], dueAt: now
        )
        var intervals: [Int] = []
        for _ in 0..<6 {
            item = SpacedRepetitionScheduler.review(item, quality: 3, now: now)
            intervals.append(item.intervalDays)
        }
        XCTAssertEqual(intervals.count, 6)
        XCTAssertGreaterThan(intervals[5], intervals[2], "跨过 1/3/7 阶梯后间隔仍需继续增长")
        XCTAssertGreaterThanOrEqual(item.streakCount, 6)
        XCTAssertTrue(item.dueAt > now, "毕业只是 UI 标记，必须仍有下次到期时间")

        // 永不出队：即便 resolved，也必须仍被 due 队列接纳
        let queue = SpacedRepetitionScheduler.dueReviewQueue([item], now: item.dueAt.addingTimeInterval(60), limit: 3)
        XCTAssertTrue(queue.contains { $0.id == item.id }, "已标记 resolved 的条目仍必须参与调度")

        // 失败必须回落到 1 天并降 ease
        let easeBeforeFail = item.easeFactor
        let failed = SpacedRepetitionScheduler.review(item, quality: 0, now: now)
        XCTAssertEqual(failed.intervalDays, 1)
        XCTAssertEqual(failed.streakCount, 0)
        XCTAssertLessThan(failed.easeFactor, easeBeforeFail)
    }

    func testDueReviewQueueOpensWithUpToThreeItems() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let items = (1...5).map { idx in
            WrongQuestionItem(
                id: "wq-\(idx)", code: "Q\(idx)", scheduleBadge: "今天必清", resolved: false,
                question: "q\(idx)", gradingCriteria: "c", options: [],
                dueAt: now.addingTimeInterval(Double(-idx * 60))
            )
        }
        let queue = SpacedRepetitionScheduler.dueReviewQueue(items, now: now, limit: 3)
        XCTAssertEqual(queue.count, 3, "开课应一次清 2–3 道到期错题，而不是只插 1 道")
        let steps = SpacedRepetitionScheduler.makeR1ReviewSteps(from: items, now: now, limit: 3)
        XCTAssertEqual(steps.count, 3)
        XCTAssertEqual(Set(steps.map(\.id)).count, 3, "R1 步骤 id 必须互不冲突")
    }

    func testKnowledgeNodeSchedulingNeverPermanent() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var node = BuiltInCourses.redisCourse().knowledgeRoot
        node.mastery = .mastered
        let scheduled = SpacedRepetitionScheduler.scheduleNode(node, quality: 3, now: now)
        XCTAssertNotNil(scheduled.dueAt, "点亮的知识点必须带下次复习时间")
        XCTAssertGreaterThan(scheduled.dueAt!, now)
        XCTAssertGreaterThanOrEqual(scheduled.reviewIntervalDays, 1)

        var streakNode = scheduled
        for _ in 0..<5 {
            streakNode = SpacedRepetitionScheduler.scheduleNode(streakNode, quality: 3, now: now)
        }
        XCTAssertGreaterThan(streakNode.reviewIntervalDays, scheduled.reviewIntervalDays, "连续成功必须拉长间隔")
    }

    // MARK: - Helpers

    private func remoteSettingsWithoutEndpoints() -> VoiceSettings {
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent
        settings.useDynamicLLM = false
        settings.agentTurnEndpoint = ""
        settings.llmEndpoint = ""
        settings.llmAPIKey = ""
        return settings
    }

    private func openingContext() -> LessonContext {
        let step = LessonStep(
            id: 0, phase: "讲一点",
            speech: "想象运营把价格从 80 改成 66，数据库改完顺手把缓存删掉。",
            analogySpeech: "像撕掉旧价签。",
            prerequisiteTitle: "缓存回源", prerequisiteSpeech: "没命中就去库里读。",
            caption: "具体人物 + 时间线",
            board: ["时间线：改价 80 → 66", "删除 cache:shop:10"],
            mode: "speak",
            expectedKeywords: ["先改库", "再删缓存"],
            sampleVoiceAnswers: [], rightResponse: "", wrongResponse: "",
            linkedNodeID: "redis-root"
        )
        return LessonContext(
            courseID: "redis", courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0, stepCount: 3, step: step, visualLines: [],
            studentAnswer: "", customQuiz: nil, dueWrongQuestionID: nil,
            useDynamicLLM: false, mode: "explain", boardLines: [],
            recentPartialHits: [], recentMissingConcepts: [], hitHintRungs: 0
        )
    }

    private func makeTextPDF(pageCount: Int, url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 420, height: 560)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(domain: "Round2ContractTests", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "无法创建 PDF 上下文"])
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for page in 1...pageCount {
            ctx.beginPDFPage(nil)
            let text = "page-\(page) 缓存一致性 幂等性 写多读少"
            let attributes: [CFString: Any] = [kCTFontAttributeName: font]
            if let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) {
                let line = CTLineCreateWithAttributedString(attributed)
                ctx.textPosition = CGPoint(x: 40, y: 300)
                CTLineDraw(line, ctx)
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    private func makeBlankPDF(pageCount: Int, url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 420, height: 560)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(domain: "Round2ContractTests", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "无法创建空白 PDF 上下文"])
        }
        for _ in 1...pageCount {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 40, y: 40, width: 200, height: 120))
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }
}
