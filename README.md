<div align="center">

<img src="outputs/同桌老师-图标.png" width="96" height="96" alt="oneByone Logo" style="border-radius: 22px;" />

# oneByone · 同桌老师 (TutorVoice)

**通用一对一沉浸式语音学习平台 · Voice-First 1-on-1 Socratic AI Tutor**

[![Platform](https://img.shields.io/badge/Platform-macOS_13%2B_%7C_Web-18181B?style=flat-square&logo=apple)](#)
[![Swift](https://img.shields.io/badge/SwiftUI-Native_App-F05138?style=flat-square&logo=swift)](#)
[![Voice Engine](https://img.shields.io/badge/TTS-Breeze--TTS--2--MLX--8bit_(Local)-10A37F?style=flat-square)](#)
[![ASR](https://img.shields.io/badge/ASR-Apple_Speech_%7C_Web_Speech-2563EB?style=flat-square)](#)
[![Course Pack](https://img.shields.io/badge/Protocol-.tutorcourse.json-7C3AED?style=flat-square)](#)
[![License](https://img.shields.io/badge/License-MIT-D97706?style=flat-square)](LICENSE)

*拒绝千篇一律的 AI 文字墙，让学习回归「真人老师坐在你身边一对一提问、画图、追问、听你复述」的沉浸体验。*

[设计原点](outputs/01-产品蓝图-语音一对一家教.md) ·
[本机语音部署](outputs/08-Breeze-MLX本机语音说明.md) ·
[开源与商业化白皮书](outputs/09-通用沉浸式学习平台-开源与商业化白皮书.md) ·
[GitHub 竞品调研](outputs/10-竞品调研-GitHub开源生态对照.md) ·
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
3. **缺少学科专属教具与资料梳理**：学英语需要词卡检测与外刊精读，学音乐需要听和弦色彩与打节拍视唱，学数理化与法律需要看知识导图与案例验真。

**`oneByone`（同桌老师）** 将这套真实一对一私教体验提炼成了一套**通用跨学科语音学习平台**。

---

## 🧠 核心架构与六大壁垒

```text
+-----------------------------------------------------------------------------------+
|                        oneByone · 同桌老师 (TutorVoice)                           |
+-----------------------------------+-----------------------------------------------+
|  🎙 左侧：一对一语音沉浸舞台       |  🗂 右侧：可插拔多学科工作台 (Pluggable Desk)  |
|  - 声学光球 (随老师发声/收音波动)  |  - [当前讲解] 苏格拉底状态机 + 实时同步板书   |
|  - 临场救急三键：                  |  - [知识点梳理] 贝塞尔思维导图 + 单点语音抽查 |
|    💡 没听懂·换类比                |  - [英语专项] 单词检测 + 外刊双语长难句精读   |
|    🧩 补 10 分钟前置               |  - [音乐专项] 13键实时泛音合成钢琴 + 节拍器   |
|    ✋ 我来费曼复述                 |  - [板书/终端] R5 先预测再运行验真沙盒        |
|  - 默认双模式收音底栏：            |  - [学习资料] 预置全科资料库 + 章节起点自选   |
|    自动免提 (静默1.8s提交) / 按键  |  - [＋ 模块] 按学科自由勾选并持久化模块布局   |
+-----------------------------------+-----------------------------------------------+
|  ⚡ 本机离线 AI 引擎层 (Zero API Key Required)                                    |
|  - 语音合成：Breeze-TTS-2-mlx-8bit (Apple Silicon MLX, 127.0.0.1:8080, 24kHz WAV) |
|  - 语音识别：Apple Speech SFSpeechRecognizer (中/英自动切换) + 模拟语音胶囊兜底   |
|  - 判分大脑：R1–R7 确定性因果采分词引擎 + 可选本地 Ollama / OpenAI 动态苏格拉底追问|
+-----------------------------------------------------------------------------------+
```

### 1. R1–R7 跨学科一对一教学状态机
| 阶段 | 状态机规则 | 课堂实际表现 |
| :--- | :--- | :--- |
| **R1 · 清旧账** | 开场优先抽查 `1 / 3 / 7 天` 到期错题 | 不问泛泛的“今天学什么”，直接从上次卡住的半道题切入 |
| **R2 · 讲一点** | 每次开口 ≤ 30 秒（3–4 句口语） | 配合生活化类比（餐厅黑板菜单、圣诞树语法、咖啡馆爵士和弦） |
| **R3 · 立判分** | 提问前锁定核心因果采分词 | 学生用语音回答后立即给出针对性反馈，不接受含糊蒙混 |
| **R4 · 顺势追问** | 答对一半时顺着话头追问另一半 | “你点出避免无效写缓存了，那高并发乱序覆盖这层风险呢？” |
| **R5 · 先测后验** | 先让学生预测结果，再用真实证据核对 | 内置 **R5 先预测再验真沙盒**（跑并发日志 / 语料库 / 泛音列 / 数值反例） |
| **R6 · 认领归属** | 区分「学生亲手推导」与「老师提供脚手架」 | 严防把 AI 给的提示误认为自己已经掌握 |
| **R7 · 三句收尾** | 课末强制用三句话收束主线并导出档案 | 一键导出带掌握度与归属认领的 `.md` 复盘战报（直通 Obsidian） |

### 2. 「资料先行 + 自选章节起点」开课协议
- **切换学科不自动硬塞内容**：当你切换到一门尚未准备资料的学科时，系统引导你先进入**开课准备台**。
- **内置 25+ 全学科预置资料包**：涵盖英语（四级高频词、六级学术词族、**纽约时报近 100 天外刊精读**、经济学人长难句、雅思口语、托福学科词）、理科（高数导数与圆锥曲线、线性代数、大学物理电磁感应、高中化学原电池、高中生物光合作用与遗传）、文科与法律（唐诗三百首、文言文虚词、**民法典物权与合同案例**、刑法总则、法考主观题、高三地理大气环流、中国近代史、马原哲学）、艺术与音乐（**宋代山水画三远法**、西方现代艺术史、色彩构成、基础乐理、爵士和声、视唱练耳）、计算机（Redis 双写、算法、OS 与网络）以及医学解剖、微观经济学、会计、日语等。
- **支持本地资料导入与起点自选**：导入本地 `.md` / `.txt` / `.pdf` / 代码文件后自动解析出「章 → 节」树状导图，可选择**从第 1 章第 1 节从头开始**，或**指定任意章/节开讲**。

### 3. 可插拔功能模块栏 (`＋ 模块`)
右侧工作区顶栏支持根据学科自动挂载预设模块，也可点击 `＋ 模块` 弹窗自由开启或关闭：
- `🎙 当前讲解`：苏格拉底对话卡片 + 临场救急三键 + 实时同步板书
- `🗺 知识点梳理`：贝塞尔曲线交互式思维导图，节点标记 `已掌握(绿)` / `待清(橙)` / `未学(灰)`，点击节点即可 **🎧 让老师讲透这一点** 或 **🎯 语音抽查这一题**
- `🔤 单词检测`（英语专项）：词根词缀拆解、真题例句发音、语音词义抽查
- `📖 英语文章阅读`（英语专项）：外刊双语一键切换、重点词高亮、长难句带读与语法拆解
- `🎹 乐理学习`（音乐专项）：基于 `AVAudioEngine` 实时泛音合成的 **13 键可弹奏钢琴** + 大三/小三/大七和弦听感对比
- `🎵 歌曲练习`（音乐专项）：可调 **60–140 BPM 节拍器** + 简谱视唱换气标记 + 旋律示范跟唱
- `🎯 错题队列` / `⌘ 板书 / 终端` / `📄 精讲文章` / `📂 学习资料`

### 4. `.tutorcourse.json` 开放课程包协议（类 Anki 共享牌组生态）
所有课程（含思维导图树、错题队列、语音追问脚本、学科专项词卡/乐谱）均可一键导出为标准 `.tutorcourse.json` 文件，跨设备导入或分享至社区。仓库内置了可直接导入测试的 [`outputs/示例课程包-高三地理大气环流.tutorcourse.json`](outputs/示例课程包-高三地理大气环流.tutorcourse.json)。

---

## 🚀 快速开始 (Quick Start)

### 方式一：直接运行 macOS 原生版（推荐）
```bash
# 克隆仓库
git clone https://github.com/knnybb/oneByone.git
cd oneByone

# 直接启动已编译好的 macOS 原生应用
open "outputs/同桌老师原生版.app"
```

如果你修改了 `work/TutorVoiceNative/Sources/` 下的模块化源码，可运行单元测试与一键打包脚本（无需打开庞大的 Xcode 工程）：
```bash
# 运行原生核心库单元测试
swift test --package-path work/TutorVoiceNative

# 重新编译并签名打包至 outputs/同桌老师原生版.app
bash work/TutorVoiceNative/build.sh
```

### 方式二：运行 Web 版
```bash
open "outputs/02-语音家教体验小样.html"
```

### 方式三：运行本地轻量代理与状态服务（可选）
```bash
# 启动本地后端服务（提供 /v1/lesson/turn、/v1/state/sync、/v1/tts/speech）
python3 work/TutorBackend/server.py

# 运行后端单元测试与状态机/Guardian 回归评测
python3 -m unittest discover -s work/TutorBackend -p "test_*.py" -v
python3 work/TutorBackend/run_eval.py
```

### 方式四：配置本机 Breeze MLX 离线神经语音（可选）
项目默认优先连接本机 `http://127.0.0.1:8080/v1/audio/speech` 的 `mlx-community/Breeze-TTS-2-mlx-8bit` 引擎（若未启动本机服务，会自动平滑回退至 macOS 系统语音，不影响任何功能使用）。
完整本机模型部署步骤请参考：[`outputs/08-Breeze-MLX本机语音说明.md`](outputs/08-Breeze-MLX本机语音说明.md)。

---

## 📁 仓库结构 (Repository Structure)

```text
oneByone/
├── README.md                                      # 项目总览与快速开始
├── LICENSE                                        # MIT 开源许可证与模型权重合规说明
├── CONTRIBUTING.md                                # 课程包 (.tutorcourse.json) 与模块开发贡献指南
├── CHANGELOG.md                                   # 版本演进记录
├── .gitignore                                     # 忽略多 GB 本地模型缓存与构建中间产物
├── .gitattributes                                 # GitHub 语言统计与二进制文件规范
├── docs/
│   └── assets/
│       └── preview-macos.png                      # macOS 原生端实机界面截图
├── work/
│   ├── TutorVoiceNative/
│   │   ├── Package.swift                          # Swift Package Manager 清单 (TutorVoiceKit + TutorVoiceKitTests)
│   │   ├── Sources/                               # 模块化原生源码 (App/Core/Data/Models/Runtime/ViewModels/Views)
│   │   ├── Tests/TutorVoiceKitTests/              # 状态机、Guardian、持久化与 ViewModel 单元测试
│   │   └── build.sh                               # 原生应用一键编译签名打包脚本
│   ├── TutorBackend/
│   │   ├── server.py                              # 本地代理、限流、SSRF 防护与版本化状态同步后端
│   │   ├── test_server.py                         # 后端单元测试与集成测试
│   │   ├── eval_cases.json                        # 状态机与 Guardian 回归用例集
│   │   └── run_eval.py                            # 隔离临时目录的离线回归评测脚本
│   └── BreezeMLX/
│       ├── bin/launch_server.py                   # 本机 Breeze-TTS-2 MLX 语音服务启动器
│       ├── start.sh                               # 命令行后台启动脚本
│       └── start.command                          # 双击启动脚本
└── outputs/
    ├── 同桌老师原生版.app                          # 开箱即用的 macOS 原生桌面应用
    ├── 02-语音家教体验小样.html                     # 多学科通用平台 Web 单页版
    ├── 同桌老师.app                                # Web 版 Chrome 独立窗口包装器
    ├── 示例课程包-高三地理大气环流.tutorcourse.json # 可直接导入测试的标准课程包样例
    ├── Breeze-MLX-中文试听.wav                     # Breeze MLX 本机合成家教语音试听样本
    ├── 01-产品蓝图-语音一对一家教.md                # 从 hm-dianping 提炼的 R1–R7 教学状态机蓝图
    ├── 08-Breeze-MLX本机语音说明.md                 # 本机 8-bit MLX 语音部署与接口说明
    ├── 09-通用沉浸式学习平台-开源与商业化白皮书.md   # Open-Core 开源社区与商业化路线图
    └── 10-竞品调研-GitHub开源生态对照.md            # GitHub 同类开源项目横向对比报告
```

---

## 🗺 路线图 (Roadmap)

- [x] **v0.1**：从 `hm-dianping` 实战学习体验提炼 R1–R7 一对一语音家教原型
- [x] **v0.2**：集成 Apple Silicon 本机 `Breeze-TTS-2-mlx-8bit` 离线语音与 Codex 极简视觉重构
- [x] **v0.3**：升级为通用多学科语音学习平台（可插拔模块栏、交互式知识导图、英语/音乐专项模块、资料先行与章节起点自选、R5 验真沙盒、`.tutorcourse.json` 协议）
- [ ] **v0.4**：支持拍照/扫描整本 PDF 教材或试卷，基于本地多模态模型自动切分错题基因库
- [ ] **v0.5**：建立 `awesome-onebyone-courses` 社区共享课程包仓库（覆盖四六级、考研、法考、LeetCode、乐理等）
- [ ] **v1.0**：推出 iPadOS / iOS 随身语音同桌端与云端全双工 WebRTC 实时语音管线

---

## 🤝 参与贡献与开源协议

欢迎通过 Issue 或 Pull Request 提交新的 `.tutorcourse.json` 课程包、学科预置资料或可插拔教学模块！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

本项目源码采用 [MIT License](LICENSE) 开源。
