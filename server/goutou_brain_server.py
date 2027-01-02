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
import base64
import concurrent.futures
import contextlib
import datetime as _dt
import hashlib
import hmac
import http.server
import json
import os
import re
import secrets
import select
import shutil
import socket
import sqlite3
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server.code_sandbox import run_python_sandbox
    from server.embed import Embedder
    from server.playbook import Playbook, taste, what_they_like
    from server.remember import Memory, said_when
    from server.dream_daemon import DreamDaemon, build_speculative_prefetch, build_war_room_radar, compact_facts
    from server.live_inbox import AUTO_RELATION, DEFAULT_RELATIONS, LiveInboxManager
    from server import rapport
    from server.memory_notes import parse_notes
    from server.mcp_bridge import MCPToolRegistry
    from server.pairing import PairingDesk, qr_matrix, qr_svg, qr_terminal
    from server.picture_reader import PictureReader
    from server.reply_engine import (
        ONE_AT_A_TIME,
        FastReplyEngine,
        FeedbackReconciler,
        find_fabrication,
        normalize_relationship_and_scene,
    )
    from server.swarm_engine import (
        DynamicSwarmOrchestrator,
        build_dynamic_goal_dag,
        propose_semantic_inline_tab,
        run_true_deep_dream,
    )
    from server.tool_forge import ToolForgeManager
    from server.wechat_companion import WeChatCompanionLoop, detect_ocr_engine_name, get_companion_drop_stats, get_picture, make_chat_opener
except ImportError:
    from code_sandbox import run_python_sandbox
    from embed import Embedder
    from playbook import Playbook, taste, what_they_like
    from remember import Memory, said_when
    from dream_daemon import DreamDaemon, build_speculative_prefetch, build_war_room_radar, compact_facts
    from live_inbox import AUTO_RELATION, DEFAULT_RELATIONS, LiveInboxManager
    import rapport
    from memory_notes import parse_notes
    from mcp_bridge import MCPToolRegistry
    from pairing import PairingDesk, qr_matrix, qr_svg, qr_terminal
    from picture_reader import PictureReader
    from reply_engine import (
        ONE_AT_A_TIME,
        FastReplyEngine,
        FeedbackReconciler,
        find_fabrication,
        normalize_relationship_and_scene,
    )
    from swarm_engine import (
        DynamicSwarmOrchestrator,
        build_dynamic_goal_dag,
        propose_semantic_inline_tab,
        run_true_deep_dream,
    )
    from tool_forge import ToolForgeManager
    from wechat_companion import WeChatCompanionLoop, detect_ocr_engine_name, get_companion_drop_stats, get_picture, make_chat_opener



def _project_version() -> str:
    """Single source of truth is project.yml; the fallback only matters when `server/` is copied out on its own."""
    try:
        text = (Path(__file__).resolve().parent.parent / "project.yml").read_text(encoding="utf-8")
        m = re.search(r'MARKETING_VERSION:\s*"?([0-9.]+)', text)
        if m:
            return m.group(1)
    except OSError:
        pass
    return "5.0.28"


VERSION = _project_version()

# Hard-constraint deterministic triggers (matches iOS GoutouKeyboardReActEngine firewall)
HARD_CONSTRAINT_TRIGGERS: List[Tuple[str, List[str], List[str]]] = [
    ("不吃辣", ["火锅", "川菜", "湘菜", "麻辣", "红油", "冒菜", "水煮鱼", "辣"], ["不辣", "清汤", "免辣", "无辣"]),
    ("乳糖", ["奶茶", "芝士", "拿铁", "牛奶", "冰淇淋", "奶油", "奶盖"], ["无乳糖", "燕麦奶", "不含乳", "去奶"]),
    ("海鲜", ["海鲜", "日料自助", "刺身", "生蚝", "螃蟹", "小龙虾", "大闸蟹"], ["不吃海鲜", "无海鲜", "避开海鲜"]),
    ("不喝酒", ["酒吧", "清吧", "喝酒", "微醺", "小酌", "精酿"], ["不喝酒", "无酒精", "甜品"]),
    ("不喝咖啡", ["咖啡", "拿铁", "美式", "手冲", "星巴克"], ["不喝咖啡", "果茶", "无咖啡因"]),
]


# 「海鲜我碰不了」「火锅算了 换一家」提到了雷区，但说的是推掉
_DECLINES_RE = re.compile(
    r"(?:吃|喝|碰|沾|去|来|受)不(?:了|得|成|起)|不(?:能|吃|喝|碰|沾|敢|去|行|可以|太行)|过敏|忌口|戒了|算了|免了|没法|放过我|"
    r"换(?:个|成|一|家|别|点|吧)|别(?:点|放|加|来|吃|喝|去|选)"
)


def violates_hard_constraints(draft: str, hard_constraints: List[str]) -> Optional[str]:
    """Deterministic hard-constraint check (returns violated label or None). Declining the thing is not a violation."""
    clean = draft.strip()
    if not clean or not hard_constraints or _DECLINES_RE.search(clean):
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
LLM_TIMEOUT_SECONDS = 22.0


def _read_sse_as_completion(resp: Any, on_text: Callable[[str], None], deadline: float) -> Dict[str, Any]:
    """Collect an SSE chat stream into a normal completion body, reporting the growing text after every chunk.

    `reasoning_content` is ignored: it is the model thinking, never something to show.
    """
    text = ""
    finish = ""
    should_stop = getattr(on_text, "should_stop", None)
    for raw_line in resp:
        if time.monotonic() > deadline:
            raise TimeoutError("stream deadline")
        if should_stop is not None and should_stop():  # 它还在琢磨的时候也要能停，不能等它写出字来
            raise _GiveWay()
        line = raw_line.decode("utf-8", errors="replace").strip()
        if not line.startswith("data:"):
            continue
        data = line[5:].strip()
        if data == "[DONE]":
            break
        try:
            choice = (json.loads(data).get("choices") or [{}])[0]
        except (ValueError, AttributeError, IndexError):
            continue
        finish = str(choice.get("finish_reason") or finish)
        piece = (choice.get("delta") or {}).get("content")
        if piece:
            text += str(piece)
            try:
                on_text(text)
            except Exception:
                pass  # 提前显示只是锦上添花，出错不能影响完整结果
    return {"choices": [{"finish_reason": finish, "message": {"content": text}}]}


# 这些错误换个模型就可能好；超时、格式错不在内，免得一次请求拖成几倍时间
_SWITCH_MODEL_ERRORS = ("account_signed_out", "invalid_api_key", "quota_exceeded", "http_")
_MODEL_REST_SECONDS = 60.0
_FALLBACK_TIMEOUT = 25.0  # 备用模型普遍更慢；手机最多等 28 秒
_model_rest_until: Dict[Tuple[str, str], float] = {}


def _call_openai_json_detailed(
    base_url: str,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.45,
    max_tokens: int = LLM_MAX_OUTPUT_TOKENS,
    timeout: float = LLM_TIMEOUT_SECONDS,
    on_text: Optional[Callable[[str], None]] = None,
    background: bool = False,
) -> Tuple[Optional[Dict[str, Any]], str, str]:
    """模型名可以写成「首选,备用1,备用2」：前一个掉登录、没额度或报错时自动用下一个，1 分钟后再试首选。"""
    models = [m.strip() for m in str(model or "").split(",") if m.strip()] or [""]
    now = time.monotonic()
    rested = [m for m in models if _model_rest_until.get((base_url, m), 0.0) <= now] or models
    deadline = now + timeout
    if rested[0] != models[0]:
        deadline = now + max(timeout, _FALLBACK_TIMEOUT)
    res: Tuple[Optional[Dict[str, Any]], str, str] = (None, "no_llm", "没配模型")
    for m in rested:
        left = deadline - time.monotonic()
        if left < 2.0 and m is not rested[0]:
            break
        res = _call_one_model(
            base_url, api_key, m, system_prompt, user_prompt,
            temperature=temperature, max_tokens=max_tokens, timeout=left, on_text=on_text, background=background,
        )
        if not res[1].startswith(_SWITCH_MODEL_ERRORS):
            break
        _model_rest_until[(base_url, m)] = time.monotonic() + _MODEL_REST_SECONDS
        deadline = max(deadline, now + _FALLBACK_TIMEOUT)
    return res


# 同一个账号排队用：上一个没回来，下一个就等着。键是模型名前缀
_account_turns: Dict[str, threading.Lock] = {prefix: threading.Lock() for prefix in ONE_AT_A_TIME}
_account_free_at: Dict[str, float] = {}
_account_waiting: Dict[str, int] = {prefix: 0 for prefix in ONE_AT_A_TIME}  # 有几句正在聊的在排队
_account_guard = threading.Lock()
_BREATHER_SECONDS = 0.4  # 两个请求之间喘口气
# 这种账号不管发得多慢，问到二十来句就会被收回登录（2027-01-02 对着网关记录数的）：不急的活儿一小时最多问这么几次
BACKGROUND_PER_HOUR = 6
_account_background: Dict[str, List[float]] = {prefix: [] for prefix in ONE_AT_A_TIME}


class _GiveWay(Exception):
    """后台的活儿给正在聊的那句让路。"""


def _call_one_model(
    base_url: str,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.45,
    max_tokens: int = LLM_MAX_OUTPUT_TOKENS,
    timeout: float = 20.0,
    on_text: Optional[Callable[[str], None]] = None,
    background: bool = False,
) -> Tuple[Optional[Dict[str, Any]], str, str]:
    """问一个模型。经不起一起问的账号在这里排队，免得被挤掉登录。

    `background`：不急的活儿（分析关系、点评）。正在聊的那句来排队了，它就停下来让路，返回 `gave_way`。
    """
    lane = next((p for p in ONE_AT_A_TIME if str(model or "").startswith(p)), "")
    if not lane:
        return _send_to_model(base_url, api_key, model, system_prompt, user_prompt, temperature, max_tokens, timeout, on_text)
    began = time.monotonic()
    if background:
        with _account_guard:
            spent = _account_background[lane]
            spent[:] = [t for t in spent if began - t < 3600]
            if len(spent) >= BACKGROUND_PER_HOUR:
                return None, "saved", "省给正在聊的"
            spent.append(began)

        def on_text(_text: str) -> None:
            return None

        on_text.should_stop = lambda: _account_waiting[lane] > 0  # type: ignore[attr-defined]
    else:
        with _account_guard:
            _account_waiting[lane] += 1
    try:
        got = _account_turns[lane].acquire(timeout=max(1.0, timeout))
    finally:
        if not background:
            with _account_guard:
                _account_waiting[lane] -= 1
    if not got:
        return None, "busy", "上一句还没想完"
    if background and _account_waiting[lane]:
        _account_turns[lane].release()
        return None, "gave_way", "让给正在聊的那句"
    try:
        time.sleep(max(0.0, min(_BREATHER_SECONDS, _account_free_at.get(lane, 0.0) + _BREATHER_SECONDS - time.monotonic())))
        left = max(6.0, timeout - (time.monotonic() - began))  # 排队花掉的时间扣掉，但至少给它想完一句的工夫
        return _send_to_model(base_url, api_key, model, system_prompt, user_prompt, temperature, max_tokens, left, on_text)
    finally:
        _account_free_at[lane] = time.monotonic()
        _account_turns[lane].release()


def _send_to_model(
    base_url: str,
    api_key: str,
    model: str,
    system_prompt: str,
    user_prompt: str,
    temperature: float = 0.45,
    max_tokens: int = LLM_MAX_OUTPUT_TOKENS,
    timeout: float = 20.0,
    on_text: Optional[Callable[[str], None]] = None,
) -> Tuple[Optional[Dict[str, Any]], str, str]:
    """Call OpenAI-compatible chat/completions and return `(parsed_dict, error_code, human_reason)`.

    With `on_text` the answer is streamed and the text so far is reported as it grows.
    """
    if not base_url or not model:
        return None, "no_llm", "没配模型"
    endpoint = base_url.rstrip("/")
    if not endpoint.endswith("/chat/completions"):
        endpoint = endpoint + "/chat/completions"
    # 「模型名#max」= 带上思考强度，「#off」= 不思考；不认这个字段的接口会在下面的 400 重试里去掉它
    model, _, effort = model.partition("#")
    payload = {
        "model": model,
        "temperature": temperature,
        "max_tokens": max(LLM_MAX_OUTPUT_TOKENS, int(max_tokens)),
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
    if effort == "off":  # 不想，直接答
        payload["thinking"] = {"type": "disabled"}
    elif effort:
        payload["reasoning_effort"] = effort
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    if "//127.0.0.1" in endpoint or "//localhost" in endpoint:
        # 告诉本机网关（Magpie）这是同一场对话：不然每句都算新会话，还轮着用每个账号，要掉一起掉
        headers["X-Magpie-Session"] = time.strftime("goutou-%Y%m%d")
    if on_text is not None:
        payload["stream"] = True
    deadline = time.monotonic() + timeout

    def _post(fields: Dict[str, Any]) -> Dict[str, Any]:
        req = urllib.request.Request(
            endpoint,
            data=json.dumps(fields, ensure_ascii=False).encode("utf-8"),
            headers=headers,
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=max(1.0, deadline - time.monotonic())) as resp:
            if on_text is not None and "event-stream" in str(resp.headers.get("Content-Type") or "").lower():
                return _read_sse_as_completion(resp, on_text, deadline)
            return json.loads(resp.read().decode("utf-8", errors="replace"))

    try:
        try:
            body = _post(payload)
        except urllib.error.HTTPError as exc:
            if exc.code != 400:
                raise
            exc.close()
            # 有的接口不认 temperature / max_tokens / stream：只带必填项再试一次
            body = _post({"model": model, "messages": payload["messages"]})
    except urllib.error.HTTPError as exc:
        err_body = ""
        try:
            err_body = exc.read().decode("utf-8", errors="replace").lower()[:300]
        except Exception:
            pass
        if "signed out" in err_body or "refresh token" in err_body or "sign in to it again" in err_body:
            return None, "account_signed_out", "模型账号掉登录"
        if exc.code in (401, 403) or "invalid_api_key" in err_body or "unauthorized" in err_body:
            return None, "invalid_api_key", "密钥错"
        if exc.code in (402, 429) or any(k in err_body for k in ("quota", "insufficient", "rate_limit", "balance")):
            return None, "quota_exceeded", "额度不足"
        if exc.code in (408, 504):
            return None, "timeout", "超时"
        return None, f"http_{exc.code}", f"接口异常(HTTP {exc.code})"
    except _GiveWay:
        return None, "gave_way", "让给正在聊的那句"
    except (TimeoutError, socket.timeout):
        return None, "timeout", "超时"
    except urllib.error.URLError as exc:
        if isinstance(exc.reason, (TimeoutError, socket.timeout)):
            return None, "timeout", "超时"
        return None, "gateway_unreachable", "网关没开"
    except Exception:
        return None, "gateway_unreachable", "网关没开"

    choices = body.get("choices") or []
    if not choices:
        return None, "empty", "返回为空"
    finish_reason = str(choices[0].get("finish_reason") or "").strip().lower()
    raw_content = choices[0].get("message", {}).get("content", "")
    if isinstance(raw_content, list):
        parts = [str(p.get("text", "")) for p in raw_content if isinstance(p, dict) and p.get("type") in (None, "text", "output_text")]
        content = "\n".join(parts).strip()
    else:
        content = str(raw_content or "").strip()
    content = _strip_reasoning_blocks(content)
    if not content:
        if finish_reason == "length":
            return None, "truncated", "截断"
        return None, "empty", "返回为空"
    s = content.find("{")
    e = content.rfind("}")
    if s != -1 and e > s:
        try:
            parsed = json.loads(content[s : e + 1])
            if isinstance(parsed, dict):
                return parsed, "", ""
        except Exception:
            if finish_reason == "length":
                return None, "truncated", "截断"
            return None, "bad_json", "返回格式异常"
    if finish_reason == "length":
        return None, "truncated", "截断"
    return None, "bad_json", "返回格式异常"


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
    parsed, _, _ = _call_openai_json_detailed(
        base_url=base_url,
        api_key=api_key,
        model=model,
        system_prompt=system_prompt,
        user_prompt=user_prompt,
        temperature=temperature,
        max_tokens=max_tokens,
        timeout=timeout,
    )
    return parsed


def _dpapi(data: bytes, protect: bool) -> bytes:
    """Seal / open bytes with Windows DPAPI for the current user."""
    import ctypes
    from ctypes import wintypes

    class Blob(ctypes.Structure):
        _fields_ = [("cbData", wintypes.DWORD), ("pbData", ctypes.POINTER(ctypes.c_char))]

    buf = ctypes.create_string_buffer(data, len(data))
    src, dst = Blob(len(data), ctypes.cast(buf, ctypes.POINTER(ctypes.c_char))), Blob()
    crypt = ctypes.windll.crypt32
    fn = crypt.CryptProtectData if protect else crypt.CryptUnprotectData
    if not fn(ctypes.byref(src), None, None, None, None, 1, ctypes.byref(dst)):  # 1 = never show a prompt
        raise OSError("DPAPI failed")
    try:
        return ctypes.string_at(dst.pbData, dst.cbData)
    finally:
        ctypes.windll.kernel32.LocalFree(ctypes.cast(dst.pbData, ctypes.c_void_p))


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
                    scene TEXT DEFAULT 'general',
                    relationship TEXT DEFAULT '普通熟人',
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
                CREATE TABLE IF NOT EXISTS rapport (
                    contact_name TEXT PRIMARY KEY,
                    plan_json TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS refused_replies (
                    contact_name TEXT NOT NULL,
                    text TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    PRIMARY KEY (contact_name, text)
                );
                CREATE TABLE IF NOT EXISTS style_rules (
                    rule_key TEXT PRIMARY KEY,
                    rule_text TEXT NOT NULL,
                    evidence_count INTEGER DEFAULT 1,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS memories (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    contact_name TEXT NOT NULL,
                    text TEXT NOT NULL,
                    quote TEXT DEFAULT '',
                    said_at TEXT DEFAULT '',
                    created_at TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_memories_contact ON memories(contact_name, id);
                CREATE TABLE IF NOT EXISTS move_log (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    contact_name TEXT NOT NULL,
                    move TEXT NOT NULL,
                    sent_at TEXT NOT NULL,
                    reward REAL
                );
                CREATE INDEX IF NOT EXISTS idx_move_log_contact ON move_log(contact_name, id);
                CREATE TABLE IF NOT EXISTS contact_aliases (
                    alias_norm TEXT PRIMARY KEY,
                    canonical_name TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                """
            )
            # Safe additive migration for existing SQLite databases lacking `relationship`
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(dossiers)").fetchall()}
            if "relationship" not in cols:
                conn.execute("ALTER TABLE dossiers ADD COLUMN relationship TEXT DEFAULT '普通熟人'")

    def upsert_dossier(self, dossier: Dict[str, Any]) -> Dict[str, Any]:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        pid = str(dossier.get("person_id") or dossier.get("personID") or "default").strip()
        name = str(dossier.get("name") or "对方").strip()
        scene = str(dossier.get("scene") or "general").strip() or "general"
        relationship = str(dossier.get("relationship") or dossier.get("relationship_label") or "普通熟人").strip() or "普通熟人"
        facts = [str(f).strip() for f in (dossier.get("facts") or []) if str(f).strip()]
        hard = [str(c).strip() for c in (dossier.get("hard_constraints") or []) if str(c).strip()]
        dag = dossier.get("goal_dag")
        prefetch = build_speculative_prefetch(hard)

        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT snapshots_json FROM dossiers WHERE person_id = ?", (pid,)).fetchone()
            snapshots_json = row["snapshots_json"] if row else "[]"
            conn.execute(
                """
                INSERT INTO dossiers (person_id, name, scene, relationship, facts_json, hard_constraints_json, goal_dag_json, snapshots_json, prefetch_json, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(person_id) DO UPDATE SET
                    name = excluded.name,
                    scene = excluded.scene,
                    relationship = excluded.relationship,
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
                    relationship,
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
        keys = row.keys()
        rel = row["relationship"] if "relationship" in keys and row["relationship"] else "普通熟人"
        return {
            "person_id": row["person_id"],
            "name": row["name"],
            "scene": row["scene"] or "general",
            "relationship": rel,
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
            conn.execute("DELETE FROM refused_replies WHERE created_at < ?", (cutoff,))
        self._last_chat_purge_ts = time.time()
        return deleted

    def forget_contact(self, contact_name: str = "", person_id: str = "") -> int:
        """Erase one person: dossier, chats, learned edits, aliases, goals and the dossier folder. Returns deleted chat rows."""
        cname = str(contact_name or "").strip()
        pid = str(person_id or "").strip()
        with self._lock, self._connect() as conn:
            conn.execute("PRAGMA secure_delete = ON")
            pids = {pid} if pid else set()
            if cname and not pid:
                pids |= {r["person_id"] for r in conn.execute("SELECT person_id FROM dossiers WHERE name = ?", (cname,))}
            for p in pids:
                for table in ("dossiers", "causal_stats", "open_loops"):
                    conn.execute(f"DELETE FROM {table} WHERE person_id = ?", (p,))
            deleted = 0
            if cname:
                deleted = int(conn.execute("DELETE FROM chat_messages WHERE contact_name = ?", (cname,)).rowcount or 0)
                conn.execute("DELETE FROM sent_feedback WHERE contact_name = ?", (cname,))
                conn.execute("DELETE FROM refused_replies WHERE contact_name = ?", (cname,))
                conn.execute("DELETE FROM rapport WHERE contact_name = ?", (cname,))
                conn.execute("DELETE FROM move_log WHERE contact_name = ?", (cname,))
                conn.execute("DELETE FROM memories WHERE contact_name = ?", (cname,))
                conn.execute("DELETE FROM contact_aliases WHERE canonical_name = ?", (cname,))
        for p in pids:
            safe = re.sub(r"[^A-Za-z0-9._-]", "_", p)[:64]
            if safe.strip("._"):
                shutil.rmtree(self.workspace_dir / "CONTACTS" / safe, ignore_errors=True)
        self.drop_phone_notes(cname)
        self.set_phone_relation(cname, "")
        return deleted

    def forget_all_chats(self) -> int:
        """Erase every stored chat line and everything learned from them; dossiers pushed by the phone stay."""
        with self._lock, self._connect() as conn:
            conn.execute("PRAGMA secure_delete = ON")
            deleted = int(conn.execute("DELETE FROM chat_messages").rowcount or 0)
            conn.execute("DELETE FROM sent_feedback")
            conn.execute("DELETE FROM refused_replies")
            conn.execute("DELETE FROM rapport")
            conn.execute("DELETE FROM move_log")
            conn.execute("DELETE FROM memories")
            conn.execute("DELETE FROM style_rules")
            conn.execute("DELETE FROM kv_meta WHERE k = 'unread_cleared_log_v1'")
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
        latest = ""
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
                h = f"{role}:{txt}{m.get('image') or ''}"  # 连着两张图不是同一句话
                if h in recent_hashes:
                    continue
                # 微信窗口里写着真正的时间就用它；只往后走，不乱序，也不会跑到未来
                latest = max(latest, min(str(m.get("created_at") or now), now))
                conn.execute(
                    "INSERT INTO chat_messages (contact_name, role, text, text_hash, source, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    (cname, role, txt, h, source[:32], latest),
                )
                recent_hashes.add(h)
                inserted += 1
        return inserted

    def set_picture_note(self, contact_name: str, image: str, note: str) -> None:
        """图看懂了：历史里那条「[图片]」换成看到的内容。"""
        with self._lock, self._connect() as conn:
            conn.execute(
                "UPDATE chat_messages SET text = ? WHERE contact_name = ? AND text_hash IN (?, ?)",
                (str(note)[:400], str(contact_name or "").strip(), f"other:[图片]{image}", f"me:[图片]{image}"),
            )

    def list_contact_names(self) -> List[str]:
        with self._lock, self._connect() as conn:
            return [str(r[0]) for r in conn.execute("SELECT DISTINCT contact_name FROM chat_messages")]

    def rename_contact(self, old: str, new: str) -> None:
        """同一个人换了名字：聊天、走到哪一步、记过的事、不要的句子，全跟着走。新名字下面已经有的并到一起。"""
        if not old or not new or old == new:
            return
        with self._lock, self._connect() as conn:
            # 认出来之前，同一屏聊天已经用新名字又存过一遍
            conn.execute(
                "DELETE FROM chat_messages WHERE contact_name = ? AND text_hash IN "
                "(SELECT text_hash FROM (SELECT text_hash FROM chat_messages WHERE contact_name = ? ORDER BY id DESC LIMIT 40))",
                (new, old),
            )
            conn.execute("UPDATE chat_messages SET contact_name = ? WHERE contact_name = ?", (new, old))
            conn.execute("UPDATE sent_feedback SET contact_name = ? WHERE contact_name = ?", (new, old))
            conn.execute("UPDATE move_log SET contact_name = ? WHERE contact_name = ?", (new, old))
            conn.execute("UPDATE memories SET contact_name = ? WHERE contact_name = ?", (new, old))
            conn.execute("UPDATE OR REPLACE refused_replies SET contact_name = ? WHERE contact_name = ?", (new, old))
            both = conn.execute("SELECT contact_name FROM rapport WHERE contact_name IN (?, ?) ORDER BY updated_at DESC", (new, old)).fetchall()
            for r in both[1:]:  # 两边都看过，留新看的那份
                conn.execute("DELETE FROM rapport WHERE contact_name = ?", (r["contact_name"],))
            conn.execute("UPDATE rapport SET contact_name = ? WHERE contact_name = ?", (new, old))
            conn.execute("UPDATE dossiers SET name = ? WHERE name = ?", (new, old))
            conn.execute("UPDATE open_loops SET person_name = ? WHERE person_name = ?", (new, old))
            conn.execute("DELETE FROM contact_aliases WHERE canonical_name = ? OR alias_norm = ?", (old, new.lower()))
        for key in (self._NOTES_KEY, self._RELATIONS_KEY):
            kept = self.get_meta(key) or {}
            if old in kept:
                mine = kept.pop(old)
                kept[new] = [*mine, *kept.get(new, [])] if isinstance(mine, list) else (kept.get(new) or mine)
                self.set_meta(key, kept)

    def add_memory(self, contact_name: str, text: str, quote: str = "", said_at: str = "", keep: int = 80) -> None:
        """TA 说过的一件事，长期留着。太多了丢最早的。"""
        with self._lock, self._connect() as conn:
            conn.execute("INSERT INTO memories (contact_name, text, quote, said_at, created_at) VALUES (?, ?, ?, ?, ?)", (contact_name, text, quote, said_at, _dt.datetime.now(_dt.timezone.utc).isoformat()))
            conn.execute("DELETE FROM memories WHERE contact_name = ? AND id NOT IN (SELECT id FROM memories WHERE contact_name = ? ORDER BY id DESC LIMIT ?)", (contact_name, contact_name, keep))

    def list_memories(self, contact_name: str) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute("SELECT id, text, quote, said_at FROM memories WHERE contact_name = ? AND text != '' ORDER BY id DESC", (contact_name,)).fetchall()
        return [dict(r) for r in rows]

    def drop_memory(self, contact_name: str, row_id: int) -> None:
        """你说不用记的：内容抹掉，只留那句原话的指纹，免得下次又从聊天里捡回来。"""
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT quote FROM memories WHERE id = ? AND contact_name = ? AND text != ''", (row_id, contact_name)).fetchone()
            if row:
                conn.execute("UPDATE memories SET text = '', quote = ?, said_at = '' WHERE id = ?", (self._quote_mark(row["quote"]), row_id))

    def is_dropped_memory(self, contact_name: str, quote: str) -> bool:
        with self._lock, self._connect() as conn:
            return bool(conn.execute("SELECT 1 FROM memories WHERE contact_name = ? AND text = '' AND quote = ?", (contact_name, self._quote_mark(quote))).fetchone())

    @staticmethod
    def _quote_mark(quote: str) -> str:
        return hashlib.sha256(quote.encode("utf-8")).hexdigest()[:24]

    def log_move(self, contact_name: str, move: str, sent_at: str = "") -> None:
        """你发出去的这句用的是哪一招。只记招，不记原话。"""
        with self._lock, self._connect() as conn:
            conn.execute("INSERT INTO move_log (contact_name, move, sent_at) VALUES (?, ?, ?)", (contact_name, move, sent_at or _dt.datetime.now(_dt.timezone.utc).isoformat()))

    def list_moves(self, contact_name: str, limit: int = 60) -> List[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            rows = conn.execute("SELECT id, move, sent_at, reward FROM move_log WHERE contact_name = ? ORDER BY id DESC LIMIT ?", (contact_name, limit)).fetchall()
        return [dict(r) for r in rows]

    def set_move_reward(self, row_id: int, reward: float) -> None:
        with self._lock, self._connect() as conn:
            conn.execute("UPDATE move_log SET reward = ? WHERE id = ?", (reward, row_id))

    def relabel_as_mine(self, contact_name: str, text: str) -> None:
        """列表里存成「对方说的」，后来确认是你自己发的：改过来，免得军师学错。"""
        txt = str(text or "").strip()[:400]
        with self._lock, self._connect() as conn:
            conn.execute(
                "UPDATE chat_messages SET role = 'me', text_hash = ? WHERE id = (SELECT id FROM chat_messages "
                "WHERE contact_name = ? AND role = 'other' AND text = ? ORDER BY id DESC LIMIT 1)",
                (f"me:{txt}", str(contact_name or "").strip(), txt),
            )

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

    def list_own_phrases(self, contact_name: str, limit: int = 60) -> List[str]:
        """The user's own lines to this person, newest first, minus anything that started as an advisor candidate."""
        cname = str(contact_name or "").strip()
        if not cname:
            return []
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                """
                SELECT text FROM chat_messages
                WHERE contact_name = ? AND role = 'me'
                  AND text NOT IN (
                      SELECT final_sent_text FROM sent_feedback WHERE contact_name = ? AND edit_type IN ('verbatim', 'edited')
                  )
                ORDER BY id DESC LIMIT ?
                """,
                (cname, cname, max(1, int(limit))),
            ).fetchall()
        return [str(r["text"]) for r in rows]

    def get_rapport(self, contact_name: str) -> Optional[Dict[str, Any]]:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT plan_json FROM rapport WHERE contact_name = ?", (str(contact_name or "").strip(),)).fetchone()
        try:
            plan = json.loads(row["plan_json"]) if row else None
        except ValueError:
            plan = None
        return plan if isinstance(plan, dict) else None

    def save_rapport(self, contact_name: str, plan: Dict[str, Any]) -> None:
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock, self._connect() as conn:
            conn.execute(
                "INSERT INTO rapport VALUES (?, ?, ?) ON CONFLICT(contact_name) DO UPDATE SET plan_json = excluded.plan_json, updated_at = excluded.updated_at",
                (str(contact_name or "").strip(), json.dumps(plan, ensure_ascii=False), now),
            )

    def list_own_messages_anyone(self, limit: int = 120) -> List[str]:
        """用户对所有人说过的话，只用来看「平时怎么打字」（长短、语气词），内容不进提示词。"""
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT text FROM chat_messages WHERE role = 'me' AND text NOT IN "
                "(SELECT final_sent_text FROM sent_feedback WHERE edit_type IN ('verbatim', 'edited')) ORDER BY id DESC LIMIT ?",
                (max(1, int(limit)),),
            ).fetchall()
        return [str(r["text"]) for r in rows]

    _RELATIONS_KEY = "phone_relations_v1"

    def set_phone_relation(self, contact_name: str, relation: str) -> None:
        """键盘里标的「TA 是你的谁」。App 推来明确的关系后以 App 为准。"""
        marks = self.get_meta(self._RELATIONS_KEY) or {}
        cname, rel = str(contact_name or "").strip(), str(relation or "").strip()[:12]
        if rel:
            marks[cname] = rel
        else:
            marks.pop(cname, None)
        self.set_meta(self._RELATIONS_KEY, marks)

    def dossier_relation(self, contact_name: str) -> str:
        return next((str(d.get("relationship") or "") for d in self.list_dossiers() if d.get("name") == contact_name), "")

    def get_phone_relation(self, contact_name: str) -> str:
        return str((self.get_meta(self._RELATIONS_KEY) or {}).get(str(contact_name or "").strip()) or "")

    _NOTES_KEY = "phone_notes_v1"

    def add_phone_notes(self, contact_name: str, items: List[Dict[str, str]]) -> None:
        """键盘里「记一条」的内容先存这里，马上就能用；等 App 把这个人的档案推过来，以档案为准。"""
        cname = str(contact_name or "").strip()
        if not cname or not items:
            return
        notes = self.get_meta(self._NOTES_KEY) or {}
        kept = {n["content"]: n for n in notes.get(cname, [])}
        for it in items:
            text = ("用户自己：" if it.get("about") == "me" else "") + it["content"]
            kept.pop(text, None)
            kept[text] = {"content": text, "expires": it.get("expires") or ""}
        notes[cname] = list(kept.values())[-24:]
        self.set_meta(self._NOTES_KEY, notes)

    def list_phone_notes(self, contact_name: str) -> List[str]:
        today = _dt.date.today().isoformat()
        rows = (self.get_meta(self._NOTES_KEY) or {}).get(str(contact_name or "").strip(), [])
        return [n["content"] for n in reversed(rows) if not n.get("expires") or n["expires"] > today]

    def drop_phone_notes(self, contact_name: str) -> None:
        notes = self.get_meta(self._NOTES_KEY) or {}
        if notes.pop(str(contact_name or "").strip(), None) is not None:
            self.set_meta(self._NOTES_KEY, notes)

    def remember_refused(self, contact_name: str, replies: List[str]) -> None:
        """「换一批」= 这几句都不要。太短的（好呀、哈哈）不记，下次可能正合适。"""
        cname = str(contact_name or "").strip()
        now = _dt.datetime.now(_dt.timezone.utc).isoformat()
        rows = [(cname, str(t).strip()[:200], now) for t in replies[:6] if len(str(t).strip()) >= 6]
        if not cname or not rows:
            return
        with self._lock, self._connect() as conn:
            conn.executemany("INSERT OR REPLACE INTO refused_replies VALUES (?, ?, ?)", rows)

    def list_refused(self, contact_name: str, limit: int = 60) -> List[str]:
        with self._lock, self._connect() as conn:
            rows = conn.execute(
                "SELECT text FROM refused_replies WHERE contact_name = ? ORDER BY created_at DESC LIMIT ?",
                (str(contact_name or "").strip(), max(1, int(limit))),
            ).fetchall()
        return [str(r["text"]) for r in rows]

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
        scene = str(req.get("scene", "general")).strip() or "general"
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

        # v5.0.21 (3.2): Never fabricate hardcoded debate replies or fake twin scores when LLM is unconfigured!
        if not (self.llm_base_url and (fast_model or deep_model)):
            fail_res = {
                "ok": False,
                "reason": "no_llm",
                "error": "没生成出来 · 点重试（没配模型）",
                "answer": "没生成出来 · 点重试（没配模型）",
                "specialists": [],
                "reply_cards": [],
                "sandbox_branches": [],
                "mcp_evidence": [],
                "filtered_unsafe_count": 0,
            }
            emit({"type": "done", **fail_res})
            return fail_res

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

        candidates = [
            ("方案 1", strat["proposed_line"], twin_a),
            ("方案 2", emp["proposed_line"], twin_b),
        ]

        reply_cards: List[Dict[str, Any]] = []
        filtered_count = 0
        for tag, text, twin in candidates:
            if not str(text or "").strip():
                continue
            if violates_hard_constraints(text, hard_constraints):
                filtered_count += 1
                continue
            reply_cards.append(
                {
                    "tag": tag,
                    "text": text,
                    "twin_verdict": twin.get("verdict", ""),
                    "twin_predicted_reply": twin.get("predicted_reply", ""),
                    "score_delta": twin.get("score_delta"),
                }
            )

        voice_spec = {
            "role": "voiceSynthesizer",
            "badge": f"拦截{filtered_count}雷" if filtered_count > 0 else "已校验",
            "thesis": f"已通过硬约束校验（{len(reply_cards)} 条）" if reply_cards else "无合规候选",
            "proposed_line": reply_cards[0]["text"] if reply_cards else "",
            "score_delta": None,
        }
        emit({"type": "specialist", **voice_spec})

        if not reply_cards:
            fail_res = {
                "ok": False,
                "reason": "no_valid_cards",
                "error": "没生成出来 · 点重试（模型未返回合规候选）",
                "answer": "没生成出来 · 点重试（模型未返回合规候选）",
                "specialists": [strat, emp, twin_spec, voice_spec],
                "reply_cards": [],
                "sandbox_branches": [],
                "mcp_evidence": mcp_evidence,
                "filtered_unsafe_count": filtered_count,
            }
            emit({"type": "done", **fail_res})
            return fail_res

        mcp_note = f"（融合 {len(mcp_evidence)} 条外部参考）" if mcp_evidence else ""
        answer = f"多视角推演完成{mcp_note}：{strat['thesis'][:24]}｜{emp['thesis'][:24]}"
        result = {
            "ok": True,
            "answer": answer,
            "specialists": [strat, emp, twin_spec, voice_spec],
            "reply_cards": reply_cards,
            "sandbox_branches": [],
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
                "你是沟通顾问。结合当前场景给出 1 条自然得体、绝不编造未确认事实的微信原话，严禁触发硬约束。\n"
                f"硬约束：{hard_constraints}\n{causal_dir}\n{goal_dir}\n外部事实：\n{mcp_context}\n"
                '只输出严格 JSON：{"thesis":"≤24字策略","line":"1条直接可发的自然微信原话"}'
            )
            usr_p = f"对象：{person_name}（场景 {scene}）\n上下文：{public_context[-600:]}\n诉求：{query}"
            parsed = _call_openai_json(self.llm_base_url, self.llm_api_key, model, sys_p, usr_p, temperature=0.45)
            if parsed and str(parsed.get("line", "")).strip():
                return {
                    "role": "strategist",
                    "badge": "理性视角",
                    "thesis": str(parsed.get("thesis", "务实推进")).strip()[:40],
                    "proposed_line": str(parsed["line"]).strip(),
                    "score_delta": None,
                }
        return {"role": "strategist", "badge": "理性视角", "thesis": "模型未返回有效候选", "proposed_line": "", "score_delta": None}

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
                "你是沟通共情顾问。读懂对方情绪、减少压力、用自然口吻回应，绝不编造未确认事实，严禁触发硬约束。\n"
                f"硬约束：{hard_constraints}\n外部事实：\n{mcp_context}\n"
                '只输出严格 JSON：{"thesis":"≤24字切入点","line":"1条自然温暖微信原话"}'
            )
            usr_p = f"对象：{person_name}（场景 {scene}）\n上下文：{public_context[-600:]}\n诉求：{query}"
            parsed = _call_openai_json(self.llm_base_url, self.llm_api_key, model, sys_p, usr_p, temperature=0.5)
            if parsed and str(parsed.get("line", "")).strip():
                return {
                    "role": "empathy",
                    "badge": "共情视角",
                    "thesis": str(parsed.get("thesis", "自然接住情绪")).strip()[:40],
                    "proposed_line": str(parsed["line"]).strip(),
                    "score_delta": None,
                }
        return {"role": "empathy", "badge": "共情视角", "thesis": "模型未返回有效候选", "proposed_line": "", "score_delta": None}

    def _digital_twin_eval(
        self,
        person_name: str,
        draft: str,
        hard_constraints: List[str],
        model: str,
    ) -> Dict[str, Any]:
        if not str(draft or "").strip():
            return {"draft_tested": "", "verdict": "", "predicted_reply": "", "inner_os": "", "score_delta": 0}
        violated = violates_hard_constraints(draft, hard_constraints)
        if violated:
            return {
                "draft_tested": draft,
                "verdict": f"🔴 踩硬雷：{violated}",
                "predicted_reply": "",
                "inner_os": f"触碰硬约束「{violated}」",
                "score_delta": -5,
            }
        return {
            "draft_tested": draft,
            "verdict": "🟢 硬约束校验通过",
            "predicted_reply": "",
            "inner_os": "",
            "score_delta": 0,
        }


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
        enable_lab: bool = False,
    ) -> None:
        self.host = host
        self.port = port
        self.enable_lab = bool(enable_lab)
        self._dedup_lock = threading.Lock()
        self._dedup_inflight: Dict[str, threading.Event] = {}
        self._dedup_results: Dict[str, Tuple[float, int, Dict[str, Any]]] = {}
        self.auth_token = auth_token.strip()
        self.pairing = PairingDesk()
        self._token_autogenerated = False
        # Security hardening: never expose an unauthenticated server on non-loopback interfaces
        if self.host not in ("127.0.0.1", "localhost", "::1") and not self.auth_token:
            self.auth_token = secrets.token_urlsafe(24)
            self._token_autogenerated = True
        self.started_at = time.time()
        self.data_dir = Path(data_dir) if data_dir else (Path(__file__).resolve().parent / "data")
        self.llm_config_path = self.data_dir / "llm_config.json"
        saved_llm: Optional[Dict[str, Any]] = None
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
        self._public_host = str(self.store.get_meta("public_host_v1") or "")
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
        llm_det_fn = (
            (lambda s, u, m, t, mt, timeout=LLM_TIMEOUT_SECONDS, background=False: _call_openai_json_detailed(
                llm_base_url, llm_api_key, m, s, u, temperature=t, max_tokens=mt, timeout=timeout, background=background))
            if llm_base_url
            else None
        )
        llm_stream_fn = (
            (lambda s, u, m, t, mt, on_text, timeout=LLM_TIMEOUT_SECONDS: _call_openai_json_detailed(
                llm_base_url, llm_api_key, m, s, u, temperature=t, max_tokens=mt, on_text=on_text, timeout=timeout))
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
        embedder = Embedder()
        # 照活教材写（docs/恋爱框架.md）2027-01-02 盲评没过：更接得住话，可「像真人」从 4.9 掉到 3.8。
        # 先不用，还照写死的范例写；要试就在 llm_config.json 里加 "coached": true
        book = Playbook(embed=embedder) if (saved_llm or {}).get("coached") is True else None
        self.reply_engine = FastReplyEngine(
            store=self.store,
            violates_fn=violates_hard_constraints,
            llm_json_fn=llm_fn,
            llm_detailed_fn=llm_det_fn,
            llm_stream_fn=llm_stream_fn,
            fast_model=fast_model or deep_model,
            deep_model=deep_model or fast_model,
            also_models=self._also_ask(saved_llm),
            playbook=book,
        )
        self.reply_engine.good_lines = Playbook(Path(__file__).with_name("good_lines.jsonl"), embed=embedder)
        for lessons in filter(None, (book, self.reply_engine.good_lines)):
            threading.Thread(target=lessons.warm, name="goutou-lessons", daemon=True).start()
        self.live_inbox = LiveInboxManager(
            store=self.store,
            reply_generator=(self.reply_engine.generate_for_inbox if self.reply_engine.is_llm_ready() else None),
            feedback_reconciler=self.feedback_reconciler,
        )
        self.rapport = rapport.RapportKeeper(self.store, self._ask_rapport, self._known_about)
        self.live_inbox.rapport = self.rapport
        self.memory = Memory(self.store, self._ask_rapport, embedder)
        self.rapport.then, self.reply_engine.memory = self.memory.learn, self.memory
        self.rapport.on_update = self.live_inbox.note_rapport_changed
        self.live_inbox.opener_writer = (lambda *a: self.reply_engine.open_talk(*a)) if book else None
        self.live_inbox.reviewer = lambda *a: self.reply_engine.review_mine(*a) if self.reply_engine.is_llm_ready() else {}
        self.pictures = PictureReader()  # 本机看图，图片不出电脑；没装模型就当看不见
        self.live_inbox.pictures, self.live_inbox.get_picture = self.pictures, get_picture
        self.wechat_companion = WeChatCompanionLoop(
            ingest_fn=self.live_inbox.ingest_snapshot,
            interval_seconds=1.8,
            keep_bottom=keep_wechat_bottom,
            on_demand=on_demand_wechat,
            auto_hide_seconds=auto_hide_seconds,
            guide=self.live_inbox,
            opener=make_chat_opener(),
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
                        sealed = str(data.get("llm_api_key_dpapi") or "")
                        if sealed:
                            data["llm_api_key"] = _dpapi(base64.b64decode(sealed), protect=False).decode("utf-8")
                        elif p == self.llm_config_path and str(data.get("llm_api_key") or ""):
                            self._write_llm_config(data)  # 旧版明文密钥：读到就换成加密的
                        return data
                except Exception:
                    continue
        return None

    def remember_public_host(self, host: str) -> None:
        """Learn the address the phone really uses, so the next pairing QR needs no typing."""
        name = host.rsplit(":", 1)[0].strip("[]").lower()
        if not name or name in ("127.0.0.1", "localhost", "::1") or host == self._public_host:
            return
        self._public_host = host
        try:
            self.store.set_meta("public_host_v1", host[:200])
        except Exception:
            pass

    def public_url(self) -> str:
        host = self._public_host
        if not host:
            return ""
        private = re.match(r"^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)", host)
        return f"{'http' if private else 'https'}://{host}"

    def _write_llm_config(self, payload: Dict[str, Any]) -> None:
        """Persist model settings; on Windows the key is sealed with DPAPI (only this Windows user can open it)."""
        out = {k: v for k, v in payload.items() if k not in ("llm_api_key", "llm_api_key_dpapi")}
        key = str(payload.get("llm_api_key") or "")
        try:
            if key and os.name == "nt":
                out["llm_api_key_dpapi"] = base64.b64encode(_dpapi(key.encode("utf-8"), protect=True)).decode("ascii")
            else:
                out["llm_api_key"] = key
            target = self.llm_config_path
            target.parent.mkdir(parents=True, exist_ok=True)
            tmp = target.with_suffix(".tmp")
            tmp.write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
            if os.name != "nt":
                os.chmod(tmp, 0o600)
            os.replace(tmp, target)
        except Exception as exc:
            print(f"[config] could not save model settings: {type(exc).__name__}")

    def _ask_rapport(self, system: str, user: str) -> Optional[Dict[str, Any]]:
        if not self.reply_engine.is_llm_ready():
            return None
        o = self.orchestrator
        for pause in (20.0, 60.0, 0.0):  # 给正在聊的让了路，就歇一会儿再来
            out, code, _ = _call_openai_json_detailed(
                o.llm_base_url, o.llm_api_key, self.reply_engine.deep_model or self.reply_engine.fast_model, system, user,
                temperature=0.2, max_tokens=2400, timeout=120.0, background=True,  # 在后台慢慢看，不催它
            )
            if code != "gave_way":
                return out
            time.sleep(pause)
        return None

    def _known_about(self, contact_name: str) -> Tuple[str, List[str]]:
        """（你手动改过的关系，没改过为空；已知的事）"""
        d = self.live_inbox.dossier_of(contact_name) or {}
        rel, _scene = normalize_relationship_and_scene(str(d.get("relationship") or ""), str(d.get("scene") or ""))
        facts = [*self.store.list_phone_notes(contact_name), *(str(f) for f in d.get("facts") or [])]
        return "" if rel in DEFAULT_RELATIONS else rel, facts

    @staticmethod
    def _also_ask(saved: Optional[Dict[str, Any]] = None) -> List[str]:
        """同一句话顺便问问谁：配置里写了 `also_models` 才问，默认谁也不问。"""
        listed = (saved or {}).get("also_models")
        return [str(m).strip() for m in listed if str(m).strip()] if isinstance(listed, list) else []

    def update_llm_config(
        self,
        llm_base_url: str,
        llm_api_key: str,
        fast_model: str = "",
        deep_model: str = "",
        vision_model: str = "",
        persist: bool = True,
    ) -> Dict[str, Any]:
        saved = self._load_persisted_llm_config() or {}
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
        llm_det_fn = lambda s, u, m, t, mt, timeout=LLM_TIMEOUT_SECONDS, background=False: _call_openai_json_detailed(
            base, key, m, s, u, temperature=t, max_tokens=mt, timeout=timeout, background=background
        )
        self._llm_json_fn = llm_fn
        self.swarm.llm_json_fn = llm_fn
        self.swarm.fast_model = f_model
        self.swarm.deep_model = d_model
        self.reply_engine.configure_llm(
            llm_fn,
            fast_model=f_model,
            deep_model=d_model,
            llm_detailed_fn=llm_det_fn,
            llm_stream_fn=lambda s, u, m, t, mt, on_text, timeout=LLM_TIMEOUT_SECONDS: _call_openai_json_detailed(
                base, key, m, s, u, temperature=t, max_tokens=mt, on_text=on_text, timeout=timeout
            ),
            also_models=self._also_ask(saved),
        )
        self.live_inbox.reply_generator = self.reply_engine.generate_for_inbox

        if persist:
            payload = {
                "llm_base_url": base,
                "llm_api_key": key,
                "fast_model": f_model,
                "deep_model": d_model,
                "vision_model": v_model,
                **{k: saved[k] for k in ("also_models", "coached") if k in saved},
                "updated_at": _dt.datetime.now(_dt.timezone.utc).isoformat(),
            }
            self._write_llm_config(payload)

        warming = self.live_inbox.warm_active_contact(sync=False)
        return {
            "ok": True,
            "llm_configured": True,
            "models": self.orchestrator.configured_models(),
            "warming_up": warming,
            "active_contact": self.live_inbox.get_status().get("active_contact"),
        }

    def _run_deduped(self, request_id: str, fn) -> Tuple[int, Dict[str, Any]]:
        """Deduplicate identical `request_id` calls (3.6): join in-flight work or replay cached result within 60s."""
        rid = str(request_id or "").strip()[:80]
        if not rid:
            return fn()
        now = time.time()
        wait_ev: Optional[threading.Event] = None
        with self._dedup_lock:
            # Prune expired entries
            expired = [k for k, v in self._dedup_results.items() if now - v[0] > 60.0]
            for k in expired:
                self._dedup_results.pop(k, None)
            if rid in self._dedup_results:
                _, st, body = self._dedup_results[rid]
                return st, dict(body)
            if rid in self._dedup_inflight:
                wait_ev = self._dedup_inflight[rid]
            else:
                self._dedup_inflight[rid] = threading.Event()

        if wait_ev is not None:
            wait_ev.wait(timeout=25.0)
            with self._dedup_lock:
                if rid in self._dedup_results:
                    _, st, body = self._dedup_results[rid]
                    return st, dict(body)

        try:
            st, body = fn()
            with self._dedup_lock:
                if len(self._dedup_results) >= 128:
                    oldest = min(self._dedup_results.items(), key=lambda kv: kv[1][0])[0]
                    self._dedup_results.pop(oldest, None)
                self._dedup_results[rid] = (time.time(), st, dict(body))
            return st, body
        finally:
            with self._dedup_lock:
                ev = self._dedup_inflight.pop(rid, None)
                if ev is not None:
                    ev.set()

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
                    if extra_origin and origin == extra_origin:
                        allowed_origin = origin
                    else:
                        parsed = urllib.parse.urlsplit(origin)
                        if (
                            parsed.scheme in ("http", "https")
                            and (parsed.hostname or "").lower() in ("127.0.0.1", "localhost", "::1")
                            and parsed.path in ("", "/")
                            and not parsed.query
                            and not parsed.fragment
                        ):
                            allowed_origin = origin
                self.send_header("Access-Control-Allow-Origin", allowed_origin)
                self.send_header("Vary", "Origin")
                self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Request-ID")
                self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")

            def _client_gone(self) -> bool:
                """True once the phone dropped the long-poll socket (keyboard hidden / user typing)."""
                try:
                    readable, _, _ = select.select([self.connection], [], [], 0)
                    return bool(readable) and self.connection.recv(1, socket.MSG_PEEK) == b""
                except (OSError, ValueError):
                    return True

            def _check_auth(self) -> bool:
                if not app.auth_token:
                    return True
                auth = (self.headers.get("Authorization") or "").strip()
                expected = f"Bearer {app.auth_token}"
                if hmac.compare_digest(auth.encode("utf-8"), expected.encode("utf-8")):
                    app.remember_public_host(self.headers.get("Host") or "")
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
                    caps = [
                        "true_dream",
                        "dynamic_dag",
                        "inline_tab",
                        "live_inbox",
                        "llm_config_sync",
                        "sent_feedback_loop",
                        "fast_skill_reply",
                    ]
                    if app.enable_lab:
                        caps = ["swarm_2round", "python_sandbox", "tool_forge"] + caps
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "version": VERSION,
                            "lab_enabled": app.enable_lab,
                            "mcp_tool_count": len(app.mcp.list_tools()) if app.enable_lab else 0,
                            "forged_tool_count": len(app.tool_forge.list_tools()) if app.enable_lab else 0,
                            "capabilities": caps,
                            "models": app.orchestrator.configured_models(),
                            "llm_configured": app.reply_engine.is_llm_ready(),
                            "last_timing_ms": app.reply_engine.last_timing_ms,
                            "last_error": app.reply_engine.last_error,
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
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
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
                    try:
                        wait_s = max(0.0, min(20.0, float((qs.get("wait") or ["0"])[0])))
                    except ValueError:
                        wait_s = 0.0
                    if wait_s > 0 and since_rev > 0:
                        probing = app._enable_wechat_companion and not passive and app.wechat_companion.on_demand

                        def _tick() -> None:
                            app.wechat_companion.trigger_on_demand_probe(min_interval=2.0)

                        app.live_inbox.wait_for_change(
                            since_rev, wait_s, tick=_tick if probing else None, is_gone=self._client_gone
                        )
                        if self._client_gone():
                            self.close_connection = True
                            return
                    self._send_json(
                        200,
                        app.live_inbox.get_inbox(
                            since_rev=since_rev, preferred_contact=preferred, delta_only=wait_s > 0
                        ),
                    )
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
                if path == "/v1/pair/claim":  # 唯一不用密码的接口：凭 5 分钟一次性码换密码
                    if not app.pairing.claim(str((self._read_json() or {}).get("code") or "")):
                        self._send_json(403, {"ok": False, "error": "配对码不对或已过期，请在电脑上重新生成"})
                        return
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "token": app.auth_token,
                            "version": VERSION,
                            "models": app.orchestrator.configured_models(),
                            "llm_configured": app.reply_engine.is_llm_ready(),
                        },
                    )
                    return
                body = self._read_json()  # 先读完再查密码：没读完就关连接，Windows 会把 401 一起掐掉
                if not self._check_auth():
                    return
                if body is None:
                    self._send_json(400, {"ok": False, "error": "Invalid JSON body"})
                    return

                if path == "/v1/mcp/rpc":
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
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

                if path == "/v1/live/switches":  # App 里的两个开关：自动点开正在聊的人、点评自己发的话。不带就只看现状
                    if isinstance(body.get("auto_open"), bool):
                        app.live_inbox.set_auto_open(body["auto_open"])
                    if isinstance(body.get("review_mine"), bool):
                        app.live_inbox.set_review(body["review_mine"])
                    self._send_json(200, {"ok": True, "auto_open": app.live_inbox.auto_open, "review_mine": app.live_inbox.review_on})
                    return

                if path == "/v1/live/relation":
                    res = app.live_inbox.set_relation(
                        str(body.get("contact_name") or ""),
                        str(body.get("relation") or ""),
                        wait_for_replies=bool(body.get("wait_for_replies", False)),
                    )
                    self._send_json(200 if res.get("ok") else 404, res)
                    return

                if path == "/v1/live/memories":  # App 里看电脑记住了 TA 哪些事；带 drop_id 就删掉那一条
                    who = str(body.get("contact_name") or "").strip()
                    if not who:
                        self._send_json(400, {"ok": False, "error": "Missing contact_name"})
                        return
                    who = app.live_inbox.resolve_contact_name(who)
                    if isinstance(body.get("drop_id"), int):
                        app.store.drop_memory(who, body["drop_id"])
                    rows = [{"id": m["id"], "text": m["text"], "quote": m["quote"], "when": said_when(m["said_at"])} for m in app.store.list_memories(who)]
                    self._send_json(200, {"ok": True, "memories": rows, "likes": what_they_like(taste(app.store.list_moves(who)))})
                    return

                if path == "/v1/live/answered":
                    try:
                        rev = int(body.get("revision") or 0)
                    except (TypeError, ValueError):
                        rev = 0
                    self._send_json(200, app.live_inbox.mark_answered(str(body.get("contact_name") or ""), revision=rev))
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
                    exclude_replies = body.get("exclude_replies") if isinstance(body.get("exclude_replies"), list) else []
                    req_id = str(body.get("request_id") or self.headers.get("X-Request-ID") or "").strip()

                    def _do_regen():
                        # 润色时传来的旧候选不是被拒绝的，只有「换一批 / 换语气」才算
                        if exclude_replies and not draft:
                            app.store.remember_refused(app.live_inbox.resolve_contact_name(cname), exclude_replies)
                        res = app.live_inbox.regenerate_for_contact(
                            contact_name=cname,
                            tone_hint=tone_hint,
                            draft=draft,
                            exclude_replies=exclude_replies,
                            allow_offline_fallback=False,
                            generator_override=app.reply_engine.generate_for_inbox,
                        )
                        return (200 if res.get("ok") else 400), res

                    st_code, res = app._run_deduped(f"regen:{req_id}" if req_id else "", _do_regen)
                    self._send_json(st_code, res)
                    return

                if path == "/v1/live/ask":
                    cname = str(body.get("contact_name") or body.get("contact") or "").strip()
                    query = str(body.get("query") or "").strip()
                    draft = str(body.get("draft") or "").strip()
                    req_id = str(body.get("request_id") or self.headers.get("X-Request-ID") or "").strip()
                    if not query and not draft:
                        self._send_json(400, {"ok": False, "error": "Missing query or draft"})
                        return

                    def _do_ask():
                        res = app.live_inbox.regenerate_for_contact(
                            contact_name=cname,
                            tone_hint="rewrite" if (draft and not query) else "",
                            draft=draft,
                            user_query=query,
                            allow_offline_fallback=False,
                            generator_override=app.reply_engine.generate_for_inbox,
                        )
                        return (200 if res.get("ok") else 400), res

                    st_code, res = app._run_deduped(f"ask:{req_id}" if req_id else "", _do_ask)
                    self._send_json(st_code, res)
                    return

                if path == "/v1/memory/parse":
                    llm = app.orchestrator

                    def _ask(system: str, user: str):
                        # 比手机端的 30 秒早一点收手，好让它来得及存原话
                        return _call_openai_json_detailed(
                            llm.llm_base_url, llm.llm_api_key, app.reply_engine.fast_model, system, user,
                            temperature=0.2, max_tokens=900, timeout=26.0,
                        )

                    text = str(body.get("text") or "").strip()
                    who = str(body.get("person_name") or "").strip()
                    res = parse_notes(text, who, _ask if app.reply_engine.is_llm_ready() else None)
                    if body.get("save") is True and who and len(text) >= 2:
                        # 拆不出来也要记住，先存原话
                        app.store.add_phone_notes(
                            app.live_inbox.resolve_contact_name(who),
                            res.get("items") or [{"content": text[:120], "about": "them", "expires": ""}],
                        )
                    self._send_json(200, res)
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
                    if res.get("ok") and cname:
                        app.live_inbox.mark_answered(cname, sent_text=final_text)
                    self._send_json(200 if res.get("ok") else 400, res)
                    return

                if path == "/v1/pair/new":
                    self._send_json(200, {"ok": True, **app.pairing.issue(), "public_url": app.public_url()})
                    return

                if path == "/v1/data/forget":
                    cname = str(body.get("contact_name") or "").strip()
                    pid = str(body.get("person_id") or "").strip()
                    if cname or pid:
                        cname = app.live_inbox.forget(cname) or cname
                        deleted = app.store.forget_contact(cname, pid)
                    elif body.get("all_chats") is True:
                        app.live_inbox.forget("", everyone=True)
                        deleted = app.store.forget_all_chats()
                    else:
                        self._send_json(400, {"ok": False, "error": "Missing contact_name / person_id / all_chats"})
                        return
                    self._send_json(200, {"ok": True, "deleted_messages": deleted})
                    return

                if path == "/v1/sync/push":
                    synced_dossiers = 0
                    for d in body.get("dossiers") or []:
                        if isinstance(d, dict):
                            told = str(d.get("relationship") or d.get("relationship_label") or "").strip()
                            who = app.live_inbox.resolve_contact_name(str(d["name"])) if str(d.get("name") or "").strip() else ""
                            # 你在键盘里刚点了「自动判断」，App 还没收到：它推来的旧标签不算数
                            stale = bool(who) and app.store.get_phone_relation(who) == AUTO_RELATION and told == app.store.dossier_relation(who)
                            app.store.upsert_dossier(d)
                            if who:
                                app.store.drop_phone_notes(who)
                                if told not in DEFAULT_RELATIONS and not stale:
                                    app.store.set_phone_relation(who, "")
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
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
                    res = app.swarm.run_swarm(body)
                    self._send_json(200, res)
                    return

                if path == "/v1/agent/swarm/stream":
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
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
                        own_phrases=app.store.list_own_phrases(str(body.get("person_name") or ""), limit=6),
                        fabrication_fn=find_fabrication,
                    )
                    self._send_json(200, {"ok": True, **res})
                    return

                if path == "/v1/sandbox/run":
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
                    res = run_python_sandbox(
                        code=str(body.get("code", "")),
                        args=body.get("args") if isinstance(body.get("args"), dict) else {},
                        timeout=float(body.get("timeout", 5.0) or 5.0),
                    )
                    self._send_json(200, res)
                    return

                if path == "/v1/forge/create":
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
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
                    if not app.enable_lab:
                        self._send_json(404, {"ok": False, "error": "Lab endpoint disabled (use --enable-lab)"})
                        return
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
                        "scene": domain_hint or dag.get("domain") or "general",
                        "relationship": str(body.get("relationship") or "普通熟人"),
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
            for name in self.live_inbox.followed_people():  # 先把跟进过的人看一遍，手机一打开就有状态
                self.rapport.touch(name, eager=True)
            self.rapport.start()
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
        self.rapport.stop()
        self.pictures.close()
        self.dream_daemon.stop()
        if self._httpd:
            self._httpd.shutdown()
            self._httpd.server_close()
            self._httpd = None


def show_pairing_qr(port: int, token: str, url: str = "") -> int:
    """Ask the running server for a one-time code and show it as a QR in the terminal and in the browser."""
    import sys
    import tempfile
    import webbrowser

    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/pair/new", data=b"{}", method="POST",
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            res = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        print("电脑端版本太旧，请先重启电脑端。" if exc.code == 404 else f"电脑端拒绝了请求（{exc.code}），请确认密码文件没被改过。")
        return 1
    except OSError:
        print("电脑端没在运行，请先启动它。")
        return 1
    address = (url or str(res.get("public_url") or "")).strip().rstrip("/")
    if not re.match(r"^https?://[^/\s]+$", address):
        print("还不知道手机该连哪个地址。请加上外网地址再运行一次，例如：\n  python server/goutou_brain_server.py --pair --url https://你的域名:端口")
        return 1
    link = f"goutouinput://pair?u={urllib.parse.quote(address, safe='')}&c={res['code']}"
    matrix = qr_matrix(link)
    print(qr_terminal(matrix))
    print(f"用 iPhone 相机扫一扫，5 分钟内有效，只能用一次。\n地址：{address}")
    page = Path(tempfile.gettempdir()) / "goutou_pair.html"
    page.write_text(
        "<!doctype html><meta charset='utf-8'><title>配对手机</title><body style='font:18px system-ui;text-align:center;padding:40px'>"
        f"<h2>用 iPhone 相机扫一扫</h2>{qr_svg(matrix)}<p>5 分钟内有效，只能用一次</p></body>",
        encoding="utf-8",
    )
    webbrowser.open(page.as_uri())
    return 0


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
    parser.add_argument(
        "--enable-lab",
        action="store_true",
        help="Enable experimental sandbox, tool forge, dynamic swarm, and MCP endpoints (disabled by default)",
    )
    parser.add_argument("--pair", action="store_true", help="Show a one-time QR code that connects a phone to the running server")
    parser.add_argument("--url", default="", help="With --pair: the address the phone should use, e.g. https://your-domain:port")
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

    if args.pair:
        raise SystemExit(show_pairing_qr(args.port, resolved_token, args.url))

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
        enable_lab=args.enable_lab,
    )
    srv.serve_forever()


if __name__ == "__main__":
    main()
