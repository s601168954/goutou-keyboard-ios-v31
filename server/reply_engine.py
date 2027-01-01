"""Goutou OS v5.0.16 · Resident Companion Fast Reply Engine, 73-Skill Router, Contact Canonicalizer & Edit-Feedback Reconciler.

Pure Python 3.9+ stdlib (zero external pip dependencies):
- Loads the same 73-Skill combat KB (`goutou-skill-kb.json`) used by iOS and routes top relevant tactics
- Canonicalizes OCR-jittered contact names against known dossiers/threads without splitting ghost contacts
- Single fast LLM call (~1.2-1.8s) returning 3 distinct, natural, zero-AI-flavor replies + intimacy/stage/stop-loss/probe
- Closed-loop FeedbackReconciler: matches iPhone keyboard adopted/edited drafts against PC-observed `.me` bubbles,
  recording `verbatim` / `edited` / `manual` history and distilling recurring edit deltas into persistent `style_rules`
"""

from __future__ import annotations

import datetime as _dt
import difflib
import hashlib
import json
import re
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple


_STAGE_NAMES = {
    "S1": "破冰",
    "S2": "熟悉",
    "S3": "吸引",
    "S4": "暧昧",
    "S5": "锁定",
    "S6": "确认",
}

_AI_CLICHE_BANLIST = (
    "我非常理解你的感受",
    "我理解你的感受",
    "对齐预期",
    "个人边界",
    "期待你的回复",
    "如果方便的话",
    "希望你能好好休息",
    "听起来你今天经历了很多",
)

_TONE_HINT_PROMPTS = {
    "shorter": "极简口语模式：每条严格控制在 6~14 字，像真人随手回，零解释零铺垫。",
    "playful": "轻趣推拉模式：带一点善意调侃、俏皮反差或轻量小剧场，好玩不油腻。",
    "steady": "高稳重低需求模式：从容克制、有主见不讨好、给对方留舒服台阶。",
    "warm": "温暖共情模式：先稳稳接住情绪与细节，松弛有余温，绝不讲大道理。",
    "rewrite": "润色改写模式：保留用户草稿原意，彻底去掉 AI 味、解释欲和生硬感，改得像真人微信随口发的。",
}


def _normalize_text_for_match(text: str) -> str:
    s = str(text or "").strip().lower()
    s = re.sub(r"[\s，。！？、；：,.!?;:'\"“”‘’（）()\[\]【】~～…·\-—]+", "", s)
    return s


def _edit_distance(a: str, b: str) -> int:
    if a == b:
        return 0
    if not a:
        return len(b)
    if not b:
        return len(a)
    if len(a) < len(b):
        a, b = b, a
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        curr = [i]
        for j, cb in enumerate(b, 1):
            cost = 0 if ca == cb else 1
            curr.append(min(curr[-1] + 1, prev[j] + 1, prev[j - 1] + cost))
        prev = curr
    return prev[-1]


_TRAILING_TIME_RE = re.compile(
    r"\s*(?:\d{1,2}\s*[:：]\s*\d{2}|昨天(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|前天(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]|\d{2,4}/\d{1,2}/\d{1,2}|\d{1,2}/\d{1,2}|\d{1,2}月\d{1,2}日|刚刚)\s*$"
)
_TRAILING_ELLIPSIS_RE = re.compile(r"(?:\.{2,}|…+|⋯+|·\.{1,}|。\.{1,})\s*$")


def _strip_contact_decorations(raw_name: str) -> Tuple[str, bool]:
    """Strip trailing timestamps, ellipsis markers, group counts, and unread badges.

    Returns `(cleaned_name, was_truncated_by_ellipsis)`.
    """
    text = re.sub(r"\s+", " ", str(raw_name or "")).strip()
    was_truncated = False
    for _ in range(4):
        prev = text
        text = _TRAILING_TIME_RE.sub("", text).strip()
        if _TRAILING_ELLIPSIS_RE.search(text):
            was_truncated = True
            text = _TRAILING_ELLIPSIS_RE.sub("", text).strip()
        text = re.sub(r"[（(]\s*\d{1,4}\s*[）)]\s*$", "", text).strip()
        text = re.sub(r"\[\d+条\]\s*$", "", text).strip()
        if text == prev:
            break
    return text[:40], was_truncated


def canonicalize_contact_name(
    raw_name: str,
    known_names: Sequence[str],
    alias_map: Optional[Dict[str, str]] = None,
) -> str:
    """Resolve truncated prefixes (only when unique) and 1-char OCR jitter on 3+ char names."""
    clean, was_truncated = _strip_contact_decorations(raw_name)
    if not clean:
        return ""

    norm = clean.lower()
    if alias_map and norm in alias_map:
        return alias_map[norm]

    known_clean: List[str] = []
    seen_k: set = set()
    for k in known_names:
        ks = str(k).strip()
        if ks and ks.lower() not in seen_k:
            seen_k.add(ks.lower())
            known_clean.append(ks)

    for k in known_clean:
        if k.lower() == norm:
            return k

    # Strip spaces for CJK comparison (e.g., "林 知 夏" -> "林知夏")
    compact = re.sub(r"\s+", "", clean)
    for k in known_clean:
        if re.sub(r"\s+", "", k).lower() == compact.lower():
            return k

    # Truncated name (had trailing ellipsis): merge ONLY when prefix matches a UNIQUE longer full name
    if was_truncated and len(compact) >= 2:
        low_c = compact.lower()
        prefix_matches = [
            k for k in known_clean
            if len(re.sub(r"\s+", "", k)) > len(compact)
            and re.sub(r"\s+", "", k).lower().startswith(low_c)
        ]
        if len(prefix_matches) == 1:
            return prefix_matches[0]
        # Ambiguous prefix (0 or >=2 matches): keep clean truncated name without fuzzy mis-merging
        if len(prefix_matches) > 1:
            return clean

    # Only fuzzy-correct 3+ character names with edit distance == 1 and identical length
    # to avoid merging distinct 2-char names like 林夏 vs 林冬.
    if len(compact) >= 3:
        best_match: Optional[str] = None
        best_shared = 0
        for k in known_clean:
            k_compact = re.sub(r"\s+", "", k)
            if len(k_compact) != len(compact):
                continue
            dist = _edit_distance(compact.lower(), k_compact.lower())
            if dist == 1:
                shared = sum(1 for x, y in zip(compact.lower(), k_compact.lower()) if x == y)
                if shared >= 2 and shared > best_shared:
                    best_shared = shared
                    best_match = k
        if best_match:
            return best_match

    return clean


class SkillKBRouter:
    """Lightweight server-side router over the 73-Skill JSON KB (`goutou-skill-kb.json`)."""

    def __init__(self, kb_path: Optional[Path] = None) -> None:
        self.docs: List[Dict[str, Any]] = []
        self._load(kb_path)

    def _load(self, explicit_path: Optional[Path]) -> None:
        candidates: List[Path] = []
        if explicit_path:
            candidates.append(Path(explicit_path))
        here = Path(__file__).resolve().parent
        repo_root = here.parent
        candidates.extend(
            [
                repo_root / "Keyboard" / "Resources" / "SkillKB" / "goutou-skill-kb.json",
                repo_root / "App" / "Resources" / "SkillKB" / "goutou-skill-kb.json",
                here / "goutou-skill-kb.json",
            ]
        )
        for p in candidates:
            if p.exists():
                try:
                    raw = json.loads(p.read_text(encoding="utf-8"))
                    docs = raw.get("documents") if isinstance(raw, dict) else None
                    if isinstance(docs, list) and docs:
                        self.docs = [d for d in docs if isinstance(d, dict)]
                        return
                except Exception:
                    continue

    def route(
        self,
        last_other: str,
        context_text: str = "",
        stage_code: str = "S2",
        query: str = "",
        top_k: int = 2,
    ) -> List[Dict[str, str]]:
        if not self.docs:
            return []
        primary = f"{last_other} {query}".lower()
        secondary = context_text.lower()
        scored: List[Tuple[float, Dict[str, Any]]] = []

        for d in self.docs:
            kws = d.get("keywords") or []
            score = 0.0
            for kw in kws:
                k = str(kw).strip().lower()
                if not k:
                    continue
                if k in primary:
                    score += 3.2
                elif k in secondary:
                    score += 1.0
            stages = d.get("stages") or []
            if stage_code and stage_code in stages:
                score += 0.8
            if d.get("category") == "combat":
                score += 0.6
            if score >= 2.0:
                scored.append((score, d))

        scored.sort(key=lambda x: x[0], reverse=True)
        picked = [d for _, d in scored[:top_k]]
        # Always ensure human-like anti-AI gate (`combat/20`) if room or no match
        if not picked:
            for d in self.docs:
                if str(d.get("id", "")).startswith("combat/20") or str(d.get("id", "")).startswith("combat/04"):
                    picked.append(d)
                    if len(picked) >= top_k:
                        break

        out: List[Dict[str, str]] = []
        for d in picked[:top_k]:
            cue = str(d.get("streamCue") or d.get("summary") or "").strip()
            excerpt = str(d.get("promptExcerpt") or "").strip()[:320]
            out.append(
                {
                    "id": str(d.get("id", "")),
                    "title": str(d.get("title", "")),
                    "cue": cue[:160],
                    "excerpt": excerpt,
                }
            )
        return out


def classify_feedback_edit(original_candidate: str, final_sent_text: str) -> str:
    """Classify a sent message as `manual`, `verbatim`, or `edited`."""
    orig = str(original_candidate or "").strip()
    final = str(final_sent_text or "").strip()
    if not orig:
        return "manual"
    if _normalize_text_for_match(orig) == _normalize_text_for_match(final):
        return "verbatim"
    return "edited"


def extract_style_signals_from_edit(original_candidate: str, final_sent_text: str) -> List[Tuple[str, str]]:
    """Distill deterministic, zero-hallucination style rules when the user edits an AI candidate before sending."""
    orig = str(original_candidate or "").strip()
    final = str(final_sent_text or "").strip()
    if not orig or not final or _normalize_text_for_match(orig) == _normalize_text_for_match(final):
        return []

    signals: List[Tuple[str, str]] = []
    # 1. User prefers shorter messages
    if len(orig) >= 14 and len(final) <= int(len(orig) * 0.72):
        signals.append(("prefer_shorter", "用户实发习惯偏简短，单条尽量控制在 8~15 字，少废话铺垫"))
    # 2. User strips trailing formal period
    if orig.endswith("。") and not final.endswith("。"):
        signals.append(("no_trailing_period", "句末不要加中文句号「。」"))
    # 3. User removes excessive modal particles (呀/啦/呢/哦/哈)
    modal_chars = "呀啦呢哦喔~"
    orig_modals = sum(orig.count(ch) for ch in modal_chars)
    final_modals = sum(final.count(ch) for ch in modal_chars)
    if orig_modals >= 1 and final_modals == 0:
        signals.append(("less_modal_particles", "克制语气词，尽量少用「呀/啦/呢/哦/~」"))
    # 4. User removes "哈哈"
    if "哈哈" in orig and "哈哈" not in final:
        signals.append(("avoid_haha_filler", "不要动不动加「哈哈」垫话"))
    # 5. User converts formal "您" -> "你"
    if "您" in orig and "您" not in final and "你" in final:
        signals.append(("prefer_casual_ni", "日常聊天用「你」不用「您」"))
    return signals


class FeedbackReconciler:
    """Closed-loop tracker binding iPhone keyboard draft edits to PC WeChat ground-truth `.me` bubbles."""

    def __init__(self, store: Any) -> None:
        self.store = store

    def record_keyboard_feedback(
        self,
        contact_name: str,
        final_sent_text: str,
        candidate_id: str = "",
        original_candidate: str = "",
        trigger_source: str = "keyboard",
    ) -> Dict[str, Any]:
        cname = str(contact_name or "").strip()
        final_clean = str(final_sent_text or "").strip()[:400]
        orig_clean = str(original_candidate or "").strip()[:400]
        if not final_clean:
            return {"ok": False, "error": "Empty final_sent_text"}

        edit_type = classify_feedback_edit(orig_clean, final_clean)
        # Check if PC WeChat ALREADY saw this exact `.me` message within last 20 seconds
        recent_me = self.store.list_recent_messages(cname, role="me", limit=5) if cname else []
        already_verified = any(
            self._texts_match(final_clean, m.get("text", "")) for m in recent_me
        )

        rec = self.store.insert_sent_feedback(
            contact_name=cname or "未指定",
            candidate_id=str(candidate_id or "").strip()[:40],
            original_candidate=orig_clean,
            final_sent_text=final_clean,
            edit_type=edit_type,
            trigger_source=str(trigger_source or "keyboard")[:32],
            verified_sent=already_verified,
        )

        promoted_rules: List[str] = []
        if edit_type == "edited":
            for rkey, rtext in extract_style_signals_from_edit(orig_clean, final_clean):
                cnt = self.store.bump_style_rule(rkey, rtext)
                if cnt >= 2:
                    promoted_rules.append(rtext)

        return {
            "ok": True,
            "feedback_id": rec["id"],
            "edit_type": edit_type,
            "verified_sent": already_verified,
            "promoted_rules": promoted_rules,
        }

    def reconcile_pc_me_message(self, contact_name: str, me_text: str) -> Optional[Dict[str, Any]]:
        """Verify a PC-observed `.me` bubble ONLY against pending iPhone keyboard adopted-candidate feedback.

        Manually typed messages and historical bubbles go to `chat_messages` only and never write `sent_feedback`.
        """
        cname = str(contact_name or "").strip()
        txt = str(me_text or "").strip()[:400]
        if not cname or not txt:
            return None

        pending = self.store.list_unverified_feedback(cname, within_seconds=90.0)
        best_row = None
        best_score = 0.0
        for row in pending:
            orig_cand = str(row.get("original_candidate") or "").strip()
            cand_id = str(row.get("candidate_id") or "").strip()
            if not orig_cand and not cand_id:
                continue
            sim = self._text_similarity(txt, row.get("final_sent_text", ""))
            if sim > best_score:
                best_score = sim
                best_row = row

        if best_row is not None and best_score >= 0.72:
            # Ground-truth verified! Re-classify against original candidate using exact PC-observed text
            orig = best_row.get("original_candidate", "")
            edit_type = classify_feedback_edit(orig, txt)
            self.store.mark_feedback_verified(best_row["id"], final_sent_text=txt, edit_type=edit_type)
            if edit_type == "edited":
                for rkey, rtext in extract_style_signals_from_edit(orig, txt):
                    self.store.bump_style_rule(rkey, rtext)
            return {"matched": True, "feedback_id": best_row["id"], "edit_type": edit_type}

        return {"matched": False}

    @staticmethod
    def _text_similarity(a: str, b: str) -> float:
        na = _normalize_text_for_match(a)
        nb = _normalize_text_for_match(b)
        if not na or not nb:
            return 0.0
        if na == nb:
            return 1.0
        if na in nb or nb in na:
            shorter = min(len(na), len(nb))
            longer = max(len(na), len(nb))
            return shorter / float(longer)
        return difflib.SequenceMatcher(None, na, nb).ratio()

    @classmethod
    def _texts_match(cls, a: str, b: str) -> bool:
        return cls._text_similarity(a, b) >= 0.85


class FastReplyEngine:
    """Single-shot (~1.2-1.8s) Resident Companion reply generator backed by 73 Skills + Edit-Pair Style + Hard Firewall."""

    def __init__(
        self,
        store: Any,
        violates_fn: Callable[[str, List[str]], Optional[str]],
        llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]] = None,
        fast_model: str = "",
        deep_model: str = "",
        skill_router: Optional[SkillKBRouter] = None,
    ) -> None:
        self.store = store
        self.violates_fn = violates_fn
        self.llm_json_fn = llm_json_fn
        self.fast_model = fast_model
        self.deep_model = deep_model
        self.skill_router = skill_router or SkillKBRouter()

    def is_llm_ready(self) -> bool:
        return bool(self.llm_json_fn and (self.fast_model or self.deep_model))

    def configure_llm(
        self,
        llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]],
        fast_model: str = "",
        deep_model: str = "",
    ) -> None:
        self.llm_json_fn = llm_json_fn
        self.fast_model = str(fast_model or "").strip()
        self.deep_model = str(deep_model or "").strip()

    def generate(
        self,
        contact_name: str,
        messages: List[Dict[str, str]],
        dossier: Optional[Dict[str, Any]] = None,
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = False,
    ) -> Dict[str, Any]:
        """Generate 3 ready-to-send WeChat replies + compact relationship telemetry in ONE fast LLM call."""
        cname = str(contact_name or "对方").strip() or "对方"
        scene = str((dossier or {}).get("scene") or "dating").strip()
        hard_constraints = [str(c).strip() for c in ((dossier or {}).get("hard_constraints") or []) if str(c).strip()]
        facts = [str(f).strip() for f in ((dossier or {}).get("facts") or []) if str(f).strip()][:10]

        recent_msgs = list(messages or [])[-12:]
        last_other = next((m.get("text", "") for m in reversed(recent_msgs) if m.get("role") == "other"), "")
        context_lines = [
            f"{'我' if m.get('role') == 'me' else '对方'}: {m.get('text', '')}"
            for m in recent_msgs
            if m.get("text")
        ]
        context_text = "\n".join(context_lines)

        # Retrieve learned personal style rules & concrete edit pairs
        style_rules = [r["rule_text"] for r in self.store.list_active_style_rules(min_count=2, limit=6)]
        edit_pairs = self.store.list_recent_edit_pairs(limit=4)
        self_profile = self.store.get_meta("self_profile")

        # Estimate lightweight stage hint for Skill routing
        stage_code = "S2"
        if len(recent_msgs) <= 2:
            stage_code = "S1"
        elif any(k in context_text for k in ("想你", "喜欢", "抱", "亲", "宝贝")):
            stage_code = "S4"
        routed_skills = self.skill_router.route(
            last_other=last_other,
            context_text=context_text,
            stage_code=stage_code,
            query=user_query or draft,
            top_k=2,
        )

        model = self.fast_model or self.deep_model
        llm_fail_brief = ""
        if self.llm_json_fn and model:
            sys_prompt = self._build_system_prompt(
                scene=scene,
                hard_constraints=hard_constraints,
                facts=facts,
                routed_skills=routed_skills,
                style_rules=style_rules,
                edit_pairs=edit_pairs,
                self_profile=self_profile,
                tone_hint=tone_hint,
            )
            usr_prompt = self._build_user_prompt(
                cname=cname,
                context_text=context_text,
                last_other=last_other,
                draft=draft,
                user_query=user_query,
            )
            raw = self.llm_json_fn(sys_prompt, usr_prompt, model, 0.55, 4096)
            parsed = self._parse_and_vet_llm_output(raw, cname, hard_constraints)
            if parsed:
                parsed["used_llm"] = True
                parsed["model"] = model
                parsed["skills_used"] = [s["title"] for s in routed_skills]
                return parsed
            llm_fail_brief = "模型未返回有效回复" if raw is None else "生成结果未通过格式或硬约束校验"

        if not allow_offline_fallback:
            no_llm = not (self.llm_json_fn and model)
            return {
                "ok": False,
                "used_llm": False,
                "reason": "llm_not_configured" if no_llm else "llm_call_failed",
                "error": "" if no_llm else (llm_fail_brief or "模型请求失败"),
                "reply_cards": [],
                "replies": [],
                "intimacy_score": None,
                "stage": "",
                "stop_loss_level": 0,
                "analysis": "尚未同步 AI 模型给 PC 后端，请在手机主 App「模型接口」点保存/测通自动下发" if no_llm else "AI 生成超时，点 ↻ 重试",
                "probe_question": "",
            }

        # Deterministic safe offline fallback (for explicit user ask/regenerate when offline or unit testing)
        return self._offline_fallback(cname, last_other, scene, hard_constraints, draft)

    def generate_for_inbox(self, req: Dict[str, Any]) -> Dict[str, Any]:
        """Adapter matching `LiveInboxManager.reply_generator(req)` signature."""
        cname = str(req.get("person_name") or "对方")
        messages = req.get("messages") if isinstance(req.get("messages"), list) else []
        dossier = req.get("dossier") if isinstance(req.get("dossier"), dict) else None
        if dossier is None:
            dossier = {
                "scene": req.get("scene") or "dating",
                "hard_constraints": req.get("hard_constraints") or [],
                "facts": req.get("facts") or [],
            }
        return self.generate(
            contact_name=cname,
            messages=messages,
            dossier=dossier,
            tone_hint=str(req.get("tone_hint") or ""),
            draft=str(req.get("draft") or ""),
            user_query=str(req.get("user_query") or ""),
            allow_offline_fallback=bool(req.get("allow_offline_fallback", False)),
        )

    def _build_system_prompt(
        self,
        scene: str,
        hard_constraints: List[str],
        facts: List[str],
        routed_skills: List[Dict[str, str]],
        style_rules: List[str],
        edit_pairs: List[Dict[str, str]],
        self_profile: Any,
        tone_hint: str,
    ) -> str:
        parts = [
            "你是顶级中文微信聊天军师。给用户生成 3 条直接能发给对方的真人短句回复，零 AI 味、零客服腔。",
            "硬规则：",
            "1. 每条回复长度 8~24 字为佳，不加句末句号，不加序号引号，只做 1 个主动作，3 条策略明显拉开（稳接/轻趣/推进或共情）；",
            "2. 禁用 AI 黑话（如「我理解你的感受」「对齐预期」「尊重边界」「期待回复」）；",
            "3. 严禁编造用户没说过的行程、订座或承诺；",
        ]
        if hard_constraints:
            parts.append(f"4. 【绝对硬雷区，严禁触碰】：{'；'.join(hard_constraints)}")
        if facts:
            parts.append(f"对方档案记忆：{'；'.join(facts[:8])}")
        if isinstance(self_profile, dict):
            bio = str(self_profile.get("summary") or self_profile.get("bio") or "").strip()
            if bio:
                parts.append(f"用户本人背景：{bio[:120]}")
        if style_rules:
            parts.append("用户真实口癖规则（务必遵守）：" + "；".join(style_rules))
        if edit_pairs:
            ep_str = " | ".join(
                f"原「{e['original_candidate'][:24]}」→用户改为「{e['final_sent_text'][:24]}」"
                for e in edit_pairs[:3]
            )
            parts.append(f"用户最近真实改写样本（优先模仿改后口吻）：{ep_str}")
        if routed_skills:
            sk_lines = [f"- {s['title']}：{s['cue']}" for s in routed_skills if s.get("cue")]
            if sk_lines:
                parts.append("命中的高手实战心法：\n" + "\n".join(sk_lines))
        if tone_hint and tone_hint in _TONE_HINT_PROMPTS:
            parts.append(f"本轮语气指令：{_TONE_HINT_PROMPTS[tone_hint]}")
        elif tone_hint:
            parts.append(f"本轮语气指令：{tone_hint[:60]}")

        parts.append(
            f"当前场景：{scene}。严格只输出单个 JSON 对象，不要任何解释文字：\n"
            '{"replies":[{"tag":"稳接","text":"..."},{"tag":"轻趣","text":"..."},{"tag":"推进","text":"..."}],'
            '"intimacy_score":45,"stage":"熟悉","stop_loss_level":0,"analysis":"≤28字局势一句话","probe_question":"1条不查户口的顺嘴了解问题或空串"}'
        )
        return "\n".join(parts)

    @staticmethod
    def _build_user_prompt(
        cname: str,
        context_text: str,
        last_other: str,
        draft: str,
        user_query: str,
    ) -> str:
        lines = [f"聊天对象：{cname}"]
        if context_text:
            lines.append(f"最近微信记录：\n{context_text}")
        if last_other:
            lines.append(f"对方最新一句：{last_other}")
        if draft.strip():
            lines.append(f"用户输入框当前草稿：{draft.strip()}")
        if user_query.strip():
            lines.append(f"用户私密诉求：{user_query.strip()}")
        if not draft.strip() and not user_query.strip():
            lines.append("请直接针对对方最新一句给出 3 条不同策略的微信原话候选。")
        return "\n".join(lines)

    def _parse_and_vet_llm_output(
        self,
        raw: Optional[Dict[str, Any]],
        cname: str,
        hard_constraints: List[str],
    ) -> Optional[Dict[str, Any]]:
        if not isinstance(raw, dict):
            return None
        raw_items = raw.get("replies")
        if not isinstance(raw_items, list) or not raw_items:
            return None

        cards: List[Dict[str, Any]] = []
        seen_norm: set = set()
        for idx, item in enumerate(raw_items[:5]):
            if isinstance(item, str):
                tag = ["稳接", "轻趣", "推进"][min(idx, 2)]
                txt = item
            elif isinstance(item, dict):
                tag = str(item.get("tag") or ["稳接", "轻趣", "推进"][min(idx, 2)]).strip()[:16]
                txt = str(item.get("text") or "").strip()
            else:
                continue
            txt = self._clean_reply_text(txt)
            if not txt:
                continue
            if any(bad in txt for bad in _AI_CLICHE_BANLIST):
                continue
            if self.violates_fn(txt, hard_constraints):
                continue
            norm = _normalize_text_for_match(txt)
            if norm in seen_norm:
                continue
            seen_norm.add(norm)
            cid = "cand_" + hashlib.sha1(f"{cname}|{txt}".encode("utf-8", errors="ignore")).hexdigest()[:8]
            cards.append({"id": cid, "tag": tag, "text": txt, "twin_predicted_reply": ""})
            if len(cards) >= 3:
                break

        if not cards:
            return None

        try:
            score_val = raw.get("intimacy_score")
            intimacy = max(0, min(100, int(score_val))) if score_val is not None else None
        except Exception:
            intimacy = None
        try:
            stop_loss = max(0, min(3, int(raw.get("stop_loss_level") or 0)))
        except Exception:
            stop_loss = 0
        stage = str(raw.get("stage") or "").strip()[:10]
        if stage in _STAGE_NAMES:
            stage = _STAGE_NAMES[stage]

        return {
            "ok": True,
            "reply_cards": cards,
            "replies": [c["text"] for c in cards],
            "intimacy_score": intimacy,
            "stage": stage,
            "stop_loss_level": stop_loss,
            "analysis": str(raw.get("analysis") or "").strip()[:80],
            "probe_question": str(raw.get("probe_question") or "").strip()[:60],
            "answer": str(raw.get("analysis") or "").strip()[:80],
        }

    @staticmethod
    def _clean_reply_text(text: str) -> str:
        s = str(text or "").strip()
        s = re.sub(r"^(?:\d+[.、)）]\s*)", "", s).strip()
        s = s.strip('"\'“”「」')
        if len(s) > 1 and s.endswith("。") and not s.endswith("。。"):
            s = s[:-1].strip()
        return s[:120]

    def _offline_fallback(
        self,
        cname: str,
        last_other: str,
        scene: str,
        hard_constraints: List[str],
        draft: str,
    ) -> Dict[str, Any]:
        joined_hc = " ".join(hard_constraints)
        if draft.strip():
            cleaned = self._clean_reply_text(draft)
            raw_lines = [
                ("精简", cleaned),
                ("自然", f"行呀，{cleaned[:18]}"),
                ("稳妥", "没问题，你按自己节奏来就行"),
            ]
        elif scene == "workplace":
            raw_lines = [
                ("稳接", "收到，我核对完第一时间发你"),
                ("推进", "这块我整理好了，按原节奏推进还是顺延一天你定"),
                ("省心", "明白，我先按最稳的方案把核心跑通"),
            ]
        else:
            avoid_note = "不辣清淡的" if "不吃辣" in joined_hc else "清静舒服的"
            raw_lines = [
                ("稳接", "刚看到，你忙完这阵没"),
                ("轻趣", "听着今天折腾够呛啊，晚上打算怎么回血"),
                ("推进", f"正好这两天想探家{avoid_note}小馆，看你什么时候有空"),
            ]

        cards = []
        for tag, txt in raw_lines:
            if self.violates_fn(txt, hard_constraints):
                txt = "没问题，按你舒服的节奏来就行"
            cid = "cand_" + hashlib.sha1(f"{cname}|{txt}".encode("utf-8", errors="ignore")).hexdigest()[:8]
            cards.append({"id": cid, "tag": tag, "text": txt, "twin_predicted_reply": ""})

        return {
            "ok": True,
            "used_llm": False,
            "reply_cards": cards,
            "replies": [c["text"] for c in cards],
            "intimacy_score": None,
            "stage": "",
            "stop_loss_level": 0,
            "analysis": "当前为离线安全兜底（在手机主 App 保存/测通模型接口即可激活 AI 预生成）",
            "probe_question": "",
            "answer": "离线安全兜底已生成",
        }
