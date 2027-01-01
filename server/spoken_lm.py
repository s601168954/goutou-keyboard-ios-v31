"""这句话真人会不会这么说：拿键盘打字用的那份闲聊语言模型当尺子，手机电脑同一份文件、同一种算法。

`Keyboard/Resources/LexiconPro/goutou_lm_pro.bin` 是从公开闲聊语料统计出来的词频（格式见 `tools/build-lm-assets.py`），
里面只有词和概率。手机端对应 `GoutouLexiconPro.spokenScore`。
"""

from __future__ import annotations

import mmap
import re
import struct
from pathlib import Path
from typing import Dict, List, Optional, Tuple

MODEL_PATH = Path(__file__).resolve().parent.parent / "Keyboard" / "Resources" / "LexiconPro" / "goutou_lm_pro.bin"
MAX_WORD = 6
OOV = 0xFFFFFFFF
OOV_LOGP = -12000  # 词表里没有的字：log10 概率 -6
BOS, EOS = 0, 1
_CLAUSE_RE = re.compile(r"[^\u4e00-\u9fff]+")  # 只看汉字；标点、英文、数字当停顿


class SpokenLM:
    def __init__(self, path: Path = MODEL_PATH) -> None:
        with open(path, "rb") as f:
            self._d = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        head = struct.unpack_from("<4s15I", self._d, 0)
        if head[0] != b"GTLM" or head[1] != 2:
            raise ValueError("看不懂的语言模型文件")
        (_, _, self._v, _, _, self._groups, _, _, self._voc, self._str, self._uni, self._row, self._bi, self._grp, self._tri, _) = head
        self._ids: Dict[str, int] = {}

    def _u32(self, at: int) -> int:
        return struct.unpack_from("<I", self._d, at)[0]

    def _pair(self, at: int) -> Tuple[int, int]:
        return struct.unpack_from("<hh", self._d, at)

    def word_id(self, word: str) -> int:
        hit = self._ids.get(word)
        if hit is not None:
            return hit
        target, lo, hi, found = word.encode("utf-8"), 2, self._v, OOV
        while lo < hi:
            mid = (lo + hi) // 2
            a, b = struct.unpack_from("<2I", self._d, self._voc + mid * 4)
            got = self._d[self._str + a : self._str + b]
            if got == target:
                found = mid
                break
            if got < target:
                lo = mid + 1
            else:
                hi = mid
        if len(self._ids) < 20000:
            self._ids[word] = found
        return found

    def _find(self, base: int, step: int, lo: int, hi: int, key: int) -> int:
        while lo < hi:
            mid = (lo + hi) // 2
            got = self._u32(base + mid * step)
            if got == key:
                return mid
            if got < key:
                lo = mid + 1
            else:
                hi = mid
        return -1

    def _bigram(self, w1: int, w2: int) -> Tuple[int, int, int]:
        """(概率, 二元组编号, 它的回退权重)"""
        uni = self._pair(self._uni + w2 * 4)[0] if w2 < self._v else OOV_LOGP
        if w1 >= self._v:
            return uni, -1, 0
        if w2 < self._v:
            start, end = struct.unpack_from("<2I", self._d, self._row + w1 * 4)
            at = self._find(self._bi, 8, start, end, w2)
            if at >= 0:
                lp, bow = self._pair(self._bi + at * 8 + 4)
                return lp, at, bow
        return self._pair(self._uni + w1 * 4 + 0)[1] + uni, -1, 0

    def _step(self, prev: Tuple[int, int, int], word: int) -> Tuple[int, int, int]:
        """prev = (上一个词, 上一个二元组编号, 它的回退权重)"""
        last, bg, bow = prev
        lp, at, nbow = self._bigram(last, word)
        if bg >= 0 and word < self._v and self._groups:
            g = self._find(self._grp, 8, 0, self._groups, bg)
            if g >= 0:
                start, end = self._u32(self._grp + g * 8 + 4), self._u32(self._grp + g * 8 + 12)
                t = self._find(self._tri, 6, start, end, word)
                if t >= 0:
                    return struct.unpack_from("<h", self._d, self._tri + t * 6 + 4)[0], at, nbow
            return bow + lp, at, nbow
        return lp, at, nbow

    def _clause(self, text: str) -> int:
        """最顺的断词下，整个分句的概率"""
        n = len(text)
        best: List[Dict[int, Tuple[int, int, int]]] = [{} for _ in range(n + 1)]
        best[0][BOS] = (0, -1, 0)
        for i in range(n):
            if not best[i]:
                continue
            for j in range(i + 1, min(n, i + MAX_WORD) + 1):
                word = self.word_id(text[i:j])
                if word == OOV and j > i + 1:
                    continue
                for last, (score, bg, bow) in best[i].items():
                    lp, at, nbow = self._step((last, bg, bow), word)
                    old = best[j].get(word)
                    if old is None or score + lp > old[0]:
                        best[j][word] = (score + lp, at, nbow)
        return max(score + self._step((last, bg, bow), EOS)[0] for last, (score, bg, bow) in best[n].items())

    def score(self, text: str) -> float:
        """平均每个字的 log10 概率：-1 左右是常说的话，低于 -2 就少有人这么说。"""
        clauses = [c for c in _CLAUSE_RE.split(str(text or "")) if c]
        chars = sum(len(c) for c in clauses)
        if not chars:
            return 0.0
        return sum(self._clause(c) for c in clauses) / 2000.0 / (chars + len(clauses))


_shared: Optional[SpokenLM] = None
_failed = False


def score(text: str) -> Optional[float]:
    """读不到模型就返回 None，调用方照旧工作。"""
    global _shared, _failed
    if _shared is None and not _failed:
        try:
            _shared = SpokenLM()
        except (OSError, ValueError, struct.error):
            _failed = True
    return _shared.score(text) if _shared else None
