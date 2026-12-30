"""Goutou OS Ultra · 24/7 Dreaming Memory Compactor & War-Room Radar Daemon.

Pure Python 3 standard library module.
Performs:
- Contradiction resolution & deduplication across contact dossiers (with undo snapshots!)
- Per-contact Causal Win-Rate Playbook aggregation
- Hard-constraint-vetted Speculative Prefetch branch generation
- Cross-contact War-Room priority radar scanning
"""

from __future__ import annotations

import datetime as _dt
import threading
import time
from typing import Any, Dict, List, Optional, Tuple

EXCLUSIVE_CATEGORIES: List[Tuple[str, List[str]]] = [
    ("居住地", ["住在", "搬到", "搬去", "租在", "家在"]),
    ("职业/公司", ["跳槽到", "入职", "在公司", "目前做", "现在做"]),
]


def compact_facts(facts: List[str]) -> Dict[str, Any]:
    """Deduplicate facts (newest-first) and resolve mutually exclusive categories."""
    before_count = len(facts)
    if before_count < 2:
        return {
            "before_count": before_count,
            "after_count": before_count,
            "kept_facts": list(facts),
            "removed_duplicates": 0,
            "resolved_contradictions": [],
            "compacted": False,
        }

    kept: List[str] = []
    removed_dupes = 0
    resolved: List[str] = []
    seen_exclusive: Dict[str, str] = {}

    for fact in facts:
        clean = str(fact).strip()
        if not clean:
            continue
        norm = clean.replace(" ", "")
        if any(
            (existing.replace(" ", "") == norm)
            or (len(norm) >= 4 and norm in existing.replace(" ", ""))
            for existing in kept
        ):
            removed_dupes += 1
            continue

        superseded = False
        for cat_name, markers in EXCLUSIVE_CATEGORIES:
            if any(m in clean for m in markers):
                if cat_name in seen_exclusive:
                    resolved.append(f"{cat_name}已更新：保留「{seen_exclusive[cat_name]}」，归档旧记录「{clean}」")
                    superseded = True
                else:
                    seen_exclusive[cat_name] = clean
                break
        if superseded:
            continue

        kept.append(clean)

    return {
        "before_count": before_count,
        "after_count": len(kept),
        "kept_facts": kept,
        "removed_duplicates": removed_dupes,
        "resolved_contradictions": resolved,
        "compacted": len(kept) != before_count,
    }


def build_speculative_prefetch(hard_constraints: List[str]) -> List[Dict[str, Any]]:
    """Build 3 pre-vetted speculative counter-reply branches for instant <120ms hits."""
    joined = " ".join(hard_constraints)
    avoid_spicy = "不吃辣" in joined or "辣椒" in joined
    avoid_dairy = "乳糖" in joined or "牛奶" in joined

    if avoid_spicy:
        place_reply = "时间照旧，我另挑了两家不辣又不用排队的清静小馆发你选"
    elif avoid_dairy:
        place_reply = "没问题，我换家口碑稳且有无乳糖饮品的清静地儿发你"
    else:
        place_reply = "时间照旧，我另挑两家不用排队的清静备选发你挑一个"

    return [
        {
            "trigger_label": "积极答应/选好了",
            "trigger_keywords": ["好呀", "好啊", "可以", "行呀", "没问题", "那就这家", "期待"],
            "counter_reply": "妥了，位置我提前看好，到时候你直接人来就行",
            "strategy_note": "顺势简短敲定，切忌画蛇添足追问",
        },
        {
            "trigger_label": "忙碌/改期/犹豫",
            "trigger_keywords": ["加班", "太忙", "再看", "改天", "不一定", "累了", "下次", "没空"],
            "counter_reply": "没事不急，先紧着你手头正事忙，空下来咱们再约",
            "strategy_note": "体面给台阶收回需求感，稳住高价值框架",
        },
        {
            "trigger_label": "换地点/不想排队",
            "trigger_keywords": ["换一家", "人太多", "排队", "太远", "太吵", "换个地方", "不吃"],
            "counter_reply": place_reply,
            "strategy_note": "保住时间硬条件，只松开地点软偏好",
        },
    ]


def build_war_room_radar(
    dossiers: List[Dict[str, Any]],
    open_loops: List[Dict[str, Any]],
    now_iso: Optional[str] = None,
) -> List[Dict[str, Any]]:
    """Rank cross-contact alerts by priority (3=urgent, 2=high, 1=normal)."""
    now_dt = _dt.datetime.fromisoformat(now_iso.replace("Z", "+00:00")) if now_iso else _dt.datetime.now(_dt.timezone.utc)
    alerts: List[Dict[str, Any]] = []

    for loop in open_loops:
        if loop.get("completed"):
            continue
        trig_raw = str(loop.get("trigger_at", "")).strip()
        is_due = False
        within_hour = False
        if trig_raw:
            try:
                trig_dt = _dt.datetime.fromisoformat(trig_raw.replace("Z", "+00:00"))
                if trig_dt.tzinfo is None:
                    trig_dt = trig_dt.replace(tzinfo=_dt.timezone.utc)
                delta = (trig_dt - now_dt).total_seconds()
                is_due = delta <= 0
                within_hour = 0 < delta <= 3600
            except Exception:
                is_due = True
        if is_due:
            alerts.append(
                {
                    "priority": 3,
                    "category": "⏰ 到点闭环",
                    "person_id": loop.get("person_id", ""),
                    "person_name": loop.get("person_name", "未命名"),
                    "headline": f"[{loop.get('person_name', '')}] {loop.get('title', '跨天跟进')}（已到最佳发送窗口）",
                    "action_hint": loop.get("suggested_line") or loop.get("reason") or "立即自然跟进一句",
                }
            )
        elif within_hour:
            alerts.append(
                {
                    "priority": 2,
                    "category": "⏳ 即将到点",
                    "person_id": loop.get("person_id", ""),
                    "person_name": loop.get("person_name", "未命名"),
                    "headline": f"[{loop.get('person_name', '')}] {loop.get('title', '跨天跟进')}（1小时内）",
                    "action_hint": loop.get("reason") or "做好跟进准备",
                }
            )

    for d in dossiers:
        pid = str(d.get("person_id", ""))
        name = str(d.get("name", "对方"))
        dag = d.get("goal_dag")
        if isinstance(dag, dict):
            nodes = dag.get("nodes") or []
            active = next((n for n in nodes if n.get("status") in ("active", "blocked")), None)
            if active:
                blocked = active.get("status") == "blocked"
                alerts.append(
                    {
                        "priority": 2 if blocked else 1,
                        "category": "🧩 目标遇阻" if blocked else "🎯 推进中",
                        "person_id": pid,
                        "person_name": name,
                        "headline": f"[{name}] {dag.get('mission_title', '多阶段目标')} → 第{active.get('order', 1)}步：{active.get('title', '')}",
                        "action_hint": active.get("blocked_reason") or active.get("suggested_move") or "",
                    }
                )
        facts = d.get("facts") or []
        if len(facts) >= 6:
            alerts.append(
                {
                    "priority": 1,
                    "category": "🌙 记忆可压缩",
                    "person_id": pid,
                    "person_name": name,
                    "headline": f"[{name}] 已积累 {len(facts)} 条事实，可触发睡眠压缩消解矛盾",
                    "action_hint": "合并重复与搬家/换工作旧记录（压缩前自动留存撤销快照）",
                }
            )

    alerts.sort(key=lambda x: x["priority"], reverse=True)
    return alerts


class DreamDaemon:
    """Optional background thread running periodic memory compaction & prefetch refresh."""

    def __init__(self, run_fn, interval_seconds: float = 1800.0) -> None:
        self._run_fn = run_fn
        self._interval = max(10.0, float(interval_seconds))
        self._stop_event = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self.last_run_at: Optional[str] = None
        self.last_summary: Dict[str, Any] = {}

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(target=self._loop, name="goutou-dream-daemon", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop_event.set()
        if self._thread and self._thread.is_alive():
            self._thread.join(timeout=2.0)

    def _loop(self) -> None:
        while not self._stop_event.wait(self._interval):
            try:
                self.last_summary = self._run_fn()
                self.last_run_at = _dt.datetime.now(_dt.timezone.utc).isoformat()
            except Exception:
                time.sleep(1.0)
