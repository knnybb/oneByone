import XCTest
import CoreText
import PDFKit
@testable import TutorVoiceKit

/// Round 3 / Phase 3 独立门禁：
/// 1) 板书揭示节奏（首个 delta -> 1 行；不得早于语音；完成 -> visibleLineCount；revealPlan 消费）
/// 2) 节点 SRS（updateNodeMastery -> scheduleNode 写回 dueAt；节点到期生成回访步骤）
/// 3) 跨课记忆持久化（dialogueByCourse / errorGeneByCourse 往返与旧档兼容；apply 累计 errorType；syncUp/syncDown + 409 冲突）
/// 4) 端到端备课链路（importMaterialURLs -> needsOCR 扫描件保护 / POST /v1/lesson/plan -> 规则降级徽标 & LessonStep -> startLesson 保留使用）
/// 5) 打包断言（build.sh 把 server.py & pedagogy.py 随 .app 打包且可 py_compile）
/// 6) Guardian 脚本侧双词 dump 对称拦截
/// 7) recap 走远端（Teacher.finishLesson 连真实 8787 后端 R7 收尾）
/// 8) AEC / Barge-in 纯门控函数
final class Round3GateTests: XCTestCase {
    private var backendProcess: Process?
    private var backendBaseURL: URL?
    private var tempStateDir: URL?
    private let backendToken = "verifier-r3-token"

    override func tearDown() {
        backendProcess?.terminate()
        backendProcess?.waitUntilExit()
        backendProcess = nil
        backendBaseURL = nil
        if let dir = tempStateDir {
            try? FileManager.default.removeItem(at: dir)
            tempStateDir = nil
        }
        super.tearDown()
    }

    // MARK: - 1. 板书同帧与 revealPlan 节奏（绝不早于语音，首个 delta 后 == 1）

    @MainActor
    func testRevealPlanCadenceAndNoOffByOne() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        // Contract v3: revealIndex = 已揭示行数（1 = 只见第 1 行，不得再有 +1 错位）
        teacher.publishBoard(
            lines: ["行1", "行2", "行3", "行4"],
            revealIndex: 1,
            highlight: [1],
            strike: [3],
            emphasis: ["核心"],
            scheduleReveal: false
        )
        XCTAssertEqual(teacher.boardRevealCount, 1, "revealIndex=1 必须精确揭示 1 行（禁止 +1）")
        XCTAssertEqual(teacher.revealedBoardLines, ["行1"])
        XCTAssertEqual(teacher.hiddenBoardLineCount, 3)

        // 消费 revealPlan 序列
        teacher.registerRevealPlan([1, 2, 4], totalLines: 4)
        teacher.advanceBoardRevealAlongPlan()
        XCTAssertEqual(teacher.boardRevealCount, 1)
        teacher.advanceBoardRevealAlongPlan()
        XCTAssertEqual(teacher.boardRevealCount, 2)
        teacher.advanceBoardRevealAlongPlan()
        XCTAssertEqual(teacher.boardRevealCount, 4, "revealPlan 末尾目标应被完整消费")
    }

    @MainActor
    func testOpeningStreamingNeverLeadsVoiceAndRevealsLineOneOnFirstDelta() throws {
        guard let base = try startRealBackend() else {
            throw XCTSkip("python3 或 server.py 不可用")
        }

        let teacher = Teacher(persistenceEnabled: false)
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent
        settings.providerTrack = "system_instant"
        settings.agentTurnEndpoint = base.appendingPathComponent("v1/lesson/turn").absoluteString
        settings.sessionToken = backendToken
        teacher.voiceSettings = settings

        let step = LessonStep(
            id: 0,
            phase: "双写一致性",
            speech: "先更新数据库再删除缓存，避免脏数据覆盖。",
            analogySpeech: "就像先改账本再撕旧价签。",
            prerequisiteTitle: "旁路缓存",
            prerequisiteSpeech: "读未命中时回源数据库。",
            caption: "核心原理",
            board: ["板书第1行", "板书第2行", "板书第3行", "板书第4行"],
            mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: ["幂等且写多读少"],
            rightResponse: "对。",
            wrongResponse: "再想。"
        )
        var course = teacher.currentCourse
        course.steps = [step]
        teacher.currentCourse = course
        teacher.stepIndex = 0
        teacher.started = true

        // 开讲前显示的是准备台引导，不得提前剧透本步板书内容
        XCTAssertFalse(teacher.currentBoard.contains("板书第1行"))

        teacher.showStep()
        // 刚发出请求（未收任何语音 delta 前），showStep 会清空旧板书，不得抢先剧透
        XCTAssertEqual(teacher.boardRevealCount, 0, "未收到首个语音 delta 前不得抢先写板书")
        XCTAssertTrue(teacher.currentBoard.isEmpty, "开讲首句未到前当前黑板应清空等待")

        // 等待首个语音分句到达
        let firstVoiceArrived = waitUntil(timeout: 8) { !teacher.spokenText.isEmpty && teacher.boardRevealCount >= 1 }
        XCTAssertTrue(firstVoiceArrived, "流式开讲应在首个分句到达后同步揭示首行板书")

        // 等 SSE 结束与 0.22s 逐行定时器收敛
        let settled = waitUntil(timeout: 8) {
            !teacher.isThinking && teacher.boardRevealCount >= 3 && !teacher.sessionMessages.isEmpty
        }
        XCTAssertTrue(settled, "讲完后板书应收敛到后端下发的 visibleLineCount (>=3)，当前 \(teacher.boardRevealCount)")
        XCTAssertEqual(teacher.sessionMessages.last?.role, "tutor")
    }

    func testScriptedExplainTurnEmitsContractV3RevealPlan() {
        let step = LessonStep(
            id: 0, phase: "讲解", speech: "一句话讲解。", analogySpeech: "",
            prerequisiteTitle: "", prerequisiteSpeech: "", caption: "",
            board: ["L1", "L2", "L3"], mode: "speak",
            expectedKeywords: ["幂等"], sampleVoiceAnswers: [], rightResponse: "", wrongResponse: ""
        )
        let ctx = LessonContext(
            courseID: "redis", courseName: "Redis", subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0, stepCount: 2, step: step, visualLines: [],
            studentAnswer: "", customQuiz: nil, dueWrongQuestionID: nil,
            useDynamicLLM: false, mode: "explain"
        )
        let turn = TutorRuntime.scripted().explain(context: ctx, tts: TTSDirectives.from(VoiceSettings())).turn
        let count = turn.board?.lines.count ?? 0
        XCTAssertGreaterThan(count, 1)
        XCTAssertEqual(turn.revealPlan, Array(1...count), "脚本 explainTurn 的 revealPlan 必须是 1...N 已揭示行数序列")
    }

    // MARK: - 2. 节点 SRS 真实写回与到期回访步骤生成

    @MainActor
    func testUpdateNodeMasterySchedulesDueDateAndSurfacesDueReviewStep() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        // 找第一个叶子节点，点亮后必须真实调用 scheduleNode 写回 dueAt
        guard let leaf = firstLeafNode(in: teacher.currentCourse.knowledgeRoot) else {
            return XCTFail("Expected a leaf node in built-in course")
        }
        XCTAssertNil(leaf.dueAt)

        teacher.updateNodeMastery(nodeID: leaf.id, to: .mastered)
        let scheduled = teacher.findNode(id: leaf.id, in: teacher.currentCourse.knowledgeRoot)
        XCTAssertEqual(scheduled?.mastery, .mastered)
        XCTAssertNotNil(scheduled?.dueAt, "updateNodeMastery 点亮后必须调用 scheduleNode 写回 dueAt")
        XCTAssertEqual(scheduled?.reviewStreak, 1)
        XCTAssertGreaterThan(scheduled?.dueAt ?? .distantPast, Date())

        // 模拟该节点已到期：startLesson 必须自动插回一条「节点回访 · <title>」步骤
        var updated = teacher.currentCourse
        setDueDate(Date().addingTimeInterval(-120), onNodeID: leaf.id, in: &updated.knowledgeRoot)
        updated.wrongQuestions = []
        teacher.currentCourse = updated

        XCTAssertTrue(teacher.dueKnowledgeNodes.contains { $0.id == leaf.id })
        teacher.startLesson(rebuildFromMaterials: false)
        XCTAssertTrue(
            teacher.currentSteps.contains { $0.phase == "节点回访 · \(leaf.title)" && $0.linkedNodeID == leaf.id },
            "到期的知识点必须生成「节点回访」步骤进入课堂"
        )
    }

    // MARK: - 3. 跨课记忆持久化（dialogueByCourse / errorGeneByCourse / stateSync）

    func testPersistedPlatformStateRoundTripAndLegacyCompatibility() throws {
        // 旧版 JSON（无 dialogueByCourse / errorGeneByCourse / stateSyncVersion）必须无痛解码
        let legacyJSON = """
        {
          "selectedCourseID": "redis-consistency",
          "voiceReplyMode": "自动开麦 · 停顿提交",
          "enabledModulesByCourse": {},
          "customCourses": []
        }
        """
        let legacy = try JSONDecoder().decode(PersistedPlatformState.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(legacy.dialogueByCourse.isEmpty)
        XCTAssertTrue(legacy.errorGeneByCourse.isEmpty)
        XCTAssertEqual(legacy.stateSyncVersion, 0)

        // 新字段往返 + 30 轮截断 + 错因累加
        var state = PersistedPlatformState(
            selectedCourseID: "redis-consistency",
            voiceReplyMode: .autoHandsFree,
            enabledModulesByCourse: [:],
            customCourses: []
        )
        for i in 1...35 {
            state.recordTranscript(courseID: "redis-consistency", role: i % 2 == 0 ? "tutor" : "student", content: "第\(i)轮")
        }
        state.recordErrorType(courseID: "redis-consistency", errorType: "causal_reversal")
        state.recordErrorType(courseID: "redis-consistency", errorType: "causal_reversal")
        state.recordErrorType(courseID: "redis-consistency", errorType: "partial_omission")
        state.stateSyncVersion = 4

        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("r3-state-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpFile) }
        PlatformStateStore.save(state, to: tmpFile)

        let loaded = try XCTUnwrap(PlatformStateStore.load(from: tmpFile))
        let transcripts = loaded.dialogueByCourse["redis-consistency"] ?? []
        XCTAssertEqual(transcripts.count, 30, "dialogueByCourse 必须截断到最近 30 轮")
        XCTAssertEqual(transcripts.first?.content, "第6轮")
        XCTAssertEqual(transcripts.last?.content, "第35轮")
        XCTAssertEqual(loaded.errorGeneByCourse["redis-consistency"]?["causal_reversal"], 2)
        XCTAssertEqual(loaded.errorGeneByCourse["redis-consistency"]?["partial_omission"], 1)
        XCTAssertEqual(loaded.stateSyncVersion, 4)
    }

    @MainActor
    func testTeacherApplyAccumulatesErrorGeneAndCapsDialogueAtThirty() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        for i in 1...34 {
            teacher.recordDialogue(role: "student", content: "记录\(i)")
        }
        XCTAssertEqual(teacher.dialogueByCourse[teacher.currentCourse.id]?.count, 30)

        teacher.customQuestionPrompt = "缓存穿透为什么容易把压力打到数据库？"
        teacher.customExpectedKeywords = ["数据库"]
        teacher.answerText = "缓存穿透绝对不会打到数据库"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.errorGeneByCourse[teacher.currentCourse.id]?["causal_reversal"], 1)
        XCTAssertEqual(teacher.dialogueByCourse[teacher.currentCourse.id]?.count, 30)

        teacher.answerText = "缓存穿透不会打到数据库"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.errorGeneByCourse[teacher.currentCourse.id]?["causal_reversal"], 2)
        XCTAssertEqual(teacher.dialogueByCourse[teacher.currentCourse.id]?.count, 30)
    }

    func testStateSyncUpDownAnd409ConflictAgainstLiveBackend() throws {
        guard let base = try startRealBackend() else {
            throw XCTSkip("python3 或 server.py 不可用")
        }
        let endpoint = base.appendingPathComponent("v1/state/sync")
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("r3-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let fileA = tmpDir.appendingPathComponent("a.json")
        let fileB = tmpDir.appendingPathComponent("b.json")

        var stateA = PersistedPlatformState(
            selectedCourseID: "redis-consistency",
            voiceReplyMode: .autoHandsFree,
            enabledModulesByCourse: [:],
            customCourses: []
        )
        stateA.recordTranscript(courseID: "redis-consistency", role: "student", content: "设备A同步")
        stateA.recordErrorType(courseID: "redis-consistency", errorType: "partial_omission")

        let expUp = expectation(description: "syncUp A")
        var upOutcome: PlatformStateSyncOutcome?
        PlatformStateStore.syncUp(stateA, endpoint: endpoint, token: backendToken, userID: "r3_user", stateFileURL: fileA) {
            upOutcome = $0
            expUp.fulfill()
        }
        wait(for: [expUp], timeout: 10)
        XCTAssertEqual(upOutcome, .created(version: 1))

        // 另一设备 B 用过期的 stateSyncVersion=0 去 syncUp → 触发 409 → 服务端胜出并回写本地
        var staleB = PersistedPlatformState(
            selectedCourseID: "english-roots",
            voiceReplyMode: .pushToTalk,
            enabledModulesByCourse: [:],
            customCourses: []
        )
        staleB.stateSyncVersion = 0
        let expConflict = expectation(description: "syncUp 409 B")
        var conflictOutcome: PlatformStateSyncOutcome?
        PlatformStateStore.syncUp(staleB, endpoint: endpoint, token: backendToken, userID: "r3_user", stateFileURL: fileB) {
            conflictOutcome = $0
            expConflict.fulfill()
        }
        wait(for: [expConflict], timeout: 10)
        XCTAssertEqual(conflictOutcome, .conflictResolved(version: 1))

        let adoptedB = try XCTUnwrap(PlatformStateStore.load(from: fileB))
        XCTAssertEqual(adoptedB.selectedCourseID, "redis-consistency")
        XCTAssertEqual(adoptedB.dialogueByCourse["redis-consistency"]?.first?.content, "设备A同步")
        XCTAssertEqual(adoptedB.errorGeneByCourse["redis-consistency"]?["partial_omission"], 1)
    }

    // MARK: - 5. build.sh 打包断言（后端随 .app 打包且可 py_compile）

    func testBuildScriptBundlesCompilableTutorBackendIntoAppResources() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // TutorVoiceKitTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // TutorVoiceNative
            .deletingLastPathComponent()   // work
            .deletingLastPathComponent()   // repo root
        let buildScript = repoRoot.appendingPathComponent("work/TutorVoiceNative/build.sh")
        let scriptText = try String(contentsOf: buildScript, encoding: .utf8)
        XCTAssertTrue(scriptText.contains("TutorBackend") && scriptText.contains("server.py") && scriptText.contains("pedagogy.py"),
                      "build.sh 必须负责拷贝后端脚本到 .app Resources")

        let appBundle = repoRoot.appendingPathComponent("outputs/同桌老师原生版.app")
        let resourcesDir = appBundle.appendingPathComponent("Contents/Resources")
        let bundledServer = resourcesDir.appendingPathComponent("TutorBackend/server.py")
        let bundledPedagogy = resourcesDir.appendingPathComponent("TutorBackend/pedagogy.py")

        XCTAssertTrue(FileManager.default.fileExists(atPath: bundledServer.path),
                      "打包产物缺少 Contents/Resources/TutorBackend/server.py")
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundledPedagogy.path),
                      "打包产物缺少 Contents/Resources/TutorBackend/pedagogy.py")

        // 验证 TutorBackendServer.discoverBackendScript 在脱离仓库目录时也能靠 bundleResourceURL 找到随包后端
        let discovered = TutorBackendServer.discoverBackendScript(
            bundleResourceURL: resourcesDir,
            bundleURL: URL(fileURLWithPath: "/Applications/同桌老师原生版.app"),
            environment: [:]
        )
        XCTAssertEqual(discovered?.standardizedFileURL.path, bundledServer.standardizedFileURL.path)

        // 用 python3 -m py_compile 验证随包脚本无语法/导入错误
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = ["-m", "py_compile", bundledServer.path, bundledPedagogy.path]
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0, "随包 TutorBackend 脚本 py_compile 失败")
    }

    // MARK: - 6. Guardian 脚本侧双词 dump 对称拦截

    func testGuardianBlocksTwoKeywordLeakOnScriptedProvider() {
        let step = LessonStep(
            id: 0, phase: "提问", speech: "为什么删缓存？", analogySpeech: "",
            prerequisiteTitle: "", prerequisiteSpeech: "", caption: "", board: [],
            mode: "ask", expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: [], rightResponse: "对。", wrongResponse: "再想。"
        )
        let context = LessonContext(
            courseID: "redis", courseName: "Redis", subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0, stepCount: 3, step: step, visualLines: [],
            studentAnswer: "不知道", customQuiz: nil, dueWrongQuestionID: nil,
            useDynamicLLM: false, attemptCount: 3
        )
        let leakyScriptedTurn = LessonTurn(
            kind: .grade,
            speech: "先记住这两点：幂等，以及写多读少。",
            board: nil,
            nextAction: .advance,
            masteryDeltas: [],
            expectedConcepts: ["幂等", "写多读少"],
            confidence: 0.9,
            tts: TTSDirectives.from(VoiceSettings()),
            evidence: ["scripted-rules"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.85,
            providerName: "scripted",
            accepted: false
        )
        let guarded = LessonGuardian().validate(leakyScriptedTurn, context: context)
        XCTAssertTrue(guarded.replaced, "脚本路径也必须被防泄题闸门拦截改写")
        XCTAssertEqual(guarded.nextAction, .listen)
        XCTAssertTrue(guarded.evidence.contains("guardian:anti-leak-rewritten"))
        XCTAssertFalse(guarded.speech.contains("写多读少"))
    }

    // MARK: - 7. 结课 recap 走远端（真实 8787 后端）

    @MainActor
    func testFinishLessonCallsRemoteRecapEndpoint() throws {
        guard let base = try startRealBackend() else {
            throw XCTSkip("python3 或 server.py 不可用")
        }
        let teacher = Teacher(persistenceEnabled: false)
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent
        settings.providerTrack = "system_instant"
        settings.agentTurnEndpoint = base.appendingPathComponent("v1/lesson/turn").absoluteString
        settings.sessionToken = backendToken
        teacher.voiceSettings = settings
        teacher.started = true

        teacher.finishLesson()
        let settled = waitUntil(timeout: 8) {
            !teacher.isThinking && teacher.remoteAgentStatusText.contains("已连通") && !teacher.spokenText.isEmpty
        }
        XCTAssertTrue(settled, "Agent 模式下 finishLesson 必须走远端 recap，当前 status=\(teacher.remoteAgentStatusText)")
        XCTAssertTrue(teacher.toast.contains("R7 结课复盘"), "应采用远端 R7 复盘而不是本地回退，toast=\(teacher.toast)")
        XCTAssertTrue(teacher.spokenText.contains("下次课") || teacher.spokenText.contains("今晚"),
                      "远端 R7 recap 必须带下次课钩子与今晚自测题：\(teacher.spokenText)")
    }

    // MARK: - 8. AEC / Barge-in 纯门控安全校验

    func testBargeInGateRequiresAECAndThresholdAndKeyword() {
        // AEC 不可用时绝不可触发打断（防自听 TTS 误断）
        XCTAssertNil(SpeechInputManager.evaluateBargeIn(
            transcript: "等等老师我没听懂",
            recentPeakRMS: 0.08,
            aecAvailable: false
        ))
        // 低于人声 RMS 门限时不可触发
        XCTAssertNil(SpeechInputManager.evaluateBargeIn(
            transcript: "等等",
            recentPeakRMS: 0.002,
            aecAvailable: true
        ))
        // 非打断闲聊词汇不触发
        XCTAssertNil(SpeechInputManager.evaluateBargeIn(
            transcript: "嗯好",
            recentPeakRMS: 0.08,
            aecAvailable: true
        ))
        // 三条件同时满足才触发
        XCTAssertEqual(
            SpeechInputManager.evaluateBargeIn(
                transcript: "等等，这里没听懂",
                recentPeakRMS: 0.05,
                aecAvailable: true
            ),
            "等等，这里没听懂"
        )
    }

    // MARK: - 9. 端到端备课链路：importMaterialURLs -> OCR 识别 / /v1/lesson/plan -> 降级徽标 & startLesson

    @MainActor
    func testImportMaterialURLsFlagsScannedPDFAsNeedsOCRWithoutPlaceholderSteps() throws {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        // 清空预设步骤，验证扫描件 PDF 不会强行切出占位步骤
        var emptyCourse = teacher.currentCourse
        emptyCourse.steps = []
        emptyCourse.resources = []
        teacher.currentCourse = emptyCourse

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r3-ocr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pdfURL = tmpDir.appendingPathComponent("scanned-lecture.pdf")
        let blankPDF = PDFDocument()
        blankPDF.insert(PDFPage(), at: 0)
        XCTAssertTrue(blankPDF.write(to: pdfURL), "测试前置需写出有效无文字层的空白 PDF")

        var callbackFired = false
        let exp = expectation(description: "scanned pdf import finishes synchronously via callback")
        teacher.importMaterialURLs([pdfURL]) {
            callbackFired = true
            exp.fulfill()
        }
        wait(for: [exp], timeout: 3.0)

        XCTAssertTrue(callbackFired)
        XCTAssertTrue(teacher.toast.contains("扫描件需 OCR"), "实际 toast=\(teacher.toast)")
        let pdfResource = teacher.currentCourse.resources.first { $0.name == "scanned-lecture.pdf" }
        XCTAssertEqual(pdfResource?.kind, "扫描件 PDF")
        XCTAssertTrue(pdfResource?.note.contains("扫描件需 OCR") == true)
        XCTAssertTrue(teacher.currentCourse.steps.isEmpty, "纯扫描件不得强行切分占位教学步骤")
        XCTAssertTrue(teacher.courseMaterials.isEmpty, "未提取出文本的扫描件不得伪造成可开讲讲义")
    }

    @MainActor
    func testImportMaterialURLsCallsLessonPlanSetsDegradedBadgeAndStartLessonPreservesSteps() throws {
        guard let base = try startRealBackend() else {
            throw XCTSkip("python3 或 server.py 不可用")
        }

        let teacher = Teacher(persistenceEnabled: false)
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent
        settings.providerTrack = "system_instant"
        settings.agentTurnEndpoint = base.appendingPathComponent("v1/lesson/turn").absoluteString
        settings.sessionToken = backendToken
        teacher.voiceSettings = settings

        var prepCourse = teacher.currentCourse
        prepCourse.steps = []
        teacher.currentCourse = prepCourse

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r3-plan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mdURL = tmpDir.appendingPathComponent("cache-consistency-notes.md")
        let markdown = """
        # 缓存双写与布隆过滤器

        ## 1. 先更新数据库再删缓存
        先写数据库再删除缓存，可以降低并发读把旧值回填进缓存的概率；必要时配合延迟双删。

        ## 2. 缓存穿透防护
        面对不存在的 key 持续查询时，使用布隆过滤器拦截或在缓存写入短 TTL 空对象。
        """
        try markdown.write(to: mdURL, atomically: true, encoding: .utf8)

        let exp = expectation(description: "lesson plan request finishes")
        teacher.importMaterialURLs([mdURL]) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 10.0)

        // 后端无外部 LLM Key 时，/v1/lesson/plan 返回 degraded == true
        XCTAssertTrue(teacher.lessonPlanDegraded, "无外部 Key 时服务端 degraded 应置位")
        XCTAssertEqual(teacher.lessonPlanBadge, "AI 备课 · 规则降级")
        XCTAssertGreaterThanOrEqual(teacher.currentCourse.steps.count, 2)

        let modes = teacher.currentCourse.steps.map(\.mode)
        XCTAssertTrue(modes.contains("speak") && modes.contains("ask"),
                      "备课步骤应映射为讲授(speak)/追问(ask)交替，实际 modes=\(modes)")
        XCTAssertEqual(Array(modes.prefix(2)), ["speak", "ask"],
                      "explain/ask 应严格交替映射到 LessonStep.mode (speak/ask)")
        XCTAssertTrue(teacher.currentCourse.steps.allSatisfy { $0.caption.contains("规则降级版备课") },
                      "degraded 必须在 mapPlanSteps 前生效，captions=\(teacher.currentCourse.steps.map(\.caption))")

        let plannedSnapshot = teacher.currentCourse.steps.map(\.phase)

        // 进入开讲时 startLesson() 应直接消费后端备课步骤，不被本地模板覆盖
        teacher.startLesson(rebuildFromMaterials: true, forceAIPrep: false)
        XCTAssertTrue(teacher.started)
        XCTAssertGreaterThanOrEqual(teacher.currentSteps.count, 2)
        XCTAssertTrue(
            plannedSnapshot.allSatisfy { phase in teacher.currentSteps.contains { $0.phase == phase } },
            "startLesson 后应保留后端备课步骤，实际 steps=\(teacher.currentSteps.map(\.phase))"
        )
        XCTAssertTrue(teacher.currentSteps.contains { $0.caption.contains("规则降级版备课") })
    }

    // MARK: - Helpers

    private func firstLeafNode(in root: KnowledgeNode) -> KnowledgeNode? {
        if root.children.isEmpty { return root }
        for child in root.children {
            if let found = firstLeafNode(in: child) { return found }
        }
        return nil
    }

    private func setDueDate(_ due: Date, onNodeID id: String, in node: inout KnowledgeNode) {
        if node.id == id {
            node.dueAt = due
            return
        }
        for i in node.children.indices {
            setDueDate(due, onNodeID: id, in: &node.children[i])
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

    private func startRealBackend() throws -> URL? {
        if let existing = backendBaseURL { return existing }
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = repoRoot.appendingPathComponent("TutorBackend/server.py")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else {
            return nil
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r3-backend-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempStateDir = dir

        for _ in 0..<6 {
            let port = Int.random(in: 20000...24999)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [script.path]
            var env = ProcessInfo.processInfo.environment
            env["TUTOR_PORT"] = String(port)
            env["TUTOR_HOST"] = "127.0.0.1"
            env["TUTOR_SESSION_TOKEN"] = backendToken
            env["TUTOR_STATE_DIR"] = dir.path
            env.removeValue(forKey: "GLM_API_KEY")
            env.removeValue(forKey: "OPENAI_API_KEY")
            proc.environment = env
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            try proc.run()
            let base = URL(string: "http://127.0.0.1:\(port)")!
            if waitForHealth(base) {
                backendProcess = proc
                backendBaseURL = base
                return base
            }
            proc.terminate()
        }
        return nil
    }

    private func waitForHealth(_ base: URL) -> Bool {
        let deadline = Date().addingTimeInterval(10)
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
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }
}
