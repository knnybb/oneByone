import XCTest
@testable import TutorVoiceKit

final class SpacedRepetitionTests: XCTestCase {
    func testReviewProgressionAndReset() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var item = WrongQuestionItem(
            id: "wq-1",
            code: "Q1",
            scheduleBadge: "今天必清",
            resolved: false,
            question: "为什么删缓存具备幂等性？",
            gradingCriteria: "幂等、写多读少",
            options: [],
            dueAt: now
        )

        // Hit 1 -> 1 day interval, streak 1/3, still active (not graduated)
        item = SpacedRepetitionScheduler.review(item, accepted: true, now: now)
        XCTAssertFalse(item.resolved)
        XCTAssertEqual(item.streakCount, 1)
        XCTAssertEqual(item.intervalDays, 1)
        XCTAssertGreaterThan(item.easeFactor, 2.5, "回忆成功必须抬高 easeFactor")

        // Hit 2 -> base 3 days scaled by ease (~3), streak 2/3, still active
        item = SpacedRepetitionScheduler.review(item, accepted: true, now: now)
        XCTAssertFalse(item.resolved)
        XCTAssertEqual(item.streakCount, 2)
        XCTAssertGreaterThanOrEqual(item.intervalDays, 3, "第二次成功间隔必须大于前一次")
        XCTAssertLessThanOrEqual(item.intervalDays, 4, "第二次成功不得直接跳到长间隔")

        // Hit 3 -> base 7 days scaled by ease (~8), streak 3/3 -> resolved badge
        let intervalBeforeGraduation = item.intervalDays
        item = SpacedRepetitionScheduler.review(item, accepted: true, now: now)
        XCTAssertTrue(item.resolved)
        XCTAssertEqual(item.streakCount, 3)
        XCTAssertGreaterThan(item.intervalDays, intervalBeforeGraduation, "间隔必须随连对增长")
        XCTAssertGreaterThanOrEqual(item.intervalDays, 7)

        // Round 1 hardening: graduation is a UI badge only — the item must STAY scheduled,
        // never leave the review pool permanently.
        XCTAssertGreaterThan(item.dueAt, now, "毕业条目仍必须有下一次到期时间")
        XCTAssertTrue(SpacedRepetitionScheduler.prioritizeDueQuestions([item], now: now).contains { $0.id == item.id })

        // Miss -> reset streak & interval back to day 1 due immediately
        item = SpacedRepetitionScheduler.review(item, accepted: false, now: now)
        XCTAssertFalse(item.resolved)
        XCTAssertEqual(item.streakCount, 0)
        XCTAssertEqual(item.intervalDays, 1)
        XCTAssertEqual(item.dueAt, now)
    }

    func testQualityGradedReviewScalesIntervalByHintRungs() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let base = WrongQuestionItem(
            id: "wq-q", code: "Q", scheduleBadge: "今天必清", resolved: false,
            question: "q", gradingCriteria: "c", options: [], dueAt: now
        )
        // Hint rung -> quality mapping must stay stable for UI↔SRS contract.
        XCTAssertEqual(SpacedRepetitionScheduler.quality(hitHintRungs: 0), 3)
        XCTAssertEqual(SpacedRepetitionScheduler.quality(hitHintRungs: 1), 2)
        XCTAssertEqual(SpacedRepetitionScheduler.quality(hitHintRungs: 2), 1)
        XCTAssertEqual(SpacedRepetitionScheduler.quality(hitHintRungs: 3), 0)

        let unaided = SpacedRepetitionScheduler.review(base, quality: 3, now: now)
        let oneHint = SpacedRepetitionScheduler.review(base, quality: 1, now: now)
        let failed = SpacedRepetitionScheduler.review(base, quality: 0, now: now)
        XCTAssertGreaterThanOrEqual(unaided.intervalDays, oneHint.intervalDays, "用了提示必须缩短间隔")
        XCTAssertEqual(failed.intervalDays, 1)
        XCTAssertEqual(failed.dueAt, now)
        XCTAssertLessThan(failed.easeFactor, base.easeFactor, "失败必须降低 easeFactor")
    }

    func testPrioritizeDueOrdersUnresolvedFirst() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let futureItem = WrongQuestionItem(
            id: "future", code: "F", scheduleBadge: "3 天后", resolved: true,
            question: "q", gradingCriteria: "c", options: [],
            dueAt: now.addingTimeInterval(86400 * 3)
        )
        let resolvedDue = WrongQuestionItem(
            id: "resolved-due", code: "RD", scheduleBadge: "到期", resolved: true,
            question: "q", gradingCriteria: "c", options: [],
            dueAt: now.addingTimeInterval(-60)
        )
        let unresolvedDue = WrongQuestionItem(
            id: "unresolved-due", code: "UD", scheduleBadge: "今天必清", resolved: false,
            question: "q", gradingCriteria: "c", options: [],
            dueAt: now.addingTimeInterval(-10)
        )

        let sorted = SpacedRepetitionScheduler.prioritizeDueQuestions([futureItem, resolvedDue, unresolvedDue], now: now)
        XCTAssertEqual(sorted.map(\.id), ["unresolved-due", "resolved-due", "future"])
    }
}

final class LessonGuardianTests: XCTestCase {
    func testGuardianClampsSpeechAndIsIdempotent() {
        let guardian = LessonGuardian()
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 3,
            step: nil,
            visualLines: [],
            studentAnswer: "test",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false
        )
        let turn = LessonTurn(
            kind: .grade,
            speech: String(repeating: "讲", count: 300),
            board: nil,
            nextAction: .advance,
            masteryDeltas: [MasteryDelta(nodeID: "n1", state: .mastered)],
            expectedConcepts: [],
            confidence: 0.9,
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            evidence: [],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.85,
            estimatedTokens: 10,
            providerName: "gateway:glm",
            accepted: true
        )

        let once = guardian.validate(turn, context: context)
        let twice = guardian.validate(once, context: context)

        XCTAssertLessThanOrEqual(once.speech.count, 240)
        XCTAssertLessThanOrEqual(once.confidence, 0.5)
        XCTAssertTrue(once.masteryDeltas.isEmpty)
        XCTAssertEqual(once.evidence, twice.evidence)
        XCTAssertEqual(once.evidence.filter { $0 == "guardian:missing-evidence" }.count, 1)
        XCTAssertEqual(once.evidence.filter { $0 == "guardian:clamped-speech-length" }.count, 1)
    }

    func testGuardianClampsOutOfBoundsAdvanceAndEmptySpeech() {
        let guardian = LessonGuardian()
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis",
            subjectCategory: SubjectCategory.music.rawValue,
            stepIndex: 3,
            stepCount: 3,
            step: nil,
            visualLines: [],
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false
        )
        let turn = LessonTurn(
            kind: .explain,
            speech: "   ",
            board: nil,
            nextAction: .advance,
            masteryDeltas: [],
            expectedConcepts: [],
            confidence: 0.9,
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            evidence: ["ok"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.9
        )

        let guarded = guardian.validate(turn, context: context)
        XCTAssertEqual(guarded.nextAction, .hold)
        XCTAssertEqual(guarded.confidence, 0)
        XCTAssertTrue(guarded.evidence.contains("guardian:empty-speech"))
    }
}

final class MaterialAndCodecTests: XCTestCase {
    func testKeywordExtractionStripsNumberedPrefixes() {
        let keywords = MaterialPlanner.extractKeywords(from: "1. 缓存穿透与布隆过滤器")
        XCTAssertFalse(keywords.contains("1."))
        XCTAssertTrue(keywords.contains { $0.contains("缓存") })

        let branch = MaterialKnowledgeParser.parseKnowledgeBranch(
            fileName: "1. 测试讲义.md",
            content: "# 第一章 核心原理\n1. 延迟双删机制\n2. 幂等性校验"
        )
        XCTAssertFalse(branch.expectedKeywords.contains("1."))
        XCTAssertEqual(branch.children.count, 3)
        XCTAssertFalse(branch.children.flatMap(\.expectedKeywords).contains("1."))
    }

    func testCoursePackMigrationV0AndStrictV1Validation() throws {
        let v0Course = BuiltInCourses.redisCourse()
        let v0Data = try JSONEncoder().encode(v0Course)
        let migrated = try TutorCoursePackCodec.decodeAndMigrate(data: v0Data)
        XCTAssertTrue(migrated.migratedFromV0)
        XCTAssertEqual(migrated.pack.course.id, v0Course.id)

        let v1Data = try TutorCoursePackCodec.encodeV1(
            course: v0Course,
            materials: [],
            enabledModules: [.current, .knowledgeMap],
            voiceSettings: VoiceSettings()
        )
        let decodedV1 = try TutorCoursePackCodec.decodeAndMigrate(data: v1Data)
        XCTAssertFalse(decodedV1.migratedFromV0)
        XCTAssertEqual(decodedV1.pack.schemaVersion, TutorCoursePackCodec.currentSchemaVersion)

        let brokenV1 = Data("{\"schemaVersion\":\"1.0.0\",\"course\":\"not-an-object\"}".utf8)
        XCTAssertThrowsError(try TutorCoursePackCodec.decodeAndMigrate(data: brokenV1))
    }

    func testRemoteJSONExtractionHandlesFencesAndTrailingBraces() {
        let raw = """
        思考如下：
        ```json
        {"speech":"因果明确","nextAction":"advance","accepted":true}
        ```
        额外注释：{这里不是JSON}
        """
        let extracted = RemoteAgentLessonPolicy.extractJSONObject(from: raw)
        XCTAssertEqual(extracted, "{\"speech\":\"因果明确\",\"nextAction\":\"advance\",\"accepted\":true}")
    }
}

final class PersistenceAndSecurityTests: XCTestCase {
    func testPersistedPlatformStateBackwardsCompatAndProgressRoundTrip() throws {
        let legacyJSON = """
        {
          "selectedCourseID": "redis-consistency",
          "voiceReplyMode": "自动开麦 · 停顿提交",
          "enabledModulesByCourse": {"redis-consistency": ["当前讲解", "知识点梳理"]},
          "customCourses": []
        }
        """
        let legacyDecoded = try JSONDecoder().decode(PersistedPlatformState.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(legacyDecoded.progressByCourse.isEmpty)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stateURL = tempDir.appendingPathComponent("platform-state.json")
        let progress = PersistedCourseProgress(
            masteryByNodeID: ["n-root": .mastered],
            wrongQuestions: [
                WrongQuestionItem(
                    id: "wq-1", code: "R1", scheduleBadge: "3 天后", resolved: true,
                    question: "Q", gradingCriteria: "C", options: []
                )
            ],
            vocabMasteredIDs: ["v1"],
            importedResources: []
        )
        let fullState = PersistedPlatformState(
            selectedCourseID: "redis-consistency",
            voiceReplyMode: .pushToTalk,
            enabledModulesByCourse: [:],
            customCourses: [],
            progressByCourse: ["redis-consistency": progress]
        )
        PlatformStateStore.save(fullState, to: stateURL)
        let loaded = PlatformStateStore.load(from: stateURL)
        XCTAssertEqual(loaded?.progressByCourse["redis-consistency"]?.masteryByNodeID["n-root"], .mastered)
        XCTAssertEqual(loaded?.progressByCourse["redis-consistency"]?.wrongQuestions?.first?.resolved, true)
        XCTAssertEqual(loaded?.progressByCourse["redis-consistency"]?.vocabMasteredIDs, ["v1"])
    }

    func testEventLogMasksPIIAndPhysicallyClearsDiskFile() throws {
        let masked = TutorEventLog.maskPII("联系手机 13812345678，邮箱 foo.bar@example.com")
        XCTAssertFalse(masked.contains("13812345678"))
        XCTAssertFalse(masked.contains("foo.bar@example.com"))
        XCTAssertTrue(masked.contains("138****5678"))

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let logFile = tempDir.appendingPathComponent("events.jsonl")
        let tombstoneFile = tempDir.appendingPathComponent("tombstone.json")
        let event = LessonRuntimeEvent(
            id: "e1",
            timestamp: TutorEventLog.isoString(),
            courseID: "redis",
            courseName: "Redis",
            stepIndex: 0,
            stepCount: 3,
            kind: "grade",
            policy: "scripted",
            accepted: true,
            confidence: 0.95,
            nextAction: "advance",
            speech: "手机 13900001111 回复完成",
            boardLines: ["L1"],
            expectedConcepts: ["幂等"],
            evidence: ["rule"],
            masteryDeltas: [],
            latencyMs: 1.0,
            fallbackReason: "",
            visualLines: [],
            studentAnswer: "邮箱 abc@test.com 幂等",
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            estimatedTokens: 0
        )
        TutorEventLog.append(event, to: logFile)
        let loaded = TutorEventLog.loadAll(from: logFile, tombstone: tombstoneFile)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertFalse(loaded[0].studentAnswer.contains("abc@test.com"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: logFile.path))

        TutorEventLog.clear(file: logFile, tombstone: tombstoneFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: logFile.path))
        XCTAssertTrue(TutorEventLog.loadAll(from: logFile, tombstone: tombstoneFile).isEmpty)
    }

    func testVoiceSettingsValidationAndProsodyCleanup() {
        var valid = VoiceSettings()
        XCTAssertTrue(valid.validationErrors().isEmpty)

        valid.providerTrack = "cloud_realtime_pro"
        valid.cloudTTSEndpoint = "http://remote.example.com/tts"
        XCTAssertFalse(valid.validationErrors().isEmpty)

        valid.cloudTTSEndpoint = "https://tts.example.com/v1"
        XCTAssertTrue(valid.validationErrors().isEmpty)

        valid.temperature = "5.0"
        XCTAssertFalse(valid.validationErrors().isEmpty)

        XCTAssertEqual(ColloquialProsodyEngine.stripParalinguisticTags("(chuckles) 诶，不错"), "诶，不错")
    }
}

@MainActor
final class TeacherViewModelTests: XCTestCase {
    func testCustomCourseIsImmediatelyReadyToTeach() {
        let teacher = Teacher(persistenceEnabled: false)
        let beforeCount = teacher.courses.count
        teacher.createCustomCourse(
            name: "操作系统进程调度",
            category: .coding,
            topic: "时间片轮转与多级反馈队列",
            keyPointsRaw: "时间片轮转, 优先级抢占, 饥饿防止",
            selectedModules: [.current, .knowledgeMap]
        )
        XCTAssertEqual(teacher.courses.count, beforeCount + 1)
        XCTAssertTrue(teacher.isCourseReady)
        XCTAssertFalse(teacher.showingCourseSetup)
        XCTAssertEqual(teacher.materialChapters.first?.sections.count, 3)
    }

    func testCustomQuizSwitchingClearsPreviousQuizTargets() {
        let teacher = Teacher(persistenceEnabled: false)
        let root = teacher.currentCourse.knowledgeRoot
        teacher.quizKnowledgeNode(root)
        XCTAssertEqual(teacher.activeNodeQuizID, root.id)
        XCTAssertFalse(teacher.customQuestionPrompt.isEmpty)

        let card = VocabCard(
            id: "v-test",
            word: "scrutinize", phonetic: "/ˈskruː.tə.naɪz/", pos: "v.", meaning: "仔细审查",
            rootNote: "scrut", exampleEn: "Ex", exampleZh: "例",
            explainSpeech: "ex", quizPrompt: "quiz", expectedKeywords: ["审查"], mastered: false
        )
        teacher.quizVocab(card)
        XCTAssertNil(teacher.activeNodeQuizID)
        XCTAssertNil(teacher.activeDueWrongQuestionID)
        XCTAssertEqual(teacher.customQuestionPrompt, "quiz")

        teacher.syncCourseInitialView()
        XCTAssertEqual(teacher.customQuestionPrompt, "")
        XCTAssertEqual(teacher.customRightResponse, "")
        XCTAssertTrue(teacher.customExpectedKeywords.isEmpty)
    }

    func testApplyNonMasteredDeltaDoesNotShowMasteredToast() {
        let teacher = Teacher(persistenceEnabled: false)
        let nodeID = teacher.currentCourse.knowledgeRoot.id
        let turn = LessonTurn(
            kind: .nodeQuiz,
            speech: "再复习一次核心概念",
            board: nil,
            nextAction: .hold,
            masteryDeltas: [MasteryDelta(nodeID: nodeID, state: .needsReview)],
            expectedConcepts: [],
            confidence: 0.9,
            tts: TTSDirectives(rate: 1.0, pitchSemitones: 0, intonation: 0.85, volume: 1.0, colloquialRewrite: true),
            evidence: ["rule"],
            clearWrongQuestion: false,
            clearCustomQuiz: true,
            advanceDelay: 0.5
        )
        var event = LessonRuntimeEvent(
            id: "1", timestamp: TutorEventLog.isoString(), courseID: teacher.currentCourse.id,
            courseName: teacher.currentCourse.name, stepIndex: 0, stepCount: 1, kind: "nodeQuiz",
            policy: "scripted", accepted: false, confidence: 0.9, nextAction: "hold",
            speech: "", boardLines: [], expectedConcepts: [], evidence: [], masteryDeltas: [],
            latencyMs: 0, fallbackReason: "", visualLines: [], studentAnswer: "", tts: turn.tts
        )
        teacher.apply(turn: turn, event: &event)
        XCTAssertTrue(teacher.toast.contains("待清"))
        XCTAssertFalse(teacher.toast.contains("已掌握"))
    }
}

final class BreezeServerTests: XCTestCase {
    func testDiscoverProjectRootAndHealthURL() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("breeze-root-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let commandFile = tempRoot.appendingPathComponent("work/BreezeMLX/start.command")
        try FileManager.default.createDirectory(at: commandFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: commandFile)

        let nestedCwd = tempRoot.appendingPathComponent("work/TutorVoiceNative", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedCwd, withIntermediateDirectories: true)

        let foundViaTraversal = BreezeServer.discoverProjectRoot(
            bundleURL: nestedCwd.appendingPathComponent("TutorVoice.app"),
            currentDirectoryPath: nestedCwd.path,
            environment: [:]
        )
        XCTAssertEqual(foundViaTraversal?.standardizedFileURL.path, tempRoot.standardizedFileURL.path)

        let foundViaEnv = BreezeServer.discoverProjectRoot(
            bundleURL: URL(fileURLWithPath: "/nonexistent/App.app"),
            currentDirectoryPath: "/tmp",
            environment: ["ONEBYONE_ROOT": tempRoot.path]
        )
        XCTAssertEqual(foundViaEnv?.standardizedFileURL.path, tempRoot.standardizedFileURL.path)

        XCTAssertEqual(
            BreezeServer.healthURL(for: " http://127.0.0.1:8080/ ").absoluteString,
            "http://127.0.0.1:8080/health"
        )
    }
}

final class CourseDeduplicationAndVoiceStreamingTests: XCTestCase {
    func testBuiltInArtCourseUsesStableID() {
        let builtIns = BuiltInCourses.all()
        let art = BuiltInCourses.artCourse()
        XCTAssertEqual(art.id, "art-impressionism")
        XCTAssertFalse(art.id.hasPrefix("custom-"))
        XCTAssertEqual(BuiltInCourses.artCourse().id, art.id)
        XCTAssertEqual(Set(builtIns.map(\.id)).count, builtIns.count)
    }

    @MainActor
    func testMigrateLegacyArtClonesDeduplicatesAndPreservesMaterials() {
        let artBuiltIn = BuiltInCourses.artCourse()
        var clone1 = artBuiltIn
        clone1.id = "custom-2EF9E77F"
        var clone2 = artBuiltIn
        clone2.id = "custom-6814AF47"
        let legitimateCustom = BuiltInCourses.makeCustomCourse(
            name: "西方哲学史",
            category: .humanities,
            topic: "康德三大批判",
            keyPointsRaw: "先验感性论,先验逻辑"
        )

        let saved = PersistedPlatformState(
            selectedCourseID: "custom-6814AF47",
            voiceReplyMode: .autoHandsFree,
            enabledModulesByCourse: ["custom-2EF9E77F": [.current, .knowledgeMap]],
            customCourses: [clone1, clone2, legitimateCustom],
            progressByCourse: [:]
        )
        let savedMat = PreparedCourseMaterial(name: "中国美术史 · 宋代山水画三远法.md", content: "正文", chapters: [])
        let migrated = Teacher.migrateLegacyCourses(
            saved: saved,
            savedMaterials: ["custom-6814AF47": [savedMat]]
        )

        XCTAssertTrue(migrated.didMigrate)
        XCTAssertEqual(migrated.customCourses.map(\.id), [legitimateCustom.id])
        XCTAssertEqual(migrated.selectedCourseID, "art-impressionism")
        XCTAssertEqual(migrated.materialsByCourse["art-impressionism"]?.map(\.name), ["中国美术史 · 宋代山水画三远法.md"])
        XCTAssertNil(migrated.materialsByCourse["custom-6814AF47"])
        XCTAssertNil(migrated.enabledModulesByCourse["custom-2EF9E77F"])
    }

    @MainActor
    func testDeleteCustomCourseRemovesCustomOnlyAndProtectsBuiltIn() {
        let teacher = Teacher(persistenceEnabled: false)
        let beforeCount = teacher.courses.count
        XCTAssertTrue(teacher.customCourseEntries.isEmpty)

        let artID = BuiltInCourses.artCourse().id
        teacher.deleteCustomCourse(id: artID)
        XCTAssertEqual(teacher.courses.count, beforeCount)

        teacher.createCustomCourse(name: "测试哲学", category: .humanities, topic: "存在与时间", keyPointsRaw: "此在,在世之在", selectedModules: [.current, .knowledgeMap])
        XCTAssertEqual(teacher.courses.count, beforeCount + 1)
        XCTAssertEqual(teacher.customCourseEntries.count, 1)
        let customID = teacher.customCourseEntries[0].course.id

        teacher.deleteCustomCourse(id: customID)
        XCTAssertEqual(teacher.courses.count, beforeCount)
        XCTAssertTrue(teacher.customCourseEntries.isEmpty)
    }

    func testVoiceSettingsMigratesLegacyDefaultCFGOnlyWhenNotCustomized() throws {
        let legacyJSON = #"{"cfgScale":"1.8","anchorVoiceID":"tutor_warm"}"#
        let decodedLegacy = try JSONDecoder().decode(VoiceSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.cfgScale, "1.0")
        XCTAssertFalse(decodedLegacy.hasCustomCFG)

        let userLegacyCustomJSON = #"{"cfgScale":"1.5"}"#
        let decodedCustomVal = try JSONDecoder().decode(VoiceSettings.self, from: Data(userLegacyCustomJSON.utf8))
        XCTAssertEqual(decodedCustomVal.cfgScale, "1.5")

        let explicitCustomJSON = #"{"cfgScale":"1.8","hasCustomCFG":true}"#
        let decodedExplicit = try JSONDecoder().decode(VoiceSettings.self, from: Data(explicitCustomJSON.utf8))
        XCTAssertEqual(decodedExplicit.cfgScale, "1.8")
        XCTAssertTrue(decodedExplicit.hasCustomCFG)
    }

    func testSplitIntoSpeakableSegmentsPreservesTagsAndAvoidsTinyFragments() {
        XCTAssertEqual(
            ColloquialProsodyEngine.splitIntoSpeakableSegments("欢迎来到今天这节课。"),
            ["欢迎来到今天这节课。"]
        )

        let multi = "(chuckles) 诶，答到点子上啦！因为导数等于零只说明切线水平，并不代表一定是极值点。你看三次函数在零点那里，是不是先平坦再继续往上升？"
        let chunks = ColloquialProsodyEngine.splitIntoSpeakableSegments(multi, maxChars: 30)
        XCTAssertGreaterThanOrEqual(chunks.count, 2)
        XCTAssertEqual(chunks.joined(), multi)
        XCTAssertTrue(chunks.allSatisfy { !$0.hasPrefix(")") && $0 != "(chuckles)" })
        XCTAssertTrue(chunks.allSatisfy { ColloquialProsodyEngine.stripParalinguisticTags($0).count >= 7 })
    }
}

final class RemoteAgentConnectivityTests: XCTestCase {
    func testRemoteAgentValidationAllowsBlankTurnEndpointWithValidGateway() {
        var s = VoiceSettings()
        s.lessonProviderMode = .remoteAgent
        s.agentTurnEndpoint = ""
        s.llmEndpoint = "https://open.bigmodel.cn/api/paas/v4/chat/completions"
        XCTAssertTrue(s.validationErrors().isEmpty)

        s.llmEndpoint = ""
        XCTAssertFalse(s.validationErrors().isEmpty)

        s.llmEndpoint = "http://api.example.com/v1/chat/completions"
        XCTAssertFalse(s.validationErrors().isEmpty)
    }

    func testTutorBackendServerLoopbackAndTokenSelection() {
        let managed = URL(string: "http://127.0.0.1:8787/v1/lesson/turn")!
        let managedLocalhost = URL(string: "http://localhost:8787/v1/lesson/turn")!
        let ollama = URL(string: "http://127.0.0.1:11434/v1/chat/completions")!
        let remote = URL(string: "https://api.example.com/v1/lesson/turn")!

        XCTAssertTrue(TutorBackendServer.isManagedLoopbackURL(managed))
        XCTAssertTrue(TutorBackendServer.isManagedLoopbackURL(managedLocalhost))
        XCTAssertFalse(TutorBackendServer.isManagedLoopbackURL(ollama))
        XCTAssertFalse(TutorBackendServer.isManagedLoopbackURL(remote))

        let autoToken = TutorBackendServer.shared.authToken(for: managed, explicitSessionToken: "")
        XCTAssertFalse(autoToken.isEmpty)
        XCTAssertEqual(TutorBackendServer.shared.authToken(for: managed, explicitSessionToken: "user-tok"), "user-tok")
        XCTAssertEqual(TutorBackendServer.shared.authToken(for: remote, explicitSessionToken: ""), "")
        XCTAssertEqual(TutorBackendServer.shared.authToken(for: ollama, explicitSessionToken: ""), "")
    }

    func testRemoteAgentDiagnosticsFriendlyReason() {
        var s = VoiceSettings()
        s.llmEndpoint = "http://127.0.0.1:11434/v1/chat/completions"
        let msg = RemoteAgentDiagnostics.friendlyReason("gateway-network-error", settings: s)
        XCTAssertTrue(msg.contains("11434"))

        let authMsg = RemoteAgentDiagnostics.friendlyReason("gateway-http-401", settings: s)
        XCTAssertTrue(authMsg.contains("401"))
    }

    func testScriptedPolicyScaffoldsMissesAndDetectsMetaIntents() {
        let policy = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian())
        let step = LessonStep(
            id: 0,
            phase: "核心原理",
            speech: "为什么先更新数据库再删除缓存？",
            analogySpeech: "就像先在账本改价再撕旧价签。",
            prerequisiteTitle: "前因",
            prerequisiteSpeech: "先读再写。",
            caption: "双写一致性",
            board: ["双写一致性"],
            mode: "ask",
            expectedKeywords: ["幂等", "写多读少"],
            sampleVoiceAnswers: ["删缓存幂等且在写多读少场景省算力"],
            rightResponse: "答对了！",
            wrongResponse: "还差关键点。"
        )
        let makeCtx: (String, Int, CustomQuizContext?) -> LessonContext = { ans, attempt, quiz in
            LessonContext(
                courseID: "redis",
                courseName: "Redis",
                subjectCategory: SubjectCategory.coding.rawValue,
                stepIndex: 0,
                stepCount: 3,
                step: quiz == nil ? step : nil,
                visualLines: ["双写一致性"],
                studentAnswer: ans,
                customQuiz: quiz,
                dueWrongQuestionID: nil,
                useDynamicLLM: false,
                dialogueHistory: [],
                attemptCount: attempt
            )
        }

        let t1 = policy.decide(context: makeCtx("因为快", 1, nil))
        XCTAssertEqual(t1.accepted, false)
        XCTAssertEqual(t1.nextAction, .listen)
        XCTAssertTrue(t1.evidence.contains("scaffold:attempt-1"))

        let t2 = policy.decide(context: makeCtx("还是因为快", 2, nil))
        XCTAssertEqual(t2.accepted, false)
        XCTAssertEqual(t2.nextAction, .listen)
        XCTAssertTrue(t2.evidence.contains("scaffold:attempt-2"))
        XCTAssertNotEqual(t1.speech, t2.speech)

        let t3 = policy.decide(context: makeCtx("不会", 3, nil))
        // Note: "不会" triggers confusion meta-intent unless substantive; test substantive 3rd miss:
        XCTAssertEqual(t3.nextAction, .listen)

        let t3Substantive = policy.decide(context: makeCtx("大概是为了减少空间占用", 3, nil))
        XCTAssertEqual(t3Substantive.accepted, false)
        // Round 1 hardening: attempt 3 must NOT reveal the answer and push forward any more.
        // It stays on .listen and switches to a higher-order verification probe (binary choice / counterexample).
        XCTAssertEqual(t3Substantive.nextAction, .listen, "第 3 轮不得剧透后强推，必须转为验真追问")
        XCTAssertTrue(t3Substantive.evidence.contains("scaffold:attempt-bridge"))
        XCTAssertTrue(t3Substantive.evidence.contains("verify:binary-or-counterexample"))
        XCTAssertFalse(t3Substantive.masteryDeltas.contains { $0.state == .mastered }, "未答对不得点亮掌握")

        let tConfused = policy.decide(context: makeCtx("没听懂", 1, nil))
        XCTAssertEqual(tConfused.nextAction, .listen)
        XCTAssertTrue(tConfused.evidence.contains("scaffold:analogy"))
        XCTAssertTrue(tConfused.speech.contains("旧价签"))

        let tIdentity = policy.decide(context: makeCtx("你是谁", 1, nil))
        XCTAssertEqual(tIdentity.nextAction, .listen)
        XCTAssertTrue(tIdentity.evidence.contains("meta-intent:greeting"))

        let quiz = CustomQuizContext(
            question: "讲讲双写策略",
            expectedKeywords: ["幂等"],
            rightResponse: "过关",
            wrongResponse: "再想想",
            nodeID: "n1",
            sampleAnswers: ["删除具有幂等性"]
        )
        let quizMiss = policy.decide(context: makeCtx("不知道怎么说才对好吧", 1, quiz))
        XCTAssertEqual(quizMiss.nextAction, .listen)
        XCTAssertFalse(quizMiss.clearCustomQuiz)
    }

    @MainActor
    func testTeacherTracksDialogueHistoryAttemptsAndFeynmanSpeech() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.voiceSettings.useDynamicLLM = false
        teacher.startFeynmanRetell()
        XCTAssertFalse(teacher.sessionMessages.isEmpty)
        XCTAssertEqual(teacher.sessionMessages.last?.role, "tutor")
        XCTAssertTrue(teacher.spokenText.contains("费曼") || teacher.spokenText.contains("换你当老师"))
        XCTAssertFalse(teacher.customExpectedKeywords.isEmpty)

        teacher.answerText = "随便猜一个完全无关的回答"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.currentQuestionAttemptCount, 1)
        XCTAssertTrue(teacher.sessionMessages.contains(where: { $0.role == "student" && $0.content.contains("随便猜") }))
        XCTAssertTrue(teacher.sessionMessages.last?.role == "tutor")

        // Round 1 hardening: a multi-concept rubric must NOT pass on a single keyword.
        // Only when the rubric has a single concept may one hit close the question.
        let rubric = teacher.customExpectedKeywords
        let firstHit = rubric.first ?? ""
        teacher.answerText = "核心因果在于 \(firstHit)"
        teacher.submitAnswer()
        if rubric.count >= 2 {
            XCTAssertGreaterThan(
                teacher.currentQuestionAttemptCount, 0,
                "单关键词命中不得结束多概念题，应继续 R4 追问"
            )
            XCTAssertNotEqual(teacher.lastTurnFeedback?.kind, .correct)
            XCTAssertTrue(
                teacher.lastTurnFeedback?.missingConcepts.isEmpty == false,
                "部分命中必须回传 missingConcepts 供顺势追问"
            )
        }

        // Full coverage (every rubric concept) must pass and reset the attempt counter.
        teacher.answerText = rubric.joined(separator: "，")
        teacher.submitAnswer()
        XCTAssertEqual(teacher.currentQuestionAttemptCount, 0)
        XCTAssertEqual(teacher.lastTurnFeedback?.kind, .correct)
    }

    @MainActor
    func testMaterialParsingRetainsProseAndBuildsGroundedLinkedSteps() {
        let md = """
        # 缓存双写模型
        ## 删除缓存的幂等性
        先更新数据库再删除缓存，删除操作天然具备幂等性，可以避免写多读少并发场景下的脏算。
        - 延时双删边界
        """
        let chapters = MaterialKnowledgeParser.deriveChapters(fileName: "缓存实战.md", content: md)
        XCTAssertFalse(chapters.isEmpty)
        XCTAssertEqual(chapters.first?.title, "删除缓存的幂等性")
        XCTAssertTrue(chapters.contains(where: { $0.summary.contains("幂等性") }))

        let tree = MaterialKnowledgeParser.parseMaterialTree(fileName: "缓存实战.md", chapters: chapters)
        let firstLeafID = tree.children.first?.children.first?.id
        XCTAssertNotNil(firstLeafID)

        let material = PreparedCourseMaterial(name: "缓存实战.md", content: md, chapters: chapters)
        let steps = MaterialPlanner().buildSteps(materials: [material])
        XCTAssertFalse(steps.isEmpty)
        XCTAssertEqual(steps.first?.linkedNodeID, firstLeafID)

        let ctx = LessonContext(
            courseID: "custom",
            courseName: "缓存实战",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: steps.count,
            step: steps.first,
            visualLines: [],
            studentAnswer: "具备幂等性，延时双删边界清楚",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false
        )
        let turn = ScriptedLessonPolicy(grader: ScriptedGrader(), guardian: LessonGuardian()).decide(context: ctx)
        XCTAssertEqual(turn.accepted, true)
        XCTAssertTrue(turn.masteryDeltas.contains(where: { $0.nodeID == firstLeafID && $0.state == .mastered }))
    }

    @MainActor
    func testTeacherPromotesLinkedNodeOnStepAcceptance() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.voiceSettings.useDynamicLLM = false
        let md = """
        # 第一章 微分中值
        - 拉格朗日中值定理
        函数在闭区间连续且开区间可导时必存在切线斜率等于割线斜率的一点。
        """
        let chapters = MaterialKnowledgeParser.deriveChapters(fileName: "高数.md", content: md)
        teacher.appendMaterial(PreparedCourseMaterial(name: "高数.md", content: md, chapters: chapters), toastText: "ok")
        teacher.buildStepsFromMaterials()
        guard let targetID = teacher.currentSteps.first?.linkedNodeID else {
            return XCTFail("Expected linkedNodeID on generated step")
        }
        teacher.answerText = "闭区间连续开区间可导 拉格朗日"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.findNode(id: targetID, in: teacher.currentCourse.knowledgeRoot)?.mastery, .mastered)
    }

    @MainActor
    func testVoiceClassroomCommandsRoutePrerequisitePauseAndFeynman() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.started = true

        XCTAssertTrue(teacher.tryHandleVoiceClassroomCommand("补前置"))
        XCTAssertTrue(teacher.showingPrerequisiteCard)

        teacher.answerText = "先停一下"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.status, .idle)
        XCTAssertFalse(teacher.awaiting)
        XCTAssertTrue(teacher.stateText.contains("暂停"))

        XCTAssertFalse(teacher.tryHandleVoiceClassroomCommand("因为删除缓存具备幂等性所以更稳"))
    }

    @MainActor
    func testVerificationSandboxIsTopicAndPredictionAware() {
        // Round 1 hardening: a 2-concept rubric must not be satisfied by 1 keyword.
        let partialPrediction = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "操作系统进程调度",
            topic: "多级反馈队列",
            expectedKeywords: ["时间片", "优先级"],
            prediction: "长任务时间片用完后会降级队列"
        )
        XCTAssertEqual(partialPrediction.predictionMatched, false, "只答「时间片」漏「优先级」不得判预测命中")
        XCTAssertFalse(partialPrediction.traceLines.joined(separator: "\n").contains("redis-cli"))
        XCTAssertTrue(partialPrediction.traceLines.joined(separator: "\n").contains("多级反馈队列"))

        // Full coverage of every rubric concept must still be accepted.
        let osResult = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "操作系统进程调度",
            topic: "多级反馈队列",
            expectedKeywords: ["时间片", "优先级"],
            prediction: "长任务时间片用完后会降级到低优先级队列"
        )
        XCTAssertEqual(osResult.predictionMatched, true)
        XCTAssertFalse(osResult.traceLines.joined(separator: "\n").contains("redis-cli"))
        XCTAssertTrue(osResult.traceLines.joined(separator: "\n").contains("多级反馈队列"))

        let calcDual = VerificationSandboxEngine.run(
            category: .science,
            courseName: "微积分",
            topic: "f(x)=x^3-3x 双极值",
            expectedKeywords: ["变号"],
            prediction: "左右导数异号变号"
        )
        XCTAssertTrue(calcDual.traceLines.joined(separator: "\n").contains("x=-1,1"))

        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.startLabSocraticQuiz(
            prompt: "判断导数变号条件",
            expectedKeywords: ["异号"],
            rightResponse: "过关",
            wrongResponse: "再看两侧",
            sampleAnswers: ["左右导数异号"],
            board: ["📐 实验室测试"]
        )
        XCTAssertEqual(teacher.customQuestionPrompt, "判断导数变号条件")
        XCTAssertTrue(teacher.sessionMessages.contains(where: { $0.role == "tutor" && $0.content.contains("导数变号") }))
    }

    @MainActor
    func testFinishLessonGeneratesDiagnosticBoardAndStudyReportMarkdown() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.recordDialogue(role: "student", content: "测试我的理解")
        teacher.finishLesson()

        XCTAssertFalse(teacher.started)
        XCTAssertTrue(teacher.caption.contains("已掌握"))
        XCTAssertTrue(teacher.currentBoard.joined(separator: "\n").contains("今日一对一结课诊断"))
        let report = teacher.buildStudyReportMarkdown()
        XCTAssertTrue(report.contains("一对一课堂对话摘录"))
        XCTAssertTrue(report.contains("测试我的理解"))

        let children = teacher.currentCourse.knowledgeRoot.children
        if children.count >= 2 {
            teacher.updateNodeMastery(nodeID: children[0].id, to: .mastered)
            teacher.updateNodeMastery(nodeID: children[1].id, to: .needsReview)
            teacher.generateLessonFromKnowledgeMap()
            let firstMapStep = teacher.currentSteps.first(where: { $0.linkedNodeID != nil })
            XCTAssertEqual(firstMapStep?.linkedNodeID, children[1].id)
        }
    }

    @MainActor
    func testFrontendClassroomFeedbackQuickActionsAndStepNavigation() {
        let baseTurn = LessonTurn(
            kind: .grade,
            speech: "试试再看关键因果",
            board: nil,
            nextAction: .listen,
            masteryDeltas: [],
            expectedConcepts: ["核心"],
            confidence: 0.5,
            tts: TTSDirectives.from(VoiceSettings()),
            evidence: ["scaffold:attempt-1"],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0,
            accepted: false
        )
        let fb1 = TurnFeedback.from(turn: baseTurn, attempt: 1)
        XCTAssertEqual(fb1?.kind, .hint)
        XCTAssertEqual(fb1?.rung, 1)

        var turn2 = baseTurn
        turn2.evidence = ["scaffold:attempt-2"]
        let fb2 = TurnFeedback.from(turn: turn2, attempt: 2)
        XCTAssertEqual(fb2?.kind, .scaffold)
        XCTAssertEqual(fb2?.rung, 2)

        var turn3 = baseTurn
        turn3.evidence = ["scaffold:attempt-bridge"]
        let fb3 = TurnFeedback.from(turn: turn3, attempt: 3)
        XCTAssertEqual(fb3?.kind, .bridge)
        XCTAssertEqual(fb3?.rung, 3)

        var turnOk = baseTurn
        turnOk.accepted = true
        turnOk.evidence = ["hit:核心"]
        let fbOk = TurnFeedback.from(turn: turnOk, attempt: 1)
        XCTAssertEqual(fbOk?.kind, .correct)
        XCTAssertEqual(fbOk?.rung, 0)

        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.startLesson(rebuildFromMaterials: false)
        XCTAssertTrue(teacher.started)

        teacher.performQuickClassroomAction(.example)
        XCTAssertEqual(teacher.lastTurnFeedback?.kind, .meta)
        XCTAssertTrue(teacher.sessionMessages.contains(where: { $0.role == "student" && $0.content.contains("举个例子") }))

        if teacher.currentSteps.count >= 3 {
            teacher.jumpToStep(2)
            XCTAssertEqual(teacher.stepIndex, 2)
            XCTAssertNil(teacher.lastTurnFeedback)
            teacher.prevStep()
            XCTAssertEqual(teacher.stepIndex, 1)
        }

        teacher.quizNextWeakNode()
        XCTAssertFalse(teacher.customQuestionPrompt.isEmpty)
        XCTAssertNotNil(teacher.activeNodeQuizID)
        teacher.exitCustomQuiz()
        XCTAssertTrue(teacher.customQuestionPrompt.isEmpty)

        teacher.finishLesson()
        XCTAssertFalse(teacher.started)
        XCTAssertNotNil(teacher.lastSessionSummary)
        XCTAssertGreaterThanOrEqual(teacher.lastSessionSummary?.gradedTurns ?? 0, 1)
    }

    func testStreamingSpeechExtractorAndMicroFirstSegmentSplitting() {
        var extractor = StreamingSpeechExtractor(expectJSON: true)
        let streamChunks = [
            "{\"spe",
            "ech\":\"你抓住了重点，",
            "因为先写库再删缓存能避免脏读！",
            "那如果并发读极高怎么办？\",\"accepted\":true}"
        ]
        var emitted: [String] = []
        for chunk in streamChunks {
            emitted.append(contentsOf: extractor.ingest(delta: chunk))
        }
        emitted.append(contentsOf: extractor.finalize())
        XCTAssertEqual(emitted.first, "你抓住了重点，")
        XCTAssertEqual(emitted.joined(), "你抓住了重点，因为先写库再删缓存能避免脏读！那如果并发读极高怎么办？")

        let commaSentence = "方向已经非常接近了，但是你还要再想一想高并发下读写同时到达时会发生什么？"
        let segments = ColloquialProsodyEngine.splitIntoSpeakableSegments(commaSentence, maxChars: 30)
        XCTAssertEqual(segments.first, "方向已经非常接近了，")
        XCTAssertEqual(segments.joined(), commaSentence)
    }

    @MainActor
    func testObsidianVaultSyncAndWikiLinkGraphBuilder() throws {
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_obsidian_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let teacher = Teacher(persistenceEnabled: false)
        teacher.obsidianVaultPath = tmpVault.path
        if let pack = PreparedMaterialLibrary.all.first {
            teacher.addPreparedMaterial(pack)
        }
        teacher.recordDialogue(role: "student", content: "先写数据库再删缓存才能保证幂等")
        let result = teacher.syncToObsidianVault(silent: true)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.writtenFiles.count, 3)

        let queueFile = result?.writtenFiles.first(where: { $0.contains("01-") && $0.contains("错题队列") })
        XCTAssertNotNil(queueFile)
        if let queueFile {
            let queueMD = try String(contentsOfFile: queueFile, encoding: .utf8)
            XCTAssertTrue(queueMD.contains("只记问题，不记答案"))
            XCTAssertTrue(queueMD.contains("[["))
        }

        // Write a custom note linking back to an existing knowledge node to test bidirectional WikiLink graph extraction
        let courseFolder = ObsidianVaultService.courseFolderURL(for: teacher.currentCourse, vaultPath: tmpVault.path)
        let firstNodeTitle = teacher.currentCourse.knowledgeRoot.children.first?.title ?? teacher.currentCourse.name
        let customNote = courseFolder.appendingPathComponent("测试双链笔记.md")
        try "# 测试双链笔记\n关联节点：[[\(firstNodeTitle)]] 和 [[学习总览]]\n".write(
            to: customNote,
            atomically: true,
            encoding: .utf8
        )

        teacher.refreshObsidianGraph()
        let snap = teacher.graphSnapshot
        XCTAssertGreaterThan(snap.scannedMarkdownCount, 0)
        XCTAssertGreaterThan(snap.totalWikiLinkCount, 0)
        XCTAssertTrue(snap.nodes.contains(where: { $0.kind == .obsidianNote && $0.title == "测试双链笔记" }))
        XCTAssertTrue(snap.edges.contains(where: { $0.kind == .wikilink }))

        let layout = ObsidianVaultService.computeForceDirectedLayout(
            nodes: snap.nodes,
            edges: snap.edges,
            canvasSize: CGSize(width: 800, height: 420)
        )
        XCTAssertEqual(layout.count, snap.nodes.count)
        for (_, pt) in layout {
            XCTAssertFalse(pt.x.isNaN || pt.y.isNaN)
        }
    }

    func testNegationAwareCausalGraderRejectsReversedCausality() {
        let grader = ScriptedGrader()

        // Explicit ignorance / non-understanding should fail even when mentioning expected keyword
        let ignoranceEval = grader.evaluate(answer: "我完全不懂什么是布隆过滤器", expectedKeywords: ["布隆", "过滤器"])
        XCTAssertFalse(ignoranceEval.accepted)
        XCTAssertFalse(ignoranceEval.negatedHits.isEmpty)

        // Direct causal reversal should fail with negated hit recorded
        let reversedEval = grader.evaluate(answer: "缓存穿透不会打到数据库", expectedKeywords: ["数据库", "穿透拦截"])
        XCTAssertFalse(reversedEval.accepted)
        XCTAssertTrue(reversedEval.negatedHits.contains("数据库"))

        // Legitimate negative-polarity scientific / contrast answers must still pass
        let contrastEval = grader.evaluate(
            answer: "不是用加锁阻塞，而是用布隆过滤器前置拦截",
            expectedKeywords: ["布隆", "前置拦截"]
        )
        XCTAssertTrue(contrastEval.accepted)
        XCTAssertTrue(contrastEval.positiveHits.contains("布隆"))

        // Round 1 hardening: "没有符号变化" negates the concept 「符号变化」, so the旧 3 词 rubric
        // must no longer pass on keyword presence alone — it must surface missingConcepts instead.
        let staleMathEval = grader.evaluate(
            answer: "左右两侧导数没有符号变化，所以只是拐点",
            expectedKeywords: ["符号变化", "x^3", "拐点"]
        )
        XCTAssertFalse(staleMathEval.accepted, "否定式「没有符号变化」不得当作命中「符号变化」")
        XCTAssertTrue(staleMathEval.negatedHits.contains("符号变化"))
        XCTAssertFalse(staleMathEval.partialHits.isEmpty)

        // The semantically correct rubric (negative-polarity concept「导数不变号」) must still pass.
        let mathEval = grader.evaluate(
            answer: "左右两侧导数没有符号变化，所以只是拐点",
            expectedKeywords: ["导数不变号", "拐点"]
        )
        XCTAssertTrue(mathEval.accepted)

        let step = LessonStep(
            id: 0,
            phase: "测试一步",
            speech: "为什么需要布隆过滤器？",
            analogySpeech: "就像门口先核对花名册",
            prerequisiteTitle: "前置",
            prerequisiteSpeech: "前置提示",
            caption: "",
            board: [],
            mode: "ask",
            expectedKeywords: ["布隆", "数据库"],
            sampleVoiceAnswers: ["用布隆过滤器拦住不存在的 key，避免请求打到数据库"],
            rightResponse: "抓得很准！你讲清了核心。",
            wrongResponse: "再想想前提和结果。"
        )
        let ctx = LessonContext(
            courseID: "c1",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "缓存穿透本来就不会打到数据库，跟布隆过滤器没关系",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            dialogueHistory: [],
            attemptCount: 1,
            masterySummary: "",
            materialExcerpt: ""
        )
        let turn = ScriptedLessonPolicy(grader: grader, guardian: LessonGuardian()).decide(context: ctx)
        XCTAssertEqual(turn.accepted, false)
        XCTAssertEqual(turn.nextAction, LessonNextAction.listen)
        XCTAssertTrue(turn.evidence.contains(where: { $0.hasPrefix("negated:") }))

        let longIgnorance = LessonContext(
            courseID: "c1",
            courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 1,
            step: step,
            visualLines: [],
            studentAnswer: "虽然之前看了一遍讲义，但我依然完全不懂什么是布隆过滤器",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            dialogueHistory: [],
            attemptCount: 1,
            masterySummary: "",
            materialExcerpt: ""
        )
        let turnLong = ScriptedLessonPolicy(grader: grader, guardian: LessonGuardian()).decide(context: longIgnorance)
        XCTAssertEqual(turnLong.accepted, false)
        XCTAssertTrue(turnLong.evidence.contains(where: { $0.hasPrefix("negated:") }))
    }

    @MainActor
    func testWrongQuestionR1DoesNotLeakAnswerAndAutoEnqueuesAndDismisses() {
        let item = WrongQuestionItem(
            id: "wq-secret",
            code: "W-SECRET",
            scheduleBadge: "今天必清",
            resolved: false,
            question: "为什么删缓存比直接更新缓存更稳妥？",
            gradingCriteria: "秘密采分点_幂等与写多读少",
            options: [
                WrongQuestionOption(letter: "A", text: "幂等", answerValue: "因为删缓存具备幂等性且写多读少更省算力")
            ],
            dueAt: Date().addingTimeInterval(-60)
        )
        let r1Step = SpacedRepetitionScheduler.makeR1ReviewStep(from: item)
        XCTAssertFalse(r1Step.board.joined(separator: "\n").contains("秘密采分点"))
        XCTAssertFalse(r1Step.caption.contains("秘密采分点"))
        XCTAssertFalse(r1Step.wrongResponse.contains("秘密采分点"))

        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.enqueueOrResetWrongQuestion(from: nil, quizNode: teacher.currentCourse.knowledgeRoot.children.first, reason: "三轮未通过")
        XCTAssertFalse(teacher.currentCourse.wrongQuestions.isEmpty)

        if let first = teacher.currentCourse.wrongQuestions.first {
            teacher.dismissWrongQuestion(first)
            XCTAssertTrue(teacher.currentCourse.wrongQuestions.first(where: { $0.id == first.id })?.dismissed == true)
            teacher.restoreWrongQuestion(first)
            XCTAssertTrue(teacher.currentCourse.wrongQuestions.first(where: { $0.id == first.id })?.dismissed == false)
        }

        // Verify new voice classroom commands dispatch cleanly without submitting as wrong rubric answers
        XCTAssertTrue(teacher.tryHandleVoiceClassroomCommand("打开星图"))
        XCTAssertEqual(teacher.activeModule, .knowledgeMap)
    }

    func testPreparedMaterialPacksIncludeRichCausalProseAndWikiLinks() {
        guard let pack = PreparedMaterialLibrary.all.first else {
            XCTFail("Expected non-empty PreparedMaterialLibrary")
            return
        }
        let md = PreparedMaterialLibrary.markdownContent(for: pack)
        XCTAssertTrue(md.contains("因果主链"))
        XCTAssertTrue(md.contains("高频误区与反例警戒"))
        XCTAssertTrue(md.contains("[[\(pack.title)]]"))

        let material = PreparedCourseMaterial(
            name: "\(pack.title).md",
            content: md,
            chapters: pack.chapters
        )
        let steps = MaterialPlanner().buildSteps(materials: [material])
        XCTAssertFalse(steps.isEmpty)
        XCTAssertTrue(steps[0].sourceExcerpt.contains("因果主链") || steps[0].sourceExcerpt.count > 20)
    }

    func testVerificationSandboxRejectsNegatedPredictions() {
        let negated = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "Redis 双写一致性",
            topic: "删缓存与幂等",
            expectedKeywords: ["删缓存", "幂等"],
            prediction: "我觉得删缓存不具备幂等性"
        )
        XCTAssertEqual(negated.predictionMatched, false)
        XCTAssertTrue(negated.traceLines.joined(separator: "\n").contains("否定/因果反转"))

        let affirmed = VerificationSandboxEngine.run(
            category: .coding,
            courseName: "Redis 双写一致性",
            topic: "删缓存与幂等",
            expectedKeywords: ["删缓存", "幂等"],
            prediction: "删缓存具备天然幂等性"
        )
        XCTAssertEqual(affirmed.predictionMatched, true)
    }

    @MainActor
    func testObsidianSyncPreservesDailyUserNotesDialogueAndTwoLevelSubdirs() throws {
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_obsidian_preserve_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let teacher = Teacher(persistenceEnabled: false)
        teacher.obsidianVaultPath = tmpVault.path
        teacher.recordDialogue(role: "student", content: "第一次对话：写库后删缓存配合延迟双删")
        let firstSync = teacher.syncToObsidianVault(silent: true)
        let dailyPath = try XCTUnwrap(firstSync?.writtenFiles.first(where: { $0.contains("笔记-") }))

        var dailyContent = try String(contentsOfFile: dailyPath, encoding: .utf8)
        XCTAssertTrue(dailyContent.contains("第一次对话：写库后删缓存配合延迟双删"))
        dailyContent = dailyContent.replacingOccurrences(
            of: "<!-- 在此区域手写补充与个人反思：同日多次同步会自动保留本节内容 -->",
            with: "- 我的手写反思：重点复盘为什么删除比覆盖更稳妥"
        )
        try dailyContent.write(toFile: dailyPath, atomically: true, encoding: .utf8)

        // Second sync on same day from a fresh session (empty dialogue) must preserve prior dialogue & user notes
        let teacher2 = Teacher(persistenceEnabled: false)
        teacher2.obsidianVaultPath = tmpVault.path
        let secondSync = teacher2.syncToObsidianVault(silent: true)
        let secondDailyPath = try XCTUnwrap(secondSync?.writtenFiles.first(where: { $0.contains("笔记-") }))
        let mergedDaily = try String(contentsOfFile: secondDailyPath, encoding: .utf8)
        XCTAssertTrue(mergedDaily.contains("第一次对话：写库后删缓存配合延迟双删"))
        XCTAssertTrue(mergedDaily.contains("我的手写反思：重点复盘为什么删除比覆盖更稳妥"))

        // 2-level subdirectory discovery inside course folder
        let courseFolder = ObsidianVaultService.courseFolderURL(for: teacher2.currentCourse, vaultPath: tmpVault.path)
        let nestedDir = courseFolder.appendingPathComponent("二级目录", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        let nestedFile = nestedDir.appendingPathComponent("深层归档笔记.md")
        let targetTitle = teacher2.currentCourse.knowledgeRoot.children.first?.title ?? teacher2.currentCourse.name
        try "# 深层归档笔记\n[[\(targetTitle)]]".write(to: nestedFile, atomically: true, encoding: .utf8)

        teacher2.refreshObsidianGraph()
        XCTAssertTrue(teacher2.graphSnapshot.nodes.contains(where: { $0.kind == .obsidianNote && $0.title == "深层归档笔记" }))
    }

    @MainActor
    func testDueWrongQuestionAttempt1MissKeepsActiveUntilAttempt2Passes() {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        let dueItem = WrongQuestionItem(
            id: "wq-r1-retry",
            code: "W-R1",
            scheduleBadge: "今天必清",
            resolved: false,
            question: "为什么并发写后建议删缓存而不是更新缓存？",
            gradingCriteria: "幂等",
            options: [
                WrongQuestionOption(letter: "A", text: "幂等与按需回源", answerValue: "删缓存具备幂等性且按需回源避免旧值覆盖")
            ],
            dueAt: Date().addingTimeInterval(-120),
            streakCount: 0
        )
        var course = teacher.currentCourse
        course.wrongQuestions = [dueItem]
        teacher.currentCourse = course

        teacher.quizWrongQuestion(dueItem)
        XCTAssertEqual(teacher.activeDueWrongQuestionID, dueItem.id)

        // Attempt 1 wrong: nextAction == .listen -> activeDueWrongQuestionID must stay intact
        teacher.answerText = "不太记得为什么了"
        teacher.submitAnswer()
        XCTAssertEqual(teacher.activeDueWrongQuestionID, dueItem.id)
        XCTAssertEqual(teacher.currentCourse.wrongQuestions.first(where: { $0.id == dueItem.id })?.streakCount, 0)

        // Attempt 2 right -> streakCount increments to 1 and activeDueWrongQuestionID clears
        teacher.answerText = "删缓存具备幂等性且按需回源避免旧值覆盖"
        teacher.submitAnswer()
        XCTAssertNil(teacher.activeDueWrongQuestionID)
        XCTAssertEqual(teacher.currentCourse.wrongQuestions.first(where: { $0.id == dueItem.id })?.streakCount, 1)
    }

    @MainActor
    func testBuiltInNoteWorkbenchCreateEditAndLiveGraphBacklinks() throws {
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_builtin_notes_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let teacher = Teacher(persistenceEnabled: false)
        teacher.obsidianVaultPath = tmpVault.path
        teacher.refreshObsidianGraph()

        // 3 core dual-link notes must be populated out of the box
        XCTAssertGreaterThanOrEqual(teacher.builtInNotes.count, 3)
        XCTAssertTrue(teacher.builtInNotes.contains(where: { $0.category == .overview }))
        XCTAssertTrue(teacher.builtInNotes.contains(where: { $0.category == .wrongQueue }))
        XCTAssertTrue(teacher.builtInNotes.contains(where: { $0.category == .dailyReview }))

        let firstChild = teacher.currentCourse.knowledgeRoot.children.first
        let created = teacher.createNewBuiltInNote(title: "缓存雪崩与击穿对比", linkedNode: firstChild)
        XCTAssertNotNil(created)
        XCTAssertTrue(teacher.isEditingBuiltInNote)
        XCTAssertEqual(teacher.builtInNoteDraftTitle, "缓存雪崩与击穿对比")

        teacher.insertWikiLinkIntoDraft("新的自定义概念")
        XCTAssertTrue(teacher.builtInNoteDraftContent.contains("[[新的自定义概念]]"))

        teacher.saveBuiltInNoteDraft()
        XCTAssertFalse(teacher.isEditingBuiltInNote)

        let savedNote = try XCTUnwrap(teacher.builtInNotes.first(where: { $0.title == "缓存雪崩与击穿对比" }))
        XCTAssertEqual(savedNote.category, .conceptCard)
        XCTAssertTrue(savedNote.wikiLinks.contains("新的自定义概念"), "Expected wikiLinks to contain 新的自定义概念, got: \(savedNote.wikiLinks), draftLen=\(teacher.builtInNoteDraftContent.count), filePath=\(savedNote.filePath)")

        // Live Star Graph and backlinks must reflect the newly edited note & its [[WikiLink]]
        let snap = teacher.graphSnapshot
        XCTAssertTrue(snap.nodes.contains(where: { $0.title == "缓存雪崩与击穿对比" }))
        XCTAssertTrue(snap.nodes.contains(where: { $0.title == "新的自定义概念" }))
        let customConceptNode = try XCTUnwrap(snap.nodes.first(where: { $0.title == "新的自定义概念" }))
        XCTAssertTrue(customConceptNode.backlinks.contains("缓存雪崩与击穿对比"), "Expected backlinks to contain 缓存雪崩与击穿对比, got: \(customConceptNode.backlinks), nodeID=\(customConceptNode.id)")

        if let overviewNote = teacher.builtInNotes.first(where: { $0.category == .overview }) {
            XCTAssertTrue(overviewNote.backlinks.contains("缓存雪崩与击穿对比"))
        }
    }

    func testInternalVaultPathIsolationAndLegacyMigration() {
        let defaultPath = ObsidianVaultService.defaultVaultPath()
        XCTAssertTrue(defaultPath.contains("NotesVault") || defaultPath.contains("同桌老师笔记库"))
        XCTAssertFalse(ObsidianVaultService.isLegacyExternalObsidianPath(defaultPath))
        XCTAssertTrue(ObsidianVaultService.isLegacyExternalObsidianPath("/Users/Admin1/Desktop/obsidian/学习笔记"))
        XCTAssertTrue(ObsidianVaultService.isLegacyExternalObsidianPath("/Users/someone/Desktop/obsidian"))
        XCTAssertTrue(ObsidianVaultService.isLegacyExternalObsidianPath("/Users/someone/Documents/Obsidian-同桌老师笔记"))
        XCTAssertFalse(ObsidianVaultService.isLegacyExternalObsidianPath("/Users/someone/Documents/MyStudyNotes"))
    }

    func testMarkdownTagParsingCheckboxToggleAndUnlinkedMentionConversion() throws {
        let md = """
        ---
        tags:
          - 错题复盘
          - 高频考点
        ---

        # 核心机制总纲

        ## 背景介绍
        颜色提示 #FF6B6B 不应该被解析成标签，而 #分布式/缓存 应该解析。

        - [ ] 完成第一轮费曼复述
        - [x] 验证边界条件
        """
        let tags = ObsidianVaultService.extractTags(in: md)
        XCTAssertTrue(tags.contains("错题复盘"))
        XCTAssertTrue(tags.contains("高频考点"))
        XCTAssertTrue(tags.contains("分布式/缓存"))
        XCTAssertFalse(tags.contains("FF6B6B"))
        XCTAssertFalse(tags.contains("核心机制总纲"))
        XCTAssertFalse(tags.contains("背景介绍"))

        let lines = md.components(separatedBy: .newlines)
        let firstTaskIdx = try XCTUnwrap(lines.firstIndex(where: { $0.contains("- [ ] 完成第一轮") }))
        let toggledOnce = ObsidianVaultService.toggleTaskCheckbox(in: md, lineIndex: firstTaskIdx)
        XCTAssertTrue(toggledOnce.contains("- [x] 完成第一轮费曼复述"))
        let toggledTwice = ObsidianVaultService.toggleTaskCheckbox(in: toggledOnce, lineIndex: firstTaskIdx)
        XCTAssertTrue(toggledTwice.contains("- [ ] 完成第一轮费曼复述"))

        // Unlinked mention wrapping & contextual backlinks
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_mentions_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let course = BuiltInCourses.all()[0]
        _ = try ObsidianVaultService.saveBuiltInNote(
            title: "布隆过滤器",
            content: "# 布隆过滤器\n\n防止恶意不存在 Key 穿透到数据库。",
            existingFilePath: nil,
            course: course,
            vaultPath: tmpVault.path
        )
        _ = try ObsidianVaultService.saveBuiltInNote(
            title: "缓存穿透对策",
            content: "# 缓存穿透对策\n\n第一行提到 布隆过滤器 但还没有双链。\n第二行带了 [[布隆过滤器]] 显式双链。",
            existingFilePath: nil,
            course: course,
            vaultPath: tmpVault.path
        )

        let notes = ObsidianVaultService.loadCourseNotes(
            for: course,
            materials: [],
            dialogue: [],
            boardLines: [],
            summary: nil,
            ownership: course.ownership,
            vaultPath: tmpVault.path,
            writeIfMissing: false
        )
        let bloomNote = try XCTUnwrap(notes.first(where: { $0.title == "布隆过滤器" }))
        XCTAssertTrue(bloomNote.backlinks.contains("缓存穿透对策"))
        XCTAssertFalse(bloomNote.backlinkMentions.isEmpty)
        XCTAssertEqual(bloomNote.backlinkMentions.first?.lineNumber, 4)
        XCTAssertFalse(bloomNote.unlinkedMentions.isEmpty)
        XCTAssertEqual(bloomNote.unlinkedMentions.first?.lineNumber, 3)

        let counterNote = try XCTUnwrap(notes.first(where: { $0.title == "缓存穿透对策" }))
        let wrapped = ObsidianVaultService.wrapUnlinkedMention(
            in: counterNote.content,
            noteTitle: "布隆过滤器",
            lineNumber: 3
        )
        XCTAssertTrue(wrapped.contains("第一行提到 [[布隆过滤器]] 但还没有双链"))
    }

    @MainActor
    func testGraphPhysicsEngineFilteringAndDampedSimulation() throws {
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_graph_physics_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let teacher = Teacher(persistenceEnabled: false)
        teacher.obsidianVaultPath = tmpVault.path
        _ = teacher.createNewBuiltInNote(title: "图谱测试笔记", linkedNode: nil, blankTemplate: true)
        teacher.insertWikiLinkIntoDraft("虚拟待建节点")
        teacher.builtInNoteDraftContent += "\n\n#图谱标签验证\n"
        teacher.saveBuiltInNoteDraft()

        let snap = teacher.graphSnapshot
        // Tag nodes exist in snapshot, hidden when showTagNodes == false, visible when toggled true
        XCTAssertTrue(snap.nodes.contains(where: { $0.kind == .tag }))

        var settings = GraphPhysicsSettings()
        settings.showTagNodes = false
        let globalNoTags = GraphPhysicsEngine.filterSnapshot(
            snap,
            scope: .courseGlobal,
            localCenterID: nil,
            localDepth: 1,
            searchQuery: "",
            edgeFilter: .all,
            settings: settings
        )
        XCTAssertFalse(globalNoTags.nodes.contains(where: { $0.kind == .tag }))

        settings.showTagNodes = true
        let globalWithTags = GraphPhysicsEngine.filterSnapshot(
            snap,
            scope: .courseGlobal,
            localCenterID: nil,
            localDepth: 1,
            searchQuery: "",
            edgeFilter: .all,
            settings: settings
        )
        XCTAssertTrue(globalWithTags.nodes.contains(where: { $0.kind == .tag }))

        // Local 1-hop neighborhood filtering around the created note
        let centerNoteNode = try XCTUnwrap(snap.nodes.first(where: { $0.title == "图谱测试笔记" }))
        let local1Hop = GraphPhysicsEngine.filterSnapshot(
            snap,
            scope: .localNeighborhood,
            localCenterID: centerNoteNode.id,
            localDepth: 1,
            searchQuery: "",
            edgeFilter: .all,
            settings: settings
        )
        XCTAssertTrue(local1Hop.nodes.contains(where: { $0.id == centerNoteNode.id }))
        XCTAssertLessThanOrEqual(local1Hop.nodes.count, globalWithTags.nodes.count)

        // Damped spring simulation produces finite coordinates inside canvas bounds
        let state = GraphSimulationState()
        let seeded = GraphPhysicsEngine.seedPositions(
            for: globalNoTags.nodes,
            edges: globalNoTags.edges,
            canvasSize: CGSize(width: 720, height: 480)
        )
        state.positions = seeded.positions
        state.velocities = seeded.velocities
        for _ in 0..<20 {
            let energy = GraphPhysicsEngine.stepSimulation(
                state: state,
                nodes: globalNoTags.nodes,
                edges: globalNoTags.edges,
                canvasSize: CGSize(width: 720, height: 480),
                settings: settings
            )
            XCTAssertFalse(energy.isNaN)
        }
        for node in globalNoTags.nodes {
            let pt = try XCTUnwrap(state.positions[node.id])
            XCTAssertFalse(pt.x.isNaN || pt.y.isNaN)
            XCTAssertGreaterThanOrEqual(pt.x, 0)
            XCTAssertGreaterThanOrEqual(pt.y, 0)
        }
    }

    func testBuildAllCoursesGraphGlobalScopeAndCrossCourseLinks() throws {
        let tmpVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("onebyone_global_graph_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpVault) }

        let allCourses = Array(BuiltInCourses.all().prefix(2))
        XCTAssertEqual(allCourses.count, 2)

        _ = try ObsidianVaultService.saveBuiltInNote(
            title: "跨学科统一复盘",
            content: "# 跨学科统一复盘\n\n关联双链：[[\(allCourses[1].knowledgeRoot.title)]]",
            existingFilePath: nil,
            course: allCourses[0],
            vaultPath: tmpVault.path
        )

        let globalSnap = ObsidianVaultService.buildAllCoursesGraph(
            courses: allCourses,
            materialsByCourse: [:],
            vaultPath: tmpVault.path
        )
        XCTAssertTrue(globalSnap.nodes.contains(where: { $0.id == allCourses[0].knowledgeRoot.id }))
        XCTAssertTrue(globalSnap.nodes.contains(where: { $0.id == allCourses[1].knowledgeRoot.id }))
        XCTAssertTrue(globalSnap.nodes.contains(where: { $0.title == "跨学科统一复盘" }))
        let crossEdgeExists = globalSnap.edges.contains(where: {
            ($0.sourceID == "obs::跨学科统一复盘" && $0.targetID == allCourses[1].knowledgeRoot.id)
                || ($0.targetID == "obs::跨学科统一复盘" && $0.sourceID == allCourses[1].knowledgeRoot.id)
        })
        XCTAssertTrue(crossEdgeExists)
    }

    func testGraphPhysicsSettingsDefaultsAndObsidianHelpers() throws {
        let defaults = GraphPhysicsSettings()
        XCTAssertEqual(defaults.nodeSizeScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(defaults.linkThicknessScale, 1.0, accuracy: 0.0001)
        XCTAssertFalse(defaults.showArrows)
        XCTAssertFalse(defaults.showDotGrid)

        let course = BuiltInCourses.redisCourse()
        let snap = ObsidianVaultService.buildGraphSnapshot(
            for: course,
            materials: [],
            vaultPath: NSTemporaryDirectory()
        )
        XCTAssertFalse(snap.nodes.isEmpty)

        let canvasSize = CGSize(width: 720, height: 480)
        let sim = GraphSimulationState()
        let seeded = GraphPhysicsEngine.seedPositions(
            for: snap.nodes,
            edges: snap.edges,
            canvasSize: canvasSize
        )
        sim.positions = seeded.positions
        sim.velocities = seeded.velocities

        for _ in 0..<30 {
            let energy = GraphPhysicsEngine.stepSimulation(
                state: sim,
                nodes: snap.nodes,
                edges: snap.edges,
                canvasSize: canvasSize,
                settings: defaults
            )
            XCTAssertFalse(energy.isNaN)
        }
        for node in snap.nodes {
            let pt = try XCTUnwrap(sim.positions[node.id])
            XCTAssertFalse(pt.x.isNaN || pt.y.isNaN)
            XCTAssertGreaterThanOrEqual(pt.x, 0)
            XCTAssertLessThanOrEqual(pt.x, canvasSize.width)
            XCTAssertGreaterThanOrEqual(pt.y, 0)
            XCTAssertLessThanOrEqual(pt.y, canvasSize.height)
        }

        let fit = GraphPhysicsEngine.computeFitTransform(
            positions: sim.positions,
            canvasSize: canvasSize
        )
        XCTAssertFalse(fit.zoom.isNaN || fit.pan.width.isNaN || fit.pan.height.isNaN)
        XCTAssertGreaterThanOrEqual(fit.zoom, 0.55)
        XCTAssertLessThanOrEqual(fit.zoom, 1.6)

        let order = GraphPhysicsEngine.buildGrowthOrder(nodes: snap.nodes, edges: snap.edges)
        XCTAssertEqual(order.count, snap.nodes.count)
        XCTAssertEqual(Set(order).count, snap.nodes.count)
        if let root = snap.nodes.first(where: { $0.kind == .root }) {
            XCTAssertEqual(order.first, root.id)
        }
    }
}

final class CloudLLMProviderPresetsTests: XCTestCase {
    func testCatalogPresetsHaveValidEndpointsAndMainstreamModels() throws {
        let presets = CloudLLMProviderCatalog.allPresets
        let expectedIDs = [
            "deepseek", "anthropic", "zhipu", "qwen", "kimi",
            "openai", "gemini", "ollama", "local-8787", "custom"
        ]
        XCTAssertEqual(Set(presets.map(\.id)).count, presets.count)
        for expectedID in expectedIDs {
            XCTAssertNotNil(CloudLLMProviderCatalog.preset(id: expectedID), "Missing preset \(expectedID)")
        }

        for preset in presets where !CloudLLMProviderCatalog.isCustomPreset(preset.id) {
            let url = try XCTUnwrap(URL(string: preset.endpointURL), "Invalid endpoint URL for \(preset.id)")
            XCTAssertTrue(isSecureOrLoopback(url), "Insecure non-loopback endpoint for \(preset.id): \(preset.endpointURL)")
            XCTAssertFalse(preset.models.isEmpty, "Expected non-empty models for \(preset.id)")
            XCTAssertFalse(preset.defaultModelID.isEmpty, "Expected non-empty defaultModelID for \(preset.id)")
            XCTAssertTrue(
                preset.models.contains(where: { $0.id == preset.defaultModelID }),
                "Default model \(preset.defaultModelID) missing from \(preset.id) models"
            )
            XCTAssertEqual(Set(preset.models.map(\.id)).count, preset.models.count, "Duplicate model IDs in \(preset.id)")
            for model in preset.models {
                XCTAssertFalse(model.id.isEmpty)
                XCTAssertFalse(model.displayName.isEmpty)
                XCTAssertFalse(model.summary.isEmpty)
            }
        }

        // Verify vendor-specific endpoints, protocols, and official mainstream models
        let deepseek = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "deepseek"))
        XCTAssertEqual(deepseek.protocolKind, .openAICompatible)
        XCTAssertEqual(deepseek.endpointURL, "https://api.deepseek.com/chat/completions")
        XCTAssertTrue(deepseek.requiresAPIKey)
        XCTAssertEqual(deepseek.defaultModelID, "deepseek-flash")
        XCTAssertTrue(deepseek.models.contains(where: { $0.id == "deepseek-flash" && $0.displayName.contains("DeepSeek-V4.1-Flash") }))
        XCTAssertTrue(deepseek.models.contains(where: { $0.id == "deepseek-v4-pro" }))
        let deepseekURL = try XCTUnwrap(URL(string: deepseek.endpointURL))
        XCTAssertEqual(
            RemoteAgentLessonPolicy.resolvedModelName(rawModel: "deepseek-v4.1-flash", url: deepseekURL, preset: deepseek),
            "deepseek-flash"
        )

        let anthropic = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "anthropic"))
        XCTAssertEqual(anthropic.protocolKind, .anthropicMessages)
        XCTAssertEqual(anthropic.endpointURL, "https://api.anthropic.com/v1/messages")
        XCTAssertTrue(anthropic.requiresAPIKey)
        XCTAssertTrue(anthropic.models.contains(where: { $0.id == "claude-sonnet-5-5" }))
        XCTAssertTrue(anthropic.models.contains(where: { $0.id == "claude-haiku-5-5" }))
        XCTAssertTrue(anthropic.models.contains(where: { $0.id == "claude-opus-5-5" }))

        let zhipu = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "zhipu"))
        XCTAssertTrue(zhipu.models.contains(where: { $0.id == "glm-4.7-flash" }))
        XCTAssertTrue(zhipu.models.contains(where: { $0.id == "glm-5.3" }))

        let qwen = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "qwen"))
        XCTAssertEqual(qwen.endpointURL, "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
        XCTAssertTrue(qwen.models.contains(where: { $0.id == "qwen3.8-flash" }))

        let kimi = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "kimi"))
        XCTAssertEqual(kimi.endpointURL, "https://api.moonshot.cn/v1/chat/completions")
        XCTAssertTrue(kimi.models.contains(where: { $0.id == "kimi-k3.1-pro-highspeed" }))

        let openai = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "openai"))
        XCTAssertEqual(openai.endpointURL, "https://api.openai.com/v1/chat/completions")
        XCTAssertTrue(openai.models.contains(where: { $0.id == "gpt-6-luna" }))

        let gemini = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "gemini"))
        XCTAssertEqual(gemini.endpointURL, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")
        XCTAssertTrue(gemini.models.contains(where: { $0.id == "gemini-3.8-flash" }))

        let ollama = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "ollama"))
        XCTAssertEqual(ollama.endpointURL, "http://127.0.0.1:11434/v1/chat/completions")
        XCTAssertFalse(ollama.requiresAPIKey)
        XCTAssertTrue(ollama.models.contains(where: { $0.id == "qwen3:8b" }))

        let local8787 = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: CloudLLMProviderCatalog.local8787PresetID))
        XCTAssertEqual(local8787.protocolKind, .localBackendGateway)
        XCTAssertTrue(local8787.models.contains(where: { $0.id == "glm-4.7-flash" }))
        XCTAssertTrue(local8787.models.contains(where: { $0.id == "glm-5.3-flash" }))
        XCTAssertFalse(local8787.models.contains(where: { $0.id == "glm-4.5-flash" }))

        let custom = CloudLLMProviderCatalog.customPreset
        XCTAssertTrue(CloudLLMProviderCatalog.isCustomPreset(custom.id))
        XCTAssertTrue(custom.endpointURL.isEmpty)
        XCTAssertTrue(custom.models.isEmpty)
    }

    func testMatchingPresetInferenceAndVoiceSettingsBackwardsCompatibleCodable() throws {
        // Legacy JSON without llmProviderID must decode cleanly and infer preset from endpoint URL
        let legacyJSON = """
        {
          "lessonProviderMode": "remote_agent",
          "agentTurnEndpoint": "",
          "llmEndpoint": "https://api.deepseek.com/chat/completions",
          "llmModel": "deepseek-flash"
        }
        """
        let legacyDecoded = try JSONDecoder().decode(VoiceSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacyDecoded.llmProviderID, "")
        XCTAssertEqual(legacyDecoded.activeLLMProviderPreset.id, "deepseek")
        XCTAssertTrue(legacyDecoded.validationErrors().isEmpty)

        // Explicit llmProviderID round-trips through Codable and trims in sanitized()
        var modern = VoiceSettings()
        modern.lessonProviderMode = .remoteAgent
        modern.llmProviderID = "  anthropic  "
        modern.llmEndpoint = "https://api.anthropic.com/v1/messages"
        modern.llmModel = "claude-sonnet-5-5"
        modern.llmAPIKey = "sk-ant-test-key"
        let clean = modern.sanitized()
        XCTAssertEqual(clean.llmProviderID, "anthropic")
        let encoded = try JSONEncoder().encode(clean)
        let decodedModern = try JSONDecoder().decode(VoiceSettings.self, from: encoded)
        XCTAssertEqual(decodedModern.llmProviderID, "anthropic")
        XCTAssertEqual(decodedModern.activeLLMProviderPreset.id, "anthropic")
        XCTAssertTrue(decodedModern.validationErrors().isEmpty)

        // Endpoint inference cases
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "http://127.0.0.1:8787/v1/lesson/turn",
                llmEndpoint: "https://api.deepseek.com/chat/completions",
                llmProviderID: "deepseek"
            ).id,
            "local-8787"
        )
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "https://remote-agent.example.com/v1/lesson/turn",
                llmEndpoint: "",
                llmProviderID: ""
            ).id,
            "custom"
        )
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "",
                llmEndpoint: "https://api.openai.com/v1/chat/completions",
                llmProviderID: "custom"
            ).id,
            "custom"
        )
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "",
                llmEndpoint: "http://localhost:11434/v1/chat/completions",
                llmProviderID: ""
            ).id,
            "ollama"
        )
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "",
                llmEndpoint: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
                llmProviderID: ""
            ).id,
            "gemini"
        )

        // Custom Anthropic-compatible proxy resolves to .anthropicMessages protocol even when preset matches custom
        XCTAssertEqual(
            CloudLLMProviderCatalog.resolvedProtocol(
                agentTurnEndpoint: "",
                llmEndpoint: "https://claude-proxy.example.com/v1/messages",
                llmProviderID: ""
            ),
            .anthropicMessages
        )
        XCTAssertEqual(
            CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "",
                llmEndpoint: "https://claude-proxy.example.com/v1/messages",
                llmProviderID: ""
            ).id,
            "custom"
        )
    }

    func testAnthropicMessagesRequestResponseAndSSEParsing() throws {
        let anthropicURL = try XCTUnwrap(URL(string: "https://api.anthropic.com/v1/messages"))
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent
        settings.llmProviderID = "anthropic"
        settings.llmEndpoint = anthropicURL.absoluteString
        settings.llmModel = "claude-sonnet-5-5"
        settings.agentTurnEndpoint = ""

        // History intentionally begins with tutor (assistant) and ends with student (user)
        // to verify Anthropic leading-assistant trimming and consecutive user message merging.
        let history = [
            DialogueEntry(role: "tutor", content: "先回顾一下前情"),
            DialogueEntry(role: "student", content: "第一次尝试：缓存会过期"),
            DialogueEntry(role: "tutor", content: "再想想并发写时的顺序"),
            DialogueEntry(role: "student", content: "补充一句：先更新数据库")
        ]
        let context = LessonContext(
            courseID: "redis",
            courseName: "Redis 一致性",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0,
            stepCount: 3,
            step: nil,
            visualLines: ["双写一致性"],
            studentAnswer: "先更新数据库再删除缓存",
            customQuiz: nil,
            dueWrongQuestionID: nil,
            useDynamicLLM: false,
            dialogueHistory: history,
            attemptCount: 2
        )

        let built = RemoteAgentLessonPolicy.makeGatewayURLRequest(
            url: anthropicURL,
            context: context,
            settings: settings,
            apiKey: "sk-ant-secret-123",
            stream: true
        )
        XCTAssertEqual(built.protocolKind, .anthropicMessages)
        XCTAssertEqual(built.modelName, "claude-sonnet-5-5")
        XCTAssertEqual(built.request.value(forHTTPHeaderField: "x-api-key"), "sk-ant-secret-123")
        XCTAssertEqual(built.request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        XCTAssertNil(built.request.value(forHTTPHeaderField: "Authorization"))

        let bodyData = try XCTUnwrap(built.request.httpBody)
        let bodyJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertEqual(bodyJSON["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(bodyJSON["stream"] as? Bool, true)
        XCTAssertFalse((bodyJSON["system"] as? String ?? "").isEmpty)

        let messages = try XCTUnwrap(bodyJSON["messages"] as? [[String: String]])
        XCTAssertFalse(messages.isEmpty)
        XCTAssertEqual(messages.first?["role"], "user")
        XCTAssertFalse(messages.contains(where: { $0["role"] == "system" }))
        for idx in 1..<messages.count {
            XCTAssertNotEqual(messages[idx - 1]["role"], messages[idx]["role"], "Anthropic messages must strictly alternate roles")
        }
        let lastContent = messages.last?["content"] ?? ""
        XCTAssertTrue(lastContent.contains("先更新数据库"))
        XCTAssertTrue(lastContent.contains("先更新数据库再删除缓存"))

        // Non-streaming Anthropic /v1/messages JSON parsing
        let nonStreamJSON = """
        {
          "id": "msg_01",
          "type": "message",
          "role": "assistant",
          "content": [
            {"type": "thinking", "thinking": "internal"},
            {"type": "text", "text": "{\\"speech\\":\\"答到点子上啦！\\","},
            {"type": "text", "text": "\\"accepted\\":true}"}
          ],
          "usage": {"input_tokens": 120, "output_tokens": 45}
        }
        """
        let extracted = try XCTUnwrap(
            RemoteAgentLessonPolicy.extractGatewayTextAndTokens(
                from: Data(nonStreamJSON.utf8),
                protocolKind: .anthropicMessages
            )
        )
        XCTAssertEqual(extracted.text, "{\"speech\":\"答到点子上啦！\",\"accepted\":true}")
        XCTAssertEqual(extracted.totalTokens, 165)

        // Streaming Anthropic SSE parsing + StreamingSpeechExtractor integration
        XCTAssertNil(
            RemoteAgentLessonPolicy.extractSSEDelta(
                fromPayload: #"{"type":"message_start","message":{"id":"msg_1"}}"#,
                protocolKind: .anthropicMessages
            )
        )
        XCTAssertNil(
            RemoteAgentLessonPolicy.extractSSEDelta(
                fromPayload: #"{"type":"ping"}"#,
                protocolKind: .anthropicMessages
            )
        )
        let ssePayloads = [
            #"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":"{\"speech\":\""}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"你抓住了重点，"}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"删除缓存具备幂等性！\"}"}}"#
        ]
        var extractor = StreamingSpeechExtractor(expectJSON: true)
        var emittedClauses: [String] = []
        for payload in ssePayloads {
            if let delta = RemoteAgentLessonPolicy.extractSSEDelta(fromPayload: payload, protocolKind: .anthropicMessages) {
                emittedClauses.append(contentsOf: extractor.ingest(delta: delta))
            }
        }
        emittedClauses.append(contentsOf: extractor.finalize())
        XCTAssertEqual(emittedClauses.first, "你抓住了重点，")
        XCTAssertEqual(emittedClauses.joined(), "你抓住了重点，删除缓存具备幂等性！")

        // Probe request & error formatting for Anthropic vs OpenAI GPT-6
        let probeReq = RemoteAgentDiagnostics.makeProbeRequest(
            url: anthropicURL,
            settings: settings,
            apiKey: "sk-ant-secret-123",
            protocolKind: .anthropicMessages,
            modelName: "claude-sonnet-5-5"
        )
        XCTAssertEqual(probeReq.value(forHTTPHeaderField: "x-api-key"), "sk-ant-secret-123")
        XCTAssertEqual(probeReq.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        let err401 = RemoteAgentDiagnostics.formatProbeHTTPError(
            statusCode: 401,
            presetLabel: "Claude",
            endpointURL: anthropicURL.absoluteString,
            modelName: "claude-sonnet-5-5",
            responseData: Data(#"{"error":{"message":"invalid x-api-key"}}"#.utf8)
        )
        XCTAssertTrue(err401.contains("Claude"))
        XCTAssertTrue(err401.contains("401"))
        XCTAssertTrue(err401.contains("invalid x-api-key"))

        let openaiURL = try XCTUnwrap(URL(string: "https://api.openai.com/v1/chat/completions"))
        var openaiSettings = VoiceSettings()
        openaiSettings.llmProviderID = "openai"
        openaiSettings.llmEndpoint = openaiURL.absoluteString
        openaiSettings.llmModel = "gpt-6-luna"
        let openaiBuilt = RemoteAgentLessonPolicy.makeGatewayURLRequest(
            url: openaiURL,
            context: context,
            settings: openaiSettings,
            apiKey: "sk-openai-123",
            stream: false
        )
        XCTAssertEqual(openaiBuilt.request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-openai-123")
        let openaiBody = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: XCTUnwrap(openaiBuilt.request.httpBody)) as? [String: Any]
        )
        XCTAssertNotNil(openaiBody["max_completion_tokens"])
        XCTAssertNil(openaiBody["temperature"])
    }

    @MainActor
    func testPresetSwitchingValidationAndSettingsViewSmoke() throws {
        var settings = VoiceSettings()
        settings.lessonProviderMode = .remoteAgent

        // Switch to DeepSeek preset: auto-populates endpoint + default model, collapses advanced overrides
        let deepseek = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "deepseek"))
        settings.applyCloudProviderPreset(deepseek)
        XCTAssertEqual(settings.llmProviderID, "deepseek")
        XCTAssertEqual(settings.llmEndpoint, "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(settings.llmModel, "deepseek-flash")
        XCTAssertEqual(settings.agentTurnEndpoint, "")
        XCTAssertFalse(settings.prefersExpandedRemoteAdvancedOptions)
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // Switch to Claude preset: requires API key when Anthropic /v1/messages is active
        let anthropic = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "anthropic"))
        settings.applyCloudProviderPreset(anthropic)
        XCTAssertEqual(settings.llmProviderID, "anthropic")
        XCTAssertEqual(settings.llmEndpoint, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(settings.llmModel, "claude-sonnet-5-5")
        XCTAssertFalse(settings.prefersExpandedRemoteAdvancedOptions)
        XCTAssertFalse(settings.validationErrors().isEmpty)
        settings.llmAPIKey = "sk-ant-valid-key"
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // Switch to local 8787 gateway: populates agentTurnEndpoint, replaces incompatible Anthropic llmEndpoint, expands advanced overrides
        let local8787 = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: CloudLLMProviderCatalog.local8787PresetID))
        settings.applyCloudProviderPreset(local8787)
        XCTAssertEqual(settings.llmProviderID, "local-8787")
        XCTAssertEqual(settings.agentTurnEndpoint, "http://127.0.0.1:8787/v1/lesson/turn")
        XCTAssertEqual(settings.llmEndpoint, "https://open.bigmodel.cn/api/paas/v4/chat/completions")
        XCTAssertEqual(settings.llmModel, "glm-4.7-flash")
        XCTAssertTrue(settings.prefersExpandedRemoteAdvancedOptions)
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // Switch to Ollama preset: clears agentTurnEndpoint, sets localhost:11434, valid without API key
        let ollama = try XCTUnwrap(CloudLLMProviderCatalog.preset(id: "ollama"))
        settings.llmAPIKey = ""
        settings.applyCloudProviderPreset(ollama)
        XCTAssertEqual(settings.llmProviderID, "ollama")
        XCTAssertEqual(settings.agentTurnEndpoint, "")
        XCTAssertEqual(settings.llmEndpoint, "http://127.0.0.1:11434/v1/chat/completions")
        XCTAssertEqual(settings.llmModel, "qwen3:8b")
        XCTAssertFalse(settings.prefersExpandedRemoteAdvancedOptions)
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // Switch to custom preset: preserves manual URL/model and expands advanced overrides
        settings.agentTurnEndpoint = ""
        settings.llmEndpoint = "https://my-gateway.example.com/v1/chat/completions"
        settings.llmModel = "my-custom-model"
        settings.applyCloudProviderPreset(CloudLLMProviderCatalog.customPreset)
        XCTAssertEqual(settings.llmProviderID, "custom")
        XCTAssertEqual(settings.llmEndpoint, "https://my-gateway.example.com/v1/chat/completions")
        XCTAssertEqual(settings.llmModel, "my-custom-model")
        XCTAssertTrue(settings.prefersExpandedRemoteAdvancedOptions)
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // Smoke-check Teacher preset persistence & VoiceSettingsView instantiation
        let teacher = Teacher(persistenceEnabled: false)
        var next = teacher.voiceSettings
        next.lessonProviderMode = .remoteAgent
        next.applyCloudProviderPreset(deepseek)
        teacher.saveVoiceSettings(next)
        XCTAssertEqual(teacher.voiceSettings.activeLLMProviderPreset.id, "deepseek")
        XCTAssertEqual(teacher.voiceSettings.llmModel, "deepseek-flash")
        let settingsView = VoiceSettingsView(teacher: teacher)
        XCTAssertEqual(settingsView.teacher.voiceSettings.llmProviderID, "deepseek")
    }

    func testBreezeServerSnapshotDetectionAndPreferenceOrder() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("breeze-detect-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let appSupportRoot = tempDir.appendingPathComponent("AppSupportBreeze", isDirectory: true)
        let workspaceRoot = tempDir.appendingPathComponent("WorkspaceRepo", isDirectory: true)
        let workspaceCache = workspaceRoot.appendingPathComponent("work/BreezeMLX/cache", isDirectory: true)

        func writeSyntheticSnapshot(in cacheRoot: URL, weightsSize: Int) throws -> URL {
            let repoDir = BreezeServer.hubRepoFolder(in: cacheRoot)
            let snapDir = BreezeServer.snapshotDirectory(in: cacheRoot)
            let refsDir = repoDir.appendingPathComponent("refs", isDirectory: true)
            let audioTokDir = snapDir.appendingPathComponent("audio_tokenizer", isDirectory: true)
            try fm.createDirectory(at: refsDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: audioTokDir, withIntermediateDirectories: true)
            try BreezeServer.breezeRevision.write(to: refsDir.appendingPathComponent("main"), atomically: true, encoding: .utf8)
            try Data("{}".utf8).write(to: snapDir.appendingPathComponent("config.json"))
            try Data("{}".utf8).write(to: snapDir.appendingPathComponent("model.safetensors.index.json"))
            try Data("{}".utf8).write(to: snapDir.appendingPathComponent("tokenizer.json"))
            try Data("audio".utf8).write(to: audioTokDir.appendingPathComponent("model.safetensors"))
            try Data(repeating: 0x41, count: weightsSize).write(to: snapDir.appendingPathComponent("model.safetensors"))
            return snapDir
        }

        // Too-small main weights must be rejected as incomplete
        let incompleteSnap = try writeSyntheticSnapshot(in: workspaceCache, weightsSize: 8)
        XCTAssertFalse(BreezeServer.isCompleteModelSnapshot(incompleteSnap, minimumMainWeightsBytes: 32, fileManager: fm))
        XCTAssertNil(
            BreezeServer.resolveExistingModelCacheRoot(
                projectRoot: workspaceRoot,
                appSupportRoot: appSupportRoot,
                minimumMainWeightsBytes: 32,
                fileManager: fm
            )
        )

        // Valid workspace dev cache is discovered when AppSupport cache is absent
        let validWorkspaceSnap = try writeSyntheticSnapshot(in: workspaceCache, weightsSize: 64)
        XCTAssertTrue(BreezeServer.isCompleteModelSnapshot(validWorkspaceSnap, minimumMainWeightsBytes: 32, fileManager: fm))
        XCTAssertEqual(
            BreezeServer.resolveExistingModelCacheRoot(
                projectRoot: workspaceRoot,
                appSupportRoot: appSupportRoot,
                minimumMainWeightsBytes: 32,
                fileManager: fm
            )?.standardizedFileURL,
            workspaceCache.standardizedFileURL
        )

        // When user downloads into AppSupport, AppSupport takes precedence over workspace dev cache
        _ = try writeSyntheticSnapshot(in: appSupportRoot, weightsSize: 64)
        XCTAssertEqual(
            BreezeServer.resolveExistingModelCacheRoot(
                projectRoot: workspaceRoot,
                appSupportRoot: appSupportRoot,
                minimumMainWeightsBytes: 32,
                fileManager: fm
            )?.standardizedFileURL,
            appSupportRoot.standardizedFileURL
        )
    }

    @MainActor
    func testVoiceModelDownloadManagerURLsAndSettingsRoundTrip() throws {
        XCTAssertEqual(VoiceModelDownloadManager.defaultFiles.count, 14)
        XCTAssertGreaterThan(VoiceModelDownloadManager.totalExpectedBytes, 4_000_000_000)

        let mirrorURL = VoiceModelDownloadManager.downloadURL(
            for: "config.json",
            source: .hfMirror,
            serverBaseURL: ""
        )
        XCTAssertEqual(
            mirrorURL?.absoluteString,
            "https://hf-mirror.com/mlx-community/Breeze-TTS-2-mlx-8bit/resolve/\(BreezeServer.breezeRevision)/config.json"
        )

        let hfURL = VoiceModelDownloadManager.downloadURL(
            for: "/audio_tokenizer/model.safetensors",
            source: .huggingface,
            serverBaseURL: ""
        )
        XCTAssertEqual(
            hfURL?.absoluteString,
            "https://huggingface.co/mlx-community/Breeze-TTS-2-mlx-8bit/resolve/\(BreezeServer.breezeRevision)/audio_tokenizer/model.safetensors"
        )

        let hostedFileURL = VoiceModelDownloadManager.downloadURL(
            for: "model.safetensors",
            source: .serverHosted,
            serverBaseURL: "https://tutor.example.com/"
        )
        XCTAssertEqual(hostedFileURL?.absoluteString, "https://tutor.example.com/v1/tts/model/files/model.safetensors")
        XCTAssertEqual(
            VoiceModelDownloadManager.manifestURL(serverBaseURL: "https://tutor.example.com/")?.absoluteString,
            "https://tutor.example.com/v1/tts/model/manifest"
        )
        XCTAssertNil(VoiceModelDownloadManager.downloadURL(for: "config.json", source: .serverHosted, serverBaseURL: ""))
        XCTAssertNil(VoiceModelDownloadManager.manifestURL(serverBaseURL: "not a url"))

        XCTAssertEqual(
            VoiceModelDownloadManager.effectiveServerBaseURL(
                explicit: "https://custom-cdn.example.com/",
                agentTurnEndpoint: "https://api.example.com/v1/lesson/turn",
                cloudTTSEndpoint: "https://tts.example.com/v1/tts/speech"
            ),
            "https://custom-cdn.example.com"
        )
        XCTAssertEqual(
            VoiceModelDownloadManager.effectiveServerBaseURL(
                explicit: "",
                agentTurnEndpoint: "https://api.example.com:8443/v1/lesson/turn",
                cloudTTSEndpoint: ""
            ),
            "https://api.example.com:8443"
        )

        // Backwards-compatible decoding without new voiceModel* keys
        let legacyJSON = Data(#"{"style":"温柔清晰","baseURL":"http://127.0.0.1:8080"}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(VoiceSettings.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.voiceModelSource, "hf_mirror")
        XCTAssertEqual(decodedLegacy.voiceModelServerURL, "")

        // Validation for server-hosted model URL
        var settings = VoiceSettings()
        settings.voiceModelSource = VoiceModelDownloadSource.serverHosted.rawValue
        settings.voiceModelServerURL = "  http://remote.example.com:8787  "
        let clean = settings.sanitized()
        XCTAssertEqual(clean.voiceModelServerURL, "http://remote.example.com:8787")
        XCTAssertFalse(clean.validationErrors().isEmpty)

        settings.voiceModelServerURL = "https://tutor.example.com"
        XCTAssertTrue(settings.validationErrors().isEmpty)
        settings.voiceModelServerURL = "http://127.0.0.1:8787"
        XCTAssertTrue(settings.validationErrors().isEmpty)

        // GitHub / Gitee release mirror URL & validation
        let defaultReleaseURL = VoiceModelDownloadManager.downloadURL(
            for: "config.json",
            source: .githubRelease,
            serverBaseURL: ""
        )
        XCTAssertEqual(
            defaultReleaseURL?.absoluteString,
            "https://github.com/knnybb/oneByone/releases/latest/download/config.json"
        )
        let customMirrorURL = VoiceModelDownloadManager.downloadURL(
            for: "audio_tokenizer/model.safetensors",
            source: .githubRelease,
            serverBaseURL: "https://gitee.com/knnybb/oneByone/releases/download/v0.3/"
        )
        XCTAssertEqual(
            customMirrorURL?.absoluteString,
            "https://gitee.com/knnybb/oneByone/releases/download/v0.3/audio_tokenizer/model.safetensors"
        )

        // Local directory import into targetCacheRoot
        let fm = FileManager.default
        let tempBase = fm.temporaryDirectory.appendingPathComponent("breeze_import_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempBase) }
        let srcSnapshot = tempBase.appendingPathComponent("downloaded_bundle/Breeze-TTS-2-mlx-8bit", isDirectory: true)
        let dstCache = tempBase.appendingPathComponent("dst_cache", isDirectory: true)
        try fm.createDirectory(at: srcSnapshot.appendingPathComponent("audio_tokenizer", isDirectory: true), withIntermediateDirectories: true)
        try Data("{\"model_type\":\"breeze_tts\"}".utf8).write(to: srcSnapshot.appendingPathComponent("config.json"))
        try Data("{}".utf8).write(to: srcSnapshot.appendingPathComponent("model.safetensors.index.json"))
        try Data("{}".utf8).write(to: srcSnapshot.appendingPathComponent("tokenizer.json"))
        try Data("audio".utf8).write(to: srcSnapshot.appendingPathComponent("audio_tokenizer/model.safetensors"))
        try Data("weights-payload-12345".utf8).write(to: srcSnapshot.appendingPathComponent("model.safetensors"))

        let imported = VoiceModelDownloadManager.shared.importLocalModelDirectory(
            from: tempBase.appendingPathComponent("downloaded_bundle", isDirectory: true),
            targetCacheRoot: dstCache,
            minimumMainWeightsBytes: 10
        )
        XCTAssertTrue(imported)
        let resolvedDstSnap = BreezeServer.snapshotDirectory(in: dstCache)
        XCTAssertTrue(BreezeServer.isCompleteModelSnapshot(resolvedDstSnap, minimumMainWeightsBytes: 10))
    }

    func testScriptedGraderParityPriorHitsFillersProtectiveAndSynonyms() {
        let grader = ScriptedGrader()

        // 1. Multi-turn R4 partial-hit carryover via priorHits
        let turn1 = grader.evaluate(answer: "因为先更新数据库", expectedKeywords: ["先改库", "再删缓存"])
        XCTAssertFalse(turn1.accepted)
        XCTAssertEqual(turn1.positiveHits, ["先改库"])

        let turn2 = grader.evaluate(
            answer: "然后再删除缓存",
            expectedKeywords: ["先改库", "再删缓存"],
            priorHits: turn1.positiveHits
        )
        XCTAssertTrue(turn2.accepted)
        XCTAssertEqual(turn2.carriedHits, ["先改库"])
        XCTAssertEqual(turn2.positiveHits, ["再删缓存"])

        // 2. Filler-tolerant matching & protective prefixes
        let fillerEval = grader.evaluate(answer: "函数值必须等于这个极限", expectedKeywords: ["函数值等于极限"])
        XCTAssertTrue(fillerEval.accepted)

        let protectiveEval = grader.evaluate(answer: "这样能防止旧值覆盖并且写多读少", expectedKeywords: ["旧值覆盖", "写多读少"])
        XCTAssertTrue(protectiveEval.accepted)
        XCTAssertTrue(protectiveEval.negatedHits.isEmpty)
    }

    func testPlatformStateSyncRemoteHTTPSAndNonDestructiveMerge() {
        var settings = VoiceSettings()
        settings.agentTurnEndpoint = "https://tutor.example.com/v1/lesson/turn"
        let syncURL = PlatformStateStore.defaultSyncEndpoint(settings: settings)
        XCTAssertEqual(syncURL?.absoluteString, "https://tutor.example.com/v1/state/sync")

        var customCourse = BuiltInCourses.all()[0]
        customCourse.id = "custom-local"
        customCourse.name = "Local Course"

        var local = PersistedPlatformState(
            selectedCourseID: "course-a",
            voiceReplyMode: .pushToTalk,
            enabledModulesByCourse: ["course-a": [.current], "course-local": [.current, .notes]],
            customCourses: [customCourse],
            dialogueByCourse: ["course-local": [TranscriptEntry(role: "student", content: "本地笔记")]],
            errorGeneByCourse: ["course-local": ["partial": 2]],
            stateSyncVersion: 1
        )
        local.stateSyncVersion = 1

        let server = PersistedPlatformState(
            selectedCourseID: "course-server",
            voiceReplyMode: .autoHandsFree,
            enabledModulesByCourse: ["course-a": [.current, .files]],
            customCourses: [],
            dialogueByCourse: ["course-server": [TranscriptEntry(role: "tutor", content: "云端")]],
            errorGeneByCourse: ["course-server": ["causal_reversal": 1]],
            stateSyncVersion: 3
        )

        let merged = PlatformStateStore.mergePersistedStates(local: local, server: server)
        XCTAssertEqual(merged.selectedCourseID, "course-server")
        XCTAssertEqual(merged.stateSyncVersion, 3)
        XCTAssertEqual(merged.enabledModulesByCourse["course-a"], [LearningModule.current, .files])
        XCTAssertEqual(merged.enabledModulesByCourse["course-local"], [LearningModule.current, .notes])
        XCTAssertEqual(merged.dialogueByCourse["course-local"]?.first?.content, "本地笔记")
        XCTAssertEqual(merged.errorGeneByCourse["course-local"]?["partial"], 2)
        XCTAssertEqual(merged.customCourses.map(\.id), ["custom-local"])
    }
}
