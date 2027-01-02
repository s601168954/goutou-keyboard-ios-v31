"""恋爱框架：这一句该用哪一招，照着谁学。依据见 `docs/恋爱框架.md`。

- 活教材 `lessons.jsonl`：一千六百多道虚构的「TA 说了这个，会聊天的人怎么回」，每句都标了用的是哪一招；
- 出句前先找出最像眼前这段的几道，看那时候会聊天的人用了什么招，再按走到哪一步、有没有到日子该问的事来定；
- 挑出来的几道就当范例给模型看。模型负责看懂场面和说人话，这里负责往哪个方向说。
不冷落、不吊着、不打压、不编经历。
"""

from __future__ import annotations

import collections
import hashlib
import json
import re
import threading
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server import voice
except ImportError:
    import voice  # type: ignore[no-redef]

Lesson = Dict[str, Any]

# 招：说给模型听的一句话
MOVES: Dict[str, str] = {
    "接住心情": "说一句只有听完这件事才说得出来的话",
    "接细节": "顺着 TA 特意说的那一点往下说，或只问那一点",
    "逗一句": "拿眼前这件事开个小玩笑，一起乐",
    "回收前面的事": "TA 前几天说过的，今天接上",
    "说自己的事": "听完 TA 这句的真感受；别编自己在干嘛、去过哪",
    "答她的问题": "先把 TA 问的答上",
    "小打算": "一件具体、好答应的小事",
    "偏心一句": "让 TA 知道这是只对 TA 的，要轻",
    "留个扣子": "留一件以后自然还能说的事",
    "痛快收尾": "聊得正好，放 TA 走",
    "开个头": "有由头地先开口",
}
STAGES = ("刚认识", "聊得来", "走近了", "暧昧", "恋爱")
# 走到哪一步，这一步要的、先别的
STAGE_AIM: Dict[str, Tuple[str, str]] = {
    "刚认识": ("跟你说话不费劲、有点意思", "太殷勤、查户口、表态"),
    "聊得来": ("有只有两个人懂的梗，记得 TA 说过的事", "天天汇报、连环问"),
    "走近了": ("轮流说点真的，有具体的小打算", "急着要结果"),
    "暧昧": ("让 TA 清楚自己是特别的那个，明白但不黏", "忽冷忽热、试探来试探去"),
    "恋爱": ("报喜时比 TA 还高兴，闹别扭先接住再说理", "讲道理、敷衍"),
}
_DOWN_RE = re.compile(r"难受|委屈|累死|好累|崩溃|想哭|哭了|烦死|气死|挨骂|被骂|没过|不舒服|发烧|疼|失眠|撑不住|害怕|后悔")
_LEAVING_RE = re.compile(r"睡了|睡啦|晚安|先去|先忙|去忙|去洗|开会了|上课了|要走了|先下了|挂了|登机|回头聊|明天聊|先不说")


def group_of(relationship: str) -> str:
    """关系名 → 教材里的关系；还看不出来是谁就返回空，只跟不撩的学。"""
    rel = str(relationship or "")
    if rel in ("", "普通熟人", "其他", "未知", "熟悉中", "自动判断"):
        return ""
    if rel in STAGES:
        return rel
    if any(w in rel for w in ("恋", "对象", "老婆", "老公", "女友", "男友", "女朋友", "男朋友", "伴侣")):
        return "恋爱"
    if any(w in rel for w in ("暧昧", "有意思", "crush")):
        return "暧昧"
    if any(w in rel for w in ("同事", "领导", "老板", "客户", "上级", "合作")):
        return "同事"
    if any(w in rel for w in ("家人", "爸", "妈", "亲戚")):
        return "家人"
    return "朋友"


def allowed(move: str, rel: str, said: str, has_past: bool) -> bool:
    """有些招在有些时候不能用。研究和常识都站得住的才写进来。"""
    if move == "偏心一句":
        return rel in ("走近了", "暧昧", "恋爱")
    if move == "逗一句":
        return not _DOWN_RE.search(said)  # TA 正难受
    if move == "回收前面的事":
        return has_past
    if move == "答她的问题":
        return voice.is_asking_me(said)
    if move == "开个头":
        return not said
    return True


def pick_moves(
    near: Sequence[Lesson], rel: str, said: str, has_past: bool = False, due: bool = False, mine: Sequence[str] = (), many: int = 3,
    tastes: Optional[Dict[str, Tuple[float, int]]] = None, recalled: bool = False, just_used: Sequence[str] = (),
) -> List[str]:
    """最像的几道题里会聊天的人用了什么招 → 这会儿按什么顺序考虑。"""
    votes: "collections.Counter[str]" = collections.Counter()
    for rank, lesson in enumerate(near):
        for place, (_, move) in enumerate(lesson["best"]):
            votes[move] += (1 - 0.06 * rank) * (1 - 0.12 * place)
    if voice.is_asking_me(said):
        votes["答她的问题"] += 9  # 问了就先答
    if _LEAVING_RE.search(said):
        votes["痛快收尾"] += 6
        votes["留个扣子"] += 4
    if _DOWN_RE.search(said):
        votes["接住心情"] += 5
    if due:
        votes["回收前面的事"] += 14  # 到日子了，问一句最让人觉得被放在心上
    if recalled:
        votes["回收前面的事"] += 9  # 想起 TA 以前说过的，跟这句沾边
    if len(mine) >= 2 and all(voice._has("question", t) for t in mine[-2:]):
        votes["说自己的事"] += 3  # 连着问了两句，该换自己说点什么
        votes["接细节"] -= 2
    if len(just_used) >= 2 and just_used[0] == just_used[1]:
        votes[just_used[0]] -= 5  # 同一招刚连着用了两回，换一招
    for move, (score, _) in (tastes or {}).items():
        if votes[move] > 0:
            votes[move] += 6 * score  # 对 TA 管用的往前，碰过壁的往后
    return [m for m, v in votes.most_common() if v > 0 and allowed(m, rel, said, has_past or due or recalled)][:many]


# ---------------------------------------------------------------- 她吃哪一套：每次用了哪招、TA 接得怎么样

_COLD_RE = re.compile(r"^(?:嗯+|哦+|噢|好的?|行吧?|ok|知道了|随便|没有?|不用)[。.~～!！]*$", re.IGNORECASE)
_LIVELY_RE = re.compile(r"哈哈|笑死|[!！]{1,}|😂|🤣|嘿嘿|真的吗|天哪")
LIKES = {  # 说给用户听的
    "逗一句": "TA 最接你的玩笑", "回收前面的事": "你记得 TA 说过的事，TA 话就多", "接细节": "TA 爱跟你细说", "接住心情": "你体谅 TA，TA 就愿意说",
    "小打算": "TA 爱听你的小打算", "偏心一句": "你偏心 TA 的时候，TA 最高兴", "说自己的事": "TA 爱听你说自己的事", "留个扣子": "你留的话头，TA 都接",
}


def how_it_landed(sent_at: float, after: Sequence[Dict[str, Any]], usual: float, now: float) -> Optional[float]:
    """发完这句，TA 接得怎么样：-1 冷场 ~ 1 聊起来了。还看不出来返回 None。`after`：之后的聊天，带 at（时间戳）。"""
    hers: List[Dict[str, Any]] = []
    closed = False
    for m in sorted(after, key=lambda x: x["at"]):
        if m["at"] <= sent_at:
            continue
        if m.get("role") == "me":
            if hers:
                closed = True
                break
            continue
        hers.append(m)
    if not hers:
        return -0.6 if now - sent_at > 12 * 3600 else None
    if not closed and now - hers[-1]["at"] < 180:
        return None  # TA 可能还在说
    texts = [str(m.get("text") or "").strip() for m in hers]
    wait, size = hers[0]["at"] - sent_at, sum(len(t) for t in texts)
    score = 0.35 if wait <= 180 else 0.2 if wait <= 1800 else 0.0 if wait <= 3 * 3600 else -0.1
    score += 0.3 if size >= 1.5 * usual else -0.2 if size <= 0.5 * usual else 0.0
    score += 0.25 if any(voice._has("question", t) for t in texts) else 0.0
    score += 0.15 if any(_LIVELY_RE.search(t) for t in texts) else 0.0
    score += 0.15 if any(t.startswith("[") for t in texts) else 0.0
    score -= 0.5 if all(_COLD_RE.match(t) for t in texts) else 0.0
    return max(-1.0, min(1.0, score))


def taste(moves: Sequence[Dict[str, Any]]) -> Dict[str, Tuple[float, int]]:
    """每一招对 TA 管不管用：（-1~1，用过几次）。次数少就往 0 收，近的算得重。"""
    total: Dict[str, List[float]] = {}
    for age, row in enumerate(r for r in moves if r.get("reward") is not None):  # 新的在前
        weight = 0.97 ** age
        t = total.setdefault(row["move"], [0.0, 0.0, 0.0])
        t[0], t[1], t[2] = t[0] + weight * float(row["reward"]), t[1] + weight, t[2] + 1
    return {m: (s / (w + 3), int(n)) for m, (s, w, n) in total.items()}


def what_they_like(tastes: Dict[str, Tuple[float, int]]) -> str:
    """说给用户听：TA 最吃哪一套。用过三次以上、确实管用才说。"""
    best = max(((s, m) for m, (s, n) in tastes.items() if n >= 3 and s >= 0.2 and m in LIKES), default=None)
    return LIKES[best[1]] if best else ""


def as_shot(lesson: Lesson) -> Tuple[str, str]:
    """一道题 → 一问一答的范例，和 `voice.shot_turns` 一个样子。"""
    lines = lesson["lines"]
    just_said: List[str] = []
    for line in reversed(lines):
        if not line.startswith("对方: "):
            break
        just_said.insert(0, line[4:])
    answer = {"analysis": lesson["want"], "replies": [{"tag": move, "text": text} for text, move in lesson["best"][:4]], "stop_loss_level": 0}
    return "最近微信记录：\n" + "\n".join(lines) + "\n" + (voice.incoming(just_said) if just_said else OPEN_FIRST), json.dumps(answer, ensure_ascii=False)


OPEN_FIRST = "TA 还没说话，轮到你先开口。"
SHOTS = 7  # 给模型看几道


def system_lines(coached: Dict[str, Any]) -> List[str]:
    """加在系统提示词里的：这一步要什么、tag 怎么写。"""
    lines = []
    if coached.get("aim"):
        lines.append("你俩现在这一步，要的是：{}。先别：{}。".format(*coached["aim"]))
    lines.append("tag 写这句用的是哪一招：" + "、".join(MOVES) + "。")
    return lines


def time_hint(hours: float, now: Any) -> str:
    """离上次说话多久了，写成教材里那样的一行。"""
    if hours >= 48:
        return f"（隔了 {int(hours // 24)} 天）"
    if now.hour < 12 and hours >= now.hour:
        return "（第二天早上）" if now.hour < 10 else "（第二天上午）"
    if hours > now.hour:  # 上次是昨天说的
        return "（第二天{}）".format("中午" if now.hour < 14 else "下午" if now.hour < 18 else "晚上")
    return "（当天晚上）" if now.hour >= 18 else f"（{max(1, int(hours))} 个小时后）"


def user_line(coached: Dict[str, Any]) -> str:
    """放在最后那句前面：这会儿先考虑哪几招。"""
    moves, step = coached.get("moves") or [], coached.get("next_step") or ""
    if not moves:
        return ""
    line = "会聊天的人这时候多半这么接：" + "；".join(f"{m}（{MOVES[m]}）" for m in moves) + "。"
    if step and "小打算" in moves:  # 你俩下一步该做的事，话头碰上了就往那边带
        line += f"你俩下一步可以往「{step}」带，话头不合适就算了。"
    return line


def shots(coached: Dict[str, Any]) -> List[Tuple[str, str]]:
    """最像的放最后，离要回的那段最近。"""
    return [as_shot(x) for x in reversed(coached["lessons"][:SHOTS])]


class Playbook:
    """`embed([文字…])` → 向量（`embed.Embedder`）；没装就只按字面找，差一些但能用。"""

    def __init__(self, path: Optional[Path] = None, embed: Optional[Callable[[Sequence[str]], Any]] = None) -> None:
        path = path or Path(__file__).with_name("lessons.jsonl")
        self.embed = embed
        self.lessons: List[Lesson] = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()] if path.exists() else []
        self._vectors: Any = None  # 还没算好；() 是算不了
        self._lock = threading.Lock()
        self._grams = [_grams(" ".join([*x["lines"][-6:], x["want"]])) for x in self.lessons]
        seen: "collections.Counter[str]" = collections.Counter(g for grams in self._grams for g in grams)
        self._rare = {g: 1.0 / (1 + n) ** 0.5 for g, n in seen.items()}

    def warm(self) -> None:
        """把教材都变成向量，算好存盘，下次开机直接读。没算好之前先按字面找，不让出句等着。"""
        with self._lock:
            if self._vectors is not None or self.embed is None or not self.lessons:
                return
            try:
                self._vectors = self._load_vectors() or ()
            except Exception:
                self._vectors = ()

    def _load_vectors(self) -> Any:
        import numpy as np

        texts = [*(_whole(x["rel"], x["lines"]) for x in self.lessons), *(_last(x["lines"]) for x in self.lessons)]
        home = getattr(self.embed, "home", None)
        saved = Path(home) / f"lessons-{hashlib.sha1(chr(10).join(texts).encode('utf-8')).hexdigest()[:16]}.npy" if home else None
        if saved is not None and saved.exists():
            both = np.load(saved).astype("float32")
        else:
            both = self.embed(texts)  # type: ignore[misc]
            if both is None:
                return None
            if saved is not None:
                for old in saved.parent.glob("lessons-*.npy"):
                    old.unlink(missing_ok=True)
                part = saved.with_suffix(f".{threading.get_ident()}.npy")
                np.save(part, both.astype("float16"))
                part.replace(saved)
        half = len(self.lessons)
        return (both[:half], both[half:]) if both.shape[0] == 2 * half else None

    def nearest(self, rel: str, lines: Sequence[str], many: int = 8) -> List[Lesson]:
        """最像眼前这段的几道，最像的在前。关系差得远的不要：对同事不能照着对象的学。"""
        if not self.lessons or not lines:
            return []
        here = group_of(rel)
        kin = [_kin(here, x["rel"]) for x in self.lessons]
        open_first = not lines[-1].startswith("对方: ")
        mean = self.embed([_whole(here, lines), _last(lines)]) if self._vectors else None  # type: ignore[misc]
        if mean is not None:
            close = (0.5 * (self._vectors[0] @ mean[0]) + 0.5 * (self._vectors[1] @ mean[1])).tolist()
        else:
            mine = _grams(" ".join(lines[-6:]))
            close = [sum(self._rare[g] for g in mine & grams) / (1 + len(grams)) ** 0.5 for grams in self._grams]
        ranked = [
            (near + 0.05 * k, i)
            for i, (near, k, x) in enumerate(zip(close, kin, self.lessons))
            if k > 0 and (not x["lines"][-1].startswith("对方: ")) == open_first  # 该他先开口的，和接话的分开学
        ]
        ranked.sort(key=lambda r: (-r[0], r[1]))
        return [self.lessons[i] for _, i in ranked[:many]]


    def coach(self, rel: str, lines: Sequence[str], due: bool = False, mine: Sequence[str] = (), tastes: Optional[Dict[str, Tuple[float, int]]] = None, recalled: bool = False, just_used: Sequence[str] = (), next_step: str = "") -> Dict[str, Any]:
        """眼前这一句：照着哪几道学、先考虑哪几招、这一步要的是什么。没有合适的返回空。"""
        near = self.nearest(rel, lines)
        if len(near) < 4:
            return {}
        here, said = group_of(rel), _last(lines) if lines[-1].startswith("对方: ") else ""
        has_past = any("隔了" in x or "天" in x and x.startswith("（") for x in lines)
        return {"lessons": near, "moves": pick_moves(near, here, said, has_past, due, mine, tastes=tastes, recalled=recalled, just_used=just_used), "next_step": next_step, "aim": STAGE_AIM.get(here)}


def _kin(a: str, b: str) -> float:
    """两种关系离得多近：一样 1，差一步 0.8，恋爱线和普通关系不通用。"""
    if not a:
        return 0.8 if b in ("刚认识", "聊得来", "朋友", "同事", "家人") else 0.0
    if a == b:
        return 1.0
    if a in STAGES and b in STAGES:
        return {1: 0.8, 2: 0.45}.get(abs(STAGES.index(a) - STAGES.index(b)), 0.0)
    if "朋友" in (a, b) and {a, b} & {"刚认识", "聊得来"}:
        return 0.6
    return 0.0


def _whole(rel: str, lines: Sequence[str]) -> str:
    return rel + "｜" + " / ".join(lines[-6:])


def _last(lines: Sequence[str]) -> str:
    """TA 刚说的、还没回的那几句。"""
    said: List[str] = []
    for line in reversed(lines):
        if not line.startswith("对方: "):
            break
        said.insert(0, line[4:])
    return " / ".join(said) or (lines[-1] if lines else "")


def _grams(text: str) -> set:
    flat = re.sub(r"[^\u4e00-\u9fffA-Za-z0-9]", "", re.sub(r"(?:对方|我): ", "", text))
    return {flat[i : i + 2] for i in range(len(flat) - 1)}
