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

    analogy_phrases = ("举个例子", "打个比方", "打个生活比方", "举个生活", "给个例子", "做个类比", "通俗解释", "具体例子", "换类比", "换个类比")
    if len(lower) <= 100 and any(k in lower for k in analogy_phrases):
        return "analogy"

    prereq_phrases = ("补前置", "补一下前置", "补前置知识", "先讲前置", "讲一下前置")
    if len(lower) <= 80 and any(k in lower for k in prereq_phrases):
        return "prereq"

    feynman_phrases = ("费曼复述", "闭卷复述", "闭卷费曼", "我来复述", "开始费曼")
    if len(lower) <= 80 and any(k in lower for k in feynman_phrases):
        return "feynman"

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
    "partial_reasoning",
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
    "request_feynman",
    "skip",
    "feynman",
    "unclear",
})
JUDGE_MISCONCEPTION_TYPES = frozenset({
    "reversed_causality",
    "concept_confusion",
    "missing_boundary",
})


def normalize_rubric_points(payload: dict[str, Any]) -> list[dict[str, str]]:
    """Return canonical [{id, claim, required_logic}] list from rubric_points or expected_keywords."""
    raw_points = payload.get("rubric_points") or payload.get("rubricPoints")
    out: list[dict[str, str]] = []
    if isinstance(raw_points, list):
        for idx, item in enumerate(raw_points[:8]):
            if isinstance(item, dict):
                claim = str(item.get("claim") or item.get("text") or item.get("label") or "").strip()
                if not claim:
                    continue
                pid = str(item.get("id") or f"p{idx + 1}").strip() or f"p{idx + 1}"
                logic = str(item.get("required_logic") or item.get("requiredLogic") or f"能用因果链讲清「{claim}」的前置与机制").strip()
                out.append({"id": pid, "claim": claim, "required_logic": logic})
            elif isinstance(item, str) and item.strip():
                out.append({
                    "id": f"p{idx + 1}",
                    "claim": item.strip(),
                    "required_logic": f"能用自己的话讲清「{item.strip()}」的触发前提与结果",
                })
    if out:
        return out
    expected = as_str_list(payload.get("expected_keywords"), max_items=8)
    return [
        {
            "id": f"p{idx + 1}",
            "claim": kw,
            "required_logic": f"能结合前提条件说明「{kw}」背后的因果逻辑（允许大白话等价表述，禁止仅堆砌术语）",
        }
        for idx, kw in enumerate(expected)
    ]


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
    if not expected:
        expected = [p["claim"] for p in normalize_rubric_points(payload)]
    intent = detect_classroom_intent(answer, expected)
    if intent != "substantive":
        # Note: if student wrote a full passing answer, detect_classroom_intent returned "substantive".
        # Explicit refusal ("不知道"/"不会"/"忘了") or meta-commands ("跳过"/"换类比"/"补前置"/"费曼复述") hit here.
        return {"action": "meta", "intent": intent, "reason": f"fast-filter:intent-{intent}"}

    if has_gateway:
        return {"action": "needs_judge", "intent": "substantive", "reason": "fast-filter:requires-llm-judge"}
    return {"action": "offline", "intent": "substantive", "reason": "fast-filter:offline-fallback"}


def build_fast_judge_messages(payload: dict[str, Any]) -> tuple[str, list[dict[str, str]]]:
    """Build upgraded Prompt B (Cold Causal Judge) for temperature=0, max_tokens<=150 JSON grading."""
    topic_name = str(payload.get("section_title") or payload.get("phase") or payload.get("course_name") or "当前知识点").strip()
    rubric_points = normalize_rubric_points(payload)
    prior_hits = as_str_list(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        max_items=12,
    )
    last_question = str(payload.get("question") or "").strip()
    user_answer = str(payload.get("student_answer") or "").strip()

    sys_prompt = (
        "你是一个冷酷、客观的因果逻辑裁判，只对照给定 Rubric 核验学生回答的真实理解度，"
        "严禁输出任何寒暄、解释、Markdown 代码块或 <think> 标签，只返回一行合法压缩 JSON。\n"
        "判定铁律：\n"
        "1）元意图优先：若学生只是请求换类比、补前置、开始费曼复述、跳过或表达听不懂，必须归入对应 meta_intent，严禁判为 off_topic；\n"
        "2）认因果不认字面：学生用大白话但因果链完整正确必须判命中，严禁机械字面误杀；\n"
        "3）零容忍关键词装懂：只堆砌原文术语却未说清前置条件或因果机制，一律判为 keyword_stuffing 且不放行；\n"
        "4）显式抓因果倒置：若学生把因果说反、混淆相近概念或漏掉关键边界前提，必须在 answer_quality 或 misconceptions 中明确标出 reversed_causality 或 concept_confusion。\n"
        '严格输出精简 JSON：{"meta_intent":"none|request_analogy|request_prereq|request_feynman|skip|unclear",'
        '"matched_ids":["p1"],"missing_ids":["p2"],'
        '"answer_quality":"genuine_reasoning|partial_reasoning|keyword_stuffing|reversed_causality|vague_guess|off_topic",'
        '"misconceptions":[{"type":"reversed_causality|concept_confusion|missing_boundary","note":"15字内漏洞点"}],'
        '"mastery_attribution":"independent|partial|missed|meta_action","confidence":0.0}'
    )
    user_content = (
        f"- 当前知识点：{topic_name}\n"
        f"- Rubric 原子因果要件：{json.dumps(rubric_points, ensure_ascii=False)}\n"
        f"- 历史已命中要件（prior_hits）：{json.dumps(prior_hits, ensure_ascii=False)}\n"
        f"- 老师上一轮提问：{last_question}\n"
        f"- 学生本轮回答：{user_answer}\n"
        "只返回一行合法压缩 JSON。"
    )
    return sys_prompt, [{"role": "user", "content": user_content}]


def is_valid_judge_payload(raw: Any) -> bool:
    """Verify upstream response matches upgraded Prompt B Judge JSON (and legacy matched_points schema)."""
    if not isinstance(raw, dict):
        return False
    has_new = ("matched_ids" in raw or "missing_ids" in raw) and ("answer_quality" in raw or "meta_intent" in raw)
    has_legacy = ("matched_points" in raw) and ("answer_quality" in raw or "missing_points" in raw)
    return has_new or has_legacy


def _map_judge_point_to_rubric(point: str, rubric: list[str], id_to_claim: dict[str, str] | None = None) -> str:
    """Map a Judge matched ID (e.g. p1) or text point to canonical rubric claim/keyword."""
    cleaned = str(point or "").strip()
    if not cleaned:
        return ""
    if id_to_claim:
        if cleaned in id_to_claim:
            return id_to_claim[cleaned]
        low = cleaned.lower()
        for pid, claim in id_to_claim.items():
            if pid.lower() == low:
                return claim
    norm_pt = _normalize_match_text(cleaned)
    if not norm_pt:
        return ""
    for kw in rubric:
        norm_kw = _normalize_match_text(kw)
        if not norm_kw:
            continue
        if norm_kw == norm_pt or norm_kw in norm_pt or norm_pt in norm_kw:
            return kw
    return cleaned


def _normalize_judge_misconceptions(raw: Any) -> tuple[list[dict[str, str]], list[str]]:
    """Normalize structured [{type, note}] and legacy string misconceptions."""
    structured: list[dict[str, str]] = []
    flat_notes: list[str] = []
    if not isinstance(raw, list):
        return structured, flat_notes
    for item in raw[:8]:
        if isinstance(item, dict):
            mtype = str(item.get("type") or "missing_boundary").strip()
            if mtype not in JUDGE_MISCONCEPTION_TYPES:
                mtype = "reversed_causality" if "revers" in mtype or "倒" in mtype else (
                    "concept_confusion" if "confus" in mtype or "混" in mtype else "missing_boundary"
                )
            note = _clip(str(item.get("note") or item.get("pattern") or mtype).strip(), 24)
            structured.append({"type": mtype, "note": note})
            flat_notes.append(f"{mtype}: {note}" if note != mtype else mtype)
        elif isinstance(item, str) and item.strip():
            txt = item.strip()
            inferred = (
                "reversed_causality"
                if any(k in txt for k in ("倒置", "说反", "反向", "reversed"))
                else ("concept_confusion" if any(k in txt for k in ("混淆", "堆砌", "装懂", "confusion")) else "missing_boundary")
            )
            structured.append({"type": inferred, "note": _clip(txt, 24)})
            flat_notes.append(txt)
    return structured, flat_notes


def apply_judge_verdict(payload: dict[str, Any], judge_raw: dict[str, Any]) -> dict[str, Any]:
    """Tier-2 Deterministic State Machine: consume Judge JSON, compute R6, corrections, and safety valves."""
    rubric_points = normalize_rubric_points(payload)
    id_to_claim = {p["id"]: p["claim"] for p in rubric_points}
    claim_to_id = {_normalize_match_text(p["claim"]): p["id"] for p in rubric_points}
    rubric = as_str_list(payload.get("expected_keywords"), max_items=16) or [p["claim"] for p in rubric_points]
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

    raw_matched = as_str_list(judge_raw.get("matched_ids"), max_items=12) or as_str_list(judge_raw.get("matched_points"), max_items=12)
    raw_missing = as_str_list(judge_raw.get("missing_ids"), max_items=12) or as_str_list(judge_raw.get("missing_points"), max_items=12)
    misconception_objs, misconceptions = _normalize_judge_misconceptions(judge_raw.get("misconceptions"))
    misconception_types = {m["type"] for m in misconception_objs}

    quality = str(judge_raw.get("answer_quality") or "vague_guess").strip()
    if quality not in JUDGE_ANSWER_QUALITIES:
        quality = "vague_guess"
    meta_intent = str(judge_raw.get("meta_intent") or "none").strip()
    if meta_intent == "feynman":
        meta_intent = "request_feynman"
    if meta_intent not in JUDGE_META_INTENTS:
        meta_intent = "none"
    attribution_raw = str(judge_raw.get("mastery_attribution") or "missed").strip()
    confidence = coerce_confidence(judge_raw.get("confidence", 0.85))

    # Meta-intent takes absolute precedence and is NEVER misclassified as off_topic
    if quality == "meta_intent" or meta_intent != "none" or attribution_raw == "meta_action":
        eff_meta = meta_intent if meta_intent != "none" else "unclear"
        is_feynman = eff_meta == "request_feynman"
        state_directive = "feynman_closed_book" if is_feynman else f"meta_{eff_meta}"
        return {
            "accepted": False,
            "nextAction": "advance" if eff_meta == "skip" else "listen",
            "partialHits": prior_hits,
            "missingConcepts": [_map_judge_point_to_rubric(mp, rubric, id_to_claim) for mp in raw_missing]
            or [kw for kw in rubric if kw not in prior_hits],
            "matchedIds": [claim_to_id.get(_normalize_match_text(h), h) for h in prior_hits],
            "missingIds": [p["id"] for p in rubric_points if _normalize_match_text(p["claim"]) not in {_normalize_match_text(h) for h in prior_hits}],
            "misconceptions": misconceptions,
            "misconceptionDetails": misconception_objs,
            "answerQuality": "meta_intent",
            "metaIntent": eff_meta,
            "errorType": "none" if eff_meta in {"skip", "request_feynman"} else "confusion",
            "rStage": "R4",
            "scaffoldLevel": 1,
            "r6Attribution": "none",
            "masteryDeltas": [{"nodeID": node_id, "state": "needsReview"}] if (node_id and eff_meta == "skip") else [],
            "scaffoldedPass": False,
            "correctionDelta": 0,
            "dueReviewHours": 24 if eff_meta == "skip" else 0,
            "enqueueR1Blind": eff_meta == "skip",
            "valveStage": f"meta:{eff_meta}",
            "stateDirective": state_directive,
            "forbiddenTerms": [kw for kw in rubric if kw not in prior_hits],
            "directive": (
                "收到 feynman_closed_book：请邀请学生闭卷用大白话完整复述因果链，board_lines 必须输出空数组 [] 配合前端闭卷遮罩。"
                if is_feynman
                else f"学生触发元意图（{eff_meta}）：严禁判为 off_topic 或扣分，直接按请求换类比/补前置/澄清或标记跳过。"
            ),
            "confidence": confidence,
        }

    # Combine prior hits + newly matched points (mapped from p1/p2 IDs or text onto canonical rubric)
    combined_hits: list[str] = list(prior_hits)
    new_hits: list[str] = []
    for pt in raw_matched:
        mapped = _map_judge_point_to_rubric(pt, rubric, id_to_claim)
        if mapped and mapped not in combined_hits:
            combined_hits.append(mapped)
        if mapped and mapped not in prior_hits and mapped not in new_hits:
            new_hits.append(mapped)

    # Zero tolerance for keyword stuffing, reversed causality, concept confusion, negation slip, vague/off_topic
    blocked_quality = quality in {"keyword_stuffing", "reversed_causality", "negation_slip", "vague_guess", "off_topic"}
    if quality == "keyword_stuffing":
        # Never credit keyword stuffing as genuine hits
        combined_hits = list(prior_hits)
        new_hits = []

    if rubric:
        combined_norm = {_normalize_match_text(h) for h in combined_hits}
        remaining_missing = [kw for kw in rubric if _normalize_match_text(kw) not in combined_norm]
        for mp in raw_missing:
            mapped_mp = _map_judge_point_to_rubric(mp, rubric, id_to_claim)
            if mapped_mp and mapped_mp not in remaining_missing and _normalize_match_text(mapped_mp) not in combined_norm:
                remaining_missing.append(mapped_mp)
    else:
        remaining_missing = [_map_judge_point_to_rubric(mp, rubric, id_to_claim) for mp in raw_missing if mp]

    matched_ids = [
        p["id"] for p in rubric_points
        if _normalize_match_text(p["claim"]) in {_normalize_match_text(h) for h in combined_hits}
    ]
    missing_ids = [
        p["id"] for p in rubric_points
        if _normalize_match_text(p["claim"]) not in {_normalize_match_text(h) for h in combined_hits}
    ]

    full_attribution = attribution_raw in {"independent", "full"}
    accepted = (
        not blocked_quality
        and quality != "partial_reasoning"
        and not misconception_objs
        and not remaining_missing
        and (bool(combined_hits) or full_attribution)
        and confidence >= 0.55
    )

    if quality == "reversed_causality" or "reversed_causality" in misconception_types:
        error_type = "reversed_causality"
    elif quality == "negation_slip":
        error_type = "negation_slip"
    elif quality == "keyword_stuffing" or "concept_confusion" in misconception_types:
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
        is_independent = (attempt_count == 1 and not prior_hits and hit_hint_rungs == 0 and full_attribution)
        r6_attr = "independent" if is_independent else "assisted"
        mastery_state = "mastered" if is_independent else "learning"
        correction_delta = 1 if (had_prior_struggle or bool(new_hits and prior_hits)) else 0
        return {
            "accepted": True,
            "nextAction": "advance",
            "partialHits": combined_hits,
            "missingConcepts": [],
            "matchedIds": matched_ids,
            "missingIds": [],
            "misconceptions": [],
            "misconceptionDetails": [],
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
            "enqueueR1Blind": False,
            "valveStage": "passed",
            "stateDirective": "pass_advance",
            "forbiddenTerms": [],
            "directive": (
                f"判定通过（R6归属：{r6_attr}）。用1句克制简短的话点出学生自己推对的因果链，严禁空洞夸奖，推进下一节点或抛 R5 反转压力测试。"
            ),
            "confidence": confidence,
        }

    # Not accepted -> Anti-loop Safety Valves
    if attempt_count >= 3:
        # Stuck 3 rounds -> fuse_3rd_fail: 2-sentence derivation + force unlock + Error Gene + R1 hidden blind shuffle queue
        return {
            "accepted": True,
            "nextAction": "advance",
            "partialHits": combined_hits,
            "missingConcepts": remaining_missing,
            "matchedIds": matched_ids,
            "missingIds": missing_ids,
            "misconceptions": misconceptions,
            "misconceptionDetails": misconception_objs,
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
            "enqueueR1Blind": True,
            "valveStage": "scaffolded_pass_unlock",
            "stateDirective": "fuse_3rd_fail",
            "forbiddenTerms": [],  # Allowed to reveal 2-sentence core derivation
            "directive": (
                "收到 fuse_3rd_fail（连续卡壳3轮熔断）：严禁继续拷问！请用 2 句话直给核心因果推导并强制解锁放行，"
                "明确告知已记入 Error Gene 并排入明日 R1 隐藏章节名乱序盲抽队列，果断切下一节点。"
            ),
            "confidence": max(confidence, 0.82),
        }

    if attempt_count == 2:
        # Stuck 2 rounds -> downgrade_2nd_fail: binary choice discrimination or error-spotting
        return {
            "accepted": False,
            "nextAction": "listen",
            "partialHits": combined_hits,
            "missingConcepts": remaining_missing,
            "matchedIds": matched_ids,
            "missingIds": missing_ids,
            "misconceptions": misconceptions,
            "misconceptionDetails": misconception_objs,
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
            "enqueueR1Blind": False,
            "valveStage": "binary_choice_or_spot_error",
            "stateDirective": "downgrade_2nd_fail",
            "forbiddenTerms": remaining_missing,
            "directive": (
                "收到 downgrade_2nd_fail（连续卡壳2轮强制降级）：不要再开放式发问！"
                "一句话点出漏洞或肯定已命中部分，改出一道二选一辨析题或找茬题，严禁泄露 missing_ids 对应核心术语。"
            ),
            "confidence": confidence,
        }

    # Attempt 1 not accepted -> Targeted R4 probing
    return {
        "accepted": False,
        "nextAction": "listen",
        "partialHits": combined_hits,
        "missingConcepts": remaining_missing,
        "matchedIds": matched_ids,
        "missingIds": missing_ids,
        "misconceptions": misconceptions,
        "misconceptionDetails": misconception_objs,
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
        "enqueueR1Blind": False,
        "valveStage": "probe_missing",
        "stateDirective": "probe_r4",
        "forbiddenTerms": remaining_missing,
        "directive": (
            "首轮未完整命中：若存在关键词装懂或因果倒置先一针见血点破错因；"
            "若有已命中要件先一句话肯定，再用反例或类比逼学生自己推出 missing_ids 缺口，严禁泄露 missing_ids 对应核心答案术语。"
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
    try_first_on = coerce_bool(payload.get("try_first") or payload.get("tryFirst"), default=False) and not str(payload.get("student_answer") or "").strip()
    feynman_on = coerce_bool(payload.get("feynman_closed_book") or payload.get("feynmanClosedBook"), default=False) and not str(payload.get("student_answer") or "").strip()
    try_first_block = ""
    if try_first_on:
        try_first_block = (
            "\n【Try-First 先考后讲开关已开启（state_directive=try_first）】严禁先讲结论或大段铺垫！直接甩出不剧透核心术语的故障/异常推演题，"
            "先让学生凭直觉盲答暴露盲区，再针对卡点补全。"
        )
    if feynman_on:
        try_first_block += (
            "\n【闭卷费曼模式（state_directive=feynman_closed_book）】board_lines 必须输出空数组 [] 配合前端闭卷遮罩，复述结束后再揭晓漏点。"
        )

    state_decision = payload.get("_state_decision")
    if isinstance(state_decision, dict):
        state_dir = str(state_decision.get("stateDirective") or state_decision.get("valveStage") or "probe_r4")
        directive = str(state_decision.get("directive") or "")
        forbidden = as_str_list(state_decision.get("forbiddenTerms"), max_items=12)
        misconceptions = state_decision.get("misconceptionDetails") or as_str_list(state_decision.get("misconceptions"), max_items=8)
        missing_ids = as_str_list(state_decision.get("missingIds"), max_items=8)
        missing_pts = as_str_list(state_decision.get("missingConcepts"), max_items=8)
        return (
            "你是一位克制、敏锐的一对一技术私教，绝对服从后端状态机下发的 state_directive，"
            "严禁擅自更改判分结论、严禁提前放行、严禁空洞夸奖，严禁输出 <think> 推理过程。\n"
            f"当前课程：《{course_name}》（学科：{subject_category}）。{progress_note}{node_note}{mastery_note}{board_note}{material_note}{progress_recall}\n"
            f"【状态机裁决（绝对服从）】\n"
            f"- state_directive：{state_dir}\n"
            f"- 执行说明：{directive}\n"
            f"- missing_ids：{json.dumps(missing_ids, ensure_ascii=False)}\n"
            f"- 严禁泄露的核心答案术语（missing_terms / forbidden_terms）：{json.dumps(forbidden or missing_pts, ensure_ascii=False)}\n"
            f"- 暴露的认知误区：{json.dumps(misconceptions, ensure_ascii=False)}\n"
            '根据指令严格输出合法 JSON（{"spoken_reply":"...","board_anchor":"...","board_lines":["..."]}）：\n'
            "1）spoken_reply：口语化、短促有力，explain <= 110 字，ask/probe <= 70 字，recap <= 3 句；严禁泄露 missing_ids 对应的核心答案术语，必须用反例或类比逼学生自己推出缺口；\n"
            "2）board_anchor：右上区顶部 1 句核心提问锚点，<= 25 字；\n"
            "3）board_lines：右上区 3–5 行极简代码、时序或因果骨架；收到 feynman_closed_book 时必须输出空数组 [] 配合前端闭卷遮罩，复述结束后再揭晓漏点；"
            "收到 try_first 直接抛不剧透术语的异常推演题；收到 downgrade_2nd_fail 改出二选一辨析或找茬题；"
            "收到 fuse_3rd_fail 用 2 句话直给核心因果并告知已记入明日 R1 乱序盲抽队列，果断切下一节点。"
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

    raw_speech = str(validated.get("spoken_reply") or validated.get("speech") or "")
    speech, had_think = strip_think_tags(raw_speech)
    if had_think:
        append_unique_tag(evidence, "guardian:stripped-think")

    raw_board_src = validated.get("board_lines") if validated.get("board_lines") is not None else validated.get("boardLines")
    raw_board = as_str_list(raw_board_src, max_items=8)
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
    state_directive = ""
    if isinstance(state_decision, dict):
        state_directive = str(state_decision.get("stateDirective") or "")
    elif coerce_bool(ctx.get("feynman_closed_book") or ctx.get("feynmanClosedBook"), default=False) and not ctx_answer.strip():
        state_directive = "feynman_closed_book"
    elif coerce_bool(ctx.get("try_first") or ctx.get("tryFirst"), default=False) and not ctx_answer.strip():
        state_directive = "try_first"
    elif str(validated.get("stateDirective") or validated.get("state_directive") or "").strip():
        state_directive = str(validated.get("stateDirective") or validated.get("state_directive") or "").strip()

    is_valve_unlock = (
        isinstance(state_decision, dict)
        and (state_decision.get("valveStage") == "scaffolded_pass_unlock" or state_directive == "fuse_3rd_fail")
    )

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
        append_unique_tag(evidence, f"state-machine:{state_directive or state_decision.get('valveStage') or 'locked'}")
        if ctx_answer.strip():
            append_unique_tag(evidence, f"student-answer:{_clip(ctx_answer.strip(), 36)}")
        confidence = max(confidence, coerce_confidence(state_decision.get("confidence", 0.85)))

    if is_remote:
        system_ev_prefixes = ("guardian:", "state-machine:", "student-answer:", "meta-intent:", "gateway-")
        meaningful = [item for item in evidence if not item.startswith("guardian:")]
        llm_evidence = [item for item in evidence if not item.startswith(system_ev_prefixes)]
        if subject_category in STRICT_CATEGORIES and not meaningful:
            confidence = min(confidence, 0.5)
            append_unique_tag(evidence, "guardian:missing-evidence")
        elif (
            ctx
            and llm_evidence
            and (accepted or subject_category in STRICT_CATEGORIES)
            and not _is_evidence_grounded(llm_evidence, ctx)
        ):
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
        validated["enqueueR1Blind"] = bool(state_decision.get("enqueueR1Blind", False))
        validated["valveStage"] = str(state_decision.get("valveStage") or "")
        validated["stateDirective"] = state_directive
        validated["state_directive"] = state_directive
        validated["matchedIds"] = as_str_list(state_decision.get("matchedIds"), max_items=12)
        validated["missingIds"] = as_str_list(state_decision.get("missingIds"), max_items=12)
        validated["r6Attribution"] = str(state_decision.get("r6Attribution") or "none")
        validated["judgeMeta"] = {
            "answerQuality": state_decision.get("answerQuality", ""),
            "metaIntent": state_decision.get("metaIntent", "none"),
            "misconceptions": state_decision.get("misconceptions", []),
            "misconceptionDetails": state_decision.get("misconceptionDetails", []),
            "confidence": state_decision.get("confidence", confidence),
        }

    # Closed-book Feynman invariant: MUST output empty board_lines [] while masked
    if state_directive == "feynman_closed_book":
        cleaned_board = []

    raw_anchor = str(validated.get("board_anchor") or validated.get("boardAnchor") or "").strip()
    if not raw_anchor:
        raw_anchor = str(ctx.get("question") or "").strip() or (cleaned_board[0] if cleaned_board else "聚焦核心因果链")
    clipped_anchor = _clip(raw_anchor, 25)
    validated["boardAnchor"] = clipped_anchor
    validated["board_anchor"] = clipped_anchor

    validated["speech"] = speech
    validated["spoken_reply"] = speech
    validated["boardLines"] = cleaned_board
    validated["board_lines"] = cleaned_board
    if state_directive == "feynman_closed_book":
        validated["boardAction"] = {
            "lines": [],
            "revealIndex": 0,
            "highlightLineIndexes": [],
            "emphasisTerms": [],
            "strikeLineIndexes": [],
            "revealPlan": [],
        }
        validated["revealPlan"] = []
    else:
        validated["boardAction"] = sanitize_board_action(validated.get("boardAction"), cleaned_board, mode)
        validated["revealPlan"] = sanitize_reveal_plan(
            validated.get("revealPlan") or validated["boardAction"].get("revealPlan"),
            len(validated["boardAction"]["lines"]),
            mode,
        )
    if state_directive:
        validated["stateDirective"] = state_directive
        validated["state_directive"] = state_directive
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
        elif intent == "prereq":
            focus_tag = pack["focus"].split("、")[0]
            speech = f"好，我们先退回前置前提：核心是先看清「{focus_tag}」成立所需的触发条件，再往下推机制。按这层前提，你先说第一步？"
            next_action, ev = "listen", ["meta-intent:request_prereq"]
            deltas = []
        elif intent == "feynman":
            speech = "好，进入闭卷费曼复述！右侧微板书已遮罩，请凭记忆用大白话完整讲出前提、核心机制和失效边界。"
            next_action, ev = "listen", ["meta-intent:request_feynman"]
            deltas = []
            return {
                "speech": speech,
                "spoken_reply": speech,
                "boardAnchor": "闭卷费曼复述 · 讲透因果链",
                "board_anchor": "闭卷费曼复述 · 讲透因果链",
                "boardLines": [],
                "board_lines": [],
                "boardAction": {"lines": [], "revealIndex": 0, "highlightLineIndexes": [], "emphasisTerms": [], "strikeLineIndexes": [], "revealPlan": []},
                "revealPlan": [],
                "nextAction": next_action,
                "mode": "ask",
                "stateDirective": "feynman_closed_book",
                "state_directive": "feynman_closed_book",
                "expectedConcepts": expected,
                "partialHits": matched,
                "missingConcepts": missing,
                "errorType": "none",
                "errorGeneLabels": build_error_gene_labels(context=payload, error_type="none"),
                "scaffoldLevel": 1,
                "rStage": "R4",
                "masteryDeltas": deltas,
                "confidence": 0.92,
                "evidence": ev,
                "accepted": False,
                "replaced": False,
            }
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


# =========================================================================
# 4-Pass Adversarial Curriculum Compiler (Pass 1 -> Pass 2 -> Pass 3 -> Pass 4 Linter)
# =========================================================================

ADVERSARIAL_COMPILER_VERSION = "adversarial-compiler-v1"
COMPILER_TRAP_TYPES = frozenset({"reversed_causality", "concept_confusion", "keyword_stuffing"})

_YES_NO_CLOSED_RE = re.compile(
    r"(?:是不是|对不对|能否|能不能|可不可以|是否|会不会|行不行|有没有|对吗|可以吗|能吗|行吗|好不好)"
)
_OPEN_DEDUCTION_RE = re.compile(
    r"(?:为什么|为何|哪一步|哪里会|怎么|怎样|如何|什么原因|发生什么|会怎样|如何推导|导致什么|哪种故障|具体会|请推导|请说明|请分析)"
)
_COMPILER_STOP_TERMS = frozenset({
    "原理", "机制", "前提", "条件", "结果", "边界", "问题", "系统", "数据", "过程",
    "方法", "情况", "步骤", "原因", "方案", "策略", "实现", "使用", "操作", "核心",
    "基本", "主要", "场景", "故障", "异常", "逻辑", "影响", "导致", "触发", "失效",
})
_FLUFF_PREFIXES = ("大家好", "今天我们", "欢迎来到", "欢迎关注", "点赞", "收藏", "引言", "前言", "写在前面", "总结一下", "结语")


def _extract_compiler_source_text(payload: dict[str, Any]) -> str:
    """Gather raw 1500-4000 char article text or section-covered digest for compilation."""
    raw = str(
        payload.get("raw_text")
        or payload.get("material_text")
        or payload.get("markdown")
        or ""
    ).strip()
    if raw:
        return raw[:12000]
    sections = _normalize_plan_sections_input(payload)
    if sections:
        _titles, digest = _build_plan_material_digest(payload, budget_chars=6000)
        if digest:
            return digest
    excerpt = str(payload.get("material_excerpt") or "").strip()
    if excerpt:
        return excerpt[:12000]
    titles = as_str_list(payload.get("section_titles"), max_items=12)
    return "\n".join(f"## {t}" for t in titles)


def _split_article_blocks(raw_text: str, material_title: str) -> list[dict[str, str]]:
    """Split pasted plain text or Markdown into non-fluff causal candidate blocks."""
    lines = [ln.rstrip() for ln in str(raw_text or "").splitlines()]
    blocks: list[dict[str, str]] = []
    cur_title = ""
    cur_lines: list[str] = []

    def _flush() -> None:
        nonlocal cur_title, cur_lines
        body = " ".join(x.strip() for x in cur_lines if x.strip()).strip()
        if not body and not cur_title:
            return
        if body and any(body.startswith(p) for p in _FLUFF_PREFIXES) and len(body) < 90:
            cur_title, cur_lines = "", []
            return
        label = cur_title.strip() or _clip(re.split(r"[。！？!?；;\n]", body)[0], 22) or material_title
        blocks.append({"title": label, "body": body or label})
        cur_title, cur_lines = "", []

    for ln in lines:
        s = ln.strip()
        if not s:
            if len(" ".join(cur_lines)) >= 120:
                _flush()
            continue
        m_head = re.match(r"^(?:#{1,4}\s+|第\s*[0-9一二三四五六七八九十]+\s*[章节讲节部分][：:.\s]*|[0-9]+[、.]\s+)(.+)$", s)
        if m_head and len(s) <= 68:
            _flush()
            cur_title = m_head.group(1).strip()
            continue
        if any(s.startswith(p) for p in _FLUFF_PREFIXES) and len(s) < 60:
            continue
        cur_lines.append(s)
    _flush()

    if not blocks:
        return [{"title": material_title or "核心机制", "body": raw_text.strip() or material_title or "核心因果机制"}]
    return blocks


def _extract_key_clause(sentences: list[str], pattern: str, fallback: str, max_len: int = 44) -> str:
    regex = re.compile(pattern)
    for sent in sentences:
        if regex.search(sent) and len(sent.strip()) >= 6:
            return _clip(sent.strip(), max_len)
    return _clip(fallback, max_len)


def _extract_atomic_claim(clause: str, fallback: str) -> str:
    clean = re.sub(r"[`*_#>\[\]()（）「」《》]", " ", str(clause or "")).strip()
    clean = re.sub(r"^(因为|由于|如果|一旦|当|通过|利用|所以|因此|从而|导致|否则|但是|但是当)\s*", "", clean)
    part = re.split(r"[，,；;。！？!?：:]", clean)[0].strip()
    if len(part) < 4:
        part = clean
    return _clip(part or fallback, 18)


def compiler_pass1_causal_distiller_offline(payload: dict[str, Any]) -> list[dict[str, str]]:
    """Pass 1 (Offline Causal Distiller): extract 3-5 premise->mechanism->outcome->failure_boundary quadruples."""
    material_title = str(payload.get("material_title") or payload.get("course_name") or "核心机制").strip() or "核心机制"
    subject_category = str(payload.get("subject_category") or "").strip()
    pack = get_policy_pack(subject_category)
    focus_parts = [p.strip() for p in pack["focus"].split("、") if p.strip()] or ["前置约束", "核心机制", "边界条件"]

    try:
        req_steps = int(payload.get("max_steps") or 4)
    except (TypeError, ValueError):
        req_steps = 4
    target_count = max(3, min(5, req_steps))

    # Preserve explicit sections/section_titles coverage (e.g. first & tail chapters) when provided
    explicit_sections = _normalize_plan_sections_input(payload)
    raw_text = _extract_compiler_source_text(payload)
    if explicit_sections:
        chosen_titles = _derive_plan_sections(payload, target_count)
        ex_map = {s["title"]: s.get("excerpt") or "" for s in explicit_sections}
        blocks = [{"title": t, "body": ex_map.get(t, "") or t} for t in chosen_titles]
    else:
        all_blocks = _split_article_blocks(raw_text, material_title)
        if len(all_blocks) <= target_count:
            blocks = all_blocks
        else:
            # Score by causal richness while keeping opening & tail coverage
            causal_re = re.compile(r"因为|由于|导致|从而|前提|条件|如果|一旦|否则|失效|边界|并发|冲突|脏数据|退化|阻塞|覆盖|机制")
            scored = [
                (idx, len(causal_re.findall(b["body"])) * 3 + min(len(b["body"]) // 120, 4))
                for idx, b in enumerate(all_blocks)
            ]
            picks = {0, len(all_blocks) - 1}
            for idx, _sc in sorted(scored, key=lambda x: (-x[1], x[0])):
                if len(picks) >= target_count:
                    break
                picks.add(idx)
            blocks = [all_blocks[i] for i in sorted(picks)[:target_count]]

    # Pad to strict 3-5 hardcore nodes if source material is short
    pad_angles = [
        ("触发前提与资源约束", "高并发或写多读少负载下", "必须先确立不变量与状态顺序", "避免无效计算与状态漂移", "抽离并发前提后单线程直觉完全失灵"),
        ("核心时序与一致性机制", "存在多请求交错读写时", "严格按状态权威源先落库再失效副本", "压缩脏读窗口并保障最终一致", "顺序反转后并发读会将旧值永久回填"),
        ("边界失效与降级兜底", "遇到超时重试或网络分区异常时", "依赖幂等操作与超时熔断收口", "防止雪崩级联放大与重复副作用", "缺少幂等或边界限制会导致系统不可恢复"),
    ]
    while len(blocks) < 3:
        angle_idx = len(blocks) % len(pad_angles)
        a_title, a_prem, a_mech, a_out, a_fail = pad_angles[angle_idx]
        blocks.append({
            "title": f"{_clip(material_title, 14)} · {a_title}",
            "body": f"当{a_prem}，{a_mech}，从而{a_out}。否则{a_fail}。",
        })
    blocks = blocks[:5]

    chains: list[dict[str, str]] = []
    for idx, blk in enumerate(blocks):
        title = blk["title"].strip() or f"核心节点 {idx + 1}"
        body = blk["body"].strip()
        sents = [s.strip() for s in re.split(r"[。！？!?；;\n]+", body) if len(s.strip()) >= 5]
        focus = focus_parts[idx % len(focus_parts)]
        premise = _extract_key_clause(
            sents,
            r"当|如果|一旦|前提|条件|在.{1,12}(下|时|场景)|并发|高负载|写多读少|网络|请求",
            sents[0] if sents else f"在{focus}约束生效的运行前提下",
        )
        mechanism = _extract_key_clause(
            sents[1:] if len(sents) > 1 else sents,
            r"通过|利用|先.+再|采用|机制|保证|避免|因为|由于|核心|处理|控制",
            sents[min(1, len(sents) - 1)] if sents else f"通过{focus}控制状态流转顺序",
        )
        outcome = _extract_key_clause(
            sents,
            r"导致|从而|因此|所以|造成|使得|结果|保证|防止|降低|提升|出现",
            sents[-1] if sents else f"维持系统状态一致性与可预测性",
        )
        failure_boundary = _extract_key_clause(
            sents,
            r"否则|但是|失效|边界|反过来|如果先|超时|崩溃|脏数据|退化|死锁|雪崩|误判|冲突",
            f"一旦抽离前提或颠倒执行顺序，{focus}边界被击穿并引发异常退化",
        )
        chains.append({
            "chain_id": f"c{idx + 1}",
            "topic_label": _clip(title, 32),
            "premise": premise,
            "mechanism": mechanism,
            "outcome": outcome,
            "failure_boundary": failure_boundary,
            "evidence_snippet": _clip(body, 140),
        })
    return chains


def compiler_pass2_trap_miner_offline(causal_chains: list[dict[str, str]]) -> dict[str, list[dict[str, str]]]:
    """Pass 2 (Offline Adversarial Trap Miner): mine 3 vulnerability classes per causal chain."""
    traps_by_chain: dict[str, list[dict[str, str]]] = {}
    for ch in causal_chains:
        cid = ch["chain_id"]
        label = _clip(ch.get("topic_label") or "该机制", 16)
        premise = _clip(ch.get("premise") or "关键前置条件", 24)
        boundary = _clip(ch.get("failure_boundary") or "边界失效条件", 26)
        traps_by_chain[cid] = [
            {
                "type": "concept_confusion",
                "pattern": f"容易把「{label}」的表层现象与相邻概念混为一谈，误以为只靠单一技巧就能解决",
            },
            {
                "type": "reversed_causality",
                "pattern": f"抽掉「{premise}」或把执行顺序说反，忽略「{boundary}」处的崩溃链条",
            },
            {
                "type": "keyword_stuffing",
                "pattern": f"只背诵「{label}」相关术语名词，却讲不清触发前提如何一步步推导出最终异常",
            },
        ]
    return traps_by_chain


def _build_non_leaking_try_first_prompt(
    topic_label: str,
    premise: str,
    failure_boundary: str,
    rubric_claims: list[str],
    idx: int,
) -> str:
    """Synthesize a concrete anomaly-deduction try_first_prompt with zero yes/no phrasing and zero claim leaks."""
    claim_tokens = _extract_rubric_leak_tokens(rubric_claims)
    scenario_templates = [
        f"线上流量突发抖动时，系统在「场景 #{idx + 1}」中突然出现状态失真与延迟飙升。请推演：这一刻具体是在哪一步开始出问题的？触发异常的前置条件和内部传导链条是什么？",
        f"压测环境把请求并发拉高十倍后，「故障案例 #{idx + 1}」出现了偶发结果不一致且重试无法自愈的现象。请分析导致该现象的根因顺序以及边界失灵的精确环节。",
        f"工程评审中有人提出直接调换执行次序来省一次网络往返，上线后却触发了隐蔽的数据污染。请推演并发交错下具体会怎么一步步把旧状态写回，并说明为何该改法会崩？",
        f"当节点超时与重试同时发生时，原有单机直觉彻底失效。请拆解此刻真正起决定作用的前提约束是什么，以及打破该约束后系统具体会往哪个方向退化？",
        f"在极端读写比例失衡的真实流量下，朴素直觉方案反而让吞吐骤降。请从执行代价与状态冲突两个维度推演瓶颈究竟卡在哪个环节？",
    ]
    # Try building a domain-grounded prompt from premise/boundary only if it leaks zero rubric tokens and has no yes/no
    safe_premise = _clip(premise, 28)
    candidate = (
        f"假设线上处于「{safe_premise}」的真实运行环境，此时突然发生结果偏差或性能雪崩。"
        "请推演：问题具体是在哪一步被触发的？背后的前置约束与因果传导链条怎么成立？"
    )
    if (
        not _YES_NO_CLOSED_RE.search(candidate)
        and not any(tok in candidate.lower() for tok in claim_tokens)
        and len(safe_premise) >= 6
    ):
        return candidate
    return scenario_templates[idx % len(scenario_templates)]


def compiler_pass3_codegen_offline(
    causal_chains: list[dict[str, str]],
    traps_by_chain: dict[str, list[dict[str, str]]],
    material_title: str,
) -> list[dict[str, Any]]:
    """Pass 3 (Offline Curriculum Codegen): emit unified standard IR JSON nodes."""
    nodes: list[dict[str, Any]] = []
    for idx, ch in enumerate(causal_chains[:5]):
        cid = ch["chain_id"]
        label = ch.get("topic_label") or f"{material_title} 节点 {idx + 1}"
        premise = ch.get("premise") or "前提条件成立"
        mechanism = ch.get("mechanism") or "核心机制执行"
        outcome = ch.get("outcome") or "必然结果收束"
        boundary = ch.get("failure_boundary") or "前提破坏时触发失效边界"

        c1 = _extract_atomic_claim(premise, f"前提约束{idx + 1}")
        c2 = _extract_atomic_claim(mechanism, f"核心机制{idx + 1}")
        c3 = _extract_atomic_claim(boundary, f"失效边界{idx + 1}")
        # Deduplicate claims while keeping 2-3 atomic rubric points
        raw_claims: list[tuple[str, str]] = [
            (c1, f"说清触发前提：{premise}"),
            (c2, f"讲透核心机制：{mechanism}"),
            (c3, f"指明边界反例：{boundary}"),
        ]
        rubric_points: list[dict[str, str]] = []
        seen_norm: set[str] = set()
        for cl, logic in raw_claims:
            n_cl = _normalize_match_text(cl)
            if not n_cl or n_cl in seen_norm:
                continue
            seen_norm.add(n_cl)
            rubric_points.append({
                "id": f"p{len(rubric_points) + 1}",
                "claim": cl,
                "required_logic": _clip(logic, 56),
            })
        if len(rubric_points) < 2:
            rubric_points.append({
                "id": f"p{len(rubric_points) + 1}",
                "claim": _clip(f"因果边界推导{idx + 1}", 16),
                "required_logic": _clip(f"解释前提被破坏后如何导致：{outcome}", 56),
            })

        rubric_claims = [p["claim"] for p in rubric_points]
        slug = re.sub(r"[^0-9a-zA-Z]+", "-", label).strip("-").lower()[:24]
        node_id = f"node-{idx + 1}" + (f"-{slug}" if slug else "")
        try_prompt = _build_non_leaking_try_first_prompt(label, premise, boundary, rubric_claims, idx)
        board_lines = [
            f"前提：{_clip(premise, 36)}",
            f"机制：{_clip(mechanism, 36)}",
            f"结果：{_clip(outcome, 36)}",
            f"失效边界：{_clip(boundary, 34)}",
        ]
        traps = traps_by_chain.get(cid) or [
            {"type": "concept_confusion", "pattern": "混淆表层现象与底层约束"},
            {"type": "reversed_causality", "pattern": "抽离前提条件导致因果倒置"},
            {"type": "keyword_stuffing", "pattern": "仅堆砌名词未讲清推导链条"},
        ]
        r5_twist = (
            f"压力反转测试：如果现在强行打破「{_clip(premise, 22)}」这一前提，"
            f"原有结论具体会在哪一步翻转？系统会暴露什么新故障？"
        )
        nodes.append({
            "node_id": node_id,
            "hidden_topic_label": label,
            "try_first_prompt": try_prompt,
            "board_lines": board_lines[:5],
            "rubric_points": rubric_points[:4],
            "common_traps": traps[:3],
            "r5_verify_twist": r5_twist,
        })
    return nodes


def _extract_rubric_leak_tokens(claims: list[str]) -> list[str]:
    """Extract distinctive core answer terms from rubric_points claims for Pass 4 anti-leakage lint."""
    tokens: list[str] = []
    for cl in claims:
        raw = str(cl or "").strip()
        if not raw:
            continue
        low_full = raw.lower()
        if len(raw) >= 2 and raw not in _COMPILER_STOP_TERMS and low_full not in tokens:
            tokens.append(low_full)
        # Split into meaningful sub-terms (e.g. Chinese 2-6 char phrases or English identifiers >= 3 chars)
        for seg in re.findall(r"[A-Za-z][A-Za-z0-9_-]{2,}|[\u4e00-\u9fa5]{2,8}", raw):
            seg_low = seg.lower()
            if seg not in _COMPILER_STOP_TERMS and seg_low not in _COMPILER_STOP_TERMS and seg_low not in tokens:
                tokens.append(seg_low)
    return tokens


def sanitize_compiled_node(raw_node: Any, idx: int) -> dict[str, Any]:
    """Coerce a raw LLM/offline IR node into canonical field structure without mutating defects away before Linter."""
    d = raw_node if isinstance(raw_node, dict) else {}
    node_id = str(d.get("node_id") or f"node-{idx + 1}").strip() or f"node-{idx + 1}"
    hidden_label = str(d.get("hidden_topic_label") or d.get("title") or "").strip()
    try_prompt = str(d.get("try_first_prompt") or d.get("probe_question") or "").strip()
    board_lines = as_str_list(d.get("board_lines") if d.get("board_lines") is not None else d.get("boardLines"), max_items=10)

    raw_rubric = d.get("rubric_points")
    rubric_points: list[dict[str, str]] = []
    if isinstance(raw_rubric, list):
        for r_idx, rp in enumerate(raw_rubric):
            if isinstance(rp, dict):
                claim = str(rp.get("claim") or "").strip()
                logic = str(rp.get("required_logic") or "").strip()
                pid = str(rp.get("id") or f"p{r_idx + 1}").strip() or f"p{r_idx + 1}"
                if claim or logic:
                    rubric_points.append({"id": pid, "claim": claim, "required_logic": logic})
            elif isinstance(rp, str) and rp.strip():
                rubric_points.append({"id": f"p{r_idx + 1}", "claim": rp.strip(), "required_logic": f"讲清「{rp.strip()}」的因果逻辑"})

    raw_traps = d.get("common_traps")
    common_traps: list[dict[str, str]] = []
    if isinstance(raw_traps, list):
        for tr in raw_traps[:6]:
            if isinstance(tr, dict):
                ttype = str(tr.get("type") or "concept_confusion").strip()
                if ttype not in COMPILER_TRAP_TYPES:
                    ttype = "concept_confusion"
                pattern = str(tr.get("pattern") or "").strip()
                if pattern:
                    common_traps.append({"type": ttype, "pattern": pattern})
            elif isinstance(tr, str) and tr.strip():
                common_traps.append({"type": "concept_confusion", "pattern": tr.strip()})

    r5_twist = str(d.get("r5_verify_twist") or "").strip()
    return {
        "node_id": node_id,
        "hidden_topic_label": hidden_label,
        "try_first_prompt": try_prompt,
        "board_lines": board_lines,
        "rubric_points": rubric_points,
        "common_traps": common_traps,
        "r5_verify_twist": r5_twist,
    }


def lint_compiled_node(node: dict[str, Any]) -> list[dict[str, str]]:
    """Pass 4 (Zero-Token Pedagogy Linter): statically validate one IR node against all 3 redline rules."""
    issues: list[dict[str, str]] = []
    prompt = str(node.get("try_first_prompt") or "").strip()
    rubric_points = node.get("rubric_points") if isinstance(node.get("rubric_points"), list) else []
    board_lines = node.get("board_lines") if isinstance(node.get("board_lines"), list) else []

    if not str(node.get("node_id") or "").strip() or not str(node.get("hidden_topic_label") or "").strip():
        issues.append({"code": "missing_required_fields", "detail": "缺少 node_id 或 hidden_topic_label"})
    if not prompt:
        issues.append({"code": "missing_try_first_prompt", "detail": "缺少 try_first_prompt"})
    if not str(node.get("r5_verify_twist") or "").strip():
        issues.append({"code": "missing_r5_verify_twist", "detail": "缺少 r5_verify_twist 前提反转压测题"})

    # Rule 1: Closed yes/no question check
    if prompt:
        has_closed_marker = bool(_YES_NO_CLOSED_RE.search(prompt))
        ends_with_ma = bool(re.search(r"吗[？?]?$", prompt)) and not bool(_OPEN_DEDUCTION_RE.search(prompt))
        if has_closed_marker or ends_with_ma:
            issues.append({
                "code": "closed_yes_no_prompt",
                "detail": "try_first_prompt 包含封闭是非题措辞（是不是/对不对/能否/是否/吗），必须改为故障或异常推演题",
            })

    # Rule 2: Anti-leakage of rubric_points core answer terms inside try_first_prompt
    claims = [str(p.get("claim") or "").strip() for p in rubric_points if isinstance(p, dict)]
    if prompt and claims:
        prompt_low = prompt.lower()
        leaked: list[str] = []
        for cl in claims:
            cl_low = cl.lower()
            if len(cl) >= 2 and cl not in _COMPILER_STOP_TERMS and cl_low in prompt_low:
                leaked.append(cl)
                continue
            for sub in _extract_rubric_leak_tokens([cl]):
                if len(sub) >= 3 and sub in prompt_low:
                    leaked.append(sub)
                    break
        if leaked:
            issues.append({
                "code": "prompt_leaks_rubric",
                "detail": f"try_first_prompt 提前泄露了 rubric_points 核心答案词：{', '.join(leaked[:3])}",
            })

    # Rule 3: rubric_points count must be 2-4, and board_lines must be 1-5 (non-empty and <= 5)
    valid_rubrics = [
        p for p in rubric_points
        if isinstance(p, dict) and str(p.get("id") or "").strip() and str(p.get("claim") or "").strip() and str(p.get("required_logic") or "").strip()
    ]
    if len(rubric_points) < 2 or len(rubric_points) > 4 or len(valid_rubrics) != len(rubric_points):
        issues.append({
            "code": "rubric_count_out_of_bounds",
            "detail": f"rubric_points 数量必须严格在 2–4 条且包含 id/claim/required_logic（当前 {len(rubric_points)} 条）",
        })

    non_empty_board = [str(ln).strip() for ln in board_lines if str(ln).strip()]
    if len(non_empty_board) == 0 or len(non_empty_board) > 5:
        issues.append({
            "code": "board_lines_out_of_bounds",
            "detail": f"board_lines 不能为空且不得超过 5 行（当前 {len(non_empty_board)} 行）",
        })

    return issues


def lint_compiled_nodes(nodes: list[dict[str, Any]]) -> dict[str, Any]:
    """Run Pass 4 zero-token static Pedagogy Linter across all compiled IR nodes."""
    issues_by_node: dict[str, list[dict[str, str]]] = {}
    all_issues: list[dict[str, str]] = []
    node_count_ok = 3 <= len(nodes) <= 5
    if not node_count_ok:
        all_issues.append({
            "node_id": "__plan__",
            "code": "node_count_out_of_bounds",
            "detail": f"微课节点数必须严格在 3–5 个之间（当前 {len(nodes)} 个）",
        })
    for idx, node in enumerate(nodes):
        nid = str(node.get("node_id") or f"node-{idx + 1}")
        node_issues = lint_compiled_node(node)
        if node_issues:
            issues_by_node[nid] = node_issues
            for iss in node_issues:
                all_issues.append({"node_id": nid, **iss})
    return {
        "passed": node_count_ok and not issues_by_node,
        "node_count_ok": node_count_ok,
        "issues_by_node": issues_by_node,
        "all_issues": all_issues,
    }


def repair_compiled_node_deterministic(
    node: dict[str, Any],
    fallback_node: dict[str, Any] | None = None,
    idx: int = 0,
) -> dict[str, Any]:
    """Guarantee a Pass-4 lint-clean IR node deterministically after LLM rewrite or in offline mode."""
    repaired = sanitize_compiled_node(node, idx)
    fb = fallback_node or {}

    if not repaired["hidden_topic_label"]:
        repaired["hidden_topic_label"] = str(fb.get("hidden_topic_label") or f"核心考点 {idx + 1}")

    # Enforce 2-4 valid rubric_points
    clean_rp: list[dict[str, str]] = []
    for r_idx, rp in enumerate(repaired["rubric_points"][:4]):
        claim = str(rp.get("claim") or "").strip()
        if not claim:
            continue
        logic = str(rp.get("required_logic") or "").strip() or f"用因果链讲清「{claim}」的前置与机制"
        clean_rp.append({"id": f"p{len(clean_rp) + 1}", "claim": _clip(claim, 20), "required_logic": _clip(logic, 60)})
    fb_rps = fb.get("rubric_points") if isinstance(fb.get("rubric_points"), list) else []
    for rp in fb_rps:
        if len(clean_rp) >= 2:
            break
        if isinstance(rp, dict) and rp.get("claim"):
            clean_rp.append({
                "id": f"p{len(clean_rp) + 1}",
                "claim": _clip(str(rp["claim"]), 20),
                "required_logic": _clip(str(rp.get("required_logic") or "说明触发前提与推导链条"), 60),
            })
    while len(clean_rp) < 2:
        n = len(clean_rp) + 1
        clean_rp.append({
            "id": f"p{n}",
            "claim": f"核心因果要件{n}",
            "required_logic": "说清触发前提条件、内部机制以及打破边界时的异常结果",
        })
    repaired["rubric_points"] = clean_rp[:4]

    # Enforce 3-5 board_lines (non-empty and <= 5)
    board = [ln.strip() for ln in repaired["board_lines"] if ln.strip()][:5]
    if not board:
        board = [str(ln).strip() for ln in (fb.get("board_lines") or []) if str(ln).strip()][:5]
    if not board:
        board = [
            f"核心要点 1：{repaired['rubric_points'][0]['claim']}",
            f"核心要点 2：{repaired['rubric_points'][1]['claim']}",
            "检验方式：先推演异常发生环节，再反转前提验证边界",
        ]
    repaired["board_lines"] = board[:5]

    if not repaired["common_traps"]:
        repaired["common_traps"] = list(fb.get("common_traps") or [
            {"type": "concept_confusion", "pattern": "混淆表层现象与底层约束"},
            {"type": "reversed_causality", "pattern": "颠倒前提条件与结果方向"},
            {"type": "keyword_stuffing", "pattern": "只背术语名词却无法推导机制"},
        ])[:3]

    if not repaired["r5_verify_twist"]:
        repaired["r5_verify_twist"] = str(
            fb.get("r5_verify_twist")
            or "压力反转测试：如果把当前最核心的运行前提抽掉，原有结论会在哪一步崩溃？"
        )

    # Fix closed yes/no or leaking try_first_prompt
    cur_issues = {iss["code"] for iss in lint_compiled_node(repaired)}
    if cur_issues & {"closed_yes_no_prompt", "prompt_leaks_rubric", "missing_try_first_prompt"}:
        claims = [p["claim"] for p in repaired["rubric_points"]]
        repaired["try_first_prompt"] = _build_non_leaking_try_first_prompt(
            repaired["hidden_topic_label"],
            "",
            "",
            claims,
            idx,
        )
    return repaired


def build_compiler_pass1_messages(payload: dict[str, Any]) -> tuple[str, list[dict[str, str]]]:
    """Pass 1 LLM prompt: Causal Distiller."""
    title = str(payload.get("material_title") or payload.get("course_name") or "技术资料").strip()
    source_text = _extract_compiler_source_text(payload)[:6000]
    sys_prompt = (
        "你是【对抗式教研编译器 · Pass 1 因果骨架提取器（Causal Distiller）】。\n"
        "职责：彻底剥离文章寒暄、背景套话与装饰性案例，只提取 3–5 条最硬核的因果链四元组。\n"
        "只输出严格 JSON，禁止 Markdown 代码块与 <think>：\n"
        '{"causal_chains":[{"chain_id":"c1","topic_label":"章节或考点名","premise":"前提条件","mechanism":"核心机制","outcome":"必然结果","failure_boundary":"失效边界"}]}'
    )
    user_msg = f"资料标题：《{title}》\n资料原文：\n{source_text}\n请提取 3–5 条硬核因果链四元组 JSON。"
    return sys_prompt, [{"role": "user", "content": user_msg}]


def build_compiler_pass2_messages(
    causal_chains: list[dict[str, str]],
    material_title: str,
) -> tuple[str, list[dict[str, str]]]:
    """Pass 2 LLM prompt: Adversarial Trap Miner."""
    sys_prompt = (
        "你是【对抗式教研编译器 · Pass 2 对抗性陷阱挖掘器（Adversarial Trap Miner）】。\n"
        "针对每条因果链，反推 3 类人类高危认知漏洞：\n"
        "1）concept_confusion（易混直觉：最容易把 A 错当成 B）；\n"
        "2）reversed_causality（反向因果 / 缺前提谬误：抽掉并发、网络或边界前提后在哪一步崩溃）；\n"
        "3）keyword_stuffing（关键词装懂话术：只背术语没真懂的人会怎么糊弄）。\n"
        "只输出严格 JSON，禁止 <think>：\n"
        '{"traps":[{"chain_id":"c1","common_traps":[{"type":"concept_confusion","pattern":"..."},{"type":"reversed_causality","pattern":"..."},{"type":"keyword_stuffing","pattern":"..."}]}]}'
    )
    user_msg = f"资料：《{material_title}》\nPass 1 因果链：\n{json.dumps(causal_chains, ensure_ascii=False)}"
    return sys_prompt, [{"role": "user", "content": user_msg}]


def build_compiler_pass3_messages(
    causal_chains: list[dict[str, str]],
    traps_by_chain: dict[str, list[dict[str, str]]],
    material_title: str,
) -> tuple[str, list[dict[str, str]]]:
    """Pass 3 LLM prompt: Curriculum Codegen emitting strict 7-field IR JSON."""
    sys_prompt = (
        "你是【对抗式教研编译器 · Pass 3 可运行节点合成器（Curriculum Codegen）】。\n"
        "把因果链与对抗陷阱合成为 3–5 个标准教学节点 IR JSON。\n"
        "铁律：\n"
        "1）try_first_prompt 必须是不剧透核心术语的具体故障/异常推演题，严禁使用“是不是/对不对/能否/是否/会不会”等封闭是非题，严禁提前泄露 rubric_points 里的核心答案词；\n"
        "2）board_lines 必须为 3–5 行极简代码片段、时序或因果骨架；\n"
        "3）rubric_points 必须严格为 2–4 条原子因果要件（含 id/claim/required_logic）；\n"
        "4）严禁输出 <think> 或 JSON 以外文字。\n"
        '严格 JSON 格式：{"nodes":[{"node_id":"node-1","hidden_topic_label":"隐藏考点名","try_first_prompt":"故障推演题",'
        '"board_lines":["行1","行2","行3"],"rubric_points":[{"id":"p1","claim":"原子要件","required_logic":"判定逻辑"}],'
        '"common_traps":[{"type":"reversed_causality|concept_confusion|keyword_stuffing","pattern":"典型错因"}],'
        '"r5_verify_twist":"答对后的前提反转压力测试题"}]}'
    )
    user_msg = (
        f"资料：《{material_title}》\n"
        f"因果链：{json.dumps(causal_chains, ensure_ascii=False)}\n"
        f"对抗陷阱：{json.dumps(traps_by_chain, ensure_ascii=False)}"
    )
    return sys_prompt, [{"role": "user", "content": user_msg}]


def build_compiler_pass4_repair_messages(
    defective_nodes: list[dict[str, Any]],
    issues_by_node: dict[str, list[dict[str, str]]],
) -> tuple[str, list[dict[str, str]]]:
    """Pass 4 targeted local rewrite prompt for defective IR nodes (max 1 retry)."""
    sys_prompt = (
        "你是【对抗式教研编译器 · Pass 4 局部修复器】。\n"
        "下列节点未通过 Pedagogy Linter 静态门禁，请严格按缺陷报告局部重写这些节点：\n"
        "1）彻底消除封闭是非题（是不是/对不对/能否/是否）；\n"
        "2）彻底清除 try_first_prompt 中提前泄露的 rubric_points 核心答案词；\n"
        "3）确保 rubric_points 严格 2–4 条且 board_lines 严格 3–5 行。\n"
        '只输出严格 JSON：{"nodes":[...]}，禁止 <think>。'
    )
    user_msg = (
        f"待修复节点：{json.dumps(defective_nodes, ensure_ascii=False)}\n"
        f"Linter 缺陷报告：{json.dumps(issues_by_node, ensure_ascii=False)}"
    )
    return sys_prompt, [{"role": "user", "content": user_msg}]


def assemble_compiled_plan(
    nodes: list[dict[str, Any]],
    payload: dict[str, Any],
    *,
    source: str,
    compiler_trace: dict[str, Any],
) -> dict[str, Any]:
    """Build unified /v1/lesson/plan response with both strict IR `nodes` and backward-compatible `steps`."""
    subject_category = str(payload.get("subject_category") or "计算机与编程").strip() or "计算机与编程"
    material_title = str(payload.get("material_title") or payload.get("course_name") or "未命名资料").strip() or "未命名资料"
    verify_kind = "predict_then_verify" if subject_category in STRICT_CATEGORIES else "verbal_recap"

    steps: list[dict[str, Any]] = []
    for idx, node in enumerate(nodes):
        label = str(node.get("hidden_topic_label") or f"核心节点 {idx + 1}")
        rubrics = node.get("rubric_points") if isinstance(node.get("rubric_points"), list) else []
        key_concepts = [str(rp.get("claim") or "").strip() for rp in rubrics if isinstance(rp, dict) and str(rp.get("claim") or "").strip()][:4]
        if len(key_concepts) < 2:
            key_concepts = [f"核心前提{idx + 1}", f"边界约束{idx + 1}"]
        spoken_title = make_speech_friendly(_clip(label, 14), "这一步核心", 14)
        first_claim = make_speech_friendly(_clip(key_concepts[0], 16), "核心前提", 16)
        explain_seed = make_speech_friendly(
            f"{spoken_title}先聚焦{first_claim}的触发因果，再通过故障场景核对边界。",
            "这一节先拆清触发前提与核心因果，再验证边界。",
        )
        verify_action = make_speech_friendly(
            "先让你推演异常结果，再反转前提做压力核对。",
            "先推演异常，再做前提反转核对。",
        )
        traps = node.get("common_traps") if isinstance(node.get("common_traps"), list) else []
        wrong_answers = [str(t.get("pattern") or "").strip() for t in traps if isinstance(t, dict) and str(t.get("pattern") or "").strip()][:3]
        steps.append({
            "index": idx,
            "node_id": node["node_id"],
            "title": label,
            "hidden_topic_label": label,
            "goal": f"能不靠死记硬背讲透「{label}」的核心因果与失效边界",
            "mode": "explain" if idx == 0 else "ask",
            "explain_seed": explain_seed,
            "key_concepts": key_concepts,
            "probe_question": node["try_first_prompt"],
            "try_first_prompt": node["try_first_prompt"],
            "board_lines": list(node.get("board_lines") or []),
            "rubric_points": list(rubrics),
            "common_traps": list(traps),
            "common_wrong_answers": wrong_answers or ["只背术语未讲清因果", "忽略前置约束导致因果倒置"],
            "r5_verify_twist": node.get("r5_verify_twist") or "",
            "verify_kind": verify_kind,
            "verify_action": verify_action,
            "verify_predictions": _build_step_verify_predictions(
                title=label,
                key_concepts=key_concepts,
                subject_category=subject_category,
            ),
        })

    prerequisite_chain: list[dict[str, str]] = []
    if nodes:
        prerequisite_chain.append({
            "node_id": f"{nodes[0]['node_id']}-premise",
            "label": _clip(f"{nodes[0]['hidden_topic_label']}的触发前提", 24),
            "why_needed": "抽离这层前提后，后续每一步推理都会落入单机/表层直觉误区",
        })
    if len(nodes) > 1:
        prerequisite_chain.append({
            "node_id": f"{nodes[1]['node_id']}-mechanism",
            "label": _clip(f"{nodes[1]['hidden_topic_label']}的核心机制", 24),
            "why_needed": "这是整篇资料最容易发生因果倒置与关键词装懂的枢纽",
        })
        prerequisite_chain.append({
            "node_id": f"{nodes[-1]['node_id']}-boundary",
            "label": _clip(f"{nodes[-1]['hidden_topic_label']}的失效边界", 24),
            "why_needed": "只有经得起前提反转压测，才算真正掌握而不是背诵措辞",
        })

    misconceptions = [
        str(t.get("pattern") or "")
        for n in nodes[:3]
        for t in (n.get("common_traps") or [])[:1]
        if isinstance(t, dict) and t.get("pattern")
    ] or ["只背术语不讲因果", "抽离前提导致因果倒置"]

    return {
        "schemaVersion": LESSON_PLAN_SCHEMA_VERSION,
        "compiler_version": ADVERSARIAL_COMPILER_VERSION,
        "source": source,
        "material_title": material_title,
        "subject_category": subject_category,
        "nodes": nodes,
        "compiler_trace": compiler_trace,
        "goals": [s["goal"] for s in steps],
        "prerequisite_chain": prerequisite_chain,
        "misconceptions": misconceptions,
        "predict_questions": [n["r5_verify_twist"] for n in nodes[:3]],
        "verify_steps": [
            "先通过不剧透核心术语的 Try-First 故障推演暴露盲区",
            "答对后追加 r5_verify_twist 前提反转压力测试",
        ],
        "steps": steps,
    }


def compile_lesson_plan_offline(payload: dict[str, Any]) -> dict[str, Any]:
    """Run all 4 Passes deterministically offline (zero API Key, guaranteed Pass 4 lint-clean)."""
    material_title = str(payload.get("material_title") or payload.get("course_name") or "未命名资料").strip() or "未命名资料"
    chains = compiler_pass1_causal_distiller_offline(payload)
    traps = compiler_pass2_trap_miner_offline(chains)
    raw_nodes = compiler_pass3_codegen_offline(chains, traps, material_title)
    lint_before = lint_compiled_nodes(raw_nodes)
    repaired_nodes = [
        repair_compiled_node_deterministic(n, n, idx) if n["node_id"] in lint_before["issues_by_node"] else n
        for idx, n in enumerate(raw_nodes)
    ]
    lint_after = lint_compiled_nodes(repaired_nodes)
    trace = {
        "passes": [
            {"id": "pass1_causal_distiller", "status": "ok", "mode": "deterministic", "chains": len(chains)},
            {"id": "pass2_trap_miner", "status": "ok", "mode": "deterministic", "trap_groups": len(traps)},
            {"id": "pass3_codegen", "status": "ok", "mode": "deterministic", "nodes": len(repaired_nodes)},
            {
                "id": "pass4_pedagogy_linter",
                "status": "passed" if lint_after["passed"] else "repaired",
                "mode": "deterministic",
                "initial_issues": len(lint_before["all_issues"]),
                "rewrite_attempts": 1 if lint_before["all_issues"] else 0,
                "final_passed": lint_after["passed"],
            },
        ],
        "node_count": len(repaired_nodes),
        "lint_passed": lint_after["passed"],
        "rewrite_attempts": 1 if lint_before["all_issues"] else 0,
    }
    return assemble_compiled_plan(repaired_nodes, payload, source="rule-based-fallback", compiler_trace=trace)


def build_lesson_plan(payload: dict[str, Any]) -> dict[str, Any]:
    """Deterministic 4-Pass Adversarial Curriculum Compiler fallback (always succeeds, Pass 4 lint-clean)."""
    return compile_lesson_plan_offline(payload)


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
        match = re.search(r'"(?:spoken_reply|speech)"\s*:\s*"', self._clean_raw)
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
