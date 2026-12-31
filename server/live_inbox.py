"""Goutou OS v5.0.16 · Zero-Screenshot Multi-Contact Live Inbox, Contact Canonicalization & Resident Reply Engine.

Pure Python 3.9+ stdlib implementation (zero pip dependencies):
- Tracks ALL active WeChat contacts simultaneously (left session previews + full open-window multi-turn threads)
- Contact name canonicalization (prevents 1-char OCR jitter from splitting ghost threads)
- Persists incremental chat messages into normalized SQLite `chat_messages` table
- Automatically reconciles PC-observed `.me` bubbles with iPhone keyboard `sent_feedback` for closed-loop style learning
- 3-Signal Automatic Contact Focus Resolver + background fast LLM reply pre-generation + synchronous regenerate/ask
- Ultra-lightweight `since_rev` delta protocol so iPhone Keyboard over HTTPS tunnel uses <2KB per check
"""

from __future__ import annotations

import datetime as _dt
import hashlib
import re
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server.reply_engine import canonicalize_contact_name
except ImportError:
    from reply_engine import canonicalize_contact_name


def normalize_contact_name(raw: str) -> str:
    """Strip unread count suffixes, ASCII/fullwidth group count noise, and excess whitespace."""
    text = str(raw or "").strip()
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"\s*(?:\.{2,}|…)?\s*\d{1,2}\s*[:：]\s*\d{2}\s*$", "", text).strip()
    text = re.sub(r"[（(]\d+[）)]\s*$", "", text).strip()
    text = re.sub(r"\[\d+条\]\s*$", "", text).strip()
    return text[:40]


def merge_incremental_messages(
    existing: List[Dict[str, str]],
    incoming: List[Dict[str, str]],
    max_messages: int = 30,
) -> Tuple[List[Dict[str, str]], int]:
    """Merge a new bubble snapshot onto existing history using longest suffix-prefix overlap.

    Returns `(merged_messages, newly_added_count)`.
    """
    clean_in: List[Dict[str, str]] = []
    for m in incoming or []:
        if not isinstance(m, dict):
            continue
        role = "me" if str(m.get("role", "other")).lower() == "me" else "other"
        text = str(m.get("text", "")).strip()
        if not text:
            continue
        clean_in.append({"role": role, "text": text[:400]})

    if not clean_in:
        return list(existing)[-max_messages:], 0
    if not existing:
        trimmed = clean_in[-max_messages:]
        return trimmed, len(trimmed)

    def sig(msg: Dict[str, str]) -> Tuple[str, str]:
        return (msg.get("role", "other"), msg.get("text", "").strip())

    old_sigs = [sig(m) for m in existing]
    new_sigs = [sig(m) for m in clean_in]

    # Exact duplicate tail already present?
    if len(new_sigs) <= len(old_sigs) and old_sigs[-len(new_sigs) :] == new_sigs:
        return list(existing)[-max_messages:], 0

    max_k = min(len(old_sigs), len(new_sigs))
    overlap = 0
    for k in range(max_k, 0, -1):
        if old_sigs[-k:] == new_sigs[:k]:
            overlap = k
            break

    to_append = clean_in[overlap:]
    if not to_append:
        return list(existing)[-max_messages:], 0

    merged = (list(existing) + to_append)[-max_messages:]
    return merged, len(to_append)


def compute_thread_fingerprint(contact_name: str, messages: List[Dict[str, str]]) -> str:
    payload = contact_name + "\n" + "\n".join(
        f"{m.get('role', 'other')}:{m.get('text', '')}" for m in messages[-12:]
    )
    return hashlib.sha1(payload.encode("utf-8", errors="ignore")).hexdigest()[:16]


class LiveInboxManager:
    """Thread-safe multi-contact live inbox with automatic focus switching, canonicalization, and async reply prefetch."""

    def __init__(
        self,
        store: Any,
        reply_generator: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        feedback_reconciler: Optional[Any] = None,
        max_contacts: int = 24,
    ) -> None:
        self.store = store
        self.reply_generator = reply_generator
        self.feedback_reconciler = feedback_reconciler
        self.max_contacts = max_contacts
        self._lock = threading.Lock()
        self._revision: int = 0
        self._threads: Dict[str, Dict[str, Any]] = {}
        self._active_contact: Optional[str] = None
        self._pinned_contact: Optional[str] = None
        self._pinned_until: float = 0.0
        self._in_flight_reply_fps: set = set()
        self._companion_status: Dict[str, Any] = {
            "running": False,
            "state": "idle",
            "detail": "尚未收到 PC 微信伴侣心跳（启动伴侣后即可零截屏自动追焦）",
            "wechat_version": "",
            "last_seen_at": "",
            "tracked_contacts": 0,
        }
        self._restore_from_store()

    def _restore_from_store(self) -> None:
        try:
            saved = self.store.get_meta("live_inbox_v1")
            if isinstance(saved, dict):
                self._revision = int(saved.get("revision", 0) or 0)
                self._active_contact = saved.get("active_contact")
                raw_threads = saved.get("threads") or {}
                if isinstance(raw_threads, dict):
                    for k, v in raw_threads.items():
                        if isinstance(v, dict) and v.get("contact_name"):
                            self._threads[str(k)] = v
        except Exception:
            pass

    def _persist_locked(self) -> None:
        try:
            ordered = sorted(
                self._threads.items(),
                key=lambda kv: float(kv[1].get("last_activity_ts", 0.0)),
                reverse=True,
            )[: self.max_contacts]
            self._threads = dict(ordered)
            self.store.set_meta(
                "live_inbox_v1",
                {
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "threads": self._threads,
                },
            )
        except Exception:
            pass

    def _resolve_contact_name_locked(self, raw: str) -> str:
        base = normalize_contact_name(raw)
        if not base:
            return ""
        known_names: List[str] = []
        try:
            for d in self.store.list_dossiers():
                n = normalize_contact_name(d.get("name", ""))
                if n:
                    known_names.append(n)
        except Exception:
            pass
        known_names.extend(self._threads.keys())
        alias_map = {}
        try:
            if hasattr(self.store, "list_contact_aliases"):
                alias_map = self.store.list_contact_aliases()
        except Exception:
            pass
        resolved = canonicalize_contact_name(base, known_names, alias_map=alias_map)
        if resolved and resolved.lower() != base.lower() and hasattr(self.store, "upsert_contact_alias"):
            try:
                self.store.upsert_contact_alias(base, resolved)
            except Exception:
                pass
        return resolved

    def update_companion_status(
        self,
        state: str,
        detail: str = "",
        wechat_version: str = "",
        running: bool = True,
    ) -> Dict[str, Any]:
        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock:
            self._companion_status = {
                "running": bool(running),
                "state": str(state or "idle"),
                "detail": str(detail or ""),
                "wechat_version": str(wechat_version or self._companion_status.get("wechat_version", "")),
                "last_seen_at": now_iso,
                "tracked_contacts": len(self._threads),
            }
            return dict(self._companion_status)

    def get_status(self) -> Dict[str, Any]:
        with self._lock:
            st = dict(self._companion_status)
            st["revision"] = self._revision
            st["active_contact"] = self._active_contact
            st["tracked_contacts"] = len(self._threads)
            st["llm_reply_ready"] = self.reply_generator is not None
            return st

    def _find_matching_dossier(self, contact_name: str) -> Optional[Dict[str, Any]]:
        norm = normalize_contact_name(contact_name).lower()
        if not norm:
            return None
        for d in self.store.list_dossiers():
            if normalize_contact_name(d.get("name", "")).lower() == norm:
                return d
        return None

    def ingest_snapshot(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        """Ingest a snapshot from PC WeChat UIA/RapidOCR companion or manual/simulator push."""
        now_ts = time.time()
        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        auto_gen = bool(payload.get("auto_generate_replies", True))

        if payload.get("frame_unchanged"):
            # Zero-CPU idle heartbeat: update companion timestamp without touching threads or revision
            if isinstance(payload.get("companion_status"), dict):
                cs = payload["companion_status"]
                self.update_companion_status(
                    state=str(cs.get("state", "ok")),
                    detail=str(cs.get("detail", "")),
                    wechat_version=str(cs.get("wechat_version", "")),
                    running=bool(cs.get("running", True)),
                )
            with self._lock:
                return {
                    "ok": True,
                    "unchanged": True,
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "changed_contacts": [],
                    "tracked_contacts": len(self._threads),
                }

        if isinstance(payload.get("companion_status"), dict):
            cs = payload["companion_status"]
            self.update_companion_status(
                state=str(cs.get("state", "ok")),
                detail=str(cs.get("detail", "")),
                wechat_version=str(cs.get("wechat_version", "")),
                running=bool(cs.get("running", True)),
            )

        jobs_to_generate: List[Tuple[str, str, Dict[str, Any]]] = []
        changed_contacts: List[str] = []
        newly_observed_me: List[Tuple[str, str]] = []
        newly_persisted_msgs: List[Tuple[str, List[Dict[str, str]], str]] = []
        freshest_incoming_contact: Optional[str] = None
        freshest_outgoing_contact: Optional[str] = None
        foreground_open_contact: Optional[str] = None

        with self._lock:
            # 1. Process all open chat windows (main right pane + popped-out standalone windows)
            open_list: List[Dict[str, Any]] = []
            if isinstance(payload.get("open_chat"), dict):
                open_list.append(payload["open_chat"])
            if isinstance(payload.get("open_chats"), list):
                open_list.extend(x for x in payload["open_chats"] if isinstance(x, dict))

            for oc in open_list:
                cname = self._resolve_contact_name_locked(oc.get("contact_name", ""))
                msgs = oc.get("messages") if isinstance(oc.get("messages"), list) else []
                if not cname:
                    continue
                if oc.get("is_foreground", True) and foreground_open_contact is None:
                    foreground_open_contact = cname
                thread = self._threads.get(cname) or self._new_thread(cname, now_ts, now_iso)
                merged, added = merge_incremental_messages(thread["messages"], msgs)
                if added > 0 or thread.get("source") != "uia_window":
                    new_slice = merged[-added:] if added > 0 else []
                    thread["messages"] = merged
                    if merged:
                        thread["latest_preview"] = merged[-1]["text"][:80]
                        thread["latest_role"] = merged[-1]["role"]
                    thread["source"] = "uia_window"
                    thread["updated_at"] = now_iso
                    if added > 0:
                        thread["last_activity_ts"] = now_ts
                        thread["revision"] = self._revision + 1
                        changed_contacts.append(cname)
                        newly_persisted_msgs.append((cname, new_slice, "pc_window"))
                        for nm in new_slice:
                            if nm.get("role") == "me" and nm.get("text"):
                                newly_observed_me.append((cname, nm["text"]))
                        if merged and merged[-1]["role"] == "other":
                            freshest_incoming_contact = cname
                        elif merged and merged[-1]["role"] == "me":
                            freshest_outgoing_contact = cname
                    self._threads[cname] = thread

            # 2. Process left session list items (sees ALL contacts without clicking / without clearing unread dots!)
            sessions = payload.get("sessions") if isinstance(payload.get("sessions"), list) else []
            for idx, item in enumerate(sessions[:20]):
                if not isinstance(item, dict):
                    continue
                cname = self._resolve_contact_name_locked(item.get("contact_name", ""))
                preview = str(item.get("latest_preview", "")).strip()
                role = "me" if str(item.get("latest_role", "other")).lower() == "me" else "other"
                unread = max(0, int(item.get("unread_count", 0) or 0))
                if not cname:
                    continue
                thread = self._threads.get(cname) or self._new_thread(cname, now_ts - idx * 0.001, now_iso)
                prev_preview = str(thread.get("latest_preview", "")).strip()
                prev_unread = int(thread.get("unread_count", 0) or 0)
                thread["unread_count"] = unread

                preview_changed = bool(preview and preview != prev_preview)
                unread_increased = unread > prev_unread

                if preview_changed:
                    merged, added = merge_incremental_messages(
                        thread["messages"], [{"role": role, "text": preview}]
                    )
                    thread["messages"] = merged
                    thread["latest_preview"] = preview[:80]
                    thread["latest_role"] = role
                    thread["updated_at"] = now_iso
                    thread["last_activity_ts"] = now_ts - idx * 0.001
                    if added > 0:
                        newly_persisted_msgs.append((cname, [{"role": role, "text": preview}], "pc_session"))
                        if role == "me":
                            newly_observed_me.append((cname, preview))
                    if added > 0 or unread_increased:
                        changed_contacts.append(cname)
                        if role == "other" and freshest_incoming_contact is None:
                            freshest_incoming_contact = cname
                        elif role == "me" and freshest_outgoing_contact is None:
                            freshest_outgoing_contact = cname
                elif unread_increased:
                    thread["updated_at"] = now_iso
                    thread["last_activity_ts"] = now_ts - idx * 0.001
                    changed_contacts.append(cname)
                    if freshest_incoming_contact is None:
                        freshest_incoming_contact = cname

                self._threads[cname] = thread

            # 3. 3-Signal Automatic Contact Focus Resolver
            pin_active = bool(self._pinned_contact and now_ts < self._pinned_until and self._pinned_contact in self._threads)
            prev_active = self._active_contact

            if freshest_incoming_contact:
                self._active_contact = freshest_incoming_contact
                self._pinned_contact = None
            elif freshest_outgoing_contact:
                self._active_contact = freshest_outgoing_contact
                self._pinned_contact = None
            elif not pin_active:
                if foreground_open_contact and foreground_open_contact in self._threads:
                    self._active_contact = foreground_open_contact
                elif not self._active_contact and self._threads:
                    self._active_contact = max(
                        self._threads.values(), key=lambda t: float(t.get("last_activity_ts", 0.0))
                    )["contact_name"]

            if changed_contacts or self._active_contact != prev_active:
                self._revision += 1
                for cname in changed_contacts:
                    if cname in self._threads:
                        self._threads[cname]["revision"] = self._revision

            # 4. Schedule async pre-generation for contacts that received a new `.other` message
            if auto_gen and self.reply_generator:
                targets_for_gen = list(
                    dict.fromkeys(
                        ([freshest_incoming_contact] if freshest_incoming_contact else [])
                        + [c for c in changed_contacts if self._threads.get(c, {}).get("latest_role") == "other"]
                    )
                )
                for cname in targets_for_gen[:3]:
                    th = self._threads.get(cname)
                    if not th or not th.get("messages"):
                        continue
                    fp = compute_thread_fingerprint(cname, th["messages"])
                    if th.get("replies_fingerprint") == fp or fp in self._in_flight_reply_fps:
                        continue
                    self._in_flight_reply_fps.add(fp)
                    jobs_to_generate.append((cname, fp, dict(th)))

            self._companion_status["tracked_contacts"] = len(self._threads)
            if changed_contacts or self._active_contact != prev_active:
                self._persist_locked()

            snapshot_summary = {
                "ok": True,
                "revision": self._revision,
                "active_contact": self._active_contact,
                "changed_contacts": list(dict.fromkeys(changed_contacts)),
                "tracked_contacts": len(self._threads),
            }

        # Persist messages to normalized SQLite table & reconcile PC-observed `.me` feedback OUTSIDE lock
        if hasattr(self.store, "append_chat_messages"):
            for cname, msgs_slice, src in newly_persisted_msgs:
                try:
                    self.store.append_chat_messages(cname, msgs_slice, source=src)
                except Exception:
                    pass
        if self.feedback_reconciler:
            for cname, me_text in newly_observed_me:
                try:
                    self.feedback_reconciler.reconcile_pc_me_message(cname, me_text)
                except Exception:
                    pass

        # Run reply prefetch OUTSIDE lock (fast background LLM thread)
        for cname, fp, th_copy in jobs_to_generate:
            if payload.get("sync_generate_replies"):
                self._run_reply_prefetch(cname, fp, th_copy)
            else:
                threading.Thread(
                    target=self._run_reply_prefetch,
                    args=(cname, fp, th_copy),
                    name=f"goutou-live-gen-{fp[:6]}",
                    daemon=True,
                ).start()

        return snapshot_summary

    def warm_active_contact(self, sync: bool = False) -> bool:
        """Trigger pre-generation for the active contact (e.g. right after iPhone pushes LLM config)."""
        if not self.reply_generator:
            return False
        job: Optional[Tuple[str, str, Dict[str, Any]]] = None
        with self._lock:
            cname = self._active_contact
            if not cname or cname not in self._threads:
                return False
            th = self._threads[cname]
            msgs = th.get("messages") or []
            if not msgs:
                return False
            fp = compute_thread_fingerprint(cname, msgs)
            if th.get("replies_fingerprint") == fp and th.get("replies"):
                return False
            if fp in self._in_flight_reply_fps:
                return True
            self._in_flight_reply_fps.add(fp)
            job = (cname, fp, dict(th))
        if not job:
            return False
        cname, fp, th_copy = job
        if sync:
            self._run_reply_prefetch(cname, fp, th_copy)
        else:
            threading.Thread(
                target=self._run_reply_prefetch,
                args=(cname, fp, th_copy),
                name=f"goutou-live-warm-{fp[:6]}",
                daemon=True,
            ).start()
        return True

    def _apply_generation_result(
        self,
        cname: str,
        fp: str,
        res: Dict[str, Any],
        dossier: Optional[Dict[str, Any]],
    ) -> Optional[Dict[str, Any]]:
        if not isinstance(res, dict):
            return None
        cards = res.get("reply_cards") or []
        replies = [str(c.get("text", "")).strip() for c in cards if isinstance(c, dict) and str(c.get("text", "")).strip()]
        if not replies:
            return None
        with self._lock:
            th = self._threads.get(cname)
            if th is None:
                now_ts = time.time()
                now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
                th = self._new_thread(cname, now_ts, now_iso)
                self._threads[cname] = th
            th["replies"] = replies[:4]
            th["reply_options"] = [
                {
                    "id": str(c.get("id", ""))[:32],
                    "tag": str(c.get("tag", "军师精选"))[:20],
                    "text": str(c.get("text", "")).strip(),
                    "expected_reaction": str(c.get("twin_predicted_reply", ""))[:40],
                }
                for c in cards[:4]
                if isinstance(c, dict) and str(c.get("text", "")).strip()
            ]
            th["analysis"] = str(res.get("analysis") or res.get("answer") or "")[:120]
            if res.get("intimacy_score") is not None:
                th["intimacy_score"] = int(res["intimacy_score"])
            if res.get("stage"):
                th["stage"] = str(res["stage"])[:12]
            th["stop_loss_level"] = int(res.get("stop_loss_level") or 0)
            if res.get("probe_question"):
                th["probe_question"] = str(res["probe_question"])[:80]
            th["replies_fingerprint"] = fp
            th["replies_generated_at"] = _dt.datetime.now(_dt.timezone.utc).isoformat()
            if dossier and dossier.get("person_id"):
                th["person_id"] = dossier["person_id"]
            self._revision += 1
            th["revision"] = self._revision
            self._persist_locked()
            return dict(th)

    def _run_reply_prefetch(
        self,
        cname: str,
        fp: str,
        th_copy: Dict[str, Any],
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = False,
        generator_override: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
    ) -> Optional[Dict[str, Any]]:
        try:
            dossier = self._find_matching_dossier(cname)
            messages = list(th_copy.get("messages") or [])
            # Backfill fuller history from SQLite if thread only has 1-line session preview
            if len(messages) < 6 and hasattr(self.store, "list_recent_messages"):
                try:
                    db_msgs = self.store.list_recent_messages(cname, limit=12)
                    if db_msgs:
                        messages, _ = merge_incremental_messages(db_msgs, messages, max_messages=16)
                except Exception:
                    pass
            last_other = next((m["text"] for m in reversed(messages) if m.get("role") == "other"), "")
            public_ctx = "\n".join(
                f"{'我' if m.get('role') == 'me' else '对方'}: {m.get('text', '')}" for m in messages[-10:]
            )
            req = {
                "query": user_query or f"对方刚发来：「{last_other}」，结合最近聊天直接给出自然、零 AI 味的高情商微信回复",
                "user_query": user_query,
                "person_name": cname,
                "scene": (dossier or {}).get("scene") or "dating",
                "hard_constraints": list((dossier or {}).get("hard_constraints") or []),
                "facts": list((dossier or {}).get("facts") or []),
                "dossier": dossier,
                "messages": messages,
                "public_context": public_ctx,
                "tone_hint": tone_hint,
                "draft": draft,
                "allow_offline_fallback": allow_offline_fallback,
            }
            gen = generator_override or self.reply_generator
            res = gen(req) if gen else None
            if isinstance(res, dict):
                return self._apply_generation_result(cname, fp, res, dossier)
        except Exception:
            pass
        finally:
            with self._lock:
                self._in_flight_reply_fps.discard(fp)
        return None

    def regenerate_for_contact(
        self,
        contact_name: str = "",
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = True,
        generator_override: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
    ) -> Dict[str, Any]:
        """Synchronously regenerate 3 fresh replies (optionally with tone_hint / draft / private query)."""
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name) if contact_name else (self._active_contact or "")
            if not cname:
                return {"ok": False, "error": "当前暂无活跃联系人，请先打开或选择一位聊天对象"}
            th_copy = dict(self._threads.get(cname) or self._new_thread(cname, time.time(), _dt.datetime.now(_dt.timezone.utc).isoformat()))
            fp = compute_thread_fingerprint(cname, th_copy.get("messages") or [])

        gen = generator_override or self.reply_generator
        if not gen:
            return {"ok": False, "error": "后端尚未配置 AI 回复引擎"}

        updated = self._run_reply_prefetch(
            cname,
            fp,
            th_copy,
            tone_hint=tone_hint,
            draft=draft,
            user_query=user_query,
            allow_offline_fallback=allow_offline_fallback,
            generator_override=gen,
        )
        if not updated:
            return {"ok": False, "error": "回复生成失败，请检查 AI 模型配置或稍后重试"}
        return self.get_inbox(since_rev=0, preferred_contact=cname)

    def set_focus(self, contact_name: str, pin_seconds: float = 180.0, wait_for_replies: bool = False) -> Dict[str, Any]:
        """Explicitly switch active contact (e.g., user tapped a contact chip on iPhone Keyboard)."""
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name)
            matched = cname if cname in self._threads else next(
                (k for k in self._threads if k.lower() == cname.lower()), None
            )
            if not matched:
                return {"ok": False, "error": f"未找到活跃联系人「{normalize_contact_name(contact_name)}」"}
            self._active_contact = matched
            self._pinned_contact = matched
            self._pinned_until = time.time() + max(10.0, pin_seconds)
            self._revision += 1
            th = self._threads[matched]
            msgs = th.get("messages") or []
            fp = compute_thread_fingerprint(matched, msgs) if msgs else ""
            needs_gen = bool(
                self.reply_generator
                and msgs
                and (th.get("replies_fingerprint") != fp or not th.get("replies"))
                and fp not in self._in_flight_reply_fps
            )
            th_copy = dict(th) if needs_gen else None
            if needs_gen:
                self._in_flight_reply_fps.add(fp)
            self._persist_locked()

        if needs_gen and th_copy is not None:
            if wait_for_replies:
                self._run_reply_prefetch(matched, fp, th_copy)
            else:
                threading.Thread(
                    target=self._run_reply_prefetch,
                    args=(matched, fp, th_copy),
                    name=f"goutou-live-focus-{fp[:6]}",
                    daemon=True,
                ).start()

        return self.get_inbox(since_rev=0, preferred_contact=matched)

    def get_inbox(self, since_rev: int = 0, preferred_contact: str = "") -> Dict[str, Any]:
        """Return compact delta-aware inbox snapshot for iPhone Keyboard polling."""
        with self._lock:
            pref = self._resolve_contact_name_locked(preferred_contact) if preferred_contact else ""
            if since_rev > 0 and since_rev >= self._revision and not pref:
                return {
                    "ok": True,
                    "unchanged": True,
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "llm_configured": self.reply_generator is not None,
                    "companion_status": dict(self._companion_status),
                }

            ordered = sorted(
                self._threads.values(),
                key=lambda t: float(t.get("last_activity_ts", 0.0)),
                reverse=True,
            )
            selected_name = pref if (pref and pref in self._threads) else self._active_contact
            if not selected_name and ordered:
                selected_name = ordered[0]["contact_name"]
            active_thread = dict(self._threads[selected_name]) if (selected_name and selected_name in self._threads) else None

            active_contacts = [
                {
                    "contact_name": t["contact_name"],
                    "person_id": t.get("person_id") or "",
                    "unread_count": int(t.get("unread_count", 0) or 0),
                    "latest_preview": str(t.get("latest_preview", ""))[:60],
                    "latest_role": str(t.get("latest_role", "other")),
                    "updated_at": str(t.get("updated_at", "")),
                    "has_replies": bool(t.get("replies")),
                    "intimacy_score": t.get("intimacy_score"),
                    "stage": str(t.get("stage") or ""),
                    "stop_loss_level": int(t.get("stop_loss_level") or 0),
                    "revision": int(t.get("revision", 0) or 0),
                }
                for t in ordered[:8]
            ]

            return {
                "ok": True,
                "unchanged": False,
                "revision": self._revision,
                "active_contact": selected_name,
                "llm_configured": self.reply_generator is not None,
                "active_contacts": active_contacts,
                "active_thread": active_thread,
                "companion_status": dict(self._companion_status),
            }

    @staticmethod
    def _new_thread(contact_name: str, ts: float, iso: str) -> Dict[str, Any]:
        return {
            "contact_name": contact_name,
            "person_id": "",
            "messages": [],
            "latest_preview": "",
            "latest_role": "other",
            "unread_count": 0,
            "source": "uia_session_list",
            "replies": [],
            "reply_options": [],
            "analysis": "",
            "intimacy_score": None,
            "stage": "",
            "stop_loss_level": 0,
            "probe_question": "",
            "replies_fingerprint": "",
            "replies_generated_at": "",
            "updated_at": iso,
            "last_activity_ts": ts,
            "revision": 0,
        }
