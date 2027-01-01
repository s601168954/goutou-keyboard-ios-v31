"""Goutou OS Ultra · Self-Hosted Private Brain Server (v5.0.7).

Zero external pip dependencies — pure Python 3.9+ stdlib:
- ThreadingHTTPServer + SQLite + human-readable GoutouOS/ Markdown mirror
- Real concurrent 3-specialist parallel debate (ThreadPoolExecutor: Strategist + Empathy + DigitalTwin)
- Real MCP JSON-RPC 2.0 tool ecosystem (`mcp.weather`, `mcp.baike_search`, `mcp.amap_poi`, `mcp.web_fetch`, `mcp.calendar_conflict`, + optional stdio MCP servers)
- Unbypassable deterministic hard-constraint firewall (blocks spicy/dairy/seafood/alcohol/coffee/dynamic violations)
- Real Server-Sent Events (`POST /v1/agent/stream`) + REST (`POST /v1/agent/debate`) matching iOS `GoutouBrainServerClient`
- 24/7 Dreaming Memory Compactor + War-Room Radar + PC Web IDE (`GET /`)
"""

from __future__ import annotations

import argparse
import concurrent.futures
import contextlib
import datetime as _dt
import http.server
import json
import os
import re
import secrets
import sqlite3
import threading
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

try:
    from server.code_sandbox import run_python_sandbox
    from server.dream_daemon import DreamDaemon, build_speculative_prefetch, build_war_room_radar, compact_facts
    from server.live_inbox import LiveInboxManager
    from server.mcp_bridge import MCPToolRegistry
    from server.reply_engine import FastReplyEngine, FeedbackReconciler
    from server.swarm_engine import (
        DynamicSwarmOrchestrator,
        build_dynamic_goal_dag,
        propose_semantic_inline_tab,
        run_true_deep_dream,
    )
    from server.tool_forge import ToolForgeManager
    from server.wechat_companion import WeChatCompanionLoop, detect_ocr_engine_name, get_companion_drop_stats
except ImportError:
    from code_sandbox import run_python_sandbox
    from dream_daemon import DreamDaemon, build_speculative_prefetch, build_war_room_radar, compact_facts
    from live_inbox import LiveInboxManager
    from mcp_bridge import MCPToolRegistry
    from reply_engine import FastReplyEngine, FeedbackReconciler
    from swarm_engine import (
        DynamicSwarmOrchestrator,
        build_dynamic_goal_dag,
        propose_semantic_inline_tab,
        run_true_deep_dream,
    )
    from tool_forge import ToolForgeManager
    from wechat_companion import WeChatCompanionLoop, detect_ocr_engine_name, get_companion_drop_stats

VERSION = "5.0.21"

# Hard-constraint deterministic triggers (matches iOS GoutouKeyboardReActEngine firewall)
HARD_CONSTRAINT_TRIGGERS: List[Tuple[str, List[str], List[str]]] = [
    ("不吃辣", ["火锅", "川菜", "湘菜", "麻辣", "红油", "冒菜", "水煮鱼", "辣"], ["不辣", "清汤", "免辣", "无辣"]),
    ("乳糖", ["奶茶", "芝士", "拿铁", "牛奶", "冰淇淋", "奶油", "奶盖"], ["无乳糖", "燕麦奶", "不含乳", "去奶"]),
    ("海鲜", ["海鲜", "日料自助", "刺身", "生蚝", "螃蟹", "小龙虾", "大闸蟹"], ["不吃海鲜", "无海鲜", "避开海鲜"]),
    ("不喝酒", ["酒吧", "清吧", "喝酒", "微醺", "小酌", "精酿"], ["不喝酒", "无酒精", "甜品"]),
    ("不喝咖啡", ["咖啡", "拿铁", "美式", "手冲", "星巴克"], ["不喝咖啡", "果茶", "无咖啡因"]),
]


def violates_hard_constraints(draft: str, hard_constraints: List[str]) -> Optional[str]:
    """Deterministic unbypassable hard-constraint check (returns violated label or None)."""
    clean = draft.strip()
    if not clean or not hard_constraints:
        return None
    for constraint in hard_constraints:
        c = str(constraint).strip()
        if not c:
            continue
        matched_builtin = False
        for key, bad_terms, safe_overrides in HARD_CONSTRAINT_TRIGGERS:
            if key in c:
                matched_builtin = True
                if any(ok in clean for ok in safe_overrides):
                    continue
                if any(bad in clean for bad in bad_terms):
                    return c
        if not matched_builtin:
            # Dynamic allergen / avoidance rule e.g. "花生过敏" / "对芒果过敏"
            m = re.search(r"对?([\u4e00-\u9fa5A-Za-z0-9]{1,6})(?:过敏|忌口|不耐受)", c)
            if m:
                allergen = m.group(1)
                if allergen in clean and f"不含{allergen}" not in clean and f"无{allergen}" not in clean:
                    return c
    return None


def _strip_reasoning_blocks(text: str) -> str:
    """Remove <think>/<thinking>/<reasoning> blocks emitted by reasoning LLMs before JSON parsing."""
    cleaned = re.sub(r"(?is)<(?:think|thinking|reasoning)>.*?</(?:think|thinking|reasoning)>", "", text)
    cleaned = re.sub(r"(?is)<(?:think|thinking|reasoning)>.*$", "", cleaned)
    return cleaned.strip()


# Reasoning models spend output tokens on thinking first; a small cap silently truncates the JSON.
LLM_MAX_OUTPUT_TOKENS = 4096


def _call_openai_json(
    base_url: str,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.45,
    max_tokens: int = LLM_MAX_OUTPUT_TOKENS,
    timeout: float = 20.0,
) -> Optional[Dict[str, Any]]:
    if not base_url or not model:
        return None
    endpoint = base_url.rstrip("/")
    if not endpoint.endswith("/chat/completions"):
        endpoint = endpoint + "/chat/completions"
    payload = {
        "model": model,
        "temperature": temperature,
        "max_tokens": max_tokens,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
    }
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    req = urllib.request.Request(
        endpoint,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = json.loads(resp.read().decode("utf-8", errors="replace"))
        choices = body.get("choices") or []
        if not choices:
            return None
        raw_content = choices[0].get("message", {}).get("content", "")
        if isinstance(raw_content, list):
            parts = [str(p.get("text", "")) for p in raw_content if isinstance(p, dict) and p.get("type") in (None, "text", "output_text")]
            content = "\n".join(parts).strip()
        else:
            content = str(raw_content or "").strip()
        content = _strip_reasoning_blocks(content)
        if not content:
            return None
        s = content.find("{")
        e = content.rfind("}")
        if s != -1 and e > s:
            parsed = json.loads(content[s : e + 1])
            return parsed if isinstance(parsed, dict) else None
    except Exception:
        return None
    return None


class BrainStore:
    """Thread-safe SQLite store + human-readable `GoutouOS/` Markdown mirror."""

    def __init__(self, data_dir: Path) -> None:
        self.data_dir = Path(data_dir)
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.workspace_dir = self.data_dir / "GoutouOS"
        (self.workspace_dir / "CONTACTS").mkdir(parents=True, exist_ok=True)
        self.db_path = self.data_dir / "goutou_brain.db"
        self._lock = threading.Lock()
        self._last_chat_purge_ts: float = 0.0
        self._init_db()
        self.purge_old_chat_messages(retention_days=30)

    @contextlib.contextmanager
    def _connect(self):
        conn = sqlite3.connect(str(self.db_path))
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def _init_db(self) -> None:
        with self._lock, self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS dossiers (
                    person_id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    scene TEXT DEFAULT 'dating',
                    facts_json TEXT NOT NULL,
                    hard_constraints_json TEXT NOT NULL,
                    goal_dag_json TEXT,
                    snapshots_json TEXT NOT NULL DEFAULT '[]',
                    prefetch_json TEXT NOT NULL DEFAULT '[]',
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS open_loops (
                    id TEXT PRIMARY KEY,
                    person_id TEXT,
                    person_name TEXT,
                    title TEXT NOT NULL,
                    suggested_line TEXT DEFAULT '',
                    trigger_at TEXT DEFAULT '',
                    reason TEXT DEFAULT '',
                    completed INTEGER DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS causal_stats (
                    person_id TEXT NOT NULL,
                    tactic_tag TEXT NOT NULL,
                    wins INTEGER DEFAULT 0,
                    neutrals INTEGER DEFAULT 0,
                    losses INTEGER DEFAULT 0,
                    last_evidence TEXT DEFAULT '',
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY (person_id, tactic_tag)
                );
                CREATE TABLE IF NOT EXISTS kv_meta (
                    k TEXT PRIMARY KEY,
                    v TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS chat_messages (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    contact_name TEXT NOT NULL,
                    role TEXT NOT NULL,
                    text TEXT NOT NULL,
                    text_hash TEXT NOT NULL,
                    source TEXT DEFAULT 'pc_window',
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_chat_messages_contact ON chat_messages(contact_name, id);
                CREATE TABLE IF NOT EXISTS sent_feedback (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    contact_name TEXT NOT NULL,
                    candidate_id TEXT DEFAULT '',
                    original_candidate TEXT DEFAULT '',
                    final_sent_text TEXT NOT NULL,
                    edit_type TEXT NOT NULL,
                    trigger_source TEXT DEFAULT 'keyboard',
                    verified_sent INTEGER DEFAULT 0,
                    created_at TEXT NOT NULL,
                    verified_at TEXT DEFAULT ''
                );
                CREATE INDEX IF NOT EXISTS idx_sent_feedback_contact ON sent_feedback(contact_name, id);
                CREATE TABLE IF NOT EXISTS style_rules (
                    rule_key TEXT PRIMARY KEY,
                    rule_text TEXT NOT NULL,
                    evidence_count INTEGER DEFAULT 1,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS contact_aliases (
                    alias_norm TEXT PRIMARY KEY,
                    canonical_name TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                """
            )

    def upsert_dossier(self, dossier: Dict[str, Any]) -> Dict[str, Any]:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        pid = str(dossier.get("person_id") or dossier.get("personID") or "default").strip()
        name = str(dossier.get("name") or "对方").strip()
        scene = str(dossier.get("scene") or "dating").strip()
        facts = [str(f).strip() for f in (dossier.get("facts") or []) if str(f).strip()]
        hard = [str(c).strip() for c in (dossier.get("hard_constraints") or []) if str(c).strip()]
        dag = dossier.get("goal_dag")
        prefetch = build_speculative_prefetch(hard)

        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT snapshots_json FROM dossiers WHERE person_id = ?", (pid,)).fetchone()
            snapshots_json = row["snapshots_json"] if row else "[]"
            conn.execute(
                """
                INSERT INTO dossiers (person_id, name, scene, facts_json, hard_constraints_json, goal_dag_json, snapshots_json, prefetch_json, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(person_id) DO UPDATE SET
                    name = excluded.name,
                    scene = excluded.scene,
                    facts_json = excluded.facts_json,
                    hard_constraints_json = excluded.hard_constraints_json,
                    goal_dag_json = COALESCE(excluded.goal_dag_json, dossiers.goal_dag_json),
                    prefetch_json = excluded.prefetch_json,
                    updated_at = excluded.updated_at
                """,
                (
                    pid,
                    name,
                    scene,
                    json.dumps(facts, ensure_ascii=False),
                    json.dumps(hard, ensure_ascii=False),
                    json.dumps(dag, ensure_ascii=False) if dag is not None else None,
                    snapshots_json,
                    json.dumps(prefetch, ensure_ascii=False),
                    now,
                ),
            )

        self._write_dossier_markdown(pid, name, scene, facts, hard, dag)
        return self.get_dossier(pid) or {}

    def _write_dossier_markdown(
        self,
        pid: str,
        name: str,
        scene: str,
        facts: List[str],
        hard: List[str],
        dag: Optional[Dict[str, Any]],
    ) -> None:
        safe_pid = re.sub(r"[^A-Za-z0-9._-]", "_", pid)[:64] or "default"
        pdir = self.workspace_dir / "CONTACTS" / safe_pid
        pdir.mkdir(parents=True, exist_ok=True)
        lines = [
            f"# {name} · Goutou Brain 活体档案",
            f"- 场景：{scene}",
            "",
            "## 硬约束（绝不触碰）",
            *([f"- [硬] {c}" for c in hard] or ["- 暂无"]),
            "",
            "## 事实与记忆",
            *([f"- {f}" for f in facts] or ["- 暂无"]),
        ]
        if isinstance(dag, dict):
            lines += ["", f"## 目标路线图：{dag.get('mission_title', '')}"]
            for node in dag.get("nodes") or []:
                lines.append(f"- [{node.get('status', 'pending')}] {node.get('order', '')}. {node.get('title', '')}")
        (pdir / "DOSSIER.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    def get_dossier(self, person_id: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT * FROM dossiers WHERE person_id = ?", (person_id,)).fetchone()
            return self._row_to_dossier(row) if row else None

    def list_dossiers(self) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute("SELECT * FROM dossiers ORDER BY updated_at DESC").fetchall()
            return [self._row_to_dossier(r) for r in rows]

    @staticmethod
    def _row_to_dossier(row: sqlite3.Row) -> Dict[str, Any]:
        return {
            "person_id": row["person_id"],
            "name": row["name"],
            "scene": row["scene"],
            "facts": json.loads(row["facts_json"] or "[]"),
            "hard_constraints": json.loads(row["hard_constraints_json"] or "[]"),
            "goal_dag": json.loads(row["goal_dag_json"]) if row["goal_dag_json"] else None,
            "snapshots": json.loads(row["snapshots_json"] or "[]"),
            "prefetch": json.loads(row["prefetch_json"] or "[]"),
            "updated_at": row["updated_at"],
        }

    def upsert_open_loops(self, loops: List[Dict[str, Any]]) -> None:
        with self._lock, self._connect() as conn:
            for item in loops:
                lid = str(item.get("id") or f"loop-{int(time.time()*1000)}")
                conn.execute(
                    """
                    INSERT INTO open_loops (id, person_id, person_name, title, suggested_line, trigger_at, reason, completed)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        suggested_line = excluded.suggested_line,
                        trigger_at = excluded.trigger_at,
                        reason = excluded.reason,
                        completed = excluded.completed
                    """,
                    (
                        lid,
                        str(item.get("person_id", "")),
                        str(item.get("person_name", "")),
                        str(item.get("title", "跨天跟进")),
                        str(item.get("suggested_line", "")),
                        str(item.get("trigger_at", "")),
                        str(item.get("reason", "")),
                        1 if item.get("completed") else 0,
                    ),
                )

    def list_open_loops(self) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute("SELECT * FROM open_loops").fetchall()
            return [
                {
                    "id": r["id"],
                    "person_id": r["person_id"],
                    "person_name": r["person_name"],
                    "title": r["title"],
                    "suggested_line": r["suggested_line"],
                    "trigger_at": r["trigger_at"],
                    "reason": r["reason"],
                    "completed": bool(r["completed"]),
                }
                for r in rows
            ]

    def upsert_causal_stats(self, stats: List[Dict[str, Any]]) -> None:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            for s in stats:
                pid = str(s.get("person_id", "global"))
                tag = str(s.get("tactic_tag", "自然短句稳聊"))
                conn.execute(
                    """
                    INSERT INTO causal_stats (person_id, tactic_tag, wins, neutrals, losses, last_evidence, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(person_id, tactic_tag) DO UPDATE SET
                        wins = excluded.wins,
                        neutrals = excluded.neutrals,
                        losses = excluded.losses,
                        last_evidence = excluded.last_evidence,
                        updated_at = excluded.updated_at
                    """,
                    (
                        pid,
                        tag,
                        int(s.get("wins", 0)),
                        int(s.get("neutrals", 0)),
                        int(s.get("losses", 0)),
                        str(s.get("last_evidence", "")),
                        now,
                    ),
                )

    def list_causal_summary(self) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT tactic_tag, SUM(wins) AS wins, SUM(neutrals) AS neutrals, SUM(losses) AS losses
                FROM causal_stats
                GROUP BY tactic_tag
                """
            ).fetchall()
        out = []
        for r in rows:
            total = int(r["wins"]) + int(r["neutrals"]) + int(r["losses"])
            win_rate = round(int(r["wins"]) / total * 100) if total > 0 else 50
            out.append(
                {
                    "tactic_tag": r["tactic_tag"],
                    "wins": int(r["wins"]),
                    "neutrals": int(r["neutrals"]),
                    "losses": int(r["losses"]),
                    "total": total,
                    "win_rate": win_rate,
                }
            )
        out.sort(key=lambda x: (x["win_rate"], x["wins"]), reverse=True)
        return out

    def set_meta(self, key: str, value: Any) -> None:
        with self._lock, self._connect() as conn:
            conn.execute(
                "INSERT INTO kv_meta (k, v) VALUES (?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v",
                (key, json.dumps(value, ensure_ascii=False)),
            )

    def get_meta(self, key: str) -> Any:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT v FROM kv_meta WHERE k = ?", (key,)).fetchone()
            return json.loads(row["v"]) if row else None

    def purge_old_chat_messages(self, retention_days: int = 30) -> int:
        """Delete chat_messages older than `retention_days` (default 30 days)."""
        cutoff = (
            _dt.datetime.now(_dt.timezone.utc) - _dt.timedelta(days=max(1, int(retention_days)))
        ).isoformat()
        with self._lock, self._connect() as conn:
            cur = conn.execute("DELETE FROM chat_messages WHERE created_at < ?", (cutoff,))
            deleted = int(cur.rowcount or 0)
        self._last_chat_purge_ts = time.time()
        return deleted

    def append_chat_messages(self, contact_name: str, messages: List[Dict[str, str]], source: str = "pc_window") -> int:
        cname = str(contact_name or "").strip()
        if not cname or not messages:
            return 0
        if (time.time() - self._last_chat_purge_ts) >= 21600.0:
            try:
                self.purge_old_chat_messages(retention_days=30)
            except Exception:
                pass
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        inserted = 0
        with self._lock, self._connect() as conn:
            recent_rows = conn.execute(
                "SELECT text_hash FROM chat_messages WHERE contact_name = ? ORDER BY id DESC LIMIT 12",
                (cname,),
            ).fetchall()
            recent_hashes = {r["text_hash"] for r in recent_rows}
            for m in messages:
                role = "me" if str(m.get("role", "other")).lower() == "me" else "other"
                txt = str(m.get("text", "")).strip()[:400]
                if not txt:
                    continue
                h = f"{role}:{txt}"
                if h in recent_hashes:
                    continue
                conn.execute(
                    "INSERT INTO chat_messages (contact_name, role, text, text_hash, source, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    (cname, role, txt, h, source[:32], now),
                )
                recent_hashes.add(h)
                inserted += 1
        return inserted

    def list_recent_messages(
        self,
        contact_name: str,
        role: Optional[str] = None,
        limit: int = 12,
    ) -> List[Dict[str, str]]:
        cname = str(contact_name or "").strip()
        if not cname:
            return []
        with self._lock, self._connect() as conn:
            if role:
                rows = conn.execute(
                    "SELECT role, text, created_at FROM chat_messages WHERE contact_name = ? AND role = ? ORDER BY id DESC LIMIT ?",
                    (cname, role, max(1, int(limit))),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT role, text, created_at FROM chat_messages WHERE contact_name = ? ORDER BY id DESC LIMIT ?",
                    (cname, max(1, int(limit))),
                ).fetchall()
        return [{"role": r["role"], "text": r["text"], "created_at": r["created_at"]} for r in reversed(rows)]

    def insert_sent_feedback(
        self,
        contact_name: str,
        candidate_id: str,
        original_candidate: str,
        final_sent_text: str,
        edit_type: str,
        trigger_source: str = "keyboard",
        verified_sent: bool = False,
    ) -> Dict[str, Any]:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            cur = conn.execute(
                """
                INSERT INTO sent_feedback
                    (contact_name, candidate_id, original_candidate, final_sent_text, edit_type, trigger_source, verified_sent, created_at, verified_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    contact_name,
                    candidate_id,
                    original_candidate,
                    final_sent_text,
                    edit_type,
                    trigger_source,
                    1 if verified_sent else 0,
                    now,
                    now if verified_sent else "",
                ),
            )
            fid = int(cur.lastrowid or 0)
        return {
            "id": fid,
            "contact_name": contact_name,
            "candidate_id": candidate_id,
            "original_candidate": original_candidate,
            "final_sent_text": final_sent_text,
            "edit_type": edit_type,
            "verified_sent": verified_sent,
            "created_at": now,
        }

    def list_unverified_feedback(self, contact_name: str, within_seconds: float = 90.0) -> List[Dict[str, Any]]:
        cutoff = (_dt.datetime.now(_dt.timezone.utc) - _dt.timedelta(seconds=max(5.0, within_seconds))).isoformat()
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT * FROM sent_feedback
                WHERE contact_name = ? AND verified_sent = 0 AND created_at >= ?
                ORDER BY id DESC LIMIT 10
                """,
                (contact_name, cutoff),
            ).fetchall()
        return [dict(r) for r in rows]

    def mark_feedback_verified(self, feedback_id: int, final_sent_text: str, edit_type: str) -> None:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            conn.execute(
                "UPDATE sent_feedback SET verified_sent = 1, final_sent_text = ?, edit_type = ?, verified_at = ? WHERE id = ?",
                (final_sent_text[:400], edit_type, now, int(feedback_id)),
            )

    def list_recent_feedback(self, contact_name: str, limit: int = 10) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM sent_feedback WHERE contact_name = ? ORDER BY id DESC LIMIT ?",
                (contact_name, max(1, int(limit))),
            ).fetchall()
        return [dict(r) for r in rows]

    def list_recent_edit_pairs(self, limit: int = 5) -> List[Dict[str, str]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT contact_name, original_candidate, final_sent_text, verified_sent
                FROM sent_feedback
                WHERE edit_type = 'edited' AND original_candidate != ''
                ORDER BY verified_sent DESC, id DESC LIMIT ?
                """,
                (max(1, int(limit)),),
            ).fetchall()
        return [
            {
                "contact_name": r["contact_name"],
                "original_candidate": r["original_candidate"],
                "final_sent_text": r["final_sent_text"],
                "verified_sent": bool(r["verified_sent"]),
            }
            for r in rows
        ]

    def count_verified_feedback(self) -> int:
        """Count ONLY adopted-candidate feedback rows that were verified as sent."""
        with self._lock, self._connect() as conn:
            row = conn.execute(
                """
                SELECT COUNT(*) AS c FROM sent_feedback
                WHERE verified_sent = 1
                  AND edit_type IN ('verbatim', 'edited')
                  AND (TRIM(original_candidate) != '' OR TRIM(candidate_id) != '')
                """
            ).fetchone()
            return int(row["c"]) if row else 0

    def bump_style_rule(self, rule_key: str, rule_text: str) -> int:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO style_rules (rule_key, rule_text, evidence_count, updated_at)
                VALUES (?, ?, 1, ?)
                ON CONFLICT(rule_key) DO UPDATE SET
                    rule_text = excluded.rule_text,
                    evidence_count = style_rules.evidence_count + 1,
                    updated_at = excluded.updated_at
                """,
                (rule_key[:40], rule_text[:120], now),
            )
            row = conn.execute("SELECT evidence_count FROM style_rules WHERE rule_key = ?", (rule_key[:40],)).fetchone()
            return int(row["evidence_count"]) if row else 1

    def list_active_style_rules(self, min_count: int = 2, limit: int = 8) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT rule_key, rule_text, evidence_count, updated_at FROM style_rules WHERE evidence_count >= ? ORDER BY evidence_count DESC, updated_at DESC LIMIT ?",
                (max(1, int(min_count)), max(1, int(limit))),
            ).fetchall()
        return [dict(r) for r in rows]

    def upsert_contact_alias(self, alias_raw: str, canonical_name: str) -> None:
        alias_norm = str(alias_raw or "").strip().lower()
        canon = str(canonical_name or "").strip()
        if not alias_norm or not canon or alias_norm == canon.lower():
            return
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            conn.execute(
                "INSERT INTO contact_aliases (alias_norm, canonical_name, updated_at) VALUES (?, ?, ?) ON CONFLICT(alias_norm) DO UPDATE SET canonical_name = excluded.canonical_name, updated_at = excluded.updated_at",
                (alias_norm[:40], canon[:40], now),
            )

    def list_contact_aliases(self) -> Dict[str, str]:
        with self._lock, self._connect() as conn:
            rows = conn.execute("SELECT alias_norm, canonical_name FROM contact_aliases").fetchall()
        return {str(r["alias_norm"]): str(r["canonical_name"]) for r in rows}

    def run_dream_compaction(self, person_id: Optional[str] = None) -> Dict[str, Any]:
        """Run Dreaming memory compaction with reversible snapshots across one or all contacts."""
        try:
            self.purge_old_chat_messages(retention_days=30)
        except Exception:
            pass
        targets = [self.get_dossier(person_id)] if person_id else self.list_dossiers()
        reports: List[Dict[str, Any]] = []
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()

        for d in targets:
            if not d:
                continue
            res = compact_facts(d["facts"])
            if res["compacted"]:
                snaps = list(d.get("snapshots") or [])
                snaps.insert(0, {"saved_at": now, "reason": "睡眠记忆压缩前备份", "facts": list(d["facts"])})
                snaps = snaps[:8]
                with self._lock, self._connect() as conn:
                    conn.execute(
                        "UPDATE dossiers SET facts_json = ?, snapshots_json = ?, updated_at = ? WHERE person_id = ?",
                        (
                            json.dumps(res["kept_facts"], ensure_ascii=False),
                            json.dumps(snaps, ensure_ascii=False),
                            now,
                            d["person_id"],
                        ),
                    )
                self._write_dossier_markdown(
                    d["person_id"], d["name"], d["scene"], res["kept_facts"], d["hard_constraints"], d.get("goal_dag")
                )
            reports.append(
                {
                    "person_id": d["person_id"],
                    "name": d["name"],
                    "before_count": res["before_count"],
                    "after_count": res["after_count"],
                    "removed_duplicates": res["removed_duplicates"],
                    "resolved_contradictions": res["resolved_contradictions"],
                    "compacted": res["compacted"],
                }
            )

        radar = build_war_room_radar(self.list_dossiers(), self.list_open_loops())
        return {
            "compacted_contacts": sum(1 for r in reports if r["compacted"]),
            "reports": reports,
            "radar_count": len(radar),
            "ran_at": now,
        }


class BrainOrchestrator:
    """Concurrent 3-specialist debate + MCP enrichment + deterministic firewall."""

    def __init__(
        self,
        store: BrainStore,
        mcp: MCPToolRegistry,
        llm_base_url: str = "",
        llm_api_key: str = "",
        fast_model: str = "",
        deep_model: str = "",
        vision_model: str = "",
    ) -> None:
        self.store = store
        self.mcp = mcp
        self.llm_base_url = llm_base_url
        self.llm_api_key = llm_api_key
        self.fast_model = fast_model
        self.deep_model = deep_model
        self.vision_model = vision_model

    def configured_models(self) -> List[str]:
        return [m for m in [self.fast_model, self.deep_model, self.vision_model] if m]

    def run_parallel_debate(self, req: Dict[str, Any], event_cb=None) -> Dict[str, Any]:
        query = str(req.get("query", "")).strip()
        person_name = str(req.get("person_name", "对方")).strip() or "对方"
        scene = str(req.get("scene", "dating")).strip() or "dating"
        city = str(req.get("city", "上海")).strip() or "上海"
        public_context = str(req.get("public_context", "")).strip()
        hard_constraints = [str(c).strip() for c in (req.get("hard_constraints") or []) if str(c).strip()]
        causal_dir = str(req.get("causal_directive", "")).strip()
        goal_dir = str(req.get("goal_directive", "")).strip()
        fast_model = str(req.get("fast_model") or self.fast_model).strip()
        deep_model = str(req.get("deep_model") or self.deep_model).strip()

        def emit(ev: Dict[str, Any]) -> None:
            if event_cb:
                event_cb(ev)

        # 1. Decide & invoke relevant MCP tools concurrently with specialists
        mcp_evidence: List[Dict[str, str]] = []
        tool_jobs: List[Tuple[str, Dict[str, Any]]] = []
        joined_q = f"{query} {public_context}"
        if any(k in joined_q for k in ["天气", "下雨", "出门", "周末", "见面", "约"]):
            tool_jobs.append(("mcp.weather", {"city": city}))
        if any(k in joined_q for k in ["吃", "火锅", "餐厅", "换一家", "咖啡", "清吧", "排队"]):
            tool_jobs.append(("mcp.amap_poi", {"city": city, "keyword": "安静餐厅", "avoid": hard_constraints}))
        if any(k in joined_q for k in ["明天", "周六", "周日", "晚上", "时间", "日程"]):
            tool_jobs.append(("mcp.calendar_conflict", {"period": "晚上"}))

        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
            mcp_futs = {pool.submit(self.mcp.call_tool, tname, targs): tname for tname, targs in tool_jobs}
            for fut in concurrent.futures.as_completed(mcp_futs):
                tname = mcp_futs[fut]
                try:
                    res = fut.result()
                    sc = res.get("structuredContent") or {}
                    summary = str(sc.get("summary") or "")
                    if summary:
                        ev_item = {"tool": tname, "summary": summary}
                        mcp_evidence.append(ev_item)
                        emit({"type": "mcp", **ev_item})
                except Exception:
                    pass

            mcp_context = "\n".join(f"- [{e['tool']}] {e['summary']}" for e in mcp_evidence)

            f_strat = pool.submit(
                self._specialist_strategist,
                person_name, scene, query, public_context, hard_constraints, causal_dir, goal_dir, mcp_context, deep_model,
            )
            f_emp = pool.submit(
                self._specialist_empathy,
                person_name, scene, query, public_context, hard_constraints, mcp_context, fast_model,
            )
            strat = f_strat.result()
            emit({"type": "specialist", **strat})
            emp = f_emp.result()
            emit({"type": "specialist", **emp})

            # Concurrent Digital Twin stress test of both specialist drafts
            f_twin_a = pool.submit(self._digital_twin_eval, person_name, strat["proposed_line"], hard_constraints, fast_model)
            f_twin_b = pool.submit(self._digital_twin_eval, person_name, emp["proposed_line"], hard_constraints, fast_model)
            twin_a = f_twin_a.result()
            twin_b = f_twin_b.result()

        winner = twin_a if twin_a["score_delta"] >= twin_b["score_delta"] else twin_b
        delta_s = f"+{winner['score_delta']}" if winner["score_delta"] >= 0 else str(winner["score_delta"])
        twin_spec = {
            "role": "twinCritic",
            "badge": f"孪生{person_name[:4]} {delta_s}",
            "thesis": f"优胜句预计回「{winner['predicted_reply']}」｜内心：{winner['inner_os']}",
            "proposed_line": winner["draft_tested"],
            "score_delta": winner["score_delta"],
        }
        emit({"type": "specialist", **twin_spec})

        # Unbypassable deterministic hard-constraint firewall
        candidates = sorted(
            [
                ("🏆 辩论胜出 · 操盘" if twin_a["score_delta"] >= twin_b["score_delta"] else "🎯 理性操盘", strat["proposed_line"], twin_a),
                ("🏆 辩论胜出 · 共鸣" if twin_b["score_delta"] > twin_a["score_delta"] else "🫀 温暖共鸣", emp["proposed_line"], twin_b),
            ],
            key=lambda x: x[2]["score_delta"],
            reverse=True,
        )

        reply_cards: List[Dict[str, Any]] = []
        filtered_count = 0
        for tag, text, twin in candidates:
            if violates_hard_constraints(text, hard_constraints):
                filtered_count += 1
                continue
            reply_cards.append(
                {
                    "tag": tag,
                    "text": text,
                    "twin_verdict": twin["verdict"],
                    "twin_predicted_reply": twin["predicted_reply"],
                    "score_delta": twin["score_delta"],
                }
            )

        # If every draft tripped a hard constraint, synthesize a guaranteed-safe fallback card
        if not reply_cards:
            safe_line = self._safe_fallback_line(scene, hard_constraints)
            reply_cards.append(
                {
                    "tag": "🛡️ 防火墙安全兜底",
                    "text": safe_line,
                    "twin_verdict": "🟢 已绕开全部硬约束",
                    "twin_predicted_reply": "好呀，听着挺舒服的",
                    "score_delta": 1,
                }
            )

        voice_spec = {
            "role": "voiceSynthesizer",
            "badge": f"拦截{filtered_count}雷" if filtered_count > 0 else "口癖已对齐",
            "thesis": f"已通过云端硬约束防火墙与口癖校验（{len(reply_cards)} 条）",
            "proposed_line": reply_cards[0]["text"],
            "score_delta": reply_cards[0].get("score_delta", 1),
        }
        emit({"type": "specialist", **voice_spec})

        mcp_note = f"（融合 {len(mcp_evidence)} 条实时 MCP 外部证据）" if mcp_evidence else ""
        answer = (
            f"☁️ 私有大脑并发 3 专家辩论完成{mcp_note}："
            f"操盘手主张「{strat['thesis'][:24]}」，共鸣师主张「{emp['thesis'][:24]}」，"
            f"孪生{person_name}预演 {delta_s}。"
        )
        result = {
            "answer": answer,
            "specialists": [strat, emp, twin_spec, voice_spec],
            "reply_cards": reply_cards,
            "sandbox_branches": [
                "若对方积极接住：直接定下具体时间地点，切忌多句解释",
                "若对方忙碌或缓一步：体面给台阶收回需求感，留到下次窗口",
            ],
            "mcp_evidence": mcp_evidence,
            "filtered_unsafe_count": filtered_count,
        }
        emit({"type": "done", **result})
        return result

    def _specialist_strategist(
        self,
        person_name: str,
        scene: str,
        query: str,
        public_context: str,
        hard_constraints: List[str],
        causal_dir: str,
        goal_dir: str,
        mcp_context: str,
        model: str,
    ) -> Dict[str, Any]:
        if self.llm_base_url and model:
            sys_p = (
                "你是并发辩论中的「🎯 理性操盘手」。专注框架感、低需求感与可执行二选一，严禁触发硬约束。\n"
                f"硬约束：{hard_constraints}\n{causal_dir}\n{goal_dir}\n外部MCP事实：\n{mcp_context}\n"
                '只输出严格 JSON：{"thesis":"≤24字策略","line":"1条直接可发的自然微信原话"}'
            )
            usr_p = f"对象：{person_name}（场景 {scene}）\n上下文：{public_context}\n诉求：{query}"
            parsed = _call_openai_json(self.llm_base_url, self.llm_api_key, model, sys_p, usr_p, temperature=0.45)
            if parsed and str(parsed.get("line", "")).strip():
                return {
                    "role": "strategist",
                    "badge": "操盘手",
                    "thesis": str(parsed.get("thesis", "低需求感推进核心目标")).strip()[:40],
                    "proposed_line": str(parsed["line"]).strip(),
                    "score_delta": None,
                }

        if scene == "workplace" or any(k in query for k in ["老板", "领导", "汇报", "延期"]):
            return {
                "role": "strategist",
                "badge": "操盘手",
                "thesis": "结论先行+递两个可执行方案让上级拍板",
                "proposed_line": "核心进度已稳妥就绪，新增项预计多2天；方案A先按原期上、方案B顺延两天齐发，您看先走哪版？",
                "score_delta": None,
            }
        if scene == "negotiation" or any(k in query for k in ["谈薪", "报价", "合同", "涨薪"]):
            return {
                "role": "strategist",
                "badge": "操盘手",
                "thesis": "锚定交付价值，让步必换对等条件",
                "proposed_line": "报价已按标准交付压到很实在，如果能锁定长期合作或聚焦核心模块，我可以帮您争取更优打包价",
                "score_delta": None,
            }
        safe_line = self._safe_fallback_line(scene, hard_constraints)
        return {
            "role": "strategist",
            "badge": "操盘手",
            "thesis": "保住时间硬条件，给两家避雷清静备选",
            "proposed_line": safe_line,
            "score_delta": None,
        }

    def _specialist_empathy(
        self,
        person_name: str,
        scene: str,
        query: str,
        public_context: str,
        hard_constraints: List[str],
        mcp_context: str,
        model: str,
    ) -> Dict[str, Any]:
        if self.llm_base_url and model:
            sys_p = (
                "你是并发辩论中的「🫀 情绪共鸣师」。读懂潜台词、降低对方压力、用温暖零套话的口吻拉近信任，严禁触发硬约束。\n"
                f"硬约束：{hard_constraints}\n外部MCP事实：\n{mcp_context}\n"
                '只输出严格 JSON：{"thesis":"≤24字切入点","line":"1条自然温暖微信原话"}'
            )
            usr_p = f"对象：{person_name}（场景 {scene}）\n上下文：{public_context}\n诉求：{query}"
            parsed = _call_openai_json(self.llm_base_url, self.llm_api_key, model, sys_p, usr_p, temperature=0.5)
            if parsed and str(parsed.get("line", "")).strip():
                return {
                    "role": "empathy",
                    "badge": "共鸣师",
                    "thesis": str(parsed.get("thesis", "零压力接住对方情绪")).strip()[:40],
                    "proposed_line": str(parsed["line"]).strip(),
                    "score_delta": None,
                }

        if scene == "workplace" or any(k in query for k in ["老板", "领导", "汇报"]):
            return {
                "role": "empathy",
                "badge": "共鸣师",
                "thesis": "先体谅节点紧迫感，再稳住交付信心",
                "proposed_line": "理解这版节奏紧，我今晚先把核心功能稳妥跑通，顺带把折中排期发您确认",
                "score_delta": None,
            }
        return {
            "role": "empathy",
            "badge": "共鸣师",
            "thesis": "替对方省心不施压，留足舒服松弛感",
            "proposed_line": "别太赶，按你舒服的节奏来，清静合胃口的去处我挑两家发你看就行",
            "score_delta": None,
        }

    def _digital_twin_eval(
        self,
        person_name: str,
        draft: str,
        hard_constraints: List[str],
        model: str,
    ) -> Dict[str, Any]:
        violated = violates_hard_constraints(draft, hard_constraints)
        if violated:
            return {
                "draft_tested": draft,
                "verdict": f"🔴 踩硬雷：{violated}",
                "predicted_reply": "我之前说过不行呀，还是算了吧",
                "inner_os": f"对方完全没记住我的「{violated}」硬条件",
                "score_delta": -5,
            }
        if self.llm_base_url and model:
            sys_p = (
                f"你现在是「{person_name}」的数字孪生分身，对用户准备发的句子做真实心理压测。\n"
                '只输出严格 JSON：{"predicted_reply":"预计回复","inner_os":"内心真实想法","score_delta":-3到3整数,"verdict":"🟢/🟡/🔴一句话结论"}'
            )
            parsed = _call_openai_json(self.llm_base_url, self.llm_api_key, model, sys_p, f"准备发：{draft}", temperature=0.3)
            if parsed and str(parsed.get("predicted_reply", "")).strip():
                return {
                    "draft_tested": draft,
                    "verdict": str(parsed.get("verdict", "🟢 预演自然合规")),
                    "predicted_reply": str(parsed["predicted_reply"]).strip(),
                    "inner_os": str(parsed.get("inner_os", "分寸舒服，愿意接话")).strip(),
                    "score_delta": max(-5, min(5, int(parsed.get("score_delta", 2)))),
                }
        return {
            "draft_tested": draft,
            "verdict": "🟢 孪生压测通过",
            "predicted_reply": "好呀，你发我看看选哪家",
            "inner_os": "既记着我的习惯又不用操心，挺加分",
            "score_delta": 2,
        }

    @staticmethod
    def _safe_fallback_line(scene: str, hard_constraints: List[str]) -> str:
        joined = " ".join(hard_constraints)
        if scene == "workplace":
            return "核心进展已梳理好，整理了A/B两套推进排期发您拍板"
        if "不吃辣" in joined and "乳糖" in joined:
            return "时间照旧，我挑两家不辣、不含乳制品又不用排队的清静小馆发你选"
        if "不吃辣" in joined:
            return "时间照旧，我另挑两家不辣又不用排队的清静小馆发你选一个就行"
        if "乳糖" in joined:
            return "没问题，我另找两家口碑稳且有无乳糖饮品的清静去处发你选"
        return "时间先不动，我挑两家清静不用排队的备选发你选一个就行"


class GoutouBrainServer:
    """High-level wrapper managing HTTP server, store, MCP bridge, and DreamDaemon."""

    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 8765,
        data_dir: Optional[Path] = None,
        auth_token: str = "",
        llm_base_url: str = "",
        llm_api_key: str = "",
        fast_model: str = "",
        deep_model: str = "",
        vision_model: str = "",
        allow_network: bool = True,
        enable_dream_daemon: bool = False,
        enable_wechat_companion: bool = False,
        keep_wechat_bottom: bool = True,
        on_demand_wechat: bool = True,
        auto_hide_seconds: float = 30.0,
    ) -> None:
        self.host = host
        self.port = port
        self.auth_token = auth_token.strip()
        self._token_autogenerated = False
        # Security hardening: never expose an unauthenticated server on non-loopback interfaces
        if self.host not in ("127.0.0.1", "localhost", "::1") and not self.auth_token:
            self.auth_token = secrets.token_urlsafe(24)
            self._token_autogenerated = True
        self.started_at = time.time()
        self.data_dir = Path(data_dir) if data_dir else (Path(__file__).resolve().parent / "data")
        self.llm_config_path = self.data_dir / "llm_config.json"
        if not llm_base_url:
            saved_llm = self._load_persisted_llm_config()
            if saved_llm:
                llm_base_url = str(saved_llm.get("llm_base_url", "")).strip()
                llm_api_key = str(saved_llm.get("llm_api_key", "")).strip()
                fast_model = str(saved_llm.get("fast_model", "")).strip()
                deep_model = str(saved_llm.get("deep_model", "")).strip()
                vision_model = str(saved_llm.get("vision_model", "")).strip()
        self.web_console_path = Path(__file__).resolve().parent / "web_console.html"
        self.store = BrainStore(self.data_dir)
        self.mcp = MCPToolRegistry(self.data_dir, allow_network=allow_network)
        self.tool_forge = ToolForgeManager(self.data_dir)
        self.tool_forge.load_into_registry(self.mcp)
        self.orchestrator = BrainOrchestrator(
            store=self.store,
            mcp=self.mcp,
            llm_base_url=llm_base_url,
            llm_api_key=llm_api_key,
            fast_model=fast_model,
            deep_model=deep_model,
            vision_model=vision_model,
        )
        llm_fn = (
            (lambda s, u, m, t, mt: _call_openai_json(llm_base_url, llm_api_key, m, s, u, temperature=t, max_tokens=mt))
            if llm_base_url
            else None
        )
        self.swarm = DynamicSwarmOrchestrator(
            mcp_registry=self.mcp,
            tool_forge=self.tool_forge,
            violates_fn=violates_hard_constraints,
            llm_json_fn=llm_fn,
            fast_model=fast_model,
            deep_model=deep_model,
        )
        self._llm_json_fn = llm_fn
        self.feedback_reconciler = FeedbackReconciler(self.store)
        self.reply_engine = FastReplyEngine(
            store=self.store,
            violates_fn=violates_hard_constraints,
            llm_json_fn=llm_fn,
            fast_model=fast_model or deep_model,
            deep_model=deep_model or fast_model,
        )
        self.live_inbox = LiveInboxManager(
            store=self.store,
            reply_generator=(self.reply_engine.generate_for_inbox if self.reply_engine.is_llm_ready() else None),
            feedback_reconciler=self.feedback_reconciler,
        )
        self.wechat_companion = WeChatCompanionLoop(
            ingest_fn=self.live_inbox.ingest_snapshot,
            interval_seconds=1.8,
            keep_bottom=keep_wechat_bottom,
            on_demand=on_demand_wechat,
            auto_hide_seconds=auto_hide_seconds,
        )
        self._enable_wechat_companion = enable_wechat_companion
        self.dream_daemon = DreamDaemon(self.store.run_dream_compaction, interval_seconds=1800.0)
        self._enable_dream_daemon = enable_dream_daemon
        self._httpd: Optional[http.server.ThreadingHTTPServer] = None
        self._thread: Optional[threading.Thread] = None

    def _load_persisted_llm_config(self) -> Optional[Dict[str, Any]]:
        for p in (self.llm_config_path, Path.home() / ".goutou_brain" / "llm_config.json"):
            if p.exists():
                try:
                    data = json.loads(p.read_text(encoding="utf-8"))
                    if isinstance(data, dict) and str(data.get("llm_base_url", "")).strip():
                        return data
                except Exception:
                    continue
        return None

    def update_llm_config(
        self,
        llm_base_url: str,
        llm_api_key: str,
        fast_model: str = "",
        deep_model: str = "",
        vision_model: str = "",
        persist: bool = True,
    ) -> Dict[str, Any]:
        base = str(llm_base_url or "").strip()
        key = str(llm_api_key or "").strip()
        f_model = str(fast_model or deep_model or "").strip()
        d_model = str(deep_model or f_model).strip()
        v_model = str(vision_model or "").strip()
        if not base or not (base.startswith("http://") or base.startswith("https://")):
            return {"ok": False, "error": "Invalid llm_base_url: must start with http:// or https://"}
        if not f_model:
            return {"ok": False, "error": "Missing model name (fast_model or model)"}

        self.orchestrator.llm_base_url = base
        self.orchestrator.llm_api_key = key
        self.orchestrator.fast_model = f_model
        self.orchestrator.deep_model = d_model
        self.orchestrator.vision_model = v_model

        llm_fn = lambda s, u, m, t, mt: _call_openai_json(base, key, m, s, u, temperature=t, max_tokens=mt)
        self._llm_json_fn = llm_fn
        self.swarm.llm_json_fn = llm_fn
        self.swarm.fast_model = f_model
        self.swarm.deep_model = d_model
        self.reply_engine.configure_llm(llm_fn, fast_model=f_model, deep_model=d_model)
        self.live_inbox.reply_generator = self.reply_engine.generate_for_inbox

        if persist:
            payload = {
                "llm_base_url": base,
                "llm_api_key": key,
                "fast_model": f_model,
                "deep_model": d_model,
                "vision_model": v_model,
                "updated_at": _dt.datetime.now(_dt.timezone.utc).isoformat(),
            }
            for target in (self.llm_config_path,):
                try:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
                    if os.name != "nt":
                        os.chmod(target, 0o600)
                except Exception:
                    pass

        warming = self.live_inbox.warm_active_contact(sync=False)
        return {
            "ok": True,
            "llm_configured": True,
            "models": self.orchestrator.configured_models(),
            "warming_up": warming,
            "active_contact": self.live_inbox.get_status().get("active_contact"),
        }

    def _make_handler(self):
        app = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format: str, *args: Any) -> None:
                # Keep stdout clean during unit tests unless verbose env is set
                if os.environ.get("GOUTOU_BRAIN_VERBOSE") == "1":
                    super().log_message(format, *args)

            def _send_cors(self) -> None:
                origin = (self.headers.get("Origin") or "").strip()
                extra_origin = os.environ.get("GOUTOU_BRAIN_ALLOWED_ORIGIN", "").strip()
                allowed_origin = f"http://127.0.0.1:{app.port}"
                if origin:
                    low = origin.lower()
                    if (
                        low.startswith("http://127.0.0.1")
                        or low.startswith("https://127.0.0.1")
                        or low.startswith("http://localhost")
                        or low.startswith("https://localhost")
                        or (extra_origin and origin == extra_origin)
                    ):
                        allowed_origin = origin
                self.send_header("Access-Control-Allow-Origin", allowed_origin)
                self.send_header("Vary", "Origin")
                self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
                self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")

            def _check_auth(self) -> bool:
                if not app.auth_token:
                    return True
                auth = (self.headers.get("Authorization") or "").strip()
                if auth == f"Bearer {app.auth_token}":
                    return True
                self._send_json(401, {"ok": False, "error": "Unauthorized: invalid or missing Bearer token"})
                return False

            def _read_json(self) -> Optional[Dict[str, Any]]:
                try:
                    length = int(self.headers.get("Content-Length") or "0")
                except ValueError:
                    length = 0
                if length <= 0:
                    return {}
                raw = self.rfile.read(min(length, 2_000_000))
                try:
                    parsed = json.loads(raw.decode("utf-8", errors="replace"))
                    return parsed if isinstance(parsed, dict) else {}
                except Exception:
                    return None

            def _send_json(self, status: int, obj: Dict[str, Any]) -> None:
                data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
                self.send_response(status)
                self._send_cors()
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_OPTIONS(self) -> None:
                self.send_response(204)
                self._send_cors()
                self.send_header("Content-Length", "0")
                self.end_headers()

            def do_GET(self) -> None:
                path = self.path.split("?", 1)[0]
                if path in ("/", "/index.html"):
                    html_bytes = app.web_console_path.read_bytes() if app.web_console_path.exists() else b"<h1>Goutou Brain Server</h1>"
                    self.send_response(200)
                    self._send_cors()
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(html_bytes)))
                    self.end_headers()
                    self.wfile.write(html_bytes)
                    return

                if not self._check_auth():
                    return

                if path == "/v1/health":
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "version": VERSION,
                            "mcp_tool_count": len(app.mcp.list_tools()),
                            "forged_tool_count": len(app.tool_forge.list_tools()),
                            "capabilities": [
                                "swarm_2round",
                                "python_sandbox",
                                "tool_forge",
                                "true_dream",
                                "dynamic_dag",
                                "inline_tab",
                                "live_inbox",
                                "llm_config_sync",
                                "sent_feedback_loop",
                                "fast_skill_reply",
                            ],
                            "models": app.orchestrator.configured_models(),
                            "llm_configured": app.reply_engine.is_llm_ready(),
                            "ocr_engine": detect_ocr_engine_name(),
                            "skill_kb_count": len(app.reply_engine.skill_router.docs),
                            "style_rules_count": len(app.store.list_active_style_rules(min_count=2, limit=20)),
                            "verified_sent_count": app.store.count_verified_feedback(),
                            "companion_status": app.live_inbox.get_status(),
                            "uptime_seconds": round(time.time() - app.started_at, 2),
                        },
                    )
                    return

                if path == "/v1/forge/list":
                    self._send_json(200, {"ok": True, "tools": app.tool_forge.list_tools()})
                    return

                if path == "/v1/sync/pull":
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "dossiers": app.store.list_dossiers(),
                            "open_loops": app.store.list_open_loops(),
                            "causal_stats": app.store.list_causal_summary(),
                            "self_profile": app.store.get_meta("self_profile"),
                            "taste_rules": app.store.get_meta("taste_rules") or [],
                        },
                    )
                    return

                if path == "/v1/live/status":
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            **app.live_inbox.get_status(),
                            **app.wechat_companion.get_runtime_state(),
                            "drop_counts": get_companion_drop_stats(),
                        },
                    )
                    return

                if path == "/v1/live/inbox":
                    qs = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
                    try:
                        since_rev = int((qs.get("since_rev") or ["0"])[0])
                    except ValueError:
                        since_rev = 0
                    preferred = str((qs.get("contact") or [""])[0])
                    passive = str((qs.get("passive") or ["0"])[0]).lower() in ("1", "true", "yes")
                    force_wake = str((qs.get("wake") or ["0"])[0]).lower() in ("1", "true", "yes")
                    if app._enable_wechat_companion and not passive:
                        comp_state = app.live_inbox.get_status().get("state")
                        if app.wechat_companion.on_demand or force_wake or comp_state == "wechat_minimized_to_tray":
                            app.wechat_companion.trigger_on_demand_probe(force=force_wake)
                    self._send_json(200, app.live_inbox.get_inbox(since_rev=since_rev, preferred_contact=preferred))
                    return

                if path == "/v1/warroom/overview":
                    dossiers = app.store.list_dossiers()
                    loops = app.store.list_open_loops()
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "version": VERSION,
                            "radar": build_war_room_radar(dossiers, loops),
                            "dossiers": dossiers,
                            "open_loops": loops,
                            "causal_stats": app.store.list_causal_summary(),
                            "last_dream_at": app.dream_daemon.last_run_at,
                        },
                    )
                    return

                self._send_json(404, {"ok": False, "error": f"Not found: {path}"})

            def do_POST(self) -> None:
                path = self.path.split("?", 1)[0]
                if not self._check_auth():
                    return
                body = self._read_json()
                if body is None:
                    self._send_json(400, {"ok": False, "error": "Invalid JSON body"})
                    return

                if path == "/v1/mcp/rpc":
                    resp = app.mcp.handle_jsonrpc(body)
                    self._send_json(200, resp)
                    return

                if path == "/v1/agent/debate":
                    res = app.orchestrator.run_parallel_debate(body)
                    self._send_json(200, res)
                    return

                if path == "/v1/agent/stream":
                    self.send_response(200)
                    self._send_cors()
                    self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                    self.send_header("Cache-Control", "no-cache")
                    self.send_header("Connection", "close")
                    self.end_headers()

                    def push_sse(event: Dict[str, Any]) -> None:
                        chunk = f"event: {event.get('type', 'message')}\ndata: {json.dumps(event, ensure_ascii=False)}\n\n"
                        self.wfile.write(chunk.encode("utf-8"))
                        self.wfile.flush()

                    app.orchestrator.run_parallel_debate(body, event_cb=push_sse)
                    self.close_connection = True
                    return

                if path == "/v1/live/ingest":
                    res = app.live_inbox.ingest_snapshot(body)
                    self._send_json(200, res)
                    return

                if path == "/v1/live/wake":
                    if app._enable_wechat_companion:
                        app.wechat_companion.trigger_on_demand_probe(force=True)
                    self._send_json(
                        200,
                        {
                            **app.live_inbox.get_inbox(since_rev=0),
                            **app.wechat_companion.get_runtime_state(),
                        },
                    )
                    return

                if path == "/v1/live/focus":
                    cname = str(body.get("contact_name") or body.get("contact") or "").strip()
                    if not cname:
                        self._send_json(400, {"ok": False, "error": "Missing contact_name"})
                        return
                    wait_replies = bool(body.get("wait_for_replies", False))
                    res = app.live_inbox.set_focus(cname, wait_for_replies=wait_replies)
                    self._send_json(200 if res.get("ok") else 404, res)
                    return

                if path == "/v1/config/llm":
                    base_url = str(body.get("llm_base_url") or body.get("base_url") or "").strip()
                    api_key = str(body.get("llm_api_key") or body.get("api_key") or "").strip()
                    model = str(body.get("model") or "").strip()
                    fast_m = str(body.get("fast_model") or model).strip()
                    deep_m = str(body.get("deep_model") or model or fast_m).strip()
                    vision_m = str(body.get("vision_model") or "").strip()
                    res = app.update_llm_config(
                        llm_base_url=base_url,
                        llm_api_key=api_key,
                        fast_model=fast_m,
                        deep_model=deep_m,
                        vision_model=vision_m,
                        persist=bool(body.get("persist", True)),
                    )
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/live/regenerate":
                    cname = str(body.get("contact_name") or body.get("contact") or "").strip()
                    tone_hint = str(body.get("tone_hint") or "").strip()
                    draft = str(body.get("draft") or "").strip()
                    res = app.live_inbox.regenerate_for_contact(
                        contact_name=cname,
                        tone_hint=tone_hint,
                        draft=draft,
                        allow_offline_fallback=bool(body.get("allow_offline_fallback", True)),
                        generator_override=app.reply_engine.generate_for_inbox,
                    )
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/live/ask":
                    cname = str(body.get("contact_name") or body.get("contact") or "").strip()
                    query = str(body.get("query") or "").strip()
                    draft = str(body.get("draft") or "").strip()
                    if not query and not draft:
                        self._send_json(400, {"ok": False, "error": "Missing query or draft"})
                        return
                    res = app.live_inbox.regenerate_for_contact(
                        contact_name=cname,
                        tone_hint="rewrite" if (draft and not query) else "",
                        draft=draft,
                        user_query=query,
                        allow_offline_fallback=True,
                        generator_override=app.reply_engine.generate_for_inbox,
                    )
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/live/sent-feedback":
                    cname = str(body.get("contact_name") or body.get("contact") or "").strip()
                    final_text = str(body.get("final_sent_text") or body.get("sent_text") or "").strip()
                    orig = str(body.get("original_candidate") or "").strip()
                    cid = str(body.get("candidate_id") or "").strip()
                    trigger = str(body.get("trigger_source") or "keyboard").strip()
                    res = app.feedback_reconciler.record_keyboard_feedback(
                        contact_name=cname,
                        final_sent_text=final_text,
                        candidate_id=cid,
                        original_candidate=orig,
                        trigger_source=trigger,
                    )
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/sync/push":
                    synced_dossiers = 0
                    for d in body.get("dossiers") or []:
                        if isinstance(d, dict):
                            app.store.upsert_dossier(d)
                            synced_dossiers += 1
                    if isinstance(body.get("open_loops"), list):
                        app.store.upsert_open_loops(body["open_loops"])
                    if isinstance(body.get("causal_stats"), list):
                        app.store.upsert_causal_stats(body["causal_stats"])
                    if "self_profile" in body:
                        app.store.set_meta("self_profile", body["self_profile"])
                    if "taste_rules" in body:
                        app.store.set_meta("taste_rules", body["taste_rules"])
                    self._send_json(200, {"ok": True, "synced_dossiers": synced_dossiers})
                    return

                if path == "/v1/dream/compact":
                    pid = body.get("person_id")
                    report = app.store.run_dream_compaction(person_id=str(pid) if pid else None)
                    self._send_json(200, {"ok": True, **report})
                    return

                if path == "/v1/agent/swarm":
                    res = app.swarm.run_swarm(body)
                    self._send_json(200, res)
                    return

                if path == "/v1/agent/swarm/stream":
                    self.send_response(200)
                    self._send_cors()
                    self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                    self.send_header("Cache-Control", "no-cache")
                    self.send_header("Connection", "close")
                    self.end_headers()

                    def push_swarm_sse(event: Dict[str, Any]) -> None:
                        chunk = f"event: {event.get('type', 'message')}\ndata: {json.dumps(event, ensure_ascii=False)}\n\n"
                        self.wfile.write(chunk.encode("utf-8"))
                        self.wfile.flush()

                    app.swarm.run_swarm(body, event_cb=push_swarm_sse)
                    self.close_connection = True
                    return

                if path == "/v1/agent/inline-tab":
                    res = propose_semantic_inline_tab(
                        draft=str(body.get("draft", "")),
                        person_name=str(body.get("person_name", "对方")),
                        hard_constraints=[str(c) for c in (body.get("hard_constraints") or [])],
                        callbacks=body.get("callbacks") if isinstance(body.get("callbacks"), list) else [],
                        public_context=str(body.get("public_context", "")),
                        violates_fn=violates_hard_constraints,
                        llm_json_fn=app._llm_json_fn,
                        fast_model=str(body.get("fast_model") or app.orchestrator.fast_model),
                    )
                    self._send_json(200, {"ok": True, **res})
                    return

                if path == "/v1/sandbox/run":
                    res = run_python_sandbox(
                        code=str(body.get("code", "")),
                        args=body.get("args") if isinstance(body.get("args"), dict) else {},
                        timeout=float(body.get("timeout", 5.0) or 5.0),
                    )
                    self._send_json(200, res)
                    return

                if path == "/v1/forge/create":
                    if body.get("code") and body.get("name"):
                        res = app.tool_forge.forge_tool(
                            name=str(body["name"]),
                            description=str(body.get("description", body["name"])),
                            code=str(body["code"]),
                            mcp_registry=app.mcp,
                            input_schema=body.get("input_schema"),
                            test_args=body.get("test_args"),
                        )
                    else:
                        forge_model = str(body.get("deep_model") or app.orchestrator.deep_model or app.orchestrator.fast_model).strip()
                        llm_wrap = (
                            (lambda s, u: app._llm_json_fn(s, u, forge_model, 0.25, 900))
                            if (app._llm_json_fn and forge_model)
                            else None
                        )
                        res = app.tool_forge.synthesize_from_goal(
                            goal=str(body.get("goal", "")),
                            mcp_registry=app.mcp,
                            llm_json_fn=llm_wrap,
                        )
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/forge/delete":
                    res = app.tool_forge.delete_tool(str(body.get("name", "")), app.mcp)
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/dream/deep":
                    pid = str(body.get("person_id") or "default").strip()
                    stored = app.store.get_dossier(pid) or {
                        "person_id": pid,
                        "name": str(body.get("person_name", "对方")),
                        "facts": list(body.get("facts") or []),
                    }
                    if body.get("facts") and not stored.get("facts"):
                        stored["facts"] = list(body["facts"])
                    safe_pid = re.sub(r"[^A-Za-z0-9._-]", "_", pid)[:64] or "default"
                    cdir = app.store.workspace_dir / "CONTACTS" / safe_pid
                    report = run_true_deep_dream(
                        dossier=stored,
                        messages=body.get("messages") if isinstance(body.get("messages"), list) else [],
                        edit_pairs=body.get("edit_pairs") if isinstance(body.get("edit_pairs"), list) else [],
                        past_steers=[str(s) for s in (body.get("past_steers") or [])],
                        workspace_contact_dir=cdir,
                    )
                    self._send_json(200, {"ok": True, **report})
                    return

                if path == "/v1/dag/plan":
                    pid = str(body.get("person_id") or "default").strip()
                    stored = app.store.get_dossier(pid)
                    person_name = str(body.get("person_name") or (stored or {}).get("name") or "对方")
                    hard_constraints = [str(c) for c in (body.get("hard_constraints") or (stored or {}).get("hard_constraints") or [])]
                    facts = [str(f) for f in (body.get("facts") or (stored or {}).get("facts") or [])]
                    domain_hint = str(body.get("domain_hint") or body.get("domain") or "").strip()
                    dag = build_dynamic_goal_dag(
                        mission=str(body.get("mission", "")),
                        person_id=pid,
                        person_name=person_name,
                        hard_constraints=hard_constraints,
                        facts=facts,
                        llm_json_fn=app._llm_json_fn,
                        deep_model=str(body.get("deep_model") or app.orchestrator.deep_model or app.orchestrator.fast_model),
                        domain_hint=domain_hint,
                    )
                    dossier_to_save = dict(stored) if stored else {
                        "person_id": pid,
                        "name": person_name,
                        "scene": domain_hint or dag.get("domain") or "dating",
                        "facts": facts,
                        "hard_constraints": hard_constraints,
                    }
                    dossier_to_save["goal_dag"] = dag
                    app.store.upsert_dossier(dossier_to_save)
                    self._send_json(200, {"ok": True, "goal_dag": dag})
                    return

                self._send_json(404, {"ok": False, "error": f"Not found: {path}"})

        return Handler

    def start_background(self) -> int:
        self._httpd = http.server.ThreadingHTTPServer((self.host, self.port), self._make_handler())
        actual_port = int(self._httpd.server_address[1])
        self.port = actual_port
        self._thread = threading.Thread(target=self._httpd.serve_forever, name="goutou-brain-http", daemon=True)
        self._thread.start()
        if self._enable_dream_daemon:
            self.dream_daemon.start()
        return actual_port

    def serve_forever(self) -> None:
        self._httpd = http.server.ThreadingHTTPServer((self.host, self.port), self._make_handler())
        self.port = int(self._httpd.server_address[1])
        if self._enable_dream_daemon:
            self.dream_daemon.start()
        if self._enable_wechat_companion:
            self.wechat_companion.start()
        print(f"🐶 Goutou OS Ultra Brain Server v{VERSION} listening on http://{self.host}:{self.port}")
        print(f"   Web War-Room Console : http://{self.host}:{self.port}/")
        print(f"   Health Check         : http://{self.host}:{self.port}/v1/health")
        mode_desc = "passive ingest ready"
        if self._enable_wechat_companion:
            if self.wechat_companion.on_demand:
                mode_desc = f"ON-DEMAND Desktop 1 wake (auto-hide={self.wechat_companion.auto_hide_seconds:g}s)"
            else:
                mode_desc = "ALWAYS-ON polling"
        print(f"   Live WeChat Inbox    : http://{self.host}:{self.port}/v1/live/inbox ({mode_desc})")
        print(f"   MCP JSON-RPC 2.0     : http://{self.host}:{self.port}/v1/mcp/rpc ({len(self.mcp.list_tools())} tools)")
        print(f"   Auth Protection      : {'Bearer Token ENABLED' if self.auth_token else 'Open (loopback dev mode)'}")
        if self._token_autogenerated:
            print(f"   [SECURITY] Non-loopback bind without --token detected; auto-generated Bearer token: {self.auth_token}")
        try:
            self._httpd.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            self.stop()

    def stop(self) -> None:
        self.wechat_companion.stop()
        self.dream_daemon.stop()
        if self._httpd:
            self._httpd.shutdown()
            self._httpd.server_close()
            self._httpd = None


def main() -> None:
    import sys

    # Under Windows pythonw.exe (windowless background service), stdout/stderr are None; redirect safely to log file.
    if sys.stdout is None or sys.stderr is None:
        log_dir = Path.home() / ".goutou_brain"
        log_dir.mkdir(parents=True, exist_ok=True)
        log_fh = open(log_dir / "brain_server.log", "a", encoding="utf-8", buffering=1)
        if sys.stdout is None:
            sys.stdout = log_fh
        if sys.stderr is None:
            sys.stderr = log_fh

    parser = argparse.ArgumentParser(description="Goutou OS Ultra Private Brain Server (v5.0.11)")
    parser.add_argument("--host", default=os.environ.get("GOUTOU_BRAIN_HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int, default=int(os.environ.get("GOUTOU_BRAIN_PORT", "8765")))
    parser.add_argument("--data-dir", default=os.environ.get("GOUTOU_BRAIN_DATA", ""))
    parser.add_argument("--token", default=os.environ.get("GOUTOU_BRAIN_TOKEN", ""))
    parser.add_argument("--with-wechat-companion", action="store_true", help="Run built-in Windows UIA WeChat companion thread")
    parser.add_argument("--keep-bottom", action="store_true", help="Keep PC WeChat unobtrusively at Desktop 1 HWND_BOTTOM")
    parser.add_argument("--always-poll", action="store_true", help="Continuously poll WeChat instead of on-demand Desktop 1 wake")
    parser.add_argument(
        "--auto-hide-seconds",
        type=float,
        default=30.0,
        help="Auto-restore auto-woken WeChat back to tray/minimized after N idle seconds (0=instant restore, -1=keep open)",
    )
    args = parser.parse_args()

    resolved_token = args.token.strip()
    if not resolved_token:
        token_file = Path.home() / ".goutou_brain" / "brain_token.txt"
        if token_file.exists():
            try:
                saved = token_file.read_text(encoding="utf-8-sig").strip()
                if len(saved) >= 12:
                    resolved_token = saved
            except Exception:
                pass

    srv = GoutouBrainServer(
        host=args.host,
        port=args.port,
        data_dir=Path(args.data_dir) if args.data_dir else None,
        auth_token=resolved_token,
        llm_base_url=os.environ.get("LLM_BASE_URL", ""),
        llm_api_key=os.environ.get("LLM_API_KEY", ""),
        fast_model=os.environ.get("FAST_MODEL", ""),
        deep_model=os.environ.get("DEEP_MODEL", ""),
        vision_model=os.environ.get("VISION_MODEL", ""),
        allow_network=True,
        enable_dream_daemon=True,
        enable_wechat_companion=args.with_wechat_companion,
        keep_wechat_bottom=args.keep_bottom or (not args.always_poll),
        on_demand_wechat=(not args.always_poll),
        auto_hide_seconds=args.auto_hide_seconds,
    )
    srv.serve_forever()


if __name__ == "__main__":
    main()
