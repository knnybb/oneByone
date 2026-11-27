import XCTest
import AppKit
import SwiftUI
@testable import TutorVoiceKit

/// Round 5 / Phase 5 独立 UI 与前端改造门禁（严格对照 #66 第 1 项全部要求）：
/// 1) ObsidianGraphNode 新字段（dueAt / reviewIntervalDays / errorGeneCount / errorGeneSummary / isDueForReview）
///    及 ObsidianVaultService.buildGraphSnapshot(..., errorGene:) + Teacher.refreshObsidianGraph() 刷新
/// 2) ErrorGeneCatalog.localizedTitle / practicePrompt 全中文无下划线 + Teacher.practiceErrorGene(_:) 触发反例追问
/// 3) MaterialKnowledgeParser.extractKeyPropositions & extractVocabCandidates 从任意材料真实抽词与命题
/// 4) VerificationSandboxEngine.suggestedPredictions 非单一硬编码 + .art / .custom 随课程主题动态分叉
/// 5) Teacher.shareScreen() 注入 sharedWorkbenchContext 至 buildMaterialExcerpt()、
///    学科实验室动态绑定 currentCourse（dynamicCoursePropositions / materialDerivedVocabCards / matchesClassicScenario / suggestedSandboxPredictions）、
///    EchoIsolationStatus.studentFriendlyLabel 全枚举友好文案与 SwiftUI 关键视图冒烟构建
final class Round5UIGateTests: XCTestCase {

    // MARK: - 1. ObsidianGraphNode SRS / 错因字段与 buildGraphSnapshot 映射

    @MainActor
    func testObsidianGraphNodeMemoryAndErrorFieldsArePopulatedAndRefreshed() throws {
        var course = BuiltInCourses.redisCourse()
        let pastDue = Date().addingTimeInterval(-7200)
        // 给首个叶子节点设置到期复习时间与间隔天数
        let leafID = try XCTUnwrap(mutateFirstLeaf(in: &course.knowledgeRoot) { leaf in
            leaf.mastery = .needsReview
            leaf.dueAt = pastDue
            leaf.reviewStreak = 1
            leaf.reviewIntervalDays = 3
        })

        let snapshot = ObsidianVaultService.buildGraphSnapshot(
            for: course,
            materials: [],
            vaultPath: NSTemporaryDirectory(),
            errorGene: ["causal_reversal": 3, "partial_omission": 1]
        )

        let leafGraphNode = try XCTUnwrap(snapshot.nodes.first { $0.linkedNodeID == leafID && $0.kind == .leaf })
        XCTAssertTrue(leafGraphNode.isDueForReview, "过期节点必须标记 isDueForReview = true")
        XCTAssertEqual(leafGraphNode.dueAt?.timeIntervalSince1970 ?? 0, pastDue.timeIntervalSince1970, accuracy: 1.0)
        XCTAssertEqual(leafGraphNode.reviewIntervalDays, 3)
        XCTAssertEqual(leafGraphNode.errorGeneCount, 4, "待清错节点应汇总课程累计错因计数")
        XCTAssertFalse(leafGraphNode.errorGeneSummary.isEmpty, "待清错节点应填充中文化 errorGeneSummary")
        XCTAssertTrue(
            leafGraphNode.errorGeneSummary.contains("因果说反"),
            "errorGeneSummary 应展示中文标签而非 raw snake_case，实际=\(leafGraphNode.errorGeneSummary)"
        )

        // 未来未到期节点不得误报 isDueForReview
        var futureNode = leafGraphNode
        futureNode.dueAt = Date().addingTimeInterval(86400 * 4)
        XCTAssertFalse(futureNode.isDueForReview)

        // Teacher 上更新节点状态并触发错因后，graphSnapshot 必须同步反映
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        guard let idx = teacher.courses.firstIndex(where: { $0.id == course.id }) else {
            return XCTFail("未找到内置课程 \(course.id)")
        }
        teacher.selectCourse(at: idx)
        teacher.updateNodeMastery(nodeID: leafID, to: .needsReview)
        teacher.customQuestionPrompt = "为什么必须先改数据库再删缓存？"
        teacher.customExpectedKeywords = ["数据库"]
        teacher.answerText = "绝对不会更新数据库"
        teacher.submitAnswer()

        let refreshedRoot = try XCTUnwrap(teacher.graphSnapshot.nodes.first { $0.kind == .root })
        XCTAssertGreaterThanOrEqual(refreshedRoot.errorGeneCount, 1)
        XCTAssertTrue(refreshedRoot.errorGeneSummary.contains("因果说反"))
    }

    // MARK: - 2. ErrorGeneCatalog 中文化与 Teacher.practiceErrorGene

    @MainActor
    func testErrorGeneCatalogLocalizationAndTeacherPracticeErrorGeneFlow() {
        let keys = [
            "causal_reversal",
            "reversed_causality",
            "concept_confusion",
            "concept_miss",
            "misconception",
            "missing_prerequisite",
            "missing_premise",
            "incomplete_recall",
            "partial_omission",
            "partial",
            "negation_slip",
            "overgeneralization",
            "confusion",
            "off_topic"
        ]
        for key in keys {
            let title = ErrorGeneCatalog.localizedTitle(for: key)
            XCTAssertFalse(title.isEmpty, "\(key) 中文标签不得为空")
            XCTAssertFalse(title.contains("_"), "\(key) 标题不得透出下划线黑话，实际=\(title)")

            let prompt = ErrorGeneCatalog.practicePrompt(for: key, courseName: "高并发缓存设计")
            XCTAssertFalse(prompt.isEmpty)
            XCTAssertFalse(prompt.contains(key), "专项练习话术不得原样暴露英文键 \(key)，实际=\(prompt)")
            XCTAssertTrue(prompt.contains("高并发缓存设计"))
        }

        let summary = ErrorGeneCatalog.summary(from: ["causal_reversal": 3, "concept_confusion": 2, "none": 5])
        XCTAssertTrue(summary.contains("因果说反"))
        XCTAssertTrue(summary.contains("概念混淆"))
        XCTAssertFalse(summary.contains("causal_reversal"))
        XCTAssertFalse(summary.contains("none"))

        // Teacher.practiceErrorGene(_:) 必须拉起专项反例问答与黑板提示
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline
        teacher.practiceErrorGene("causal_reversal")
        XCTAssertTrue(teacher.started)
        XCTAssertTrue(teacher.customQuestionPrompt.contains("因果说反"))
        XCTAssertFalse(teacher.customExpectedKeywords.isEmpty)
        XCTAssertTrue(teacher.currentBoard.joined(separator: "\n").contains("因果说反"))
        XCTAssertTrue(teacher.sessionMessages.last?.content.contains("因果说反") == true)
    }

    // MARK: - 3. MaterialKnowledgeParser 动态抽命题与抽词条

    func testMaterialKnowledgeParserExtractsPropositionsAndVocabFromArbitraryMaterial() {
        let material = """
        # Quantum Double-Slit Interference
        - **Wave-Particle Duality**: Coherence length determines whether interference fringes remain visible on the screen.
        - **Which-Path Detector**: Because observing the electron's path collapses coherence, the interference pattern disappears immediately.
        - 如果降低测量粒子路径的精度，干涉条纹反而会重新浮现，这说明信息获取与相干性存在互斥代价。
        - 「相干长度」决定了两束电子波能否在探测器上形成稳定的明暗干涉条纹。
        """

        let propositions = MaterialKnowledgeParser.extractKeyPropositions(from: material, limit: 6)
        XCTAssertGreaterThanOrEqual(propositions.count, 3)
        XCTAssertTrue(
            propositions.contains { $0.contains("干涉") || $0.lowercased().contains("coherence") },
            "应提取出含因果逻辑的真实命题，实际=\(propositions)"
        )
        XCTAssertFalse(propositions.contains { $0.contains("**") || $0.contains("[[") })

        let vocab = MaterialKnowledgeParser.extractVocabCandidates(from: material, limit: 10)
        XCTAssertGreaterThanOrEqual(vocab.count, 4)
        let terms = Set(vocab.map { $0.term.lowercased() })
        XCTAssertTrue(terms.contains("quantum") || terms.contains("coherence") || terms.contains("interference"))
        XCTAssertTrue(vocab.allSatisfy { !$0.context.isEmpty }, "每个抽词结果都要携带上下文例句")
    }

    // MARK: - 4. R5 VerificationSandboxEngine.suggestedPredictions 与 .art / .custom 分叉

    func testVerificationSandboxSuggestedPredictionsAndArtCustomDynamicBranching() {
        // suggestedPredictions 必须紧扣课程主题与关键词，不能对不同课题吐相同模板
        let physicsPreds = VerificationSandboxEngine.suggestedPredictions(
            category: .science,
            courseName: "量子力学基础",
            topic: "双缝干涉实验",
            expectedKeywords: ["相干性", "观测坍缩"]
        )
        let rustPreds = VerificationSandboxEngine.suggestedPredictions(
            category: .coding,
            courseName: "Rust 所有权模型",
            topic: "借用检查器",
            expectedKeywords: ["可变借用独占", "生命周期"]
        )
        XCTAssertEqual(physicsPreds.count, 3)
        XCTAssertEqual(rustPreds.count, 3)
        XCTAssertNotEqual(physicsPreds, rustPreds)
        XCTAssertTrue(physicsPreds.joined(separator: "\n").contains("相干性"))
        XCTAssertTrue(rustPreds.joined(separator: "\n").contains("可变借用独占"))

        // .art 经典莫奈 vs 通用透视构图双分支验证
        let monetOk = VerificationSandboxEngine.run(
            category: .art,
            courseName: "印象派与构图",
            topic: "莫奈日出",
            expectedKeywords: ["冷暖", "明度"],
            prediction: "太阳和背景蓝雾几乎等明度，全靠冷暖色温同时对比产生震颤感"
        )
        let monetWrong = VerificationSandboxEngine.run(
            category: .art,
            courseName: "印象派与构图",
            topic: "莫奈日出",
            expectedKeywords: ["冷暖", "明度"],
            prediction: "太阳因为纯粹黑白亮度最高最刺眼才发光"
        )
        XCTAssertEqual(monetOk.predictionMatched, true)
        XCTAssertEqual(monetWrong.predictionMatched, false)
        XCTAssertNotEqual(monetOk.traceLines, monetWrong.traceLines)

        let genericArtOk = VerificationSandboxEngine.run(
            category: .art,
            courseName: "建筑速写实训",
            topic: "一点透视灭点",
            expectedKeywords: ["视平线", "灭点"],
            prediction: "所有纵深平行线都在视平线的灭点处收敛，强化主视觉纵深"
        )
        let genericArtMiss = VerificationSandboxEngine.run(
            category: .art,
            courseName: "建筑速写实训",
            topic: "一点透视灭点",
            expectedKeywords: ["视平线", "灭点"],
            prediction: "透视怎么画都无所谓，平均画开也不影响主体焦点"
        )
        XCTAssertEqual(genericArtOk.predictionMatched, true)
        XCTAssertEqual(genericArtMiss.predictionMatched, false)
        XCTAssertTrue(genericArtOk.traceLines.joined(separator: "\n").contains("视平线与灭点收敛"))

        // .custom 动态反例推演：必须基于 courseName / topic / expectedKeywords 区分成立与无条件妄断
        let customPass = VerificationSandboxEngine.run(
            category: .custom,
            courseName: "博弈论基础",
            topic: "纳什均衡稳定性",
            expectedKeywords: ["单方面偏离", "最优反应"],
            prediction: "只有每个参与者都坚持最优反应策略，任何单方面偏离都会让自身收益下降"
        )
        let customUnconditional = VerificationSandboxEngine.run(
            category: .custom,
            courseName: "博弈论基础",
            topic: "纳什均衡稳定性",
            expectedKeywords: ["单方面偏离", "最优反应"],
            prediction: "无需满足条件，只要单方面偏离和最优反应词出现就一定成立"
        )
        XCTAssertEqual(customPass.predictionMatched, true)
        XCTAssertEqual(customUnconditional.predictionMatched, false)
        XCTAssertNotEqual(customPass.traceLines, customUnconditional.traceLines)
    }

    // MARK: - 5. Teacher.shareScreen() 注入、学科实验室动态适配与 EchoIsolationStatus 友好文案

    @MainActor
    func testTeacherShareScreenDynamicLabsAndStudentFriendlyAudioLabels() throws {
        let teacher = Teacher(persistenceEnabled: false)
        teacher.voiceSettings.lessonProviderMode = .scriptedOffline

        // 切到一个非经典固定例题的自定义物理课程并导入材料，验证 9 大学科实验室不硬编码旧题
        teacher.createCustomCourse(
            name: "热力学第二定律",
            category: .science,
            topic: "克劳修斯表述与熵增",
            keyPointsRaw: "孤立系统熵增，可逆卡诺循环",
            selectedModules: [.current, .knowledgeMap, .formulaLab, .vocabTest]
        )
        let thermoText = """
        # 克劳修斯表述与熵增
        因为热量无法自发从低温物体传向高温物体而不引起其他变化，所以孤立系统熵增不可逆。
        - **Entropy Increase**: Total entropy in an isolated adiabatic process never decreases over time.
        - 「可逆卡诺循环」是热机效率达到理论上限的理想边界条件。
        """
        let thermoChapters = MaterialKnowledgeParser.deriveChapters(fileName: "thermodynamics.md", content: thermoText)
        teacher.appendMaterial(
            PreparedCourseMaterial(name: "thermodynamics.md", content: thermoText, chapters: thermoChapters),
            toastText: "已导入热力学讲义"
        )

        // 不得错误匹配微积分 x³ 经典场景
        XCTAssertFalse(
            teacher.matchesClassicScenario(courseIDs: ["science-calculus"], keywords: ["x^3", "x³", "导数", "拐点"]),
            "热力学课程不应误触发 x³ 微积分经典实验室"
        )
        XCTAssertFalse(teacher.dynamicCoursePropositions.isEmpty, "应从当前课程步骤或讲义生成动态命题列表")
        XCTAssertTrue(
            teacher.dynamicCoursePropositions.contains { $0.conclusion.contains("熵") || $0.title.contains("热力学") || $0.conclusion.contains("热量") },
            "动态命题需绑定当前新课内容，实际=\(teacher.dynamicCoursePropositions.map(\.title))"
        )
        XCTAssertFalse(teacher.materialDerivedVocabCards.isEmpty, "应从导入材料动态抽出词卡")
        XCTAssertTrue(
            teacher.materialDerivedVocabCards.contains { $0.word.lowercased() == "entropy" || $0.word.contains("卡诺") || $0.word.lowercased() == "adiabatic" },
            "动态词卡需源于材料，实际=\(teacher.materialDerivedVocabCards.map(\.word))"
        )

        // suggestedSandboxPredictions 随当前热力学课程动态变化
        let sandboxChips = teacher.suggestedSandboxPredictions
        XCTAssertEqual(sandboxChips.count, 3)

        // shareScreen() 必须捕获工作台/模块/节点/可见板书并注入 buildMaterialExcerpt()
        teacher.activeModule = .knowledgeMap
        teacher.publishBoard(lines: ["公式：ΔS >= 0", "边界：孤立绝热系统"], revealIndex: 2, scheduleReveal: false)
        teacher.shareScreen()

        XCTAssertFalse(teacher.sharedWorkbenchContext.isEmpty)
        XCTAssertTrue(teacher.sharedWorkbenchContext.contains("热力学第二定律"))
        XCTAssertTrue(teacher.sharedWorkbenchContext.contains(LearningModule.knowledgeMap.displayTitle))
        XCTAssertTrue(teacher.sharedWorkbenchContext.contains("ΔS >= 0"))
        let excerpt = teacher.buildMaterialExcerpt()
        XCTAssertTrue(excerpt.contains("[共享当前右侧工作台画面]"))
        XCTAssertTrue(excerpt.contains("热力学第二定律"))

        // EchoIsolationStatus 全分支必须提供无黑话的学生友好文案，同时保留原 rawValue 兼容
        let statuses: [EchoIsolationStatus] = [
            .voiceProcessingSharedEngine,
            .hardwareAECWithExternalPlayback,
            .unavailable,
            .unprobed
        ]
        for st in statuses {
            XCTAssertFalse(st.rawValue.isEmpty)
            let label = st.studentFriendlyLabel
            XCTAssertFalse(label.isEmpty)
            XCTAssertFalse(label.contains("VoiceProcessingIO"))
            XCTAssertFalse(label.contains("AEC"))
            XCTAssertFalse(label.contains("RMS"))
        }

        // SwiftUI 关键视图宿主渲染（安装 View 状态图，零告警零崩溃）
        _ = NSHostingView(rootView: KnowledgeGraphView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: LiveVerificationSandboxCard(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: VoiceSettingsView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: StageView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: MaterialView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: FormulaLabView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: VocabTestView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: MusicTheoryView(teacher: teacher)).fittingSize
        _ = NSHostingView(rootView: SongPracticeView(teacher: teacher)).fittingSize
    }

    // MARK: - Helpers

    @discardableResult
    private func mutateFirstLeaf(in node: inout KnowledgeNode, transform: (inout KnowledgeNode) -> Void) -> String? {
        if node.children.isEmpty {
            transform(&node)
            return node.id
        }
        for i in node.children.indices {
            if let hit = mutateFirstLeaf(in: &node.children[i], transform: transform) {
                return hit
            }
        }
        return nil
    }
}
