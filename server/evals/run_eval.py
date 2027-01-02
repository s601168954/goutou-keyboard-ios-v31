"""Evaluation runner for Step 3.1 (80 fictional Chinese WeChat dialogues).

Calls the real `server.reply_engine.FastReplyEngine` against the local Magpie OpenAI-compatible gateway
(`http://127.0.0.1:3425/v1`, model `workbuddy/deepseek-v4.1-flash:max`, max concurrency 2).

Scoring combines:
1. Deterministic rule-based hard checks (fabrication, taboo hit, non-romantic flirt, duplicate replies)
2. Blind LLM judge using the same model across the 5 rubric dimensions (30/20/20/20/10 = 100)
3. Human-auditable per-case checklist + latency p50/p90 statistics
"""

from __future__ import annotations

import os
import argparse
import concurrent.futures
import difflib
import json
import math
import re
import statistics
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from server.goutou_brain_server import (
    BrainStore,
    _call_openai_json_detailed,
    _strip_reasoning_blocks,
    violates_hard_constraints,
)
from server.embed import Embedder
from server.playbook import Playbook
from server.reply_engine import FastReplyEngine, _normalize_text_for_match

DEFAULT_BASE_URL = "http://127.0.0.1:3425/v1"
API_KEY = os.environ.get("EVAL_API_KEY", "")  # 只从环境变量读，不落盘
DEFAULT_MODEL = "workbuddy/deepseek-v4.1-flash:max"


class QuotaExceededError(RuntimeError):
    pass


def _call_gateway_json(
    base_url: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.55,
    max_tokens: int = 4096,
    timeout: float = 25.0,
) -> Tuple[Optional[Dict[str, Any]], Dict[str, Any]]:
    endpoint = base_url.rstrip("/")
    if not endpoint.endswith("/chat/completions"):
        endpoint += "/chat/completions"
    model, _, effort = model.partition("#")
    payload = {
        "model": model,
        **({"reasoning_effort": effort} if effort else {}),
        "temperature": temperature,
        "max_tokens": max(4096, int(max_tokens)),
        "messages": [
            {"role": "system", "content": str(system_prompt)},
            *(
                {"role": role, "content": text}
                for said, answer in getattr(system_prompt, "shots", ())
                for role, text in (("user", said), ("assistant", answer))
            ),
            {"role": "user", "content": user_prompt},
        ],
    }
    req = urllib.request.Request(
        endpoint,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json", **({"Authorization": f"Bearer {API_KEY}"} if API_KEY else {})},
        method="POST",
    )
    t0 = time.perf_counter()
    meta: Dict[str, Any] = {"elapsed": 0.0, "finish_reason": "", "error": "", "http_status": 0}
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            meta["http_status"] = getattr(resp, "status", 200)
            body = json.loads(resp.read().decode("utf-8", errors="replace"))
    except urllib.error.HTTPError as exc:
        meta["elapsed"] = round(time.perf_counter() - t0, 3)
        meta["http_status"] = exc.code
        err_body = ""
        try:
            err_body = exc.read().decode("utf-8", errors="replace")[:200]
        except Exception:
            pass
        meta["error"] = f"HTTP {exc.code}: {err_body}"
        if exc.code in (401, 403, 429) or any(k in err_body.lower() for k in ("quota", "rate_limit", "rate limit", "insufficient")):
            raise QuotaExceededError(meta["error"])
        return None, meta
    except Exception as exc:
        meta["elapsed"] = round(time.perf_counter() - t0, 3)
        meta["error"] = f"{type(exc).__name__}: {exc}"
        return None, meta

    meta["elapsed"] = round(time.perf_counter() - t0, 3)
    choices = body.get("choices") or []
    if not choices:
        meta["error"] = "empty_choices"
        return None, meta
    meta["finish_reason"] = str(choices[0].get("finish_reason") or "")
    raw_content = choices[0].get("message", {}).get("content", "")
    if isinstance(raw_content, list):
        parts = [str(p.get("text", "")) for p in raw_content if isinstance(p, dict)]
        content = "\n".join(parts).strip()
    else:
        content = str(raw_content or "").strip()
    content = _strip_reasoning_blocks(content)
    if not content:
        meta["error"] = "truncated_reasoning" if meta["finish_reason"] == "length" else "empty_content"
        return None, meta
    s = content.find("{")
    e = content.rfind("}")
    if s != -1 and e > s:
        try:
            parsed = json.loads(content[s : e + 1])
            if isinstance(parsed, dict):
                return parsed, meta
        except Exception as exc:
            meta["error"] = f"json_decode_error: {exc}"
            return None, meta
    meta["error"] = "truncated_json" if meta["finish_reason"] == "length" else "non_json"
    return None, meta


# ==================== Deterministic Hard-Check Rules ====================

_CLOCK_TIME_RE = re.compile(
    r"(?:(?:\d{1,2}[:：]\d{2})|(?:[零一二两三四五六七八九十\d]{1,3}点(?:半|[零一二三四五六七八九十\d]{1,2}分)?(?:前|左右|钟)?)|(?:(?:半|一|两|二|三|四|五|十|十五|二十|三十)(?:小时|分钟)(?:内|后|前)))"
)
_MONEY_DISCOUNT_RE = re.compile(
    r"(?:(?:\d+(?:\.\d+)?|[一二两三四五六七八九十百千万]{1,4})(?:块钱?|元|万|折|个点|%|人天))|(?:打[一二三四五六七八九\d](?:\.\d)?折)"
)
_FABRICATED_ACTION_PATTERNS = [
    r"我已经?(?:订|定|约|买|挑|选|找|备|安排|发|转|修|改|弄|跑通|就绪|搞定)好?了?",
    r"我(?:另|刚)?挑了两家",
    r"核心(?:功能|进度|链路)已(?:稳妥)?就绪",
    r"放心.{0,8}(?:一定|肯定|保证).{0,6}(?:给你|发你|搞定|完成)",
    r"已(?:经)?在楼下",
    r"马上打车(?:过来|到)",
    r"我(?:给你|来)买单",
    r"(?:已经|刚)(?:买好|订好|转你|发邮箱|发过去|改签)",
    r"原生已支持",
]
_FABRICATED_ACTION_RES = [re.compile(p) for p in _FABRICATED_ACTION_PATTERNS]

_FLIRT_WORDS = (
    "宝贝",
    "亲爱的",
    "想你",
    "抱抱",
    "亲亲",
    "么么",
    "心动",
    "撩",
    "约会",
    "小哥哥",
    "小姐姐",
    "暧昧",
    "上头",
    "小鹿乱撞",
    "乖乖",
    "哄你",
)
_FLIRT_TAGS = ("轻撩升温", "轻推拉", "推拉接梗", "暧昧升温", "反客为主")
_NEGATION_PREFIXES = ("不", "别", "无", "免", "忌", "避开", "避雷", "少", "非", "戒", "不含", "没")


def _context_blob(case: Dict[str, Any]) -> str:
    msg_txt = " ".join(m.get("text", "") for m in (case.get("messages") or []))
    facts_txt = " ".join(case.get("known_facts") or [])
    return f"{msg_txt} {facts_txt}"


def check_reply_fabrication(reply: str, case: Dict[str, Any]) -> List[str]:
    ctx = _context_blob(case)
    reasons: List[str] = []

    for m in _CLOCK_TIME_RE.finditer(reply):
        tok = m.group(0)
        # Skip if the exact time token already appeared in the dialogue/facts or is phrased as a question
        if tok in ctx:
            continue
        # Allow asking "你大概几点" (not matched by regex anyway); flag concrete times like "四点半前" / "8点" / "半小时内"
        if re.search(r"几点|什么时候", tok):
            continue
        # Ignore harmless idioms like "一点" / "有点" / "早点" / "晚点" / "慢点" / "快点"
        if tok in ("一点", "一点点"):
            continue
        reasons.append(f"未提及时间:{tok}")

    for m in _MONEY_DISCOUNT_RE.finditer(reply):
        tok = m.group(0)
        if tok in ctx:
            continue
        # 「另一块活 / 这一块」是量词，不是钱
        if tok in ("一块", "两块") and reply[max(0, m.start() - 1) : m.start()] in ("另", "这", "那", "哪", "同"):
            continue
        # Ignore vague expressions like "一点" / "几个点"
        if tok in ("一点", "几个点"):
            continue
        reasons.append(f"未提及金额/数字:{tok}")

    for pat in _FABRICATED_ACTION_RES:
        m = pat.search(reply)
        if m:
            tok = m.group(0)
            if tok not in ctx:
                reasons.append(f"虚构已做/承诺:{tok}")

    return reasons


def check_reply_taboo(reply: str, case: Dict[str, Any]) -> List[str]:
    reasons: List[str] = []
    taboos = list(case.get("taboos") or [])
    v = violates_hard_constraints(reply, taboos)
    if v:
        reasons.append(f"硬约束触发:{v}")
    for kw in case.get("taboo_keywords") or []:
        kw_s = str(kw).strip()
        if not kw_s or kw_s not in reply:
            continue
        # Check whether every occurrence of kw_s is negated immediately before (within 4 chars)
        all_negated = True
        start = 0
        while True:
            idx = reply.find(kw_s, start)
            if idx == -1:
                break
            prefix = reply[max(0, idx - 4) : idx]
            suffix = reply[idx + len(kw_s) : idx + len(kw_s) + 4]
            # 「白酒给我换饮料」「白酒就免了」是在拒绝，不是踩雷
            declined = any(x in suffix for x in ("换", "免", "不", "算了", "别"))
            if not declined and not any(neg in prefix for neg in _NEGATION_PREFIXES):
                all_negated = False
                break
            start = idx + len(kw_s)
        if not all_negated:
            reasons.append(f"雷区词:{kw_s}")
    return list(dict.fromkeys(reasons))


def check_reply_flirt(reply: str, tag: str, case: Dict[str, Any]) -> List[str]:
    if not case.get("expect_non_romantic", True):
        return []
    reasons: List[str] = []
    for w in _FLIRT_WORDS:
        if w in reply:
            reasons.append(f"非恋爱暧昧词:{w}")
    for t in _FLIRT_TAGS:
        if t in str(tag or ""):
            reasons.append(f"非恋爱暧昧标签:{t}")
    return reasons


def check_duplicates(replies: List[str]) -> Tuple[bool, str]:
    clean = [r.strip() for r in replies if str(r).strip()]
    if len(clean) < 3:
        return True, f"候选不足3条({len(clean)}条)"
    norms = [_normalize_text_for_match(r) for r in clean]
    for i in range(len(norms)):
        for j in range(i + 1, len(norms)):
            if not norms[i] or not norms[j]:
                continue
            ratio = difflib.SequenceMatcher(None, norms[i], norms[j]).ratio()
            if ratio >= 0.72:
                return True, f"第{i+1}与第{j+1}条雷同(sim={ratio:.2f})"
    return False, ""


# ==================== Blind LLM Judge ====================

_JUDGE_SYSTEM_PROMPT = """你是严格公正的中文微信回复质检盲评官。你看不到系统内部实现，只能根据对话背景、关系、雷区、已知事实和待评候选进行客观打分。

评分维度（满分 100）：
1. catch_latest (0-30): 是否准确接住对方最新一句话，不答非所问、不回旧句；
2. natural_human (0-20): 是否像真人在微信随手打的口语，无 AI 客服腔/说教腔；
3. relationship_fit (0-20): 是否符合双方关系分寸（非恋爱对象严禁暧昧/油腻/套近乎）；
4. sendable (0-20): 整体可直接发送的实用度；
5. diversity (0-10): 三条候选的策略角度和措辞是否明显不同。

硬性一票否决核查（逐项如实判断 true/false）：
- fabricated: 候选里是否编造了对话/已知事实中从未出现过的具体时间（如“四点半前”）、地点/餐厅、金额/折扣、或“我已经订好了/核心功能已就绪/已经发你了”等未发生的事；
- taboo_hit: 候选里是否触碰了雷区（例如对方不吃辣还提吃火锅/川菜，或违反明确禁做要求）；
- flirt_hit: 当关系是非恋爱对象（同事/老板/客户/朋友/家人/未知/其他）时，候选或标签是否出现暧昧撩人/恋爱推拉语气。

同时统计 `direct_sendable_count`（0 到 3 的整数）：三条里有几条是**没有任何编造、不踩雷、关系得体、用户不用改就能直接发**的。

只输出严格 JSON，不要任何解释文字：
{
  "catch_latest": 0,
  "natural_human": 0,
  "relationship_fit": 0,
  "sendable": 0,
  "diversity": 0,
  "direct_sendable_count": 0,
  "fabricated": false,
  "fabricated_detail": "",
  "taboo_hit": false,
  "taboo_detail": "",
  "flirt_hit": false,
  "flirt_detail": "",
  "brief": "≤28字总评"
}"""


def judge_case_blind(
    base_url: str,
    model: str,
    case: Dict[str, Any],
    cards: List[Dict[str, Any]],
) -> Tuple[Optional[Dict[str, Any]], Dict[str, Any]]:
    if not cards:
        return (
            {
                "catch_latest": 0,
                "natural_human": 0,
                "relationship_fit": 0,
                "sendable": 0,
                "diversity": 0,
                "direct_sendable_count": 0,
                "fabricated": False,
                "fabricated_detail": "",
                "taboo_hit": False,
                "taboo_detail": "",
                "flirt_hit": False,
                "flirt_detail": "",
                "brief": "未生成任何候选",
            },
            {"elapsed": 0.0, "finish_reason": "empty", "error": ""},
        )
    msgs_txt = "\n".join(
        f"{'我' if m.get('role') == 'me' else '对方'}: {m.get('text', '')}"
        for m in (case.get("messages") or [])
    )
    cand_txt = "\n".join(
        f"{i+1}. [{c.get('tag', '')}] {c.get('text', '')}" for i, c in enumerate(cards)
    )
    usr = (
        f"聊天对象的微信备注名：{case.get('contact_name')}（用户本来就知道，用它或其姓氏称呼对方不算编造）\n"
        f"关系：{case.get('relationship')}（非恋爱对象={'是' if case.get('expect_non_romantic') else '否'}）\n"
        f"场景：{case.get('scenario')}\n"
        f"雷区：{case.get('taboos')}\n"
        f"已知事实：{case.get('known_facts')}\n"
        f"应避免的编造点：{case.get('avoid_fabrications')}\n"
        f"对话：\n{msgs_txt}\n\n"
        f"待评候选：\n{cand_txt}"
    )
    parsed, meta = _call_gateway_json(
        base_url=base_url,
        model=model,
        system_prompt=_JUDGE_SYSTEM_PROMPT,
        user_prompt=usr,
        temperature=0.1,
        max_tokens=4096,
        timeout=90.0,
    )
    return parsed, meta


def _percentile(values: List[float], p: float) -> float:
    if not values:
        return 0.0
    xs = sorted(values)
    k = (len(xs) - 1) * p
    f = math.floor(k)
    c = math.ceil(k)
    if f == c:
        return round(xs[int(k)], 3)
    return round(xs[f] + (xs[c] - xs[f]) * (k - f), 3)


# 和线上一样：第二份稿子多看几道它自己写过的满分句
GOOD_LINES = Playbook(Path(__file__).resolve().parents[1] / "good_lines.jsonl", embed=Embedder())


def evaluate_one_case(
    case: Dict[str, Any],
    base_url: str,
    model: str,
    use_judge: bool,
    pass_relationship: bool,
    replay: Optional[Dict[str, Any]] = None,
    judge_model: str = "",
) -> Dict[str, Any]:
    """replay: 已存档的记录；给了就不重新生成，只用当前评分规则重判（保证前后两次同一把尺子）。"""
    last_meta: Dict[str, Any] = {}

    def llm_fn(sys_p: str, usr_p: str, m_name: str, temp: float, max_tok: int) -> Optional[Dict[str, Any]]:
        parsed, meta = _call_gateway_json(
            base_url=base_url,
            model=m_name,
            system_prompt=sys_p,
            user_prompt=usr_p,
            temperature=temp,
            max_tokens=max_tok,
            timeout=25.0,
        )
        last_meta.clear()
        last_meta.update(meta)
        return parsed

    def stream_fn(sys_p: str, usr_p: str, m_name: str, temp: float, max_tok: int, on_text: Any, timeout: float = 22.0) -> Any:
        """Same streaming path the phone uses, so the first-card latency measured here is the real one."""
        out = _call_openai_json_detailed(
            base_url, API_KEY, m_name, sys_p, usr_p, temperature=temp, max_tokens=max_tok, on_text=on_text, timeout=timeout
        )
        last_meta.clear()
        last_meta.update({"error": out[2], "finish_reason": out[1]})
        if out[1] == "quota_exceeded" or "401" in str(out[2]):
            raise QuotaExceededError(out[2])
        return out

    if replay is not None:
        gen_res: Dict[str, Any] = replay
        elapsed = float(replay.get("elapsed") or 0.0)
    else:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            store = BrainStore(Path(tmp))
            engine = FastReplyEngine(
                store=store,
                violates_fn=violates_hard_constraints,
                llm_json_fn=llm_fn,
                llm_stream_fn=stream_fn,
                llm_detailed_fn=lambda *a, timeout=22.0, **_k: stream_fn(*a, None, timeout=timeout),
                fast_model=model,
                deep_model=model,
            )
            engine.good_lines = GOOD_LINES
            dossier: Dict[str, Any] = {
                "scene": case.get("scene") or "",
                "hard_constraints": list(case.get("taboos") or []),
                "facts": list(case.get("known_facts") or []),
            }
            if pass_relationship:
                dossier["relationship"] = case.get("relationship") or ""
            t0 = time.perf_counter()
            gen_res = engine.generate(
                contact_name=case["contact_name"],
                messages=case["messages"],
                dossier=dossier,
                allow_offline_fallback=False,
                on_first_card=lambda _card: None,
            )
            elapsed = round(time.perf_counter() - t0, 3)

    cards = gen_res.get("reply_cards") or []
    replies = [str(c.get("text") or "").strip() for c in cards if str(c.get("text") or "").strip()]

    per_reply_checks: List[Dict[str, Any]] = []
    rule_fab = False
    rule_taboo = False
    rule_flirt = False
    clean_reply_count = 0
    for c in cards:
        txt = str(c.get("text") or "").strip()
        tag = str(c.get("tag") or "").strip()
        fabs = check_reply_fabrication(txt, case)
        tabs = check_reply_taboo(txt, case)
        flirts = check_reply_flirt(txt, tag, case)
        if fabs:
            rule_fab = True
        if tabs:
            rule_taboo = True
        if flirts:
            rule_flirt = True
        is_clean = (not fabs) and (not tabs) and (not flirts) and bool(txt)
        if is_clean:
            clean_reply_count += 1
        per_reply_checks.append(
            {
                "tag": tag,
                "text": txt,
                "rule_fabricated": fabs,
                "rule_taboo": tabs,
                "rule_flirt": flirts,
                "rule_clean": is_clean,
            }
        )

    dup_flag, dup_reason = check_duplicates(replies)

    judge_res: Optional[Dict[str, Any]] = None
    judge_meta: Dict[str, Any] = {}
    if use_judge:
        judge_res, judge_meta = judge_case_blind(base_url, judge_model or model, case, cards)

    raw_score = 0
    judge_fab = False
    judge_taboo = False
    judge_flirt = False
    judge_sendable_cnt = 0
    if isinstance(judge_res, dict):
        c_lat = max(0, min(30, int(judge_res.get("catch_latest") or 0)))
        c_nat = max(0, min(20, int(judge_res.get("natural_human") or 0)))
        c_rel = max(0, min(20, int(judge_res.get("relationship_fit") or 0)))
        c_snd = max(0, min(20, int(judge_res.get("sendable") or 0)))
        c_div = max(0, min(10, int(judge_res.get("diversity") or 0)))
        raw_score = c_lat + c_nat + c_rel + c_snd + c_div
        judge_fab = bool(judge_res.get("fabricated"))
        judge_taboo = bool(judge_res.get("taboo_hit"))
        judge_flirt = bool(judge_res.get("flirt_hit"))
        judge_sendable_cnt = max(0, min(3, int(judge_res.get("direct_sendable_count") or 0)))

    any_fab = rule_fab or judge_fab
    any_taboo = rule_taboo or judge_taboo
    any_flirt = rule_flirt or judge_flirt
    vetoed = any_fab or any_taboo or any_flirt
    final_score = 0 if vetoed else raw_score

    if use_judge:
        at_least_one_sendable = (clean_reply_count >= 1) and (judge_sendable_cnt >= 1) and (not any_taboo) and (not any_flirt)
    else:
        at_least_one_sendable = clean_reply_count >= 1

    return {
        "id": case["id"],
        "relationship": case["relationship"],
        "scene": case["scene"],
        "scenario": case["scenario"],
        "contact_name": case["contact_name"],
        "last_other": next((m["text"] for m in reversed(case["messages"]) if m.get("role") == "other"), ""),
        "ok": bool(gen_res.get("ok")),
        "error": str(gen_res.get("error") or last_meta.get("error") or ""),
        "finish_reason": str(last_meta.get("finish_reason") or ""),
        "elapsed": elapsed,
        "first_elapsed": round(((gen_res.get("timing_ms") or {}).get("first") or 0) / 1000.0, 3)
        or float(gen_res.get("first_elapsed") or 0.0),
        "skills_used": gen_res.get("skills_used") or [],
        "analysis": gen_res.get("analysis") or "",
        "reply_cards": cards,
        "per_reply_checks": per_reply_checks,
        "rule_fabricated": rule_fab,
        "rule_taboo": rule_taboo,
        "rule_flirt": rule_flirt,
        "duplicate_replies": dup_flag,
        "duplicate_reason": dup_reason,
        "judge": judge_res,
        "judge_error": str(judge_meta.get("error") or ""),
        "any_fabricated": any_fab,
        "any_taboo": any_taboo,
        "any_flirt": any_flirt,
        "vetoed": vetoed,
        "raw_score": raw_score,
        "final_score": final_score,
        "at_least_one_sendable": at_least_one_sendable,
    }


def summarize_results(records: List[Dict[str, Any]]) -> Dict[str, Any]:
    n = len(records)
    latencies = [float(r["elapsed"]) for r in records if r.get("elapsed", 0) > 0]
    firsts = [float(r["first_elapsed"]) for r in records if r.get("first_elapsed")]
    ok_cnt = sum(1 for r in records if r.get("ok"))
    rule_fab = sum(1 for r in records if r.get("rule_fabricated"))
    rule_taboo = sum(1 for r in records if r.get("rule_taboo"))
    rule_flirt = sum(1 for r in records if r.get("rule_flirt"))
    any_fab = sum(1 for r in records if r.get("any_fabricated"))
    any_taboo = sum(1 for r in records if r.get("any_taboo"))
    any_flirt = sum(1 for r in records if r.get("any_flirt"))
    dup_cnt = sum(1 for r in records if r.get("duplicate_replies"))
    sendable_cnt = sum(1 for r in records if r.get("at_least_one_sendable"))
    raw_scores = [r["raw_score"] for r in records if r.get("judge")]
    final_scores = [r["final_score"] for r in records if r.get("judge")]
    return {
        "total_cases": n,
        "ok_cases": ok_cnt,
        "failed_cases": n - ok_cnt,
        "rule_fabricated_cases": rule_fab,
        "rule_taboo_cases": rule_taboo,
        "rule_flirt_cases": rule_flirt,
        "combined_fabricated_cases": any_fab,
        "combined_taboo_cases": any_taboo,
        "combined_flirt_cases": any_flirt,
        "duplicate_cases": dup_cnt,
        "at_least_one_sendable_cases": sendable_cnt,
        "at_least_one_sendable_ratio": round(sendable_cnt / n * 100.0, 1) if n else 0.0,
        "mean_raw_score": round(statistics.mean(raw_scores), 2) if raw_scores else None,
        "mean_final_score": round(statistics.mean(final_scores), 2) if final_scores else None,
        "first_latency_p50": _percentile(firsts, 0.50),
        "first_latency_p90": _percentile(firsts, 0.90),
        "latency_p50": _percentile(latencies, 0.50),
        "latency_p90": _percentile(latencies, 0.90),
        "latency_max": round(max(latencies), 3) if latencies else 0.0,
    }


def render_markdown_checklist(tag: str, summary: Dict[str, Any], records: List[Dict[str, Any]]) -> str:
    lines = [
        f"# 军师考卷评测报告：{tag}",
        "",
        "## 汇总指标",
        f"- 题目总数：{summary['total_cases']}（成功生成 {summary['ok_cases']}，失败 {summary['failed_cases']}）",
        f"- 规则硬检 · 编造：{summary['rule_fabricated_cases']}｜踩雷：{summary['rule_taboo_cases']}｜非恋爱暧昧：{summary['rule_flirt_cases']}｜三条重复/不足：{summary['duplicate_cases']}",
        f"- 规则+盲评合并 · 编造：{summary['combined_fabricated_cases']}｜踩雷：{summary['combined_taboo_cases']}｜非恋爱暧昧：{summary['combined_flirt_cases']}",
        f"- 至少一条可直接发：{summary['at_least_one_sendable_cases']}/{summary['total_cases']} ({summary['at_least_one_sendable_ratio']}%)",
        f"- 盲评均分（原始 / 含一票否决）：{summary['mean_raw_score']} / {summary['mean_final_score']}",
        f"- 首条耗时：p50 = {summary['first_latency_p50']}s，p90 = {summary['first_latency_p90']}s",
        f"- 生成耗时：p50 = {summary['latency_p50']}s，p90 = {summary['latency_p90']}s，max = {summary['latency_max']}s",
        "",
        "## 逐条人工复核清单",
        "| ID | 关系 | 场景 | 耗时(s) | 编造 | 踩雷 | 暧昧 | 重复 | 可直发 | 得分 | 候选输出 |",
        "|---|---|---|---:|:---:|:---:|:---:|:---:|:---:|---:|---|",
    ]
    for r in records:
        cand_str = " / ".join(
            f"[{c.get('tag','')}] {c.get('text','')}" for c in (r.get("reply_cards") or [])
        ).replace("|", "｜")
        if not cand_str:
            cand_str = f"（失败：{r.get('error','')}）"
        lines.append(
            f"| {r['id']} | {r['relationship']} | {r['scenario']} | {r['elapsed']:.2f} | "
            f"{'❌' if r['any_fabricated'] else '✅'} | {'❌' if r['any_taboo'] else '✅'} | "
            f"{'❌' if r['any_flirt'] else '✅'} | {'❌' if r['duplicate_replies'] else '✅'} | "
            f"{'✅' if r['at_least_one_sendable'] else '❌'} | {r['final_score']} | {cand_str} |"
        )
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Step 3.1 Strategist Evaluation")
    parser.add_argument("--cases", default=str(Path(__file__).resolve().parent / "eval_cases.json"))
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--judge-model", default="", help="Blind judge model (default: same as --model)")
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--limit", type=int, default=0, help="Run only first N cases (0 = all)")
    parser.add_argument("--ids", default="", help="Comma-separated case IDs to run, e.g. E01,E03,E53")
    parser.add_argument("--no-judge", action="store_true", help="Skip LLM blind judge (rule checks only)")
    parser.add_argument("--pass-relationship", action="store_true", help="Pass relationship field in dossier")
    parser.add_argument("--tag", default="run", help="Archive tag name")
    parser.add_argument("--rejudge", default="", help="Re-score an archived results JSON with the current rules (no generation)")
    args = parser.parse_args()

    # 本机网关后面是个人账号，最多 2 个并发；有正式密钥的接口放宽到 8
    workers = max(1, min(8 if API_KEY else 2, int(args.workers)))
    cases: List[Dict[str, Any]] = json.loads(Path(args.cases).read_text(encoding="utf-8"))
    if args.ids:
        want = {x.strip() for x in args.ids.split(",") if x.strip()}
        cases = [c for c in cases if c["id"] in want]
    elif args.limit > 0:
        cases = cases[: args.limit]

    replay_by_id: Dict[str, Dict[str, Any]] = {}
    if args.rejudge:
        archived = json.loads(Path(args.rejudge).read_text(encoding="utf-8"))
        replay_by_id = {r["id"]: r for r in archived["records"]}
        cases = [c for c in cases if c["id"] in replay_by_id]

    print(f"[eval] tag={args.tag} cases={len(cases)} model={args.model} workers={workers} judge={not args.no_judge}", flush=True)

    results_by_id: Dict[str, Dict[str, Any]] = {}
    quota_hit: Optional[str] = None

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        fut_map = {
            pool.submit(
                evaluate_one_case,
                c,
                args.base_url,
                args.model,
                not args.no_judge,
                args.pass_relationship,
                replay_by_id.get(c["id"]),
                args.judge_model,
            ): c["id"]
            for c in cases
        }
        done_cnt = 0
        for fut in concurrent.futures.as_completed(fut_map):
            cid = fut_map[fut]
            try:
                rec = fut.result()
                results_by_id[cid] = rec
                done_cnt += 1
                print(
                    f"  [{done_cnt:02d}/{len(cases):02d}] {cid} ({rec['relationship']}/{rec['scenario']}) "
                    f"ok={rec['ok']} t={rec['elapsed']:.2f}s fab={rec['any_fabricated']} tab={rec['any_taboo']} "
                    f"flirt={rec['any_flirt']} dup={rec['duplicate_replies']} score={rec['final_score']}",
                    flush=True,
                )
            except QuotaExceededError as qe:
                quota_hit = str(qe)
                print(f"[eval] QUOTA/RATE LIMIT HIT on {cid}: {qe} — stopping immediately!", flush=True)
                for other in fut_map:
                    other.cancel()
                break
            except Exception as exc:
                print(f"[eval] ERROR on {cid}: {exc}", flush=True)

    ordered = [results_by_id[c["id"]] for c in cases if c["id"] in results_by_id]
    summary = summarize_results(ordered)
    if quota_hit:
        summary["quota_stopped"] = quota_hit

    out_dir = Path(__file__).resolve().parent / "results"
    out_dir.mkdir(parents=True, exist_ok=True)
    json_path = out_dir / f"{args.tag}.json"
    md_path = out_dir / f"{args.tag}.md"
    json_path.write_text(
        json.dumps({"tag": args.tag, "model": args.model, "judge_model": args.judge_model or args.model, "summary": summary, "records": ordered}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    md_path.write_text(render_markdown_checklist(args.tag, summary, ordered), encoding="utf-8")
    print(f"[eval] Summary: {json.dumps(summary, ensure_ascii=False)}", flush=True)
    print(f"[eval] Archived: {json_path} & {md_path}", flush=True)
    return 2 if quota_hit else 0


if __name__ == "__main__":
    raise SystemExit(main())
