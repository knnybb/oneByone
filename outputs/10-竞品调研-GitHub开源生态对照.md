# 同桌老师 (TutorVoice) · 开源竞品调研对照

> 调研时间：2026-11-12
> 数据来源：GitHub Search API / GitHub 搜索页 + 各仓库 `README.md` 直读。匿名 API 部分查询触发限流，Star 数为抓取当时数值，仅作量级参考。
> 结论先行：**有相似的，但没有「完全同构」的。** 竞品普遍只做到你项目里的 1–2 个切片，且几乎全部依赖云端 API。

---

## 一、最接近的开源项目（按相似度排序）

| 项目 | Star | 做了什么 | 与你项目的差距 |
| :--- | :--- | :--- | :--- |
| [llSourcell/mathvoice](https://github.com/llSourcell/mathvoice) | 20 | Voice-first + Socratic 三智能体（Brain / Whiteboard / Voice），Web Speech API，Claude 驱动，数学白板 KaTeX + Mafs | 只做数学单科；依赖 Claude 云 API；无错题记忆曲线、无知识点导图、无资料导入、无课程包、无原生桌面端 |
| [MXC-CKK/huoshu（活书）](https://github.com/MXC-CKK/huoshu) | 5 | **中文项目**：教材 → 交互知识图谱 + Socratic 教学 + RAG + SM-2 间隔复习，MIT，401 tests | 纯文字/RAG 交互，无语音一对一、无本机离线 TTS、无多学科专用模块、无可交换课程包格式 |
| [artcc/freelingo](https://github.com/artcc/freelingo) | 261 | 自托管语言学习平台：本地/云 LLM、CEFR 学习计划、AI 语音对话、闪卡、间隔复习，AGPL v3 | 定位是「语言学习平台」而非通用家教；无通用教学状态机、无乐理/理科/法科模块、无 macOS 原生客户端 |
| [xamzar/socratic-watchdog](https://github.com/xamzar/socratic-watchdog) | 2 | 盯着 Jupyter Notebook，代码跑偏时用 **TTS 说出**苏格拉底式引导问题，答对撒花 | Colab 玩具级 demo，只覆盖编程单场景，无课程体系与平台化 |
| [IdkwhatImD0ing/AdaptEd](https://github.com/IdkwhatImD0ing/AdaptEd) | 20 | "Lectures that talk back"：实时语音对话 + Gemini 动态幻灯片 + 情绪感知语速，LA Hacks 获奖作品 | Hackathon 项目，无持久错题库/知识图谱/课程包，仍是「讲座」而非一对一清错题 |
| [tryskilly/skilly](https://github.com/tryskilly/skilly) | 35 | Voice-first AI tutor，能看你的屏幕 | 侧重屏幕视觉辅助，无结构化教学状态机与多学科模块 |
| [Sudhanshukumar0007/CognitiveSB](https://github.com/Sudhanshukumar0007/CognitiveSB) | 4 | PDF / YouTube → Socratic tutor + 知识图谱 + 闪卡 + SM-2 间隔复习（LangGraph + SQLite） | 与「活书」类似：资料→图谱→复习这条线很像，但完全不语音、不本机、不沉浸式 |
| [CipherCraze/SpeakGenie-AI-Tutor](https://github.com/CipherCraze/SpeakGenie-AI-Tutor) | 16 | 英语学习：语音交互 + 角色扮演场景 + 多语言 | 单科（英语），依赖 Google Generative AI / Convex 云 |
| [s4tech-ai/offline-spoken-tutor](https://github.com/s4tech-ai/offline-spoken-tutor) | 0 | 离线口语家教：llama.cpp + 本地 ASR + 本地 TTS | 少数「本机离线」路线，但只是英语口语练习，无教学状态机与平台化 |
| [speaktosi/ai-english-tutor](https://github.com/speaktosi/ai-english-tutor) | 1 | Windows 开源英语口语家教，MuseTalk 数字人头像 + 克隆音色 + 长期记忆，MIT | 只做英语口语；需自带 LLM Key；无多学科、无知识图谱、无课程包 |
| [shresthamishra76/Converso-SaaS-App](https://github.com/shresthamishra76/Converso-SaaS-App) | 0 | 语音家教 SaaS 模板：Vapi / Deepgram / GPT-4 / ElevenLabs + Clerk 订阅 + Supabase | 纯 SaaS 脚手架（最接近你的「商业化」设想），但没有教学法内核，全链路云 API 计费 |
| [AkshitIreddy/AI-Powered-Video-Tutorial-Generator](https://github.com/AkshitIreddy/AI-Powered-Video-Tutorial-Generator) | 321 | 生成/编辑 AI 视频教程，带时间线、虚拟讲师与多音色 | Star 最高但方向不同：**生成录播视频**，不是实时一对一互动 |

其他零散命中：`zicojiao/ai-math-tutor`（看白板讲数学）、`AyaSareej/Realtime-English-Tutor`（Silero VAD + Faster-Whisper + Piper TTS + 实验性打断）、`AqsaAliRazaJamali/ai-study-assistant`（Gemini + RAG + 动态测验）、`cp717/tutor_agent`（Socratic prompt + memory stream）、`goncalvespedroo/sokra-tutor`（持久学生记忆）。

### 闭源商业参照（未逐条联网核验，仅作定位参考）
Khanmigo（苏格拉底式辅导）、ChatGPT 语音 / 学习模式、Google Gemini 引导式学习（LearnLM）、Duolingo 语音角色扮演、Synthesis Tutor（数学）、Speak（口语）。**它们真正构成竞争压力的是「大模型厂商自带语音 + 自带学习模式」**，而不是上面这些开源小项目。

---

## 二、把竞品拼起来看：你的项目正好落在三者交集

```
   语音一对一          苏格拉底教学法           资料→图谱→间隔复习
   (mathvoice /        (Socratic Watchdog /     (活书 / CognitiveSB /
    AdaptEd /           Khanmigo /               freelingo 闪卡)
    Realtime-Tutor)     mathvoice Brain)
          \                   |                   /
           \                  |                  /
            +---- 同桌老师 TutorVoice ----------+
                  + 本机离线全链路 (Breeze MLX + Apple Speech + 可选 Ollama)
                  + 通用多学科可插拔模块
                  + R1–R7 显式教学状态机
                  + .tutorcourse.json 课程包标准
                  + macOS 原生沉浸舞台 (声学光球 + 双模式收音)
```

**目前没有检索到任何一个开源项目同时具备上述 6 项。**

---

## 三、你的 6 个真实差异化壁垒（也是 README 该主打的点）

1. **本机离线全链路、零 API Key**：`Breeze-TTS-2-mlx-8bit` (Apple Silicon MLX) + Apple `Speech` ASR + 可选本地 Ollama。竞品除 `offline-spoken-tutor`（0★）外几乎全部绑定 Claude / Gemini / OpenAI / ElevenLabs / Deepgram。
2. **把「教学法」写成可复用状态机，而不是一句 Prompt**：R1 清旧账（1/3/7 天到期错题）→ R2 讲一点（30 秒口语上限）→ R3 立判分（锁定因果采分词）→ R4 顺势追问 → R5 先预测再验真沙盒 → R6 学习成果归属认领（防「能力幻觉」）→ R7 三句收尾。竞品的 Socratic 基本都是 system prompt 里的一句「不要直接给答案」。
3. **通用学科引擎 + 学科专用可插拔模块**：英语（词卡检测 / 外刊双语精读）、音乐（WebAudio 泛音钢琴 / 和弦听辨 / BPM 节拍器视唱）、理科（数值验真）、文科（法条要件核验）、编程（双写时序日志），以及 `＋ 新建学科`。开源侧基本全是单科。
4. **资料 → 知识导图 → 语音课闭环**：`.md`/`.txt`/代码/`.pdf` 解析成主干→分支→考点，节点带 `未学/待清/已掌握`，点节点即可「让老师讲透」或「语音抽查（答对变绿）」。
5. **`.tutorcourse.json` 课程包 = 类 Anki 牌组的生态位**：竞品要么是内置固定课程，要么是纯聊天；没有一个把「可交换、可分享、可付费的课程包格式」当成核心协议。
6. **临场救急三键 + 双模式收音的「上课仪式感」**：`💡 换类比` / `🧩 补10分钟前置` / `✋ 我来费曼复述`，加上自动免提（静默 1.8s 自动提交）与按键说话。竞品极少允许学生主动打断并改写教学路径。

---

## 四、空白点与风险（诚实版）

- **你刚提的「不要自动加载内容 / 先导入资料 / 选章节起点 / 预置四级六级词库与 NYT 百日文章库」也是竞品空白**：现有项目要么内置写死课程，要么直接开聊，没有「资料先行 → 解析 → 由用户指定从哪一章哪一节开讲」这套开课协议。它同时是很好的产品差异点。
- **最大风险不是开源竞品，是模型厂商降维**：ChatGPT / Gemini 的原生语音 + 学习模式一旦做好，单靠「能说话」没有护城河。护城河必须押在「教学状态机 + 课程包标准 + 本机隐私离线 + 学科模块生态」。
- **语音权重合规**：本机 `Breeze-TTS-2-mlx-8bit` 适合个人学习与开源演示；商业化收费需切换为商用授权语音或自建实时管线（详见 `09-通用沉浸式学习平台-开源与商业化白皮书.md`）。
- **开源冷启动建议**：README 首屏用一张图讲清 R1–R7；提供 3–5 个可直接导入的 `.tutorcourse.json`（四级词库、NYT 精读、乐理入门、Redis 八股、民法典案例）；发起 `awesome-tutorvoice-courses` 社区牌组仓库；录 60 秒「学生答错 → 老师换类比 → 学生费曼复述」的实机视频。
