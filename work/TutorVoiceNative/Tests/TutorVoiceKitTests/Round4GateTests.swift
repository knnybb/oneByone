import XCTest
import AppKit
import CoreText
import PDFKit
@testable import TutorVoiceKit

/// Round 4 / Phase 4 独立反盲区门禁（严格对照 #48 全部 6 项要求）：
/// 1) 离线板书收敛 + 离线 recap：Scripted explain(revealIndex==1) 必须自动收敛至全行，revealedBoardLines 同步；离线 finishLesson 产出 R7 钩子与自测
/// 2) 内置课节点 SRS 跨重启 + 非空 expectedKeywords + !startFromBeginning：nodeScheduleByID 持久化与恢复，回访步不被水话蒙混，非从头开讲仍保留回访
/// 3) 云端预设触发 /v1/lesson/plan + 顶层 prerequisite_chain + 全书 sections + reprepareLessonWithAI
/// 4) error_gene 实传与注入：Swift 端发包携带 error_gene，后端 causal_reversal >= 2 注入反例追问与错因预警板书
/// 5) 纯图像 PDF 真跑 Apple Vision 离线 OCR（page.string 为空，提取出 ocrApplied / ocrPageCount / 文本）
/// 6) R5 真推演分叉 + Barge-in 前缀衔接与外部音源 RMS 门槛抬升
final class Round4GateTests: XCTestCase {
    private var childProcesses: [Process] = []
    private var tempDirs: [URL] = []
    private let backendToken = "verifier-r4-token"

    override func tearDown() {
        for proc in childProcesses {
            if proc.isRunning {
                proc.terminate()
                proc.waitUntilExit()
            }
        }
        childProcesses.removeAll()
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    // MARK: - 1. 离线板书收敛 + revealedBoardLines 同步 + 离线 recap

    @MainActor
    func testOfflineExplainBoardConvergesPastLineOneAndLocalRecapIncludesHookAndSelfTest() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        let step = LessonStep(
            id: 0,
            phase: "延迟双删因果链",
            speech: "先把数据库更新完成，再删一次缓存，休眠后进行二次删除。",
            analogySpeech: "就像改完价格牌后再回头检查一次货架旧标签。",
            prerequisiteTitle: "旁路缓存失效",
            prerequisiteSpeech: "先确认读未命中时的回源路径。",
            caption: "核心推导",
            board: ["第1行：更新 DB 新值", "第2行：首次 DEL 缓存", "第3行：短暂窗口防并发回填", "第4行：二次 DEL 清理脏值"],
            mode: "ask",
            expectedKeywords: ["延迟双删", "回填"],
            sampleVoiceAnswers: ["延迟双删避免并发读回填旧值"],
            rightResponse: "抓得很准。",
            wrongResponse: "再顺着并发读写交错想一步。"
        )
        var course = teacher.currentCourse
        course.steps = [step]
        teacher.currentCourse = course
        teacher.stepIndex = 0
        teacher.started = true

        // ScriptedLessonPolicy.explainTurn 先吐 revealIndex == 1
        let tts = TTSDirectives.from(teacher.voiceSettings)
        let scriptedCtx = LessonContext(
            courseID: course.id,
            courseName: course.name,
            subjectCategory: course.category.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            dialogueHistory: [],
            attemptCount: 1,
            masterySummary: "",
            materialExcerpt: "",
            mode: "explain",
            boardLines: []
        )
        let previewTurn = ScriptedLessonPolicy.explainTurn(context: scriptedCtx, tts: tts)
        XCTAssertEqual(previewTurn.board?.revealIndex, 1)
        XCTAssertGreaterThanOrEqual(previewTurn.board?.lines.count ?? 0, 4)

        // 经 Teacher.showStep() 投放后，不得永久卡在 1 行，必须逐步推进至全行
        teacher.showStep()
        XCTAssertEqual(teacher.boardRevealCount, 1)
        XCTAssertEqual(teacher.revealedBoardLines, Array(teacher.currentBoard.prefix(1)))

        let converged = waitUntil(timeout: 3.0) {
            teacher.currentBoard.count >= 4 && teacher.boardRevealCount == teacher.currentBoard.count
        }
        XCTAssertTrue(converged, "离线 explain 板书不得卡在第 1 行，当前 \(teacher.boardRevealCount)/\(teacher.currentBoard.count)")
        XCTAssertEqual(teacher.revealedBoardLines, teacher.currentBoard)
        XCTAssertEqual(teacher.hiddenBoardLineCount, 0)

        // 离线 finishLesson() 必须接入 ScriptedLessonPolicy(mode:"recap") 并带下次课钩子 + 今晚自测
        teacher.finishLesson()
        XCTAssertTrue(teacher.caption.contains("下次课"), "离线 recap 必须含下次课钩子，实际 caption=\(teacher.caption)")
        XCTAssertTrue(
            teacher.caption.contains("今晚") && teacher.caption.contains("自测"),
            "离线 recap 必须含今晚自测题，实际 caption=\(teacher.caption)"
        )
        let recapConverged = waitUntil(timeout: 3.5) {
            !teacher.currentBoard.isEmpty && teacher.boardRevealCount == teacher.currentBoard.count
        }
        XCTAssertTrue(recapConverged, "离线 recap 诊断板书也应收敛至全行")
        XCTAssertEqual(teacher.revealedBoardLines, teacher.currentBoard)
    }

    // MARK: - 2. 内置课节点 SRS 持久化 + 非空 expectedKeywords + !startFromBeginning 保留回访

    @MainActor
    func testBuiltInCourseNodeSchedulesPersistAndReviewStepRejectsWaterWordsEvenFromMidBook() throws {
        // 2a. 验证 PersistedCourseProgress.nodeScheduleByID 编码/解码往返与旧档向后兼容
        let pastDue = Date(timeIntervalSince1970: 1_700_000_000)
        let lastReview = Date(timeIntervalSince1970: 1_699_900_000)
        let builtIn = BuiltInCourses.redisCourse()
        let targetLeaf = try XCTUnwrap(firstLeafNode(in: builtIn.knowledgeRoot))

        var nodeSchedules: [String: PersistedNodeSchedule] = [:]
        nodeSchedules[targetLeaf.id] = PersistedNodeSchedule(
            dueAt: pastDue,
            reviewStreak: 2,
            reviewIntervalDays: 6,
            lastReviewedAt: lastReview
        )
        let progress = PersistedCourseProgress(
            masteryByNodeID: [targetLeaf.id: .mastered],
            wrongQuestions: nil,
            vocabMasteredIDs: [],
            importedResources: [],
            nodeScheduleByID: nodeSchedules
        )
        let platformState = PersistedPlatformState(
            selectedCourseID: builtIn.id,
            voiceReplyMode: .autoHandsFree,
            enabledModulesByCourse: [:],
            customCourses: [],
            progressByCourse: [builtIn.id: progress]
        )
        let tmpDir = try makeTempDir("r4-srs")
        let stateFile = tmpDir.appendingPathComponent("platform-state.json")
        PlatformStateStore.save(platformState, to: stateFile)

        let reloaded = try XCTUnwrap(PlatformStateStore.load(from: stateFile))
        let restoredSchedule = try XCTUnwrap(reloaded.progressByCourse[builtIn.id]?.nodeScheduleByID?[targetLeaf.id])
        XCTAssertEqual(restoredSchedule.reviewStreak, 2)
        XCTAssertEqual(restoredSchedule.reviewIntervalDays, 6)
        XCTAssertEqual(restoredSchedule.dueAt?.timeIntervalSince1970 ?? 0, pastDue.timeIntervalSince1970, accuracy: 1.0)
        XCTAssertEqual(restoredSchedule.lastReviewedAt?.timeIntervalSince1970 ?? 0, lastReview.timeIntervalSince1970, accuracy: 1.0)

        // 旧版 PersistedCourseProgress JSON 缺少 nodeScheduleByID 时应解码为 nil 不崩
        let legacyProgressJSON = #"{"masteryByNodeID":{"root":"已掌握"},"vocabMasteredIDs":[],"importedResources":[]}"#
        let legacyDecoded = try JSONDecoder().decode(PersistedCourseProgress.self, from: Data(legacyProgressJSON.utf8))
        XCTAssertNil(legacyDecoded.nodeScheduleByID)

        // 2b. 把保存的 nodeScheduleByID 还原到全新的内置课程树，验证到期提取 + 非空 expectedKeywords
        var freshBuiltIn = BuiltInCourses.redisCourse()
        applyPersistedSchedules(reloaded.progressByCourse[builtIn.id]?.nodeScheduleByID ?? [:], to: &freshBuiltIn.knowledgeRoot)

        // 即使节点本身缺少 expectedKeywords，makeNodeReviewStep 也绝不得生成 []
        clearExpectedKeywords(onNodeID: targetLeaf.id, in: &freshBuiltIn.knowledgeRoot)
        let dueNodes = freshBuiltIn.dueKnowledgeNodes(at: Date())
        XCTAssertEqual(dueNodes.first?.id, targetLeaf.id)
        let generatedReviewStep = SpacedRepetitionScheduler.makeNodeReviewStep(from: try XCTUnwrap(dueNodes.first))
        XCTAssertFalse(generatedReviewStep.expectedKeywords.isEmpty, "到期节点回访步绝不可放空 expectedKeywords")

        // 2c. 在 Teacher 上验证 !startFromBeginning (选第2章起点) 仍优先执行节点回访且水话拒收
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        guard let idx = teacher.courses.firstIndex(where: { $0.id == builtIn.id }) else {
            return XCTFail("未找到内置课程 \(builtIn.id)")
        }
        teacher.selectCourse(at: idx)

        let ch1 = PreparedChapter(id: "ch-1", title: "第一章 · 缓存基础", sections: ["1.1 旁路缓存", "1.2 读写比例"], summary: "旁路缓存基础")
        let ch2 = PreparedChapter(id: "ch-2", title: "第二章 · 双写演进", sections: ["2.1 延迟双删", "2.2 订阅 Binlog"], summary: "延迟双删演进")
        let longMat = PreparedCourseMaterial(name: "cache-notes.md", content: "# ch1\n# ch2\n内容", chapters: [ch1, ch2])
        teacher.appendMaterial(longMat, toastText: "已加载")

        // 更新目标叶子节点至过期 dueAt，并清空 preset steps 测试重编排后回访步插入
        var preparedCourse = teacher.currentCourse
        preparedCourse.wrongQuestions = []
        applyPersistedSchedules(nodeSchedules, to: &preparedCourse.knowledgeRoot)
        clearExpectedKeywords(onNodeID: targetLeaf.id, in: &preparedCourse.knowledgeRoot)
        preparedCourse.steps = []
        teacher.currentCourse = preparedCourse

        teacher.startFromBeginning = false
        teacher.selectedChapterIndex = 1
        teacher.selectedSectionIndex = 0
        teacher.startLesson(rebuildFromMaterials: true, forceAIPrep: false)

        XCTAssertTrue(teacher.started)
        XCTAssertEqual(teacher.stepIndex, 0, "即使选择从第 2 章开讲，到期节点回访也必须在 stepIndex=0 优先完成")
        XCTAssertTrue(teacher.current.phase.hasPrefix("节点回访 · "), "实际 phase=\(teacher.current.phase)")
        XCTAssertFalse(teacher.current.expectedKeywords.isEmpty, "回访步 expectedKeywords 绝不能为 []")

        // 说水话绝不允许蒙混过关
        let beforeIndex = teacher.stepIndex
        teacher.answerText = "对的，明白了"
        teacher.submitAnswer()
        XCTAssertNotEqual(teacher.lastTurnFeedback?.kind, .correct, "到期节点回访说「对的/明白了」水话不得放行")
        XCTAssertEqual(teacher.stepIndex, beforeIndex, "未通过时不应自动放行跳步")

        // 回访完成后点击下一关应平滑跳回第 2 章所选小节
        teacher.nextStep()
        XCTAssertGreaterThanOrEqual(teacher.stepIndex, 2, "清完回访步后应恢复跳至第 2 章小节起点")
    }

    // MARK: - 3. 云端预设触发 /v1/lesson/plan + 顶层 prerequisite_chain + 全书 sections + reprepareLessonWithAI

    @MainActor
    func testCloudPresetTriggersLessonPlanWithFullBookSectionsAndTopLevelPrerequisites() throws {
        // 启动真后端到随机端口，并在 127.0.0.1:8787 挂载透明记录转发器（确保 8787 空闲）
        let realBase = try startRealBackendSubprocess()
        let captureFile = try makeTempDir("r4-cap-plan").appendingPathComponent("requests.jsonl")
        let port8787Base = try startRecordingProxy(port: 8787, forwardTo: realBase, captureFile: captureFile)
        XCTAssertEqual(port8787Base.port, 8787)

        let teacher = Teacher(persistenceEnabled: false)
        var settings = VoiceSettings()
        // 关键前置：仅配云端 llmEndpoint，agentTurnEndpoint 显式留空，验证自动路由至 8787 /v1/lesson/plan
        settings.lessonProviderMode = .remoteAgent
        settings.llmEndpoint = "https://api.openai.com/v1/chat/completions"
        settings.llmAPIKey = "sk-verifier-cloud-preset"
        settings.llmModel = "gpt-5-mini"
        settings.agentTurnEndpoint = ""
        settings.sessionToken = backendToken
        teacher.voiceSettings = settings

        var course = teacher.currentCourse
        course.steps = []
        teacher.currentCourse = course

        // 构造远超 6000 字符的多章长教材，保证第 6 章（末章）处于 6000 字符之后
        let paddingA = String(repeating: "基础旁路缓存先读再回源并写回缓存的基础说明细节。", count: 90)
        let paddingB = String(repeating: "事务隔离级别与行锁间隙锁排查案例分析详情说明。", count: 90)
        let markdown = """
        # 第1章 缓存读写基础
        ## 1.1 旁路缓存模式
        \(paddingA)

        # 第2章 并发竞态分析
        ## 2.1 先删缓存再更新
        \(paddingB)

        # 第3章 延迟双删原理
        ## 3.1 窗口等待与二次清理
        \(paddingA)

        # 第4章 Binlog 异步同步
        ## 4.1 Canal 订阅重放幂等
        \(paddingB)

        # 第5章 穿透与雪崩防护
        ## 5.1 布隆过滤器位数组
        \(paddingA)

        # 第6章 末章一致性分布式锁压测
        ## 6.1 红锁与栅栏令牌收尾验证
        末章独占关键术语：FencingToken 栅栏令牌用于防止 GC 停顿后旧锁误删新锁。
        """
        XCTAssertGreaterThan(markdown.count, 6500, "测试材料需超过 6000 字符以验证 sections 全书抽样")

        let mdFile = try makeTempDir("r4-book").appendingPathComponent("distributed-cache-book.md")
        try markdown.write(to: mdFile, atomically: true, encoding: .utf8)

        let expImport = expectation(description: "importMaterialURLs hits 8787 /v1/lesson/plan")
        teacher.importMaterialURLs([mdFile]) {
            expImport.fulfill()
        }
        wait(for: [expImport], timeout: 12.0)

        XCTAssertGreaterThanOrEqual(teacher.currentCourse.steps.count, 2)
        XCTAssertEqual(teacher.lessonPlanBadge, "AI 备课 · 规则降级")

        // 验证至少有一个步骤带上了后端顶层 prerequisite_chain 的真实 label/why_needed 与 node_id
        let stepsAfterImport = teacher.currentCourse.steps
        XCTAssertTrue(
            stepsAfterImport.allSatisfy { !$0.prerequisiteTitle.isEmpty && $0.prerequisiteTitle != "前置脉络" },
            "mapPlanSteps 应从顶层 prerequisite_chain 填入具体前置标题，实际=\(stepsAfterImport.map(\.prerequisiteTitle))"
        )
        XCTAssertTrue(
            stepsAfterImport.allSatisfy { !($0.linkedNodeID ?? "").isEmpty },
            "mapPlanSteps 应填充 linkedNodeID"
        )
        XCTAssertTrue(
            stepsAfterImport.contains { $0.prerequisiteSpeech.contains("缺了") || $0.prerequisiteSpeech.contains("没有这层定义") || $0.prerequisiteSpeech.contains("掌握") },
            "mapPlanSteps 应映射 topPrerequisites[].why_needed，实际=\(stepsAfterImport.map(\.prerequisiteSpeech))"
        )

        // 清空 steps 后再调用 reprepareLessonWithAI()，验证也能触发 8787 /v1/lesson/plan
        var cleared = teacher.currentCourse
        cleared.steps = []
        teacher.currentCourse = cleared
        teacher.reprepareLessonWithAI()

        let repDone = waitUntil(timeout: 12.0) {
            !teacher.isThinking && !teacher.currentCourse.steps.isEmpty
        }
        XCTAssertTrue(repDone, "reprepareLessonWithAI 应完成异步请求 /v1/lesson/plan 并刷新步骤")
        XCTAssertEqual(teacher.lessonPlanBadge, "AI 备课 · 规则降级")

        // 核验抓包记录：importMaterialURLs 与 reprepareLessonWithAI 均打向 POST /v1/lesson/plan，且 sections 含末章
        let captured = try readCapturedRequests(at: captureFile).filter { $0.path == "/v1/lesson/plan" }
        XCTAssertGreaterThanOrEqual(captured.count, 2, "importMaterialURLs 与 reprepareLessonWithAI 均需调用 /v1/lesson/plan，实际次数=\(captured.count)")
        for record in captured {
            let sections = record.body["sections"] as? [[String: Any]] ?? []
            let titles = sections.compactMap { $0["title"] as? String }
            let joinedExcerpts = sections.compactMap { $0["excerpt"] as? String }.joined(separator: "\n")
            XCTAssertFalse(sections.isEmpty, "应发送结构化 sections 数组")
            XCTAssertTrue(
                titles.contains { $0.contains("6.1") || $0.contains("末章") } || joinedExcerpts.contains("FencingToken"),
                "sections 必须突破 6000 字截断并包含末章内容，实际 titles=\(titles)"
            )
        }
    }

    // MARK: - 4. error_gene 实传与后端反例追问注入

    @MainActor
    func testRemoteAgentSendsErrorGeneAndBackendInjectsCounterexampleAboveTwo() throws {
        let realBase = try startRealBackendSubprocess()
        let captureFile = try makeTempDir("r4-cap-gene").appendingPathComponent("requests.jsonl")
        let port = Int.random(in: 25000...27999)
        let proxyBase = try startRecordingProxy(port: port, forwardTo: realBase, captureFile: captureFile)

        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        // 先在离线脚本模式下累计 2 次 causal_reversal 错因基因
        let step = LessonStep(
            id: 0,
            phase: "缓存穿透防线",
            speech: "当大量查询不存在的 key 时，为什么会冲击数据库？",
            analogySpeech: "就像门卫名单查无此人却次次放进大楼。",
            prerequisiteTitle: "缓存未命中路径",
            prerequisiteSpeech: "先确认缓存查不到时会直接回源。",
            caption: "双写与穿透",
            board: ["关键概念：回源数据库", "目标：解释穿透危害"],
            mode: "ask",
            expectedKeywords: ["数据库"],
            sampleVoiceAnswers: ["不存在的 key 会直接打到数据库"],
            rightResponse: "抓得很准。",
            wrongResponse: "再想一下回源条件。"
        )
        var course = teacher.currentCourse
        course.steps = [step]
        teacher.currentCourse = course
        teacher.stepIndex = 0
        teacher.started = true

        teacher.answerText = "缓存穿透绝对不会打到数据库"
        teacher.submitAnswer()
        teacher.answerText = "缓存穿透不会打到数据库"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.errorGeneByCourse[teacher.currentCourse.id]?["causal_reversal"], 2)

        // 切至远端网关模式，验证发包携带 error_gene 且后端注入反例追问 + 板书错因预警
        var settings = teacher.voiceSettings
        settings.lessonProviderMode = .remoteAgent
        settings.providerTrack = "system_instant"
        settings.agentTurnEndpoint = proxyBase.appendingPathComponent("v1/lesson/turn").absoluteString
        settings.sessionToken = backendToken
        teacher.voiceSettings = settings

        teacher.answerText = "我还是觉得跟网络带宽有关"
        teacher.submitAnswer()

        let settled = waitUntil(timeout: 8.0) {
            !teacher.isThinking && teacher.sessionMessages.last?.role == "tutor" && teacher.currentBoard.contains { $0.contains("错因预警") }
        }
        XCTAssertTrue(settled, "后端应消费 error_gene 并在回复与板书注入错因预警/反例追问，当前 board=\(teacher.currentBoard), spoken=\(teacher.spokenText)")
        XCTAssertTrue(
            teacher.spokenText.contains("反例") || teacher.spokenText.contains("因果反转") || teacher.spokenText.contains("踩"),
            "后端回复应点明易混错因并要求举反例，实际 spokenText=\(teacher.spokenText)"
        )

        let capturedTurns = try readCapturedRequests(at: captureFile).filter { $0.path == "/v1/lesson/turn" }
        let lastBody = try XCTUnwrap(capturedTurns.last?.body)
        let sentGene = try XCTUnwrap(lastBody["error_gene"] as? [String: Int])
        XCTAssertEqual(sentGene["causal_reversal"], 2, "RemoteAgentLessonPolicy 发包必须携带 error_gene，实际=\(sentGene)")

        // 4b. 直连 Cloud Gateway Prompt 也必须注入 errorGene 预警说明
        var gwContext = LessonContext(
            courseID: course.id,
            courseName: course.name,
            subjectCategory: course.category.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "我觉得和带宽有关",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: true,
            dialogueHistory: [],
            attemptCount: 1,
            masterySummary: "",
            materialExcerpt: "",
            mode: "ask",
            boardLines: []
        )
        gwContext.errorGene = ["causal_reversal": 2]
        let gwURL = try XCTUnwrap(URL(string: "https://api.openai.com/v1/chat/completions"))
        var gwSettings = VoiceSettings()
        gwSettings.llmEndpoint = gwURL.absoluteString
        gwSettings.llmModel = "gpt-5-mini"
        let gwReq = RemoteAgentLessonPolicy.makeGatewayURLRequest(
            url: gwURL,
            context: gwContext,
            settings: gwSettings,
            apiKey: "sk-test",
            stream: false
        )
        let gwBody = try XCTUnwrap(gwReq.request.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let serializedPrompt = String(data: try JSONSerialization.data(withJSONObject: gwBody), encoding: .utf8) ?? ""
        XCTAssertTrue(serializedPrompt.contains("因果反转"), "直连 Gateway 系统 Prompt 应注入 errorGene，实际=\(serializedPrompt)")
        XCTAssertTrue(gwReq.userPrompt.contains("causal_reversal×2"), "直连 Gateway User Prompt 应附带高频错因基因")
    }

    // MARK: - 5. 纯图像 PDF 真跑 Apple Vision 离线 OCR

    func testMaterialKnowledgeParserRunsAppleVisionOCROnImageOnlyPDF() throws {
        let tmpDir = try makeTempDir("r4-ocr-vision")
        let pdfURL = tmpDir.appendingPathComponent("vision-rendered-scan.pdf")

        // 用 CGContext 绘图字形转纯栅格 PDFPage(image:) —— 确保 PDF 没有任何可选中文本层
        let width = 1600
        let height = 900
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let lines = [
            "Redis Cache Consistency 2026",
            "Delayed Double Delete & Bloom Filter",
            "缓存一致性与布隆过滤器"
        ]
        let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 52, nil)
        for (i, text) in lines.enumerated() {
            let attr = NSAttributedString(
                string: text,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black
                ]
            )
            let ctLine = CTLineCreateWithAttributedString(attr)
            ctx.textPosition = CGPoint(x: 80, y: CGFloat(660 - i * 160))
            CTLineDraw(ctLine, ctx)
        }

        let image = try XCTUnwrap(ctx.makeImage())
        let nsImage = NSImage(cgImage: image, size: NSSize(width: width, height: height))
        let imagePage = try XCTUnwrap(PDFPage(image: nsImage))
        let doc = PDFDocument()
        doc.insert(imagePage, at: 0)
        XCTAssertTrue(doc.write(to: pdfURL))

        // 确认该 PDF 确实无文本层
        let verifyDoc = try XCTUnwrap(PDFDocument(url: pdfURL))
        XCTAssertEqual(verifyDoc.pageCount, 1)
        let nativeText = (verifyDoc.page(at: 0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(nativeText.isEmpty, "前置要求无文本层纯图像 PDF，实际读出：\(nativeText)")

        // 运行离线 Vision OCR 提取
        let extraction = MaterialKnowledgeParser.extract(from: pdfURL)
        XCTAssertTrue(extraction.ocrApplied, "纯图像有文字 PDF 应触发 Vision OCR (ocrApplied=true)")
        XCTAssertEqual(extraction.ocrPageCount, 1)
        XCTAssertFalse(extraction.needsOCR, "已通过离线 OCR 提字后 needsOCR 应置 false")
        let lower = extraction.text.lowercased()
        XCTAssertTrue(
            lower.contains("redis") || lower.contains("cache") || extraction.text.contains("缓存") || extraction.text.contains("布隆"),
            "Vision OCR 应识别出图像中关键文本，实际文本=\(extraction.text)"
        )
    }

    // MARK: - 6. R5 真实演算沙盒分叉 + Barge-in 无重复拼接与外部音源 RMS 门限抬升

    func testVerificationSandboxDynamicBranchesAndBargeInPrefixCarryover() {
        // 6a. .coding 并发双写预测分叉：不同策略必须给出截然不同的时间线与一致性结论
        let dirtyFirstResult = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "Redis 双写一致性",
            topic: "并发读写时序",
            expectedKeywords: ["延迟双删"],
            prediction: "先删缓存再改库就能保证永远不脏读"
        )
        let doubleDeleteResult = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "Redis 双写一致性",
            topic: "并发读写时序",
            expectedKeywords: ["延迟双删"],
            prediction: "采用延迟双删清除并发回填旧值"
        )
        XCTAssertNotEqual(dirtyFirstResult.traceLines, doubleDeleteResult.traceLines)
        XCTAssertTrue(dirtyFirstResult.traceLines.joined(separator: "\n").contains("把旧值 100 写回缓存"))
        XCTAssertEqual(dirtyFirstResult.predictionMatched, false)
        XCTAssertTrue(doubleDeleteResult.traceLines.joined(separator: "\n").contains("二次 DEL"))
        XCTAssertEqual(doubleDeleteResult.predictionMatched, true)

        // 6b. .music 通用和弦十二平均律计算：G 属七 vs D 小三和弦频点不同且吻合和声公式
        let g7 = VerificationSandboxEngine.run(
            category: .music,
            courseName: "和声与曲式",
            topic: "属七和弦解决张力",
            expectedKeywords: [],
            prediction: "G7 属七和弦有强烈向主和弦解决的冲动"
        )
        let dm = VerificationSandboxEngine.run(
            category: .music,
            courseName: "和声与曲式",
            topic: "D小三和弦色彩",
            expectedKeywords: [],
            prediction: "Dm 小三和弦听感忧郁柔和"
        )
        XCTAssertEqual(g7.chordFrequencies?.count, 4)
        XCTAssertEqual(dm.chordFrequencies?.count, 3)
        XCTAssertNotEqual(g7.chordFrequencies, dm.chordFrequencies)
        XCTAssertEqual(g7.predictionMatched, true)
        XCTAssertEqual(dm.predictionMatched, true)

        // 6c. .humanities 三段论校验与 .english 复杂句连词分支
        let lawMissing = VerificationSandboxEngine.run(
            category: .humanities,
            courseName: "民法典善意取得",
            topic: "构成要件校验",
            expectedKeywords: ["善意", "合理价格", "交付"],
            prediction: "没有善意，也未支付合理价格，不能成立善意取得"
        )
        let lawFull = VerificationSandboxEngine.run(
            category: .humanities,
            courseName: "民法典善意取得",
            topic: "构成要件校验",
            expectedKeywords: ["善意", "合理价格", "交付"],
            prediction: "善意受让人以合理价格受让并完成交付，成立善意取得"
        )
        XCTAssertNotEqual(lawMissing.traceLines, lawFull.traceLines)
        XCTAssertEqual(lawMissing.predictionMatched, false)
        XCTAssertEqual(lawFull.predictionMatched, true)

        let engContrast = VerificationSandboxEngine.run(
            category: .english,
            courseName: "外刊长难句",
            topic: "让步转折句法",
            expectedKeywords: [],
            prediction: "whereas 引导前后对比，主句重心落在后半句"
        )
        XCTAssertTrue(engContrast.traceLines.joined(separator: "\n").contains("whereas"))

        // 6d. SpeechInputManager Barge-in 无重复拼接 & 外部音源 RMS 门限抬升
        let manager = SpeechInputManager()
        manager.configureBargeIn(usesExternalPlaybackSource: false)
        XCTAssertFalse(manager.currentBargeInConfig.playbackUsesExternalAudioSource)
        XCTAssertEqual(manager.currentBargeInConfig.rmsThreshold, SpeechInputManager.bargeInRMSThreshold, accuracy: 0.0001)

        manager.configureBargeIn(usesExternalPlaybackSource: true)
        XCTAssertTrue(manager.currentBargeInConfig.playbackUsesExternalAudioSource)
        XCTAssertGreaterThan(
            manager.currentBargeInConfig.rmsThreshold,
            SpeechInputManager.bargeInRMSThreshold,
            "使用 AVSpeechSynthesizer/非 VPIO 外部音源时必须抬高 RMS 门槛"
        )
        XCTAssertEqual(manager.currentBargeInConfig.rmsThreshold, SpeechInputManager.bargeInExternalPlaybackRMSThreshold, accuracy: 0.0001)

        // 验证无重复重叠合并 & 前缀 TTL 消费
        XCTAssertEqual(
            SpeechInputManager.mergeBargeInPrefix("等等我觉得是因为", recognized: "我觉得是因为并发覆盖"),
            "等等我觉得是因为并发覆盖"
        )
        XCTAssertEqual(
            SpeechInputManager.mergeBargeInPrefix("等等我觉得", recognized: "等等我觉得是因为并发覆盖"),
            "等等我觉得是因为并发覆盖"
        )
        manager.armBargeInPrefix("等等我想问一下", validFor: 3.0)
        XCTAssertEqual(manager.lastBargeInUtterance, "等等我想问一下")
        XCTAssertEqual(manager.consumePendingBargeInPrefix(), "等等我想问一下")
        XCTAssertEqual(manager.consumePendingBargeInPrefix(), "")
    }

    @MainActor
    func testTeacherBargeInByVoicePreservesSubstantivePrefixAndClearsPureStopKeyword() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceReplyMode = .pushToTalk

        // 模拟热麦先 arm 了纯停顿打断词，bargeInByVoice("等等") 必须清空 pending 前缀（不能留到下一轮）
        teacher.speechInput.armBargeInPrefix("等等", validFor: 3.0)
        teacher.bargeInByVoice(utterance: "等等")
        XCTAssertEqual(teacher.speechInput.consumePendingBargeInPrefix(), "", "纯打断停顿词必须被 clearBargeInPrefix 清空，避免污染后续回答")

        // 携带实质想法的打断应保留为下一轮前缀并同步回显到 answerText
        teacher.bargeInByVoice(utterance: "等等我觉得是因为并发覆盖")
        XCTAssertEqual(teacher.answerText, "等等我觉得是因为并发覆盖")
        XCTAssertEqual(teacher.speechInput.consumePendingBargeInPrefix(), "等等我觉得是因为并发覆盖")
    }

    // MARK: - Helpers

    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func firstLeafNode(in root: KnowledgeNode) -> KnowledgeNode? {
        if root.children.isEmpty { return root }
        for child in root.children {
            if let leaf = firstLeafNode(in: child) { return leaf }
        }
        return nil
    }

    private func applyPersistedSchedules(_ map: [String: PersistedNodeSchedule], to node: inout KnowledgeNode) {
        if let saved = map[node.id] {
            node.dueAt = saved.dueAt
            node.reviewStreak = saved.reviewStreak
            node.reviewIntervalDays = max(1, saved.reviewIntervalDays)
        }
        for i in node.children.indices {
            applyPersistedSchedules(map, to: &node.children[i])
        }
    }

    private func clearExpectedKeywords(onNodeID id: String, in node: inout KnowledgeNode) {
        if node.id == id {
            node.expectedKeywords = []
            return
        }
        for i in node.children.indices {
            clearExpectedKeywords(onNodeID: id, in: &node.children[i])
        }
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval, predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return predicate()
    }

    private func startRealBackendSubprocess() throws -> URL {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = repoRoot.appendingPathComponent("TutorBackend/server.py")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else {
            throw XCTSkip("python3 或 server.py 不可用")
        }

        let stateDir = try makeTempDir("r4-backend-state")
        for _ in 0..<6 {
            let port = Int.random(in: 22000...24999)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [script.path]
            var env = ProcessInfo.processInfo.environment
            env["TUTOR_PORT"] = String(port)
            env["TUTOR_HOST"] = "127.0.0.1"
            env["TUTOR_SESSION_TOKEN"] = backendToken
            env["TUTOR_STATE_DIR"] = stateDir.path
            env.removeValue(forKey: "GLM_API_KEY")
            env.removeValue(forKey: "OPENAI_API_KEY")
            proc.environment = env
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            try proc.run()
            let base = URL(string: "http://127.0.0.1:\(port)")!
            if waitForHealth(base) {
                childProcesses.append(proc)
                return base
            }
            proc.terminate()
            proc.waitUntilExit()
        }
        throw XCTSkip("无法在临时端口启动 server.py")
    }

    private func startRecordingProxy(port: Int, forwardTo target: URL, captureFile: URL) throws -> URL {
        let proxyScript = """
        import http.server, json, os, socketserver, sys, urllib.request, urllib.error

        LISTEN_PORT = int(sys.argv[1])
        TARGET = sys.argv[2].rstrip("/")
        CAPTURE = sys.argv[3]

        class ProxyHandler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def log_message(self, fmt, *args):
                pass
            def _proxy(self, method):
                length = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(length) if length > 0 else b""
                if method == "POST":
                    try:
                        parsed = json.loads(body.decode("utf-8"))
                    except Exception:
                        parsed = {}
                    with open(CAPTURE, "a", encoding="utf-8") as fh:
                        fh.write(json.dumps({"path": self.path, "body": parsed}, ensure_ascii=False) + "\\n")
                headers = {}
                for k in ("Content-Type", "Authorization", "Accept"):
                    if self.headers.get(k):
                        headers[k] = self.headers.get(k)
                req = urllib.request.Request(TARGET + self.path, data=(body if method == "POST" else None), headers=headers, method=method)
                try:
                    with urllib.request.urlopen(req, timeout=20) as resp:
                        raw = resp.read()
                        self.send_response(resp.status)
                        ct = resp.headers.get("Content-Type") or "application/json"
                        self.send_header("Content-Type", ct)
                        self.send_header("Content-Length", str(len(raw)))
                        self.end_headers()
                        self.wfile.write(raw)
                except urllib.error.HTTPError as err:
                    raw = err.read()
                    self.send_response(err.code)
                    self.send_header("Content-Type", err.headers.get("Content-Type") or "application/json")
                    self.send_header("Content-Length", str(len(raw)))
                    self.end_headers()
                    self.wfile.write(raw)
            def do_GET(self):
                self._proxy("GET")
            def do_POST(self):
                self._proxy("POST")

        class ReusableTCP(socketserver.ThreadingMixIn, http.server.HTTPServer):
            allow_reuse_address = True
            daemon_threads = True

        with ReusableTCP(("127.0.0.1", LISTEN_PORT), ProxyHandler) as httpd:
            httpd.serve_forever()
        """
        let dir = try makeTempDir("r4-proxy")
        let scriptURL = dir.appendingPathComponent("proxy.py")
        try proxyScript.write(to: scriptURL, atomically: true, encoding: .utf8)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [scriptURL.path, String(port), target.absoluteString, captureFile.path]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try proc.run()

        let base = URL(string: "http://127.0.0.1:\(port)")!
        guard waitForHealth(base) else {
            proc.terminate()
            proc.waitUntilExit()
            throw XCTSkip("端口 \(port) 不可用，跳过录音代理测试")
        }
        childProcesses.append(proc)
        return base
    }

    private func waitForHealth(_ base: URL) -> Bool {
        let deadline = Date().addingTimeInterval(8.0)
        while Date() < deadline {
            var ok = false
            let exp = expectation(description: "health")
            var req = URLRequest(url: base.appendingPathComponent("health"))
            req.timeoutInterval = 1.5
            URLSession.shared.dataTask(with: req) { _, resp, _ in
                ok = (resp as? HTTPURLResponse)?.statusCode == 200
                exp.fulfill()
            }.resume()
            wait(for: [exp], timeout: 2.5)
            if ok { return true }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return false
    }

    private struct CapturedRequest {
        let path: String
        let body: [String: Any]
    }

    private func readCapturedRequests(at url: URL) throws -> [CapturedRequest] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let raw = try String(contentsOf: url, encoding: .utf8)
        return raw.split(separator: "\n").compactMap { line in
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let path = obj["path"] as? String,
                  let body = obj["body"] as? [String: Any] else {
                return nil
            }
            return CapturedRequest(path: path, body: body)
        }
    }
}
