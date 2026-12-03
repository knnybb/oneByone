# CLAUDE.md — oneByone 架构红线与开发契约

> 本文件与 `.cursorrules` 保持严格一致，作为本项目所有 AI 协作与人工迭代的最高工程约束。

## 1. 唯一产品定位
- 本项目定位于面向「强因果 / 机制解释类」非虚构资料（1500–4000 字纯文本粘贴或 `.md` 文件）的 **【对抗式教研编译器 + 高密度纠偏引擎】**。
- 严禁滑向通用聊天套壳、摘要工具、思维导图或笔记软件。

## 2. 范围死锁
- 允许修改范围仅限：
  - Python 后端：`work/TutorBackend/pedagogy.py`、`work/TutorBackend/server.py` 及相关后端模块；
  - Web 三区极简台：`outputs/02-语音家教体验小样.html`（同步至 `outputs/同桌老师.app/Contents/Resources/app/index.html` 保持字节一致）；
  - 评估与测试：`work/TutorBackend/eval_cases.json`、`work/TutorBackend/run_eval.py`、`work/TutorBackend/test_server.py`、`work/TutorBackend/test_web_ui.py`；
  - 规则与文档：`.cursorrules`、`CLAUDE.md`、`README.md`。
- **macOS 原生端（`work/TutorVoiceNative/` Swift 源码）冻结不动**，保留既有测试基线（`swift test` 零回归），不盲目硬删历史底层代码。
- 历史多学科全量版本归档在 `archive/multi-subject` 分支。

## 3. 严禁膨胀
- 严禁开发 PDF 解析、OCR、网页爬虫、音视频转写。
- 严禁恢复多学科专项工作台、自建 Obsidian 图谱编辑器或新增多余课堂模式；保持单一主流程 + 轻量 `跳过讲解直接开考 (Try-First)` 开关。
- 严禁在回复或建议中主动推荐扩大端侧范围或堆砌未要求的新功能。

## 4. 核心架构契约
1. **对抗式教研编译器（`/v1/lesson/plan`）**：4-Pass 职责隔离管线（Pass 1 因果骨架提取 → Pass 2 对抗性陷阱挖掘 → Pass 3 节点 IR Codegen → Pass 4 零 Token 静态门禁 `Pedagogy Linter`，拦截是非题/提前泄题/采分点越界/板书超限，局部重写最多 1 次），输出严格 3–5 个硬核节点，并保留无 Key 本地确定性回退。
2. **三层解耦教学运行时（`/v1/lesson/turn`）**：
   - 快慢双路硬边界：5ms 快筛只拦截空输入、元意图、明确拒答及离线回退；配置了 API Key 且学生给出实质解释时 100% 走 Fast Judge LLM（`temperature=0`、`max_tokens<=150`）。
   - 防死循环熔断：2 轮卡壳下发 `downgrade_2nd_fail`（二选一辨析或挑错）；3 轮卡壳下发 `fuse_3rd_fail`（2 句话直给核心因果、强制放行、记入 Error Gene 并排入 R1 隐藏章节名乱序盲抽队列）。
   - Guarded 前台导师：绝对服从 `state_directive`，保留流式 `<think>` 剥离与防泄露改写，`feynman_closed_book` 强制输出 `board_lines=[]`。
3. **Web 三区极简台体验红线**：
   - 闭卷费曼自动遮罩板书，提交后揭晓漏点；
   - 右下区醒目展示 Live Rubric 实时点亮 + 「今日已修正盲区：X 次」；
   - 裁判推理期立即展示「已提交 · 正在核对因果」微反馈；
   - 键盘回车提交为一等公民，默认空格 Push-to-Talk 严格焦点隔离（光标在任何 `<input>`/`<textarea>`/`contentEditable` 内敲空格绝不误触录音）；
   - 严禁外部 CDN 依赖。

## 5. Git 门禁
- **严禁自动执行 `git commit` 或 `git push origin main`**，改动必须留在本地等待人工浏览器验收后再提交。
