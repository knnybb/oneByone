<div align="center">

<img src="outputs/同桌老师-图标.png" width="96" height="96" alt="oneByone Logo" style="border-radius: 22px;" />

# oneByone · 同桌老师

**面向强因果 / 机制解释类非虚构资料的「对抗式教研编译器 + 高密度纠偏引擎」**

[![Platform](https://img.shields.io/badge/Client-Web_三区极简台_(127.0.0.1:8787)-18181B?style=flat-square)](#)
[![Backend](https://img.shields.io/badge/Engine-Python_3.9%2B_Stdlib-3776AB?style=flat-square&logo=python)](#)
[![Compiler](https://img.shields.io/badge/Compiler-4--Pass_IR_%2B_Pass4_Linter-7C3AED?style=flat-square)](#)
[![Voice Engine](https://img.shields.io/badge/TTS-Breeze--TTS--2_(MLX_%2F_Win_GGUF)-10A37F?style=flat-square)](#)
[![License](https://img.shields.io/badge/License-MIT-D97706?style=flat-square)](LICENSE)

*不做通用聊天套壳、长篇摘要或笔记软件。把一篇 1500–4000 字机制硬核资料编译为 10–15 分钟高密度对抗纠偏微课，逼你在无剧透推演、因果追问、费曼闭卷复述与 R1 乱序盲抽中真正暴露并修正认知漏洞。*

[本机语音部署 (Mac)](outputs/08-Breeze-MLX本机语音说明.md) ·
[本机语音部署 (Windows)](outputs/13-Breeze-Windows本机语音说明.md) ·
[设计原点](outputs/01-产品蓝图-语音一对一家教.md) ·
[更新日志](CHANGELOG.md)

</div>

> **仓库收敛说明**：当前 `main` 分支聚焦 **「对抗式教研编译器 + 高密度纠偏引擎 + Web 三区极简台」**；全科 15 模块与多学科资产已完整归档于 **`archive/multi-subject` 分支**，macOS 原生 Swift 端（`work/TutorVoiceNative`）当前冻结于测试基线不做功能扩展。

---

## 💡 解决什么核心痛点？

看懂一篇技术/原理长文不等于真掌握——传统 AI 学习最容易制造**「能力幻觉（Illusion of Competence）」**：
1. **看字频频点头，开口因果倒置**：缺前置条件或因果颠倒时，泛聊式 AI 只会顺着夸你；
2. **关键词装懂（Keyword Stuffing）**：背得出术语名却说不清「为什么必须这样设计、拿掉边界前提在哪一步崩」；
3. **缺少冷酷的状态机拦截**：一问就泄题、答偏不纠偏、费曼复述还能偷看板书。

`oneByone` 将教学拆成 **【4-Pass 对抗式教研编译】 + 【三层解耦纠偏运行时】 + 【Web 三区极简工作台】**，支持**纯离线无 API Key Determinism 回退**，也支持一键接入主流大模型网关。

---

## 🧠 核心架构

```text
+---------------------------------------------------------------------------------------------------+
|  [资料输入] 1500–4000 字纯文本 / .md 资料（或开箱即用「Redis 缓存与双写一致性」黄金示范课）           |
+---------------------------------------------------------------------------------------------------+
                                                 |
                                                 v  POST /v1/lesson/plan (SSE / JSON)
+---------------------------------------------------------------------------------------------------+
|  四阶段「对抗式教研编译器」 (work/TutorBackend/pedagogy.py & server.py)                            |
|  - Pass 1 · Causal Distiller    : 剥离寒暄案例，抽取 3–5 条 premise->mechanism->outcome->boundary |
|  - Pass 2 · Adversarial Trap Miner: 挖掘 concept_confusion / reversed_causality / keyword_stuffing |
|  - Pass 3 · Curriculum Codegen  : 生成统一 7 字段标准 IR JSON（含 hidden_topic_label & R5 反转题）|
|  - Pass 4 · Pedagogy Linter     : 零 Token 静态门禁（禁是非题/禁提前漏术语/Rubric 2-4/板书<=5行），  |
|                                   命中缺陷最多触发 1 次局部重写，确保零瑕疵进课                      |
+---------------------------------------------------------------------------------------------------+
                                                 |
                                                 v  POST /v1/lesson/turn (SSE / JSON)
+---------------------------------------------------------------------------------------------------+
|  三层解耦高密度纠偏运行时 (Fast Filter -> Fast Judge -> Tier-2 State Machine -> Guarded Tutor)    |
|  1. 5ms 本地快筛   : 仅拦截空输入/元意图（换类比/补前置/费曼复述/跳过）/明确拒答；                  |
|                      有 Key 且为实质解释时，100% 路由至 Fast Judge，绝不本地误放行                   |
|  2. Prompt B 裁判  : temperature=0, max_tokens<=150 冷酷输出一行压缩 JSON：认因果不认字面、         |
|                      零容忍 keyword_stuffing、显式抓取 reversed_causality、元意图绝不判 off_topic    |
|  3. Tier-2 熔断机  : 同要件卡壳 2 轮 -> downgrade_2nd_fail（二选一找茬）；                          |
|                      连续卡壳 3 轮 -> fuse_3rd_fail（2句直给核心因果、记入 Error Gene & R1 盲抽）  |
|  4. Prompt C 导师  : 严格服从 state_directive；feynman_closed_book 强制返回 board_lines=[]，        |
|                      流式剥离 <think> 并执行防泄露 Guardian 改写                                     |
+---------------------------------------------------------------------------------------------------+
                                                 |
                                                 v  http://127.0.0.1:8787/
+-----------------------------------+---------------------------------------------------------------+
|  Web 左侧：声学纠偏交互台          |  Web 右上：动态微板书 (Board) + 费曼闭卷遮罩                   |
|  - 顶栏「粘贴/导入 .md 编译微课」  |  - <=5 行极简代码/时序/因果骨架 + 逐句高亮 Anchor               |
|  - 声学光球 + 提交即显「核对因果」 |  - 费曼复述触发时自动闭卷模糊遮罩，口述结束揭晓漏点              |
|  - 回车文字一等公民提交            +---------------------------------------------------------------+
|  - 空格 Push-to-Talk 严格焦点隔离  |  Web 右下：Live Rubric 实时过关清单 & R1 乱序盲抽              |
|  - 本地 Breeze-TTS-2 (8080/8081)   |  - 实时点亮各子要件状态（独立通过 / 引导后过关 / 暴露盲区）       |
|    WSOLA 保调变速 + 8787 ASR 兜底  |  - 醒目计数：「今日已修正盲区：X 次」 & Skip -> R1 乱序揭晓标题    |
+-----------------------------------+---------------------------------------------------------------+
```

---

## 🚀 快速开始 (Quick Start)

### 环境要求
- **Python 3.9+**：运行 `TutorBackend`（仅依赖 Python 标准库，无需 `pip install`）
- **浏览器**：Chrome / Edge / Safari 访问 Web 三区极简台
- **Node.js**（可选，用于运行 Web JS 沙盒门禁单测）
- **本地神经语音 Breeze-TTS-2**（可选，未启动时自动回退浏览器系统语音，不影响编课与纠偏核心流程）

### 一键启动与访问

```bash
# 1. 克隆仓库
git clone https://github.com/knnybb/oneByone.git
cd oneByone

# 2. 本地开发模式启动（默认加载 127.0.0.1:8787 托管 Web 三区台，无 Key 可用 4-Pass 离线确定性编译）
TUTOR_ALLOW_DEV_ANON=1 python3 work/TutorBackend/server.py

# 若需接入云端推理网关（推荐用于 Fast Judge 语义判分与 4-Pass LLM 编译）：
TUTOR_ALLOW_DEV_ANON=1 GLM_API_KEY="your-api-key" python3 work/TutorBackend/server.py
```

启动后浏览器打开：**`http://127.0.0.1:8787/`**

> **语音增强说明（Web 端）**：支持 Breeze WebSocket（`8081`）连续推流与 WSOLA 保调变速、6 组语气预设与快速声音克隆、16 kHz WAV 录音 + `8787` `/v1/asr/transcribe` 兜底（中英混读/本机 `mlx_whisper` / `whisper`）、AEC+VAD 免按键语音打断、默认空格 Push-to-Talk 严格输入框焦点隔离，以及一键拉起本机 `8080` Breeze-TTS-2。

<details>
<summary>查看 TutorBackend 核心 HTTP 接口与环境变量</summary>

#### 核心 HTTP 接口
| 方法与路径 | 说明 |
| :--- | :--- |
| `GET /` · `GET /index.html` | 托管 Web 三区极简工作台（`outputs/02-语音家教体验小样.html`） |
| `GET /health` | 健康检查与当前网关/模型/本地语音（`8080`）/ASR 状态 |
| `POST /v1/lesson/plan` | 4-Pass 对抗式教研编译器（支持 `stream: true` 输出 Pass 1–4 进度 SSE 与 JSON） |
| `POST /v1/lesson/turn` | 三层解耦教学轮次接口（5ms 快筛 + Prompt B Fast Judge + 状态机熔断 + Prompt C 导师 SSE） |
| `GET / POST / DELETE /v1/state/sync` | 学习档案版本化同步（乐观并发校验与逻辑删除） |
| `POST /v1/tts/speech` · `GET/POST /v1/tts/local/*` | 云端/本地 Breeze-TTS-2 (`8080`) 状态探测与按需拉起 |
| `POST /v1/asr/transcribe` | 16 kHz 语音转写兜底接口 |

#### 常用环境变量
- `TUTOR_HOST` / `TUTOR_PORT`：监听地址与端口（默认 `127.0.0.1` / `8787`）
- `TUTOR_SESSION_TOKEN` / `TUTOR_ALLOW_DEV_ANON=1`：接口 Bearer Token 或本机开发免鉴权开关
- `GLM_API_KEY` / `OPENAI_API_KEY`、`GLM_BASE_URL`、`GLM_MODEL`、`GLM_FALLBACK_MODELS`：上游大模型网关配置（默认 `glm-4.7-flash`）
- `TUTOR_STATE_DIR`：状态同步落盘目录（默认 `~/.local/share/onebyone/state`）
- `TUTOR_RATE_LIMIT_RPM`：单客户端每分钟请求限流（默认 `60`）

</details>

### 启动本机 Breeze-TTS-2 离线神经语音（Port `8080`，可选）
- **macOS (Apple Silicon · MLX 8-bit)**：运行 `bash work/BreezeMLX/setup_server.sh`、`bash work/BreezeMLX/download_model.sh`，然后 `bash work/BreezeMLX/start.sh`（详见 [`outputs/08-Breeze-MLX本机语音说明.md`](outputs/08-Breeze-MLX本机语音说明.md)）。
- **Windows (Vulkan GPU / AVX2 CPU GGUF)**：运行 `work\BreezeWin\download_model.bat` 后启动 `work\BreezeWin\start_tutor_win.bat`（详见 [`outputs/13-Breeze-Windows本机语音说明.md`](outputs/13-Breeze-Windows本机语音说明.md)）。

---

## 🛠 验证与回归门禁 (Testing & Eval)

```bash
# 1. 运行 Python 后端与 Web 三区台 Node VM 沙盒单测（含 4-Pass 编译器、Pass 4 Linter、Prompt B/C 契约）
PYTHONPATH=work/TutorBackend python3 -m unittest work/TutorBackend/test_server.py work/TutorBackend/test_web_ui.py work/TutorBackend/test_breeze_win.py -v

# 2. 运行离线状态机、Pass 4 Linter、裁判边缘场景与 --strict-web-html 全量评测门禁
PYTHONPATH=work/TutorBackend python3 work/TutorBackend/run_eval.py --strict-web-html

# 3. 检查已冻结的 macOS Swift 基线单元测试（确保持零回归）
swift test --package-path work/TutorVoiceNative
```

---

## 📁 仓库核心结构

```text
oneByone/
├── .cursorrules / CLAUDE.md                             # 长期架构红线、范围死锁与 Git 门禁约定
├── README.md                                            # 项目定位、架构图、快速启动与验证文档
├── work/
│   ├── TutorBackend/
│   │   ├── pedagogy.py                                  # 4-Pass 教研编译器、Pass 4 Linter、Prompt B/C 与状态机
│   │   ├── server.py                                    # 零依赖 HTTP/SSE 网关、Fast Judge 调度、ASR/TTS 代理
│   │   ├── eval_cases.json                              # 状态机、Guardian 与裁判边缘场景用例集
│   │   ├── run_eval.py                                  # 离线评测与 Web HTML 严格协议门禁脚本
│   │   ├── test_server.py                               # 后端安全、4-Pass 编译与 Prompt B/C 契约单测
│   │   └── test_web_ui.py                               # Web 单页 JS 逻辑 Node VM 沙盒与双文件一致性测试
│   ├── BreezeMLX/ & BreezeWin/                          # macOS / Windows 本机 Breeze-TTS-2 语音启动套件
│   └── TutorVoiceNative/                                # [已冻结] macOS 原生 Swift 基线源码与测试
└── outputs/
    ├── 02-语音家教体验小样.html                           # Web 三区极简工作台（含文章编译入口 & 闭卷遮罩）
    └── 同桌老师.app/Contents/Resources/app/index.html     # 与 02-语音家教体验小样.html 字节一致的桌面封装页
```

---

## 📜 开源协议

本项目源码采用 [MIT License](LICENSE) 开源。
