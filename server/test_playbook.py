"""恋爱框架：该用哪一招、照着谁学。全是虚构的聊天，不联网、不问模型。"""

from __future__ import annotations

import json
import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import Any, Dict, List

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from server import judge, voice
from server.embed import Embedder
from server.goutou_brain_server import BrainStore, violates_hard_constraints
from server.live_inbox import LiveInboxManager
from server.playbook import MOVES, STAGES, Playbook, allowed, group_of, how_it_landed, pick_moves, taste, user_line, what_they_like
from server.remember import Memory
from server.reply_engine import FastReplyEngine

BOOK = Playbook()  # 只按字面找，哪台机器上都能跑
GOOD = Playbook(Path(__file__).resolve().parent / "good_lines.jsonl")  # 它自己写过的满分句


class LessonTests(unittest.TestCase):
    def test_every_lesson_is_usable(self) -> None:
        self.assertGreater(len(BOOK.lessons), 1400)
        for x in BOOK.lessons:
            self.assertEqual(len(x["best"]), 5, x["lines"])
            self.assertTrue(x["want"] and x["rel"] in (*STAGES, "朋友", "同事", "家人"), x["lines"])
            self.assertTrue(all(m in MOVES and t.strip() for t, m in x["best"]), x["best"])
            self.assertTrue(x["lines"][-1].startswith(("对方: ", "（")), x["lines"])

    def test_friends_family_and_work_never_get_flirting(self) -> None:
        for x in BOOK.lessons:
            if x["rel"] in ("朋友", "同事", "家人", "刚认识"):
                self.assertNotIn("偏心一句", [m for _, m in x["best"]], x["lines"])

    def test_lessons_are_not_the_exam(self) -> None:
        folder = Path(__file__).resolve().parent / "evals"
        papers = [m["text"] for c in json.loads((folder / "eval_cases.json").read_text(encoding="utf-8")) for m in c["messages"]]
        for name in ("dev_voice.json", "check_voice.json"):
            papers += [m[1] for c in json.loads((folder / name).read_text(encoding="utf-8")) for m in c["messages"] if m[0] != "gap"]
        runs = {p[i : i + 8] for p in map(voice._plain, papers) for i in range(len(p) - 7)}
        self.assertGreater(len(GOOD.lessons), 150)
        for x in [*BOOK.lessons, *GOOD.lessons]:
            for text in [*x["lines"], *(t for t, _ in x["best"])]:
                flat = voice._plain(text.split(": ", 1)[-1])
                self.assertFalse(any(flat[i : i + 8] in runs for i in range(len(flat) - 7)), text)


class CoachTests(unittest.TestCase):
    def moves(self, rel: str, *lines: str, **more: Any) -> List[str]:
        return BOOK.coach(rel, list(lines), **more)["moves"]

    def test_learns_only_from_the_same_kind_of_people(self) -> None:
        talk = ["对方: 方案看了没", "我: 在看", "对方: 好的 晚上能给我吗"]
        self.assertTrue(all(x["rel"] == "同事" for x in BOOK.nearest("同事", talk)))
        self.assertTrue(all(x["rel"] not in ("走近了", "暧昧", "恋爱") for x in BOOK.nearest("", talk)))  # 还不知道是谁：不跟撩的学
        self.assertTrue(all(x["rel"] in ("暧昧", "走近了", "恋爱", "聊得来") for x in BOOK.nearest("暧昧", talk)))
        self.assertEqual([group_of(r) for r in ("女朋友", "老板", "普通熟人", "有意思", "哥们")], ["恋爱", "同事", "", "暧昧", "朋友"])

    def test_answers_first_when_asked(self) -> None:
        self.assertEqual(self.moves("聊得来", "我: 刚下班", "对方: 你周六有安排没")[0], "答她的问题")
        self.assertNotIn("答她的问题", self.moves("聊得来", "我: 刚下班", "对方: 好累"))

    def test_lets_them_go(self) -> None:
        self.assertIn(self.moves("暧昧", "我: 还不睡", "对方: 我先睡了 晚安")[0], ("痛快收尾", "留个扣子"))

    def test_no_jokes_when_they_are_down(self) -> None:
        got = self.moves("走近了", "我: 今天咋样", "对方: 被领导骂了 好委屈")
        self.assertEqual(got[0], "接住心情")
        self.assertNotIn("逗一句", got)

    def test_brings_up_what_is_due(self) -> None:
        talk = ("我: 在忙啥", "对方: 刚到家")
        self.assertNotIn("回收前面的事", self.moves("聊得来", *talk))  # 前面什么都没说过，不硬回收
        self.assertEqual(self.moves("聊得来", *talk, due=True)[0], "回收前面的事")

    def test_stops_asking_question_after_question(self) -> None:
        near = [{"best": [["啥", "接细节"]] * 5}] * 8
        self.assertEqual(pick_moves(near, "聊得来", "还行", mine=["吃了吗", "吃的啥"])[0], "接细节")
        self.assertIn("说自己的事", pick_moves(near, "聊得来", "还行", mine=["吃了吗", "吃的啥"]))

    def test_special_treatment_only_when_close(self) -> None:
        self.assertEqual([allowed("偏心一句", r, "在干嘛", True) for r in ("刚认识", "朋友", "", "走近了", "暧昧")], [False, False, False, True, True])


    def test_works_by_words_until_the_vectors_are_ready(self) -> None:
        book = Playbook(embed=lambda texts: self.fail("还没算好就别去算"))
        self.assertEqual(len(book.nearest("聊得来", ["对方: 刚到家 好累"])), 8)
        broken = Playbook(embed=lambda texts: None)
        broken.warm()
        self.assertEqual(len(broken.nearest("聊得来", ["对方: 刚到家 好累"])), 8)


class EngineTests(unittest.TestCase):
    def ask(self, playbook: Any, *talk: str, **more: Any) -> Dict[str, Any]:
        got: List[Any] = []

        def model(system: str, user: str, *_: Any) -> Dict[str, Any]:
            got.append((system, user))
            return {"analysis": "想歇了", "replies": [{"tag": "痛快收尾", "text": "快去睡"}, {"tag": "接住心情", "text": "今天够呛"}, {"tag": "留个扣子", "text": "明天接着说"}]}

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            engine = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, llm_json_fn=model, fast_model="m", playbook=playbook)
            messages = [{"role": "me" if t.startswith("我: ") else "other", "text": t.split(": ", 1)[1]} for t in talk]
            out = engine.generate("测试甲", messages, dossier={"relationship": "走近了", "facts": [], "hard_constraints": []}, **more)
        return {"system": got[0][0], "user": got[0][1], "cards": out["reply_cards"]}

    def test_shows_the_model_the_closest_lessons(self) -> None:
        got = self.ask(BOOK, "我: 还在公交上吗", "对方: 刚到家 好累")
        self.assertIn("会聊天的人这时候多半这么接：接住心情", got["user"])
        self.assertIn("要的是：轮流说点真的", got["system"])
        self.assertLess(len(got["system"].shots), 12)
        self.assertEqual(json.loads(got["system"].shots[-1][1])["replies"][0]["tag"], BOOK.nearest("走近了", ["我: 还在公交上吗", "对方: 刚到家 好累"])[0]["best"][0][1])
        self.assertEqual([c["tag"] for c in got["cards"]], ["痛快收尾", "接住心情", "留个扣子"])  # 手机面板上会显示用的是哪一招

    def test_a_little_more_room_when_it_is_specific(self) -> None:
        line = "音乐都关了还听脚步 换我也得心里发毛"
        self.assertGreaterEqual(voice.smell(line, "楼上又有脚步声", "dating")[0], voice.TOO_AI)
        self.assertLess(voice.smell(line, "楼上又有脚步声", "dating", roomy=True)[0], voice.TOO_AI)
        self.assertGreaterEqual(voice.smell("别太在意 一切都会好起来的", "", "dating", roomy=True)[0], voice.TOO_AI)  # 套话照拦

    def test_without_lessons_nothing_changes(self) -> None:
        plain = self.ask(None, "对方: 刚到家 好累")
        self.assertEqual(plain["system"].shots, voice.shot_turns("fresh"))
        self.assertIn(voice.TAIL_SOCIAL, plain["user"])
        self.assertEqual(self.ask(BOOK, "对方: 刚到家 好累", draft="辛苦啦")["system"].shots, plain["system"].shots)  # 润色草稿不用教
        self.assertEqual(self.ask(Playbook(Path("没有这个文件")), "对方: 刚到家 好累")["system"].shots, plain["system"].shots)


class TasteTests(unittest.TestCase):
    """越用越懂 TA：管用的招往前，碰过壁的往后。"""

    def test_reads_how_it_landed(self) -> None:
        def after(*rows: Any) -> List[Dict[str, Any]]:
            return [{"role": r, "text": t, "at": 1000.0 + s} for s, r, t in rows]

        warm = how_it_landed(1000, after((40, "other", "哈哈哈哈你怎么知道"), (50, "other", "那你呢"), (300, "me", "我也是")), 6, 2000)
        cold = how_it_landed(1000, after((9000, "other", "嗯"), (9100, "me", "早点睡")), 6, 10000)
        self.assertGreater(warm, 0.8)
        self.assertLess(cold, -0.5)
        self.assertIsNone(how_it_landed(1000, after((40, "other", "哈哈")), 6, 1100))  # TA 可能还在说
        self.assertIsNone(how_it_landed(1000, [], 6, 5000))  # 才过一个多小时，还不算冷场
        self.assertEqual(how_it_landed(1000, [], 6, 1000 + 13 * 3600), -0.6)

    def test_a_few_tries_do_not_decide_much(self) -> None:
        rows = [{"move": "逗一句", "reward": 1.0}] + [{"move": "接细节", "reward": 0.8}] * 8 + [{"move": "小打算", "reward": None}]
        got = taste(rows)
        self.assertLess(got["逗一句"][0], got["接细节"][0])
        self.assertNotIn("小打算", got)
        self.assertEqual(what_they_like(got), "TA 爱跟你细说")
        self.assertEqual(what_they_like(taste(rows[:1])), "")

    def test_what_works_moves_up(self) -> None:
        near = [{"best": [["a", "接细节"], ["b", "逗一句"], ["c", "说自己的事"]]}] * 6
        self.assertEqual(pick_moves(near, "聊得来", "还行")[0], "接细节")
        self.assertEqual(pick_moves(near, "聊得来", "还行", tastes={"逗一句": (0.6, 9), "接细节": (-0.4, 7)})[0], "逗一句")
        self.assertNotIn("偏心一句", pick_moves(near, "聊得来", "还行", tastes={"偏心一句": (0.9, 9)}))  # 不该用的招，再管用也不用

    def test_changes_the_trick_and_leads_to_the_next_step(self) -> None:
        near = [{"best": [["a", "逗一句"], ["b", "接细节"], ["c", "小打算"]]}] * 6
        self.assertEqual(pick_moves(near, "聊得来", "还行", just_used=["逗一句", "接细节"])[0], "逗一句")
        self.assertNotEqual(pick_moves(near, "聊得来", "还行", just_used=["逗一句", "逗一句"])[0], "逗一句")
        self.assertIn("往「约 TA 去旧书市集」带", user_line({"moves": ["接细节", "小打算"], "next_step": "约 TA 去旧书市集"}))
        self.assertNotIn("旧书市集", user_line({"moves": ["接住心情"], "next_step": "约 TA 去旧书市集"}))  # TA 正难受，不提约

    def test_from_sending_to_learning(self) -> None:
        import datetime as dt

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            store = BrainStore(Path(tmp))
            live = LiveInboxManager(store, reply_generator=None)
            live.ingest_snapshot({"open_chats": [{"contact_name": "周小满", "raw_contact_name": "周小满", "kind": "person", "kind_sure": True, "messages": [{"role": "other", "text": "今天把盐当糖放了"}]}]})
            live._threads["周小满"]["reply_options"] = [{"tag": "逗一句", "text": "那锅最后谁吃的"}, {"tag": "接细节", "text": "放了多少啊"}]
            live.mark_answered("周小满", sent_text="那锅最后谁吃的呀")
            live.mark_answered("周小满", sent_text="我自己打的一句话")  # 自己打的不记
            self.assertEqual([r["move"] for r in store.list_moves("周小满")], ["逗一句"])
            sent = dt.datetime.now(dt.timezone.utc) - dt.timedelta(minutes=30)
            with store._lock, store._connect() as conn:
                conn.execute("UPDATE move_log SET sent_at = ?", (sent.isoformat(),))
                conn.execute("UPDATE chat_messages SET created_at = ?", ((sent - dt.timedelta(minutes=1)).isoformat(),))
            store.append_chat_messages("周小满", [{"role": "other", "text": t, "created_at": (sent + dt.timedelta(seconds=s)).isoformat()} for s, t in ((30, "哈哈哈哈我室友"), (40, "她吃了一口就跑了"))])
            engine = FastReplyEngine(store, violates_hard_constraints, llm_json_fn=lambda *_: None, fast_model="m", playbook=BOOK)
            self.assertGreater(engine.tastes("周小满")["逗一句"][0], 0.1)
            self.assertIsNotNone(store.list_moves("周小满")[0]["reward"])
            store.rename_contact("周小满", "小满")  # 改了备注也跟着走；删掉 TA 就一起删
            self.assertEqual(len(store.list_moves("小满")), 1)
            store.forget_contact("小满")
            self.assertEqual(store.list_moves("小满"), [])


class VoteTests(unittest.TestCase):
    """写好几份，再换到 TA 的位置挑一遍。"""

    DRAFTS = [["好呀", "几点", "看情况", "行"], ["我来接你", "那就周六", "你定", "都行"]]

    def run_it(self, marks: Any, model: str = "m#max", live: bool = True, **more: Any) -> Dict[str, Any]:
        self.asked: List[Any] = []
        self.shown: List[List[str]] = []

        def llm(system: str, user: str, which: str, temp: float, many: int, timeout: float = 0.0, **_k: Any) -> Any:
            if system == judge.RULES:
                texts = [x.split(". ", 1)[1] for x in user.split("A 可能回的话：\n")[1].split("\n")]
                self.asked.append(("挑", texts, user))
                return ({"want": "想去", "s": [[marks.get(t, 2), 5, marks.get(t, 2)] for t in texts]} if isinstance(marks, dict) else marks, "", "")
            longer = len(getattr(system, "shots", ())) > len(voice.shot_turns("dating"))
            self.asked.append(("写", which, longer))
            return ({"analysis": "想去", "replies": [{"tag": "接", "text": t} for t in self.DRAFTS[longer]]}, "", "")

        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            engine = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, llm_detailed_fn=llm, fast_model=model)
            engine.good_lines = GOOD
            talk = [{"role": "me", "text": "周六去爬山？"}, {"role": "other", "text": "周六去爬山吗 我有空"}]
            return engine.generate("周小满", talk, dossier={"relationship": "暧昧", "facts": ["怕冷"], "hard_constraints": []}, on_first_card=(lambda e: self.shown.append([c["text"] for c in e["reply_cards"]])) if live else None, **more)

    def kinds(self) -> List[str]:
        return [a[0] for a in self.asked]

    def test_the_best_line_wins(self) -> None:
        out = self.run_it({"我来接你": 5, "那就周六": 4})
        self.assertEqual([c["text"] for c in out["reply_cards"]][:2], ["我来接你", "那就周六"])
        self.assertEqual(sorted(a[1:] for a in self.asked if a[0] == "写"), [("m#low", False), ("m#low", True), ("m#max", False), ("m#max", True)])
        self.assertEqual(self.kinds().count("挑"), 3)  # 同时投三票，每票看到的先后都不一样
        self.assertEqual(len({tuple(a[1]) for a in self.asked if a[0] == "挑"}), 3)
        self.assertEqual(len(self.shown[-1]), 3)  # 先摆出来用着，挑好了再换
        seen = next(a[2] for a in self.asked if a[0] == "挑")
        self.assertIn("关系：暧昧\nA 早就知道的：怕冷\n聊天：\nA: 周六去爬山？\nB: 周六去爬山吗 我有空", seen)
        self.assertNotIn("_mark", out["reply_cards"][0])

    def test_what_is_on_screen_stays_unless_clearly_worse(self) -> None:
        up = self.run_it({})["reply_cards"][0]["text"]  # 都差不多：不换
        self.assertEqual(up, self.shown[-1][0])
        rival = "我来接你" if up == "好呀" else "好呀"
        self.assertEqual(self.run_it({up: 4, rival: 4})["reply_cards"][0]["text"], up)
        self.assertEqual(self.run_it({up: 2, rival: 5})["reply_cards"][0]["text"], rival)

    def test_a_bad_vote_changes_nothing(self) -> None:
        plain = [c["text"] for c in self.run_it(None)["reply_cards"]]
        self.assertEqual(plain, self.shown[-1])
        for junk in ({"s": [[5, 5, 5]]}, {"s": "好"}, {"s": [["a"] * 3] * 8}):
            self.assertEqual([c["text"] for c in self.run_it(junk)["reply_cards"]], plain)

    def test_accounts_that_sign_out_easily_are_asked_once(self) -> None:
        self.run_it({}, model="workbuddy/m:max")
        self.assertEqual(self.kinds(), ["写"])
        self.assertEqual(self.run_it({"那就周六": 5}, live=False)["replies"][0], "那就周六")  # 「换一批」也挑
        self.run_it({}, draft="我周六有空")  # 润色你写的，不用挑
        self.assertNotIn("挑", self.kinds())


class DodgeTests(unittest.TestCase):
    def test_a_question_thrown_back_means_drop_it(self) -> None:
        for said, mine in ((["咋了 要看车？"], "你平时在哪片上班啊"), (["嗯", "那问哪片干啥"], "锈成那样还能劝住人 够实在的"), (["咋还考上了呢", "不报坐标啊"], "那你说个地名试试"), (["问这个干嘛呀"], "你多大"), (["保密"], "跟谁去的呀"), (["怎么了"], "在干嘛")):
            self.assertTrue(voice.is_dodging(said, mine), (said, mine))
        for said, mine in ((["在家躺着呢"], "在干嘛"), (["刚下班，咋啦"], "下班没"), (["你怎么知道的"], "你是不是剪头发了"), (["怎么了"], "今天累死了"), (["我问了 他说不去"], "他去不去"),
                           (["室友问我周六干嘛", "我说跟朋友吃饭"], "就咱俩"), (["累得一句话都不想说了"], "消停了没")):
            self.assertFalse(voice.is_dodging(said, mine), (said, mine))

    def test_the_model_is_told_to_let_it_go(self) -> None:
        got: List[Any] = []
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            engine = FastReplyEngine(BrainStore(Path(tmp)), violates_hard_constraints, fast_model="m", llm_json_fn=lambda s, u, *_: got.append(u) or {"analysis": "不想说", "replies": [{"tag": "收", "text": "行 不问了"}]})
            engine.generate("周小满", [{"role": "me", "text": "你平时在哪片上班啊"}, {"role": "other", "text": "那问哪片干啥"}], dossier={"relationship": "刚认识", "facts": [], "hard_constraints": []})
        self.assertIn(voice.DODGED, got[0])
        self.assertNotIn(voice.ASKED, got[0])


class MemoryTests(unittest.TestCase):
    """TA 随口说过的事，过了很久还记得；只记 TA 真说过的，沾边才提。"""

    SAID = ["我家猫团子又把杯子推下去了", "我从小就怕打雷", "下周三我妈来看我", "这周排了四个夜班", "好想去青海湖啊", "困了", "刚到家"]

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self.tmp.cleanup)
        self.store = BrainStore(Path(self.tmp.name))
        self.store.append_chat_messages("周小满", [{"role": "me", "text": "我养了条狗"}, *({"role": "other", "text": t} for t in self.SAID)])
        self.asked: List[Any] = []

    def memory(self, *know: Any) -> Memory:
        return Memory(self.store, lambda s, u: self.asked.append((s, u)) or {"know": [{"t": t, "q": q} for t, q in know]})

    def test_keeps_only_what_they_really_said(self) -> None:
        mind = self.memory(("养了只猫叫团子", "我家猫团子又把杯子推下去了"), ("从小怕打雷", "我从小就怕打雷"), ("养了条狗", "我养了条狗"), ("喜欢吃火锅", "我最爱吃火锅"), ("想去北极看极光", "好想去青海湖啊"), ("怕打雷", "我从小就怕打雷"))
        self.assertEqual(mind.learn("周小满"), 2)  # 你说的不算 TA 的，编的原话不算，说过的不重记
        self.assertEqual({m["text"] for m in self.store.list_memories("周小满")}, {"养了只猫叫团子", "从小怕打雷"})
        self.assertEqual((mind.learn("周小满"), len(self.asked)), (0, 1))  # 没说新的，不再去问
        self.store.purge_old_chat_messages(retention_days=-1)
        self.assertEqual(len(self.store.list_memories("周小满")), 2)  # 聊天清了，记住的还在

    def test_brings_it_up_only_when_it_fits(self) -> None:
        mind = self.memory(("养了只猫叫团子", "我家猫团子又把杯子推下去了"), ("从小怕打雷", "我从小就怕打雷"))
        mind.learn("周小满")
        self.assertEqual([x[:5] for x in mind.recall("周小满", "外面在打雷", "对方: 外面在打雷")], ["从小怕打雷"])
        self.assertEqual(mind.recall("周小满", "晚上吃什么", "对方: 晚上吃什么"), [])
        self.assertEqual(mind.recall("周小满", "团子呢", "对方: 我家猫团子又把杯子推下去了"), [])  # 刚刚才说的，不算旧事

    def test_the_model_is_told_and_may_look_back(self) -> None:
        got: List[Any] = []
        engine = FastReplyEngine(self.store, violates_hard_constraints, fast_model="m", playbook=BOOK, llm_json_fn=lambda s, u, *_: got.append((s, u)) or {"analysis": "怕", "replies": [{"tag": "接住心情", "text": "你从小就怕这个"}]})
        engine.memory = self.memory(("从小怕打雷", "我从小就怕打雷"))
        engine.memory.learn("周小满")
        engine.generate("周小满", [{"role": "other", "text": "外面在打雷"}], dossier={"relationship": "走近了", "facts": [], "hard_constraints": []})
        self.assertIn("TA 以前跟你说过：从小怕打雷", got[0][0])
        self.assertIn("回收前面的事", got[0][1])

    def test_what_you_drop_stays_dropped(self) -> None:
        mind = self.memory(("养了只猫叫团子", "我家猫团子又把杯子推下去了"), ("从小怕打雷", "我从小就怕打雷"))
        mind.learn("周小满")
        fear = next(m for m in self.store.list_memories("周小满") if m["text"] == "从小怕打雷")
        self.store.drop_memory("林知夏", fear["id"])  # 不是 TA 的，删不着
        self.assertEqual(len(self.store.list_memories("周小满")), 2)
        self.store.drop_memory("周小满", fear["id"])
        self.assertEqual([m["text"] for m in self.store.list_memories("周小满")], ["养了只猫叫团子"])
        self.assertEqual(mind.recall("周小满", "外面在打雷", "对方: 外面在打雷"), [])
        self.store.set_meta("memory_read_v1", {})
        self.assertEqual(mind.learn("周小满"), 0)  # 那句话还在聊天里，也不再捡回来
        with self.store._connect() as conn:
            self.assertNotIn("打雷", str([tuple(r) for r in conn.execute("SELECT * FROM memories")]))  # 是真删，不是藏起来

    def test_goes_with_the_person(self) -> None:
        self.memory(("从小怕打雷", "我从小就怕打雷")).learn("周小满")
        self.store.rename_contact("周小满", "小满")
        self.assertEqual(len(self.store.list_memories("小满")), 1)
        self.store.forget_contact("小满")
        self.assertEqual(self.store.list_memories("小满"), [])


class OpeningTests(unittest.TestCase):
    """隔了大半天没话要回：给几句能先开口的，一天只想一次，TA 没回就不追。"""

    TALK = [("other", "明天面试 好紧张"), ("me", "几点"), ("other", "九点 我先睡啦"), ("me", "睡吧 明天问你")]

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self.tmp.cleanup)
        self.live = LiveInboxManager(BrainStore(Path(self.tmp.name)), reply_generator=None)
        self.asked: List[Any] = []
        self.live.opener_writer = lambda *a: self.asked.append(a) or {"reply_cards": [{"tag": "回收前面的事", "text": "面试咋样了"}, {"tag": "接住心情", "text": "松口气没"}]}
        self.live.ingest_snapshot({"open_chats": [{"contact_name": "周小满", "raw_contact_name": "周小满", "kind": "person", "kind_sure": True, "messages": [{"role": r, "text": t} for r, t in self.TALK]}]})
        self.live.set_focus("周小满")
        self.thread = self.live._threads["周小满"]

    def quiet_for(self, hours: float, hour_now: int = 20) -> Dict[str, Any]:
        import datetime as real
        from unittest import mock

        now = real.datetime.now().replace(hour=hour_now, minute=5)
        self.thread["last_activity_ts"] = now.timestamp() - hours * 3600

        class Clock(real.datetime):
            @classmethod
            def now(cls, tz: Any = None) -> Any:
                return now.astimezone(tz) if tz else now

        with mock.patch("server.live_inbox._dt.datetime", Clock):
            for _ in range(2):  # 头一次在后台想，第二次就有了
                box = self.live.get_inbox(preferred_contact="周小满")
                for _ in range(100):
                    if not self.live._opening_now:
                        break
                    time.sleep(0.01)
        return box["active_thread"]

    def test_next_day_with_a_reason_to_write(self) -> None:
        got = self.quiet_for(22)
        self.assertEqual((got["replies"], got["reply_state"]), (["面试咋样了", "松口气没"], "ready"))
        self.assertEqual([o["tag"] for o in got["reply_options"]], ["回收前面的事", "接住心情"])
        self.assertEqual(self.asked[0][3], "（第二天晚上）")
        self.quiet_for(23)
        self.assertEqual(len(self.asked), 1)  # 一天只想一次
        self.assertFalse({"face", "born", "seen", "opening"} & set(got))  # 认人用的东西不发给手机

    def test_does_not_chase(self) -> None:
        self.assertEqual(self.quiet_for(8)["replies"], [])  # 你说完 TA 还没回
        self.thread["messages"][-2]["role"] = "me"
        self.assertEqual(self.quiet_for(30)["replies"], [])  # 已经连着两句没回，更不追
        self.assertEqual(self.asked, [])

    def test_not_in_the_middle_of_the_night(self) -> None:
        self.assertEqual(self.quiet_for(40, hour_now=3)["replies"], [])
        self.assertEqual(self.asked, [])

    def test_engine_learns_openers_from_openers(self) -> None:
        near = BOOK.nearest("聊得来", ["对方: 明天面试 好紧张", "我: 睡吧", "（第二天晚上）"])
        self.assertTrue(near and all(x["lines"][-1].startswith("（") for x in near))
        got: List[Any] = []
        engine = FastReplyEngine(BrainStore(Path(self.tmp.name)), violates_hard_constraints, fast_model="m", playbook=BOOK, llm_json_fn=lambda s, u, *_: got.append((s, u)) or {
            "analysis": "想讲面试", "replies": [{"tag": "回收前面的事", "text": "面试咋样了"}, {"tag": "开个头", "text": "我到你公司楼下了"}, {"tag": "逗一句", "text": "面试官没为难你吧"}]})
        out = engine.open_talk("测试甲", [{"role": r, "text": t} for r, t in self.TALK], {"relationship": "聊得来", "facts": [], "hard_constraints": []}, "（第二天晚上）")
        self.assertEqual([c["text"] for c in out["reply_cards"]], ["面试咋样了", "面试官没为难你吧"])  # 替你说到楼下了的，不要
        self.assertIn("轮到你先开口", got[0][1])
        self.assertNotIn("对方最新一句", got[0][1])


@unittest.skipUnless(Embedder().ready(), "没装 embed 模型")
class MeaningTests(unittest.TestCase):
    def test_finds_the_same_feeling_not_the_same_words(self) -> None:
        book = Playbook(embed=Embedder())
        book.warm()
        self.assertEqual(book.coach("刚认识", ["我: 明天去试试？", "对方: 以后有空再说吧"])["moves"][0], "痛快收尾")
        self.assertEqual(book.coach("暧昧", ["我: 睡饱没", "对方: 好困哦"])["moves"][0], "痛快收尾")
        self.assertIn("小打算", book.coach("暧昧", ["我: 我周三休", "对方: 好巧哦 我也是"])["moves"])


if __name__ == "__main__":
    unittest.main()
