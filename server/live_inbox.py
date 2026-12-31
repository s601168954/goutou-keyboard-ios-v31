"""Goutou OS Ultra (v5.0.10) · Zero-Screenshot Multi-Contact Live Inbox & Auto-Focus Engine.

Pure Python 3.9+ stdlib implementation (zero pip dependencies):
- Tracks ALL active WeChat contacts simultaneously (left session previews + full open-window multi-turn threads)
- 3-Signal Automatic Contact Focus Resolver:
    1. Newest incoming `.other` message -> instantly focuses that contact & pre-computes 3 replies in background
    2. User's newest outgoing `.me` message -> follows the contact the user is actively messaging
    3. Currently open PC WeChat window (or explicit manual pin from iPhone 1-tap contact chip)
- Overlap-aware incremental message merger (never duplicates bubbles across consecutive UIA polls)
- Ultra-lightweight `since_rev` delta protocol so iPhone Keyboard over SakuraFrp HTTPS uses <2KB per check
"""

from __future__ import annotations

import datetime as _dt
import hashlib
import json
import re
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Tuple


def normalize_contact_name(raw: str) -> str:
    """Strip unread count suffixes, group count noise, and excess whitespace."""
    text = str(raw or "").strip()
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"\(\d+\)\s*$", "", text).strip()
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
    """Thread-safe multi-contact live inbox with automatic focus switching and async reply prefetch."""

    def __init__(
        self,
        store: Any,
        reply_generator: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        max_contacts: int = 24,
    ) -> None:
        self.store = store
        self.reply_generator = reply_generator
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
            # Keep only top N most recently updated threads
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
        """Ingest a snapshot from PC WeChat UIA companion or manual/simulator push.

        Accepted payload fields:
        - `companion_status`: optional `{state, detail, wechat_version, running}`
        - `sessions`: optional list of `{contact_name, latest_preview, latest_role, unread_count, time_label}`
        - `open_chat`: optional `{contact_name, messages: [{role, text}], is_foreground}`
        - `open_chats`: optional list of open chat windows (supports popped-out standalone WeChat windows!)
        - `auto_generate_replies`: bool (default True)
        """
        now_ts = time.time()
        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        auto_gen = bool(payload.get("auto_generate_replies", True))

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
                cname = normalize_contact_name(oc.get("contact_name", ""))
                msgs = oc.get("messages") if isinstance(oc.get("messages"), list) else []
                if not cname:
                    continue
                if oc.get("is_foreground", True) and foreground_open_contact is None:
                    foreground_open_contact = cname
                thread = self._threads.get(cname) or self._new_thread(cname, now_ts, now_iso)
                merged, added = merge_incremental_messages(thread["messages"], msgs)
                if added > 0 or thread.get("source") != "uia_window":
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
                cname = normalize_contact_name(item.get("contact_name", ""))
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
                # Incoming new message overrides stale pin so user gets instant replies when opening notification
                self._active_contact = freshest_incoming_contact
                self._pinned_contact = None
            elif freshest_outgoing_contact:
                # User just sent a message to contact B -> follow contact B automatically!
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
                targets_for_gen = list(dict.fromkeys(
                    ([freshest_incoming_contact] if freshest_incoming_contact else [])
                    + [c for c in changed_contacts if self._threads.get(c, {}).get("latest_role") == "other"]
                ))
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

        # Run reply prefetch OUTSIDE lock (fast offline or LLM background thread)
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

    def _run_reply_prefetch(self, cname: str, fp: str, th_copy: Dict[str, Any]) -> None:
        try:
            dossier = self._find_matching_dossier(cname)
            messages = th_copy.get("messages") or []
            last_other = next((m["text"] for m in reversed(messages) if m.get("role") == "other"), "")
            public_ctx = "\n".join(
                f"{'我' if m.get('role') == 'me' else '对方'}: {m.get('text', '')}" for m in messages[-8:]
            )
            req = {
                "query": f"对方刚发来：「{last_other}」，结合最近聊天直接给出自然、零 AI 味的高情商微信回复",
                "person_name": cname,
                "scene": (dossier or {}).get("scene") or "dating",
                "hard_constraints": list((dossier or {}).get("hard_constraints") or []),
                "public_context": public_ctx,
            }
            res = self.reply_generator(req) if self.reply_generator else None
            if isinstance(res, dict):
                cards = res.get("reply_cards") or []
                replies = [str(c.get("text", "")).strip() for c in cards if isinstance(c, dict) and str(c.get("text", "")).strip()]
                if replies:
                    with self._lock:
                        th = self._threads.get(cname)
                        if th is not None:
                            th["replies"] = replies[:4]
                            th["reply_options"] = [
                                {
                                    "tag": str(c.get("tag", "军师精选"))[:20],
                                    "text": str(c.get("text", "")).strip(),
                                    "expected_reaction": str(c.get("twin_predicted_reply", ""))[:40],
                                }
                                for c in cards[:4]
                                if isinstance(c, dict) and str(c.get("text", "")).strip()
                            ]
                            th["analysis"] = str(res.get("answer", ""))[:120]
                            th["replies_fingerprint"] = fp
                            th["replies_generated_at"] = _dt.datetime.now(_dt.timezone.utc).isoformat()
                            if dossier and dossier.get("person_id"):
                                th["person_id"] = dossier["person_id"]
                            self._revision += 1
                            th["revision"] = self._revision
                            self._persist_locked()
        except Exception:
            pass
        finally:
            with self._lock:
                self._in_flight_reply_fps.discard(fp)

    def set_focus(self, contact_name: str, pin_seconds: float = 180.0) -> Dict[str, Any]:
        """Explicitly switch active contact (e.g., user tapped a contact chip on iPhone Keyboard)."""
        cname = normalize_contact_name(contact_name)
        with self._lock:
            matched = cname if cname in self._threads else next(
                (k for k in self._threads if k.lower() == cname.lower()), None
            )
            if not matched:
                return {"ok": False, "error": f"未找到活跃联系人「{cname}」"}
            self._active_contact = matched
            self._pinned_contact = matched
            self._pinned_until = time.time() + max(10.0, pin_seconds)
            self._revision += 1
            self._persist_locked()
        return self.get_inbox(since_rev=0, preferred_contact=matched)

    def get_inbox(self, since_rev: int = 0, preferred_contact: str = "") -> Dict[str, Any]:
        """Return compact delta-aware inbox snapshot for iPhone Keyboard polling."""
        pref = normalize_contact_name(preferred_contact)
        with self._lock:
            if since_rev > 0 and since_rev >= self._revision and not pref:
                return {
                    "ok": True,
                    "unchanged": True,
                    "revision": self._revision,
                    "active_contact": self._active_contact,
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
                    "revision": int(t.get("revision", 0) or 0),
                }
                for t in ordered[:8]
            ]

            return {
                "ok": True,
                "unchanged": False,
                "revision": self._revision,
                "active_contact": selected_name,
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
            "replies_fingerprint": "",
            "replies_generated_at": "",
            "updated_at": iso,
            "last_activity_ts": ts,
            "revision": 0,
        }
