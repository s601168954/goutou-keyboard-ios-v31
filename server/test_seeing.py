"""看窗口、看图、谁说的、连着发：全用虚构的人和聊天。

画窗口要 numpy 和 Pillow，没有就跳过；认字的几条要 RapidOCR，只在装了它的电脑上跑。
"""

from __future__ import annotations

import datetime as _dt
import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any, Dict, List

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from server import picture_reader, window_eyes
from server.goutou_brain_server import BrainStore
from server.live_inbox import UNKNOWN, LiveInboxManager, merge_incremental_messages
from server.wechat_companion import _get_rapidocr, get_picture, keep_picture, snapshot_from_view

try:
    import numpy as np
    from server.fake_wechat import FakeWeChat, chat_picture, photo_picture
except ImportError:
    np = None  # type: ignore

PEOPLE = [
    dict(name="周小满", preview="了解我", time="09:25", badge=3),
    dict(name="❤【团购】邻里拼单小铺今日上新", preview="[120条] 店长: 今天满减", time="09:02", badge=0, group=True),
    dict(name="开黑小分队", preview="阿杰: 晚上来不来", time="08:50", badge=12, group=True),
    dict(name="林知夏", preview="好呀", time="昨天", pick=True),
    dict(name="2号楼王姐", preview="快递帮你拿了", time="星期三"),
    dict(name="服务号", preview="你有一条新消息", time="09:20", badge=0),
    dict(name="房东李先生", preview="这个月电费", time="12/20"),
]


def row(name: str, preview: str, unread: int = 0, kind: str = "person", role: str = "other") -> Dict[str, Any]:
    return {"contact_name": name, "raw_contact_name": name, "kind": kind, "kind_sure": True, "latest_preview": preview, "latest_role": role,
            "unread_count": unread, "time_label": "刚刚"}


def chat(name: str, messages: List[Dict[str, Any]], **more: Any) -> Dict[str, Any]:
    return {"contact_name": name, "raw_contact_name": name, "kind": "person", "kind_sure": True, "is_foreground": False, "messages": messages, **more}


@unittest.skipIf(np is None, "没有 numpy / Pillow")
class WindowEyesTests(unittest.TestCase):
    """先按头像切开：不认字也能知道几个人、几条消息、谁说的、是不是图。"""

    def view(self, talk: List[Dict[str, Any]], **more: Any) -> Dict[str, Any]:
        window = FakeWeChat(PEOPLE, "林知夏", talk, **more)
        got = window_eyes.read_window(np.asarray(window.im), lambda strips: [("字", 0.9)] * len(strips))
        self.assertIsNotNone(got)
        got["window"] = window
        return got

    def test_rows_groups_and_badges(self) -> None:
        for k, dark in ((1.0, False), (1.0, True), (1.25, False), (1.5, False), (2.0, False)):
            with self.subTest(k=k, dark=dark):
                people = self.view([dict(who="other", text="在吗")], k=k, dark=dark)["people"]
                self.assertEqual(len(people), len(PEOPLE))
                self.assertEqual([p["group"] for p in people], [bool(x.get("group")) for x in PEOPLE])
                self.assertEqual([p["unread"] > 0 for p in people], ["badge" in x for x in PEOPLE])
                self.assertEqual([p["selected"] for p in people], [bool(x.get("pick")) for x in PEOPLE])

    def test_time_never_leaks_into_the_name(self) -> None:
        """时间中间断开（细字体里的「星期三」）时，前半截不能混进名字。"""
        names = ["周小满", "房东李先生", "2号楼王姐"]
        widths = []
        for stamp in ("09:25", "星期 三"):
            shot = np.asarray(FakeWeChat([dict(name=n, preview="在吗", time=stamp) for n in names], "谁", []).im).astype("int32")
            rows = window_eyes.find_rows(shot, window_eyes.Layout(shot))
            self.assertTrue(all(r["time"] for r in rows))
            widths.append([r["name"][2] - r["name"][0] for r in rows])
        self.assertEqual(widths[0], widths[1])

    def test_who_said_what_and_pictures_are_cut_out(self) -> None:
        talk = [
            dict(note="昨天 21:10"), dict(who="me", text="你那个朋友还好吧"), dict(who="other", text="好多了"), dict(who="other", picture=photo_picture(120, 90)),
            dict(who="other", picture=chat_picture(80, 140)), dict(who="other", text="了解我"),
        ]
        for k, dark in ((1.0, False), (1.0, True), (1.5, False)):
            with self.subTest(k=k, dark=dark):
                got = self.view(talk, k=k, dark=dark, size=(896, 760))
                said = [m for m in got["messages"] if m["role"] != "note"]
                # 截图里也有绿气泡：不能冒出一条「我说的」
                self.assertEqual([(m["role"], m["kind"]) for m in said], [("me", "text"), ("other", "text"), ("other", "image"), ("other", "image"), ("other", "text")])
                boxes = [m["box"] for m in said if m["kind"] == "image"]
                for box, drawn in zip(boxes, got["window"].picture_boxes):
                    self.assertLessEqual(max(abs(a - b) for a, b in zip(box, drawn)), 2)

    def test_last_message_near_the_input_box_is_not_lost(self) -> None:
        got = self.view([dict(who="me", text="到家说一声"), dict(who="other", text="到了")])
        self.assertEqual([m["role"] for m in got["messages"]], ["me", "other"])
        self.assertLess(abs(got["layout"].input_top - got["window"].input_top), 3)

    def test_half_scrolled_message_is_ignored(self) -> None:
        talk = [dict(who="other", text=f"第{i}句") for i in range(9)]
        whole = len(self.view(talk)["messages"])
        self.assertEqual(whole, len([m for m in self.view(talk, scroll=-8)["messages"]]))

    def test_not_a_chat_window(self) -> None:
        blank = np.full((640, 900, 3), 250, dtype="uint8")
        self.assertIsNone(window_eyes.read_window(blank, lambda s: []))
        # 停在「通讯录」：一行行也有头像和名字，但没有时间，不能当成聊天
        contacts = FakeWeChat([dict(name=f"测试{i}", preview="", time="") for i in "甲乙丙丁"], "测试甲", [])
        view = window_eyes.read_window(np.asarray(contacts.im), lambda strips: [("测试", 0.9)] * len(strips))
        self.assertFalse(snapshot_from_view(view)["valid_chat_view"])

    def test_cut_names_leave_nothing_behind(self) -> None:
        """长名字后面的省略号会被认成各种点，一个都不能留在名字里。"""
        for raw in ("周小满.．", "周小满..", "周小满…", "周小满。。", "周小满⋯", "周小满【.．"):
            self.assertEqual(window_eyes.tidy_name(raw, False), ("周小满", True), raw)
        for name in ("周小满", "A.B", "2.0同学", "小满（同事）", "王姐 2号楼"):
            self.assertEqual(window_eyes.tidy_name(name, False), (name, False))

    def test_company_accounts_stand_out(self) -> None:
        """名字后面带彩色「@公司」的要再认一遍；普通名字、带表情的名字不受影响。"""
        people = [dict(name="lucky", company="瑞幸咖啡", preview="领券"), dict(name="周小满", preview="在吗"), dict(name="福利官小陈", company="某某奶茶", preview="[小程序]", pick=True)]
        for k, dark in ((1.0, False), (1.0, True), (1.5, False)):
            shot = np.asarray(FakeWeChat(people, "谁", [], k=k, dark=dark).im).astype("int32")
            rows = window_eyes.find_rows(shot, window_eyes.Layout(shot))
            self.assertEqual([r["tinted"] for r in rows], [True, False, True], (k, dark))
        if _get_rapidocr() is not None:
            op_read = lambda strips: [(str(t or ""), float(c or 0.0)) for t, c in _get_rapidocr().text_rec(strips)[0]]
            shot = np.asarray(FakeWeChat(people + [dict(name="小雨❤", preview="嗯")], "谁", [], k=1.25).im)
            self.assertEqual([p["company"] for p in window_eyes.read_list(shot, op_read)], [True, False, True, False])

    @unittest.skipIf(_get_rapidocr() is None, "没装 RapidOCR")
    def test_names_are_exactly_the_remark(self) -> None:
        engine = _get_rapidocr()
        talk = [dict(note="09:03"), dict(who="other", picture=chat_picture(90, 150)), dict(who="other", text="了解我")]
        for k, dark in ((1.0, False), (1.0, True), (1.5, False)):
            with self.subTest(k=k, dark=dark):
                window = FakeWeChat(PEOPLE, "林知夏", talk, k=k, dark=dark)
                view = window_eyes.read_window(np.asarray(window.im), lambda s: [(t, float(c)) for t, c in engine.text_rec(s)[0]])
                snap = snapshot_from_view(view, window.im)
                names = [s["contact_name"] for s in snap["sessions"]]
                self.assertEqual(names[0], "周小满")
                self.assertEqual(names[2:], ["开黑小分队", "林知夏", "2号楼王姐", "服务号", "房东李先生"])
                self.assertTrue(names[1].startswith("【团购】邻里") and snap["sessions"][1]["was_truncated"])
                self.assertEqual([s["kind"] for s in snap["sessions"]], ["person", "group", "group", "person", "person", "service", "person"])
                chat_now = snap["open_chat"]
                self.assertEqual((chat_now["contact_name"], chat_now["kind"]), ("林知夏", "person"))
                self.assertEqual([(m["role"], m["text"]) for m in chat_now["messages"]], [("other", "[图片]"), ("other", "了解我")])
                self.assertEqual(chat_now["messages"][0]["time_label"], "09:03")
                self.assertIsNotNone(get_picture(chat_now["messages"][0]["image"]))


class FakeDesk:
    """假桌面：几张假微信窗口。点到哪一行就真的选中哪一行，好核对有没有点错人。"""

    def __init__(self, people: List[Dict[str, Any]], k: float = 1.0) -> None:
        self.people, self.k, self.clicks, self.quiet = [dict(p) for p in people], k, 0, 0
        self.using = self.full = self.deaf = False
        self.before_second_look: Any = None
        self.looks = 0

    def real_pixels(self) -> Any:
        import contextlib

        return contextlib.nullcontext()

    def quietly(self, _hwnd: int) -> Any:
        self.quiet += 1
        return self.real_pixels()

    def is_open(self, _hwnd: int) -> bool:
        return True

    def in_use(self, _hwnd: int) -> bool:
        return self.using

    def is_fullscreen(self) -> bool:
        return self.full

    def sleep(self, _seconds: float) -> None:
        pass

    all: List[Dict[str, Any]] = []
    top = 0

    def wheel(self, _hwnd: int, _at: Any, notches: int, _size: Any) -> bool:
        self.top = max(0, min(len(self.all) - 8, self.top - notches))
        return True

    def capture(self, _hwnd: int) -> Any:
        self.looks += 1
        if self.all:
            self.people = self.all[self.top : self.top + 8]
        if self.looks == 2 and self.before_second_look:
            self.before_second_look(self)
        return np.asarray(FakeWeChat(self.people, "谁", [], k=self.k).im)

    def click(self, hwnd: int, x: int, y: int, size: Any) -> bool:
        shot = np.asarray(FakeWeChat(self.people, "谁", [], k=self.k).im).astype("int32")
        assert size == (shot.shape[1], shot.shape[0])
        rows = window_eyes.find_rows(shot, window_eyes.Layout(shot))
        at = next(i for i, r in enumerate(rows) if r["avatar"][1] <= y <= r["avatar"][3] and r["name"][0] <= x <= r["name"][2])
        self.clicks += 1
        if not self.deaf:
            for i, p in enumerate(self.people):
                p["pick"] = i == at
        return True

    def picked(self) -> str:
        return next(p["name"] for p in self.people if p.get("pick"))


@unittest.skipIf(np is None, "没有 numpy / Pillow")
class OpenChatTests(unittest.TestCase):
    """替你点开聊天：点得准，不该点的时候一下都不点。"""

    def opener(self, desk: FakeDesk, hide: str = "") -> Any:
        from server.chat_opener import ChatOpener

        def read(strips: List[Any]) -> List[Any]:  # 不靠认字引擎：假窗口里有几行就按顺序报名字（翻列表时还有时间和预览）
            names = [p["name"] for p in desk.people]
            if len(strips) > len(names):
                return [(x, 0.95) for p in desk.people for x in (p["name"], p["time"], p["preview"])][: len(strips)]
            return [("" if n == hide else n, 0.95) for n in names][: len(strips)]

        return ChatOpener(read, desk)

    def test_clicks_the_right_row(self) -> None:
        for k in (1.0, 1.25, 1.5):
            desk = FakeDesk(PEOPLE, k)
            self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "2号楼王姐"), "opened", k)
            self.assertEqual((desk.picked(), desk.clicks, desk.quiet), ("2号楼王姐", 1, 1), k)
            self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "2号楼王姐"), "already")
            self.assertEqual(desk.clicks, 1)

    def test_list_moved_while_reading_names(self) -> None:
        desk = FakeDesk(PEOPLE)
        desk.before_second_look = lambda d: d.people.insert(0, d.people.pop(5))  # 认字的工夫，最上面冒出来一条新的
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "2号楼王姐"), "opened")
        self.assertEqual(desk.picked(), "2号楼王姐")

    def test_when_not_to_click(self) -> None:
        cases = {"busy": dict(using=True), "fullscreen": dict(full=True)}
        for want, state in cases.items():
            desk = FakeDesk(PEOPLE)
            desk.__dict__.update(state)
            self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "周小满"), want)
            self.assertEqual(desk.clicks, 0)
        desk = FakeDesk(PEOPLE)
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "不在屏上的人"), "not_listed")
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "开黑小分队"), "not_listed")  # 群不点
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: True), "ambiguous")
        self.assertEqual(desk.clicks, 0)
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "开黑小分队", allow_group=True), "opened")  # 点回原来的聊天，可以是群
        desk.deaf = True
        self.assertEqual(self.opener(desk).open(1, lambda raw, cut: raw == "周小满"), "missed")

    def test_an_invisible_overlay_is_not_fullscreen(self) -> None:
        from server.chat_opener import is_immersed

        screen, small = (0, 0, 2560, 1440), (4, 79, 900, 727)
        self.assertFalse(is_immersed(2, "Qt51514QWindowIcon", small, screen))  # 助手的光标浮层铺满屏幕，最前面其实是个小窗口
        self.assertFalse(is_immersed(2, "Progman", screen, screen))  # 桌面
        self.assertFalse(is_immersed(2, "Chrome_WidgetWin_1", (-8, -8, 2568, 1400), screen))  # 最大化，任务栏还在
        self.assertTrue(is_immersed(2, "Chrome_WidgetWin_1", screen, screen))  # 全屏看片
        self.assertTrue(is_immersed(3, "", small, screen))
        self.assertFalse(is_immersed(5, "", screen, screen))

    def test_rolls_the_list_to_find_everyone(self) -> None:
        """列表只看得到最上面几个人：往下翻，翻完回到顶上。"""
        desk = FakeDesk(PEOPLE)
        desk.all = [dict(name=f"第{i}个人", preview="在吗", time="09:20" if i < 9 else "昨天" if i < 15 else "12/01") for i in range(22)]
        op = self.opener(desk)
        pages = op.browse(1, lambda people: any(p["time_label"] == "12/01" for p in people))
        got = [p["name"] for page in pages for p in page]
        self.assertEqual(sorted(set(got), key=got.index)[:16], [f"第{i}个人" for i in range(16)])
        self.assertEqual(desk.top, 0)
        self.assertLess(len(pages), 5)  # 翻到一周以前就停，不翻到底
        desk.using = True
        self.assertEqual(op.browse(1, lambda people: False), [])

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self._tmp.cleanup)
        self.live = LiveInboxManager(BrainStore(Path(self._tmp.name)), reply_generator=None)

    def test_recent_people_are_remembered(self) -> None:
        from server.wechat_companion import _session_from_row

        brand = {"name": "lucky", "company": True, "preview": "领券", "time_label": "09:20", "unread": 1, "group": False, "selected": False, "truncated": False}
        self.assertEqual(_session_from_row(brand)["kind"], "service")
        self.assertEqual(_session_from_row({**brand, "company": False})["kind"], "person")
        seen = [{**row("林知夏", "好呀"), "time_label": "昨天"}, {**row("二号楼王姐", "快递到了"), "time_label": "星期三"}, {**row("lucky", "领券"), "kind": "service"},
                {**row("开黑小分队", "来不来"), "kind": "group"}, {**row("三年前的同学", "恭喜发财"), "time_label": "24/2/1"}]
        self.see("", row("周小满", "在吗", unread=1))
        active, before = self.live._active_contact, self.live._revision
        self.assertEqual(self.live.remember_people(seen), 2)
        names = [c["contact_name"] for c in self.live.get_inbox()["active_contacts"]]
        self.assertEqual(names, ["周小满", "林知夏", "二号楼王姐"])  # 品牌、群、好久没联系的都不在
        self.assertEqual((self.live._active_contact, self.live._revision), (active, before + 1))  # 正在聊的人没被换掉
        self.assertEqual(self.live.remember_people(seen), 0)
        for i in range(40):
            self.see("", row(f"群{i}", "吵", kind="group"))
        self.assertEqual(len(self.live.get_inbox()["active_contacts"]), 3)

    def test_when_to_roll_the_list(self) -> None:
        self.assertTrue(self.live.wants_people(idle_seconds=300))
        self.assertFalse(self.live.wants_people(idle_seconds=5))  # 你在用电脑，不翻
        self.live.get_inbox()
        self.assertFalse(self.live.wants_people(idle_seconds=300))  # 刚打开键盘：先顾着点开 TA、出句
        self.live._phone_came -= 20
        self.assertTrue(self.live.wants_people(idle_seconds=5))
        self.live.remember_people([], finished=False)
        self.assertFalse(self.live.wants_people(idle_seconds=300))  # 被打断了，过一分钟再来
        self.live._people_again = 0
        self.assertTrue(self.live.wants_people(idle_seconds=5))
        self.live.remember_people([])
        self.live._phone_seen = 0
        self.assertFalse(self.live.wants_people(idle_seconds=300))

    def see(self, open_name: str, *rows: Dict[str, Any], kind: str = "person") -> None:
        self.live.ingest_snapshot({"open_chats": [{**chat(open_name, [{"role": "other", "text": "嗯"}]), "kind": kind}] if open_name else [], "sessions": list(rows)})

    def wants(self) -> str:
        return (self.live.chat_to_open() or {}).get("name", "")

    def test_opens_whoever_the_phone_is_talking_to(self) -> None:
        self.see("开黑小分队", row("周小满", "在吗"), row("林知夏", "好呀"), kind="group")
        self.assertEqual(self.wants(), "")  # 手机键盘没开着
        woke = []
        self.live.on_phone_moved = lambda: woke.append(1)
        self.live.get_inbox(preferred_contact="周小满")
        self.assertEqual((self.wants(), len(woke)), ("周小满", 1))
        self.live.get_inbox(preferred_contact="周小满")
        self.assertEqual(len(woke), 1)  # 还是同一个人，不用再叫
        job = self.live.chat_to_open()
        self.assertTrue(job["is_it"]("周小满", False))
        self.assertFalse(job["is_it"]("林知夏", False))
        self.live.note_opened(job, "opened")
        self.see("周小满", row("周小满", "在吗"), row("林知夏", "好呀"))
        self.assertEqual(self.wants(), "")
        # 你又在电脑上换走了：听你的；TA 来了新的再点回来
        self.see("林知夏", row("周小满", "在吗"), row("林知夏", "好呀"))
        self.assertEqual(self.wants(), "")
        self.live.set_focus("周小满")
        self.see("林知夏", row("周小满", "你人呢", unread=1), row("林知夏", "好呀"))
        self.assertEqual(self.wants(), "周小满")
        self.live.set_auto_open(False)
        self.assertEqual(self.wants(), "")
        again = LiveInboxManager(self.live.store, reply_generator=None)
        self.assertFalse(again.auto_open)  # 关了就一直关着

    def test_never_reads_for_you_someone_you_did_not_pick(self) -> None:
        self.see("林知夏", row("周小满", "在吗", unread=2), row("林知夏", "好呀"))
        self.live.get_inbox(preferred_contact="周小满")  # 键盘猜的是 TA，你还没点过
        self.assertEqual(self.wants(), "")
        self.live.set_focus("周小满")
        self.assertEqual(self.wants(), "周小满")

    def test_goes_back_when_the_phone_is_put_away(self) -> None:
        self.see("开黑小分队", row("周小满", "在吗"), kind="group")
        self.live.get_inbox(preferred_contact="周小满")
        self.live.note_opened(self.live.chat_to_open(), "opened")
        self.see("周小满", row("周小满", "在吗"))
        who, since, _ = self.live._phone_in
        self.live._phone_in = (who, since, time.time() - 40)
        self.assertEqual(self.wants(), "")  # 可能只是放下一会儿
        self.live._phone_in = (who, since, time.time() - 90)
        job = self.live.chat_to_open()
        self.assertEqual((job["name"], job["home"], job["is_it"]("开黑小分队", False)), ("开黑小分队", True, True))
        self.live.note_opened(job, "opened")
        self.assertEqual(self.wants(), "")

    def test_gives_up_slowly(self) -> None:
        self.see("林知夏", row("周小满", "在吗"), row("林知夏", "好呀"))
        self.live.get_inbox(preferred_contact="周小满")
        for least in (2.0, 8.0, 26.0):
            self.live.note_opened(self.live.chat_to_open() or {"name": "周小满", "home": False}, "not_listed")
            self.assertEqual(self.wants(), "")
            self.assertGreater(self.live._open_wait["周小满"][1] - time.time(), least)
            self.live._open_wait["周小满"] = (self.live._open_wait["周小满"][0], 0.0)

    def test_companion_opens_and_reads_the_whole_chat_before_answering(self) -> None:
        """手机选了 TA：电脑点开，图和前面没看到的几句都进来了，再出候选。"""
        from server.wechat_companion import WeChatCompanionLoop

        seen: List[str] = []
        self.live.reply_generator = lambda req: seen.append("\n".join(m["text"] for m in req["messages"])) or {"ok": True, "reply_cards": [{"id": "1", "tag": "接", "text": "看到了"}]}
        now = {"open": "林知夏"}

        def probe(**_: Any) -> Dict[str, Any]:
            talk = [{"role": "other", "text": t} for t in ("今天累死了", "被客户骂了", "你在吗")] if now["open"] == "周小满" else [{"role": "other", "text": "好呀"}]
            return {"companion_status": {"state": "ok"}, "frame_hashes": {77: str(time.time())}, "open_chats": [chat(now["open"], talk)],
                    "sessions": [row("周小满", "你在吗", unread=3 if now["open"] != "周小满" else 0), row("林知夏", "好呀")]}

        class Hand:
            def open(self, hwnd: int, is_it: Any, allow_group: bool = False) -> str:
                assert hwnd == 77 and is_it("周小满", False) and not is_it("林知夏", False)
                now["open"] = "周小满"
                return "opened"

        loop = WeChatCompanionLoop(self.live.ingest_snapshot, interval_seconds=0.5, on_demand=False, probe_fn=probe, guide=self.live, opener=Hand())
        loop.start()
        try:
            end = time.time() + 6
            while "周小满" not in self.live._threads and time.time() < end:
                time.sleep(0.05)
            self.live.set_focus("周小满")
            while not seen and time.time() < end:
                time.sleep(0.05)
        finally:
            loop.stop()
        self.assertEqual(len(seen), 1)
        self.assertIn("今天累死了", seen[0])
        self.assertIn("被客户骂了", seen[0])


class ReviewTests(unittest.TestCase):
    """点评你自己发的那句：只在值得说的时候开口。"""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self._tmp.cleanup)
        self.store = BrainStore(Path(self._tmp.name))
        self.live = LiveInboxManager(self.store, reply_generator=None)
        self.live.REVIEW_QUIET = 0.05
        self.asked: List[Any] = []
        self.verdict = {"ok": True, "verdict": "砸", "why": "太敷衍了", "feel": "就一个哦", "reply_cards": [{"id": "", "tag": "救场", "text": "刚在想怎么说"}]}
        self.live.reviewer = lambda name, messages, dossier: self.asked.append([m["text"] for m in messages]) or dict(self.verdict)

    def say(self, *talk: str) -> None:
        """「我:哦」「她:在吗」这样写。"""
        rows = [{"role": "me" if t.startswith("我:") else "other", "text": t[2:]} for t in talk]
        self.live.ingest_snapshot({"open_chats": [chat("周小满", rows)], "sessions": []})

    def wait(self) -> Dict[str, Any]:
        """等点评跑完（机器慢也不怕），再看手机会收到什么。"""
        end = time.time() + 8
        while self.live._reviewing and time.time() < end:
            time.sleep(0.02)
        return self.live.get_inbox(preferred_contact="周小满")["active_thread"]

    def start(self) -> None:
        self.say("她:今天面试卡住了")
        self.live.set_focus("周小满")

    def test_speaks_up_when_it_went_wrong(self) -> None:
        self.start()
        self.say("她:今天面试卡住了", "我:哦")
        got = self.wait()
        self.assertEqual(self.asked, [["今天面试卡住了", "哦"]])
        self.assertEqual((got["review"]["verdict"], got["review"]["why"], got["analysis"]), ("bad", "这句太敷衍了", "这句太敷衍了"))
        self.assertEqual((got["replies"], got["reply_state"], got["replies_fingerprint"][:7]), (["刚在想怎么说"], "ready", "review:"))
        # TA 回了：点评撤下
        self.say("她:今天面试卡住了", "我:哦", "她:你就哦一下？")
        self.assertNotIn("review", self.wait())

    def test_ordinary_words_are_left_alone(self) -> None:
        self.verdict = {"ok": True, "verdict": "行", "why": "", "feel": "", "reply_cards": []}
        self.start()
        self.say("她:今天面试卡住了", "我:几点面的")
        got = self.wait()
        self.assertEqual((len(self.asked), got["replies"], got["reply_state"]), (1, [], "not_needed"))
        self.assertNotIn("review", got)

    def test_good_without_follow_up_is_just_a_note(self) -> None:
        self.verdict = {"ok": True, "verdict": "好", "why": "她爱听", "feel": "", "reply_cards": []}
        self.start()
        self.say("她:今天面试卡住了", "我:卡住也正常 你那题我也不会")
        got = self.wait()
        self.assertEqual((got["review"]["verdict"], got["hint"], got["replies"]), ("good", "这句她爱听", []))

    def test_what_is_not_reviewed(self) -> None:
        self.start()
        self.store.insert_sent_feedback("周小满", "c1", "后来怎么接的", "后来你怎么接的", "edited", "keyboard", True)
        self.say("她:今天面试卡住了", "我:后来你怎么接的")  # 点候选发的
        self.wait()
        self.assertEqual(self.asked, [])
        self.live.set_review(False)
        self.say("她:今天面试卡住了", "我:后来你怎么接的", "我:哦")
        self.wait()
        self.assertEqual(self.asked, [])
        self.assertFalse(LiveInboxManager(self.store, reply_generator=None).review_on)  # 关了就一直关着

    def test_waits_until_you_finish_and_skips_old_talk(self) -> None:
        self.live.REVIEW_QUIET = 1.0
        self.start()
        self.say("她:今天面试卡住了", "我:我跟你说")
        self.say("她:今天面试卡住了", "我:我跟你说", "我:我今天更惨")
        self.wait()
        self.assertEqual(self.asked, [["今天面试卡住了", "我跟你说", "我今天更惨"]])
        self.live._picked, self.live._phone_in = ("", 0.0), ("", 0.0, 0.0)  # 手机没停在 TA 这儿：没人看，不费这个劲
        self.say("她:今天面试卡住了", "我:我跟你说", "我:我今天更惨", "我:算了")
        self.assertEqual(self.live._reviewing, set())
        self.assertEqual(len(self.asked), 1)

    def test_draft_gets_a_word_before_you_send_it(self) -> None:
        self.start()
        self.live.reply_generator = lambda req: {"ok": True, "analysis": "有点像审问" if req["draft"] else "想找人说说", "reply_cards": [{"id": "1", "tag": "", "text": "今天咋样"}]}
        got = self.live.regenerate_for_contact("周小满", tone_hint="rewrite", draft="你今天到底干嘛去了")["active_thread"]
        self.assertEqual(got["draft_note"], "有点像审问")
        got = self.live.regenerate_for_contact("周小满")["active_thread"]
        self.assertEqual(got["draft_note"], "")

    def test_engine_only_speaks_when_both_looks_agree(self) -> None:
        from server import review
        from server.reply_engine import FastReplyEngine

        talk = [{"role": "other", "text": "今天面试卡住了"}, {"role": "me", "text": "哦"}]
        bad = {"feel": "就一个哦", "verdict": "砸", "why": "这句太敷衍了。", "next": ["卡住也正常", "哦", "抱抱 一切都会好起来的", "花了三百块报班吧", "后来你怎么接的"]}
        answers = iter([bad, bad, bad, {"verdict": "行"}])
        engine = FastReplyEngine(self.store, lambda *_: None, llm_detailed_fn=lambda *_a, **_k: (next(answers), "", ""), fast_model="m:max")
        got = engine.review_mine("周小满", talk, {"relationship": "聊得来"})
        self.assertEqual((got["verdict"], got["why"]), ("砸", "太敷衍了"))
        self.assertEqual([c["text"] for c in got["reply_cards"]], ["卡住也正常", "后来你怎么接的"])  # 原话、套话、编的都不要
        self.assertEqual(engine.review_mine("周小满", talk, {"relationship": "聊得来"})["verdict"], "行")  # 两遍看法不一样：不出声
        # 没说过话的、只发了图的，不看
        self.assertEqual(engine.review_mine("周小满", talk[1:], {})["verdict"], "行")
        self.assertEqual(engine.review_mine("周小满", [talk[0], {"role": "me", "text": "[图片]"}], {})["verdict"], "行")
        for broken in (None, "乱七八糟", {"verdict": "不知道"}, {"verdict": "行", "next": ["多嘴"]}):
            self.assertEqual((review.parse(broken)["verdict"], review.parse(broken)["next"]), ("行", []))


class RenamedRemarkTests(unittest.TestCase):
    """备注改了，还是同一个人：聊天、进度、手机停在谁那儿都跟着走。认错人比多出一个名字严重得多。"""

    HERS, OTHERS = "40" * 54, "c0" * 54  # 两个头像
    TALK = [{"role": "other", "text": "我面试过了"}, {"role": "me", "text": "就知道你行"}, {"role": "other", "text": "周五入职 有点紧张"}]

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self.tmp.cleanup)
        self.store = BrainStore(Path(self.tmp.name))
        self.live = LiveInboxManager(self.store, reply_generator=None)

    def see(self, *rows: Dict[str, Any], talk: Any = None) -> None:
        self.live.ingest_snapshot({"open_chats": [talk] if talk else [], "sessions": list(rows)})

    def knows_her(self) -> None:
        self.see({**row("小满", "周五入职 有点紧张"), "face": self.HERS}, {**row("林知夏", "好呀"), "face": self.OTHERS}, talk=chat("小满", self.TALK, face=self.HERS))
        self.live.set_focus("小满")
        self.store.set_phone_relation("小满", "朋友")
        self.store.add_phone_notes("小满", [{"content": "周五入职"}])
        self.store.save_rapport("小满", {"step": 2})

    def people(self) -> List[str]:
        return [c["contact_name"] for c in self.live.get_inbox()["active_contacts"]]

    def test_everything_follows_the_new_remark(self) -> None:
        self.knows_her()
        self.see({**row("周小满（新公司）", "周五入职 有点紧张"), "face": self.HERS}, {**row("林知夏", "好呀"), "face": self.OTHERS})
        self.assertEqual(sorted(self.people()), ["周小满（新公司）", "林知夏"])
        box = self.live.get_inbox(preferred_contact="小满")  # 手机上还是老备注
        self.assertEqual((box["active_contact"], box["renamed"]), ("周小满（新公司）", {"小满": "周小满（新公司）"}))
        self.assertEqual([m["text"] for m in box["active_thread"]["messages"]], [m["text"] for m in self.TALK])
        now = "周小满（新公司）"
        self.assertEqual(len(self.store.list_recent_messages(now)), 3)
        self.assertEqual((self.store.get_phone_relation(now), self.store.list_phone_notes(now), self.store.get_rapport(now)), ("朋友", ["周五入职"], {"step": 2}))
        self.assertEqual(self.store.list_recent_messages("小满"), [])
        self.store.upsert_dossier({"person_id": "p1", "name": "小满", "facts": ["养了只猫"], "hard_constraints": []})  # App 又按老备注推了一次档案
        self.assertEqual(self.live._find_matching_dossier(now)["facts"], ["养了只猫"])
        again = LiveInboxManager(self.store, reply_generator=None)  # 重启也记得
        self.assertEqual(again.get_inbox(preferred_contact="小满")["active_contact"], now)

    def test_two_people_with_one_avatar_stay_two(self) -> None:
        self.knows_her()
        self.see({**row("小满", "周五入职 有点紧张"), "face": self.HERS}, {**row("小满的小号", "周五入职 有点紧张"), "face": self.HERS})
        self.see({**row("小满的小号", "周五入职 有点紧张"), "face": self.HERS})
        self.assertIn("小满", self.people())
        self.assertEqual(self.live.get_inbox()["renamed"], {})

    def test_same_avatar_alone_is_not_enough(self) -> None:
        self.knows_her()
        self.see({**row("陌生人", "在吗"), "face": self.HERS})
        self.assertEqual(self.live.get_inbox()["renamed"], {})
        self.see({**row("陌生人", "在吗"), "face": self.HERS}, talk=chat("陌生人", [*self.TALK[1:], {"role": "other", "text": "在吗"}], face=self.HERS))  # 点开一看，聊的是同一段
        self.assertEqual(self.live.get_inbox()["renamed"], {"小满": "陌生人"})
        self.assertEqual([m["text"] for m in self.live._threads["陌生人"]["messages"]], [*[m["text"] for m in self.TALK], "在吗"])
        self.assertEqual(len(self.store.list_recent_messages("陌生人")), 4)  # 没有存成两遍

    def test_everyday_words_prove_nothing(self) -> None:
        for name, face in (("小满", self.HERS), ("林知夏", "")):
            self.see({**row(name, "[图片]"), "face": face}, talk=chat(name, [{"role": "other", "text": "好的"}, {"role": "me", "text": "哈哈哈"}, {"role": "other", "text": "嗯嗯"}]))
        self.live._threads["小满"]["seen"] = self.live._threads["林知夏"]["seen"] = time.time() - 600
        self.see({**row("新同事", "[图片]"), "face": self.OTHERS}, talk=chat("新同事", [{"role": "other", "text": "好的"}, {"role": "me", "text": "哈哈哈"}, {"role": "other", "text": "嗯嗯"}]))
        self.assertEqual(self.live.get_inbox()["renamed"], {})

    def test_new_remark_and_new_avatar(self) -> None:
        long = [*self.TALK, {"role": "me", "text": "到了跟我说声"}, {"role": "other", "text": "行 第一个告诉你"}]
        self.see({**row("小满", "行 第一个告诉你"), "face": self.HERS}, talk=chat("小满", long, face=self.HERS))
        self.see({**row("冲呀小姑娘", "行 第一个告诉你"), "face": self.OTHERS}, talk=chat("冲呀小姑娘", long, face=self.OTHERS))
        self.assertEqual(self.live.get_inbox()["renamed"], {"小满": "冲呀小姑娘"})

    def test_one_misread_look_is_not_a_new_remark(self) -> None:
        self.knows_her()
        self.see({**row("小蒲", "周五入职 有点紧张"), "face": self.HERS})
        self.see({**row("小满", "周五入职 有点紧张"), "face": self.HERS})
        self.assertEqual(self.live.get_inbox()["renamed"], {})
        self.assertEqual(len(self.live._threads["小满"]["messages"]), 3)
        self.assertGreater(self.live.look_again_until, time.time() + 3)
        self.live._threads["小蒲"]["born"] = time.time()  # 又变成「小蒲」，三秒以后还是：真的改了
        self.see({**row("小蒲", "周五入职 有点紧张"), "face": self.HERS})
        self.live._threads["小蒲"]["born"] -= 4
        self.live._threads["小满"]["seen"] = self.live._threads["小蒲"]["born"] - 1
        self.see({**row("小蒲", "周五入职 有点紧张"), "face": self.HERS})
        self.assertEqual(self.live.get_inbox()["renamed"], {"小满": "小蒲"})

    def test_old_remark_given_to_someone_else(self) -> None:
        self.knows_her()
        self.see({**row("冲呀小姑娘", "周五入职 有点紧张"), "face": self.HERS})
        self.see({**row("冲呀小姑娘", "周五入职 有点紧张"), "face": self.HERS}, {**row("小满", "你好"), "face": self.OTHERS})  # 老备注给了别人
        self.assertCountEqual(self.people(), ["小满", "林知夏", "冲呀小姑娘"])
        self.assertEqual(self.live._threads["小满"]["messages"][-1]["text"], "你好")
        self.assertEqual(self.live.get_inbox(preferred_contact="小满")["active_contact"], "小满")
        self.assertEqual(self.live.get_inbox()["renamed"], {})  # 手机别把新的这位当成她
        self.live._threads["小满"]["born"] -= 90
        self.see({**row("小满", "你好"), "face": self.OTHERS})
        del self.live._threads["小满"]  # 很久没聊，掉出名单了
        self.assertEqual(self.live.get_inbox()["renamed"], {})

    def test_changed_back(self) -> None:
        self.knows_her()
        for name in ("冲呀小姑娘", "小满"):
            self.see({**row(name, "周五入职 有点紧张"), "face": self.HERS})
        self.assertEqual(sorted(self.people()), ["小满", "林知夏"])
        self.assertEqual(self.live.get_inbox()["renamed"], {"冲呀小姑娘": "小满"})
        self.assertEqual(len(self.store.list_recent_messages("小满")), 3)

    def test_whole_list_read_and_the_old_remark_is_gone(self) -> None:
        self.knows_her()
        self.live._threads["小满"]["seen"] -= 9000  # 电脑关了半天，回来只有新名字，还聊了新的
        rows = [{**row("冲呀小姑娘", "晚上吃啥"), "face": self.HERS}, {**row("林知夏", "好呀"), "face": self.OTHERS}]
        rows += [{**row(f"老同学{i}", "新年好"), "time_label": "24/2/1"} for i in range(5)]
        self.live.remember_people(rows, finished=False)
        self.assertEqual(self.live.get_inbox()["renamed"], {})
        self.live.remember_people(rows)
        self.assertEqual(self.live.get_inbox()["renamed"], {"小满": "冲呀小姑娘"})

    def test_one_long_remark_shown_at_different_lengths(self) -> None:
        full, shorter, other = "苏州园区健身房小周.123", "苏州园区健身房小周.", "苏州园区健身房"
        for name, lines in ((shorter, ["周四的课还在吗", "器械区修好了"]), (other, ["周四的课还在吗"])):
            self.store.append_chat_messages(name, [{"role": "other", "text": t} for t in lines])
        self.store.append_chat_messages("苏州园区", [{"role": "other", "text": "物业费该交了哦"}])  # 也是开头，但聊的是别的事
        self.store.upsert_contact_alias(shorter, full)
        self.live._threads[other] = {**self.live._new_thread(other, time.time(), ""), "born": 0.0, "messages": [{"role": UNKNOWN, "text": "周四的课还在吗"}]}
        rows = [{**row(full, "明天见"), "face": self.HERS}, *({**row(f"老同学{i}", "新年好"), "time_label": "24/2/1"} for i in range(5))]
        self.live.remember_people(rows)
        self.assertCountEqual([m["text"] for m in self.store.list_recent_messages(full)], ["周四的课还在吗", "器械区修好了"])  # 聚到一起，同一句不存两遍
        self.assertCountEqual(self.store.list_contact_names(), [full, "苏州园区"])
        self.assertNotIn(other, self.live._threads)
        short, when = "苏州园区健身", time.time() - 7200  # 最后一句谁都会发，但同一分钟、同一句
        self.live._threads[short] = {**self.live._new_thread(short, when, ""), "born": 0.0, "latest_preview": "[动画表情]", "messages": [{"role": UNKNOWN, "text": "[动画表情]"}]}
        self.live._threads["搬走的人"] = {**self.live._new_thread("搬走的人", when, ""), "born": 0.0, "latest_preview": "[动画表情]"}
        import datetime as dt
        self.store.append_chat_messages(full, [{"role": "other", "text": "[动画表情]", "created_at": dt.datetime.fromtimestamp(when + 20, dt.timezone.utc).isoformat()}])
        self.assertIn("搬走的人", self.people())
        self.live.remember_people(rows)
        self.assertNotIn(short, self.live._threads)
        self.assertIn("搬走的人", self.live._threads)  # 名字对不上，不并；但微信列表里没有 TA 了，手机上也不摆
        self.assertNotIn("搬走的人", self.people())

    @unittest.skipIf(np is None, "没有 numpy / Pillow")
    def test_avatar_is_recognised_wherever_it_moves(self) -> None:
        def faces(order: List[int], k: float = 1.0, dark: bool = False, badge: bool = False) -> Dict[int, str]:
            people = [dict(name="周小满", preview="在吗", time="09:25", face=f, **({"badge": 3} if badge else {})) for f in order]
            shot = np.asarray(FakeWeChat(people, "谁", [], k=k, dark=dark).im).astype("int32")
            return dict(zip(order, (r["face"] for r in window_eyes.find_rows(shot, window_eyes.Layout(shot)))))

        first = faces([0, 1, 2, 7, 13])
        for other in (faces([13, 7, 2, 1, 0], badge=True), faces([2, 0, 13, 1, 7], k=1.25), faces([7, 1, 0, 13, 2], k=1.5, dark=True)):
            for a, fa in first.items():
                for b, fb in other.items():
                    self.assertEqual(window_eyes.face_gap(fa, fb) <= window_eyes.SAME_FACE, a == b, (a, b, window_eyes.face_gap(fa, fb)))


class AboutMeTests(unittest.TestCase):
    """TA 问你叫什么、做什么的：填过就照实说，没填过也不装傻。"""

    def test_profile_from_the_app_reaches_the_prompt(self) -> None:
        from server.reply_engine import FastReplyEngine, about_me

        self.assertEqual(about_me({"nickname": "陈默", "occupation": "产品经理", "city": " ", "lately": "在学露营"}), "叫陈默；工作：产品经理；最近：在学露营")
        self.assertEqual((about_me(None), about_me({}), about_me({"summary": "爱打球"})), ("", "", "爱打球"))
        with tempfile.TemporaryDirectory() as d:
            store, seen = BrainStore(Path(d)), []

            def fake(system: str, user: str, *_a: Any, **_k: Any) -> Dict[str, Any]:
                seen.append(system + "\n" + user)
                return {"replies": [{"text": "我叫陈默，你呢"}, {"text": "陈默，耳东陈"}, {"text": "叫我陈默就行"}]}

            engine = FastReplyEngine(store, lambda *_: None, llm_json_fn=fake, fast_model="m")
            engine.generate("测试甲", [{"role": "other", "text": "你叫什么呀"}])
            self.assertNotIn("关于你自己", seen[-1])
            self.assertIn("再给一条开头让他自己接着打", seen[-1])
            store.set_meta("self_profile", {"nickname": "陈默"})
            engine.generate("测试甲", [{"role": "other", "text": "你叫什么呀"}])
            self.assertIn("关于你自己（TA 问到就照实说，没问别硬塞）：叫陈默", seen[-1])


class PictureReaderTests(unittest.TestCase):
    def test_what_it_is(self) -> None:
        self.assertEqual(picture_reader.parse_what("照片\n砂锅里盛着红烧肉。"), ("照片", "砂锅里盛着红烧肉"))
        self.assertEqual(picture_reader.parse_what("表情包：一只熊猫捂脸，很无语"), ("表情包", "一只熊猫捂脸，很无语"))
        self.assertEqual(picture_reader.parse_what(""), ("", ""))

    def test_only_lines_read_twice_the_same_count(self) -> None:
        a = picture_reader.parse_chat("左：（狗头表情包）\n右：还疼吗\n左：好多了\n左：你今天去哪玩\n左：你今天去哪玩\n09:12")
        self.assertEqual(a, [("右", "还疼吗"), ("左", "好多了"), ("左", "你今天去哪玩")])
        b = picture_reader.parse_chat("右：还痛吗啊\n左：好多了\n左：你今天去那玩")
        self.assertEqual(picture_reader.agreed(a, b), [("左", "好多了"), ("左", "你今天去哪玩")])
        self.assertEqual(picture_reader.chat_note([("右", "去了"), ("左", "几点回"), ("左", "别太晚")]), "TA自己说：去了；那个人说：几点回；别太晚")

    @unittest.skipIf(np is None, "没有 numpy / Pillow")
    def test_each_picture_is_read_once(self) -> None:
        asked: List[str] = []

        def ask(png: bytes, prompt: str, _tokens: int) -> str:
            asked.append(prompt)
            return "聊天截图\n两个人在聊天" if prompt == picture_reader.ASK_WHAT else "右：去了\n左：周末还来不来"

        reader = picture_reader.PictureReader(ask=ask)
        note = reader.describe(chat_picture())
        self.assertEqual(note, "[聊天截图] TA自己说：去了；那个人说：周末还来不来")
        self.assertEqual(reader.describe(chat_picture()), note)
        self.assertEqual(len(asked), 3)
        self.assertEqual(picture_reader.PictureReader(ask=lambda *_: None).describe(chat_picture()), "")

    def test_no_model_means_not_ready(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            self.assertFalse(picture_reader.PictureReader(home=Path(d)).ready())


class WhoSaidItTests(unittest.TestCase):
    """自己发出去的话，绝不能变成「TA 说的」再给你出一份回复。"""

    def setUp(self) -> None:
        self._dir = tempfile.TemporaryDirectory()
        self.addCleanup(self._dir.cleanup)
        self.store = BrainStore(Path(self._dir.name))
        self.asked: List[Dict[str, Any]] = []

        def reply(req: Dict[str, Any]) -> Dict[str, Any]:
            self.asked.append(req)
            return {"ok": True, "reply_cards": [{"id": "1", "tag": "接", "text": "那今晚还喝不喝"}], "replies": ["那今晚还喝不喝"]}

        self.inbox = LiveInboxManager(self.store, reply_generator=reply)
        self.inbox._user_focused_contacts.add("测试甲")

    def see(self, *rows: Dict[str, Any], **more: Any) -> None:
        self.inbox.ingest_snapshot({"sessions": list(rows), "sync_generate_replies": True, **more})

    def last(self, name: str = "测试甲") -> Dict[str, Any]:
        return self.inbox._threads[name]["messages"][-1]

    def test_another_keyboard_never_turns_my_words_into_theirs(self) -> None:
        self.see(row("测试甲", "周末去爬山吗", 1))
        self.assertEqual(len(self.asked), 1)
        self.see(row("测试甲", "行啊 几点出发"))  # 手机上用别的输入法回的，没人来报
        self.assertEqual(self.last()["role"], UNKNOWN)
        time.sleep(0.01)
        self.inbox.SETTLE_SECONDS = 0.0
        self.inbox.ingest_snapshot({"frame_unchanged": True})
        self.assertEqual(self.last()["role"], UNKNOWN)
        self.assertEqual(len(self.asked), 1)  # 没有为自己的话再出一份回复
        self.assertEqual([m["text"] for m in self.store.list_recent_messages("测试甲")], ["周末去爬山吗"])
        got = self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]
        self.assertEqual([m["text"] for m in got["messages"]], ["周末去爬山吗"])
        # 电脑上点开一看，右边的气泡：确实是我说的，补记进历史
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": "周末去爬山吗"}, {"role": "me", "text": "行啊 几点出发"}]))
        self.assertEqual(self.last()["role"], "me")
        self.assertEqual([m["role"] for m in self.store.list_recent_messages("测试甲")], ["other", "me"])
        self.assertEqual(len(self.asked), 1)

    def test_reported_by_my_keyboard_is_mine(self) -> None:
        self.see(row("测试甲", "周末去爬山吗", 1))
        self.see(row("测试甲", "行啊 几点出发"))
        self.inbox.mark_answered("测试甲", revision=self.inbox._threads["测试甲"]["revision"])
        self.assertEqual(self.last()["role"], "me")
        self.assertEqual([m["role"] for m in self.store.list_recent_messages("测试甲")], ["other", "me"])

    def test_keyboard_is_open_and_says_nothing_so_it_is_theirs(self) -> None:
        self.see(row("测试甲", "周末去爬山吗", 1))
        self.inbox.get_inbox(preferred_contact="测试甲")  # 键盘正停在 TA 的聊天里
        self.see(row("测试甲", "你怎么不说话"))
        self.assertEqual(self.last()["role"], UNKNOWN)
        self.inbox.SETTLE_SECONDS = 0.0
        self.inbox.ingest_snapshot({"frame_unchanged": True})
        self.assertEqual(self.last()["role"], "other")
        for _ in range(100):
            if len(self.asked) == 2:
                break
            time.sleep(0.02)
        self.assertEqual(len(self.asked), 2)
        # 表情、图片不经过键盘，没人作证：还是说不准
        self.see(row("测试甲", "[动画表情]"))
        self.inbox.ingest_snapshot({"frame_unchanged": True})
        self.assertEqual(self.last()["role"], UNKNOWN)

    def test_old_words_are_not_pinned_on_them_when_the_keyboard_opens(self) -> None:
        self.see(row("测试甲", "晚安"))  # 昨晚谁说的不知道；键盘是后来才打开的
        self.inbox.SETTLE_SECONDS = 0.0
        time.sleep(0.02)
        self.inbox.get_inbox(preferred_contact="测试甲")
        self.inbox.ingest_snapshot({"frame_unchanged": True})
        self.assertEqual(self.last()["role"], UNKNOWN)
        self.assertEqual(self.asked, [])

    def test_badge_may_show_up_one_frame_late(self) -> None:
        self.see(row("测试甲", "下班没"))
        self.assertEqual(self.last()["role"], UNKNOWN)
        self.see(row("测试甲", "下班没", 1))
        self.assertEqual(self.last()["role"], "other")
        self.assertEqual(len(self.asked), 1)
        self.assertEqual([m["text"] for m in self.store.list_recent_messages("测试甲")], ["下班没"])

    def test_only_the_last_of_several_is_visible_in_the_list(self) -> None:
        self.see(row("测试甲", "在吗", 1))
        self.see(row("测试甲", "你说呢", 4))
        self.assertEqual([m["text"] for m in self.asked[-1]["messages"]], ["在吗", "（前面还有 2 条没看到）", "你说呢"])
        self.assertIn("连发", self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]["hint"])
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": t} for t in ("在吗", "周末有空没", "想去爬山", "你说呢")]))
        self.assertEqual(self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]["hint"], "")

    def test_unread_is_always_theirs(self) -> None:
        self.inbox._expect_mine["测试甲"] = ("好的", time.time())
        self.see(row("测试甲", "好的", 1))
        self.assertEqual(self.last()["role"], "other")

    def test_asking_by_hand_means_they_spoke_last(self) -> None:
        self.see(row("测试甲", "在忙吗"))
        self.assertEqual(self.asked, [])
        self.inbox.set_focus("测试甲", wait_for_replies=True)
        self.assertEqual(self.asked[-1]["messages"][-1]["role"], "other")

    def test_clipped_preview_and_full_text_are_one_message(self) -> None:
        self.see(row("测试甲", "今天真的累死了我跟你说我们老板…", 1))
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": "今天真的累死了我跟你说我们老板开会开到九点"}]))
        self.assertEqual([m["text"] for m in self.inbox._threads["测试甲"]["messages"]], ["今天真的累死了我跟你说我们老板开会开到九点"])

    def test_only_real_people_are_listed(self) -> None:
        self.see(row("测试甲", "在吗", 1), row("开黑小分队", "阿杰: 来", 9, "group"), row("服务号", "新消息", 2, "service"), row("测试乙", "好的"))
        got = self.inbox.get_inbox()
        self.assertEqual([c["contact_name"] for c in got["active_contacts"]], ["测试甲", "测试乙"])
        self.assertEqual(self.inbox._threads["开黑小分队"]["messages"], [])
        before = self.inbox._revision
        self.see(row("测试甲", "在吗", 1), row("开黑小分队", "阿强: 我来", 10, "group"), row("服务号", "又一条", 3, "service"), row("测试乙", "好的"))
        self.assertEqual(self.inbox._revision, before)  # 群里有人说话，不吵醒手机

    def test_old_dirty_names_go_back_to_the_real_one(self) -> None:
        old = LiveInboxManager(self.store)
        for name in ("3测试甲", "测试乙..：", "[120条] 店长:满减", "测试丙"):
            old._threads[name] = old._new_thread(name, time.time(), "", "person")
        old._user_focused_contacts.update({"3测试甲", "测试丙"})
        self.store.append_chat_messages("3测试甲", [{"role": "other", "text": "上次说的那家店"}])
        old.ingest_snapshot({"sessions": [row("测试甲", "在吗", 1), row("测试乙", "好的")]})
        self.assertEqual(sorted(old._threads), ["测试丙", "测试乙", "测试甲"])
        self.assertIn("测试甲", old._user_focused_contacts)
        # 名单里早就没有、只在历史里的脏名字也并回来
        self.store.append_chat_messages("7测试丁", [{"role": "other", "text": "我到了"}])
        old.ingest_snapshot({"sessions": [row("测试甲", "在吗", 1), row("测试丁", "你在哪", 1)]})
        self.assertEqual([m["text"] for m in self.store.list_recent_messages("测试丁")], ["我到了", "你在哪"])
        self.assertEqual([m["text"] for m in self.store.list_recent_messages("测试甲")], ["上次说的那家店", "在吗"])

    def test_noisy_groups_never_push_out_the_people_you_follow(self) -> None:
        small = LiveInboxManager(self.store, max_contacts=3)
        small._user_focused_contacts.add("测试甲")
        small.ingest_snapshot({"sessions": [row("测试甲", "在吗", 1)]})
        for i in range(5):
            small.ingest_snapshot({"sessions": [row(f"群{i}号", "来", 9, "group"), row(f"路人{i}", "您好", 1)]})
        self.assertIn("测试甲", small._threads)
        self.assertEqual(len(small._threads), 3)

    @unittest.skipIf(np is None, "没有 numpy / Pillow")
    def test_picture_is_read_before_answering(self) -> None:
        self.inbox.pictures = picture_reader.PictureReader(ask=lambda _png, prompt, _n: "聊天截图\n聊天" if prompt == picture_reader.ASK_WHAT else "左：你今天去哪玩\n左：不会晚上又喝吧")
        self.inbox.get_picture = get_picture
        key = keep_picture(chat_picture())
        talk = [{"role": "me", "text": "起了没"}, {"role": "other", "text": "[图片]", "kind": "image", "image": key}, {"role": "other", "text": "了解我"}]
        self.see(open_chat=chat("测试甲", talk))
        sent = self.asked[-1]["messages"]
        self.assertEqual([m["text"] for m in sent], ["起了没", "[聊天截图] 那个人说：你今天去哪玩；不会晚上又喝吧", "了解我"])
        self.assertIn("不会晚上又喝吧", self.store.list_recent_messages("测试甲")[1]["text"])
        # 同一屏再看一遍：不是新消息，也不再出一次
        self.see(open_chat=chat("测试甲", talk))
        self.assertEqual(len(self.asked), 1)
        self.assertEqual(self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]["messages"][1]["text"], sent[1]["text"])

    def test_picture_we_cannot_see_is_said_plainly(self) -> None:
        self.see(row("测试甲", "[图片]", 1))
        self.assertIn("点开", self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]["hint"])

    def test_voice_alone_is_not_guessed(self) -> None:
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": "[语音 7 秒]"}]))
        self.assertEqual(self.asked, [])
        self.assertIn("听不到", self.inbox.get_inbox(preferred_contact="测试甲")["active_thread"]["hint"])
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": "[语音 7 秒]"}, {"role": "other", "text": "你听到没"}]))
        self.assertEqual(len(self.asked), 1)

    def test_waits_until_they_finish(self) -> None:
        self.inbox.QUIET_SECONDS = 0.25
        said = [{"role": "other", "text": "我跟你说"}]
        self.inbox.ingest_snapshot({"open_chat": chat("测试甲", said)})
        for text in ("今天我们老板", "居然请客了"):
            time.sleep(0.05)
            said.append({"role": "other", "text": text})
            self.inbox.ingest_snapshot({"open_chat": chat("测试甲", list(said))})
        time.sleep(0.8)
        # 第一句马上想；后面两句只在停下来以后想一次，三句都看得到
        self.assertLessEqual(len(self.asked), 2)
        self.assertEqual([m["text"] for m in self.asked[-1]["messages"]], ["我跟你说", "今天我们老板", "居然请客了"])

    def test_nobody_looking_is_not_worth_asking_again(self) -> None:
        talk = [{"role": "other", "text": "在吗"}]
        self.see(open_chat=chat("测试甲", talk))  # 你不在，也先替你写好一份
        self.assertEqual(len(self.asked), 1)
        self.inbox._began -= 600
        self.inbox._threads["测试甲"]["replies_generated_at"] = (_dt.datetime.now(_dt.timezone.utc) - _dt.timedelta(minutes=5)).isoformat()
        for text in ("你人呢", "算了你先忙", "晚点说"):
            talk.append({"role": "other", "text": text})
            self.see(open_chat=chat("测试甲", list(talk)))
        self.assertEqual(len(self.asked), 1)  # 那份还没人看过，就不一句一句重写
        box = self.inbox.get_inbox()
        self.assertEqual(box["active_thread"]["reply_state"], "generating")  # 你一来就补
        self.assertNotIn("owed", box["active_thread"])
        for _ in range(100):
            if len(self.asked) == 2 and self.inbox.get_inbox()["active_thread"]["reply_state"] == "ready":
                break
            time.sleep(0.02)
        self.assertEqual([m["text"] for m in self.asked[-1]["messages"]], ["在吗", "你人呢", "算了你先忙", "晚点说"])
        self.assertEqual(len(self.asked), 2)
        talk.append({"role": "other", "text": "对了"})
        self.see(open_chat=chat("测试甲", talk))  # 你就在手机前：照常马上写
        self.assertEqual(len(self.asked), 3)

    def test_switching_person_does_not_wait_for_the_second_look(self) -> None:
        self.see(row("测试乙", "在吗", 1))
        cards = [{"id": str(i), "tag": "接", "text": t} for i, t in enumerate(("在", "咋啦", "刚忙完"))]

        def slow(req: Dict[str, Any]) -> Dict[str, Any]:
            req["on_first_card"]({"ok": True, "reply_cards": cards})  # 三句先摆出来，后面还要再挑一遍
            time.sleep(1.5)
            return {"ok": True, "reply_cards": cards[::-1]}

        self.inbox.reply_generator = slow
        began = time.monotonic()
        got = self.inbox.set_focus("测试乙", wait_for_replies=True)["active_thread"]
        self.assertLess(time.monotonic() - began, 1.0)
        self.assertEqual((got["replies"], got["reply_state"]), (["在", "咋啦", "刚忙完"], "generating"))
        for _ in range(60):
            if self.inbox.get_inbox()["active_thread"]["reply_state"] == "ready":
                break
            time.sleep(0.05)
        self.assertEqual(self.inbox.get_inbox()["active_thread"]["replies"][0], "刚忙完")  # 挑好了自己换上

    def test_a_moving_sticker_is_one_message(self) -> None:
        sticker = lambda key: {"role": "other", "text": "[图片]", "kind": "image", "image": key}
        talk = [{"role": "me", "text": "到家没"}, {"role": "other", "text": "到了"}]
        for key in ("0123456789abcdef-15x15", "fedcba9876543210-15x15", "00ff00ff12345678-14x15"):
            self.see(open_chat=chat("测试甲", [*talk, sticker(key)]))  # 每看一眼，动图都停在不同的一帧
        self.assertEqual(len(self.inbox._threads["测试甲"]["messages"]), 3)
        self.assertEqual(len(self.asked), 1)
        self.see(open_chat=chat("测试甲", [*talk, sticker("1111222233334444-15x14"), {"role": "other", "text": "你看它"}]))
        self.assertEqual([m["text"] for m in self.inbox._threads["测试甲"]["messages"]], ["到家没", "到了", "[图片]", "你看它"])
        # 真的又发了一张：接在后面，不会被当成同一张
        self.see(open_chat=chat("测试甲", [{"role": "other", "text": "你看它"}, sticker("9999000011112222-22x16")]))
        self.assertEqual(len(self.inbox._threads["测试甲"]["messages"]), 5)

    def test_two_pictures_in_a_row_are_two(self) -> None:
        a = {"role": "other", "text": "[图片]", "kind": "image", "image": "00ff00ff00ff00ff-14x31"}
        b = dict(a, image="123456789abcdef0-20x15")
        got, added = merge_incremental_messages([a], [a, b])
        self.assertEqual((len(got), added), (2, 1))
        self.assertEqual(self.store.append_chat_messages("测试甲", got), 2)


if __name__ == "__main__":
    unittest.main()
