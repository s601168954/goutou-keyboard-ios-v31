#!/usr/bin/env python3
"""Build Goutou v5.0.21 Spoken Chinese 2/3-Gram Quantized Log-Prob LM & Zero-Copy mmap Assets.

Verified Permissive Open-Source Data Sources (documented in docs/LM_CORPUS_AND_LICENSES.md):
1. thu-coai/lccc (LCCC-base train, MIT): ~6.82M cleaned Chinese spoken dialogues (~18M utterances)
2. thu-coai/KdConv (train split, Apache-2.0): multi-turn Chinese conversational dialogues
3. thu-coai/CrossWOZ (train split, Apache-2.0): daily-life Chinese task-oriented dialogues
4. amzxyz/rime-wanxiang (CC-BY-4.0): jichu.dict.yaml, zi.dict.yaml, duoyin.dict.yaml
5. mozillazg/pinyin-data & mozillazg/phrase-pinyin-data (MIT): authoritative char/phrase pinyin

All PII (URLs, emails, @handles, 5+ digit numbers, phone/IM patterns) is stripped before training.
Held-out dev set (tools/TypingBench/eval-dev.tsv) and all valid/test splits are strictly excluded.
The open evaluation exam (tools/TypingBench/eval-open.tsv) is NEVER read or used during training.

Outputs (zero-copy mmap binaries in Keyboard/Resources/LexiconPro/):
1. goutou_lm_pro.bin      (GTLM v2): Word-ID packed 1/2/3-gram 16-bit quantized log10-prob + ARPA backoff
2. goutou_lexicon_pro.bin (GTLX v2): Full-pinyin -> top words with 16-bit quantized log10-prob (0..30000)
3. goutou_t9_pro.bin      (GTD9 v2): Native T9 digits -> word~syl1'syl2~q16 (16-bit quantized log10-prob)
4. goutou_bigram_pro.bin  (GTBG v1): Post-commit spoken next-word associations
"""

from __future__ import annotations

import argparse
import collections
import concurrent.futures
import gzip
import json
import math
import os
import pathlib
import re
import shutil
import struct
import sys
import time
import unicodedata
import zipfile

# ---------------------------------------------------------------------------
# Constants & Normalization
# ---------------------------------------------------------------------------

QUANT_SCALE = 2000           # 1 log10 unit = 2000 ticks -> range [-15.0, 0.0] fits in Int16 [-30000, 0]
Q16_OFFSET = 30000           # Stored in GTLX/GTD9 as unsigned 0..30000 => log10P = (q16 - 30000) / 2000.0
MIN_LOG10P = -14.5
BOS_ID = 0
EOS_ID = 1
BOS_STR = "<s>"
EOS_STR = "</s>"

T9_MAP = {
    ch: d
    for d, letters in [
        ("2", "abc"), ("3", "def"), ("4", "ghi"), ("5", "jkl"),
        ("6", "mno"), ("7", "pqrs"), ("8", "tuv"), ("9", "wxyz"),
    ]
    for ch in letters
}

UMLAUT_MAP = str.maketrans({
    "ü": "v", "ǖ": "v", "ǘ": "v", "ǚ": "v", "ǜ": "v",
})

PII_RE = re.compile(
    r"(https?://|www\.|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|@\S+|\d{5,}|"
    r"1[3-9]\d{9}|(?:微\s*信|vx|wx|qq|扣\s*扣)\s*[:：]?\s*[a-z0-9_-]{4,})",
    re.IGNORECASE,
)
CLAUSE_SPLIT_RE = re.compile(r"[，。！？；：、,\.!?;:\s~～…—\-\(\)（）\[\]【】\"'“”‘’《》]+")

# Minimal curated product/chat terms kept for NineKeyCheck regressions & GTBG post-commit leads.
# NEVER add any sentence or fragment from eval-open.tsv here!
CURATED_MODERN_WORDS = [
    ("狗头军师", ["gou", "tou", "jun", "shi"], 9),
    ("高情商", ["gao", "qing", "shang"], 9),
    ("情绪价值", ["qing", "xu", "jia", "zhi"], 9),
    ("双向奔赴", ["shuang", "xiang", "ben", "fu"], 9),
    ("松弛感", ["song", "chi", "gan"], 9),
    ("边界感", ["bian", "jie", "gan"], 9),
    ("安全感", ["an", "quan", "gan"], 9),
    ("仪式感", ["yi", "shi", "gan"], 9),
    ("氛围感", ["fen", "wei", "gan"], 9),
    ("分寸感", ["fen", "cun", "gan"], 9),
    ("已读不回", ["yi", "du", "bu", "hui"], 9),
    ("微信输入法", ["wei", "xin", "shu", "ru", "fa"], 9),
    ("无感识屏", ["wu", "gan", "shi", "ping"], 9),
    ("越用越顺手", ["yue", "yong", "yue", "shun", "shou"], 9),
    ("越用", ["yue", "yong"], 7),
    ("顺手", ["shun", "shou"], 8),
    ("越来越好", ["yue", "lai", "yue", "hao"], 9),
    ("越来越", ["yue", "lai", "yue"], 9),
    ("越看越喜欢", ["yue", "kan", "yue", "xi", "huan"], 8),
    ("越聊越开心", ["yue", "liao", "yue", "kai", "xin"], 8),
    ("越走越远", ["yue", "zou", "yue", "yuan"], 8),
    ("吃饭了吗", ["chi", "fan", "le", "ma"], 9),
    ("在干嘛呢", ["zai", "gan", "ma", "ne"], 9),
    ("你在干嘛", ["ni", "zai", "gan", "ma"], 9),
    ("你在干嘛呢", ["ni", "zai", "gan", "ma", "ne"], 9),
    ("晚安好梦", ["wan", "an", "hao", "meng"], 9),
    ("早点休息", ["zao", "dian", "xiu", "xi"], 9),
    ("早点睡", ["zao", "dian", "shui"], 9),
    ("不好意思", ["bu", "hao", "yi", "si"], 9),
    ("没问题", ["mei", "wen", "ti"], 9),
    ("周末有空", ["zhou", "mo", "you", "kong"], 9),
    ("一起吃饭", ["yi", "qi", "chi", "fan"], 9),
    ("看电影", ["kan", "dian", "ying"], 9),
    ("喝奶茶", ["he", "nai", "cha"], 9),
    ("喝咖啡", ["he", "ka", "fei"], 9),
    ("小红书", ["xiao", "hong", "shu"], 9),
    ("朋友圈", ["peng", "you", "quan"], 9),
    ("表情包", ["biao", "qing", "bao"], 9),
    ("语音条", ["yu", "yin", "tiao"], 8),
    ("视频通话", ["shi", "pin", "tong", "hua"], 9),
    ("霸王茶姬", ["ba", "wang", "cha", "ji"], 8),
    ("瑞幸", ["rui", "xing"], 9),
    ("星巴克", ["xing", "ba", "ke"], 9),
    ("海底捞", ["hai", "di", "lao"], 9),
    ("剧本杀", ["ju", "ben", "sha"], 8),
    ("脱口秀", ["tuo", "kou", "xiu"], 8),
    ("打工人", ["da", "gong", "ren"], 9),
    ("饭搭子", ["fan", "da", "zi"], 9),
    ("显眼包", ["xian", "yan", "bao"], 8),
    ("拿捏了", ["na", "nie", "le"], 9),
    ("笑死我了", ["xiao", "si", "wo", "le"], 9),
    ("累死了", ["lei", "si", "le"], 9),
    ("饿死了", ["e", "si", "le"], 9),
    ("别生气了", ["bie", "sheng", "qi", "le"], 9),
    ("到家了吗", ["dao", "jia", "le", "ma"], 9),
    ("下班了吗", ["xia", "ban", "le", "ma"], 9),
    ("路上小心", ["lu", "shang", "xiao", "xin"], 9),
    ("注意安全", ["zhu", "yi", "an", "quan"], 9),
    ("哈哈哈哈", ["ha", "ha", "ha", "ha"], 9),
    ("真的假的", ["zhen", "de", "jia", "de"], 9),
    ("慢慢来", ["man", "man", "lai"], 9),
    ("不着急", ["bu", "zhao", "ji"], 9),
    ("听你的", ["ting", "ni", "de"], 9),
    ("我都行", ["wo", "dou", "xing"], 9),
    ("想你了", ["xiang", "ni", "le"], 9),
    ("好想你", ["hao", "xiang", "ni"], 9),
    ("喜欢你", ["xi", "huan", "ni"], 9),
    ("辛苦啦", ["xin", "ku", "la"], 9),
]

CURATED_BIGRAMS = {
    "你": ["好", "在干嘛", "吃饭了吗", "睡了吗", "有空吗", "现在", "觉得", "怎么"],
    "我": ["也", "刚忙完", "觉得", "想你了", "准备", "刚刚", "其实", "可以", "马上"],
    "你好": ["呀", "啊", "吗", "最近", "在忙吗"],
    "晚上": ["好", "吃什么", "有空吗", "见", "早点睡", "一起", "安排", "几点"],
    "今天": ["晚上", "怎么样", "累不累", "天气", "太忙了", "吃什么", "下班", "辛苦了"],
    "明天": ["见", "有空吗", "一起", "几点", "天气", "早点", "再说", "下午", "晚上"],
    "周末": ["有空吗", "去哪玩", "一起", "愉快", "安排", "在家", "约饭"],
    "最近": ["怎么样", "忙什么呢", "还好吗", "有点累", "天气"],
    "吃饭": ["了吗", "去哪吃", "没", "的时候", "叫我"],
    "下班": ["了吗", "去哪", "一起", "顺路", "回家", "太累了"],
    "晚安": ["好梦", "早点睡", "明天见", "啦", "呀"],
    "早安": ["呀", "醒了吗", "打工人"],
    "谢谢": ["你", "啦", "老板", "辛苦了", "提醒", "关心"],
    "不好意思": ["久等了", "刚才在忙", "忘回了", "打扰了", "啊"],
    "对不起": ["我错了", "别生气了"],
    "没事": ["呀", "的", "不用在意", "慢慢来"],
    "哈哈": ["真的吗", "笑死我了", "太真实了", "可以的"],
    "好": ["的", "呀", "啊", "吧", "看", "吃", "像"],
    "越": ["来", "用", "看", "聊", "想", "说", "走", "多", "好"],
    "越用": ["越顺手", "越", "越好", "越快"],
    "越来越": ["好", "顺手", "喜欢", "开心", "多", "快"],
    "路上": ["小心", "注意安全", "慢点"],
    "早点": ["睡", "休息", "回家", "出发"],
    "收到": ["啦", "明白", "谢谢", "好的"],
    "辛苦": ["啦", "了", "你了", "今天"],
}


def strip_tone(syl: str) -> str:
    """Convert accented pinyin syllable to ASCII lowercase, preserving ü -> v for lv/nv/lve/nve."""
    s = syl.strip().lower().translate(UMLAUT_MAP).replace("u:", "v")
    decomposed = unicodedata.normalize("NFD", s)
    plain = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    if len(plain) >= 2 and plain[0] in ("j", "q", "x", "y") and plain[1] == "v":
        plain = plain[0] + "u" + plain[2:]
    return "".join(ch for ch in plain if "a" <= ch <= "z")


def is_cjk_word(word: str) -> bool:
    return bool(word) and all("\u4e00" <= ch <= "\u9fff" for ch in word)


def syllables_to_t9(syls: list[str]) -> str:
    out = []
    for s in syls:
        for ch in s:
            d = T9_MAP.get(ch)
            if not d:
                return ""
            out.append(d)
    return "".join(out)


def quantize_log10(val: float) -> int:
    q = int(round(val * QUANT_SCALE))
    return max(-30000, min(0, q))


def quantize_bow(val: float) -> int:
    q = int(round(val * QUANT_SCALE))
    return max(-24000, min(12000, q))


def log10_to_q16_unsigned(log10p: float) -> int:
    """Encode log10P in [-15.0, 0.0] to 5-digit unsigned integer 0..30000 (bigger = higher prob)."""
    q = Q16_OFFSET + quantize_log10(log10p)
    return max(0, min(30000, q))


def clean_utterance_to_clauses(raw: str, exclude_set: set[str]) -> list[str]:
    if not raw:
        return []
    s = raw.replace(" ", "").strip()
    if not s or PII_RE.search(s):
        return []
    clauses = []
    for part in CLAUSE_SPLIT_RE.split(s):
        n = len(part)
        if 1 <= n <= 40 and is_cjk_word(part) and part not in exclude_set:
            clauses.append(part)
    return clauses


# ---------------------------------------------------------------------------
# Multiprocessing DAG Segmenter & N-gram Counter
# ---------------------------------------------------------------------------

_W_WORD_COST: dict[str, float] = {}
_W_WORD_ID: dict[str, int] = {}
_W_MAX_LEN = 4
_W_KEPT_BI: set[int] | None = None


def _init_worker(word_cost: dict[str, float], word_id: dict[str, int], kept_bi: set[int] | None):
    global _W_WORD_COST, _W_WORD_ID, _W_KEPT_BI
    _W_WORD_COST = word_cost
    _W_WORD_ID = word_id
    _W_KEPT_BI = kept_bi


def _segment_clause(clause: str) -> list[int]:
    """Fast unigram-DAG Viterbi word segmentation returning vocab word IDs."""
    n = len(clause)
    if n == 1:
        wid = _W_WORD_ID.get(clause)
        return [wid] if wid is not None else []
    word_cost = _W_WORD_COST
    best_cost = [-1e18] * (n + 1)
    back = [0] * (n + 1)
    best_cost[0] = 0.0
    for i in range(n):
        c0 = best_cost[i]
        if c0 <= -1e17:
            continue
        # single char
        ch = clause[i]
        sc1 = word_cost.get(ch, -16.0)
        nc1 = c0 + sc1
        if nc1 > best_cost[i + 1]:
            best_cost[i + 1] = nc1
            back[i + 1] = 1
        # multi-char words 2..4
        max_l = min(_W_MAX_LEN, n - i)
        for l in range(2, max_l + 1):
            w = clause[i : i + l]
            sc = word_cost.get(w)
            if sc is not None:
                nc = c0 + sc
                if nc > best_cost[i + l]:
                    best_cost[i + l] = nc
                    back[i + l] = l
    if best_cost[n] <= -1e17:
        return []
    # backtrack
    tokens: list[int] = []
    pos = n
    word_id = _W_WORD_ID
    while pos > 0:
        l = back[pos]
        if l <= 0:
            return []
        w = clause[pos - l : pos]
        wid = word_id.get(w)
        if wid is None:
            return []
        tokens.append(wid)
        pos -= l
    tokens.reverse()
    return tokens


def _worker_pass1_uni_bi(clauses: list[tuple[str, int]]):
    uni: dict[int, int] = collections.defaultdict(int)
    bi: dict[int, int] = collections.defaultdict(int)
    char_cnt: dict[str, int] = collections.defaultdict(int)
    for clause, weight in clauses:
        for ch in clause:
            char_cnt[ch] += weight
        toks = _segment_clause(clause)
        if not toks:
            continue
        prev = BOS_ID
        uni[BOS_ID] += weight
        for wid in toks:
            uni[wid] += weight
            bi[(prev << 20) | wid] += weight
            prev = wid
        bi[(prev << 20) | EOS_ID] += weight
        uni[EOS_ID] += weight
    return uni, bi, char_cnt


def _worker_pass2_tri(clauses: list[tuple[str, int]]):
    kept_bi = _W_KEPT_BI
    assert kept_bi is not None
    tri: dict[int, int] = collections.defaultdict(int)
    for clause, weight in clauses:
        toks = _segment_clause(clause)
        if not toks:
            continue
        # Sequence: BOS, toks..., EOS
        w0 = BOS_ID
        w1 = toks[0]
        for idx in range(1, len(toks)):
            w2 = toks[idx]
            bg = (w0 << 20) | w1
            if bg in kept_bi:
                tri[(bg << 20) | w2] += weight
            w0, w1 = w1, w2
        # Final trigram ending at EOS
        bg = (w0 << 20) | w1
        if bg in kept_bi:
            tri[(bg << 20) | EOS_ID] += weight
    return tri


# ---------------------------------------------------------------------------
# Binary Writers
# ---------------------------------------------------------------------------

def write_sorted_mmap_bin(path: pathlib.Path, magic: bytes, version: int, entries: list[tuple[str, str]]) -> tuple[int, int]:
    entries_sorted = sorted(entries, key=lambda kv: kv[0].encode("utf-8"))
    payload = bytearray()
    index_bytes = bytearray()
    for key, val in entries_sorted:
        kb = key.encode("utf-8")
        vb = val.encode("utf-8")
        if not kb or not vb or len(kb) > 65535 or len(vb) > 65535:
            continue
        off = len(payload)
        payload.extend(kb)
        payload.extend(vb)
        index_bytes.extend(struct.pack("<IHH", off, len(kb), len(vb)))
    count = len(index_bytes) // 8
    payload_offset = 16 + len(index_bytes)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sIII", magic, version, count, payload_offset))
        f.write(index_bytes)
        f.write(payload)
    return count, path.stat().st_size


def write_gtlm_v2(
    path: pathlib.Path,
    vocab: list[str],
    uni_logp: list[int],
    uni_bow: list[int],
    bi_rows: list[list[tuple[int, int, int]]],
    tri_groups: list[tuple[int, list[tuple[int, int]]]],
) -> tuple[int, int, int, int]:
    """Write GTLM v2 zero-copy mmap Word-ID 1/2/3-gram binary.

    Header (64 bytes, little-endian uint32):
      0..4   magic "GTLM"
      4..8   version = 2
      8..12  vocabCount (V)
      12..16 lmLeadCount (non-empty bigram rows)
      16..20 bigramCount (B)
      20..24 trigramGroupCount (G)
      24..28 trigramCount (T)
      28..32 quantScale (2000)
      32..36 vocabOffsetsStart
      36..40 vocabStringsStart
      40..44 unigramStart
      44..48 bigramRowPtrStart
      48..52 bigramsStart
      52..56 trigramGroupStart
      56..60 trigramsStart
      60..64 reserved (0)
    """
    V = len(vocab)
    assert len(uni_logp) == V and len(uni_bow) == V and len(bi_rows) == V

    # 1. Vocab strings + offsets
    vocab_strings = bytearray()
    vocab_offsets = bytearray()
    for w in vocab:
        vocab_offsets.extend(struct.pack("<I", len(vocab_strings)))
        vocab_strings.extend(w.encode("utf-8"))
    vocab_offsets.extend(struct.pack("<I", len(vocab_strings)))
    # Pad vocab_strings to 4-byte alignment
    while len(vocab_strings) % 4 != 0:
        vocab_strings.append(0)

    # 2. Unigrams: V * (int16 logp, int16 bow) = 4B each
    unigram_bytes = bytearray(V * 4)
    for wid in range(V):
        struct.pack_into("<hh", unigram_bytes, wid * 4, uni_logp[wid], uni_bow[wid])

    # 3. Bigrams CSR: rowPtr (V+1)*4B + bigrams B*8B (uint32 w2, int16 logp, int16 bow)
    row_ptr = bytearray((V + 1) * 4)
    B = sum(len(r) for r in bi_rows)
    lm_lead_count = sum(1 for r in bi_rows if r)
    bigrams_bytes = bytearray(B * 8)
    cur_b = 0
    for w1 in range(V):
        struct.pack_into("<I", row_ptr, w1 * 4, cur_b)
        row = bi_rows[w1]
        for w2, lp, bow in row:
            struct.pack_into("<Ihh", bigrams_bytes, cur_b * 8, w2, lp, bow)
            cur_b += 1
    struct.pack_into("<I", row_ptr, V * 4, cur_b)
    assert cur_b == B

    # 4. Trigram groups sorted by bgIdx: (G+1)*8B (uint32 bgIdx, uint32 triOff) + trigrams T*6B (uint32 w3, int16 logp)
    tri_groups.sort(key=lambda x: x[0])
    G = len(tri_groups)
    T = sum(len(g[1]) for g in tri_groups)
    tri_group_bytes = bytearray((G + 1) * 8)
    trigrams_bytes = bytearray(T * 6)
    cur_t = 0
    for g_idx, (bg_idx, entries) in enumerate(tri_groups):
        struct.pack_into("<II", tri_group_bytes, g_idx * 8, bg_idx, cur_t)
        for w3, lp in entries:
            struct.pack_into("<Ih", trigrams_bytes, cur_t * 6, w3, lp)
            cur_t += 1
    struct.pack_into("<II", tri_group_bytes, G * 8, 0xFFFFFFFF, cur_t)
    assert cur_t == T

    off = 64
    vocab_offsets_start = off
    off += len(vocab_offsets)
    vocab_strings_start = off
    off += len(vocab_strings)
    unigram_start = off
    off += len(unigram_bytes)
    bigram_row_ptr_start = off
    off += len(row_ptr)
    bigrams_start = off
    off += len(bigrams_bytes)
    trigram_group_start = off
    off += len(tri_group_bytes)
    trigrams_start = off
    off += len(trigrams_bytes)

    header = struct.pack(
        "<4s15I",
        b"GTLM",
        2,
        V,
        lm_lead_count,
        B,
        G,
        T,
        QUANT_SCALE,
        vocab_offsets_start,
        vocab_strings_start,
        unigram_start,
        bigram_row_ptr_start,
        bigrams_start,
        trigram_group_start,
        trigrams_start,
        0,
    )
    assert len(header) == 64

    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "wb") as f:
        f.write(header)
        f.write(vocab_offsets)
        f.write(vocab_strings)
        f.write(unigram_bytes)
        f.write(row_ptr)
        f.write(bigrams_bytes)
        f.write(tri_group_bytes)
        f.write(trigrams_bytes)

    return V, B, T, path.stat().st_size


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------

def load_valid_syllables(repo: pathlib.Path) -> set[str]:
    valid = {"lv", "nv", "lve", "nve"}
    p = repo / "Keyboard" / "pinyin-chars.tsv"
    for line in p.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        syl = line.split("\t", 1)[0].strip()
        if syl:
            valid.add(syl)
    return valid


def load_exclude_sentences(path: pathlib.Path | None) -> set[str]:
    out: set[str] = set()
    if path and path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if s and not s.startswith("#"):
                out.add(s.split("\t", 1)[0].strip())
    return out


def stream_corpus_batches(
    src_dir: pathlib.Path,
    exclude_set: set[str],
    batch_size: int = 120_000,
    max_lccc_dialogs: int = 0,
):
    """Yield batches of (clause, weight) from verified open-licensed spoken corpora."""
    buf: list[tuple[str, int]] = []

    def push(raw: str, weight: int):
        for clause in clean_utterance_to_clauses(raw, exclude_set):
            buf.append((clause, weight))

    # 1. CrossWOZ train (Apache-2.0, daily dining/hotel/travel/metro spoken dialogue, 3x weight)
    woz_path = src_dir / "crosswoz_train.json.zip"
    if woz_path.exists():
        with zipfile.ZipFile(woz_path) as z:
            data = json.loads(z.read(z.namelist()[0]).decode("utf-8"))
            for dlg in data.values():
                for msg in dlg.get("messages", []):
                    push(msg.get("content", ""), 3)
                    if len(buf) >= batch_size:
                        yield buf
                        buf = []

    # 2. KdConv train (Apache-2.0, multi-turn Chinese spoken dialogue, 2x weight)
    kd_path = src_dir / "kdconv_data.zip"
    if kd_path.exists():
        with zipfile.ZipFile(kd_path) as z:
            for name in z.namelist():
                if name.endswith("train.json"):
                    data = json.loads(z.read(name).decode("utf-8"))
                    for dlg in data:
                        for msg in dlg.get("messages", []):
                            push(msg.get("message", ""), 2)
                            if len(buf) >= batch_size:
                                yield buf
                                buf = []

    # 3. LCCC-base train (MIT, ~6.82M real Chinese daily chat dialogues)
    lccc_path = src_dir / "lccc_base_train.jsonl.gz"
    if lccc_path.exists():
        n_dlg = 0
        with gzip.open(lccc_path, "rt", encoding="utf-8") as f:
            for line in f:
                n_dlg += 1
                if max_lccc_dialogs > 0 and n_dlg > max_lccc_dialogs:
                    break
                try:
                    dialog = json.loads(line)
                except json.JSONDecodeError:
                    continue
                for utt in dialog:
                    push(utt, 1)
                    if len(buf) >= batch_size:
                        yield buf
                        buf = []

    if buf:
        yield buf


def main():
    parser = argparse.ArgumentParser(description="Build Goutou v5.0.21 Spoken 2/3-gram LM & Lexicon mmap assets")
    parser.add_argument("--repo", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parent.parent)
    parser.add_argument("--src", type=pathlib.Path, default=pathlib.Path(os.environ.get("TEMP", "/tmp")) / "goutou_lm_corpus")
    parser.add_argument("--exclude-tsv", type=pathlib.Path, default=None)
    parser.add_argument("--max-vocab", type=int, default=100_000)
    parser.add_argument("--max-bigrams", type=int, default=1_000_000)
    parser.add_argument("--max-trigrams", type=int, default=750_000)
    parser.add_argument("--max-lccc-dialogs", type=int, default=0, help="0 = full 6.82M LCCC-base train")
    parser.add_argument("--workers", type=int, default=max(2, min(10, (os.cpu_count() or 4) - 2)))
    args = parser.parse_args()

    repo = args.repo.resolve()
    src_dir = args.src.resolve()
    exclude_path = args.exclude_tsv or (repo / "tools" / "TypingBench" / "eval-dev.tsv")
    exclude_set = load_exclude_sentences(exclude_path)
    t_all = time.time()

    print(f"[Config] repo={repo} src={src_dir} workers={args.workers} excluded_dev={len(exclude_set)}", flush=True)
    valid_syls = load_valid_syllables(repo)

    # ------------------------------------------------------------------
    # 1. Load dictionaries (rime-wanxiang CC-BY-4.0 + mozillazg MIT)
    # ------------------------------------------------------------------
    print("1. Loading dictionaries (zi.dict.yaml, jichu.dict.yaml, duoyin.dict.yaml, pinyin-data)...", flush=True)
    char_freq_dict: dict[str, int] = {}
    char_readings: dict[str, list[str]] = collections.defaultdict(list)

    with open(src_dir / "zi.dict.yaml", encoding="utf-8") as f:
        past = False
        for line in f:
            s = line.strip()
            if s == "...":
                past = True
                continue
            if not past or not s or s.startswith("#"):
                continue
            parts = s.split("\t")
            if len(parts) < 3:
                continue
            ch = parts[0].strip()
            if len(ch) != 1 or not is_cjk_word(ch):
                continue
            py = strip_tone(parts[1])
            if py not in valid_syls:
                continue
            try:
                freq = int(parts[2])
            except ValueError:
                continue
            char_freq_dict[ch] = char_freq_dict.get(ch, 0) + freq
            if py not in char_readings[ch]:
                char_readings[ch].append(py)

    # Also ensure every char in Keyboard/pinyin-chars.tsv is included
    for line in (repo / "Keyboard" / "pinyin-chars.tsv").read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t", 1)
        if len(parts) < 2:
            continue
        syl = parts[0].strip()
        for grp in parts[1].split("|"):
            for ch in grp:
                if is_cjk_word(ch):
                    char_freq_dict.setdefault(ch, 5)
                    if syl not in char_readings[ch]:
                        char_readings[ch].append(syl)

    # Parse jichu.dict.yaml (2..4 char words + very high-freq 5-char idioms)
    # Keep (word, joined_py) -> (freq, syls) AND word -> best_jichu_freq
    jichu_entries: dict[tuple[str, str], tuple[int, list[str]]] = {}
    word_jichu_freq: dict[str, int] = {}

    def register_dict_word(word: str, syls: list[str], freq: int):
        joined = "".join(syls)
        if len(joined) > 28:
            return
        key = (word, joined)
        prev = jichu_entries.get(key)
        if prev is None or freq > prev[0]:
            jichu_entries[key] = (freq, syls)
        if freq > word_jichu_freq.get(word, 0):
            word_jichu_freq[word] = freq
        # Normalize colloquial zhei/nei -> also register standard zhe/na
        alt = list(syls)
        changed = False
        for i, ch in enumerate(word):
            if ch == "这" and alt[i] == "zhei":
                alt[i] = "zhe"; changed = True
            elif ch in ("那", "哪") and alt[i] == "nei":
                alt[i] = "na"; changed = True
            elif ch == "谁" and alt[i] == "shui":
                alt[i] = "shei"; changed = True
            elif ch == "谁" and alt[i] == "shei":
                alt[i] = "shui"; changed = True
        if changed:
            aj = "".join(alt)
            ak = (word, aj)
            aprev = jichu_entries.get(ak)
            if aprev is None or freq > aprev[0]:
                jichu_entries[ak] = (freq, alt)
        # For lv/nv/lve/nve words, ALSO add u-alias (e.g., kaolu -> 考虑) at slightly lower priority
        if any(x in ("lv", "nv", "lve", "nve") for x in syls):
            ualt = [x.replace("v", "u") for x in syls]
            uj = "".join(ualt)
            uk = (word, uj)
            uprev = jichu_entries.get(uk)
            ufreq = max(10, int(freq * 0.75))
            if uprev is None or ufreq > uprev[0]:
                jichu_entries[uk] = (ufreq, ualt)

    with open(src_dir / "jichu.dict.yaml", encoding="utf-8") as f:
        past = False
        for line in f:
            s = line.strip()
            if s == "...":
                past = True
                continue
            if not past or not s or s.startswith("#"):
                continue
            parts = s.split("\t")
            if len(parts) < 3:
                continue
            word = parts[0].strip()
            wlen = len(word)
            if not (2 <= wlen <= 5) or not is_cjk_word(word):
                continue
            try:
                freq = int(parts[2].strip())
            except ValueError:
                continue
            # Restrict 5-char entries to very common idioms/terms to prevent whole-sentence memorization
            if wlen == 5 and freq < 15000:
                continue
            if freq < 15:
                continue
            raw_syls = parts[1].strip().split()
            if len(raw_syls) != wlen:
                continue
            syls = [strip_tone(x) for x in raw_syls]
            if any(x not in valid_syls for x in syls):
                continue
            register_dict_word(word, syls, freq)

    # Supplement with duoyin.dict.yaml (CC-BY-4.0)
    duoyin_path = src_dir / "duoyin.dict.yaml"
    if duoyin_path.exists():
        with open(duoyin_path, encoding="utf-8") as f:
            past = False
            for line in f:
                s = line.strip()
                if s == "...":
                    past = True
                    continue
                if not past or not s or s.startswith("#"):
                    continue
                parts = s.split("\t")
                if len(parts) < 2:
                    continue
                word = parts[0].strip()
                if not (2 <= len(word) <= 4) or not is_cjk_word(word):
                    continue
                syls = [strip_tone(x) for x in parts[1].strip().split()]
                if len(syls) != len(word) or any(x not in valid_syls for x in syls):
                    continue
                freq = int(parts[2]) if len(parts) >= 3 and parts[2].isdigit() else 200
                register_dict_word(word, syls, max(freq, 200))

    # Curated modern words (keep NineKeyCheck regressions intact)
    for word, syls, bucket in CURATED_MODERN_WORDS:
        boost_freq = {9: 400000, 8: 60000, 7: 15000}.get(bucket, 2000)
        register_dict_word(word, syls, boost_freq)

    print(f"   Loaded {len(char_freq_dict):,} chars, {len(word_jichu_freq):,} unique words ({len(jichu_entries):,} word-pinyin pairs)", flush=True)

    # ------------------------------------------------------------------
    # 2. Build LM Vocabulary (ID 0=<s>, ID 1=</s>, ID 2..V-1 sorted UTF-8)
    # ------------------------------------------------------------------
    # Include all common single chars (top ~7,500) + top ~92,500 2..4 char words by jichu freq
    top_chars = [ch for ch, _ in sorted(char_freq_dict.items(), key=lambda kv: (-kv[1], kv[0]))[:7500]]
    cand_multi = [
        (w, f) for w, f in word_jichu_freq.items()
        if 2 <= len(w) <= 4 and f >= 35
    ]
    cand_multi.sort(key=lambda kv: (-kv[1], len(kv[0]), kv[0]))
    top_multi = [w for w, _ in cand_multi[: args.max_vocab - 2 - len(top_chars)]]

    vocab_words = sorted(set(top_chars) | set(top_multi), key=lambda w: w.encode("utf-8"))
    vocab = [BOS_STR, EOS_STR] + vocab_words
    word_to_id = {w: idx for idx, w in enumerate(vocab)}
    V = len(vocab)
    print(f"2. LM Vocabulary built: V={V:,} (single chars={len(top_chars):,}, multi-char 2..4={len(top_multi):,})", flush=True)

    # Build initial segmenter log-costs from jichu + zi frequencies
    seg_freq: dict[str, float] = {}
    for ch in top_chars:
        # Standalone single chars are slightly discounted vs multi-char words in segmentation
        seg_freq[ch] = max(10.0, char_freq_dict.get(ch, 10) * 0.25)
    for w in top_multi:
        # Only use reasonably real lexical words (>=60) in DAG segmentation
        f = word_jichu_freq.get(w, 0)
        if f >= 60:
            seg_freq[w] = float(f)
    total_seg = sum(seg_freq.values()) + 1.0
    word_cost = {w: math.log(f / total_seg) for w, f in seg_freq.items()}
    # Boost common standalone spoken 1-char function words so they don't get falsely absorbed
    for ch in "我你他她它的了是在有不没很也都就还要会能想来去说看吃喝买睡好吗呢吧啊呀哦嗯啥谁哪那这":
        if ch in word_cost:
            word_cost[ch] += 0.6

    # ------------------------------------------------------------------
    # 3. Pass 1: Parallel segmentation + Unigram & Bigram counting
    # ------------------------------------------------------------------
    print("3. Pass 1: Segmenting spoken corpora (LCCC + KdConv + CrossWOZ) & counting 1/2-grams...", flush=True)
    t1 = time.time()
    uni_counts = [0] * V
    bi_counts: dict[int, int] = collections.defaultdict(int)
    char_corpus_counts: dict[str, int] = collections.defaultdict(int)
    total_clauses = 0

    with concurrent.futures.ProcessPoolExecutor(
        max_workers=args.workers,
        initializer=_init_worker,
        initargs=(word_cost, word_to_id, None),
    ) as ex:
        pending = []
        for batch in stream_corpus_batches(src_dir, exclude_set, batch_size=120_000, max_lccc_dialogs=args.max_lccc_dialogs):
            total_clauses += len(batch)
            pending.append(ex.submit(_worker_pass1_uni_bi, batch))
            if len(pending) >= args.workers * 2:
                done_fut = pending.pop(0)
                u_part, b_part, c_part = done_fut.result()
                for k, v in u_part.items():
                    uni_counts[k] += v
                for k, v in b_part.items():
                    bi_counts[k] += v
                for k, v in c_part.items():
                    char_corpus_counts[k] += v
                if total_clauses % 1_200_000 < 120_000:
                    print(f"   Pass 1 progress: {total_clauses:,} clauses, unique bigrams={len(bi_counts):,} ({time.time()-t1:.1f}s)", flush=True)
        for fut in pending:
            u_part, b_part, c_part = fut.result()
            for k, v in u_part.items():
                uni_counts[k] += v
            for k, v in b_part.items():
                bi_counts[k] += v
            for k, v in c_part.items():
                char_corpus_counts[k] += v

    total_tokens = sum(uni_counts[2:])
    print(f"   Pass 1 done in {time.time()-t1:.1f}s: clauses={total_clauses:,}, tokens={total_tokens:,}, raw bigrams={len(bi_counts):,}", flush=True)

    # ------------------------------------------------------------------
    # 4. Estimate Unigram Probabilities (Spoken Corpus + Gentle Jichu Prior)
    # ------------------------------------------------------------------
    print("4. Estimating unigram log10 probabilities & pruning top bigrams (Stolcke gain)...", flush=True)
    total_jichu = sum(word_jichu_freq.values()) + sum(char_freq_dict.values()) + 1.0
    prior_mass = max(1.0, total_tokens * 0.015)  # 1.5% prior weight so spoken corpus dominates!

    uni_eff = [0.0] * V
    uni_eff[BOS_ID] = float(max(1, uni_counts[BOS_ID]))
    uni_eff[EOS_ID] = float(max(1, uni_counts[EOS_ID]))
    for wid in range(2, V):
        w = vocab[wid]
        c_corp = float(uni_counts[wid])
        if len(w) == 1:
            # Blend standalone word count + small fraction of total char occurrences + tiny zi prior
            c_char_tot = float(char_corpus_counts.get(w, 0))
            c_prior = prior_mass * (char_freq_dict.get(w, 1) / total_jichu) * 0.25
            # Keep standalone count dominant, with smooth floor for chars mostly inside words
            uni_eff[wid] = max(c_corp, c_char_tot * 0.035) + c_prior + 0.2
        else:
            c_prior = prior_mass * (word_jichu_freq.get(w, 1) / total_jichu)
            uni_eff[wid] = c_corp + c_prior + 0.05

    # Ensure BOS/EOS are excluded from normal unigram sum (EOS gets its own probability from actual EOS counts)
    uni_norm_sum = sum(uni_eff[1:])  # EOS + all real words
    p1 = [max(1e-14, uni_eff[i] / uni_norm_sum) for i in range(V)]
    log10_p1 = [max(MIN_LOG10P, math.log10(p1[i])) for i in range(V)]
    log10_p1[BOS_ID] = -1.0  # never emitted as a word

    # Continuation probability for Kneser-Ney interpolation
    # Count how many distinct contexts precede each w2 (among bigrams with c >= 2)
    lead_total: dict[int, int] = collections.defaultdict(int)
    lead_distinct: dict[int, int] = collections.defaultdict(int)
    cont_count = [0] * V
    total_distinct_bi = 0

    for key, cnt in bi_counts.items():
        w1 = key >> 20
        w2 = key & 0xFFFFF
        lead_total[w1] += cnt
        lead_distinct[w1] += 1
        if cnt >= 2:
            cont_count[w2] += 1
            total_distinct_bi += 1
    total_distinct_bi = max(1, total_distinct_bi)

    # Blend 50% KN continuation + 50% unigram for smooth lower-order distribution
    p_cont = [
        0.5 * ((cont_count[i] + 0.5) / (total_distinct_bi + 0.5 * V)) + 0.5 * p1[i]
        for i in range(V)
    ]

    # Compute interpolated P2(w2 | w1) and Stolcke gain for candidate bigrams (c >= 2)
    D2 = 0.75
    bi_candidates: list[tuple[float, int, int, float]] = []  # (gain, w1, w2, p2)
    # Also remember forced minimal NineKeyCheck pairs ("越"->"来", "今天"->"晚上") if they exist in corpus
    for key, cnt in bi_counts.items():
        if cnt < 2:
            continue
        w1 = key >> 20
        w2 = key & 0xFFFFF
        c_w1 = lead_total[w1]
        if c_w1 <= 0:
            continue
        lam1 = (D2 * lead_distinct[w1]) / c_w1
        p2 = max(cnt - D2, 0.0) / c_w1 + lam1 * p_cont[w2]
        p2 = min(0.999, max(1e-14, p2))
        p_bo = max(1e-14, lam1 * p1[w2])
        # Gain = c * |log10(p2 / p_bo)|; give slight priority to BOS & EOS transitions
        ratio_abs = abs(math.log10(p2) - math.log10(p_bo))
        boost = 1.35 if (w1 == BOS_ID or w2 == EOS_ID) else 1.0
        gain = cnt * ratio_abs * boost
        if gain >= 0.35 or (w1 == BOS_ID and cnt >= 4) or (w2 == EOS_ID and cnt >= 4):
            bi_candidates.append((gain, w1, w2, p2))

    print(f"   Bigram candidates (c>=2, gain>=0.35): {len(bi_candidates):,}; selecting top {args.max_bigrams:,}...", flush=True)
    bi_candidates.sort(key=lambda x: -x[0])
    selected_bi = bi_candidates[: args.max_bigrams]
    del bi_candidates

    # Group selected bigrams by w1, compute exact ARPA backoff alpha1(w1), and assign global bgIdx
    bi_by_w1: list[list[tuple[int, float]]] = [[] for _ in range(V)]
    kept_bi_set: set[int] = set()
    p2_lookup: dict[int, float] = {}
    for _, w1, w2, p2 in selected_bi:
        bi_by_w1[w1].append((w2, p2))
        bg_key = (w1 << 20) | w2
        kept_bi_set.add(bg_key)
        p2_lookup[bg_key] = p2
    del selected_bi

    uni_bow_f = [0.0] * V
    bg_key_to_idx: dict[int, int] = {}
    cur_idx = 0
    for w1 in range(V):
        row = bi_by_w1[w1]
        if not row:
            uni_bow_f[w1] = 0.0
            continue
        row.sort(key=lambda x: x[0])
        sum_p2 = 0.0
        sum_p1 = 0.0
        for w2, p2 in row:
            bg_key_to_idx[(w1 << 20) | w2] = cur_idx
            cur_idx += 1
            sum_p2 += p2
            sum_p1 += p1[w2]
        num = max(1e-5, 1.0 - sum_p2)
        den = max(1e-5, 1.0 - sum_p1)
        alpha = max(1e-4, min(2.0, num / den))
        uni_bow_f[w1] = math.log10(alpha)

    print(f"   Selected {cur_idx:,} bigrams across {sum(1 for r in bi_by_w1 if r):,} lead words.", flush=True)

    # ------------------------------------------------------------------
    # 5. Pass 2: Exact Trigram counting ONLY for kept bigrams
    # ------------------------------------------------------------------
    print("5. Pass 2: Counting exact trigrams for kept bigrams...", flush=True)
    t2 = time.time()
    tri_counts: dict[int, int] = collections.defaultdict(int)
    seen_clauses = 0

    with concurrent.futures.ProcessPoolExecutor(
        max_workers=args.workers,
        initializer=_init_worker,
        initargs=(word_cost, word_to_id, kept_bi_set),
    ) as ex:
        pending = []
        for batch in stream_corpus_batches(src_dir, exclude_set, batch_size=120_000, max_lccc_dialogs=args.max_lccc_dialogs):
            seen_clauses += len(batch)
            pending.append(ex.submit(_worker_pass2_tri, batch))
            if len(pending) >= args.workers * 2:
                t_part = pending.pop(0).result()
                for k, v in t_part.items():
                    tri_counts[k] += v
                if seen_clauses % 1_800_000 < 120_000:
                    print(f"   Pass 2 progress: {seen_clauses:,} clauses, unique trigrams={len(tri_counts):,} ({time.time()-t2:.1f}s)", flush=True)
        for fut in pending:
            t_part = fut.result()
            for k, v in t_part.items():
                tri_counts[k] += v

    print(f"   Pass 2 done in {time.time()-t2:.1f}s: raw trigrams={len(tri_counts):,}", flush=True)

    # Compute interpolated P3(w3 | w1, w2) and Stolcke gain
    bg_tri_total: dict[int, int] = collections.defaultdict(int)
    bg_tri_distinct: dict[int, int] = collections.defaultdict(int)
    for tkey, cnt in tri_counts.items():
        bg_key = tkey >> 20
        bg_tri_total[bg_key] += cnt
        bg_tri_distinct[bg_key] += 1

    def get_p2(w1: int, w2: int) -> float:
        hit = p2_lookup.get((w1 << 20) | w2)
        if hit is not None:
            return hit
        return max(1e-14, (10.0 ** uni_bow_f[w1]) * p1[w2])

    D3 = 0.75
    tri_candidates: list[tuple[float, int, int, float]] = []  # (gain, bg_key, w3, p3)
    for tkey, cnt in tri_counts.items():
        if cnt < 2:
            continue
        bg_key = tkey >> 20
        w2 = bg_key & 0xFFFFF
        w3 = tkey & 0xFFFFF
        c_bg = bg_tri_total[bg_key]
        if c_bg <= 0:
            continue
        lam2 = (D3 * bg_tri_distinct[bg_key]) / c_bg
        p2_back = get_p2(w2, w3)
        p3 = max(cnt - D3, 0.0) / c_bg + lam2 * p2_back
        p3 = min(0.999, max(1e-14, p3))
        p_bo = max(1e-14, lam2 * p2_back)
        gain = cnt * abs(math.log10(p3) - math.log10(p_bo))
        if gain >= 0.45:
            tri_candidates.append((gain, bg_key, w3, p3))

    del tri_counts
    print(f"   Trigram candidates (c>=2, gain>=0.45): {len(tri_candidates):,}; selecting top {args.max_trigrams:,}...", flush=True)
    tri_candidates.sort(key=lambda x: -x[0])
    selected_tri = tri_candidates[: args.max_trigrams]
    del tri_candidates

    tri_by_bg: dict[int, list[tuple[int, float]]] = collections.defaultdict(list)
    for _, bg_key, w3, p3 in selected_tri:
        tri_by_bg[bg_key].append((w3, p3))
    del selected_tri

    # Compute exact ARPA backoff alpha2(w1, w2) for bigrams that have kept trigrams
    bi_bow_q: dict[int, int] = {}
    tri_groups: list[tuple[int, list[tuple[int, int]]]] = []
    for bg_key, entries in tri_by_bg.items():
        bg_idx = bg_key_to_idx.get(bg_key)
        if bg_idx is None:
            continue
        w2 = bg_key & 0xFFFFF
        entries.sort(key=lambda x: x[0])
        sum_p3 = 0.0
        sum_p2 = 0.0
        q_entries: list[tuple[int, int]] = []
        for w3, p3 in entries:
            sum_p3 += p3
            sum_p2 += get_p2(w2, w3)
            q_entries.append((w3, quantize_log10(max(MIN_LOG10P, math.log10(p3)))))
        num = max(1e-5, 1.0 - sum_p3)
        den = max(1e-5, 1.0 - sum_p2)
        alpha2 = max(1e-4, min(2.0, num / den))
        bi_bow_q[bg_key] = quantize_bow(math.log10(alpha2))
        tri_groups.append((bg_idx, q_entries))

    # Quantize unigrams and bigrams
    uni_logp_q = [quantize_log10(lp) for lp in log10_p1]
    uni_bow_q = [quantize_bow(bw) for bw in uni_bow_f]
    bi_rows_q: list[list[tuple[int, int, int]]] = [[] for _ in range(V)]
    for w1 in range(V):
        out_row = []
        for w2, p2 in bi_by_w1[w1]:
            bg_key = (w1 << 20) | w2
            lp_q = quantize_log10(max(MIN_LOG10P, math.log10(p2)))
            bow_q = bi_bow_q.get(bg_key, 0)
            out_row.append((w2, lp_q, bow_q))
        bi_rows_q[w1] = out_row

    # ------------------------------------------------------------------
    # 6. Build GTLX v2 (Full Pinyin) & GTD9 v2 (Native T9) with 16-bit log10P
    # ------------------------------------------------------------------
    print("6. Building GTLX v2, GTD9 v2 (16-bit log-prob), GTBG v1, and writing GTLM v2...", flush=True)

    def word_log10p(word: str, jichu_f: int) -> float:
        wid = word_to_id.get(word)
        if wid is not None:
            return log10_p1[wid]
        # OOV word not in LM vocab: estimate smoothly from jichu prior
        c_prior = prior_mass * (jichu_f / total_jichu) + 0.05
        return max(MIN_LOG10P, math.log10(max(1e-14, c_prior / uni_norm_sum)))

    # Score all dictionary entries by real spoken log10P
    scored_entries = []
    for (word, joined), (jfreq, syls) in jichu_entries.items():
        lp = word_log10p(word, jfreq)
        q16 = log10_to_q16_unsigned(lp)
        scored_entries.append((q16, lp, word, joined, syls))
    scored_entries.sort(key=lambda x: (-x[0], len(x[2]), x[2]))

    # Keep enough unique pinyin keys (>150k) and T9 keys (>100k) for NineKeyCheck & high recall
    py_buckets: dict[str, list[tuple[int, str]]] = collections.defaultdict(list)
    t9_buckets: dict[str, list[tuple[int, str, str]]] = collections.defaultdict(list)

    for idx, (q16, _, word, joined, syls) in enumerate(scored_entries):
        if idx < 250_000:
            py_buckets[joined].append((q16, word))
        if idx < 190_000 and 2 <= len(word) <= 5:
            t9 = syllables_to_t9(syls)
            if 4 <= len(t9) <= 24:
                t9_buckets[t9].append((q16, word, "'".join(syls)))

    gtlx_entries = []
    for py, items in py_buckets.items():
        seen = set()
        out = []
        for q16, word in sorted(items, key=lambda x: (-x[0], len(x[1]), x[1])):
            if word in seen:
                continue
            seen.add(word)
            out.append(f"{word}{q16:05d}")
            if len(out) >= 10:
                break
        if out:
            gtlx_entries.append((py, "|".join(out)))

    gtd9_entries = []
    for t9, items in t9_buckets.items():
        seen = set()
        out = []
        for q16, word, syl_str in sorted(items, key=lambda x: (-x[0], len(x[1]), x[1])):
            if word in seen:
                continue
            seen.add(word)
            out.append(f"{word}~{syl_str}~{q16:05d}")
            if len(out) >= 14:
                break
        if out:
            gtd9_entries.append((t9, "|".join(out)))

    # Build GTBG v1 (post-commit next-word associations) from top real spoken bigrams + curated chat leads
    bg_map: dict[str, list[tuple[float, str]]] = collections.defaultdict(list)
    for lead, nxts in CURATED_BIGRAMS.items():
        for i, v in enumerate(nxts):
            bg_map[lead].append((10.0 - i * 0.01, v))
    for w1 in range(2, V):
        lead = vocab[w1]
        if uni_counts[w1] < 50:
            continue
        row = bi_by_w1[w1]
        if not row:
            continue
        top_next = sorted(
            [(p2, vocab[w2]) for w2, p2 in row if w2 >= 2],
            key=lambda x: -x[0],
        )[:10]
        for p2, nxt in top_next:
            bg_map[lead].append((p2, nxt))

    gtbg_entries = []
    for lead, items in bg_map.items():
        seen = set()
        out = []
        for _, nxt in sorted(items, key=lambda x: (-x[0], x[1])):
            if nxt in seen or not nxt:
                continue
            seen.add(nxt)
            out.append(nxt)
            if len(out) >= 10:
                break
        if out:
            gtbg_entries.append((lead, "|".join(out)))

    kb_dir = repo / "Keyboard" / "Resources" / "LexiconPro"
    app_dir = repo / "App" / "Resources" / "LexiconPro"

    v_cnt, b_cnt, t_cnt, s_lm = write_gtlm_v2(
        kb_dir / "goutou_lm_pro.bin", vocab, uni_logp_q, uni_bow_q, bi_rows_q, tri_groups
    )
    c_lex, s_lex = write_sorted_mmap_bin(kb_dir / "goutou_lexicon_pro.bin", b"GTLX", 2, gtlx_entries)
    c_t9, s_t9 = write_sorted_mmap_bin(kb_dir / "goutou_t9_pro.bin", b"GTD9", 2, gtd9_entries)
    c_bg, s_bg = write_sorted_mmap_bin(kb_dir / "goutou_bigram_pro.bin", b"GTBG", 1, gtbg_entries)

    # Sync GTLX + GTBG into App/Resources/LexiconPro (do NOT duplicate GTLM or GTD9 into App)
    app_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kb_dir / "goutou_lexicon_pro.bin", app_dir / "goutou_lexicon_pro.bin")
    shutil.copy2(kb_dir / "goutou_bigram_pro.bin", app_dir / "goutou_bigram_pro.bin")

    print("\n=== Build Summary ===")
    print(f"GTLM v2: V={v_cnt:,}, B={b_cnt:,}, T={t_cnt:,} ({len(tri_groups):,} groups), {s_lm/1024/1024:.2f} MB")
    print(f"GTLX v2: {c_lex:,} pinyin keys, {s_lex/1024/1024:.2f} MB")
    print(f"GTD9 v2: {c_t9:,} T9 digit keys, {s_t9/1024/1024:.2f} MB")
    print(f"GTBG v1: {c_bg:,} bigram leads, {s_bg/1024/1024:.2f} MB")
    print(f"TOTAL Keyboard/Resources/LexiconPro: {(s_lm+s_lex+s_t9+s_bg)/1024/1024:.2f} MB")
    print(f"TOTAL App/Resources/LexiconPro:      {(s_lex+s_bg)/1024/1024:.2f} MB")
    print(f"Elapsed: {time.time()-t_all:.1f}s")


if __name__ == "__main__":
    main()
