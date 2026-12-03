<div align="center">

<img src="outputs/同桌老师-图标.png" width="96" height="96" alt="oneByone Logo" style="border-radius: 22px;" />

# oneByone · 同桌老师 (TutorVoice)

**通用一对一沉浸式语音学习平台 · Voice-First 1-on-1 Guarded AI Tutor**

[![Platform](https://img.shields.io/badge/Platform-macOS_13%2B_%7C_Windows_(Web)-18181B?style=flat-square&logo=apple)](#)
[![Swift](https://img.shields.io/badge/Swift_5.9%2B-SwiftUI_Native-F05138?style=flat-square&logo=swift)](#)
[![Backend](https://img.shields.io/badge/Agent_Backend-Python_3.9%2B_Stdlib-3776AB?style=flat-square&logo=python)](#)
[![Voice Engine](https://img.shields.io/badge/TTS-Breeze--TTS--2_(MLX_%2F_Win_GGUF)-10A37F?style=flat-square)](#)
[![ASR](https://img.shields.io/badge/ASR-Apple_Speech_%7C_Web_Speech-2563EB?style=flat-square)](#)
[![Course Pack](https://img.shields.io/badge/Protocol-.tutorcourse.json-7C3AED?style=flat-square)](#)
[![License](https://img.shields.io/badge/License-MIT-D97706?style=flat-square)](LICENSE)

*拒绝千篇一律的 AI 文字墙，让学习回归「真人老师坐在你身边一对一提问、画图、追问、听你复述」的沉浸体验。*

[设计原点](outputs/01-产品蓝图-语音一对一家教.md) ·
[产品与技术规划](outputs/11-通用一对一AI私教平台-产品与技术规划书.md) ·
[Agent 化实施计划](outputs/12-专项教学Agent化实施计划书.md) ·
[本机语音部署 (Mac)](outputs/08-Breeze-MLX本机语音说明.md) ·
[本机语音部署 (Windows)](outputs/13-Breeze-Windows本机语音说明.md) ·
[开源与商业化白皮书](outputs/09-通用沉浸式学习平台-开源与商业化白皮书.md) ·
[GitHub 竞品调研](outputs/10-竞品调研-GitHub开源生态对照.md) ·
[更新日志](CHANGELOG.md) ·
[贡献指南](CONTRIBUTING.md)

</div>

---

## 📸 界面预览 (macOS Native Preview)

![oneByone macOS 原生版预览](docs/assets/preview-macos.png)

---

## 💡 为什么做 `oneByone`？（从真实学习痛点出发）

在用传统 AI 学习（例如跟着 AI 学 `hm-dianping` 里的 Redis 缓存穿透与双写一致性）时，最大的痛点是：
1. **文字冗长催眠**：AI 动辄输出 800 字长篇大论，看着以为全懂了（**能力幻觉 Illusion of Competence**），合上电脑却写不出三行核心逻辑。
2. **单向填鸭、缺乏追问**：真人私教不会一口气把答案倒给你，而是**先查你上次哪道题没吃透 → 讲半分钟核心因果 → 停下来看你能不能自己接上后半句**。
3. **缺少学科专属教具与知识沉淀**：学英语需要词卡检测与外刊精读，学音乐需要听和弦色彩与打节拍视唱，学数理化生与政史地法需要公式切线实验、要件推演以及可持续复盘的双向链接知识图谱。

**`oneByone`（同桌老师）** 将这套真实一对一私教体验提炼成了一套**确定性状态机 + Guardian 护栏驱动的通用跨学科语音学习平台**。

---

## 🧠 核心架构与技术特性

```text
+---------------------------------------------------------------------------------------+
|                          oneByone · 同桌老师 (TutorVoice)                             |
+------------------------------------+--------------------------------------------------+
|  🎙 左侧：一对一语音沉浸舞台       |  🗂 右侧：可插拔多学科工作台 (15 个模块按科挂载)  |
|  - 声学光球 (随老师发声/收音波动)  |  - [当前讲解] R1-R7 苏格拉底对话与临场救急       |
|  - 临场救急三键：                  |  - [关系图谱] Obsidian 风力导向星图 + 树状导图   |
|    💡 没听懂·换类比                |  - [Markdown 笔记] [[双链]] 自动补全、反链与复盘 |
|    🧩 补 10 分钟前置               |  - [学科专项台] 词测/外刊/合成器钢琴/节拍器/     |
|    ✋ 我来费曼复述                 |    公式实验/法条推演/色彩构图/时空沙盘/意象作文  |
|  - 双模式收音底栏：                |  - [学习资料] 25+ 预置全科包 + 智能备课起止自选  |
|    自动免提 (静默1.8s提交) / 按键  |  - [＋ 模块] 自由勾选模块并持久化布局            |
+------------------------------------+--------------------------------------------------+
|  🛡 教学大脑与护栏层 (TutorBackend · 127.0.0.1:8787 · Python 3 标准库零依赖)          |
|  - 课节契约：explain / ask / transition / recap 四模式状态机 + SSE 流式输出           |
|  - Guardian 双端防线：剥离 <think>、防答案泄露自动改写、矛盾修正、低置信度兜底        |
|  - 错题基因与同步：Error Genes 识别、prior_hits 多轮结转、/v1/state/sync 版本化同步   |
+---------------------------------------------------------------------------------------+
|  ⚡ 多模型网关与离线语音引擎层 (支持纯离线免 Key，也可一键接入主流云端/本地大模型)    |
|  - LLM 网关：DeepSeek / Claude / 智谱 GLM / 通义千问 / Kimi / OpenAI / Gemini / Ollama|
|  - 语音合成：Breeze-TTS-2-mlx-8bit (Mac MLX) / Breeze-TTS-2.cpp (Win Vulkan/CPU GGUF)|
|  - 语音识别：Apple Speech SFSpeechRecognizer (中/英自动切换) + Web Speech API         |
+---------------------------------------------------------------------------------------+
```

### 1. R1–R7 跨学科教学状态机与 Guardian 护栏
系统并非自由聊天的通用大模型套壳，而是由**确定性教学状态机 + 服务端/客户端双端 Guardian** 共同裁决课堂推进：

| 阶段 | 状态机规则 | 课堂实际表现与技术约束 |
| :--- | :--- | :--- |
| **R1 · 清旧账** | 开场优先抽查 `1 / 3 / 7 天` 到期错题 | 不问泛泛的“今天学什么”，直接从上次卡住的半道题与高频错题基因（`Error Genes`）切入 |
| **R2 · 讲一点** | 每次开口 ≤ 30 秒（`explain` 模式 ≤ 110 字） | 配合生活化类比与渐进式板书，讲清一个微概念后立即交还话筒 |
| **R3 · 立判分** | 提问前锁定核心因果采分词 | 支持反水词拦截、否定句与反向因果误判识别，不接受含糊蒙混过关 |
| **R4 · 顺势追问** | 答对一半时结转 `prior_hits` 追问另一半 | 肯定已命中部分并顺势追问遗漏要件；未达标时 Guardian 强制锁定不放行下一题 |
| **R5 · 先测后验** | 先让学生预测结果，再用真实证据核对 | 结合 **R5 验真沙盒**与智能备课生成的 `verify_predictions` 提示语，用反例/实验核验直觉 |
| **R6 · 认领归属** | 区分「独立推导」与「脚手架提示后答对」 | 在 `masteryDeltas` 与知识节点中如实记录归属，避免把提示当掌握 |
| **R7 · 三句收尾** | `recap` 模式用三句以内收束主线 | 汇总本节因果链、点出待巩固项并附下节课预习钩子，导出结构化 Markdown 复盘战报 |

- **Guardian 实时护栏（`pedagogy.py` & Web 客户端双校验）**：自动剥离 `<think>` 推理标签（含 SSE 流式增量过滤）、检测并改写提前泄露答案的提示语（Anti-Leakage Rewrite）、修正结论与判分自相矛盾的输出，并在网关异常或低置信度时自动回退至本地确定性脚本引擎。
- **错误基因追踪（Error Genes）**：同一知识点或推理模式累计出错 `>= 2` 次时，自动注入反例追问与前置补课建议。

### 2. Obsidian 风格双链关系图谱 & 内置 Markdown 笔记台
- **双视图关系图谱（`InteractiveGraphView` + `GraphPhysicsEngine`）**：支持**力导向关系星图**与**树状导图**一键切换；节点按 `课程主干 / 已掌握 / 待巩固 / 到期复习 / 未学节点 / 双链笔记 / 错题节点 / #标签` 8 类分组着色，带方向箭头、缩放标签渐隐、检索高亮及 SRS 到期提醒，点击节点即可跳转编辑笔记或发起语音抽查。
- **内置 Markdown `[[双链]]` 笔记工作台（`MarkdownNotesWorkspaceView` + `ObsidianVaultService`）**：支持输入 `[[` 自动补全课程节点与笔记标题、双向链接（Backlinks）与 `#标签` 索引，以及 9 节结构化课堂复盘一键沉淀。

### 3. 「资料先行 + 自选章节起点」与全科 15 个可插拔模块
- **智能备课与起点自选**：导入本地 `.md` / `.txt` / `.pdf`（原生端支持文本 PDF 与 Apple Vision 离线 OCR）或代码文件，或选择内置 **25+ 全学科大纲引导包**（四六级、纽约时报主题、经济学人、高数/线代、大学物理、高中化生、民法典/刑法、古诗文、地理大气环流、宋代山水画、爵士和声、Redis/OS/算法等）后，可调用 `/v1/lesson/plan` 解析全书章节与先修链，自由选择**从头开讲**或**从任意章节切入**。
- **可插拔模块栏（macOS 原生端 15 个模块 · Web 单页端 10 个核心/语言/音乐模块 + 5 个预置包）**：
  - **通用核心**：`当前讲解`、`关系图谱`、`错题队列`、`精讲文章`、`Markdown 笔记 / 板书终端`、`学习资料`
  - **英语专项**：`单词检测`（词根拆解、听音拼写）、`英语文章阅读`（双语对照、长难句骨架拆解）
  - **音乐专项**：`乐理学习`（`AVAudioEngine` 实时泛音合成可弹奏键盘 + 五线谱/简谱对照）、`歌曲练习`（60–140 BPM 节拍器 + 视唱跟练）
  - **理科 / 文科 / 美术 / 语文专项**：`公式实验台`（参数切线 R5 验真）、`法条要件推演`（构成要件勾选与 What-If 案情反转）、`色彩构图台`（黄金分割/三分法/透视灭点与冷暖对比）、`时空沙盘`（季节/太阳直射点/气压带季风偏转）、`意象与作文坊`（古诗文意象与思辨升格句对照）

### 4. 多模型接入与 `.tutorcourse.json` 开放课程包协议
- **内置主流模型目录（`CloudLLMProviderCatalog`）**：原生支持 **DeepSeek**、**Anthropic Claude（原生 Messages 协议）**、**智谱 BigModel (GLM)**、**阿里云通义千问 (DashScope)**、**Moonshot Kimi**、**OpenAI**、**Google Gemini**、**本机 Ollama (`11434`)**、**本地专项网关 (`8787`)** 以及自定义兼容接口；同时兼容纯离线规则模式（零 API Key 即可开课）。
- **开放课程包协议**：课程含思维导图树、错题队列、语音脚本与专项素材，可一键导出/导入 `.tutorcourse.json`。内置示例：[`示例课程包-高三地理大气环流.tutorcourse.json`](outputs/示例课程包-高三地理大气环流.tutorcourse.json)。

---

## 🚀 快速开始 (Quick Start)

### 环境要求
- **macOS 原生版**：macOS 13.0+（Apple Silicon 推荐；运行 Breeze MLX 需 Apple Silicon）
- **Windows 端（Web 桌面窗口 + 本地语音）**：Windows 10/11 + Edge 或 Chrome（运行 Breeze-TTS-2 建议使用支持 Vulkan 且显存 ≥ 4 GB 的显卡，无独立显卡可自动或 `--cpu` 回退至 AVX2 CPU）
- **后端服务 (`TutorBackend`)**：Python 3.9+（仅依赖标准库，无需 `pip install`）
- **源码编译 / 运行 Swift 测试**：Xcode 15+ / Swift 5.9+ 命令行工具

### 方式一：直接运行 macOS 原生版（推荐）
```bash
# 克隆仓库
git clone https://github.com/knnybb/oneByone.git
cd oneByone

# 直接启动已编译打包好的 macOS 原生桌面端
open "outputs/同桌老师原生版.app"
```
> 打开原生应用后，如需使用托管 `8787` 后端，应用会自动按需拉起内嵌的 `TutorBackend/server.py`（自动注入一次性会话 Token）；若本机已安装 Breeze MLX 权重，也会自动检测并按需拉起 `8080` 离线语音服务。不填写任何云端 API Key 也可直接用离线脚本大脑 + 系统语音开课。

### 方式二：运行 Web 版（macOS / Windows 通用）
```bash
# macOS：离线单页体验（或 Chrome 独立窗口包装器）
open "outputs/02-语音家教体验小样.html"
# 或
open "outputs/同桌老师.app"
```
**Windows 一键启动桌面应用窗口**：
```powershell
# 自动按需拉起 Breeze-TTS-2 (8080) + TutorBackend (8787)，并以 Edge/Chrome 独立应用窗口打开
work\BreezeWin\start_tutor_win.bat
```
如需手动在浏览器中使用 `8787` SSE 流式后端与 `/v1/state/sync` 档案同步，请先按「方式三」启动本地后端，然后访问 `http://127.0.0.1:8787/`。

> **Web 端语音增强**：支持 Breeze WebSocket（`8081`）连续推流与 WSOLA 保调变速、6 组 Voice Design 语气预设与快速声音克隆、16 kHz WAV 录音 + `8787` ASR 转写兜底（中英混读/离线 Whisper）、AEC+VAD 免按键纯语音打断，以及左侧状态胶囊一键拉起本地 `8080` 语音服务。

### 方式三：独立启动本地 `TutorBackend` 服务（Port `8787`）
`TutorBackend` 默认开启鉴权保护：当未配置 `TUTOR_SESSION_TOKEN` 时，手动调试需显式设置 `TUTOR_ALLOW_DEV_ANON=1` 才放行 `/v1/*` 接口。

```bash
# 本地开发模式启动（允许本机匿名调用 /v1/* 接口）
TUTOR_ALLOW_DEV_ANON=1 python3 work/TutorBackend/server.py

# 或配置鉴权 Token 与云端模型 Key 后启动
TUTOR_SESSION_TOKEN="your-local-token" \
GLM_API_KEY="your-api-key" \
python3 work/TutorBackend/server.py
```

<details>
<summary>查看 TutorBackend 核心接口与环境变量说明</summary>

#### 核心 HTTP 接口
| 方法与路径 | 说明 |
| :--- | :--- |
| `GET /` · `GET /index.html` | 直接托管 Web 版单页界面（`outputs/02-语音家教体验小样.html`） |
| `GET /health` | 健康检查与当前网关/模型/本地语音（`8080`）/ASR 状态 |
| `POST /v1/lesson/turn` | Guarded Education Agent 课堂轮次接口（支持 JSON 与 `stream: true` SSE 流式） |
| `POST /v1/lesson/plan` | 基于资料目录与摘要生成章节计划、先修链与 R5 预测提示语 |
| `GET / POST / DELETE /v1/state/sync` | 学习档案版本化同步（乐观并发校验与隐私逻辑删除） |
| `POST /v1/tts/speech` | 云端商业 TTS 代理（含 SSRF 与 DNS 重绑定防护） |
| `GET /v1/tts/local/status` · `POST /v1/tts/local/start` | 探测本地 Breeze `8080` 状态并按需一键拉起（仅限 loopback） |
| `POST /v1/asr/transcribe` | 语音转写接口（支持本机 `mlx_whisper` / `whisper` / `whisper-cli` 或兼容 OpenAI `/v1/audio/transcriptions` 端点） |
| `GET /v1/downloads/info` · `/v1/tts/model/manifest` · `/v1/tts/model/files/<path>` | 模型下载源信息与内网本地模型分发（支持 Range 断点续传） |

#### 常用环境变量
- `TUTOR_HOST` / `TUTOR_PORT`：监听地址与端口（默认 `127.0.0.1` / `8787`）
- `TUTOR_SESSION_TOKEN` / `TUTOR_ALLOW_DEV_ANON=1`：接口 Bearer Token 或本机开发免鉴权开关
- `GLM_API_KEY` / `OPENAI_API_KEY`、`GLM_BASE_URL`、`GLM_MODEL`、`GLM_FALLBACK_MODELS`：上游大模型网关配置（默认 `glm-4.7-flash`）
- `TUTOR_STATE_DIR`：状态同步落盘目录（默认 `~/.local/share/onebyone/state`）
- `TUTOR_RATE_LIMIT_RPM`：单客户端每分钟请求限流（默认 `60`）
- `CLOUD_TTS_URL` / `CLOUD_TTS_API_KEY`：可选商业 TTS 上游代理配置

</details>

### 方式四：安装并启动本机 Breeze-TTS-2 离线神经语音（Port `8080`，Mac / Windows 均支持）
项目默认优先连接 `http://127.0.0.1:8080/v1/audio/speech`（未启动时自动回退系统/浏览器语音，不影响核心教学）。

#### macOS (Apple Silicon · `Breeze-TTS-2-mlx-8bit`)
1. **一键安装推理服务环境并下载 8-bit 语音模型权重**（权重也可在原生客户端「设置」中图形化下载）：
```bash
# 首次克隆仓库后，拉取 gust-breeze-tts-2-mlx-server 并安装 .venv 依赖（仅需一次）
bash work/BreezeMLX/setup_server.sh

# 默认从 HF-Mirror 国内镜像断点续传下载（也可附加 --with-server 一并安装服务端）
bash work/BreezeMLX/download_model.sh

# 或指定 HuggingFace 官方源 / 导入本地离线压缩包
bash work/BreezeMLX/download_model.sh --source huggingface
# bash work/BreezeMLX/download_model.sh --import-archive /path/to/breeze-model.tar.gz
```
2. **启动本机语音服务**：
```bash
bash work/BreezeMLX/start.command
# 或后台静默启动：bash work/BreezeMLX/start.sh
```
完整部署与排障见 [`outputs/08-Breeze-MLX本机语音说明.md`](outputs/08-Breeze-MLX本机语音说明.md)。

#### Windows (Vulkan GPU / CPU · `Breeze-TTS-2.cpp` GGUF)
Windows 通过 [`HoppouAI/Breeze-TTS-2.cpp`](https://github.com/HoppouAI/Breeze-TTS-2.cpp) 运行 GGUF 量化权重（与 Mac 版共享完全相同的 `8080` 流式 PCM 接口，因单文件 2.5–3.6 GB 超过 GitHub 100 MB 限制，通过脚本一键安装并自动忽略出 Git）：
```powershell
# 1. 一键下载 Windows Vulkan 运行时 (breeze-server.exe) 与 q8_0 权重（可选 -Variant q4_k 轻量版）
work\BreezeWin\download_model.bat
# 或 PowerShell：powershell -ExecutionPolicy Bypass -File work\BreezeWin\download_model.ps1 -Variant q4_k

# 2. 单独启动 Windows 语音服务（或直接用 work\BreezeWin\start_tutor_win.bat 一键全启动）
work\BreezeWin\start.bat
```
完整部署、量化版本对比与离线导入见 [`outputs/13-Breeze-Windows本机语音说明.md`](outputs/13-Breeze-Windows本机语音说明.md)。

---

## 🛠 开发、测试与打包 (Development & Testing)

当你修改了 Swift 原生源码、`TutorBackend` 逻辑或 Web 单页代码后，可运行以下命令完成全量验证与打包：

```bash
# 1. 运行 macOS 原生核心库 Swift 单元测试
swift test --package-path work/TutorVoiceNative

# 2. 运行 Python 后端与 Web JS 沙盒单元测试（含 Node VM 校验）
python3 -m unittest discover -s work/TutorBackend -p "test_*.py" -v

# 3. 运行离线教学状态机、Guardian 与 Cassette 回放回归评测
python3 work/TutorBackend/run_eval.py

# 4. 重新编译本地开发包至 outputs/同桌老师原生版.app（自动内嵌 TutorBackend；默认 ad-hoc 签名，设置 CODESIGN_IDENTITY 可用 Developer ID 签名）
bash work/TutorVoiceNative/build.sh

# 5. 生成用于 GitHub / Gitee Releases 的分发归档包至 dist/
bash scripts/package_for_release.sh
```

---

## 📁 仓库结构 (Repository Structure)

```text
oneByone/
├── README.md                                            # 项目总览、架构与使用指南
├── LICENSE                                              # MIT 开源许可证与模型权重合规说明
├── CONTRIBUTING.md                                      # 课程包与可插拔模块贡献指南
├── CHANGELOG.md                                         # 版本演进记录
├── .gitignore                                           # 忽略多 GB 模型缓存、构建产物与本地配置
├── .gitattributes                                       # GitHub Linguist 语言统计与二进制规范
├── docs/
│   └── assets/
│       └── preview-macos.png                            # macOS 原生端实机界面截图
├── scripts/
│   └── package_for_release.sh                           # Release 分发包打包脚本
├── work/
│   ├── TutorVoiceNative/
│   │   ├── Package.swift                                # SwiftPM 清单 (TutorVoiceKit / TutorVoiceApp / Tests)
│   │   ├── Sources/
│   │   │   ├── App/                                     # 应用入口 (TutorVoiceApp.swift)
│   │   │   ├── Core/                                    # 语音合成/识别、Breeze/8787 进程管理、下载与安全设置
│   │   │   ├── Data/                                    # 预置课程/资料库、图谱物理引擎、LLM 目录、Obsidian 与沙盒
│   │   │   ├── Models/                                  # 领域模型与课堂反馈结构体
│   │   │   ├── Runtime/                                 # Agent 运行时协议、SSE 流式客户端与状态调度
│   │   │   ├── ViewModels/                              # 核心教学视图模型 (Teacher.swift)
│   │   │   └── Views/                                   # 主工作台、交互关系图谱、Markdown 笔记与学科教具视图
│   │   ├── Tests/TutorVoiceKitTests/                    # Round1-5 门禁、契约与核心单元测试 (106 项)
│   │   └── build.sh                                     # 原生应用一键编译签名与后端内嵌打包脚本
│   ├── TutorBackend/
│   │   ├── server.py                                    # 零依赖 Agent 网关、SSE 流式代理、SSRF 防护与状态同步
│   │   ├── pedagogy.py                                  # R1-R7 策略包、采分判定、Error Genes 与 Guardian 护栏
│   │   ├── eval_cases.json                              # 状态机与 Guardian 回归用例集
│   │   ├── cassettes/                                   # 离线多轮对话与流式响应回放夹具
│   │   ├── run_eval.py                                  # 隔离目录的离线回归评测脚本
│   │   ├── test_server.py                               # 后端安全、状态机与契约单测
│   │   ├── test_breeze_win.py                           # Windows Breeze-TTS-2 启动器与脚本单测
│   │   └── test_web_ui.py                               # Web 单页 JS 逻辑 Node 沙盒门禁测试
│   ├── BreezeMLX/
│   │   ├── bin/launch_server.py                         # macOS Breeze-TTS-2 MLX 动态快照解析启动器
│   │   ├── setup_server.sh                              # macOS Breeze MLX 推理服务端与 .venv 一键安装脚本
│   │   ├── download_model.sh                            # macOS 一键镜像下载与离线权重导入脚本
│   │   ├── start.sh                                     # 命令行后台启动脚本
│   │   └── start.command                                # 双击启动脚本
│   └── BreezeWin/
│       ├── bin/launch_server.py                         # Windows Breeze-TTS-2.cpp 路径解析与启动器
│       ├── download_model.ps1 / .bat                    # Windows 运行时与 GGUF 权重一键下载/导入脚本
│       ├── start.ps1 / .bat                             # Windows 语音服务后台启动脚本
│       └── start_tutor_win.ps1 / .bat                   # Windows 一键启动 (8080 语音 + 8787 后端 + 独立窗口)
└── outputs/
    ├── 同桌老师原生版.app                                # 开箱即用的 macOS 原生桌面应用
    ├── 02-语音家教体验小样.html                           # 多学科通用平台 Web 单页版
    ├── 同桌老师.app                                      # Web 版 Chrome 独立窗口包装器
    ├── 示例课程包-高三地理大气环流.tutorcourse.json       # 可直接导入测试的标准课程包样例
    ├── Breeze-MLX-中文试听.wav                           # Breeze MLX 本机合成家教语音试听样本
    ├── 01-产品蓝图-语音一对一家教.md                      # 从 hm-dianping 提炼的 R1–R7 教学状态机蓝图
    ├── 08-Breeze-MLX本机语音说明.md                       # macOS 8-bit MLX 语音部署与接口说明
    ├── 09-通用沉浸式学习平台-开源与商业化白皮书.md         # Open-Core 开源社区与商业化路线图
    ├── 10-竞品调研-GitHub开源生态对照.md                  # GitHub 同类开源项目横向对比报告
    ├── 11-通用一对一AI私教平台-产品与技术规划书.md        # 商业级产品定义与多 Agent 架构总览
    ├── 12-专项教学Agent化实施计划书.md                   # Guarded Education Agent 化改造实施计划
    └── 13-Breeze-Windows本机语音说明.md                   # Windows Vulkan/CPU GGUF 语音部署说明
```

---

## 🗺 路线图 (Roadmap)

- [x] **v0.1**：从 `hm-dianping` 实战学习体验提炼 R1–R7 一对一语音家教原型
- [x] **v0.2**：集成 Apple Silicon 本机 `Breeze-TTS-2-mlx-8bit` 离线语音与 Codex 极简视觉重构
- [x] **v0.3**：升级为通用多学科语音学习平台（可插拔模块栏、交互式知识导图、英语/音乐专项模块、资料先行与章节起点自选、R5 验真沙盒、`.tutorcourse.json` 协议）
- [x] **v0.3.5（Agent 化重构与双链图谱升级）**：SwiftPM 模块化拆分（`TutorVoiceKit`）、零依赖 Python `TutorBackend`（SSE 流式代理 + Guardian 双端护栏 + 错题基因库 + 版本化状态同步）、Obsidian 风格力导向双链星图与内置 Markdown 笔记台、全科 15 个可插拔模块、多厂商 LLM 预设目录与完整单测/离线评测门禁
- [ ] **v0.4**：支持拍照/扫描整本 PDF 教材或试卷，基于本地多模态模型自动切分错题基因库
- [ ] **v0.5**：建立 `awesome-onebyone-courses` 社区共享课程包仓库（覆盖四六级、考研、法考、LeetCode、乐理等）
- [ ] **v1.0**：推出 iPadOS / iOS 随身语音同桌端与云端全双工 WebRTC 实时语音管线

---

## 🤝 参与贡献与开源协议

欢迎通过 Issue 或 Pull Request 提交新的 `.tutorcourse.json` 课程包、学科预置资料或可插拔教学模块！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

本项目源码采用 [MIT License](LICENSE) 开源。
