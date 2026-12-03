#!/usr/bin/env python3
"""Pedagogical brain, R1-R7 prompting, rubric coverage grading, and Guardian validation.

Zero external dependencies (Python 3.9+ stdlib only).
"""

from __future__ import annotations

import json
import math
import re
from typing import Any

STRICT_CATEGORIES = frozenset({"计算机与编程", "理科 · 数理化生", "文科 · 政史地法"})

WATER_WORDS = frozenset({
    "是", "的", "了", "呢", "啊", "能", "会", "有", "和", "与", "在", "把", "被", "对", "向", "从", "到",
    "因为", "所以", "可以", "能够", "核心", "原理", "概念", "就是", "这个", "那个",
    "什么", "如何", "怎么", "以及", "或者", "如果", "虽然", "但是", "不过", "而且",
    "问题", "方法", "过程", "结果", "内容", "主要", "一般", "通常", "基本", "机制",
    "条件", "原因", "情况", "作用", "影响", "特点", "表现", "部分", "方面", "之间",
    "觉得", "认为", "知道", "例子",
    "is", "are", "was", "were", "the", "a", "an", "and", "or", "to", "of", "in",
    "on", "for", "with", "that", "this", "it",
})

PROTECTIVE_PREFIXES = ("避免", "防止", "杜绝", "以免", "免于", "不至于")

CONCEPT_SYNONYMS: dict[str, tuple[str, ...]] = {
    "幂等": ("幂等性", "idempotent", "删一次和删两次一样", "执行多次结果一样", "重复删除一致"),
    "写多读少": ("读少写多", "没人查", "没人读", "无人读取", "懒加载", "按需回源", "推迟到有人读", "无效写"),
    "先改库": ("先更新数据库", "先写库", "先改数据库", "更新数据库", "先写数据库"),
    "再删缓存": ("再删除缓存", "删除缓存", "删缓存"),
    "并发读": ("读请求夹在中间", "并发读取", "读回填", "并发读请求"),
    "无人读取": ("没人读", "没人查", "没人看"),
    "没人查": ("没人读", "没人看", "无人读取", "没人来查", "没有读"),
    "没人读": ("没人查", "没人看", "无人读取", "没人来查"),
    "旧缓存": ("旧值", "旧数据", "脏数据", "脏值"),
    "旧值覆盖": ("回填旧值", "旧数据写回", "脏数据", "脏值", "覆盖新值", "覆盖缓存", "写回旧值"),
    "能力错觉": ("能力幻觉", "假性学会", "看着眼熟"),
    "识别流利感": ("看着眼熟", "流利感", "识别流利", "fluency"),
    "主动回忆": ("主动提取", "active recall", "自己回忆"),
    "费力提取": ("费力思考", "绞尽脑汁", "struggle", "挣扎思考"),
    "向后看": ("往回看", "回头看", "向后", "retro"),
    "g不发音": ("g 不发音", "字母g不发音", "字母 g 不发音"),
    "细致审查": ("逐字审查", "严格审查", "挑刺检查", "放大镜", "审视", "核查"),
    "极少孤立产生": ("很少孤立", "极少在孤立", "很少单打独斗", "不能闭门造车", "rarely"),
    "大三和弦": ("大三", "c大三", "c major"),
    "小三和弦": ("小三", "a小三", "a minor"),
    "紧张张力": ("紧张", "张力", "悬念"),
    "解决回家": ("解决", "回家", "回主音", "回主和弦"),
    "do mi sol": ("1-3-5", "1 3 5", "c e g", "c4 e4 g4"),
    "三音": ("中间那个音", "mi", "降mi", "三度音", "第三音"),
    "降半音": ("降低半音", "往下挪半个音", "小三度", "3个半音"),
    "左右变号": ("异号", "符号变化", "一正一负", "左右异号", "符号翻转", "变号", "导数变号"),
    "导数不变号": ("没有符号变化", "未变号", "同号", "恒大于零", "一直在上升"),
    "必要不充分": ("不是极值点", "只是驻点", "不一定", "拐点"),
    "静摩擦力变小": ("摩擦力变小", "摩擦力减小", "静摩擦减小"),
    "二力平衡": ("平衡", "mg sin", "下滑分力"),
    "善意": ("不知情", "无重大过失"),
    "合理价格": ("合理对价", "市场价", "市价"),
    "已交付": ("交付", "登记", "现实交付", "拿到手"),
    "不能要回": ("不能向李四要回", "不能向", "要不回来", "无法要回", "不得要求返还", "不能直接要回", "不能要"),
    "找张三赔偿": ("找张三索赔", "向张三索赔", "找张三", "张三赔偿"),
    "可以要回": ("能要回", "能要回来", "可以追回", "有权要回", "要回来"),
    "未实际交付": ("没交付", "未交付", "仍在张三", "还在张三", "没有真实交付", "不算交付"),
}

SUBJECT_POLICY_PACKS: dict[str, dict[str, str]] = {
    "计算机与编程": {
        "focus": "并发时序、状态一致性、幂等性、边界条件与时间/空间复杂度代价",
        "board_style": "时序对比 / 状态流转 / 复杂度与反例边界",
        "error_focus": "只背结论不讲触发前提、混淆并发覆盖与幂等删除、忽略极端边界",
        "analogy_hint": "用高并发点餐排队、账本对账或门卫拦截作生活类比",
    },
    "理科 · 数理化生": {
        "focus": "定理成立的充要条件、符号变化、守恒/平衡边界、量纲与经典反例",
        "board_style": "前提约束 -> 因果推导 -> 反例检验",
        "error_focus": "把必要条件当充分条件（如驻点误当极值点）、忽略定义域或临界状态",
        "analogy_hint": "用斜坡推箱、水流平衡或过山车拐点作直觉类比",
    },
    "文科 · 政史地法": {
        "focus": "法律/政策构成要件三段论、主体行为后果链、时空因果与例外条款",
        "board_style": "构成要件清单 -> 案例要件核验 -> 例外排除",
        "error_focus": "漏掉关键要件（如善意取得中的合理价格有偿转让）、因果链跳跃",
        "analogy_hint": "用二手交易现场、借物转卖等贴近日常生活的案例拆解",
    },
    "英语语言": {
        "focus": "词根词缀方向性、长难句主干与转折让步关系、语境地道搭配",
        "board_style": "词根拆解 / 句法对比 / 语境例句",
        "error_focus": "只说模糊大意而漏掉前缀方向或对比逻辑",
        "analogy_hint": "用镜头推拉方向或日常双人对话情景来体会词义差异",
    },
    "音乐与乐理": {
        "focus": "音程半音数、大/小三度听感与和弦张力、节拍强弱律动",
        "board_style": "音程结构 / 和弦对比 / 听辨抓手",
        "error_focus": "混淆三音半音变化、仅凭主观情绪词而不指明具体音程结构",
        "analogy_hint": "用楼梯台阶跨度或阳光明暗色调对比大小三度",
    },
    "美术与设计": {
        "focus": "构图视点、明暗冷暖对比、空间层次与视觉引导",
        "board_style": "构图骨架 / 光影对比 / 焦点落点",
        "error_focus": "空谈好看而未说明对比来源或视觉动线",
        "analogy_hint": "用舞台追光灯或摄影取景框作直观类比",
    },
}

_DEFAULT_POLICY_PACK: dict[str, str] = {
    "focus": "前置条件 -> 核心触发机制 -> 结果变化与反例检验",
    "board_style": "前提 -> 机制 -> 反例",
    "error_focus": "跳过前提条件、混淆因果顺序或仅记住孤立名词",
    "analogy_hint": "用一个具体可感的生活小场景拆分前后两步",
}

R_STAGE_DIRECTIVES: dict[str, str] = {
    "R1": "R1·清旧账：当前在回炉到期错题，先让学生凭记忆复述因果链，不看答案；答错不直接给答案，给方向线索。",
    "R2": "R2·讲一点：控制本次口语在2-4句内（<=180字），讲清一个微概念后立刻提问并交还话筒。",
    "R3": "R3·立判分：紧扣核心采分概念诊断；全部命中才可 accepted=true，任何关键概念缺失都不可放行。",
    "R4": "R4·顺势追问：学生答对一半或卡壳时，先具体肯定命中部分，再顺着他的话追问漏掉的另一半（设 accepted=false, nextAction=listen）。",
    "R5": "R5·先测后验：先让学生口头预测现象/日志/数值结果，再结合沙盒或反例核对。",
    "R6": "R6·认领归属：明确区分独立答对（mastered）与脚手架提示后答对（learning/needsReview），在 masteryDeltas 中如实记录。",
    "R7": "R7·三句收尾：用三句以内收束本节核心因果链、点出仍需巩固的一点并预告下一步。",
}

TURN_MODES = frozenset({"explain", "ask", "transition", "recap"})
EXPLAIN_SPEECH_MAX_CHARS = 110
LESSON_PLAN_SCHEMA_VERSION = "lesson-plan-v1"
PLAN_MAX_STEPS_DEFAULT = 6

_IGNORANCE_MARKERS = (
    "不懂", "不知道", "不清楚", "不了解", "不明白",
    "没听懂", "没理解", "没记住", "记不清", "不记得",
    "忘了", "忘记", "不会写", "不会算", "不会答", "不会用", "不掌握",
    "想不出来", "没明白", "卡住了",
    "don't know", "do not know", "no idea", "not sure", "don't understand",
)

_CAUSAL_DENIAL_PREFIXES = (
    "不会打到", "不会打", "不打到", "不经过", "不会触发", "不触发",
    "不会引起", "不会导致", "不需要", "不用", "不是因为", "并不是",
    "根本不是", "绝对不是", "绝对不会", "不可能", "不存在",
    "不具备", "不构成", "不满足", "不包含", "根本没", "完全没", "并没有",
)

_TIGHT_DENIAL_PREFIXES = (
    "不是", "并非", "不走", "不到", "不进", "没用到", "没走", "没有用",
    "无需", "不用", "毫无", "别用", "不选",
)

_WIDE_DENIAL_SUFFIXES = (
    "无关", "没关系", "没啥关系", "没用", "没有用", "不对", "是错的", "反了",
)

_NEAR_DENIAL_SUFFIXES = (
    "不需要", "不用", "不存在", "无效", "不具备", "不构成", "不满足", "不包含", "错误",
)

_GIVEAWAY_MARKERS = (
    "正确答案是", "标准答案是", "标准答案：", "标准答案:",
    "答案就是", "完整答案是", "直接告诉你答案", "标准结论是",
)

_NEGATIVE_FEEDBACK_CUES = (
    "不对", "答错了", "不准确", "还差一点", "还差一步", "还不够", "还没点出",
    "没有提到", "没点出来", "因果反", "因果倒置", "漏掉了", "遗漏了",
    "再试一次", "再想想", "再说一遍", "再组织一下", "再顺一遍", "先别急着下结论",
)

_AFFIRMATIVE_OVERRIDE_CUES = (
    "完全正确", "完全答对", "全部答对", "抓得很准", "太棒了", "答得很准", "完全正确",
)

_KNOWN_SYSTEM_EVIDENCE_PREFIXES = (
    "rule-match:", "rule-miss:", "negated:", "scaffold:", "meta-intent:",
    "r4-", "partial-hit:", "missing:", "scripted-rules", "gateway-",
    "anchor:", "mode:", "scripted-mode-turn",
    "state-machine:", "fast-filter:", "judge:",
)

_THINK_BLOCK_RE = re.compile(r"<think>[\s\S]*?</think>", flags=re.IGNORECASE)
_THINK_UNCLOSED_RE = re.compile(r"<think>[\s\S]*$", flags=re.IGNORECASE)


def as_str_list(value: Any, *, max_items: int = 8) -> list[str]:
    if isinstance(value, list):
        items = [str(item).strip() for item in value if str(item).strip()]
        return items[:max_items]
    if isinstance(value, str):
        stripped = value.strip()
        return [stripped] if stripped else []
    return []


def coerce_confidence(value: Any, default: float = 0.85) -> float:
    if isinstance(value, bool) or value is None:
        return default
    try:
        num = float(value)
    except (TypeError, ValueError):
        return default
    if math.isnan(num) or math.isinf(num):
        return default
    return max(0.0, min(1.0, num))


def coerce_bool(value: Any, default: bool = False) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return value != 0
    if isinstance(value, str):
        lowered = value.strip().lower()
        if lowered in {"true", "1", "yes"}:
            return True
        if lowered in {"false", "0", "no"}:
            return False
    return default


def append_unique_tag(evidence: list[str], tag: str) -> None:
    if tag and tag not in evidence:
        evidence.append(tag)


def strip_think_tags(text: str) -> tuple[str, bool]:
    """Strip <think>...</think> (and truncated unclosed <think>...) blocks."""
    had_think = bool(_THINK_BLOCK_RE.search(text) or "<think>" in text.lower())
    cleaned = _THINK_BLOCK_RE.sub("", text)
    cleaned = _THINK_UNCLOSED_RE.sub("", cleaned)
    return cleaned.strip(), had_think


def extract_json_object(raw: str) -> str:
    """Extract the first valid JSON object substring after stripping <think> blocks."""
    text, _ = strip_think_tags(raw)
    fence_match = re.search(r"```(?:json)?\s*([\s\S]*?)```", text, flags=re.IGNORECASE)
    candidate = fence_match.group(1).strip() if fence_match else text

    decoder = json.JSONDecoder()
    for idx, ch in enumerate(candidate):
        if ch != "{":
            continue
        try:
            obj, end = decoder.raw_decode(candidate, idx)
        except json.JSONDecodeError:
            continue
        if isinstance(obj, dict):
            return candidate[idx:end]
    return candidate


_FILLER_TOKENS = (
    "必须", "一定要", "应该", "需要", "这个", "那个", "这些", "那些",
    "的", "了", "是", "会", "能", "要", "就", "都", "也", "而", "且", "并",
    "把", "被", "对于", "关于", "我们", "它", "其",
)


def _compact_for_match(text: str) -> str:
    """Strip filler particles so '函数值必须等于这个极限' can match '函数值等于极限'."""
    compact = text
    for token in _FILLER_TOKENS:
        compact = compact.replace(token, "")
    return compact


def _normalize_match_text(text: str) -> str:
    return (
        text.strip()
        .lower()
        .replace("³", "^3")
        .replace("²", "^2")
        .replace("’", "'")
        .replace("‘", "'")
    )


def filter_meaningful_keywords(expected: list[str]) -> list[str]:
    """Drop empty, single-character, and water/stop-word tokens from rubric keywords."""
    seen: set[str] = set()
    result: list[str] = []
    for raw in expected:
        clean = str(raw).strip()
        lowered = clean.lower()
        if len(clean) <= 1 or lowered in WATER_WORDS or lowered in seen:
            continue
        seen.add(lowered)
        result.append(clean)
    return result


def split_clauses(text: str) -> list[str]:
    normalized = text
    for connector in ("而是", "但是", "不过", "反而"):
        normalized = normalized.replace(connector, "|")
    return [c.strip() for c in re.split(r"[，,。.;；!！?？\n|]+", normalized) if c.strip()]


def is_keyword_negated(kw: str, clause: str) -> bool:
    if any(m in clause for m in _IGNORANCE_MARKERS):
        return True
    if len(kw) <= 1 or kw[0] in ("不", "没", "非", "无", "未"):
        return False
    idx = clause.find(kw)
    if idx < 0:
        return False
    before = clause[:idx]
    protective_window = before[-6:]
    if any(p in protective_window for p in PROTECTIVE_PREFIXES):
        deny_guard = before[-10:]
        if not any(d in deny_guard for d in ("不能", "无法", "没有")):
            return False
    prefix_window = before[-10:]
    if any(p in prefix_window for p in _CAUSAL_DENIAL_PREFIXES):
        return True
    tight_prefix = before[-4:]
    if before.endswith("非") or any(tight_prefix.endswith(p) or p in tight_prefix for p in _TIGHT_DENIAL_PREFIXES):
        return True
    after = clause[idx + len(kw) :]
    if any(s in after[:7] for s in _WIDE_DENIAL_SUFFIXES):
        return True
    near_after = after[:4]
    if any(b in near_after for b in ("把", "将", "让", "使")):
        return False
    return any(s in near_after for s in _NEAR_DENIAL_SUFFIXES)


def evaluate_keywords_detailed(
    answer: str,
    expected: list[str],
    prior_hits: list[str] | None = None,
) -> dict[str, Any]:
    """Evaluate answer keyword coverage while rejecting single-char/water-word passes and negations.

    ``prior_hits`` carries concepts the student already nailed in previous turns of the same
    question, so a multi-turn answer ("答一半 -> 补另一半") can legitimately complete the rubric.
    """
    trimmed = answer.strip()
    norm_answer = _normalize_match_text(trimmed)
    raw_expected = [str(x).strip() for x in expected if str(x).strip()]
    meaningful = filter_meaningful_keywords(raw_expected)
    prior_norm = {_normalize_match_text(str(kw)) for kw in (prior_hits or []) if str(kw).strip()}

    if not raw_expected:
        has_ignorance = any(m in norm_answer for m in _IGNORANCE_MARKERS)
        ok = len(trimmed) >= 4 and not has_ignorance
        return {
            "accepted": ok,
            "positive": [trimmed] if ok else [],
            "negated": [],
            "missing": [],
            "coverage": 1.0 if ok else 0.0,
            "meaningful_expected": [],
        }

    if not meaningful:
        # Reject questions whose rubric only had single-char/water words so 1-char answers cannot auto-pass.
        return {
            "accepted": False,
            "positive": [],
            "negated": [],
            "missing": raw_expected,
            "coverage": 0.0,
            "meaningful_expected": [],
        }

    clauses = split_clauses(norm_answer)
    compact_clauses = [_compact_for_match(clause) for clause in clauses]
    positive: list[str] = []
    negated: list[str] = []
    missing: list[str] = []
    carried: list[str] = []

    for kw_raw in meaningful:
        kw = _normalize_match_text(kw_raw)
        if not kw:
            continue
        syn_raw = CONCEPT_SYNONYMS.get(kw_raw) or CONCEPT_SYNONYMS.get(kw) or ()
        variants: list[str] = [kw]
        for syn in syn_raw:
            norm_syn = _normalize_match_text(syn)
            if norm_syn and norm_syn not in variants:
                variants.append(norm_syn)

        found_pos = False
        found_neg = False
        for clause in clauses:
            for term in variants:
                if term in clause:
                    if is_keyword_negated(term, clause):
                        found_neg = True
                    else:
                        found_pos = True
        if not found_pos and not found_neg:
            # Filler-tolerant pass: "函数值必须等于这个极限" should satisfy "函数值等于极限".
            for term in variants:
                term_compact = _compact_for_match(term)
                if not term_compact:
                    continue
                for idx, clause in enumerate(clauses):
                    if term_compact in compact_clauses[idx]:
                        if is_keyword_negated(term, clause):
                            found_neg = True
                        else:
                            found_pos = True
        if found_pos:
            positive.append(kw_raw)
        elif kw in prior_norm:
            # Concept already established in an earlier turn of the same question.
            carried.append(kw_raw)
        else:
            missing.append(kw_raw)
            if found_neg:
                negated.append(kw_raw)

    total = len(meaningful)
    hit_count = len(positive) + len(carried)
    coverage = hit_count / total if total else 0.0
    if total == 1:
        accepted = hit_count == 1
    else:
        accepted = hit_count >= 2 and coverage >= 0.6

    return {
        "accepted": accepted,
        "positive": positive,
        "carried": carried,
        "negated": negated,
        "missing": missing,
        "coverage": round(coverage, 3),
        "meaningful_expected": meaningful,
    }


def normalize_prior_hits(raw_prior: Any, expected: list[str]) -> list[str]:
    """Keep only prior hits that are still part of the current rubric."""
    prior = as_str_list(raw_prior, max_items=12)
    if not prior:
        return []
    rubric = {_normalize_match_text(kw) for kw in filter_meaningful_keywords(expected)}
    return [kw for kw in prior if _normalize_match_text(kw) in rubric]


def evaluate_keywords(answer: str, expected: list[str]) -> tuple[bool, list[str], list[str]]:
    """Backward-compatible wrapper returning (accepted, positive, negated)."""
    res = evaluate_keywords_detailed(answer, expected)
    return bool(res["accepted"]), list(res["positive"]), list(res["negated"])


def detect_classroom_intent(answer: str, expected_keywords: list[str] | None = None) -> str:
    """Classify non-rubric classroom intents without dropping long natural student requests."""
    lower = answer.strip().lower()
    if not lower:
        return "confusion"

    if len(lower) <= 60 and any(k in lower for k in ("跳过", "下一题", "下一节", "先过", "换一题", "先跳过")):
        if not any(no in lower for no in ("不跳过", "别跳过", "不要跳过")):
            return "skip"

    if len(lower) <= 60 and any(k in lower for k in ("重复", "再说一遍", "再念一遍", "没听清", "刚刚问什么", "问题是什么", "再读一遍")):
        return "repeat"

    if len(lower) <= 40 and any(k in lower for k in ("你是谁", "你叫什么", "在吗", "老师你好", "你好老师")):
        return "identity"

    # If the student already gave a complete passing answer, treat as substantive even if phrased with an example.
    if expected_keywords:
        ev = evaluate_keywords_detailed(answer, expected_keywords)
        if ev["accepted"] and not any(m in lower for m in _IGNORANCE_MARKERS):
            return "substantive"

    analogy_phrases = ("举个例子", "打个比方", "打个生活比方", "举个生活", "给个例子", "做个类比", "通俗解释", "具体例子")
    if len(lower) <= 100 and any(k in lower for k in analogy_phrases):
        return "analogy"

    confusion_phrases = (
        "没听懂", "听不懂", "看不懂", "不懂", "不知道", "我不会", "还不会", "不太会",
        "真不会", "不会做", "不会写", "不会答", "不会算", "没理解", "好难", "太抽象",
        "再讲讲", "讲慢", "提示一下", "给个提示", "不明白", "没明白", "想不出来",
        "卡住了", "有点晕", "懵了", "没记住",
    )
    if len(lower) <= 120 and (
        lower == "不会"
        or lower.endswith("不会")
        or any(k in lower for k in confusion_phrases)
    ):
        return "confusion"

    return "substantive"


def resolve_r_stage(payload: dict[str, Any], *, is_partial: bool = False, accepted: bool | None = None) -> str:
    explicit = str(payload.get("r_stage") or "").strip().upper()
    if explicit in R_STAGE_DIRECTIVES:
        return explicit
    if str(payload.get("due_wrong_question_id") or "").strip():
        return "R1"
    question = str(payload.get("question") or "")
    if str(payload.get("mode") or "").strip().lower() == "sandbox" or "验真" in question or "预测" in question:
        return "R5"
    try:
        attempt = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt = 1
    if is_partial or (accepted is False and attempt >= 2):
        return "R4"
    return "R3"


def get_policy_pack(subject_category: str) -> dict[str, str]:
    return SUBJECT_POLICY_PACKS.get(subject_category, _DEFAULT_POLICY_PACK)


def resolve_turn_mode(payload: dict[str, Any]) -> str:
    explicit = str(payload.get("mode") or "").strip().lower()
    if explicit in TURN_MODES:
        return explicit
    step_index = 0
    try:
        step_index = max(0, int(payload.get("step_index") or 0))
    except (TypeError, ValueError):
        step_index = 0
    if not str(payload.get("student_answer") or "").strip():
        if coerce_bool(payload.get("try_first") or payload.get("tryFirst"), default=False):
            return "ask"
        return "explain" if step_index == 0 else "transition"
    return "ask"


JUDGE_ANSWER_QUALITIES = frozenset({
    "genuine_reasoning",
    "keyword_stuffing",
    "reversed_causality",
    "negation_slip",
    "vague_guess",
    "off_topic",
    "meta_intent",
})
JUDGE_META_INTENTS = frozenset({
    "none",
    "request_analogy",
    "request_prereq",
    "skip",
    "feynman",
    "unclear",
})


def classify_fast_filter(payload: dict[str, Any], *, has_gateway: bool) -> dict[str, str]:
    """5ms local fast-filter: ONLY intercepts empty/meta/explicit-refusal or offline fallback.

    When a gateway API key is configured and the student gives a substantive explanation,
    local keyword rules are NEVER allowed to auto-pass; routing MUST invoke Fast Judge LLM.
    """
    mode = resolve_turn_mode(payload)
    if mode != "ask":
        return {"action": "non_grading", "intent": mode, "reason": f"fast-filter:mode-{mode}"}

    answer = str(payload.get("student_answer") or "").strip()
    if not answer:
        return {"action": "empty", "intent": "empty", "reason": "fast-filter:empty-answer"}

    expected = as_str_list(payload.get("expected_keywords"), max_items=16)
    intent = detect_classroom_intent(answer, expected)
    if intent != "substantive":
        # Note: if student wrote a full passing answer, detect_classroom_intent returned "substantive".
        # Explicit refusal ("不知道"/"不会"/"忘了") or meta-commands ("跳过"/"换个例子") hit here.
        return {"action": "meta", "intent": intent, "reason": f"fast-filter:intent-{intent}"}

    if has_gateway:
        return {"action": "needs_judge", "intent": "substantive", "reason": "fast-filter:requires-llm-judge"}
    return {"action": "offline", "intent": "substantive", "reason": "fast-filter:offline-fallback"}


def build_fast_judge_messages(payload: dict[str, Any]) -> tuple[str, list[dict[str, str]]]:
    """Build Prompt B (Cold Semantic Judge) messages for temperature=0, max_tokens<=150 JSON grading."""
    topic_name = str(payload.get("section_title") or payload.get("phase") or payload.get("course_name") or "当前知识点").strip()
    rubric = as_str_list(payload.get("expected_keywords"), max_items=16)
    prior_hits = as_str_list(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        max_items=12,
    )
    last_question = str(payload.get("question") or "").strip()
    user_answer = str(payload.get("student_answer") or "").strip()

    sys_prompt = (
        "# Role\n"
        "你是一个极其严谨、客观的底层认知评估裁判（Judge）。你不直接与学生对话，不提供鼓励、解释或教学建议。\n"
        "你的唯一职责是对照 Rubric（核心因果要件清单），评估学生当前回答的真实理解程度，并输出严格合法的 JSON。\n\n"
        "# Evaluation Rules\n"
        "1. 识别大白话正解（防误杀）：只要学生用自己的话准确表达了底层因果逻辑，即使没有使用标准专业术语，也必须判定为命中（matched_points）。\n"
        "2. 识破关键词堆砌（防装懂）：如果学生只罗列了专业名词但逻辑跳步或答非所问，不得判为命中，记入 misconceptions，并将 answer_quality 标为 keyword_stuffing。\n"
        "3. 识别因果倒置与否定失误：如果学生把因果方向说反或误用否定，不得判为命中，记入 misconceptions，并将 answer_quality 标为 reversed_causality 或 negation_slip。\n"
        "4. 识别元意图：若学生是在请求换类比、补前置、跳过或明确不会，将 meta_intent 设为对应值且 answer_quality 设为 meta_intent。\n"
        "5. 严格输出 JSON，严禁输出 JSON 以外的任何文字或 Markdown 代码块。"
    )
    user_content = (
        f"- 当前知识点：{topic_name}\n"
        f"- 核心要件清单（Rubric）：{json.dumps(rubric, ensure_ascii=False)}\n"
        f"- 历史已命中要件（prior_hits）：{json.dumps(prior_hits, ensure_ascii=False)}\n"
        f"- 老师上一轮提问：{last_question}\n"
        f"- 学生本轮回答：{user_answer}\n\n"
        "请只输出以下严格 JSON：\n"
        '{"matched_points":[],"missing_points":[],"misconceptions":[],'
        '"answer_quality":"genuine_reasoning|keyword_stuffing|reversed_causality|negation_slip|vague_guess|off_topic|meta_intent",'
        '"meta_intent":"none|request_analogy|request_prereq|skip|feynman|unclear",'
        '"mastery_attribution":"full|partial|none","confidence":0.85}'
    )
    return sys_prompt, [{"role": "user", "content": user_content}]


def is_valid_judge_payload(raw: Any) -> bool:
    """Verify upstream response matches Prompt B Judge JSON schema rather than legacy Tutor schema."""
    if not isinstance(raw, dict):
        return False
    return ("matched_points" in raw) and ("answer_quality" in raw or "missing_points" in raw)


def _map_judge_point_to_rubric(point: str, rubric: list[str]) -> str:
    """Map a Judge matched point to canonical rubric keyword when aligned, else keep point."""
    norm_pt = _normalize_match_text(point)
    if not norm_pt:
        return ""
    for kw in rubric:
        norm_kw = _normalize_match_text(kw)
        if not norm_kw:
            continue
        if norm_kw == norm_pt or norm_kw in norm_pt or norm_pt in norm_kw:
            return kw
    return point.strip()


def apply_judge_verdict(payload: dict[str, Any], judge_raw: dict[str, Any]) -> dict[str, Any]:
    """Tier-2 Deterministic State Machine: consume Judge JSON, compute R6, corrections, and safety valves."""
    rubric = as_str_list(payload.get("expected_keywords"), max_items=16)
    prior_hits = normalize_prior_hits(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        rubric,
    )
    node_id = str(payload.get("node_id") or "").strip()
    try:
        attempt_count = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1
    try:
        hit_hint_rungs = max(0, min(4, int(payload.get("hit_hint_rungs") or payload.get("hitHintRungs") or 0)))
    except (TypeError, ValueError):
        hit_hint_rungs = 0

    raw_matched = as_str_list(judge_raw.get("matched_points"), max_items=12)
    raw_missing = as_str_list(judge_raw.get("missing_points"), max_items=12)
    misconceptions = as_str_list(judge_raw.get("misconceptions"), max_items=8)
    quality = str(judge_raw.get("answer_quality") or "vague_guess").strip()
    if quality not in JUDGE_ANSWER_QUALITIES:
        quality = "vague_guess"
    meta_intent = str(judge_raw.get("meta_intent") or "none").strip()
    if meta_intent not in JUDGE_META_INTENTS:
        meta_intent = "none"
    attribution_raw = str(judge_raw.get("mastery_attribution") or "none").strip()
    confidence = coerce_confidence(judge_raw.get("confidence", 0.85))

    if quality == "meta_intent" or meta_intent != "none":
        return {
            "accepted": False,
            "nextAction": "advance" if meta_intent == "skip" else "listen",
            "partialHits": prior_hits,
            "missingConcepts": raw_missing or [kw for kw in rubric if kw not in prior_hits],
            "misconceptions": misconceptions,
            "answerQuality": "meta_intent",
            "metaIntent": meta_intent,
            "errorType": "confusion" if meta_intent != "skip" else "none",
            "rStage": "R4",
            "scaffoldLevel": 1,
            "r6Attribution": "none",
            "masteryDeltas": [{"nodeID": node_id, "state": "needsReview"}] if (node_id and meta_intent == "skip") else [],
            "scaffoldedPass": False,
            "correctionDelta": 0,
            "dueReviewHours": 24 if meta_intent == "skip" else 0,
            "valveStage": f"meta:{meta_intent}",
            "forbiddenTerms": [kw for kw in rubric if kw not in prior_hits],
            "directive": f"学生触发元意图（{meta_intent}）：不惩罚不扣分，直接按该请求响应（换类比/补前置/或标记跳过）。",
            "confidence": confidence,
        }

    # Combine prior hits + newly matched points (mapped onto rubric when possible)
    combined_hits: list[str] = list(prior_hits)
    new_hits: list[str] = []
    for pt in raw_matched:
        mapped = _map_judge_point_to_rubric(pt, rubric)
        if mapped and mapped not in combined_hits:
            combined_hits.append(mapped)
        if mapped and mapped not in prior_hits and mapped not in new_hits:
            new_hits.append(mapped)

    # Guard against fake passes: keyword stuffing / reversed causality / negation slip cannot pass
    blocked_quality = quality in {"keyword_stuffing", "reversed_causality", "negation_slip", "vague_guess", "off_topic"}
    if rubric:
        combined_norm = {_normalize_match_text(h) for h in combined_hits}
        remaining_missing = [kw for kw in rubric if _normalize_match_text(kw) not in combined_norm]
        # Respect judge missing_points if judge explicitly flagged uncovered rubric points
        for mp in raw_missing:
            mapped_mp = _map_judge_point_to_rubric(mp, rubric)
            if mapped_mp and mapped_mp not in remaining_missing and _normalize_match_text(mapped_mp) not in combined_norm:
                remaining_missing.append(mapped_mp)
    else:
        remaining_missing = raw_missing

    accepted = (
        not blocked_quality
        and not misconceptions
        and not remaining_missing
        and (bool(combined_hits) or attribution_raw == "full")
        and confidence >= 0.55
    )

    if quality == "reversed_causality":
        error_type = "reversed_causality"
    elif quality == "negation_slip":
        error_type = "negation_slip"
    elif quality == "keyword_stuffing":
        error_type = "concept_confusion"
    elif quality == "off_topic":
        error_type = "off_topic"
    elif accepted:
        error_type = "none"
    elif combined_hits:
        error_type = "partial"
    else:
        error_type = "missing_premise"

    had_prior_struggle = (
        attempt_count >= 2
        or bool(prior_hits)
        or bool(payload.get("due_wrong_question_id"))
        or coerce_bool(payload.get("had_prior_misconception"), default=False)
    )

    if accepted:
        is_independent = (attempt_count == 1 and not prior_hits and hit_hint_rungs == 0 and attribution_raw == "full")
        r6_attr = "independent" if is_independent else "assisted"
        mastery_state = "mastered" if is_independent else "learning"
        correction_delta = 1 if (had_prior_struggle or bool(new_hits and prior_hits)) else 0
        return {
            "accepted": True,
            "nextAction": "advance",
            "partialHits": combined_hits,
            "missingConcepts": [],
            "misconceptions": [],
            "answerQuality": quality,
            "metaIntent": "none",
            "errorType": "none",
            "rStage": "R6" if not is_independent else resolve_r_stage(payload, accepted=True),
            "scaffoldLevel": 0,
            "r6Attribution": r6_attr,
            "masteryDeltas": [{"nodeID": node_id, "state": mastery_state}] if node_id else [],
            "scaffoldedPass": False,
            "correctionDelta": correction_delta,
            "dueReviewHours": 0,
            "valveStage": "passed",
            "forbiddenTerms": [],
            "directive": (
                f"判定通过（R6归属：{r6_attr}）。用1句简短肯定点出学生自己说对的因果链，不廉价吹捧，准备推进下一步。"
            ),
            "confidence": confidence,
        }

    # Not accepted -> Anti-loop Safety Valves
    if attempt_count >= 3:
        # Stuck 3 rounds -> Force unlock (scaffolded_pass) + 24h R1 due review + Error Gene
        return {
            "accepted": True,
            "nextAction": "advance",
            "partialHits": combined_hits,
            "missingConcepts": remaining_missing,
            "misconceptions": misconceptions,
            "answerQuality": quality,
            "metaIntent": "none",
            "errorType": error_type,
            "rStage": "R6",
            "scaffoldLevel": 3,
            "r6Attribution": "scaffolded_pass",
            "masteryDeltas": [{"nodeID": node_id, "state": "needsReview"}] if node_id else [],
            "scaffoldedPass": True,
            "correctionDelta": 0,
            "dueReviewHours": 24,
            "valveStage": "scaffolded_pass_unlock",
            "forbiddenTerms": [],  # Allowed to reveal 2-sentence derivation
            "directive": (
                "触发连续卡壳3轮防死循环安全阀（scaffolded_pass）："
                "严禁继续拷问！请用2句极简大白话直接给出完整因果推导并放行推进，"
                "同时点明该节点已标记为「辅助过关」并排入24小时后R1清旧账。"
            ),
            "confidence": max(confidence, 0.82),
        }

    if attempt_count == 2:
        # Stuck 2 rounds -> Downgrade to binary-choice discrimination or error-spotting
        return {
            "accepted": False,
            "nextAction": "listen",
            "partialHits": combined_hits,
            "missingConcepts": remaining_missing,
            "misconceptions": misconceptions,
            "answerQuality": quality,
            "metaIntent": "none",
            "errorType": error_type,
            "rStage": "R4",
            "scaffoldLevel": 2,
            "r6Attribution": "none",
            "masteryDeltas": [{"nodeID": node_id, "state": "learning"}] if (node_id and combined_hits) else [],
            "scaffoldedPass": False,
            "correctionDelta": 0,
            "dueReviewHours": 0,
            "valveStage": "binary_choice_or_spot_error",
            "forbiddenTerms": remaining_missing,
            "directive": (
                "同一要件已连续卡壳2轮，强制降级：不要再开放式发问！"
                "请先一句话指出刚暴露的具体漏洞（或肯定已命中部分），"
                "然后改出一道「二选一辨析题」或「错误代码/因果挑错题」，禁止泄露forbidden_terms完整答案。"
            ),
            "confidence": confidence,
        }

    # Attempt 1 not accepted -> Targeted R4 probing
    return {
        "accepted": False,
        "nextAction": "listen",
        "partialHits": combined_hits,
        "missingConcepts": remaining_missing,
        "misconceptions": misconceptions,
        "answerQuality": quality,
        "metaIntent": "none",
        "errorType": error_type,
        "rStage": "R4" if combined_hits else resolve_r_stage(payload, is_partial=False, accepted=False),
        "scaffoldLevel": 1,
        "r6Attribution": "none",
        "masteryDeltas": [{"nodeID": node_id, "state": "learning"}] if (node_id and combined_hits) else [],
        "scaffoldedPass": False,
        "correctionDelta": 0,
        "dueReviewHours": 0,
        "valveStage": "probe_missing",
        "forbiddenTerms": remaining_missing,
        "directive": (
            "首轮未完整命中：若存在 misconceptions（如关键词堆砌/因果倒置）先一针见血点破错因；"
            "若有 partialHits 先具体肯定已答对的那半边，再只抛1个反例或精准追问攻克 missing_points，严禁泄露 forbidden_terms。"
        ),
        "confidence": confidence,
    }


def _mode_directive(mode: str, step_index: int, step_count: int) -> str:
    if mode == "explain":
        return (
            "本轮是【讲解模式·不判分】：不要给学生打分，不要设 accepted=true。"
            f"用 2-3 句口语（<= {EXPLAIN_SPEECH_MAX_CHARS} 字）把一个微概念讲透并给出 3-6 行增量板书，"
            "末句必须抛出一个具体追问（nextAction=\"listen\"）。accepted 固定 false。"
        )
    if mode == "transition":
        return (
            "本轮是【过渡模式·不判分】：用 1-2 句承上启下（<= 90 字），先一句话收束上一步，"
            "再自然引出下一步的追问，让学生感到像真人在翻页而非朗读目录。"
            "accepted 固定 false，nextAction=\"listen\"。"
        )
    if mode == "recap":
        return (
            "本轮是【收束模式 R7 · 不判分】：必须包含三层内容："
            "① 三句以内主线收束（核心因果 + 常见卡点）；② 1 个「下次课钩子」；③ 1 个「今晚可自测的小问题」。"
            "accepted 固定 false，nextAction=\"hold\"。"
        )
    return ""


ERROR_GENE_LABELS: dict[str, str] = {
    "causal_reversal": "因果说反",
    "reversed_causality": "因果说反",
    "concept_confusion": "概念混淆",
    "misconception": "概念混淆",
    "missing_prerequisite": "前置断层",
    "missing_premise": "前置断层",
    "incomplete_recall": "要点遗漏",
    "partial": "要点遗漏",
    "negation_slip": "否定逻辑失误",
    "overgeneralization": "以偏概全",
    "confusion": "拆解卡壳",
    "off_topic": "偏离核心机制",
}

_ERROR_GENE_PROFILES: dict[str, dict[str, str]] = {
    "causal_reversal": {
        "canonical": "causal_reversal",
        "label": "因果方向颠倒",
        "pitfall": "容易把前提条件与触发结果说反",
        "counterexample": "先别急着下结论，请举一个反例反向验证到底谁先触发谁？",
    },
    "reversed_causality": {
        "canonical": "causal_reversal",
        "label": "因果方向颠倒",
        "pitfall": "容易把前提条件与触发结果说反",
        "counterexample": "先别急着下结论，请举一个反例反向验证到底谁先触发谁？",
    },
    "concept_confusion": {
        "canonical": "concept_confusion",
        "label": "核心概念混淆",
        "pitfall": "容易把相近概念或适用边界混为一谈",
        "counterexample": "请举一个边界反例，把这两个易混概念彻底区分开？",
    },
    "misconception": {
        "canonical": "concept_confusion",
        "label": "核心概念混淆",
        "pitfall": "容易把相近概念或适用边界混为一谈",
        "counterexample": "请举一个边界反例，把这两个易混概念彻底区分开？",
    },
    "missing_prerequisite": {
        "canonical": "missing_premise",
        "label": "前置断层",
        "pitfall": "跳过了前面的先修定义或前提约束",
        "counterexample": "请先用反例检验：如果先修前提不成立，后面这步还能推出来吗？",
    },
    "missing_premise": {
        "canonical": "missing_premise",
        "label": "跳步漏掉前提",
        "pitfall": "常直接套用结论而跳过成立前提",
        "counterexample": "请做一个反例测试：如果拿掉这个前提条件，你的结论还成立吗？",
    },
    "incomplete_recall": {
        "canonical": "partial",
        "label": "要点遗漏",
        "pitfall": "只记住了局部动作而漏掉约束代价",
        "counterexample": "如果只保留你说的这一半而漏掉另一半制约，举反例会出什么问题？",
    },
    "partial": {
        "canonical": "partial",
        "label": "回答只顾一半",
        "pitfall": "容易忽略约束代价或另一半机制闭环",
        "counterexample": "如果只保留你说的这一半而不加另一半约束，拿反例试试会出什么漏洞？",
    },
    "negation_slip": {
        "canonical": "negation_slip",
        "label": "否定逻辑失误",
        "pitfall": "容易忽略题干里的否定限定词或反向判断",
        "counterexample": "把「不能/不是」这层否定限定保留下来，带入反例重算一遍看结果是否反转？",
    },
    "overgeneralization": {
        "canonical": "overgeneralization",
        "label": "以偏概全",
        "pitfall": "容易把特例条件当成无条件成立的普遍规律",
        "counterexample": "试着构造一个表面相似但不满足额外约束的边界反例来推翻它？",
    },
    "confusion": {
        "canonical": "confusion",
        "label": "拆解卡壳",
        "pitfall": "面对复合因果链容易一上来抓不住切入点",
        "counterexample": "先用一个小规模反例测试最前置的前提条件？",
    },
    "off_topic": {
        "canonical": "off_topic",
        "label": "偏离核心机制",
        "pitfall": "回答绕开了关键约束条件",
        "counterexample": "先用一句话举个反例，对准题干约束条件再说说看？",
    },
}


def build_error_gene_labels(
    context: dict[str, Any] | None = None,
    error_type: str = "",
    existing: Any = None,
) -> dict[str, str]:
    """Return human-readable Chinese labels covering standard & payload error_gene keys."""
    labels: dict[str, str] = dict(ERROR_GENE_LABELS)
    if isinstance(existing, dict):
        for raw_k, raw_v in existing.items():
            k = str(raw_k or "").strip()
            v = str(raw_v or "").strip()
            if k and k.lower() != "none" and v and k not in labels:
                labels[k] = v

    ctx = context or {}
    raw_genes = ctx.get("error_gene")
    if not isinstance(raw_genes, dict):
        raw_genes = ctx.get("errorGene")
    candidate_keys: list[str] = []
    if isinstance(raw_genes, dict):
        candidate_keys.extend(str(k or "").strip() for k in raw_genes.keys())
    if error_type:
        candidate_keys.append(str(error_type).strip())

    for key in candidate_keys:
        if not key or key.lower() == "none" or key in labels:
            continue
        matched = ERROR_GENE_LABELS.get(key.lower())
        labels[key] = matched if matched else key
    return labels


def extract_recurring_error_genes(
    payload: dict[str, Any],
    threshold: int = 2,
) -> list[dict[str, Any]]:
    """Return error categories with count >= threshold, preserving client aliases."""
    raw = payload.get("error_gene")
    if not isinstance(raw, dict):
        raw = payload.get("errorGene")
    if not isinstance(raw, dict):
        return []

    grouped: dict[str, dict[str, Any]] = {}
    for raw_key, raw_count in raw.items():
        key = str(raw_key or "").strip()
        if not key or key.lower() == "none" or isinstance(raw_count, bool):
            continue
        try:
            count = int(raw_count)
        except (TypeError, ValueError):
            continue
        if count <= 0:
            continue
        profile = _ERROR_GENE_PROFILES.get(key) or _ERROR_GENE_PROFILES.get(key.lower())
        canonical = profile["canonical"] if profile else key
        existing = grouped.get(canonical)
        if existing is None:
            grouped[canonical] = {
                "key": key,
                "canonical": canonical,
                "count": count,
                "best_raw_count": count,
                "label": profile["label"] if profile else key,
                "pitfall": profile["pitfall"] if profile else f"先前在「{key}」上反复踩坑",
                "counterexample": profile["counterexample"] if profile else f"先针对「{key}」举一个反例验证看看？",
            }
        else:
            existing["count"] += count
            if count > existing["best_raw_count"]:
                existing["best_raw_count"] = count
                existing["key"] = key

    recurring = [
        {
            "key": entry["key"],
            "canonical": entry["canonical"],
            "count": entry["count"],
            "label": entry["label"],
            "pitfall": entry["pitfall"],
            "counterexample": entry["counterexample"],
        }
        for entry in grouped.values()
        if entry["count"] >= threshold
    ]
    recurring.sort(key=lambda item: (-int(item["count"]), str(item["key"])))
    return recurring


def build_tutor_system_prompt(payload: dict[str, Any]) -> str:
    """Build rich 1v1 Socratic system prompt incorporating R1-R7, SubjectPolicyPack, and anti-leakage."""
    course_name = str(payload.get("course_name") or "当前课程").strip() or "当前课程"
    subject_category = str(payload.get("subject_category") or "通用学科").strip() or "通用学科"
    pack = get_policy_pack(subject_category)
    r_stage = resolve_r_stage(payload)
    r_directive = R_STAGE_DIRECTIVES.get(r_stage, R_STAGE_DIRECTIVES["R3"])
    mode = resolve_turn_mode(payload)

    expected_list = as_str_list(payload.get("expected_keywords"), max_items=16)
    expected_str = "、".join(expected_list) if expected_list else "根据学科因果链推导"

    try:
        attempt_count = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1
    try:
        step_index = max(0, int(payload.get("step_index") or 0))
        step_count = max(0, int(payload.get("step_count") or 0))
    except (TypeError, ValueError):
        step_index, step_count = 0, 0

    mastery_summary = str(payload.get("mastery_summary") or "").strip()
    material_excerpt = str(payload.get("material_excerpt") or "").strip()[:1200]
    visual_lines = as_str_list(
        payload.get("visual_lines") or payload.get("boardLines") or payload.get("board_lines"),
        max_items=8,
    )
    node_id = str(payload.get("node_id") or "").strip()
    recent_partial = as_str_list(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        max_items=6,
    )
    recent_missing = as_str_list(
        payload.get("recent_missing_concepts") or payload.get("recentMissingConcepts"),
        max_items=6,
    )
    raw_rungs = payload.get("hit_hint_rungs")
    if raw_rungs is None:
        raw_rungs = payload.get("hitHintRungs")
    try:
        hit_hint_rungs = max(0, min(4, int(raw_rungs or 0)))
    except (TypeError, ValueError):
        hit_hint_rungs = 0

    progress_note = f"\n课程进度：第 {step_index + 1}/{step_count} 步" if step_count > 0 else ""
    node_note = f"\n关联知识点 nodeID：{node_id}" if node_id else ""
    mastery_note = f"\n当前学情：{mastery_summary}" if mastery_summary else ""
    board_note = f"\n当前黑板内容：\n- " + "\n- ".join(visual_lines) if visual_lines else ""
    material_note = f"\n课程资料原文依据（供证据引用）：\n{material_excerpt}" if material_excerpt else ""
    progress_recall = ""
    if recent_partial:
        progress_recall += f"\n上一轮学生已答出：{'、'.join(recent_partial)}（不要再重复问这些，直接接着往下推）"
    if recent_missing:
        progress_recall += f"\n上一轮仍缺失：{'、'.join(recent_missing)}（用新的角度引导，不要原样复述同一句提示）"
    if hit_hint_rungs > 0:
        progress_recall += f"\n本轮学生已使用 {hit_hint_rungs} 级提示（提示越多，masteryDeltas 越应偏向 learning/needsReview 而非 mastered）"

    recurring_genes = extract_recurring_error_genes(payload)
    if recurring_genes:
        gene_lines = [
            f"- {item['label']}（{item['key']}={item['count']}次）：{item['pitfall']}；建议：{item['counterexample']}"
            for item in recurring_genes[:3]
        ]
        progress_recall += (
            "\n【高频错因基因预警（同一错因 >= 2 次）】\n"
            + "\n".join(gene_lines)
            + "\n要求：追问必须主动点出该易混坑，并要求学生用反例验证没有再犯同类错误。"
        )

    if attempt_count < 3:
        leak_rule = (
            f"当前同一问题第 {attempt_count} 次尝试：未达标时严禁直接透露标准答案或一次性写出全部采分关键词，"
            "必须用生活类比、反例或拆解子问题引导学生自己讲出。"
        )
    else:
        leak_rule = (
            f"当前同一问题已卡壳第 {attempt_count} 次：禁止直接灌输完整答案并强行推进，"
            "请降维为高阶脚手架（二选一对比验证或拆解最小前提验证），设 nextAction=\"listen\" 让学生完成最后一步确认。"
        )

    mode_note = _mode_directive(mode, step_index, step_count)
    mode_block = f"\n【本轮模式】{mode_note}" if mode_note else ""
    try_first_block = ""
    if coerce_bool(payload.get("try_first") or payload.get("tryFirst"), default=False) and not str(payload.get("student_answer") or "").strip():
        try_first_block = (
            "\n【Try-First 先考后讲开关已开启】严禁先讲结论或大段铺垫！直接甩出本节真实工程场景或反例问题，"
            "先让学生凭直觉盲答暴露盲区，再针对卡点补全。"
        )

    state_decision = payload.get("_state_decision")
    if isinstance(state_decision, dict):
        directive = str(state_decision.get("directive") or "")
        forbidden = as_str_list(state_decision.get("forbiddenTerms"), max_items=12)
        misconceptions = as_str_list(state_decision.get("misconceptions"), max_items=8)
        missing_pts = as_str_list(state_decision.get("missingConcepts"), max_items=8)
        judge_block = (
            f"\n【Tier-2 状态机强指令（必须绝对服从，严禁擅自更改过关或跳题状态）】\n"
            f"- pedagogy_directive：{directive}\n"
            f"- 严禁泄露词（forbidden_terms）：{json.dumps(forbidden, ensure_ascii=False)}\n"
            f"- 学生刚暴露的误区：{json.dumps(misconceptions, ensure_ascii=False)}\n"
            f"- 仍需攻克的缺口：{json.dumps(missing_pts, ensure_ascii=False)}\n"
            "注意：状态机已裁决本轮过关状态，你的口语回复严格控制在 80–110 字以内（适合 15–20 秒听完），"
            "每次只抛 1 个聚焦追问或反例，并输出 boardAnchor（<=25 字核心问题锚点）与 3–5 行增量板书。"
        )
    else:
        judge_block = ""

    return (
        f"你是「同桌老师」oneByone 1对1真人风格语音私教，不是通用聊天机器人。\n"
        f"当前课程：《{course_name}》（学科：{subject_category}）。{progress_note}{node_note}{mastery_note}{board_note}{material_note}{progress_recall}\n"
        f"【学科教学策略包】重点考察：{pack['focus']}；常见错因：{pack['error_focus']}；"
        f"板书风格：{pack['board_style']}；类比思路：{pack['analogy_hint']}。\n"
        f"【当前课堂阶段】{r_directive}{mode_block}{try_first_block}{judge_block}\n"
        f"【核心采分概念】{expected_str}\n"
        f"【防泄题与脚手架规则】{leak_rule}\n"
        f"【判分与说话要求】\n"
        "1. 每次口语严格 2-4 句自然大白话（<=180字；若有状态机指令则 <=110字），不输出 <think> 思考过程，末句必须提出具体追问或交还话筒。\n"
        "2. 严格区分全对与半对：只命中部分核心概念时，必须设 accepted=false、nextAction=\"listen\"、rStage=\"R4\"，先具体肯定答对部分，再顺势追问漏掉部分。\n"
        "3. evidence 必须非空，且严格引用上述资料依据、题干条件或学生回答原话片段，禁止编造。\n"
        "4. 板书要像真人边讲边写：boardLines 只放本轮新增的 3-6 行，不要把整块结论一次性写满；"
        "boardAnchor 放 1 句 <=25 字核心问题锚点；boardAction.revealIndex 指向本轮讲到第几行，highlightLineIndexes 圈出重点。\n"
        "5. 只输出一个 JSON 对象，且第一个键必须是 \"speech\"：\n"
        '{"speech":"2-4句口语(<=110字)","boardAnchor":"<=25字微板书核心一问","boardLines":["板书行1","板书行2"],"boardAction":{"lines":["板书行1"],'
        '"revealIndex":1,"highlightLineIndexes":[0],"emphasisTerms":["核心词"],"strikeLineIndexes":[]},'
        '"nextAction":"listen|advance|hold","mode":"explain|ask|transition|recap",'
        '"expectedConcepts":["核心词"],"partialHits":["命中词"],"missingConcepts":["缺失词"],'
        '"errorType":"none|partial|misconception|reversed_causality|missing_premise|confusion|off_topic",'
        '"scaffoldLevel":0,"rStage":"R3","masteryDeltas":[{"nodeID":"...","state":"learning|needsReview|mastered"}],'
        '"confidence":0.85,"evidence":["资料或学生原话依据"],"accepted":false}'
    )


def build_chat_messages(payload: dict[str, Any]) -> tuple[str, list[dict[str, str]]]:
    """Build system prompt and last-10-turn conversation messages."""
    sys_prompt = build_tutor_system_prompt(payload)
    try:
        attempt_count = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1

    messages: list[dict[str, str]] = []
    raw_history = payload.get("dialogue_history")
    if isinstance(raw_history, list):
        for item in raw_history[-10:]:
            if not isinstance(item, dict):
                continue
            role = "assistant" if str(item.get("role")) == "tutor" else "user"
            content = str(item.get("content") or "").strip()[:500]
            if content:
                messages.append({"role": role, "content": content})

    question = str(payload.get("question") or "").strip()
    answer = str(payload.get("student_answer") or "").strip()
    user_prompt = (
        f"老师提问：{question}\n"
        f"学生最新回答（第{attempt_count}次）：{answer}"
    )
    messages.append({"role": "user", "content": user_prompt})
    return sys_prompt, messages


def _normalized_answer_hits(student_answer: str, meaningful_expected: list[str]) -> set[str]:
    if not student_answer or not meaningful_expected:
        return set()
    ev = evaluate_keywords_detailed(student_answer, meaningful_expected)
    return {kw.lower() for kw in ev["positive"]}


def is_speech_leaking_answer(
    speech: str,
    expected_keywords: list[str],
    student_answer: str = "",
    attempt_count: int = 1,
    r_stage: str = "R3",
    intent: str = "substantive",
    question: str = "",
    prior_hits: list[str] | None = None,
) -> bool:
    """Detect whether tutor speech prematurely gives away unguessed answer concepts."""
    if attempt_count >= 3 or r_stage == "R7" or intent == "skip":
        return False
    norm_speech = _normalize_match_text(speech)
    if not norm_speech:
        return False

    has_giveaway_marker = any(marker in norm_speech for marker in _GIVEAWAY_MARKERS)
    meaningful = filter_meaningful_keywords(expected_keywords)
    if not meaningful:
        return has_giveaway_marker

    norm_answer = _normalize_match_text(student_answer)
    norm_question = _normalize_match_text(question)
    prior_norm = {_normalize_match_text(item) for item in (prior_hits or []) if _normalize_match_text(item)}
    already_mentioned = {
        kw
        for kw in meaningful
        if (norm_answer and _normalize_match_text(kw) in norm_answer)
        or _normalize_match_text(kw) in prior_norm
    }
    unhit = [kw for kw in meaningful if kw not in already_mentioned]
    secret_unhit = [kw for kw in unhit if _normalize_match_text(kw) not in norm_question]
    if not secret_unhit:
        return has_giveaway_marker

    leaked = [kw for kw in secret_unhit if _normalize_match_text(kw) in norm_speech]
    if has_giveaway_marker and leaked:
        return True
    if len(secret_unhit) >= 2 and len(leaked) >= 2 and (len(leaked) / len(secret_unhit)) >= 0.6:
        return True
    if len(secret_unhit) == 1 and leaked and attempt_count < 3:
        return True
    return False


def _rewrite_anti_leakage_speech(
    payload: dict[str, Any],
    partial_hits: list[str],
) -> str:
    subject_category = str(payload.get("subject_category") or "")
    pack = get_policy_pack(subject_category)
    if partial_hits:
        hit_text = "、".join(partial_hits[:2])
        return (
            f"你已经说中了「{hit_text}」这一层，方向很对！先不看结论，"
            f"结合「{pack['focus'].split('、')[0]}」，你能把另一半前置或代价补出来吗？"
        )
    return (
        f"先别急着背结论，我们换个角度推一下：{pack['analogy_hint']}。"
        "你先试着用自己的话讲讲它的触发前提是什么？"
    )


def _is_evidence_grounded(evidence_items: list[str], context: dict[str, Any]) -> bool:
    """Verify at least one non-guardian evidence entry anchors to context or rule tags."""
    meaningful = [item for item in evidence_items if not item.startswith("guardian:")]
    if not meaningful:
        return False

    anchor_parts = [
        str(context.get("material_excerpt") or ""),
        str(context.get("question") or ""),
        str(context.get("student_answer") or ""),
        str(context.get("course_name") or ""),
        " ".join(as_str_list(context.get("expected_keywords"), max_items=16)),
        " ".join(as_str_list(context.get("visual_lines"), max_items=8)),
    ]
    anchor_blob = _normalize_match_text(" ".join(anchor_parts))
    if not anchor_blob:
        return True

    for item in meaningful:
        low = _normalize_match_text(item)
        if any(low.startswith(prefix) for prefix in _KNOWN_SYSTEM_EVIDENCE_PREFIXES):
            return True
        if low in anchor_blob:
            return True
        tokens = [
            tok for tok in re.findall(r"[\u4e00-\u9fff]{2,}|[a-z0-9_^+-]{2,}", low)
            if tok not in WATER_WORDS
        ]
        if any(tok in anchor_blob for tok in tokens):
            return True
        # Also allow 2-char CJK bigrams from descriptive Chinese evidence phrases against anchor text
        for seg in re.findall(r"[\u4e00-\u9fff]{3,}", low):
            for i in range(len(seg) - 1):
                if seg[i : i + 2] in anchor_blob:
                    return True
    return False


def _sanitize_mastery_deltas(raw: Any) -> list[dict[str, str]]:
    if not isinstance(raw, list):
        return []
    allowed_states = {"unseen", "learning", "needsReview", "mastered"}
    cleaned: list[dict[str, str]] = []
    for item in raw[:6]:
        if not isinstance(item, dict):
            continue
        node_id = str(item.get("nodeID") or item.get("node_id") or "").strip()
        state = str(item.get("state") or "").strip()
        if node_id and state in allowed_states:
            cleaned.append({"nodeID": node_id, "state": state})
    return cleaned


def _sanitize_index_list(raw: Any, upper: int) -> list[int]:
    if not isinstance(raw, list):
        return []
    out: list[int] = []
    for item in raw[:12]:
        if isinstance(item, bool):
            continue
        try:
            idx = int(item)
        except (TypeError, ValueError):
            continue
        if 0 <= idx < upper and idx not in out:
            out.append(idx)
    return out


def sanitize_reveal_plan(raw_plan: Any, total_lines: int, mode: str) -> list[int]:
    """Build monotonic revealed-line counts (e.g. [1..N]) across all turn modes."""
    if total_lines <= 0:
        return []
    cleaned: list[int] = []
    if isinstance(raw_plan, list):
        last = 0
        for item in raw_plan[:16]:
            if isinstance(item, bool):
                continue
            try:
                val = int(item)
            except (TypeError, ValueError):
                continue
            clamped = max(1, min(total_lines, val))
            if clamped > last:
                cleaned.append(clamped)
                last = clamped
    if cleaned:
        if cleaned[-1] < total_lines:
            cleaned.append(total_lines)
        return cleaned
    return list(range(1, total_lines + 1))


def sanitize_board_action(raw: Any, lines: list[str], mode: str) -> dict[str, Any]:
    """Normalize BoardAction and revealPlan for incremental reveal across all modes."""
    total = len(lines)
    src = raw if isinstance(raw, dict) else {}
    src_lines = as_str_list(src.get("lines"), max_items=12)
    effective_lines = lines or src_lines

    try:
        reveal_index = int(src.get("revealIndex", 0))
    except (TypeError, ValueError):
        reveal_index = 0
    reveal_index = max(0, min(len(effective_lines), reveal_index))
    if reveal_index == 0 and effective_lines:
        reveal_index = 1 if mode in {"explain", "transition"} else len(effective_lines)

    return {
        "lines": effective_lines,
        "revealIndex": reveal_index,
        "revealPlan": sanitize_reveal_plan(src.get("revealPlan"), len(effective_lines), mode),
        "highlightLineIndexes": _sanitize_index_list(src.get("highlightLineIndexes"), len(effective_lines)),
        "emphasisTerms": as_str_list(src.get("emphasisTerms"), max_items=8),
        "strikeLineIndexes": _sanitize_index_list(src.get("strikeLineIndexes"), len(effective_lines)),
    }


def guardian_validate(
    turn: dict[str, Any],
    subject_category: str,
    is_remote: bool,
    context: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Enforce output invariants, <think> stripping, anti-leakage, contradiction & evidence gates."""
    validated: dict[str, Any] = dict(turn)
    evidence = as_str_list(validated.get("evidence"), max_items=16)

    raw_speech = str(validated.get("speech") or "")
    speech, had_think = strip_think_tags(raw_speech)
    if had_think:
        append_unique_tag(evidence, "guardian:stripped-think")

    raw_board = as_str_list(validated.get("boardLines"), max_items=8)
    cleaned_board: list[str] = []
    for line in raw_board:
        cleaned_line, _ = strip_think_tags(line)
        if cleaned_line:
            cleaned_board.append(cleaned_line)

    confidence = coerce_confidence(validated.get("confidence", 0.85))
    next_action = validated.get("nextAction")
    next_action = next_action if next_action in {"listen", "advance", "hold"} else "advance"
    accepted = coerce_bool(validated.get("accepted"), default=(next_action == "advance"))
    replaced = coerce_bool(validated.get("replaced"), default=False)
    mastery_deltas = _sanitize_mastery_deltas(validated.get("masteryDeltas"))
    partial_hits = as_str_list(validated.get("partialHits"), max_items=8)
    missing_concepts = as_str_list(validated.get("missingConcepts"), max_items=8)

    ctx = context or {}
    mode = str(validated.get("mode") or "").strip().lower()
    if mode not in TURN_MODES:
        mode = resolve_turn_mode(ctx) if ctx else "ask"

    if not speech:
        speech = "我们先把这一小步的前提条件拆清楚，你先说说它的输入和目标分别是什么？"
        next_action = "listen"
        accepted = False
        confidence = 0.0
        replaced = True
        append_unique_tag(evidence, "guardian:empty-speech")

    # Contradiction gate: oral rejection paired with accepted=True
    norm_speech = _normalize_match_text(speech)
    has_neg_cue = any(cue in norm_speech for cue in _NEGATIVE_FEEDBACK_CUES)
    has_aff_override = any(cue in norm_speech for cue in _AFFIRMATIVE_OVERRIDE_CUES)
    if accepted and has_neg_cue and not has_aff_override:
        accepted = False
        next_action = "listen"
        replaced = True
        mastery_deltas = [d for d in mastery_deltas if d.get("state") != "mastered"]
        append_unique_tag(evidence, "guardian:contradiction-fixed")

    # Non-grading modes (explain / transition / recap) must never grade or advance blindly.
    if mode != "ask":
        if accepted:
            accepted = False
            append_unique_tag(evidence, f"guardian:mode-{mode}-no-grading")
        mastery_deltas = [d for d in mastery_deltas if d.get("state") != "mastered"]
        if mode == "recap":
            next_action = "hold"
        elif next_action != "listen":
            next_action = "listen"
        if mode == "explain" and len(speech) > EXPLAIN_SPEECH_MAX_CHARS + 20:
            speech = speech[: EXPLAIN_SPEECH_MAX_CHARS + 17].rstrip() + "。"
            append_unique_tag(evidence, "guardian:clamped-explain-length")

    # Anti-leakage gate when context is available
    ctx_expected = as_str_list(ctx.get("expected_keywords"), max_items=16)
    ctx_answer = str(ctx.get("student_answer") or "")
    try:
        attempt_count = max(1, int(ctx.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1
    r_stage = str(validated.get("rStage") or resolve_r_stage(ctx, accepted=accepted))
    intent = detect_classroom_intent(ctx_answer, ctx_expected) if ctx_answer else "substantive"
    is_skip = intent == "skip" or "meta-intent:skip" in evidence

    if ctx and mode == "ask" and accepted and (
        not ctx_answer.strip() or intent in {"identity", "repeat", "confusion", "skip"}
    ):
        accepted = False
        next_action = "advance" if is_skip else "listen"
        replaced = True
        mastery_deltas = [d for d in mastery_deltas if d.get("state") != "mastered"]
        append_unique_tag(evidence, "guardian:blocked-non-substantive-pass")

    state_decision = ctx.get("_state_decision") if isinstance(ctx, dict) else None
    is_valve_unlock = isinstance(state_decision, dict) and state_decision.get("valveStage") == "scaffolded_pass_unlock"

    if ctx and not accepted and not is_valve_unlock and is_speech_leaking_answer(
        speech,
        ctx_expected,
        student_answer=ctx_answer,
        attempt_count=attempt_count,
        r_stage=r_stage,
        intent=intent,
        question=str(ctx.get("question") or ""),
        prior_hits=as_str_list(ctx.get("recent_partial_hits") or ctx.get("recentPartialHits"), max_items=16),
    ):
        if not partial_hits and ctx_expected:
            partial_hits = evaluate_keywords_detailed(ctx_answer, ctx_expected)["positive"]
        speech = _rewrite_anti_leakage_speech(ctx, partial_hits)
        meaningful_ctx = filter_meaningful_keywords(ctx_expected)
        already_hit = _normalized_answer_hits(ctx_answer, meaningful_ctx)
        unhit_low = [kw.lower() for kw in meaningful_ctx if kw.lower() not in already_hit]
        cleaned_board = [
            line for line in cleaned_board
            if not any(m in line for m in _GIVEAWAY_MARKERS)
            and sum(1 for kw in unhit_low if kw in line.lower()) < 2
        ]
        if not cleaned_board:
            course_name = str(ctx.get("course_name") or "当前课程").strip() or "当前课程"
            cleaned_board = [f"{course_name} · 启发式引导", "先理清前提条件，再推核心机制"]
        next_action = "listen"
        accepted = False
        replaced = True
        mastery_deltas = [d for d in mastery_deltas if d.get("state") != "mastered"]
        confidence = min(confidence, 0.78)
        append_unique_tag(evidence, "guardian:anti-leakage-rewritten")

    # Prevent unaccepted advancement unless R7 wrap-up or explicit skip
    if not accepted and next_action == "advance" and r_stage != "R7" and not is_skip:
        next_action = "listen"
        append_unique_tag(evidence, "guardian:blocked-unaccepted-advance")

    if len(speech) > 240:
        speech = speech[:236].rstrip() + "。"
        append_unique_tag(evidence, "guardian:clamped-speech-length")

    if isinstance(state_decision, dict) and mode == "ask":
        append_unique_tag(evidence, f"state-machine:{state_decision.get('valveStage') or 'locked'}")
        confidence = max(confidence, coerce_confidence(state_decision.get("confidence", 0.85)))

    if is_remote:
        meaningful = [item for item in evidence if not item.startswith("guardian:")]
        if subject_category in STRICT_CATEGORIES and not meaningful:
            confidence = min(confidence, 0.5)
            append_unique_tag(evidence, "guardian:missing-evidence")
        elif ctx and meaningful and (accepted or subject_category in STRICT_CATEGORIES) and not _is_evidence_grounded(evidence, ctx):
            confidence = min(confidence, 0.45)
            append_unique_tag(evidence, "guardian:ungrounded-evidence")

    # Low-confidence permission gate: never pass accepted=True or .mastered when confidence < 0.55
    if confidence < 0.55:
        if accepted:
            accepted = False
            append_unique_tag(evidence, "guardian:blocked-low-confidence")
        if next_action == "advance":
            next_action = "listen"
        filtered_deltas = [d for d in mastery_deltas if d.get("state") != "mastered"]
        if len(filtered_deltas) != len(mastery_deltas):
            mastery_deltas = filtered_deltas
            append_unique_tag(evidence, "guardian:blocked-unverified-mastery")

    # Deterministic Tier-2 state machine lock when Judge verdict drove the turn
    if isinstance(state_decision, dict) and mode == "ask":
        accepted = bool(state_decision.get("accepted", accepted))
        next_action = str(state_decision.get("nextAction") or next_action)
        partial_hits = as_str_list(state_decision.get("partialHits"), max_items=12)
        missing_concepts = as_str_list(state_decision.get("missingConcepts"), max_items=12)
        mastery_deltas = _sanitize_mastery_deltas(state_decision.get("masteryDeltas"))
        r_stage = str(state_decision.get("rStage") or r_stage)
        validated["errorType"] = str(state_decision.get("errorType") or validated.get("errorType") or "none")
        validated["scaffoldLevel"] = int(state_decision.get("scaffoldLevel") or 0)
        validated["scaffoldedPass"] = bool(state_decision.get("scaffoldedPass", False))
        validated["correctionDelta"] = int(state_decision.get("correctionDelta") or 0)
        validated["dueReviewHours"] = int(state_decision.get("dueReviewHours") or 0)
        validated["valveStage"] = str(state_decision.get("valveStage") or "")
        validated["r6Attribution"] = str(state_decision.get("r6Attribution") or "none")
        validated["judgeMeta"] = {
            "answerQuality": state_decision.get("answerQuality", ""),
            "metaIntent": state_decision.get("metaIntent", "none"),
            "misconceptions": state_decision.get("misconceptions", []),
            "confidence": state_decision.get("confidence", confidence),
        }

    raw_anchor = str(validated.get("boardAnchor") or "").strip()
    if not raw_anchor:
        raw_anchor = str(ctx.get("question") or "").strip() or (cleaned_board[0] if cleaned_board else "聚焦核心因果链")
    validated["boardAnchor"] = _clip(raw_anchor, 28)

    validated["speech"] = speech
    validated["boardLines"] = cleaned_board
    validated["boardAction"] = sanitize_board_action(validated.get("boardAction"), cleaned_board, mode)
    validated["revealPlan"] = sanitize_reveal_plan(
        validated.get("revealPlan") or validated["boardAction"].get("revealPlan"),
        len(validated["boardAction"]["lines"]),
        mode,
    )
    validated["mode"] = mode
    validated["expectedConcepts"] = as_str_list(validated.get("expectedConcepts"), max_items=12)
    validated["partialHits"] = partial_hits
    validated["missingConcepts"] = missing_concepts
    validated["errorType"] = str(validated.get("errorType") or ("none" if accepted else "partial"))
    validated["errorGeneLabels"] = build_error_gene_labels(
        context=ctx,
        error_type=validated["errorType"],
        existing=validated.get("errorGeneLabels"),
    )
    try:
        validated["scaffoldLevel"] = max(0, min(4, int(validated.get("scaffoldLevel") or (0 if accepted else 1))))
    except (TypeError, ValueError):
        validated["scaffoldLevel"] = 0 if accepted else 1
    validated["rStage"] = r_stage if r_stage in R_STAGE_DIRECTIVES else "R3"
    validated["masteryDeltas"] = mastery_deltas
    validated["confidence"] = round(confidence, 3)
    validated["evidence"] = evidence
    validated["accepted"] = accepted
    validated["nextAction"] = next_action
    validated["replaced"] = replaced
    return validated


def _clip(text: str, limit: int) -> str:
    clean = " ".join(text.split())
    if len(clean) <= limit:
        return clean
    return clean[: max(1, limit - 1)].rstrip() + "…"


def _strip_trailing_punct(text: str) -> str:
    """Drop trailing punctuation/ellipsis so composed sentences never double up (？？ / 。。)."""
    return str(text or "").rstrip("？?。.！!；;，,、… \t")


PLAN_SPOKEN_MAX_CHARS = 60

_MARKDOWN_MARKERS = ("#", "*", "`", "_", "[", "]", "|", ">", "~", "\n", "\t")
_FORMULA_MARKERS = ("=", "^", "\\", "{", "}", "<", ">", "→", "->", "±", "∑", "√")


def is_speech_friendly(text: str, max_chars: int = PLAN_SPOKEN_MAX_CHARS) -> bool:
    """Spoken-text gate: short, plain Mandarin, no Markdown or bare formula markup."""
    clean = " ".join(str(text or "").split())
    if not clean or len(clean) > max_chars:
        return False
    if any(marker in clean for marker in _MARKDOWN_MARKERS):
        return False
    if any(marker in clean for marker in _FORMULA_MARKERS):
        return False
    if "http://" in clean or "https://" in clean:
        return False
    # Reject isolated latin/code tokens like f'(x)=0, f'(x) or redis-cli --stat
    if re.search(r"[A-Za-z_]{1,}'?\([^)]*\)", clean):
        return False
    if re.search(r"\b(v?\d+\.\d+\.\d+|\w+::\w+)\b", clean):
        return False
    return True


def make_speech_friendly(text: str, fallback: str, max_chars: int = PLAN_SPOKEN_MAX_CHARS) -> str:
    """Return a spoken-safe version, guaranteeing is_speech_friendly(result, max_chars)."""
    candidate = " ".join(str(text or "").split())
    if is_speech_friendly(candidate, max_chars):
        return candidate
    sanitized = re.sub(r"https?://\S+", "", candidate)
    sanitized = re.sub(r"[A-Za-z_]{1,}'?\([^)]*\)(?:\s*=\s*[A-Za-z0-9_.-]+)?", "", sanitized)
    sanitized = re.sub(r"\b(v?\d+\.\d+\.\d+|\w+::\w+)\b", "", sanitized)
    for marker in _MARKDOWN_MARKERS + _FORMULA_MARKERS:
        sanitized = sanitized.replace(marker, "")
    sanitized = " ".join(sanitized.split()).lstrip("的 ")
    if is_speech_friendly(sanitized, max_chars):
        return sanitized
    fb = " ".join(str(fallback or "").split())[:max_chars]
    if is_speech_friendly(fb, max_chars):
        return fb
    return "这一节先把核心机制讲透，再追问前提条件。"[:max_chars]


def build_recap_payload(payload: dict[str, Any]) -> dict[str, str]:
    """R7 wrap-up parts: three-sentence summary + next-class hook + tonight self-test question."""
    course_name = str(payload.get("course_name") or "当前课程").strip() or "当前课程"
    subject_category = str(payload.get("subject_category") or "").strip()
    pack = get_policy_pack(subject_category)
    section_title = _strip_trailing_punct(_clip(str(payload.get("section_title") or ""), 18))
    upcoming = _strip_trailing_punct(_clip(str(payload.get("next_section_title") or ""), 18))
    question = _strip_trailing_punct(_clip(str(payload.get("question") or ""), 24))
    focus_head = pack["focus"].split("、")[0]
    error_head = _strip_trailing_punct(_clip(pack["error_focus"].split("、")[0], 20))

    main_line = f"核心落在「{focus_head}」这条因果链上" if not section_title else f"「{section_title}」的关键是{focus_head}"
    weak_line = f"常见卡点是{error_head}"
    hook = f"下次课我们接着看{upcoming}" if upcoming else f"下次课我们把{question or course_name}迁移到新场景"
    self_test_core = question or f"{focus_head}成立的前提是什么"
    self_test = f"今晚你可以自问：{self_test_core}？"

    speech = f"这节课我们收三句：第一，{main_line}；第二，{weak_line}；第三，{hook}。{self_test}"
    return {
        "speech": _clip(speech, 236),
        "mainLine": main_line,
        "weakLine": weak_line,
        "nextClassHook": hook,
        "selfTestQuestion": self_test,
    }


def build_board_action(
    lines: list[str],
    mode: str,
    *,
    reveal_index: int | None = None,
    highlight: list[int] | None = None,
    emphasis: list[str] | None = None,
    strike: list[int] | None = None,
) -> dict[str, Any]:
    total = len(lines)
    if reveal_index is None:
        reveal_index = 1 if mode in {"explain", "transition"} and total else total
    return sanitize_board_action(
        {
            "lines": lines,
            "revealIndex": reveal_index,
            "highlightLineIndexes": highlight or [],
            "emphasisTerms": emphasis or [],
            "strikeLineIndexes": strike or [],
        },
        lines,
        mode,
    )


def scripted_mode_turn(payload: dict[str, Any], mode: str) -> dict[str, Any]:
    """Deterministic non-grading turn for explain / transition / recap (never grades, never advances)."""
    course_name = str(payload.get("course_name") or "当前课程").strip() or "当前课程"
    subject_category = str(payload.get("subject_category") or "").strip()
    pack = get_policy_pack(subject_category)
    question = str(payload.get("question") or "").strip()
    explain_seed = str(payload.get("explain_seed") or "").strip()
    material_excerpt = str(payload.get("material_excerpt") or "").strip()
    section_title = str(payload.get("section_title") or payload.get("phase") or "").strip()
    upcoming = str(payload.get("next_section_title") or "").strip()
    expected = as_str_list(payload.get("expected_keywords"), max_items=16)
    visual_lines = as_str_list(payload.get("visual_lines") or payload.get("boardLines"), max_items=8)
    focus_head = pack["focus"].split("、")[0]

    grounding = explain_seed or material_excerpt or section_title or question or focus_head
    anchor = f"anchor:material({_clip(grounding, 40)})"

    if mode == "explain":
        topic = section_title or _clip(grounding, 24) or focus_head
        lead = f"我们先看「{topic}」这一步。"
        body = _clip(f"{pack['focus'].split('、')[0]}决定了它成不成立，" if not explain_seed else explain_seed, 62)
        speech = f"{lead}{body} 下课之前你先说说，它的前提条件是什么？"
        lines = [
            f"📌 本节：{topic}",
            f"考察维度：{pack['board_style']}",
            f"先讲一句：{body}",
            "✍️ 待你补全：触发前提 = ？",
        ]
        board_action = build_board_action(
            lines, mode, reveal_index=3, highlight=[1], emphasis=[focus_head]
        )
        next_action = "listen"
        r_stage = "R2"
        evidence = [anchor, "mode:explain", "scripted-mode-turn"]
    elif mode == "transition":
        previous = _clip(section_title, 20) or "这一步"
        following = _clip(upcoming, 24) or _clip(question, 32) or "下一步"
        speech = f"好，{previous}这一层的因果链先收住。接下来我们看{following}，先猜它会往哪个方向变？"
        lines = [
            f"✅ 已收束：{previous}",
            f"➡️ 接着看：{following}",
            f"新考点：{focus_head}",
        ]
        board_action = build_board_action(
            lines, mode, reveal_index=2, highlight=[2], emphasis=[focus_head]
        )
        next_action = "listen"
        r_stage = "R2"
        evidence = [anchor, "mode:transition", "scripted-mode-turn"]
    else:  # recap (R7): 三句主线收束 + 下次课钩子 + 今晚自测小问题
        recap = build_recap_payload(payload)
        speech = recap["speech"]
        lines = [
            f"🧾 R7 收尾 · {course_name}",
            f"① {recap['mainLine']}",
            f"② {recap['weakLine']}",
            f"③ {recap['nextClassHook']}",
            f"🌙 {recap['selfTestQuestion']}",
        ]
        board_action = build_board_action(lines, mode, reveal_index=len(lines))
        next_action = "hold"
        r_stage = "R7"
        evidence = [anchor, "mode:recap", "scripted-mode-turn", "recap:hook+selftest"]

    return {
        "speech": _clip(speech, EXPLAIN_SPEECH_MAX_CHARS + 60),
        "boardLines": board_action["lines"],
        "boardAction": board_action,
        "revealPlan": board_action["revealPlan"],
        "nextAction": next_action,
        "mode": mode,
        "expectedConcepts": expected,
        "partialHits": [],
        "missingConcepts": [],
        "errorType": "none",
        "errorGeneLabels": build_error_gene_labels(context=payload, error_type="none"),
        "scaffoldLevel": 0,
        "rStage": r_stage,
        "masteryDeltas": [],
        "confidence": 0.9,
        "evidence": evidence,
        "accepted": False,
        "replaced": False,
    }


def _apply_error_gene_intervention(
    *,
    speech: str,
    board: list[str],
    evidence: list[str],
    recurring_genes: list[dict[str, Any]],
    accepted: bool,
    partial_hits: list[str] | None = None,
) -> tuple[str, list[str]]:
    """Inject recurring misconception warning and counterexample check when count >= 2."""
    if not recurring_genes:
        return speech, board
    top = recurring_genes[0]
    append_unique_tag(evidence, f"error-gene:{top['key']}:{top['count']}")
    append_unique_tag(evidence, "error-gene:counterexample-check")

    warn_line = f"⚠️ 错因预警：{top['label']}（{top['count']}次 · 用反例验证）"
    updated_board = list(board)
    if warn_line not in updated_board:
        if len(updated_board) >= 6:
            updated_board[-1] = warn_line
        else:
            updated_board.append(warn_line)

    if accepted:
        note = f"顺便提醒：你之前在「{top['label']}」出现过{top['count']}次，往下推也用反例复核一下。"
        combined = f"{_strip_trailing_punct(speech)}。{note}"
        return _clip(combined, 236), updated_board

    if partial_hits:
        hit_text = "、".join(partial_hits[:2])
        updated_speech = (
            f"你先抓住了「{hit_text}」这一半。"
            f"但注意你在「{top['label']}」已经踩过{top['count']}次坑（{top['pitfall']}），{top['counterexample']}"
        )
    else:
        updated_speech = (
            f"先踩个刹车：你在「{top['label']}」已经复发{top['count']}次（{top['pitfall']}）。"
            f"{top['counterexample']}"
        )
    return _clip(updated_speech, 236), updated_board


def build_low_confidence_degraded_turn(
    payload: dict[str, Any],
    guarded: dict[str, Any],
) -> dict[str, Any]:
    """Build a safe, grounded clarifying Socratic follow-up instead of leaking low-confidence turns."""
    course_name = str(payload.get("course_name") or "当前课程").strip() or "当前课程"
    subject_category = str(payload.get("subject_category") or "").strip()
    pack = get_policy_pack(subject_category)
    expected = as_str_list(payload.get("expected_keywords"), max_items=16)
    question = str(payload.get("question") or "").strip()
    student_answer = str(payload.get("student_answer") or "").strip()

    ev_eval = evaluate_keywords_detailed(student_answer, expected) if expected else {"positive": [], "missing": []}
    partial = list(ev_eval["positive"])
    missing = list(ev_eval["missing"])

    if partial:
        hit_text = "、".join(partial[:2])
        speech = (
            f"你的回答里已经点出了「{hit_text}」，方向不错。"
            f"为了确认真的吃透，结合「{pack['focus'].split('、')[0]}」，能再把依据和漏掉的环节补全吗？"
        )
    elif question:
        speech = (
            f"我先帮我们收窄一下焦点：{question[:56]}。"
            f"先别猜结论，试着围绕「{pack['focus'].split('、')[0]}」说清前提和原因？"
        )
    else:
        speech = f"这一步我们需要更稳的依据：先围绕「{pack['focus'].split('、')[0]}」用一句话讲清前提条件？"

    evidence = list(guarded.get("evidence") or [])
    append_unique_tag(evidence, "guardian:low-confidence-fallback")
    if question:
        append_unique_tag(evidence, f"anchor:question({question[:24]})")
    elif expected:
        append_unique_tag(evidence, f"anchor:rubric({','.join(expected[:2])})")

    board = [f"{course_name} · 严谨复核追问", f"核查焦点：{pack['board_style']}"]
    recurring_genes = extract_recurring_error_genes(payload)
    speech, board = _apply_error_gene_intervention(
        speech=speech,
        board=board,
        evidence=evidence,
        recurring_genes=recurring_genes,
        accepted=False,
        partial_hits=partial,
    )
    board_action = build_board_action(
        board,
        "ask",
        highlight=[len(board) - 1] if recurring_genes else [],
        emphasis=[pack["focus"].split("、")[0]],
    )
    return {
        "speech": speech[:240],
        "boardLines": board_action["lines"],
        "boardAction": board_action,
        "revealPlan": board_action["revealPlan"],
        "nextAction": "listen",
        "mode": "ask",
        "expectedConcepts": expected,
        "partialHits": partial,
        "missingConcepts": missing,
        "errorType": "partial" if partial else "missing_premise",
        "errorGeneLabels": build_error_gene_labels(
            context=payload,
            error_type="partial" if partial else "missing_premise",
        ),
        "scaffoldLevel": max(1, int(guarded.get("scaffoldLevel") or 1)),
        "rStage": "R4",
        "masteryDeltas": [],
        "confidence": 0.68,
        "evidence": evidence[:16],
        "accepted": False,
        "replaced": True,
    }


def scripted_turn_decide(payload: dict[str, Any]) -> dict[str, Any]:
    """Deterministic coverage-aware Socratic fallback scorer with R4 partial-hit probing."""
    answer = str(payload.get("student_answer") or "").strip()
    expected = as_str_list(payload.get("expected_keywords"), max_items=16)
    question = str(payload.get("question") or "").strip()
    course_name = str(payload.get("course_name") or "当前课程").strip() or "当前课程"
    subject_category = str(payload.get("subject_category") or "").strip()
    node_id = str(payload.get("node_id") or "").strip()
    pack = get_policy_pack(subject_category)
    mode = resolve_turn_mode(payload)
    explicit_mode = str(payload.get("mode") or "").strip().lower() in TURN_MODES

    if explicit_mode and mode != "ask":
        return scripted_mode_turn(payload, mode)

    try:
        attempt_count = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1

    prior_hits = normalize_prior_hits(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        expected,
    )
    recurring_genes = extract_recurring_error_genes(payload)
    eval_res = evaluate_keywords_detailed(answer, expected, prior_hits)
    accepted = bool(eval_res["accepted"])
    matched: list[str] = list(eval_res["positive"]) + list(eval_res.get("carried") or [])
    negated: list[str] = list(eval_res["negated"])
    missing: list[str] = list(eval_res["missing"])
    meaningful_expected: list[str] = list(eval_res["meaningful_expected"])

    intent = detect_classroom_intent(answer, expected)
    if intent != "substantive":
        r_stage = resolve_r_stage(payload, is_partial=False, accepted=False)
        intent_board = [f"{course_name} · 降维引导", f"思路抓手：{pack['board_style']}"]
        if intent == "identity":
            speech = f"我是你的 1 对 1「同桌老师」，正在陪你学《{course_name}》。刚才这题我们先用大白话聊聊？"
            next_action, ev = "listen", ["meta-intent:identity"]
            deltas: list[dict[str, str]] = []
        elif intent == "repeat":
            speech = f"好，我放慢重说一遍问题：{question[:90] or '请梳理刚才的因果链'}"
            next_action, ev = "listen", ["meta-intent:repeat"]
            deltas = []
        elif intent == "skip":
            focus_tag = pack["focus"].split("、")[0]
            speech = f"好，先把这道题关于「{focus_tag}」的卡点记入待复习队列，我们继续往下看。"
            next_action, ev = "advance", ["meta-intent:skip"]
            deltas = [{"nodeID": node_id, "state": "needsReview"}] if node_id else []
        else:
            speech = (
                f"没关系，这个点本来就容易绕。我们{pack['analogy_hint']}，"
                "先别管完整答案，你试着用自己的话讲前半句的前提条件？"
            )
            next_action, ev = "listen", ["scaffold:analogy"]
            if negated:
                append_unique_tag(ev, f"negated:{','.join(negated[:2])}")
            if recurring_genes:
                speech, intent_board = _apply_error_gene_intervention(
                    speech=speech,
                    board=intent_board,
                    evidence=ev,
                    recurring_genes=recurring_genes,
                    accepted=False,
                    partial_hits=matched,
                )
            deltas = []
        intent_board_action = build_board_action(
            intent_board,
            "ask",
            highlight=[len(intent_board) - 1] if intent == "confusion" and recurring_genes else [],
            emphasis=[pack["focus"].split("、")[0]],
        )
        return {
            "speech": speech,
            "boardLines": intent_board_action["lines"],
            "boardAction": intent_board_action,
            "revealPlan": intent_board_action["revealPlan"],
            "nextAction": next_action,
            "mode": "ask",
            "expectedConcepts": expected,
            "partialHits": matched,
            "missingConcepts": missing,
            "errorType": "confusion",
            "errorGeneLabels": build_error_gene_labels(context=payload, error_type="confusion"),
            "scaffoldLevel": 1,
            "rStage": r_stage,
            "masteryDeltas": deltas,
            "confidence": 0.91,
            "evidence": ev,
            "accepted": False,
            "replaced": False,
        }

    if accepted:
        hit_text = "、".join(matched) if matched else "核心因果链"
        speech = f"抓得很准！你完整点出了「{hit_text}」，把前因后果扣住了。顺着这一步，我们继续往下推。"
        board = [f"{course_name} · 因果核对通过", f"命中要点：{hit_text}"]
        evidence = [f"rule-match:{hit_text}"]
        confidence = 0.94
        next_action = "advance"
        r_stage = resolve_r_stage(payload, accepted=True)
        error_type = "none"
        scaffold_level = 0
        deltas = [{"nodeID": node_id, "state": "mastered" if attempt_count == 1 else "learning"}] if node_id else []
    elif matched and missing:
        # R4: partial hit triggers targeted follow-up on the missing half without leaking it!
        hit_text = "、".join(matched[:2])
        r_stage = "R4"
        error_type = "partial"
        confidence = 0.89
        next_action = "listen"
        evidence = [
            "r4-partial-follow-up",
            f"partial-hit:{','.join(matched[:3])}",
            f"missing-count:{len(missing)}",
        ]
        if attempt_count == 1:
            scaffold_level = 1
            speech = (
                f"你已经抓住了「{hit_text}」这一半，方向很准！"
                f"顺着这步再追一层：结合「{pack['focus'].split('、')[0]}」，还有哪半层前提或代价没补全？"
            )
            board = [f"{course_name} · R4 顺势追问", f"✓ 已点出：{hit_text}", f"? 待补全：{len(missing)} 项关键推演"]
        elif attempt_count == 2:
            scaffold_level = 2
            speech = (
                f"保留你答对的「{hit_text}」这部分。"
                f"我再给你搭个台阶：{pack['analogy_hint']}，剩下的那半句因果条件会怎么变化？"
            )
            board = [f"{course_name} · R4 二阶脚手架", f"✓ 已锁定：{hit_text}", f"思考维度：{pack['focus'].split('、')[0]}"]
            append_unique_tag(evidence, "scaffold:attempt-2")
        else:
            scaffold_level = 3
            speech = (
                f"我们基于你已答出的「{hit_text}」做一步二选一验证："
                "你觉得漏掉的那半层限制，是为了避免极端边界出错，还是单纯为了省事？选一个并说说理由。"
            )
            board = [f"{course_name} · R4 高阶验证", f"✓ 已知：{hit_text}", "验证：补全缺失边界的因果理由"]
            append_unique_tag(evidence, "scaffold:attempt-3-verify")
        deltas = [{"nodeID": node_id, "state": "learning"}] if node_id else []
    elif attempt_count == 1:
        r_stage = resolve_r_stage(payload, accepted=False)
        scaffold_level = 1
        next_action = "listen"
        confidence = 0.88
        deltas = []
        if negated:
            rev = "、".join(negated[:2])
            error_type = "reversed_causality"
            speech = (
                f"慢一点，你刚提到了「{rev}」，但因果方向或理解似乎反了——它恰恰是这里的触发关键。"
                "结合前提条件再顺一遍看看？"
            )
            board = [f"{course_name} · 因果反转纠偏", f"需厘清节点：{rev}"]
            evidence = [f"negated:{rev}", f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
        else:
            error_type = "missing_premise"
            speech = (
                f"思路还在外围打转，最核心的「{pack['focus'].split('、')[0]}」还没点出来。"
                "你试着把触发前提和最终结果连成一句话再说一遍？"
            )
            board = [f"{course_name} · 引导追问", f"考察维度：{pack['board_style']}"]
            if question:
                board.append(f"原题：{question[:36]}")
            evidence = [f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
    elif attempt_count == 2:
        r_stage = "R4"
        scaffold_level = 2
        next_action = "listen"
        confidence = 0.88
        deltas = []
        enable_safety_valve = coerce_bool(
            payload.get("enable_safety_valve") or payload.get("three_tier"),
            default=False,
        )
        if enable_safety_valve:
            focus_head = pack["focus"].split("、")[0]
            error_type = "reversed_causality" if negated else "missing_premise"
            speech = (
                f"连续卡壳 2 轮，我们降维做一道二选一辨析：关于「{focus_head}」，"
                "A) 并发交错时直接覆盖会丢状态；B) 顺序颠倒完全无影响。你选哪个？顺便挑出错误选项错在哪。"
            )
            board = [
                f"{course_name} · 2轮安全阀降级（二选一辨析）",
                f"A) 并发时序/状态有副作用  vs  B) 顺序无影响",
            ]
            evidence = ["scaffold:attempt-2", "state-machine:binary_choice_or_spot_error", f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
            if negated:
                append_unique_tag(evidence, f"negated:{','.join(negated[:2])}")
        elif negated:
            rev = "、".join(negated[:2])
            error_type = "reversed_causality"
            speech = (
                f"我给你拉正一下方向：「{rev}」在这里不是被排除在外，而是决定后续机制的关键链条。"
                "围绕它的前置触发条件再重说一遍？"
            )
            evidence = ["scaffold:attempt-2", f"negated:{rev}", f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
            board = [f"{course_name} · 二阶类比引导", f"切入点：{pack['board_style']}"]
        else:
            error_type = "missing_premise"
            speech = (
                f"我给你搭个台阶：{pack['analogy_hint']}。"
                f"带着这个画面去想「{pack['focus'].split('、')[0]}」，再用自己的话串一遍试试？"
            )
            evidence = ["scaffold:attempt-2", f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
            board = [f"{course_name} · 二阶类比引导", f"切入点：{pack['board_style']}"]
    else:
        enable_safety_valve = coerce_bool(
            payload.get("enable_safety_valve") or payload.get("three_tier"),
            default=False,
        )
        if enable_safety_valve:
            # Hardcoded 3-round anti-loop unlock (scaffolded_pass) -> 2-sentence derivation + 24h R1 queue
            r_stage = "R6"
            scaffold_level = 3
            accepted = True
            next_action = "advance"
            confidence = 0.85
            error_type = "reversed_causality" if negated else "missing_premise"
            key_summary = "、".join(meaningful_expected[:3]) or pack["focus"].split("、")[0]
            speech = (
                f"连续卡壳3轮触发防死循环解锁：核心逻辑是抓住「{key_summary}」，"
                "先保证因果顺序和边界条件成立。已记入辅助过关（scaffolded_pass），24小时后进R1清旧账，我们先往下推进。"
            )
            board = [
                f"{course_name} · 3轮安全阀解锁 (scaffolded_pass)",
                f"核心推导：{key_summary}",
                "已写入 Error Gene，24小时后 R1 自动回炉",
            ]
            evidence = [
                "scaffold:attempt-3-unlock",
                "state-machine:scaffolded_pass_unlock",
                f"rule-miss:expected({','.join(meaningful_expected[:3])})",
            ]
            if negated:
                append_unique_tag(evidence, f"negated:{','.join(negated[:2])}")
            deltas = [{"nodeID": node_id, "state": "needsReview"}] if node_id else []
        else:
            # attempt_count >= 3 legacy behavior: DO NOT reveal full answer or force advance
            r_stage = "R4"
            scaffold_level = 3
            next_action = "listen"
            confidence = 0.86
            error_type = "reversed_causality" if negated else "missing_premise"
            focus_head = pack["focus"].split("、")[0]
            speech = (
                f"这题卡住很正常，我们把它拆成最小一步验证：先只判断「{focus_head}」这个前提成立时，"
                "系统/结论是立刻生效，还是必须避开某个副作用？说说你的判断和一句话理由。"
            )
            board = [
                f"{course_name} · 高阶脚手架验证 (第{attempt_count}轮)",
                f"最小验证步：判断「{focus_head}」的因果后果",
            ]
            evidence = ["scaffold:attempt-3-verify", f"rule-miss:expected({','.join(meaningful_expected[:3])})"]
            if negated:
                append_unique_tag(evidence, f"negated:{','.join(negated[:2])}")
            deltas = [{"nodeID": node_id, "state": "needsReview"}] if node_id else []

    if recurring_genes:
        speech, board = _apply_error_gene_intervention(
            speech=speech,
            board=board,
            evidence=evidence,
            recurring_genes=recurring_genes,
            accepted=accepted,
            partial_hits=matched if (matched and missing) else None,
        )

    board_action = build_board_action(
        board,
        "ask",
        highlight=[len(board) - 1] if recurring_genes else [],
        emphasis=matched[:3] + missing[:2],
    )
    scaffolded_pass = "state-machine:scaffolded_pass_unlock" in evidence
    had_prior_struggle = (
        attempt_count >= 2
        or bool(prior_hits)
        or bool(payload.get("due_wrong_question_id"))
        or coerce_bool(payload.get("had_prior_misconception"), default=False)
    )
    correction_delta = 1 if (accepted and not scaffolded_pass and had_prior_struggle) else 0
    r6_attr = (
        "scaffolded_pass"
        if scaffolded_pass
        else ("independent" if (accepted and attempt_count == 1 and not prior_hits) else ("assisted" if accepted else "none"))
    )
    return {
        "speech": speech,
        "boardAnchor": _clip(question or (board[0] if board else "聚焦核心因果链"), 28),
        "boardLines": board_action["lines"],
        "boardAction": board_action,
        "revealPlan": board_action["revealPlan"],
        "nextAction": next_action,
        "mode": "ask",
        "expectedConcepts": expected,
        "partialHits": matched,
        "missingConcepts": missing,
        "errorType": error_type,
        "errorGeneLabels": build_error_gene_labels(context=payload, error_type=error_type),
        "scaffoldLevel": scaffold_level,
        "rStage": r_stage,
        "masteryDeltas": deltas,
        "confidence": confidence,
        "evidence": evidence,
        "accepted": accepted,
        "replaced": False,
        "scaffoldedPass": scaffolded_pass,
        "correctionDelta": correction_delta,
        "dueReviewHours": 24 if scaffolded_pass else 0,
        "r6Attribution": r6_attr,
    }


def _even_sample_indices(total: int, target: int) -> list[int]:
    """Sample `target` indices evenly across [0..total-1], keeping first and last."""
    if total <= 0 or target <= 0:
        return []
    if total <= target:
        return list(range(total))
    if target == 1:
        return [0]
    chosen: list[int] = []
    seen: set[int] = set()
    for i in range(target):
        idx = round(i * (total - 1) / (target - 1))
        if idx not in seen:
            chosen.append(idx)
            seen.add(idx)
    if len(chosen) < target:
        for idx in range(total):
            if idx not in seen:
                chosen.append(idx)
                seen.add(idx)
                if len(chosen) == target:
                    break
        chosen.sort()
    return chosen


_CHAPTER_HEADING_RE = re.compile(
    r"^(?:#{1,6}\s+.+|第[一二三四五六七八九十百千万\d]+[章节部分讲篇回][^\n]{0,48})$",
    re.MULTILINE,
)


def _normalize_plan_sections_input(payload: dict[str, Any]) -> list[dict[str, str]]:
    """Parse optional `sections: [{title, excerpt}]` or auto-chunk >6000 char materials."""
    raw = payload.get("sections")
    out: list[dict[str, str]] = []
    if isinstance(raw, list):
        for item in raw[:64]:
            if isinstance(item, dict):
                title = str(item.get("title") or item.get("heading") or item.get("name") or "").strip()
                excerpt = str(
                    item.get("excerpt") or item.get("content") or item.get("summary") or item.get("text") or ""
                ).strip()
                if title or excerpt:
                    out.append({"title": title or f"章节 {len(out) + 1}", "excerpt": excerpt})
            elif isinstance(item, str) and item.strip():
                out.append({"title": item.strip(), "excerpt": ""})
        if out:
            return out

    material_excerpt = str(payload.get("material_excerpt") or "").strip()
    if len(material_excerpt) <= 6000:
        return []

    matches = list(_CHAPTER_HEADING_RE.finditer(material_excerpt))
    if len(matches) >= 2:
        for idx, match in enumerate(matches[:48]):
            heading = re.sub(r"^[#>\-*\s]+", "", match.group(0)).strip()
            body_start = match.end()
            body_end = matches[idx + 1].start() if idx + 1 < len(matches) else len(material_excerpt)
            body = material_excerpt[body_start:body_end].strip()
            if heading:
                out.append({"title": heading, "excerpt": body})
        if out:
            return out

    chunk_count = 8
    step = max(1, math.ceil(len(material_excerpt) / chunk_count))
    for i in range(chunk_count):
        start = i * step
        if start >= len(material_excerpt):
            break
        chunk = material_excerpt[start: start + step].strip()
        if chunk:
            out.append({"title": f"全书第 {i + 1}/{chunk_count} 段", "excerpt": chunk})
    return out


def _summarize_excerpt_for_budget(text: str, budget: int) -> str:
    clean = re.sub(r"\n{3,}", "\n\n", str(text or "").strip())
    if not clean or budget <= 0:
        return ""
    if len(clean) <= budget:
        return clean
    if budget <= 36:
        return clean[:budget]
    head = max(16, int(budget * 0.6))
    tail = max(10, budget - head - 3)
    return f"{clean[:head].rstrip()} … {clean[-tail:].lstrip()}"


def _build_plan_material_digest(
    payload: dict[str, Any],
    budget_chars: int = 6000,
) -> tuple[list[str], str]:
    """Cover every chapter/section across the full material even when input > 6000 chars."""
    explicit_titles = as_str_list(payload.get("section_titles"), max_items=64)
    sections = _normalize_plan_sections_input(payload)

    combined_titles: list[str] = []
    for title in explicit_titles + [sec["title"] for sec in sections if sec.get("title")]:
        if title and title not in combined_titles:
            combined_titles.append(title)

    sampled_titles = (
        [combined_titles[i] for i in _even_sample_indices(len(combined_titles), 24)]
        if len(combined_titles) > 24
        else combined_titles
    )

    if not sections:
        excerpt = str(payload.get("material_excerpt") or "").strip()[:budget_chars]
        return sampled_titles, excerpt

    chosen_indices = _even_sample_indices(len(sections), 24)
    chosen = [sections[i] for i in chosen_indices]
    header_overhead = sum(len(sec["title"]) + 18 for sec in chosen)
    remaining_budget = max(320, budget_chars - header_overhead)
    per_budget = max(72, remaining_budget // max(1, len(chosen)))

    blocks: list[str] = []
    for pos, orig_idx in enumerate(chosen_indices):
        sec = sections[orig_idx]
        snippet = _summarize_excerpt_for_budget(sec.get("excerpt") or "", per_budget)
        header = f"[第{orig_idx + 1}/{len(sections)}章] {sec['title']}"
        blocks.append(f"{header}\n{snippet}" if snippet else header)

    digest = "\n\n".join(blocks)
    if len(digest) > budget_chars + 400:
        digest = digest[: budget_chars + 390].rstrip() + "…"
    return sampled_titles, digest


def _derive_plan_sections(payload: dict[str, Any], max_steps: int) -> list[str]:
    raw_titles = as_str_list(payload.get("section_titles"), max_items=64)
    sections = _normalize_plan_sections_input(payload)
    for sec in sections:
        title = sec.get("title", "").strip()
        if title and title not in raw_titles:
            raw_titles.append(title)

    if not raw_titles:
        excerpt = str(payload.get("material_excerpt") or "")
        candidates = [seg.strip() for seg in re.split(r"[\n\r]+", excerpt) if seg.strip()]
        raw_titles = []
        for line in candidates:
            cleaned = re.sub(r"^[#>\-*\d.、)\s]+", "", line).strip()
            if 4 <= len(cleaned) <= 60:
                raw_titles.append(cleaned)
    if not raw_titles:
        title = str(payload.get("material_title") or payload.get("course_name") or "").strip()
        raw_titles = [f"{title} · 核心概念" if title else "核心概念"]

    deduped: list[str] = []
    for item in raw_titles:
        if item not in deduped:
            deduped.append(item)
    if len(deduped) <= max_steps:
        return deduped
    indices = _even_sample_indices(len(deduped), max_steps)
    return [deduped[i] for i in indices]


def _build_step_verify_predictions(
    *,
    title: str,
    key_concepts: list[str],
    subject_category: str,
) -> list[str]:
    """Generate 3 concise contrasting causal predictions for native/Web R5 verification sandboxes."""
    c1 = _clip(key_concepts[0] if key_concepts else "前置条件", 14)
    c2 = _clip(key_concepts[1] if len(key_concepts) > 1 else "边界约束", 14)
    topic = make_speech_friendly(_clip(title, 12), "这一步", 12)

    if subject_category == "计算机与编程":
        raw_preds = [
            f"同时满足{c1}与{c2}时，系统状态保持一致且无脏数据",
            f"跳过{c1}只追求直觉快路径，高并发下会出现旧值覆盖",
            f"忽略{c2}代价直接强写，读少写多场景会平白浪费算力",
        ]
    elif subject_category == "理科 · 数理化生":
        raw_preds = [
            f"先确认{c1}成立再检验{c2}，结论在临界区间依然可靠",
            f"只凭{c1}就直接下结论不看{c2}，遇到拐点反例会翻车",
            f"把必要现象当成充分条件反推，忽略前提边界照样失真",
        ]
    elif subject_category == "文科 · 政史地法":
        raw_preds = [
            f"同时满足{c1}与{c2}全部要件时，才依法触发对应后果",
            f"缺少{c1}只看结果表象，看似成立其实构成要件断链",
            f"跳过{c2}例外条款直接套结论，遇到反例情境就会判错",
        ]
    elif subject_category == "音乐与乐理":
        raw_preds = [
            f"保持{c1}并准确区分{c2}，和弦或听感色彩会稳定落位",
            f"只靠感觉忽略{c1}变化，大小调明暗会立刻混淆",
            f"把{c2}半音跨度挪反一格，原本和谐的张力会立刻走偏",
        ]
    elif subject_category == "英语语言":
        raw_preds = [
            f"紧扣{c1}与{c2}逻辑关系，句子真实立场和语义完全闭合",
            f"漏看{c1}只望文生义，会把整句真正态度理解反",
            f"忽略{c2}语境线索直接死译，复杂句主干关系会断掉",
        ]
    else:
        raw_preds = [
            f"先守住{c1}再核对{c2}，关于{topic}的结论稳定成立",
            f"跳过{c1}直接拍板结论，遇到边界反例时会立刻失效",
            f"把{topic}的因果顺序颠倒且忽略{c2}，推演结论必定走偏",
        ]

    fallbacks = (
        "同时满足前提与关键约束时，结论稳定成立",
        "跳过前置条件直接套用结论，遇到反例会失效",
        "颠倒因果方向且忽略边界条件，推演必定走偏",
    )
    preds: list[str] = []
    for raw_p, fb in zip(raw_preds, fallbacks):
        cleaned = make_speech_friendly(raw_p, fb, max_chars=52)
        if cleaned and cleaned not in preds:
            preds.append(cleaned)
    return preds[:3]


def _sanitize_verify_predictions(raw: Any, fallback: list[str]) -> list[str]:
    candidates = as_str_list(raw, max_items=4)
    out: list[str] = []
    for item in candidates:
        cleaned = make_speech_friendly(item, "", max_chars=56)
        if not cleaned:
            cleaned = _clip(item, 56)
        if len(cleaned) >= 4 and cleaned not in out:
            out.append(cleaned)
        if len(out) >= 3:
            break
    for fb in fallback:
        if len(out) >= 3:
            break
        if fb and fb not in out:
            out.append(fb)
    return out[:3] if len(out) >= 2 else list(fallback)[:3]


def build_lesson_plan(payload: dict[str, Any]) -> dict[str, Any]:
    """Deterministic rule-based lesson plan (always succeeds, always schemaVersion-tagged)."""
    subject_category = str(payload.get("subject_category") or "").strip()
    pack = get_policy_pack(subject_category)
    material_title = str(payload.get("material_title") or payload.get("course_name") or "未命名资料").strip()
    try:
        max_steps = max(1, min(24, int(payload.get("max_steps") or PLAN_MAX_STEPS_DEFAULT)))
    except (TypeError, ValueError):
        max_steps = PLAN_MAX_STEPS_DEFAULT

    section_titles = _derive_plan_sections(payload, max_steps)
    section_excerpts = {
        sec["title"]: sec["excerpt"]
        for sec in _normalize_plan_sections_input(payload)
        if sec.get("title") and sec.get("excerpt")
    }
    focus_parts = [part for part in pack["focus"].split("、") if part.strip()] or ["前置条件与核心机制"]
    error_parts = [part for part in pack["error_focus"].split("、") if part.strip()] or ["跳过前提条件"]

    steps: list[dict[str, Any]] = []
    for idx, title in enumerate(section_titles):
        focus = focus_parts[idx % len(focus_parts)]
        error = error_parts[idx % len(error_parts)]
        secondary = focus_parts[(idx + 1) % len(focus_parts)]
        if secondary == focus:
            secondary = f"{_clip(title, 12)}的边界条件"
        key_concepts = [focus, secondary][:2]
        node_id = f"plan-{re.sub(r'[^0-9a-zA-Z]+', '-', title).strip('-').lower()[:32] or idx}"
        # explain_seed / verify_action must be directly speakable: plain Mandarin, <=60 chars, no markup.
        spoken_title = make_speech_friendly(_clip(title, 14), "这一步核心", 14)
        explain_fallback = f"这一节先讲清{focus}是怎么成立的，再问你它的前提。"
        sec_excerpt = section_excerpts.get(title, "")
        first_clause = re.split(r"[。！？!\n]", sec_excerpt)[0].strip() if sec_excerpt else ""
        seed_candidate = (
            f"{spoken_title}先看{_clip(first_clause, 36)}。"
            if len(first_clause) >= 6
            else f"{spoken_title}的关键是{focus}，先把这一层讲透。"
        )
        explain_seed = make_speech_friendly(seed_candidate, explain_fallback)
        verify_kind = "predict_then_verify" if subject_category in STRICT_CATEGORIES else "verbal_recap"
        verify_action = make_speech_friendly(
            "先让你口头预测，再用反例核对，最后说说差异在哪。"
            if verify_kind == "predict_then_verify"
            else "先让你用自己的话复述，再追问一个反例。",
            "先预测，再核对，最后说差异。",
        )
        steps.append({
            "index": idx,
            "node_id": node_id,
            "title": title,
            "goal": f"能用自己的话讲清「{title}」的{focus}",
            "mode": "explain" if idx == 0 else "ask",
            "explain_seed": explain_seed,
            "key_concepts": key_concepts,
            "probe_question": f"「{title}」里{focus}成立的前提是什么？如果它不成立，结果会怎么变？",
            "common_wrong_answers": [
                f"只背结论，漏掉{focus}",
                f"因果方向说反（{error}）",
                "能复述名词但举不出反例边界",
            ],
            "verify_kind": verify_kind,
            "verify_action": verify_action,
            "verify_predictions": _build_step_verify_predictions(
                title=title,
                key_concepts=key_concepts,
                subject_category=subject_category,
            ),
        })

    # Structured prerequisite chain so the client can locate the real missing node instead of a static string.
    prerequisite_chain: list[dict[str, str]] = []
    if steps:
        prerequisite_chain.append({
            "node_id": f"{steps[0]['node_id']}-premise",
            "label": _clip(f"{section_titles[0]}的定义与符号约定", 24),
            "why_needed": f"没有这层定义，后面{_clip(focus_parts[0], 16)}就无从判断",
        })
    prerequisite_chain.append({
        "node_id": "prereq-focus",
        "label": _clip(focus_parts[0], 24),
        "why_needed": f"这是本资料反复考察的核心机制，缺了它后续每一步都容易背结论",
    })
    if len(steps) > 1:
        prerequisite_chain.append({
            "node_id": f"{steps[-1]['node_id']}-transfer",
            "label": _clip(f"把{section_titles[-1]}迁移到新场景", 24),
            "why_needed": "只有能迁移，才说明真正掌握而不是记住了措辞",
        })

    predict_questions = [
        f"如果{step['key_concepts'][0]}不成立，「{step['title']}」的结论会怎么变？"
        for step in steps[:3]
    ] or ["如果前提不成立，结论会怎么变？"]
    verify_steps = [
        "先让学生口头预测结果，再用反例或沙盒核对，最后让他说出差异原因",
        "答错一次不直接给答案，改为二选一验证",
    ]

    return {
        "schemaVersion": LESSON_PLAN_SCHEMA_VERSION,
        "source": "rule-based-fallback",
        "material_title": material_title,
        "subject_category": subject_category,
        "goals": [step["goal"] for step in steps],
        "prerequisite_chain": prerequisite_chain,
        "misconceptions": [error for error in error_parts] + [f"{step['key_concepts'][0]}与{step['key_concepts'][-1]}混为一谈" for step in steps[:2]],
        "predict_questions": predict_questions,
        "verify_steps": verify_steps,
        "steps": steps,
    }


def _sanitize_prerequisites(raw: Any, fallback_chain: list[dict[str, str]]) -> list[dict[str, str]]:
    """Accept either structured {node_id,label,why_needed} entries or plain strings."""
    if not isinstance(raw, list) or not raw:
        return list(fallback_chain)
    out: list[dict[str, str]] = []
    for idx, item in enumerate(raw[:12]):
        if isinstance(item, dict):
            label = _clip(str(item.get("label") or ""), 32)
            if not label:
                continue
            node_id = str(item.get("node_id") or "").strip() or f"prereq-{idx}"
            why = _clip(str(item.get("why_needed") or ""), 60) or "缺了这层，后续推理会断"
            out.append({"node_id": node_id, "label": label, "why_needed": why})
        elif isinstance(item, str) and item.strip():
            out.append({
                "node_id": f"prereq-{idx}",
                "label": _clip(item, 32),
                "why_needed": "缺了这层，后续推理会断",
            })
    return out or list(fallback_chain)


def merge_llm_plan(raw_plan: Any, fallback_plan: dict[str, Any]) -> dict[str, Any]:
    """Sanitize an LLM-produced plan; always fall back field-by-field to the rule plan."""
    if not isinstance(raw_plan, dict):
        return fallback_plan

    def _steps_from(raw_steps: Any) -> list[dict[str, Any]]:
        if not isinstance(raw_steps, list):
            return []
        out: list[dict[str, Any]] = []
        for idx, item in enumerate(raw_steps[:24]):
            if not isinstance(item, dict):
                continue
            title = str(item.get("title") or "").strip()
            if not title:
                continue
            key_concepts = [kw for kw in as_str_list(item.get("key_concepts"), max_items=6) if len(kw) >= 2]
            fallback_step = fallback_plan["steps"][idx % max(1, len(fallback_plan["steps"]))]
            if len(key_concepts) < 2:
                key_concepts = list(fallback_step["key_concepts"])
            out.append({
                "index": idx,
                "node_id": str(item.get("node_id") or fallback_step.get("node_id") or f"plan-{idx}").strip(),
                "title": title,
                "goal": str(item.get("goal") or fallback_step["goal"]).strip(),
                "mode": str(item.get("mode") or fallback_step["mode"]).strip(),
                # Speakability gate: LLM seeds with markdown/formulas get sanitized or replaced.
                "explain_seed": make_speech_friendly(
                    str(item.get("explain_seed") or ""),
                    fallback_step["explain_seed"],
                ),
                "key_concepts": key_concepts[:4],
                "probe_question": str(item.get("probe_question") or fallback_step["probe_question"]).strip(),
                "common_wrong_answers": as_str_list(item.get("common_wrong_answers"), max_items=4)
                or list(fallback_step["common_wrong_answers"]),
                "verify_kind": str(item.get("verify_kind") or fallback_step.get("verify_kind") or "verbal_recap").strip(),
                "verify_action": make_speech_friendly(
                    str(item.get("verify_action") or ""),
                    fallback_step["verify_action"],
                ),
                "verify_predictions": _sanitize_verify_predictions(
                    item.get("verify_predictions"),
                    list(fallback_step.get("verify_predictions") or []),
                ),
            })
        return out

    steps = _steps_from(raw_plan.get("steps")) or list(fallback_plan["steps"])
    return {
        "schemaVersion": LESSON_PLAN_SCHEMA_VERSION,
        "source": "llm",
        "material_title": str(raw_plan.get("material_title") or fallback_plan["material_title"]).strip(),
        "subject_category": str(raw_plan.get("subject_category") or fallback_plan["subject_category"]).strip(),
        "goals": as_str_list(raw_plan.get("goals"), max_items=24) or [step["goal"] for step in steps],
        "prerequisite_chain": _sanitize_prerequisites(
            raw_plan.get("prerequisite_chain"), fallback_plan["prerequisite_chain"]
        ),
        "misconceptions": as_str_list(raw_plan.get("misconceptions"), max_items=12)
        or list(fallback_plan["misconceptions"]),
        "predict_questions": as_str_list(raw_plan.get("predict_questions"), max_items=12)
        or list(fallback_plan["predict_questions"]),
        "verify_steps": as_str_list(raw_plan.get("verify_steps"), max_items=12)
        or list(fallback_plan["verify_steps"]),
        "steps": steps,
    }


def build_plan_system_prompt(payload: dict[str, Any]) -> str:
    subject_category = str(payload.get("subject_category") or "通用学科").strip()
    pack = get_policy_pack(subject_category)
    material_title = str(payload.get("material_title") or payload.get("course_name") or "未命名资料").strip()
    sampled_titles, digest = _build_plan_material_digest(payload, budget_chars=6000)
    try:
        max_steps = max(1, min(24, int(payload.get("max_steps") or PLAN_MAX_STEPS_DEFAULT)))
    except (TypeError, ValueError):
        max_steps = PLAN_MAX_STEPS_DEFAULT
    titles_note = "\n全书章节覆盖候选：" + "、".join(sampled_titles) if sampled_titles else ""

    return (
        f"你是课程设计专家，负责把真实教材拆成一对一私教的备课计划。\n"
        f"资料标题：{material_title}（学科：{subject_category}）{titles_note}\n"
        f"学科考察重点：{pack['focus']}；常见错因：{pack['error_focus']}。\n"
        f"资料原文（全书分章抽样覆盖）：\n{digest}\n"
        f"请把资料拆成不超过 {max_steps} 个教学步骤，必须均衡覆盖从开篇到尾章的全书主线，每步必须能在一轮对话内讲完。\n"
        "只输出一个 JSON 对象，键依次为 schemaVersion/goals/prerequisite_chain/misconceptions/"
        "predict_questions/verify_steps/steps。\n"
        "prerequisite_chain 每项必须是 {\"node_id\":\"...\",\"label\":\"...\",\"why_needed\":\"...\"} 的对象。\n"
        "steps 每项含 index/node_id/title/goal/mode(explain|ask)/explain_seed/"
        "key_concepts(>=2 个非单字概念)/probe_question/common_wrong_answers(数组)/verify_action/verify_predictions(2-3条对照预测)。\n"
        f"**explain_seed 与 verify_action 必须能直接朗读**：不超过 {PLAN_SPOKEN_MAX_CHARS} 个字的自然中文口语，"
        "不要出现 Markdown 标记、星号、井号、反引号、箭头、等号、函数式或代码符号。\n"
        "所有内容必须来自资料原文，禁止编造不存在的事实。"
    )


def build_lesson_plan_messages(payload: dict[str, Any]) -> tuple[str, list[dict[str, str]]]:
    sys_prompt = build_plan_system_prompt(payload)
    user_prompt = f"请为《{str(payload.get('material_title') or payload.get('course_name') or '当前资料').strip()}》生成备课计划。"
    return sys_prompt, [{"role": "user", "content": user_prompt}]


class StreamingTurnExtractor:
    """Incrementally extract spoken text chunks from streamed LLM JSON/text while stripping <think>."""

    def __init__(self) -> None:
        self._raw_buf = ""
        self._clean_raw = ""
        self._in_think = False
        self._speech_start_idx: int | None = None
        self._parse_cursor = 0
        self._speech_closed = False
        self._emitted_plain = 0
        self.speech_text = ""

    @property
    def raw_clean_text(self) -> str:
        return self._clean_raw

    def feed(self, delta: str) -> str:
        if not delta:
            return ""
        self._raw_buf += delta
        self._drain_think()
        return self._extract_new_speech()

    def finalize(self) -> str:
        if self._raw_buf and not self._in_think:
            # Flush any leftover partial tag prefix like "<" that wasn't <think>
            self._clean_raw += self._raw_buf
            self._raw_buf = ""
        return self._extract_new_speech(force=True)

    def _drain_think(self) -> None:
        while self._raw_buf:
            if self._in_think:
                end_match = re.search(r"</think>", self._raw_buf, flags=re.IGNORECASE)
                if end_match:
                    self._raw_buf = self._raw_buf[end_match.end() :]
                    self._in_think = False
                    continue
                # Hold up to 7 chars in case "</think" spans chunk boundary
                if len(self._raw_buf) > 8:
                    self._raw_buf = self._raw_buf[-8:]
                break

            open_match = re.search(r"<think>", self._raw_buf, flags=re.IGNORECASE)
            if open_match:
                self._clean_raw += self._raw_buf[: open_match.start()]
                self._raw_buf = self._raw_buf[open_match.end() :]
                self._in_think = True
                continue

            # Check for partial "<think>" prefix at the tail
            lowered = self._raw_buf.lower()
            hold = 0
            for k in range(min(6, len(lowered)), 0, -1):
                if "<think>".startswith(lowered[-k:]):
                    hold = k
                    break
            if hold:
                self._clean_raw += self._raw_buf[:-hold]
                self._raw_buf = self._raw_buf[-hold:]
            else:
                self._clean_raw += self._raw_buf
                self._raw_buf = ""
            break

    def _locate_speech_start(self) -> int | None:
        if self._speech_start_idx is not None:
            return self._speech_start_idx
        match = re.search(r'"speech"\s*:\s*"', self._clean_raw)
        if match:
            self._speech_start_idx = match.end()
            self._parse_cursor = match.end()
            return self._speech_start_idx
        return None

    def _extract_new_speech(self, *, force: bool = False) -> str:
        if self._speech_closed:
            return ""
        start = self._locate_speech_start()
        if start is None:
            stripped = self._clean_raw.lstrip()
            if stripped and not stripped.startswith("{") and not stripped.startswith("`") and (force or len(stripped) > 20):
                chunk = stripped[self._emitted_plain :]
                self._emitted_plain = len(stripped)
                self.speech_text += chunk
                return chunk
            return ""

        out_chars: list[str] = []
        raw = self._clean_raw
        i = self._parse_cursor
        n = len(raw)

        while i < n:
            ch = raw[i]
            if ch == '"':
                self._speech_closed = True
                i += 1
                break
            if ch == "\\":
                if i + 1 >= n:
                    break
                esc = raw[i + 1]
                if esc == "u":
                    if i + 6 > n:
                        break
                    hex_part = raw[i + 2 : i + 6]
                    try:
                        out_chars.append(chr(int(hex_part, 16)))
                    except ValueError:
                        out_chars.append(raw[i : i + 6])
                    i += 6
                    continue
                mapping = {"n": "\n", "t": " ", "r": "", '"': '"', "\\": "\\", "/": "/"}
                out_chars.append(mapping.get(esc, esc))
                i += 2
                continue
            out_chars.append(ch)
            i += 1

        self._parse_cursor = i
        chunk = "".join(out_chars)
        self.speech_text += chunk
        return chunk
