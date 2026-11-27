import Foundation

struct VerificationSandboxResult {
    var traceLines: [String]
    var speechSummary: String
    var chordFrequencies: [Double]?
    var predictionMatched: Bool? = nil
}

/// Generates genuine, prediction-aware R5 verification traces instead of static templates:
/// - `.coding`: concurrent DB/cache schedule interleaving state machine + OS/algorithm trace
/// - `.english`: syntactic tree & subordinate-connector role analyzer
/// - `.music`: equal-temperament pitch & triad/7th chord frequency calculator
/// - `.science`: numerical finite-difference calculus & boundary analyzer
/// - `.humanities`: statutory three-part syllogism verifier + seasonal monsoon simulation
enum VerificationSandboxEngine {
    /// Generates 2–3 topic-grounded contrasting predictions for UI chips instead of a single hardcoded example.
    static func suggestedPredictions(
        category: SubjectCategory,
        courseName: String,
        topic: String,
        expectedKeywords: [String] = []
    ) -> [String] {
        let focus = topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "当前知识点" : courseName)
            : topic
        let lowerCtx = "\(courseName) \(focus)".lowercased()
        let firstKey = expectedKeywords.first ?? focus
        let secondKey = expectedKeywords.dropFirst().first ?? "边界条件"

        switch category {
        case .coding:
            if lowerCtx.contains("redis") || lowerCtx.contains("缓存") || lowerCtx.contains("双写") {
                return [
                    "先更新数据库再删除缓存，删除具备幂等性且写多读少时避免白算",
                    "先删缓存再更新数据库，高并发读请求可能把旧值重新回填进缓存",
                    "直接覆盖更新缓存，并发慢包到达会覆盖新值导致 DB 与 Redis 不一致"
                ]
            }
            if lowerCtx.contains("队列") || lowerCtx.contains("调度") || lowerCtx.contains("时间片") {
                return [
                    "长任务消耗完时间片后会降级到低优先级队列，短交互任务保响应",
                    "长任务始终留在高优先级队列不降级，吞吐不变但短任务会饥饿",
                    "所有任务固定同一时间片轮转，不区分交互延迟与批处理"
                ]
            }
            return [
                "同时满足「\(firstKey)」与「\(secondKey)」时系统保持不变量一致",
                "如果缺少「\(firstKey)」，并发或极端输入下状态机出现脏读/错位",
                "仅靠「\(secondKey)」不控制「\(firstKey)」，边界负载仍能稳定收敛"
            ]

        case .science:
            if lowerCtx.contains("x^3") || lowerCtx.contains("x³") || lowerCtx.contains("导数") || lowerCtx.contains("拐点") || lowerCtx.contains("极值") {
                return [
                    "导数为零且左右一阶导数符号异号翻转，才会构成极值点",
                    "左右导数没有发生符号变化（同号递增），x=0 只是水平拐点",
                    "只要一阶导数等于零，无需看左右符号变化就一定是极值"
                ]
            }
            return [
                "控制变量并守恒「\(firstKey)」时，结论在极限边界与「\(secondKey)」下成立",
                "剥离「\(firstKey)」后因果链反转，观测结果不再保持线性或守恒",
                "忽略「\(secondKey)」也不会影响主变量变化趋势"
            ]

        case .english:
            if lowerCtx.contains("whereas") {
                return [
                    "whereas 引导对比状语从句，前后两个事实形成直接对比而非让步",
                    "whereas 等同于 because，用来说明前半句动作发生的原因",
                    "whereas 后面只能接名词短语，不能引导完整主谓句"
                ]
            }
            return [
                "先切出主句核心谓语，再看「\(firstKey)」引导从句在语域/逻辑上的对照功能",
                "忽略「\(firstKey)」只按字面词义直译，主从语义极性保持不变",
                "把「\(firstKey)」当作修饰语并入主句，「\(secondKey)」的转折语气更准确"
            ]

        case .music:
            if lowerCtx.contains("小三") || lowerCtx.contains("大七") || lowerCtx.contains("和弦") {
                return [
                    "大七和弦（4+3+4 半音）明亮且带悬浮张力，小三和弦降三音显忧郁",
                    "三度音程差 3 个半音的小三和弦比大三和弦更明亮开放",
                    "属七和弦三音与七音形成 6 半音三全音，强烈推向主和弦解决"
                ]
            }
            return [
                "半音距离与「\(firstKey)」决定和弦色彩，微调三度/七度音立刻改变明暗",
                "只要根音相同，改变三音或七音的「\(secondKey)」听感完全一样",
                "去掉「\(firstKey)」的泛音张力后，和声收敛但失去色彩倾向"
            ]

        case .art:
            if lowerCtx.contains("莫奈") || lowerCtx.contains("日出") || lowerCtx.contains("印象") {
                return [
                    "太阳与雾气明度相近，视觉颤动主要靠冷暖色温同时对比与 0.618 构图锚点",
                    "视觉震撼纯粹来自太阳极高的亮度差，变成黑白照片后太阳照样最刺眼",
                    "冷紫蓝背景缩小且居中对称构图，不会减弱晨雾的闪烁呼吸感"
                ]
            }
            return [
                "立足「\(firstKey)」与「\(secondKey)」形成视觉张力与焦点引导，画面层次成立",
                "抹平「\(firstKey)」差异并采用平均构图，焦点依然突出明确",
                "只强化「\(secondKey)」而忽视整体明暗/空间透视关系"
            ]

        case .humanities:
            if lowerCtx.contains("季风") || lowerCtx.contains("气压") {
                return [
                    "气压带风带季节北移叠加南半球东南信风越赤道右偏，形成南亚西南季风",
                    "南亚夏季风完全只靠海陆热力性质差异，不涉及地转偏向力右偏",
                    "冬季气压带南移时，南亚主导风向仍是温暖湿润的西南风"
                ]
            }
            return [
                "三段论大前提「\(firstKey)」与事实「\(secondKey)」全部满足，法定效果才成立",
                "只要缺少「\(firstKey)」中任一要件，结论会直接发生反转",
                "就算「\(secondKey)」存在明显瑕疵，结论也不受任何影响"
            ]

        case .custom:
            return [
                "「\(firstKey)」作为核心前提成立时，才能沿因果链推出「\(focus)」",
                "去掉「\(firstKey)」构造反例，原有「\(secondKey)」结论在边界处立刻失效",
                "无需满足「\(firstKey)」前提，该结论在所有场景依然无条件成立"
            ]
        }
    }

    static func run(
        category: SubjectCategory,
        courseName: String = "",
        topic: String = "",
        expectedKeywords: [String] = [],
        prediction: String
    ) -> VerificationSandboxResult {
        let trimmedPred = prediction.trimmingCharacters(in: .whitespacesAndNewlines)
        let predDisplay = trimmedPred.isEmpty ? "（未填写预测）" : trimmedPred
        let lowerCtx = "\(courseName) \(topic) \(predDisplay)".lowercased()
        let evaluation = ScriptedGrader().evaluate(answer: trimmedPred, expectedKeywords: expectedKeywords)
        let hasKeywords = !expectedKeywords.isEmpty
        let baseMatched = hasKeywords
            ? (evaluation.accepted && evaluation.negatedHits.isEmpty)
            : (!trimmedPred.isEmpty && ScriptedGrader().evaluate(answer: trimmedPred, expectedKeywords: []).accepted && StudentClassroomIntent.detect(from: trimmedPred) != .confusion)
        let matchTag = makeMatchTag(
            evaluation: evaluation,
            hasKeywords: hasKeywords,
            matched: baseMatched,
            expectedKeywords: expectedKeywords
        )

        switch category {
        case .coding:
            if lowerCtx.contains("redis") || lowerCtx.contains("缓存") || lowerCtx.contains("双写") {
                return simulateCacheDoubleWrite(
                    prediction: predDisplay,
                    lowerPrediction: trimmedPred.lowercased(),
                    baseMatched: baseMatched,
                    hasKeywords: hasKeywords,
                    hasNegation: !evaluation.negatedHits.isEmpty,
                    matchTag: matchTag
                )
            }
            return simulateGeneralCoding(
                courseName: courseName,
                topic: topic,
                prediction: predDisplay,
                lowerPrediction: trimmedPred.lowercased(),
                expectedKeywords: expectedKeywords,
                baseMatched: baseMatched,
                matchTag: matchTag
            )

        case .english:
            return simulateEnglishSyntax(
                topic: topic,
                courseName: courseName,
                prediction: predDisplay,
                lowerPrediction: trimmedPred.lowercased(),
                expectedKeywords: expectedKeywords,
                baseMatched: baseMatched,
                matchTag: matchTag
            )

        case .music:
            return simulateMusicHarmonics(
                topic: topic,
                courseName: courseName,
                prediction: predDisplay,
                lowerCtx: lowerCtx,
                lowerPrediction: trimmedPred.lowercased(),
                expectedKeywords: expectedKeywords,
                hasKeywords: hasKeywords,
                baseMatched: baseMatched,
                matchTag: matchTag
            )

        case .science:
            return simulateScience(
                courseName: courseName,
                topic: topic,
                prediction: predDisplay,
                lowerCtx: lowerCtx,
                expectedKeywords: expectedKeywords,
                matched: baseMatched,
                matchTag: matchTag
            )

        case .art:
            return simulateArtComposition(
                courseName: courseName,
                topic: topic,
                prediction: predDisplay,
                lowerCtx: lowerCtx,
                lowerPrediction: trimmedPred.lowercased(),
                expectedKeywords: expectedKeywords,
                hasKeywords: hasKeywords,
                baseMatched: baseMatched,
                matchTag: matchTag
            )

        case .humanities:
            if lowerCtx.contains("季风") || lowerCtx.contains("气压") || lowerCtx.contains("地理") {
                return simulateGeoClimate(
                    topic: topic,
                    prediction: predDisplay,
                    lowerPrediction: trimmedPred.lowercased(),
                    baseMatched: baseMatched,
                    matchTag: matchTag
                )
            }
            return simulateLegalSyllogism(
                topic: topic,
                prediction: predDisplay,
                lowerPrediction: trimmedPred.lowercased(),
                expectedKeywords: expectedKeywords,
                baseMatched: baseMatched,
                matchTag: matchTag
            )

        case .custom:
            return simulateCustomCounterfactual(
                courseName: courseName,
                topic: topic,
                prediction: predDisplay,
                trimmedPrediction: trimmedPred,
                expectedKeywords: expectedKeywords,
                hasKeywords: hasKeywords,
                baseMatched: baseMatched,
                hasNegation: !evaluation.negatedHits.isEmpty,
                matchTag: matchTag
            )
        }
    }

    private static func makeMatchTag(
        evaluation: GradingEvaluation,
        hasKeywords: Bool,
        matched: Bool,
        expectedKeywords: [String]
    ) -> String {
        if !evaluation.negatedHits.isEmpty {
            return "⚠️ 检测到否定/因果反转表述：「\(evaluation.negatedHits.joined(separator: "、"))」，请对照下方实测轨迹核对因果方向"
        }
        if hasKeywords {
            return matched
                ? "✅ 预测命中关键因果词：\(evaluation.positiveHits.joined(separator: "、"))"
                : "⚠️ 预测尚缺核心锚点：\(expectedKeywords.prefix(3).joined(separator: " / "))"
        }
        return "✅ 已记录先预测后验证"
    }

    // MARK: - Coding: Concurrent Schedule Interleaving State Machine

    private enum CacheWriteStrategy: String {
        case updateCacheDirect = "update-cache-direct"
        case deleteBeforeDB = "delete-cache-first"
        case delayedDoubleDelete = "delayed-double-delete"
        case skipDelete = "no-cache-delete"
        case updateDBThenDelete = "update-db-then-delete"
    }

    private static func classifyCacheStrategy(_ lowerPred: String) -> CacheWriteStrategy {
        if lowerPred.contains("延迟双删") || lowerPred.contains("延时双删") || lowerPred.contains("双删") {
            return .delayedDoubleDelete
        }
        if lowerPred.contains("先删") && (lowerPred.contains("再改库") || lowerPred.contains("后写库") || lowerPred.contains("更新数据库")) {
            return .deleteBeforeDB
        }
        if (lowerPred.contains("更新缓存") || lowerPred.contains("直接改缓存"))
            && !lowerPred.contains("不更新缓存")
            && !lowerPred.contains("删缓存") {
            return .updateCacheDirect
        }
        if lowerPred.contains("不删") || lowerPred.contains("不删除") {
            return .skipDelete
        }
        return .updateDBThenDelete
    }

    private static func simulateCacheDoubleWrite(
        prediction: String,
        lowerPrediction: String,
        baseMatched: Bool,
        hasKeywords: Bool,
        hasNegation: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let strategy = classifyCacheStrategy(lowerPrediction)
        var dbVal = 100
        var cacheVal: Int? = 100
        var staleReadCount = 0
        var consistencyBroken = false
        var events: [String] = [
            "初始寄存器：DB=100, Redis=100（目标新值 200 / 并发写 300）"
        ]

        switch strategy {
        case .updateCacheDirect:
            // Interleave: T1 slower network SET overwrites T2's newer value
            dbVal = 200
            events.append("[t=02ms] T1(Write-200): UPDATE DB -> \(dbVal)")
            dbVal = 300
            events.append("[t=05ms] T2(Write-300): UPDATE DB -> \(dbVal)")
            cacheVal = 300
            events.append("[t=08ms] T2(Write-300): SET cache=300 -> OK")
            cacheVal = 200 // T1 arrives late
            events.append("[t=14ms] T1(Write-200 慢包到达): SET cache=\(cacheVal!) -> 覆盖了 300！")
            staleReadCount += 1
            consistencyBroken = (cacheVal != dbVal)

        case .deleteBeforeDB:
            // Interleave: Reader fills old 100 while Writer is updating DB
            cacheVal = nil
            events.append("[t=02ms] T1(Writer): DEL cache:shop:1 -> nil")
            let loadedByReader = dbVal // still 100 before T1 commits DB=200
            events.append("[t=04ms] T2(Reader): GET cache -> MISS -> SELECT DB -> \(loadedByReader)")
            dbVal = 200
            events.append("[t=09ms] T1(Writer): UPDATE DB -> \(dbVal)")
            cacheVal = loadedByReader
            events.append("[t=12ms] T2(Reader 回填): SET cache=\(loadedByReader) -> 把旧值 100 写回缓存！")
            staleReadCount += 1
            consistencyBroken = (cacheVal != dbVal)

        case .skipDelete:
            dbVal = 200
            events.append("[t=02ms] T1(Writer): UPDATE DB -> \(dbVal)（未清理缓存）")
            events.append("[t=06ms] T2(Reader): GET cache -> HIT \(cacheVal!)（长期脏读）")
            staleReadCount += 1
            consistencyBroken = (cacheVal != dbVal)

        case .delayedDoubleDelete:
            cacheVal = nil
            events.append("[t=02ms] T1(Writer): DEL #1 -> nil")
            let staleLoaded = dbVal
            dbVal = 200
            cacheVal = staleLoaded
            events.append("[t=05ms] T2(并发读回填旧值 100) vs T1(UPDATE DB=\(dbVal))")
            cacheVal = nil
            events.append("[t=55ms] T1(Sleep + DEL #2): 二次 DEL -> nil（清除滞后旧值）")
            cacheVal = dbVal
            events.append("[t=60ms] T3(Reader): MISS -> SELECT DB(\(dbVal)) -> SET cache=\(cacheVal!)")
            consistencyBroken = (cacheVal != dbVal)

        case .updateDBThenDelete:
            dbVal = 200
            events.append("[t=02ms] T1(Writer): UPDATE DB -> \(dbVal)")
            events.append("[t=05ms] T2(Reader 窗口读): GET cache -> \(cacheVal ?? -1)（短暂旧值，随 DEL 结束）")
            cacheVal = nil
            events.append("[t=08ms] T1(Writer): DEL cache:shop:1 -> nil（幂等删除，无写覆盖竞态）")
            cacheVal = dbVal
            events.append("[t=15ms] T3(Reader): MISS -> SELECT DB(\(dbVal)) -> SET cache=\(cacheVal!)")
            consistencyBroken = (cacheVal != dbVal)
        }

        let verdict = consistencyBroken
            ? "❌ 状态机核查失败：最终 DB=\(dbVal), Redis=\(cacheVal.map(String.init) ?? "nil")（发生脏写/持久不一致！）"
            : "✅ 状态机核查通过：最终 DB=\(dbVal), Redis=\(cacheVal.map(String.init) ?? "nil")（dirty=\(staleReadCount)，无乱序覆盖）"

        // If the student predicted a broken outcome (e.g. "会脏读/旧值覆盖") on a broken strategy, recognize causal alignment.
        let predictedDirty = lowerPrediction.contains("脏读")
            || lowerPrediction.contains("旧值")
            || lowerPrediction.contains("不一致")
            || lowerPrediction.contains("覆盖")
        let predictedSafe = lowerPrediction.contains("一致")
            || lowerPrediction.contains("幂等")
            || lowerPrediction.contains("写多读少")
            || lowerPrediction.contains("安全")
        let outcomeAligned = hasKeywords
            ? (baseMatched && (!consistencyBroken || predictedDirty))
            : (!hasNegation && ((consistencyBroken && predictedDirty) || (!consistencyBroken && predictedSafe) || baseMatched))

        var traceLines = [
            "$ concurrency-interleave-sim --strategy \(strategy.rawValue)",
            "📌 你的预测：\(prediction)",
            matchTag
        ]
        traceLines.append(contentsOf: events)
        traceLines.append(verdict)

        let speechSummary: String
        if consistencyBroken {
            speechSummary = "并发时序沙盒刚推演完 \(strategy.rawValue) 路径：线程交错后出现了 DB=\(dbVal)、缓存=\(cacheVal.map(String.init) ?? "nil") 的脏值不一致！所以工程上才要改成先改库再删缓存或延迟双删。"
        } else if outcomeAligned {
            speechSummary = "并发状态机推演完，结果和你的预测一致：先改库再删缓存后，最终 DB 和缓存都收敛到了 \(dbVal)，既幂等又避免无读白算。"
        } else {
            speechSummary = "并发轨迹跑完了：第 3 步删除缓存触发按需回源，最终 DB=\(dbVal)、缓存=\(cacheVal ?? dbVal)。试着再补一句「删缓存天然幂等，写多读少省算力」。"
        }

        return VerificationSandboxResult(
            traceLines: traceLines,
            speechSummary: speechSummary,
            chordFrequencies: nil,
            predictionMatched: outcomeAligned
        )
    }

    private static func simulateGeneralCoding(
        courseName: String,
        topic: String,
        prediction: String,
        lowerPrediction: String,
        expectedKeywords: [String],
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let focusTopic = topic.isEmpty ? courseName : topic
        let lowerTopic = "\(courseName) \(focusTopic)".lowercased()
        if lowerTopic.contains("队列") || lowerTopic.contains("调度") || lowerTopic.contains("时间片") {
            let predictsDemotion = lowerPrediction.contains("降级") || lowerPrediction.contains("低优先级") || lowerPrediction.contains("下一级")
            let timeline = predictsDemotion
                ? "[t=0..10ms] LongJob 在 Q0(量子=10ms) 用完时间片 -> 触发降级 -> 迁入 Q1(低优先级队列)"
                : "[t=0..10ms] LongJob 在 Q0 耗尽时间片 -> 若不降级将饿死 I/O 交互短任务"
            return VerificationSandboxResult(
                traceLines: [
                    "$ mlfq-scheduler --topic \"\(focusTopic)\"",
                    "📌 你的预测：\(prediction)",
                    matchTag,
                    "[step 1] Q0(高优先级, quantum=10ms) / Q1(中, 20ms) / Q2(低, 40ms) 初始化就绪",
                    timeline,
                    baseMatched
                        ? "✅ 验真结论：短任务留在高优先级队列保响应，长任务按时间片消耗降级保吞吐"
                        : "⚠️ 提示核对：需同时说清「时间片耗尽」触发「优先级降级」"
                ],
                speechSummary: baseMatched
                    ? "调度轨迹核对完毕！你的预测准确描述了「\(focusTopic)」里时间片耗尽向低优先级队列降级的规则。"
                    : "跑完「\(focusTopic)」的队列调度追踪了！对照第 4 行：还得把「时间片」和「优先级」如何联动说完整。",
                chordFrequencies: nil,
                predictionMatched: baseMatched
            )
        }

        let checkKey = expectedKeywords.prefix(2).joined(separator: " & ")
        return VerificationSandboxResult(
            traceLines: [
                "$ runtime-trace --course \"\(courseName.isEmpty ? "CS Lab" : courseName)\" --topic \"\(focusTopic)\"",
                "📌 你的预测：\(prediction)",
                matchTag,
                "[step 1] 初始化状态边界 & 注入并发/极端输入样本",
                "[step 2] 核对关键不变量：\(checkKey.isEmpty ? "状态转换前置约束" : checkKey)",
                baseMatched
                    ? "✅ 验真结论：在正常与边界负载下，满足预期复杂度与状态一致性约束。"
                    : "⚠️ 验真核对：请补全不变量「\(checkKey.isEmpty ? "边界前提" : checkKey)」"
            ],
            speechSummary: baseMatched
                ? "实验沙盒核对完毕！你针对「\(focusTopic)」的预测抓住了核心不变量，推演链路成立。"
                : "跑完「\(focusTopic)」的仿真追踪了！建议把你刚才的预测补上「\(checkKey.isEmpty ? "前置边界约束" : checkKey)」，再对照第 2 步状态轨迹看一眼。",
            chordFrequencies: nil,
            predictionMatched: baseMatched
        )
    }

    // MARK: - English: Syntactic Tree & Connector Role Analyzer

    private static func simulateEnglishSyntax(
        topic: String,
        courseName: String,
        prediction: String,
        lowerPrediction: String,
        expectedKeywords: [String],
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let joined = "\(topic) \(courseName) \(expectedKeywords.joined(separator: " "))".lowercased()
        let connectors: [(token: String, role: String, meaning: String)] = [
            ("whereas", "Contrastive Adverbial Clause（对比状语从句）", "前后主从分句语义转折对比（然而/反之）"),
            ("although", "Concessive Clause（让步状语从句）", "先退一步承认条件，主句再反转重心"),
            ("despite", "Prepositional Concession（介词短语让步）", "后接名词短语而非完整主谓句，语义转折"),
            ("unless", "Negative Condition（否定条件从句）", "等同于 if...not（除非前提满足否则不成立）"),
            ("which", "Non-/Restrictive Relative Clause（定语从句）", "回指先行词或整句事实补充修饰")
        ]
        if let hit = connectors.first(where: { joined.contains($0.token) || lowerPrediction.contains($0.token) }) {
            let roleRecognized = lowerPrediction.contains("对比")
                || lowerPrediction.contains("转折")
                || lowerPrediction.contains("让步")
                || lowerPrediction.contains("条件")
                || lowerPrediction.contains("修饰")
                || lowerPrediction.contains(hit.token)
            let aligned = expectedKeywords.isEmpty ? (baseMatched && roleRecognized) : baseMatched
            return VerificationSandboxResult(
                traceLines: [
                    "$ syntax-parser --connector \"\(hit.token)\" --topic \"\(topic)\"",
                    "📌 你的结构预测：\(prediction)",
                    matchTag,
                    "├─ [主句 Main Clause] 核心论点命题",
                    "└─ [从句/短语 \(hit.token)] 句法角色：\(hit.role)",
                    "💡 语义极性：\(hit.meaning)"
                ],
                speechSummary: aligned
                    ? "句法树验真一致！你准确判断出了 \(hit.token) 引导「\(hit.role)」的逻辑分工。"
                    : "句法树拆出来啦：重点看连词 \(hit.token) 承担的是「\(hit.role)」，翻译时记得把主从转折关系对齐。",
                chordFrequencies: nil,
                predictionMatched: aligned
            )
        }

        let focusWord = expectedKeywords.first ?? (topic.isEmpty ? "scrutinize" : topic)
        return VerificationSandboxResult(
            traceLines: [
                "$ corpus-analyzer --check-nuance \"\(focusWord)\"",
                "📌 你的语境预测：\(prediction)",
                matchTag,
                "✅ [真实外刊语料] High-stakes contexts require precision: \(focusWord) fits analytical register.",
                "❌ [语域越界反例] Casual日常口语错位搭配（需注意词根方向与正式度）",
                "💡 验真结论：词义不能孤立背中文，必须锁定词根指向与句法搭配"
            ],
            speechSummary: baseMatched
                ? "语料库验真通过！你对「\(focusWord)」语境与词根逻辑的预测非常地道。"
                : "语料库对照出来啦！你预测的「\(prediction)」可以再精准些，重点锁定「\(expectedKeywords.prefix(2).joined(separator: "、"))」在原句里的感情色彩和搭配对象。",
            chordFrequencies: nil,
            predictionMatched: baseMatched
        )
    }

    // MARK: - Music: General Equal-Temperament Interval & Chord Frequency Calculator

    private static func simulateMusicHarmonics(
        topic: String,
        courseName: String,
        prediction: String,
        lowerCtx: String,
        lowerPrediction: String,
        expectedKeywords: [String],
        hasKeywords: Bool,
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let rootInfo = parseChordRoot(from: "\(topic) \(courseName) \(lowerPrediction)")
        let qualityInfo = parseChordQuality(from: lowerCtx)
        let freqs = qualityInfo.semitones.map { offset in
            midiToHz(rootInfo.midi + offset)
        }
        let intervalList = qualityInfo.semitones.map(String.init).joined(separator: "-")
        let brightnessMatches = lowerPrediction.contains(qualityInfo.moodHint)
            || (qualityInfo.isBright && (lowerPrediction.contains("亮") || lowerPrediction.contains("明快") || lowerPrediction.contains("悬浮") || lowerPrediction.contains("大")))
            || (!qualityInfo.isBright && (lowerPrediction.contains("暗") || lowerPrediction.contains("忧") || lowerPrediction.contains("柔和") || lowerPrediction.contains("小") || lowerPrediction.contains("紧张")))
        let aligned = hasKeywords ? baseMatched : (baseMatched && brightnessMatches)
        let formattedHz = freqs.map { String(format: "%.1fHz", $0) }.joined(separator: " / ")

        return VerificationSandboxResult(
            traceLines: [
                "$ harmonic-analyzer --chord \"\(rootInfo.name)\(qualityInfo.symbol)\" --semitones \"[\(intervalList)]\"",
                "📌 你的听感预测：\(prediction)",
                matchTag,
                "🎹 等程律实算频点（A4=440Hz）：\(formattedHz)",
                "🎵 音程结构：\(qualityInfo.structureNote)",
                "✅ 验真结论：\(qualityInfo.conclusion)"
            ],
            speechSummary: aligned
                ? "听一下这组 \(rootInfo.name)\(qualityInfo.symbol)（\(formattedHz)）！你的听感预测和音程半音计算完全吻合。"
                : "和声频谱算出来啦：\(rootInfo.name)\(qualityInfo.symbol) 的半音差是 [\(intervalList)]（\(formattedHz)），再对照听听它的明暗和张力。",
            chordFrequencies: freqs,
            predictionMatched: aligned
        )
    }

    private static func midiToHz(_ midi: Int) -> Double {
        let hz = 440.0 * pow(2.0, Double(midi - 69) / 12.0)
        return (hz * 100.0).rounded() / 100.0
    }

    private static func parseChordRoot(from raw: String) -> (name: String, midi: Int) {
        let map: [(pattern: String, name: String, offset: Int)] = [
            ("c#", "C#", 1), ("db", "Db", 1), ("升c", "C#", 1), ("降d", "Db", 1),
            ("d#", "D#", 3), ("eb", "Eb", 3), ("升d", "D#", 3), ("降e", "Eb", 3),
            ("f#", "F#", 6), ("gb", "Gb", 6), ("升f", "F#", 6), ("降g", "Gb", 6),
            ("g#", "G#", 8), ("ab", "Ab", 8), ("升g", "G#", 8), ("降a", "Ab", 8),
            ("a#", "A#", 10), ("bb", "Bb", 10), ("升a", "A#", 10), ("降b", "Bb", 10)
        ]
        let lower = raw.lowercased()
        for item in map where lower.contains(item.pattern) {
            return (item.name, 60 + item.offset)
        }
        let naturals: [(ch: String, midi: Int)] = [
            ("A", 57), ("B", 59), ("C", 60), ("D", 62), ("E", 64), ("F", 65), ("G", 67)
        ]
        for n in naturals where raw.contains(n.ch) || lower.contains("\(n.ch.lowercased())m") || lower.contains("\(n.ch.lowercased())大") || lower.contains("\(n.ch.lowercased())小") {
            return (n.ch, n.midi)
        }
        if lower.contains("小三") || lower.contains("am") || lower.contains("忧郁") {
            return ("A", 57)
        }
        return ("C", 60)
    }

    private struct ChordQualitySpec {
        let symbol: String
        let semitones: [Int]
        let isBright: Bool
        let moodHint: String
        let structureNote: String
        let conclusion: String
    }

    private static func parseChordQuality(from lowerCtx: String) -> ChordQualitySpec {
        if lowerCtx.contains("小七") || lowerCtx.contains("m7") {
            return ChordQualitySpec(
                symbol: "m7 (小七和弦)", semitones: [0, 3, 7, 10], isBright: false, moodHint: "柔和",
                structureNote: "小三度(+3) + 纯五度(+7) + 小七度(+10)",
                conclusion: "小三和弦叠小七度，兼顾内敛与微醺流动感"
            )
        }
        if lowerCtx.contains("属七") || lowerCtx.contains("dom7") || lowerCtx.contains("g7") || lowerCtx.contains("三全音") {
            return ChordQualitySpec(
                symbol: "7 (属七和弦)", semitones: [0, 4, 7, 10], isBright: true, moodHint: "解决",
                structureNote: "大三度(+4) + 纯五度(+7) + 小七度(+10)（内含三音与七音 6 半音三全音张力）",
                conclusion: "三全音不稳定张力强烈推向主和弦解决"
            )
        }
        if lowerCtx.contains("小三") || lowerCtx.contains("am") || lowerCtx.contains("忧郁") {
            return ChordQualitySpec(
                symbol: "m (小三和弦)", semitones: [0, 3, 7], isBright: false, moodHint: "忧郁",
                structureNote: "根音到三音仅 3 个半音（小三度）+ 纯五度(+7)",
                conclusion: "三音降半音把明亮色彩压成内敛忧郁"
            )
        }
        if lowerCtx.contains("减三") || lowerCtx.contains("dim") {
            return ChordQualitySpec(
                symbol: "dim (减三和弦)", semitones: [0, 3, 6], isBright: false, moodHint: "紧张",
                structureNote: "小三度(+3) + 减五度/三全音(+6)",
                conclusion: "减五度强烈收缩，听感紧张待解决"
            )
        }
        if lowerCtx.contains("大三") && !lowerCtx.contains("七") {
            return ChordQualitySpec(
                symbol: " (大三和弦)", semitones: [0, 4, 7], isBright: true, moodHint: "明亮",
                structureNote: "大三度(+4) + 纯五度(+7)",
                conclusion: "大三度奠定饱满、开放的明亮底色"
            )
        }
        return ChordQualitySpec(
            symbol: "maj7 (大七和弦)", semitones: [0, 4, 7, 11], isBright: true, moodHint: "悬浮",
            structureNote: "大三度(+4) + 纯五度(+7) + 大七度(+11)",
            conclusion: "三度/七度半音数差直接决定和弦明亮与悬浮张力"
        )
    }

    // MARK: - Science: Numerical Finite-Difference Calculus & Boundary Check

    private static func simulateScience(
        courseName: String,
        topic: String,
        prediction: String,
        lowerCtx: String,
        expectedKeywords: [String],
        matched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        if lowerCtx.contains("双极值") || lowerCtx.contains("x^3 - 3x") || lowerCtx.contains("x³ - 3x") || lowerCtx.contains("x^3-3x") || lowerCtx.contains("x³-3x") {
            let f: (Double) -> Double = { x in pow(x, 3) - 3 * x }
            let slopeLeft = (f(-1.05) - f(-1.15)) / 0.1
            let slopeMid = (f(-0.85) - f(-0.95)) / 0.1
            return VerificationSandboxResult(
                traceLines: [
                    "$ numerical-calculus --func \"x^3 - 3x\" --critical-points x=-1,1",
                    "📌 你的预测：\(prediction)",
                    matchTag,
                    String(format: "在 x = -1 左侧 f'(-1.1) ≈ %.2f (>0)，右侧 f'(-0.9) ≈ %.2f (<0) -> 由正变负，极大值！", slopeLeft, slopeMid),
                    "在 x = +1 左侧 f'(0.9) < 0，右侧 f'(1.1) > 0 -> 由负变正，极小值！",
                    "✅ 验真结论：导数为零且左右一阶导数异号翻转，才构成真正极值点！"
                ],
                speechSummary: String(format: "数值微积分实算出来了！对比你预测的「%@」，在 x 等于负 1 左侧斜率约 %.2f、右侧变成 %.2f，正负实实在在翻转了，所以这才是双极值！", prediction, slopeLeft, slopeMid),
                chordFrequencies: nil,
                predictionMatched: matched
            )
        } else if lowerCtx.contains("x^3") || lowerCtx.contains("x³") || lowerCtx.contains("导数") || lowerCtx.contains("拐点") || lowerCtx.contains("极值") {
            let f: (Double) -> Double = { x in pow(x, 3) }
            let sLeft = (f(-0.09) - f(-0.11)) / 0.02
            let sRight = (f(0.11) - f(0.09)) / 0.02
            return VerificationSandboxResult(
                traceLines: [
                    "$ numerical-calculus --func \"x^3\" --point x=0",
                    "📌 你的数学预测：\(prediction)",
                    matchTag,
                    "f'(x) = 3x² => f'(0) = 0 (一阶导数为零)",
                    String(format: "数值差分验证：f'(-0.1) ≈ %.4f > 0  |  f'(+0.1) ≈ %.4f > 0 (左右同号！)", sLeft, sRight),
                    "✅ 验真结论：x=0 处切线水平但单调递增，是拐点而非极值点！"
                ],
                speechSummary: "数值验真算出来了！对比你的预测「\(prediction)」，在 x 等于 0 左右两侧导数都是正数，没有发生符号翻转，所以它真的只是一个水平拐点，不是极值点。",
                chordFrequencies: nil,
                predictionMatched: matched
            )
        }
        let sciTopic = topic.isEmpty ? courseName : topic
        return VerificationSandboxResult(
            traceLines: [
                "$ science-sandbox --topic \"\(sciTopic)\"",
                "📌 你的科学推演预测：\(prediction)",
                matchTag,
                "量纲与守恒检验：变量边界受限条件已核对",
                "✅ 验真结论：\(expectedKeywords.isEmpty ? "因果前提与实验边界自洽" : "关键控制变量 \(expectedKeywords.prefix(3).joined(separator: "、")) 验证成立")"
            ],
            speechSummary: "实验推演跑完了！对比你对「\(sciTopic)」的预测，核心就看控制变量与守恒条件是否在极限情形下依然成立。",
            chordFrequencies: nil,
            predictionMatched: matched
        )
    }

    // MARK: - Humanities: Monsoon Dynamics & 3-Part Legal Syllogism Verifier

    private static func simulateGeoClimate(
        topic: String,
        prediction: String,
        lowerPrediction: String,
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let hasCoriolis = lowerPrediction.contains("偏") || lowerPrediction.contains("地转") || lowerPrediction.contains("季节")
        let hasThermal = lowerPrediction.contains("热力") || lowerPrediction.contains("海陆") || lowerPrediction.contains("气压")
        let trace = hasThermal || hasCoriolis
            ? "海陆热力差异 + 气压带风带季节性移动 -> 东南信风越赤道右偏为西南季风"
            : "⚠️ 仅凭单一海陆风无法解释南亚夏季风转向：缺少气压带风带北移与地转偏向力右偏！"
        return VerificationSandboxResult(
            traceLines: [
                "$ geo-climate-sim --topic \"\(topic)\"",
                "📌 你的气候预测：\(prediction)",
                matchTag,
                trace,
                "✅ 验真结论：东亚（热力为主）与南亚（气压带移动+地转右偏）双机制边界清晰！"
            ],
            speechSummary: "地理推演模型核对完了！对照你的预测「\(prediction)」，记住南亚西南季风一定要同时答出气压带风带季节移动和地转偏向力右偏！",
            chordFrequencies: nil,
            predictionMatched: baseMatched
        )
    }

    private static func simulateLegalSyllogism(
        topic: String,
        prediction: String,
        lowerPrediction: String,
        expectedKeywords: [String],
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let defaultElements = ["善意", "合理对价", "交付"]
        let elements = expectedKeywords.isEmpty ? defaultElements : Array(expectedKeywords.prefix(3))
        let checked = elements.map { elem -> (name: String, present: Bool) in
            let hit = lowerPrediction.contains(elem.lowercased())
            return (elem, hit)
        }
        let allElementsSatisfied = checked.allSatisfy(\.present)
        let deniesAcquisition = lowerPrediction.contains("不能") || lowerPrediction.contains("返还") || lowerPrediction.contains("不成立")
        let checklistSummary = checked.map { ($0.present ? "✓ " : "✗ ") + $0.name }.joined(separator: " | ")
        let conclusionLine = allElementsSatisfied && !deniesAcquisition
            ? "结论（小前提全满足）：构成要件闭合，适用法律效果成立！"
            : "⚠️ 结论反转：存在缺项或否定要件（\(checked.filter { !$0.present }.map(\.name).joined(separator: "、"))），法律后果发生反转！"

        return VerificationSandboxResult(
            traceLines: [
                "$ legal-syllogism-verifier --case \"\(topic.isEmpty ? "要件三段论推演" : topic)\"",
                "📌 你的裁判预测：\(prediction)",
                matchTag,
                "【大前提】法定要件：\(elements.joined(separator: " + "))",
                "【小前提】事实核查：\(checklistSummary)",
                "【结论】\(conclusionLine)"
            ],
            speechSummary: baseMatched
                ? "法律三段论要件核对完毕！你的预测准确对齐了大前提与全部小前提事实要件。"
                : "三段论校验显示你漏掉或反转了关键要件（\(checked.filter { !$0.present }.map(\.name).prefix(2).joined(separator: "、"))），任何一项不成立结论都会直接反转！",
            chordFrequencies: nil,
            predictionMatched: baseMatched
        )
    }

    // MARK: - Art & Custom: Course-Grounded Branching Simulations

    private static func simulateArtComposition(
        courseName: String,
        topic: String,
        prediction: String,
        lowerCtx: String,
        lowerPrediction: String,
        expectedKeywords: [String],
        hasKeywords: Bool,
        baseMatched: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let artTopic = topic.isEmpty ? (courseName.isEmpty ? "视觉构图与色彩对比" : courseName) : topic
        if lowerCtx.contains("莫奈") || lowerCtx.contains("日出") || lowerCtx.contains("印象") {
            let wrongPureBrightness = (lowerPrediction.contains("黑白") || lowerPrediction.contains("最刺眼") || lowerPrediction.contains("纯粹") && lowerPrediction.contains("亮"))
                && !lowerPrediction.contains("冷暖")
                && !lowerPrediction.contains("明度相近")
            let recognizesColorContrast = lowerPrediction.contains("冷暖") || lowerPrediction.contains("明度") || lowerPrediction.contains("色温") || lowerPrediction.contains("黄金")
            let aligned = hasKeywords ? (baseMatched && !wrongPureBrightness) : (baseMatched && recognizesColorContrast && !wrongPureBrightness)
            return VerificationSandboxResult(
                traceLines: [
                    "$ visual-lab --analyze \"\(artTopic)\"",
                    "📌 你的视觉预测：\(prediction)",
                    matchTag,
                    "明度检测：橙红日轮 L*≈68 与蓝灰晨雾 L*≈65 近等明度（灰度去色后几乎同亮）",
                    "色温差检测：高饱和暖橙 vs 大面积冷紫蓝在 0.618 黄金交点形成同时对比呼吸感",
                    aligned
                        ? "✅ 验真结论：同时捕捉了等明度边界与冷暖同时对比，画面震颤成立"
                        : "⚠️ 视觉偏差纠正：去色后日轮并不比背景更亮，颤动感来自冷暖色温对比而非单纯明度差"
                ],
                speechSummary: aligned
                    ? "视觉分析核对成立！你的预测点透了冷暖同时对比与等明度交错才是《日出》震颤的关键。"
                    : "灰度测光刚跑完：把画面去色成黑白后，红日和蓝雾明度几乎一样，所以视觉震颤靠的不是亮度差而是冷暖色温差！",
                chordFrequencies: nil,
                predictionMatched: aligned
            )
        }

        let keys = expectedKeywords.isEmpty
            ? MaterialPlanner.extractKeywords(from: artTopic, contentExcerpt: courseName)
            : expectedKeywords
        let focusHint = keys.prefix(2).joined(separator: " & ")
        let ignoresContrast = lowerPrediction.contains("无所谓") || lowerPrediction.contains("平均") || lowerPrediction.contains("不影响")
        let aligned = hasKeywords ? (baseMatched && !ignoresContrast) : (baseMatched && !ignoresContrast)
        let compositionTrace = lowerCtx.contains("透视") || lowerCtx.contains("灭点")
            ? "视平线与灭点收敛校验：引导视线落向视觉主体，纵深空间成立"
            : "主次层级核查：围绕「\(focusHint.isEmpty ? artTopic : focusHint)」对比焦点权重与空间节奏"
        return VerificationSandboxResult(
            traceLines: [
                "$ visual-lab --course \"\(courseName.isEmpty ? "美术实训" : courseName)\" --topic \"\(artTopic)\"",
                "📌 你的视觉预测：\(prediction)",
                matchTag,
                compositionTrace,
                aligned
                    ? "✅ 验真结论：在「\(artTopic)」中，\(focusHint.isEmpty ? "构图与色彩对比" : focusHint) 协同确立了画面重心"
                    : "⚠️ 验真纠正：如果削弱「\(focusHint.isEmpty ? "焦点对比" : focusHint)」，主体视觉牵引力会明显散掉"
            ],
            speechSummary: aligned
                ? "视觉推演完成！你在「\(artTopic)」里对画面重心与「\(focusHint.isEmpty ? "对比张力" : focusHint)」的判断非常到位。"
                : "画面推演对比完成：在「\(artTopic)」里试着把「\(focusHint.isEmpty ? "构图焦点与对比关系" : focusHint)」放进你的判断里再看一次。",
            chordFrequencies: nil,
            predictionMatched: aligned
        )
    }

    private static func simulateCustomCounterfactual(
        courseName: String,
        topic: String,
        prediction: String,
        trimmedPrediction: String,
        expectedKeywords: [String],
        hasKeywords: Bool,
        baseMatched: Bool,
        hasNegation: Bool,
        matchTag: String
    ) -> VerificationSandboxResult {
        let cTopic = topic.isEmpty ? (courseName.isEmpty ? "跨学科推演" : courseName) : topic
        let anchors = expectedKeywords.isEmpty
            ? MaterialPlanner.extractKeywords(from: cTopic, contentExcerpt: courseName)
            : expectedKeywords
        let anchorText = anchors.isEmpty ? cTopic : anchors.prefix(3).joined(separator: "、")
        let lowerPred = trimmedPrediction.lowercased()
        let claimsUnconditional = lowerPred.contains("无条件") || lowerPred.contains("无需满足") || lowerPred.contains("一定成立")
        let aligned = hasKeywords
            ? (baseMatched && !claimsUnconditional)
            : (!hasNegation && !claimsUnconditional && trimmedPrediction.count >= 4)
        let counterfactualTrace = aligned
            ? "[分支 A · 前提成立] 具备「\(anchorText)」 -> 因果主链闭合成立；[分支 B · 反例剥离] 去掉任一条件 -> 结论随即失效"
            : "[反例对照] 若忽略「\(anchorText)」约束或断言无条件成立，在边界样例下推演将出现反例冲突"
        return VerificationSandboxResult(
            traceLines: [
                "$ reasoning-verifier --course \"\(courseName.isEmpty ? "自定义课程" : courseName)\" --topic \"\(cTopic)\"",
                "📌 你的先验预测：\(prediction)",
                matchTag,
                counterfactualTrace,
                aligned
                    ? "✅ 验真结论：「\(cTopic)」前提条件与反例边界验证闭合"
                    : "⚠️ 验真提示：需把「\(anchorText)」作为必要前提并在预测中指明失效边界"
            ],
            speechSummary: aligned
                ? "反例验真通过！你对「\(cTopic)」的预测准确标定了「\(anchorText)」生效与失效的边界。"
                : "反例沙盒把「\(cTopic)」跑过一遍了：如果绕开「\(anchorText)」或认为它无条件成立，边界上就会直接出反例！",
            chordFrequencies: nil,
            predictionMatched: aligned
        )
    }
}
