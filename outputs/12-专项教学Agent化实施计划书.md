# oneByone · 「专项教学 Agent 化」实施计划书

> 本文回答的核心问题：把当前项目从「语音课件引擎」升级为**教育领域专项 Agent**，同时保留现有桌面/Web 体验，不把它退化成通用聊天机器人。
>
> 文档性质：实施计划与审核底稿。所有「现状」均以 `/work/TutorVoiceNative/Sources/main.swift`、`/work/TutorVoiceNative/build.sh` 与现有 `outputs/` 文档为准；所有「目标」明确标注为待实现。

---

## 一、先给结论：是专项 Agent，但不是「一个大模型套壳」

**准确表述**：后期要把 `oneByone` 做成 **Guarded Education Agent（有护栏的教育专项智能体）**，上层是「一对一私教 Agent」，下层按学科挂载「专项教学策略与教具」。

- 不是通用 Agent：目标不是「帮用户把事情做完」，而是**故意不直接给答案**，通过追问、预测、验真、复述逼学生自己完成认知闭环。
- 不是一个自由自治 Agent：课堂节奏、掌握度、章节边界、判分标准由**确定性教学状态机**做最终裁决；LLM 只在受限范围内提议下一步。
- 不是一个模型：`TutorAgent / PlannerAgent / GraderAgent / CurriculumAgent / VoiceDirector / Guardian` 是一组角色，共享同一份 `LearnerState`，通过结构化 `LessonTurn` 协议协作。
- 不绑定本机：当前本机 TTS/ASR 是开发期实现；产品版客户端只做音频与渲染，教学大脑、模型网关、学生状态与计费在服务端。

一句话：**产品形态是「通用学习平台」；智能形态是「教育专项 Agent + 学科专项策略」；技术形态是「确定性状态机 + 可插拔模型 Provider」。**

---

## 二、现状盘点（已核对，2026-11-12）

### 2.1 已具备的 Agent 雏形（但策略是硬编码的）
| 现有实现 | 位置 | 在 Agent 架构中的对应 |
| :--- | :--- | :--- |
| `Teacher: ObservableObject`（`started / awaiting / stepIndex / status / caption / currentBoard / enabledModules`） | `work/TutorVoiceNative/Sources/main.swift:2582` | 教学状态机与运行时外壳 |
| `LessonStep.accepts()` 关键词采分 + `rightResponse / wrongResponse` | `work/TutorVoiceNative/Sources/main.swift:832` | `ScriptedGrader` |
| `submitAnswer()` | `work/TutorVoiceNative/Sources/main.swift:3218` | 课堂轮次入口（尚未结构化） |
| `requestDynamicSocraticReply()`，默认关闭，仅 3.2s 超时自由文本 | `work/TutorVoiceNative/Sources/main.swift:3287` | `RemoteTutorPolicy` 的最早占位 |
| `buildStepsFromMaterials()` 由章节名套模板生成 `LessonStep` | `work/TutorVoiceNative/Sources/main.swift:2989` | `PlannerAgent` 的确定性雏形 |
| `MaterialKnowledgeParser` / `KnowledgeNode` / `MasteryState` | `work/TutorVoiceNative/Sources/main.swift:979` | 知识图谱与资料解析 |
| `CourseMaterialSetupSheet` + `isCourseReady` + `startFromBeginning / chooseStart()` | `work/TutorVoiceNative/Sources/main.swift:6150` | 「资料先行 + 定点开课」协议 |
| `SpeechInputManager`（Apple Speech、双模式、1.8s 静默提交） | `work/TutorVoiceNative/Sources/main.swift:543` | ASR / VAD 前端 |
| `BreezeVoice` + `ColloquialProsodyEngine` + 语速/音调/抑扬/音量设置 | `work/TutorVoiceNative/Sources/main.swift:240` | `VoiceDirector` 与 TTS Provider（本机版） |
| `SubjectCategory` / `LearningModule` / `＋ 模块` / 新建学科 | `work/TutorVoiceNative/Sources/main.swift:677` | 学科专项策略与可插拔教具注册表 |
| `.tutorcourse.json` 导出/导入 | `work/TutorVoiceNative/Sources/main.swift:3697` | 开放课程包协议 v0 |

### 2.2 必须诚实标注的缺口
- **没有接 LLM 作为老师大脑**：`useDynamicLLM = false`；`voice-settings.json` 中 `llmEndpoint` 仅为 `http://127.0.0.1:11434/v1/chat/completions` 占位。当前课堂是「脚本 + 规则判分 + 本机 TTS」，属于高保真原型，不是生成式教师。
- **没有真正的遗忘曲线调度**：`1/3/7 天`、`scheduleBadge` 是展示文案与静态标记，没有 `dueAt / lastReviewedAt / easeFactor` 等可执行状态。
- **没有服务端**：无账号、`LearnerState` 云同步、会话事件日志、模型网关、计费、多端。
- **没有多 Agent 运行时**：`TutorAgent / PlannerAgent / GraderAgent / CurriculumAgent / Guardian` 目前是规划书里的角色，尚未落地为协议与实现。
- **没有全双工打断**：当前是 `speak → 播完 → 开麦 → 静默提交` 的半双工链路；WebRTC / 服务端 VAD / barge-in 未实现。
- **课程包是「整份 SubjectCourse 序列化」**：`outputs/示例课程包-高三地理大气环流.tutorcourse.json` 与 `exportCoursePack()` 直接编码 `SubjectCourse`，没有 `schemaVersion / materialRefs / modulePolicy / assessmentRubric / voiceProfile` 等产品级字段。
- **模块配置持久化有约束**：`Teacher.init()` 对保存的 `enabledModulesByCourse` 只接受 `v.count <= 4`，超过 4 个模块的自定义会被忽略（`main.swift:2692`）。这是当前 declutter 策略，不是 bug，但升级时需显式处理迁移。
- **许可证风险**：`Breeze-TTS-2-mlx-8bit` 模型卡为 `breezeblue-research-and-non-commercial-license`。开发可用，商业发行必须替换/取得商用授权或隔离为可插拔 Provider。
- **单文件约束**：`build.sh:1` 只编译 `Sources/main.swift` 一个文件。要拆 `TutorRuntime.swift` / `ModelGateway.swift` 等，必须同步改 `build.sh` 的 `swiftc` 输入列表；否则新文件不会进入 App。
- **Web 版保留但不同步**：`outputs/02-语音家教体验小样.html` 是早期独立 Web 原型，桌面原生版才是当前主载体；云端化时要决定「重写共享前端」还是「只保留 Web 作为降级端」。

### 2.3 现有文档关系
- `outputs/11-通用一对一AI私教平台-产品与技术规划书.md:1`：商业/产品总纲（愿景、学科矩阵、多 Agent、商业模式、里程碑）。
- `outputs/09-通用沉浸式学习平台-开源与商业化白皮书.md:1`：R1–R7 状态机与 Open-Core 叙事。
- `outputs/10-竞品调研-GitHub开源生态对照.md:1`：Bloom / freelingo / ChatTutor / Pipecat / LiveKit 等取精华结论。
- `outputs/12-专项教学Agent化实施计划书.md:1`（本文）：把「做成专项 Agent」翻译成**可编码、可验收、可分阶段交付**的工程计划。

---

## 三、目标架构：从 `Teacher` 到 `TutorRuntime`

### 3.1 分层（保持 UI 不动，先换内核）
```text
ContentView / StageView / 各专项 ModuleView        ← 现有 SwiftUI，不改交互
        │  @ObservedObject
        ▼
Teacher（适配层，继续暴露现有 @Published 字段）    ← 最小改动
        │
        ▼
TutorRuntime（课堂状态机：idle/teaching/listening/grading/review/finished）
        ├─ LessonPolicy      protocol
        │    ├─ ScriptedLessonPolicy        ← 当前规则引擎（默认、离线、可复现）
        │    └─ RemoteAgentLessonPolicy     ← 服务端 Guarded Agent
        ├─ Grader            protocol      ← 规则 + 语义 + 置信度升级
        ├─ Planner           protocol      ← 资料 → 章节 → 目标 → 题目 → 反例
        ├─ Curriculum        protocol      ← 真实间隔复习调度
        ├─ VoiceDirector     protocol      ← 口语化、停顿、情绪、语速指令
        └─ Guardian          protocol      ← 越界/事实/未成年/置信度闸门
        │
        ▼
ModelGateway（Provider 可插拔：GLM-4.7-Flash / 更强推理 / 规则 / 离线）
LearnerStateStore（本地缓存 → 服务端权威）
EventLog（append-only，可回放、可评测、可计费）
```

### 3.2 核心协议（Swift 侧，全部可放进 `main.swift` 或经 `build.sh` 纳入的新文件）

> 下列为**接口示意**，用于锁定形状；`LessonContext / BoardAction / MasteryDelta / TTSDirectives / GradeResult` 等类型在 Phase 1 才正式定义，此段不能直接编译。

```swift
struct LessonTurn: Codable {
    var speech: String
    var boardAction: BoardAction?
    var nextAction: NextAction          // ask / explain / quiz / revisit / advance / finish
    var masteryDeltas: [MasteryDelta]
    var expectedConcepts: [String]
    var confidence: Double
    var ttsDirectives: TTSDirectives
    var evidence: [String]              // 引用资料片段 / 规则命中 / 沙盒输出
}

protocol LessonPolicy {
    func decideTurn(context: LessonContext, completion: @escaping (LessonTurn) -> Void)
}

protocol Grader {
    func grade(answer: String, context: LessonContext) -> GradeResult
}
```

**关键约束**：`LessonTurn` 是「老师这一轮要做什么」的唯一出口。UI 不再直接拼 `spokenText / currentBoard / rightResponse`，而是由 `Teacher.apply(turn:)` 统一渲染、发声、更新掌握度、写事件日志。这样脚本策略与 Agent 策略对界面完全同构。

### 3.3 状态机宪法（Guardian 的硬规则）
- 每次 `speech` 不超过 3–4 句 / 约 30 秒，必须以提问或「交还话筒」收束。
- `masteryDeltas` 只有 `Grader` 高置信度通过才允许写 `mastered`；模型不得自行宣布「已掌握」。
- `nextAction` 不得越过当前章节边界，除非 `Curriculum` 明确发起 `revisit`。
- 资料未就绪（`isCourseReady == false`）时，任何 Provider 都不能进入 `teaching`。
- 法律/医学/数学等严肃学科，`evidence` 必须含资料引用或规则命中，否则 `Guardian` 降级为脚本回复。
- 低置信度、超时、断网、权限拒绝 → 一律回退 `ScriptedLessonPolicy`，界面不报错、只提示「老师换了个讲法」。

---

## 四、学科专项 Agent 的设计（回答「是不是每个学科一个 Agent」）

**不为每个学科训练/部署一个模型**，而是：一个通用 `TutorAgent` + 一份 `SubjectPolicyPack`（学科策略包）+ 一组 `ModuleTool`（专项教具）。

| 层 | 复用方式 | 示例 |
| :--- | :--- | :--- |
| 通用教学脑 | 全平台共享 | 清旧账、讲一点、追问、费曼复述、三句收尾 |
| `SubjectPolicyPack` | 按 `SubjectCategory` 切换 | 英语：词根/长难句/发音；音乐：和弦听辨/BPM；法律：要件三段论；数理：先预测再验真 |
| `ModuleTool` | 按 `LearningModule` 挂载 | `VocabTestView`、`MusicTheoryView`、`FormulaLabView`、`LawLabView`、`ArtLabView`、`GeoLabView`、`ChineseLabView` |
| `Grader` 变体 | 按题型路由 | 关键词因果链 / 标准答案 / 单元测试沙盒 / 发音评分 / 节拍偏差 / 法条要件覆盖 |

这样做的好处：新增「美术」不需要新模型，只要新增 `SubjectPolicyPack + ArtLabView + 判分变体`；也正好兑现你之前要求的「我提英语，你应联想到音乐、美术、法律、地理」——**扩展点是注册机制，不是逐个硬编码页面**。

---

## 五、模型策略：GLM-4.7-Flash 放在哪

| 任务 | 档位 | 理由 | 兜底 |
| :--- | :--- | :--- | :--- |
| 实时 `TutorAgent` 口语轮次 | `GLM-4.7-Flash`（30B-A3B MoE，MIT，中英，tool calling） | 首包延迟低、成本可控、适合 2–3 句接话 | `ScriptedLessonPolicy` |
| `PlannerAgent` 拆教材 / 出章节目标 | 更强推理模型（DeepSeek-R1 / Claude / GLM-4 级别） | 长文本、严谨、允许慢 | `MaterialKnowledgeParser` 启发式 |
| `GraderAgent` 严肃判分 | 规则 + 题库优先，低置信度升强模型 | 避免 LLM 宽容误判 | 标准答案 / 沙盒 |
| 端侧本地 | 不作为产品默认 | 30B 总权重不适合主流设备，且「不要考虑我本机先」 | 开发期 Ollama 可选 |

**客户端不持有 API Key**：登录后由服务端签发短期会话令牌，`ModelGateway` 在服务端按任务路由。当前 `VoiceSettings.llmAPIKey` 只保留为开发/自托管兼容字段，产品版应从 UI 与持久化中移除或标记为「仅高级自托管」。

---

## 六、实施阶段（每阶段都有可验收产物）

### Phase 0 · 事实校准与文档审核（本次）
- [x] 写 `outputs/12-专项教学Agent化实施计划书.md`
- [x] 审核：区分「已实现 / 规划中」、核对 `build.sh` 单文件约束、核对无 LLM、核对 Breeze 许可、核对 `.tutorcourse.json` 现状
- [x] 不改任何代码，不重建 App

### Phase 1 · 内核解耦（本地、零网络、UI 不变）
- [x] 抽出 `LessonContext / LessonTurn / BoardAction / LessonNextAction / MasteryDelta / TTSDirectives`。
- [x] 抽出 `LessonPolicy / Grader / Planner / Curriculum / VoiceDirector / Guardian` 协议与 `TutorRuntime`。
- [x] 将 `ScriptedGrader`、`MaterialPlanner`、`GuardedCurriculum`、`SettingsVoiceDirector`、`LessonGuardian` 与 `ScriptedLessonPolicy` 封装为默认 Provider，`LessonStep.accepts()` 委托给 `ScriptedGrader`；`VoiceDirector` 指令已接入 `speak(_:directives:completion:)`。
- [x] `Teacher.submitAnswer()` / `showStep()` / `buildStepsFromMaterials()` 统一走 `TutorRuntime` 与 `apply(turn:event:)` 出口，SwiftUI `@Published` 接口与交互保持不变。
- [x] 新增 `TutorEventLog`（追加写入 `~/Library/Application Support/同桌老师/events.jsonl`），记录每轮 `turn / grade / fallback / latency / evidence / tts`。
- [x] 验收：`bash work/TutorVoiceNative/build.sh` 零错误零警告编译通过；独立提取内核校验 `MaterialPlanner`、`TutorRuntime.explain/decide`、`LessonGuardian` 与 JSONL 往返序列化全部通过；App 可启动渲染（UI 实操点按受系统「文稿文件夹」TCC 权限弹窗阻塞，需本机点击「允许」后走完整课内流）。

### Phase 2 · 课程包 v1 与真实调度
- [x] 定义 `.tutorcourse.json` v1（`TutorCoursePackV1` / `TutorCoursePackCodec`）：含 `schemaVersion / course / materials / chapters / rubric / modulePolicy / voiceProfile / knowledgeGraph`，支持 v0→v1 自动迁移与导入兼容（已用真实示例包 `outputs/示例课程包-高三地理大气环流.tutorcourse.json` 验通，并补齐 `SubjectCategory` 旧类别名兼容）。
- [x] `Curriculum` 落地真实间隔复习字段与调度器（`WrongQuestionItem` 新增 `dueAt / lastReviewedAt / intervalDays / easeFactor / attemptCount`，`SpacedRepetitionScheduler` 实现 `1→3→7` 递增与错题重置），`startLesson()` 开场优先抽取到期错题生成 R1 清账步骤。
- [x] `＋ 模块` 配置迁移：取消 `Teacher.init()` 中 `v.count <= 4` 的隐式丢弃，顶栏保留前 4 个主标签，超过 4 个的模块自动收纳至「更多 (N) ▾」菜单。
- [x] 验收：v0→v1 迁移与 v1 导出/导入往返校验通过；SM-2 调度与 R1 优先排序校验通过。

### Phase 3 · 接入 `RemoteAgentLessonPolicy`（第一个真 Agent）
- [x] 客户端 `RemoteAgentLessonPolicy` 已对接 `POST /v1/lesson/turn`（短期 `sessionToken`）与 `ModelGateway`（OpenAI 兼容接口，默认模型提示 `glm-4.7-flash`），支持解析结构化 `LessonTurn` JSON。
- [x] `LessonGuardian` 落地 Phase 3 护栏：口语长度上限裁剪（`<= 240` 字）、步骤越界钳制、`mastered` 写入置信度/证据闸门、严格学科（编程/理科/文科法学）缺失 `evidence` 降级；超限/超时/HTTP 异常无缝回退 `ScriptedLessonPolicy` 并记录 `fallbackReason`。
- [x] 界面提供「脚本引擎 ⇄ Agent · GLM」一键切换胶囊，并在语音设置页接入 `TutorEventLog.summarize()` A/B 遥测看板（总轮次、脚本/Agent 延迟、回退率、通过率、Token 消耗）及 `TTS Provider Track`（明确标注本机 Breeze MLX 为 `research-only` 并预留 `cloud_realtime_pro`）。
- [x] 验收：已通过本地 Mock `/v1/lesson/turn` + Mock `GLM-4.7-Flash` `/v1/chat/completions` + HTTP 500 回退测试（`ALL_PHASE2_3_CHECKS_PASSED`）。注：独立部署的生产级云端后端服务与 GLM 线上真实 API 压测需服务端仓库与线上密钥环境。

### Phase 4 · 全双工语音与产品化
- [x] 端侧打断抢麦与云端 TTS 透传：`Teacher.bargeInAndListen()` 支持老师讲解期间点击麦克风或「打断发言」按钮立即停播抢麦并记录 `barge_in` 事件；`VoiceSettings.cloudTTSEndpoint` 支持将 `TTSDirectives` 透传到商用 TTS 网关并在异常时回退本机 Breeze MLX。
- [x] 参考服务端与评测体系落地：`work/TutorBackend/server.py` 实现零外部依赖参考服务（`/health`、`/v1/lesson/turn`、`/v1/tts/speech`、`/v1/state/sync` 含 `DELETE` 擦除），`work/TutorBackend/eval_cases.json` 与 `run_eval.py` 覆盖编程/英语/音乐/理科/文科五大类共 8 条用例及 Guardian/状态同步核验（`EVAL_PASSED cases=8/8 avg_latency_ms=0.43`），且已通过 Swift 客户端到 Python 服务端的联调测试（`SWIFT_TO_PYTHON_BACKEND_PASSED`）。
- [ ] 生产级全双工与多端扩展：基于 WebRTC / LiveKit 的服务端全双工音频流、商用授权语音账号结算、iPad/Web 多端同步与 Creator Studio 市场后台（需线上云基础设施立项）。

### Phase 5 · 开源与商业双轨
- [x] 隐私合规与数据控制基础能力：`VoiceSettingsView` 新增本地数据足迹展示（明确「麦克风录音不落盘」）、一键清空 `events.jsonl`（`TutorEventLog.clear()`）；`work/TutorBackend/server.py` 提供 `DELETE /v1/state/sync` 远端学习记录擦除接口。
- [ ] 开源发布与商业运营上线：整理开源仓库权限与许可证剥离（确保 Breeze 非商用权重不随商业包分发）、家长同意流程与商业计费系统上线。

---

## 七、验收与风险清单

| 风险 | 现状 | 处理 |
| :--- | :--- | :--- |
| 把「专项 Agent」做成通用聊天 | 当前无 LLM，反而没有这个包袱 | 用状态机宪法 + `LessonTurn` 锁死输出形态 |
| 幻觉判分 / 乱宣布掌握 | 规则判分可复现 | `Grader` 权威，`Guardian` 拦截 `mastered` 写入 |
| 延迟毁掉沉浸感 | 本机 TTS 已较重 | 前台单轮流式，Planner 异步，超时回退脚本 |
| 单文件编译漏新文件 | `build.sh` 只列 `main.swift` | 拆文件必须同步改 `swiftc` 输入，或 Phase 1 先全部留在 `main.swift` |
| 商业授权 | Breeze 非商用 | Provider 隔离 + 商用 TTS 替换 |
| 旧配置丢失 | `<= 4` 模块被忽略 | Phase 2 显式迁移，不再静默丢弃 |
| Web 与原生分裂 | 两套独立实现 | Phase 4 明确共享协议，或标记 Web 为降级端 |

**最小可演示成果（Phase 1 结束时）**：界面完全不变，但「老师为什么这么讲、为什么判对、为什么回退」第一次有了结构化事件日志；之后接任何模型都只是换一个 `LessonPolicy`，不用再动 7000 行主文件与 SwiftUI。

---

## 八、与上一版规划书的关系

`outputs/11-通用一对一AI私教平台-产品与技术规划书.md:1` 负责回答「**做成什么产品、怎么赚钱、怎么开源**」；本文负责回答「**怎么把它真的做成一个专项 Agent，且不把现有成果推倒重来**」。两者不冲突：11 是产品总纲，12 是工程落地与审核底稿。

*编制：2026-11-12 · 更新：2026-11-13 · 状态：Phase 1–3 及 Phase 4–5 本地内核/参考后端/评测基建已落地并全部验证通过；剩余线上云端部署、WebRTC 全双工流媒体与商业运营系统待生产立项*

---

## 九、审核记录（写完后的复核）

审核方式：逐条回读 `work/TutorVoiceNative/Sources/main.swift`、`work/TutorVoiceNative/build.sh`、`~/Library/Application Support/同桌老师/voice-settings.json`、Hugging Face 模型卡与现有 `outputs/` 文档；不依赖规划书自身陈述。

### 9.1 已核实为「真」的关键断言
- `build.sh:1` 确实只用 `swiftc ... "$ROOT/Sources/main.swift" -o ...` 编译单文件；`Info.plist` 已含 `NSMicrophoneUsageDescription` 与 `NSSpeechRecognitionUsageDescription`，`CFBundleVersion` 为 `0.3.0`。
- `Teacher` 起始于 `main.swift:2582`，`submitAnswer()` 在 `3218`，`showStep()` 在 `3325`，`requestDynamicSocraticReply()` 在 `3287` 且 `timeoutInterval = 3.2`（`3291`）。
- `LessonStep.accepts()` 在 `main.swift:832`；`answerText / awaiting / stepIndex / status` 等状态确实集中在 `Teacher`。
- `useDynamicLLM` 默认 `false`（`main.swift:166`），`llmAPIKey` 默认空（`169`）；当前保存的 `voice-settings.json` 亦为 `false` / 空 Key。故「没有接 LLM 作为老师大脑」成立。
- 半双工链路成立：`showStep()` 在 `speak(...)` 的 completion 里才 `enterListeningState()`；静默提交定时器为 `1.8` 秒（`main.swift:650`）。
- 「资料先行」成立：`startLesson()` 在 `isCourseReady == false` 时 `showingCourseSetup = true` 并 return；`buildStepsFromMaterials()` 确为章节名套模板；`chooseStart()` / `chooseStartFromBeginning()` 存在。
- `.tutorcourse.json` 现状成立：`exportCoursePack()` 直接 `JSONEncoder().encode(currentCourse)`，无 `schemaVersion` 等包裹层；示例包顶层即 `id / name / category / steps`。
- 模块数约束成立：`main.swift:2692` 为 `if v.count <= 4`。
- 预置资料库实际为 **33 个** `pack(...)`（`main.swift:1234`–`1409`），覆盖 CET4/6、纽约时报近 100 天、民法典、乐理、美术、地理、医学、日语等；因此 11 号规划书写的「25+」是保守表述，无夸大。
- `scheduleBadge` 是字符串展示（如 `已掌握 · 3天后回访`），无 `dueAt / easeFactor` 等字段；「没有真实遗忘曲线调度」成立。
- `Breeze-TTS-2-mlx-8bit` 模型卡标注 `license: other` / `breezeblue-research-and-non-commercial-license`；商业风险成立。
- Web 原型 `outputs/02-语音家教体验小样.html` 与原生 `outputs/同桌老师原生版.app` 并存，且主源码为 Swift 单文件；「Web 保留但不同步」成立。

### 9.2 审核中修正的问题
| # | 原稿问题 | 修正 |
| :--- | :--- | :--- |
| 1 | `LessonStep.accepts()` 误引 `:817`（那是 `struct LessonStep` 声明行） | 改为 `main.swift:832` |
| 2 | `v.count <= 4` 误写为「`main.swift:2695` 附近」 | 精确为 `main.swift:2692` |
| 3 | 3.2 的 Swift 代码块含未定义类型，易被误读为可直接编译 | 增加「接口示意 / 不能直接编译」说明 |
| 4 | 「模块配置丢失」在风险表里语气偏像缺陷 | 已在 2.2 与 Phase 2 明确为当前 declutter 策略 + 显式迁移，非紧急 bug |

### 9.3 审核后仍需注意的边界（不改计划，仅标注）
- 本文 §3.2 的 `LessonTurn` 是**目标协议**，不是现有代码；Phase 1 才落地。
- §5 表中 `GLM-4.7-Flash` 的「MIT / 30B-A3B MoE / tool calling」来自模型卡，可行但尚未在本工程压测；「首包 < 300ms」是产品目标，不是已测数值。
- §4 的 `SubjectPolicyPack / ModuleTool` 是建议命名；现有代码对应物为 `SubjectCategory` + `LearningModule` + 各 `*LabView`，尚未注册化。
- §6 Phase 3 的 `POST /v1/lesson/turn` 尚未存在；当前唯一网络教学调用是可选的 `requestDynamicSocraticReply()`。
- 11 号规划书 §6 把「25+ 预置学科包」标为 `[x] 已完成`，代码核实为 33 个，结论正确；但 11 号文中「R1 清旧账 / 1/3/7 天」带有产品叙事色彩，真实调度尚未实现，已在本文 2.2 显式拆清，避免两份文档互相「证明」未实现功能。

**审核结论**：计划书可作为 Phase 1 开工依据；事实层与规划层已分离，引用行号已校正，未改动任何代码、未重建 App。
