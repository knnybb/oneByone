"""Round 5 independent gate tests for Web UI (02-语音家教体验小样.html & 同桌老师.app/index.html)."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent
REPO_ROOT = BACKEND_DIR.parent.parent
PRIMARY_HTML = REPO_ROOT / "outputs" / "02-语音家教体验小样.html"
BUNDLE_HTML = REPO_ROOT / "outputs" / "同桌老师.app" / "Contents" / "Resources" / "app" / "index.html"

if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import server as backend_server  # noqa: E402


def _find_node() -> str | None:
    for candidate in (shutil.which("node"), "/opt/homebrew/bin/node", "/usr/local/bin/node"):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def _extract_inline_scripts(html_text: str) -> str:
    scripts = re.findall(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", html_text, flags=re.S | re.I)
    return "\n;\n".join(scripts)


class WebUIRound5GateTests(unittest.TestCase):
    """Independent verification gates for the refactored single-file Web UI & CORS/protocol wire."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp_dir = tempfile.TemporaryDirectory()
        cls._orig_state_dir = backend_server.STATE_DIR
        cls._orig_token = os.environ.get("TUTOR_SESSION_TOKEN")
        cls._orig_glm = os.environ.get("GLM_API_KEY")
        cls._orig_openai = os.environ.get("OPENAI_API_KEY")

        os.environ.pop("GLM_API_KEY", None)
        os.environ.pop("OPENAI_API_KEY", None)
        cls.token = "web-ui-r5-token"
        os.environ["TUTOR_SESSION_TOKEN"] = cls.token
        backend_server.STATE_DIR = Path(cls._tmp_dir.name)

        cls.httpd = backend_server.ThreadingHTTPServer(("127.0.0.1", 0), backend_server.TutorBackendHandler)
        cls.port = cls.httpd.server_address[1]
        cls.base_url = f"http://127.0.0.1:{cls.port}"
        cls._thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls._thread.start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.httpd.shutdown()
        cls.httpd.server_close()
        backend_server.STATE_DIR = cls._orig_state_dir
        if cls._orig_token is not None:
            os.environ["TUTOR_SESSION_TOKEN"] = cls._orig_token
        else:
            os.environ.pop("TUTOR_SESSION_TOKEN", None)
        if cls._orig_glm is not None:
            os.environ["GLM_API_KEY"] = cls._orig_glm
        if cls._orig_openai is not None:
            os.environ["OPENAI_API_KEY"] = cls._orig_openai
        cls._tmp_dir.cleanup()

    def test_primary_and_app_bundle_html_are_byte_identical_and_offline_self_contained(self) -> None:
        self.assertTrue(PRIMARY_HTML.is_file(), f"Missing {PRIMARY_HTML}")
        self.assertTrue(BUNDLE_HTML.is_file(), f"Missing {BUNDLE_HTML}")

        primary_bytes = PRIMARY_HTML.read_bytes()
        bundle_bytes = BUNDLE_HTML.read_bytes()
        self.assertEqual(primary_bytes, bundle_bytes, "02-语音家教体验小样.html 与 同桌老师.app index.html 必须字节完全一致")

        html_text = primary_bytes.decode("utf-8")
        # 严禁外部 CDN 阻塞离线双击打开
        ext_scripts = re.findall(r'<script[^>]+src=["\']https?://[^"\']+["\']', html_text, flags=re.I)
        ext_links = re.findall(r'<link[^>]+href=["\']https?://[^"\']+["\']', html_text, flags=re.I)
        self.assertEqual(ext_scripts, [], f"Web HTML 不得依赖外网 CDN script: {ext_scripts}")
        self.assertEqual(ext_links, [], f"Web HTML 不得依赖外网 CDN stylesheet: {ext_links}")

        # 确认前 4 轮核心协议端点与 Web 语音升级特性全接入
        for marker in (
            "/v1/lesson/turn",
            "/v1/lesson/plan",
            "/v1/state/sync",
            "/v1/asr/transcribe",
            "/v1/tts/local/start",
            "speakViaBreezeWebSocket",
            "createWsolaProcessor",
            "encodeWavMono16k",
            "toggleVadBargeIn",
            "submitCloneVoice",
            "stream: true",
            "mode: 'recap'",
            "runVerificationSandboxEngine",
            "requestGraduatedHint",
            "renderWorkspace",
            "toggleTryFirstMode",
            "startR1BlindShuffle",
            "isEditableTarget",
            "openArticleCompilerModal",
            "compileArticleAndStart",
            "articleCompilerModal",
            "已提交 · 正在核对因果",
            "今日已修正盲区",
            "restoreGoldenRedisDemo",
        ):
            self.assertIn(marker, html_text, f"Missing expected feature marker: {marker}")

    def test_javascript_syntax_check_and_inline_handlers_resolved(self) -> None:
        html_text = PRIMARY_HTML.read_text(encoding="utf-8")
        js_code = _extract_inline_scripts(html_text)
        self.assertGreater(len(js_code), 10_000, "Expected substantial inline JS bundle")

        # 静态检查不得出现动态插值的内联事件处理器（防止 DOM XSS）
        interpolated_handlers = re.findall(r'on[a-z]+="[^"]*\$\{[^"]*"', html_text, flags=re.I)
        self.assertEqual(interpolated_handlers, [], f"Found unsafe interpolated inline DOM handlers: {interpolated_handlers}")

        # Chrome 独立应用包装器禁止 --allow-file-access-from-files
        launch_script = REPO_ROOT / "outputs" / "同桌老师.app" / "Contents" / "MacOS" / "launch"
        self.assertTrue(launch_script.is_file(), f"Missing {launch_script}")
        self.assertNotIn("--allow-file-access-from-files", launch_script.read_text(encoding="utf-8"))

        # 静态检查所有 onclick="fn(...)" 调用的目标函数均已定义
        called_handlers = set(re.findall(r'onclick="([A-Za-z_][A-Za-z0-9_]*)\s*\(', html_text))
        self.assertGreater(len(called_handlers), 10)
        for fn_name in sorted(called_handlers):
            self.assertRegex(
                js_code,
                rf"(?:async\s+)?function\s+{re.escape(fn_name)}\s*\(",
                f"Inline onclick handler `{fn_name}` is not defined in JS",
            )

        node_bin = _find_node()
        if node_bin:
            with tempfile.NamedTemporaryFile("w", suffix=".js", encoding="utf-8", delete=False) as tf:
                tf.write(js_code)
                tmp_js = tf.name
            try:
                proc = subprocess.run([node_bin, "--check", tmp_js], capture_output=True, text=True, check=False)
                self.assertEqual(proc.returncode, 0, f"node --check failed:\n{proc.stderr}")
            finally:
                os.unlink(tmp_js)

    def test_web_js_core_logic_executed_in_node_sandbox(self) -> None:
        """Run actual extracted JS functions inside Node VM: grading, R4 carry-over, attempt-3 anti-leak, hints, progressive board, all 10 tabs."""
        node_bin = _find_node()
        html_text = PRIMARY_HTML.read_text(encoding="utf-8")
        js_code = _extract_inline_scripts(html_text)

        if not node_bin:
            # Fallback strict DOM / function presence verification when Node is unavailable
            for marker in ("evidenceCanvasZone", "liveRubricZone", "renderEvidenceCanvasHtml", "renderLiveRubricHtml"):
                self.assertIn(marker, html_text)
            self.assertNotIn("敬请期待", html_text)
            return

        # 替换尾部自启动 init(); 为测试可调用导出
        trimmed_js = re.sub(r"\n\s*init\(\);\s*$", "\n", js_code)

        harness = r"""
const assert = require('assert');
const vm = require('vm');
const fs = require('fs');

const jsCode = fs.readFileSync(process.argv[2], 'utf-8');
const elements = new Map();
function makeEl(id) {
  return {
    id,
    textContent: '',
    innerHTML: '',
    value: '',
    disabled: false,
    checked: false,
    style: { width: '0%', display: 'none' },
    dataset: {},
    classList: {
      _set: new Set(),
      add(c) { this._set.add(c); },
      remove(c) { this._set.delete(c); },
      toggle(c, force) { force === undefined ? (this._set.has(c) ? this._set.delete(c) : this._set.add(c)) : (force ? this._set.add(c) : this._set.delete(c)); },
      contains(c) { return this._set.has(c); }
    },
    addEventListener() {},
    querySelector() { return null; },
    querySelectorAll() { return []; },
    getContext() {
      return {
        clearRect() {}, createRadialGradient() { return { addColorStop() {} }; },
        beginPath() {}, arc() {}, fill() {}
      };
    },
    setAttribute() {},
    getAttribute() { return null; }
  };
}

const storageMap = new Map();
const sandbox = {
  console,
  Math,
  JSON,
  Date,
  Set,
  Map,
  Array,
  Object,
  String,
  Number,
  Boolean,
  RegExp,
  Promise,
  Error,
  AbortController: class { constructor() { this.signal = {}; } abort() {} },
  encodeURIComponent,
  decodeURIComponent,
  setTimeout: () => 1,
  clearTimeout: () => {},
  setInterval: () => 1,
  clearInterval: () => {},
  requestAnimationFrame: () => 1,
  localStorage: {
    getItem: (k) => (storageMap.has(k) ? storageMap.get(k) : null),
    setItem: (k, v) => storageMap.set(k, String(v)),
    removeItem: (k) => storageMap.delete(k)
  },
  document: {
    documentElement: makeEl('html'),
    activeElement: { tagName: 'BODY' },
    getElementById(id) {
      if (!elements.has(id)) elements.set(id, makeEl(id));
      return elements.get(id);
    },
    querySelector() { return null; },
    querySelectorAll() { return []; },
    createElement(tag) { return makeEl(tag); },
    body: { appendChild() {}, removeChild() {} }
  },
  window: {
    location: { origin: 'null', protocol: 'file:' },
    addEventListener() {},
    speechSynthesis: null
  },
  navigator: {},
  fetch: async () => ({ ok: false, status: 503, json: async () => ({}) })
};
sandbox.globalThis = sandbox;

vm.runInNewContext(
  jsCode + "\n; globalThis.__export = { COURSES, state, evaluateAnswerDetailed, scriptedTurnDecide, clearGraduatedClues, requestGraduatedHint, publishBoard, advanceBoardRevealAlongPlan, revealEntireBoard, renderWorkspace, renderErrorGeneBar, runVerificationSandboxEngine, curCourse, curStep, selectCourse, createWsolaProcessor, timeStretchInt16PCM, encodeWavMono16k, uint8ToBase64, buildEffectiveVoiceInstruction, VOICE_TONE_PRESETS, applyVoiceTonePreset, toggleTryFirstMode, startFeynman, startR1BlindShuffle, resetSilenceTimer, isEditableTarget, compileArticleOfflineFallback, loadCompiledPlanIntoDesk, restoreGoldenRedisDemo };",
  sandbox
);
const api = sandbox.__export;

// 1. 初始化课程：收敛为唯一黄金 Redis 课 + 默认 Push-to-Talk
assert.strictEqual(api.COURSES.length, 1, 'Web 端应收敛为唯一 Redis 黄金示范课');
assert.strictEqual(api.COURSES[0].id, 'redis');
assert.strictEqual(api.state.voiceMode, 'ptt', '默认应为按空格 Push-to-Talk');

sandbox.renderCourseSelect = () => {};
sandbox.renderEngineStatusPill = () => {};
api.selectCourse(api.COURSES[0].id);

// 2. 严谨离线判分：单字水词拒绝、否定反转、R4 半对跨轮累积
const water1 = api.evaluateAnswerDetailed('对', ['先更新数据库', '再删缓存']);
assert.strictEqual(water1.accepted, false, '单字水词必须被拒');
const water2 = api.evaluateAnswerDetailed('明白了', ['先更新数据库', '再删缓存']);
assert.strictEqual(water2.accepted, false, '空泛水话必须被拒');

const reversed = api.evaluateAnswerDetailed('缓存绝对不会更新数据库', ['更新数据库', '删除缓存']);
assert.strictEqual(reversed.accepted, false, '否定反转不得判对');
assert.ok(reversed.negated.includes('更新数据库'), '应捕获 negatedHits');

const partial1 = api.evaluateAnswerDetailed('应该先更新了数据库', ['更新数据库', '删除缓存']);
assert.strictEqual(partial1.accepted, false, '只答对一半时 R4 不得判过');
assert.strictEqual(JSON.stringify(partial1.positive), JSON.stringify(['更新数据库']));

const carry2 = api.evaluateAnswerDetailed('接着再删除缓存', ['更新数据库', '删除缓存'], partial1.positive);
assert.strictEqual(carry2.accepted, true, 'R4 跨轮补全后应通过');
assert.ok(carry2.carried.includes('更新数据库'));

// 3. 第 3 轮卡壳：旧逻辑不泄题，enable_safety_valve=true 时触发 3 轮安全阀解锁
const attempt3Turn = api.scriptedTurnDecide({
  mode: 'ask',
  student_answer: '还是跟路由有关吧',
  expected_keywords: ['更新数据库', '删除缓存'],
  attempt_count: 3,
  recent_partial_hits: []
});
assert.strictEqual(attempt3Turn.accepted, false);
assert.strictEqual(attempt3Turn.nextAction, 'listen');
assert.strictEqual(attempt3Turn.rStage, 'R5');
assert.ok(attempt3Turn.speech.includes('二选一'), '第3轮应触发不泄题二选一验真');

const valveUnlock = api.scriptedTurnDecide({
  mode: 'ask',
  student_answer: '还是跟路由有关吧',
  expected_keywords: ['更新数据库', '删除缓存'],
  attempt_count: 3,
  enable_safety_valve: true,
  recent_partial_hits: []
});
assert.strictEqual(valveUnlock.accepted, true);
assert.strictEqual(valveUnlock.scaffoldedPass, true);
assert.strictEqual(valveUnlock.nextAction, 'advance');
assert.strictEqual(valveUnlock.dueReviewHours, 24);

// 4. 3 级阶梯线索（方向 -> 结构 -> 类比），禁止直接代答过关
api.clearGraduatedClues();
const clueTexts = [];
for (let i = 1; i <= 3; i++) {
  api.requestGraduatedHint();
  clueTexts.push(api.state.activeClueText);
  assert.strictEqual(api.state.revealedClueCount, i);
}
assert.ok(clueTexts[0].includes('方向') && clueTexts[1].includes('结构') && clueTexts[2].includes('类比'));
assert.strictEqual(new Set(clueTexts).size, 3);
assert.strictEqual(api.state.stepIdx, 0, '点线索绝不自动跳过当前步骤');

// 5. 逐行渐进板书：revealIndex=1 -> 逐行推进收敛
api.publishBoard(['第1行', '第2行', '第3行'], { revealIndex: 1, scheduleReveal: false });
assert.strictEqual(api.state.boardRevealCount, 1);
api.advanceBoardRevealAlongPlan();
assert.strictEqual(api.state.boardRevealCount, 2);
api.revealEntireBoard();
assert.strictEqual(api.state.boardRevealCount, 3);

// 6. 三区极简工作台渲染 + Try-First + 闭卷费曼遮罩 + R1 乱序盲抽 + 空格焦点隔离
api.renderWorkspace();
const leftHtml = sandbox.document.getElementById('panelContainer').innerHTML;
const evHtml = sandbox.document.getElementById('evidenceCanvasZone').innerHTML;
const rubricHtml = sandbox.document.getElementById('liveRubricZone').innerHTML;
assert.ok(leftHtml.length > 80 && evHtml.includes('动态微板书') && rubricHtml.includes('实时过关清单'));
assert.ok(rubricHtml.includes('今日已修正盲区'), '右下角应显示今日已修正盲区计数器');

// 5c. 编译文章离线回退 -> 3-5 硬核节点 IR、加载入三区台、恢复默认 Redis 课、粘贴框焦点隔离
const sampleArticle = [
  '一、为什么 TCP 三次握手能防历史失效连接？',
  '前提是客户端早期发送的旧 SYN 报文可能因网络延迟滞留。核心机制是服务端回传 SYN-ACK 后等待客户端对 ACK 的确认，如果客户端发现这是历史序号就会回 RST，从而避免服务端误分配连接资源。失效边界在于如果网络丢弃全部 RST 且超时未清理半连接队列，就会占满 SYN Queue。',
  '',
  '二、为什么拥塞控制要先慢启动再拥塞避免？',
  '因为初始发送方不知道链路瓶颈带宽，直接满窗口发送会导致路由器队列瞬间溢出丢包。慢启动每收到一个 ACK 将 cwnd 指数翻倍，直到触及 ssthresh 门限，随后转为每 RTT 加 1 的线性探测。如果在未触及门限前误判偶发丢包为拥塞，吞吐量会断崖下跌。',
  '',
  '三、为什么 TIME_WAIT 要持续 2MSL？',
  '最后一个 ACK 可能在途中丢失，服务端超时重传 FIN 后客户端必须仍处于可响应状态；同时 2MSL 足以让本连接残留在网络中的旧分组自然消亡，避免被复用四元组的新连接误收。如果服务端主动关闭过多且禁用复用，就会耗尽可用本地端口。'
].join('\\n');
const compiledPlan = api.compileArticleOfflineFallback(sampleArticle, 'TCP 传输机制笔记.md');
assert.ok(compiledPlan && Array.isArray(compiledPlan.nodes), '离线编译器应返回 nodes 数组');
assert.ok(compiledPlan.nodes.length >= 3 && compiledPlan.nodes.length <= 5, '编译节点数应在 3-5 之间');
const firstNode = compiledPlan.nodes[0];
assert.ok(firstNode.hidden_topic_label && firstNode.try_first_prompt && Array.isArray(firstNode.rubric_points), '编译节点应包含标准 IR 字段');
assert.ok(Array.isArray(firstNode.board_lines) && firstNode.board_lines.length >= 1 && firstNode.board_lines.length <= 5, '微板书应在 1-5 行');
assert.ok(firstNode.r5_verify_twist && !/^(是不是|对不对|能否)/.test(firstNode.try_first_prompt), 'try_first_prompt 不得为是非题且应含 R5 扭转题');
assert.strictEqual(api.isEditableTarget({ tagName: 'TEXTAREA', id: 'compilerArticleInput', isContentEditable: false }), true, '粘贴文章框内应隔离空格录音快捷键');
assert.strictEqual(api.loadCompiledPlanIntoDesk(compiledPlan, 'TCP 传输机制笔记.md'), true, 'loadCompiledPlanIntoDesk 应返回 true');
assert.ok(api.curCourse().name.includes('TCP'), '加载编译课后当前课程名应更新为新文章标题');
assert.strictEqual(api.curCourse().steps.length, compiledPlan.nodes.length, '三区台步数应与编译节点数一致');
api.restoreGoldenRedisDemo();
assert.strictEqual(api.curCourse().id, 'redis', '恢复示范课应切回 redis');
assert.ok(api.curCourse().name.includes('Redis'), '恢复示范课后课程名应恢复为 Redis 黄金示范课');

assert.strictEqual(api.isEditableTarget({ tagName: 'INPUT' }), true);
assert.strictEqual(api.isEditableTarget({ tagName: 'TEXTAREA' }), true);
assert.strictEqual(api.isEditableTarget({ tagName: 'DIV', isContentEditable: true }), true);
assert.strictEqual(api.isEditableTarget({ tagName: 'BODY' }), false);

api.state.voiceMode = 'auto';
api.state.isListening = true;
api.resetSilenceTimer('我觉得大概是因为');
assert.strictEqual(api.state.silenceSecondsTotal, 6.0, '尾词停顿应为 3.5s + 2.5s = 6.0s');
api.resetSilenceTimer('先改库再删缓存');
assert.strictEqual(api.state.silenceSecondsTotal, 3.5, '常规免提静默阈值应为 3.5s');
api.state.isListening = false;
api.state.voiceMode = 'ptt';

api.toggleTryFirstMode();
assert.strictEqual(api.state.tryFirstEnabled, true);

api.startFeynman();
assert.strictEqual(api.state.feynmanBlindMode, true);
assert.ok(sandbox.document.getElementById('evidenceCanvasZone').innerHTML.includes('feynman-blur-wrap blurred'));

api.startR1BlindShuffle();
assert.strictEqual(api.state.r1BlindMode, true);
assert.ok(sandbox.document.getElementById('panelContainer').innerHTML.includes('R1 乱序盲抽'));

// 7. R5 动态验真沙盒应按不同策略分叉
const badStrategy = api.runVerificationSandboxEngine(api.curCourse(), api.curStep(), '先删缓存再改库就能始终保持一致');
const goodStrategy = api.runVerificationSandboxEngine(api.curCourse(), api.curStep(), '延迟双删保证最终一致并幂等回源');
assert.notStrictEqual(badStrategy.traceLines.join('\n'), goodStrategy.traceLines.join('\n'));
assert.ok(badStrategy.traceLines.join('\n').includes('delete-cache-first'));
assert.ok(goodStrategy.traceLines.join('\n').includes('delayed-double-delete'));
assert.strictEqual(badStrategy.matched, false);
assert.strictEqual(goodStrategy.matched, true);

// 8. WSOLA 保调变速、16kHz WAV 编码与学科自适应语气指令
const sine24k = new Int16Array(24000);
for (let i = 0; i < sine24k.length; i++) {
  sine24k[i] = Math.round(Math.sin((2 * Math.PI * 220 * i) / 24000) * 12000);
}
const sameLen = api.timeStretchInt16PCM(sine24k, 1.0, 24000);
assert.strictEqual(sameLen.length, sine24k.length, '1.0x 应无损直通');
const slower = api.timeStretchInt16PCM(sine24k, 0.8, 24000);
assert.ok(slower.length > sine24k.length * 1.15 && slower.length < sine24k.length * 1.35, `0.8x 应显著拉长: ${slower.length}`);
const faster = api.timeStretchInt16PCM(sine24k, 1.25, 24000);
assert.ok(faster.length < sine24k.length * 0.88 && faster.length > sine24k.length * 0.72, `1.25x 应显著缩短: ${faster.length}`);

const f32 = new Float32Array(4800); // 0.1s @ 48kHz
for (let i = 0; i < f32.length; i++) f32[i] = Math.sin((2 * Math.PI * 440 * i) / 48000) * 0.5;
const wavBytes = api.encodeWavMono16k([f32], 48000);
assert.strictEqual(String.fromCharCode(wavBytes[0], wavBytes[1], wavBytes[2], wavBytes[3]), 'RIFF');
assert.strictEqual(String.fromCharCode(wavBytes[8], wavBytes[9], wavBytes[10], wavBytes[11]), 'WAVE');
assert.strictEqual(wavBytes.length, 44 + 1600 * 2, '48kHz 0.1s 应重采样为 16kHz 1600 样本');
const b64 = api.uint8ToBase64(wavBytes);
assert.ok(b64.startsWith('UklGR'), 'WAV Base64 应以 RIFF 头 UklGR 开头');

api.selectCourse('redis');
api.applyVoiceTonePreset('warm_tutor');
assert.ok(api.buildEffectiveVoiceInstruction('解释缓存穿透').includes('Mandarin'));
assert.ok(api.buildEffectiveVoiceInstruction('Please explain scrutinize').includes('English'));

// 9. DOM XSS 防护：恶意 errorGene 键名不得生成内联 onclick JS 拼接
const course = api.curCourse();
api.state.errorGeneByCourse[course.id] = { "g');alert(1)//": 2 };
api.renderErrorGeneBar();
const geneHtml = sandbox.document.getElementById('errorGeneBar').innerHTML;
assert.ok(!geneHtml.includes('onclick="'), 'errorGeneBar 不应使用内联 onclick');
assert.ok(geneHtml.includes('data-action="practiceErrorGene"'));
assert.ok(!geneHtml.includes("g');alert"), '原始未转义引号不得注入属性');

console.log('WEB_NODE_SANDBOX_OK');
"""
        with (
            tempfile.NamedTemporaryFile("w", suffix=".js", encoding="utf-8", delete=False) as tf_code,
            tempfile.NamedTemporaryFile("w", suffix=".js", encoding="utf-8", delete=False) as tf_runner,
        ):
            tf_code.write(trimmed_js)
            tf_runner.write(harness)
            code_path = tf_code.name
            runner_path = tf_runner.name

        try:
            proc = subprocess.run([node_bin, runner_path, code_path], capture_output=True, text=True, check=False)
            self.assertEqual(
                proc.returncode,
                0,
                f"Node JS sandbox verification failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
            )
            self.assertIn("WEB_NODE_SANDBOX_OK", proc.stdout)
        finally:
            os.unlink(code_path)
            os.unlink(runner_path)

    def test_backend_cors_error_gene_labels_and_plan_verify_predictions_for_web_client(self) -> None:
        # 1. Origin: null（双击本地 file:// HTML 或独立应用窗口）全端点 OPTIONS + 实际响应头放行
        for path, method in (
            ("/health", "GET"),
            ("/v1/lesson/turn", "POST"),
            ("/v1/lesson/plan", "POST"),
            ("/v1/state/sync", "GET"),
        ):
            opt_req = urllib.request.Request(
                f"{self.base_url}{path}",
                method="OPTIONS",
                headers={
                    "Origin": "null",
                    "Access-Control-Request-Method": method,
                    "Access-Control-Request-Headers": "Content-Type, Authorization",
                },
            )
            with urllib.request.urlopen(opt_req, timeout=5) as resp:
                self.assertEqual(resp.status, 204)
                self.assertEqual(resp.headers.get("Access-Control-Allow-Origin"), "null")
                self.assertIn("Authorization", resp.headers.get("Access-Control-Allow-Headers", ""))

        # 2. /v1/lesson/turn 回传 errorGeneLabels + SSE 流含 errorGeneLabels
        turn_body = json.dumps({
            "course_id": "redis-day5",
            "course_name": "Redis 双写一致性",
            "subject_category": "coding",
            "mode": "ask",
            "question": "为什么先更新数据库再删除缓存？",
            "expected_keywords": ["数据库", "删除缓存"],
            "student_answer": "不知道，可能是网速慢",
            "attempt_count": 1,
            "error_gene": {"causal_reversal": 2},
            "stream": False,
        }).encode("utf-8")
        turn_req = urllib.request.Request(
            f"{self.base_url}/v1/lesson/turn",
            data=turn_body,
            method="POST",
            headers={
                "Origin": "null",
                "Content-Type": "application/json",
                "Authorization": f"Bearer {self.token}",
            },
        )
        with urllib.request.urlopen(turn_req, timeout=5) as resp:
            self.assertEqual(resp.status, 200)
            self.assertEqual(resp.headers.get("Access-Control-Allow-Origin"), "null")
            payload = json.loads(resp.read().decode("utf-8"))
        self.assertEqual(payload.get("errorGeneLabels", {}).get("causal_reversal"), "因果说反")

        # 3. /v1/lesson/plan 每步携带 verify_predictions (2-3 条对照预测供 Web/Native 沙盒渲染)
        plan_body = json.dumps({
            "course_name": "量子双缝实验",
            "subject_category": "science",
            "material_title": "quantum.md",
            "sections": [
                {"title": "1.1 波粒二象性", "excerpt": "相干长度决定了屏幕干涉条纹是否可见。"},
                {"title": "2.1 路径探测坍缩", "excerpt": "观测电子路径会破坏相位相干性导致条纹消失。"},
            ],
            "max_steps": 4,
        }).encode("utf-8")
        plan_req = urllib.request.Request(
            f"{self.base_url}/v1/lesson/plan",
            data=plan_body,
            method="POST",
            headers={
                "Origin": "http://127.0.0.1:5173",
                "Content-Type": "application/json",
                "Authorization": f"Bearer {self.token}",
            },
        )
        with urllib.request.urlopen(plan_req, timeout=5) as resp:
            self.assertEqual(resp.status, 200)
            self.assertEqual(resp.headers.get("Access-Control-Allow-Origin"), "http://127.0.0.1:5173")
            plan_data = json.loads(resp.read().decode("utf-8"))

        steps = plan_data.get("steps") or []
        self.assertGreaterEqual(len(steps), 2)
        for step in steps:
            preds = step.get("verify_predictions") or []
            self.assertGreaterEqual(len(preds), 2, f"Plan step missing verify_predictions: {step}")
            self.assertLessEqual(len(preds), 3)


if __name__ == "__main__":
    unittest.main()
