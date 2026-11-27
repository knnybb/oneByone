import XCTest
@testable import TutorVoiceKit

/// Phase 1C 防退化门禁：锁定第 1 轮改造（覆盖率判分 / R4 追问 / 关键词抽取 / 流式解码 /
/// Guardian 防泄题 / 思考停顿窗口 / 阶梯线索）不被后续重构悄悄改回旧行为。
final class Round1HardeningTests: XCTestCase {

    // MARK: - 1. 水词 / 单字蒙混 + 多概念覆盖率 + R4 顺势追问

    func testWaterWordsAndSingleCharactersCannotPassRubric() {
        let grader = ScriptedGrader()

        // 单字作答不得通过双概念题
        let singleChar = grader.evaluate(answer: "是", expectedKeywords: ["幂等", "写多读少"])
        XCTAssertFalse(singleChar.accepted)
        XCTAssertTrue(singleChar.positiveHits.isEmpty)
        XCTAssertEqual(Set(singleChar.missingConcepts), ["幂等", "写多读少"])

        // 整张量规都是水词时，必须直接拒绝而不是「无关键词即放行」
        let waterOnly = grader.evaluate(answer: "因为可以", expectedKeywords: ["因为", "可以"])
        XCTAssertFalse(waterOnly.accepted, "水词量规不得让任意两字回答蒙混过关")

        // 单字符量规（历史 Bug：英语课目里出现 "g"）同样必须拒绝
        let singleLetterRubric = grader.evaluate(answer: "g", expectedKeywords: ["g"])
        XCTAssertFalse(singleLetterRubric.accepted)
    }

    func testPartialCoverageReturnsHitsAndMissingThenTriggersR4FollowUp() {
        let step = LessonStep(
            id: 0,
            phase: "提问",
            speech: "删缓存而不是更新缓存，两个关键词分别是什么？",
            analogySpeech: "就像先把旧价签撕掉，等顾客来问价再写新的。",
            prerequisiteTitle: "幂等性",
            prerequisiteSpeech: "删一次和删十次结果一样。",
            caption: "",
            board: [],
            mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: ["幂等，而且写多读少时不用反复算新值"],
            rightResponse: "抓得很准！两条因果都扣住了。",
            wrongResponse: "还差一个关键词。"
        )
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis 缓存与双写一致性",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 3,
            step: step,
            visualLines: [],
            studentAnswer: "因为删缓存是幂等的",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            attemptCount: 1
        )

        let evaluation = ScriptedGrader().evaluate(
            answer: context.studentAnswer,
            expectedKeywords: step.expectedKeywords
        )
        XCTAssertFalse(evaluation.accepted)
        XCTAssertEqual(evaluation.partialHits, ["幂等"])
        XCTAssertEqual(evaluation.missingConcepts, ["写多读少"])

        let turn = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian())
            .decide(context: context)
        XCTAssertNotEqual(turn.accepted, true, "半对不得整题放行")
        XCTAssertEqual(turn.nextAction, .listen, "半对应顺势追问，而不是推进")
        XCTAssertEqual(turn.partialHits, ["幂等"])
        XCTAssertEqual(turn.missingConcepts, ["写多读少"])
        XCTAssertEqual(turn.rStage, "R4")
        XCTAssertTrue(turn.evidence.contains(where: { $0.hasPrefix("partial-match:") }))
        XCTAssertFalse(turn.masteryDeltas.contains { $0.state == .mastered }, "半对不得点亮掌握")
        // 追问必须先肯定命中的部分，让学生知道哪一半已成立
        XCTAssertTrue(turn.speech.contains("幂等"))

        let feedback = TurnFeedback.from(turn: turn, attempt: 1)
        XCTAssertEqual(feedback?.kind, .hint)
        XCTAssertEqual(feedback?.partialHits, ["幂等"])
        XCTAssertEqual(feedback?.missingConcepts, ["写多读少"])
    }

    func testFullCoverageStillAdvancesAndLightsMastery() {
        let step = LessonStep(
            id: 0,
            phase: "提问",
            speech: "为什么删缓存而不是更新缓存？",
            analogySpeech: "",
            prerequisiteTitle: "",
            prerequisiteSpeech: "",
            caption: "",
            board: [],
            mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: [],
            rightResponse: "抓得很准！",
            wrongResponse: "再想想。",
            linkedNodeID: "redis-root"
        )
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "删缓存是幂等的，写多读少时可以避免白算新值",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            attemptCount: 1
        )
        let turn = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian())
            .decide(context: context)
        XCTAssertEqual(turn.accepted, true, "全覆盖必须放行，避免修复过度导致永不通过")
        XCTAssertEqual(turn.nextAction, .advance)
        XCTAssertTrue(turn.masteryDeltas.contains { $0.state == .mastered })
    }

    // MARK: - 2. 关键词抽取不得 prefix(3) 或从词中间劈断

    func testMaterialPlannerKeepsWholePhrasesAndNeverChopsAtThreeChars() {
        let longTitle = "删除缓存的幂等性校验与写多读少并发场景"
        let keywords = MaterialPlanner.extractKeywords(from: longTitle)
        XCTAssertFalse(keywords.isEmpty)
        XCTAssertFalse(keywords.contains("删除缓"), "不得把长词硬截成前 3 字")
        XCTAssertTrue(keywords.contains { $0.contains("幂等性") }, "应保留完整概念「幂等性」，实际: \(keywords)")

        // 旧 CharacterSet 会把「原因」从中间劈成「人为」+「因…」
        let causal = MaterialPlanner.extractKeywords(from: "人为原因导致的缓存失效")
        XCTAssertFalse(causal.contains("人为原"))
        XCTAssertTrue(causal.contains { $0.contains("原因") }, "「原因」必须作为完整词保留，实际: \(causal)")

        // 英文概念不得被截成 "Cac"
        let english = MaterialPlanner.extractKeywords(from: "CacheAside 缓存旁路模式")
        XCTAssertFalse(english.contains("Cac"))
        XCTAssertTrue(english.contains { $0.lowercased().hasPrefix("cacheaside") })
    }

    func testMaterialPlannerExcerptAnchorsStillSuppliedAlongsideTitleProse() {
        let keywords = MaterialPlanner.extractKeywords(
            from: "缓存双写模型",
            contentExcerpt: "先更新数据库再删除缓存，删除操作天然具备幂等性，可以避免写多读少并发场景下的脏算。"
        )
        XCTAssertGreaterThanOrEqual(keywords.count, 2, "标题 + 摘要必须共同供词，避免只有标题空词")
        XCTAssertTrue(keywords.contains { $0.contains("幂等") || $0.contains("删除缓存") })
    }

    // MARK: - 3. 流式解码（\uXXXX / 乱序字段）+ Guardian 防泄题 / 低置信拦截

    func testStreamingExtractorDecodesUnicodeEscapesWithOutOfOrderFields() {
        var extractor = StreamingSpeechExtractor(expectJSON: true)
        let chunks = [
            "{\"boardLines\":[\"板书\"],\"spee",
            "ch\":\"\\u4f60\\u597d\\uff0c\\u7b54\\u5bf9\\u4e86\\uff01\\ud83c\\udf89\\u90a3\\u518d\\u60f3",
            "\\u4e00\\u6b65\\uff1f\",\"accepted\":true}"
        ]
        var emitted: [String] = []
        for chunk in chunks {
            emitted.append(contentsOf: extractor.ingest(delta: chunk))
        }
        emitted.append(contentsOf: extractor.finalize())

        XCTAssertEqual(emitted.joined(), "你好，答对了！🎉那再想一步？")
        XCTAssertEqual(extractor.latestSpeech, "你好，答对了！🎉那再想一步？")
        XCTAssertEqual(emitted.first, "你好，答对了！", "首段必须尽早切出以降低首包延迟")
    }

    func testGuardianRewritesAnswerLeakBeforeThirdAttempt() {
        let step = LessonStep(
            id: 0,
            phase: "提问",
            speech: "为什么删缓存而不是更新缓存？",
            analogySpeech: "",
            prerequisiteTitle: "",
            prerequisiteSpeech: "",
            caption: "",
            board: [],
            mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: [],
            rightResponse: "对。",
            wrongResponse: "再想想。"
        )
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 3,
            step: step,
            visualLines: [],
            studentAnswer: "不知道",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            attemptCount: 1
        )
        let leaking = LessonTurn(
            kind: .grade,
            speech: "正确答案是：幂等，而且写多读少。",
            board: nil,
            nextAction: .advance,
            masteryDeltas: [],
            expectedConcepts: ["幂等", "写多读少"],
            confidence: 0.9,
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            evidence: ["material-anchor"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.85,
            providerName: "gateway:glm-4.7-flash",
            accepted: false
        )
        let guarded = LessonGuardian().validate(leaking, context: context)

        XCTAssertTrue(guarded.replaced, "防泄题闸门必须标记 replaced 以便 UI 停播重播")
        XCTAssertEqual(guarded.nextAction, .listen)
        XCTAssertTrue(guarded.evidence.contains("guardian:anti-leak-rewritten"))
        XCTAssertFalse(guarded.speech.contains("写多读少"), "安全改写后不得再出现完整答案")
        XCTAssertLessThan(guarded.speech.count, 240)
    }

    func testGuardianBlocksLowConfidenceOrUnverifiedMastery() {
        let step = LessonStep(
            id: 0,
            phase: "提问",
            speech: "布隆过滤器解决什么问题？",
            analogySpeech: "",
            prerequisiteTitle: "",
            prerequisiteSpeech: "",
            caption: "",
            board: [],
            mode: "ask",
            expectedKeywords: ["缓存穿透"],
            sampleVoiceAnswers: [],
            rightResponse: "对。",
            wrongResponse: "再想想。"
        )
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "用布隆过滤器挡穿透",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            attemptCount: 1
        )
        let unverified = LessonTurn(
            kind: .grade,
            speech: "对，布隆过滤器就是挡缓存穿透的。",
            board: nil,
            nextAction: .advance,
            masteryDeltas: [MasteryDelta(nodeID: "redis-root", state: .mastered)],
            expectedConcepts: ["缓存穿透"],
            confidence: 0.4,
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            evidence: [],
            clearWrongQuestion: true,
            clearCustomQuiz: false,
            advanceDelay: 0.85,
            providerName: "gateway:glm-4.7-flash",
            accepted: true
        )
        let guarded = LessonGuardian().validate(unverified, context: context)

        XCTAssertLessThanOrEqual(guarded.confidence, 0.55, "严格学科缺依据必须降置信，触发上层低置信回退")
        XCTAssertTrue(guarded.evidence.contains("guardian:missing-evidence"))
        XCTAssertFalse(guarded.masteryDeltas.contains { $0.state == .mastered }, "无依据的低置信回合不得写入掌握")
        XCTAssertTrue(guarded.evidence.contains("guardian:blocked-unverified-mastery"))
    }

    // MARK: - 4. 思考停顿窗口 + 口语化不得污染英文/代码

    func testSilenceWindowUsesContextualThinkingTiers() {
        // 句末标点：正常句子 1.4s，最终识别 0.85s
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "这个结论成立。", isFinal: false), 1.4, accuracy: 0.001)
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "这个结论成立。", isFinal: true), 0.85, accuracy: 0.001)
        // 半句话：默认 2.2s，最终 1.2s
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "我觉得可能是", isFinal: false), 2.2, accuracy: 0.001)
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "我觉得可能是", isFinal: true), 1.2, accuracy: 0.001)
        // 连接词收尾：必须延长到 3.2s，容忍学生继续组织因果
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "因为"), 3.2, accuracy: 0.001)
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "先改数据库，"), 3.2, accuracy: 0.001)
        XCTAssertEqual(SpeechInputManager.silenceWindow(for: "the cache is stale and"), 3.2, accuracy: 0.001)
        // 任何窗口都必须显著长于旧版 0.85s 硬截断
        XCTAssertGreaterThan(SpeechInputManager.silenceWindow(for: "半句"), 1.0)
    }

    func testProsodyRewriteSkipsEnglishCodeAndPreservesUrls() {
        XCTAssertTrue(ColloquialProsodyEngine.isMostlyEnglishOrCode("console.log();"))
        XCTAssertFalse(ColloquialProsodyEngine.isMostlyEnglishOrCode("删除缓存是幂等的"))

        // 英文/代码讲解不得被插入中文语气词
        let english = "在 Swift 里用 `let` 声明常量，因为它不可变"
        let rewrittenEnglish = ColloquialProsodyEngine.rewriteForSpeech(english, isOpeningClause: false)
        XCTAssertFalse(rewrittenEnglish.contains("因为啊"), "英/代码片段不得插入中文口语填充词")
        XCTAssertTrue(rewrittenEnglish.contains("`let`"), "代码片段不得被改写破坏")

        // 中文口语句仍应保留自然气口，且 URL 与斜杠不能被误伤
        let chinese = ColloquialProsodyEngine.rewriteForSpeech("先更新数据库，因为要避免旧值覆盖", isOpeningClause: false)
        XCTAssertTrue(chinese.contains("因为啊"), "纯中文讲解应保留口语气口")

        let url = ColloquialProsodyEngine.rewriteForSpeech("读/写都要考虑，访问 http://a.com/b 即可", isOpeningClause: false)
        XCTAssertTrue(url.contains("http://a.com/b"), "URL 中的斜杠不得被替换")
        XCTAssertTrue(url.contains("读、写"), "中文之间的斜杠应口语化为顿号")
    }

    // MARK: - 5. 阶梯线索绝不代答 + 错题卡不直接过关

    @MainActor
    func testGraduatedHintNeverSubmitsAnswerOrAdvancesAttempts() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.startLesson(rebuildFromMaterials: false)
        if teacher.currentSteps.count >= 3 {
            teacher.jumpToStep(2)
        }

        let beforeMessages = teacher.sessionMessages.count
        let beforeAttempts = teacher.currentQuestionAttemptCount
        let beforeAnswer = teacher.answerText

        teacher.requestGraduatedHint()
        XCTAssertEqual(teacher.revealedClueCount, 1)
        XCTAssertFalse(teacher.activeClueText.isEmpty)
        XCTAssertFalse(teacher.activeClueText.contains("提交"))
        XCTAssertEqual(teacher.currentQuestionAttemptCount, beforeAttempts, "线索不得替学生提交作答")
        XCTAssertEqual(teacher.answerText, beforeAnswer, "线索不得把答案塞进输入框")
        XCTAssertEqual(teacher.sessionMessages.count, beforeMessages, "线索不得伪造学生对话")

        teacher.requestGraduatedHint()
        teacher.requestGraduatedHint()
        XCTAssertEqual(teacher.revealedClueCount, 3, "线索最多三级")
        teacher.requestGraduatedHint()
        XCTAssertEqual(teacher.revealedClueCount, 3, "第四级不得继续泄露")

        // 三级线索全部展开后，仍必须由学生自己作答才算通过
        XCTAssertEqual(teacher.currentQuestionAttemptCount, beforeAttempts)
        let keywords = teacher.activeExpectedKeywords
        if !keywords.isEmpty {
            teacher.answerText = keywords.joined(separator: "，")
            teacher.submitAnswer()
            XCTAssertEqual(teacher.currentQuestionAttemptCount, 0, "学生自己全覆盖作答后才可结束本题")
        }
    }

    @MainActor
    func testWrongQuestionCardRequiresRecallBeforeOptions() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        let node = teacher.currentCourse.knowledgeRoot.children.first
        teacher.enqueueOrResetWrongQuestion(from: nil, quizNode: node, reason: "三轮未通过")
        guard let item = teacher.currentCourse.wrongQuestions.first else {
            return XCTFail("Expected an enqueued wrong question")
        }

        XCTAssertFalse(teacher.attemptedWrongQuestionIDs.contains(item.id), "未作答前不得算作已回忆")
        teacher.quizWrongQuestion(item)
        teacher.answerText = "完全不记得了"
        teacher.submitAnswer()
        XCTAssertTrue(teacher.attemptedWrongQuestionIDs.contains(item.id), "作答后应记录回忆尝试，UI 才可解锁选项")
        // 未通过时不能把错题记为已清除
        XCTAssertNotNil(teacher.activeDueWrongQuestionID)
    }
}
