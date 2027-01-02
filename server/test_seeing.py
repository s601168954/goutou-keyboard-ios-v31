"""看窗口、看图、谁说的、连着发：全用虚构的人和聊天。

画窗口要 numpy 和 Pillow，没有就跳过；认字的几条要 RapidOCR，只在装了它的电脑上跑。
"""

from __future__ import annotations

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
