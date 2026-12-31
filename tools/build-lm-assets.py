#!/usr/bin/env python3
"""Build Goutou v5.0.15 Statistical Language Model & Native T9 Zero-Copy mmap Assets.

Sources (all properly attributed in THIRD-PARTY.md):
- letiantian/Pinyin2Hanzi (MIT): hmm_transition.json + dag_phrase.json
- amzxyz/rime-wanxiang (CC-BY-4.0): jichu.dict.yaml + zi.dict.yaml + t9_abbrev.dict.yaml
- Curated modern WeChat spoken Chinese vocabulary & conversational bigrams

Outputs (zero-copy mmap binary format: 16B header + sorted 8B index + UTF-8 payload):
1. goutou_lexicon_pro.bin (GTLX): Full-pinyin -> top words with calibrated log-freq buckets (1..9)
2. goutou_t9_pro.bin      (GTD9): Native T9 digits (4..24 digits, 2..5 chars) -> word~syl1'syl2~bucket
3. goutou_lm_pro.bin      (GTLM): Statistical 2-gram log-prob transitions (char/word -> next~score)
4. goutou_bigram_pro.bin  (GTBG): Post-commit conversational next-word associations
"""

import json
import math
import os
import pathlib
import shutil
import struct
import sys
import unicodedata

T9_MAP = {}
for digit, letters in [
    ("2", "abc"), ("3", "def"), ("4", "ghi"), ("5", "jkl"),
    ("6", "mno"), ("7", "pqrs"), ("8", "tuv"), ("9", "wxyz"),
]:
    for ch in letters:
        T9_MAP[ch] = digit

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
    ("周末有空吗", ["zhou", "mo", "you", "kong", "ma"], 9),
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
    ("顺路接你", ["shun", "lu", "jie", "ni"], 8),
    ("想你了", ["xiang", "ni", "le"], 9),
    ("好想你", ["hao", "xiang", "ni"], 9),
    ("喜欢你", ["xi", "huan", "ni"], 9),
    ("辛苦啦", ["xin", "ku", "la"], 9),
    ("改天约饭", ["gai", "tian", "yue", "fan"], 8),
]

CURATED_BIGRAMS = {
    "你": ["好", "在干嘛", "吃饭了吗", "睡了吗", "有空吗", "现在", "觉得", "怎么", "真好看", "太可爱了"],
    "我": ["也", "刚忙完", "觉得", "想你了", "准备", "刚刚", "其实", "可以", "马上", "先去"],
    "你好": ["呀", "啊", "吗", "最近", "在忙吗", "很高兴认识你"],
    "晚上": ["好", "吃什么", "有空吗", "见", "早点睡", "一起", "安排", "几点"],
    "今天": ["怎么样", "累不累", "天气", "太忙了", "开心吗", "吃什么", "下班", "辛苦了", "晚上"],
    "明天": ["见", "有空吗", "一起", "几点", "天气", "早点", "再说", "下午", "晚上"],
    "周末": ["有空吗", "去哪玩", "一起", "愉快", "安排", "在家", "约饭"],
    "最近": ["怎么样", "忙什么呢", "还好吗", "有点累", "发现一家", "天气"],
    "吃饭": ["了吗", "去哪吃", "没", "的时候", "叫我"],
    "下班": ["了吗", "去哪", "一起", "顺路", "回家", "太累了"],
    "晚安": ["好梦", "早点睡", "明天见", "啦", "呀"],
    "早安": ["呀", "今天也要开心", "醒了吗", "打工人"],
    "谢谢": ["你", "啦", "老板", "辛苦了", "提醒", "关心"],
    "不好意思": ["久等了", "刚才在忙", "忘回了", "打扰了", "啊"],
    "对不起": ["我错了", "让你委屈了", "刚刚语气不好", "别生气了"],
    "没事": ["呀", "的", "不用在意", "慢慢来", "随时找我"],
    "哈哈": ["真的吗", "笑死我了", "太真实了", "可以的", "那必须"],
    "好": ["的", "呀", "啊", "吧", "看", "吃", "像", "久不见"],
    "在": ["干嘛呢", "忙吗", "家呢", "外面", "路上", "加班"],
    "想": ["你了", "吃什么", "去哪", "问你", "和你", "起来"],
    "太": ["好了", "可爱了", "厉害了", "棒了", "真实了", "赞了", "辛苦了"],
    "真": ["的吗", "好看", "厉害", "不错", "棒", "懂我", "贴心"],
    "一起": ["吃饭", "看电影", "去吧", "喝咖啡", "散步", "加油", "去"],
    "感觉": ["不错", "挺好的", "有点累", "很舒服", "像你"],
    "可以": ["呀", "的", "吗", "安排", "试试", "一起"],
    "怎么": ["了", "样", "办", "回事", "说", "这么晚"],
    "什么": ["时候", "意思", "情况", "好吃的", "安排"],
    "有点": ["累", "想你", "意思", "忙", "饿了", "心动"],
    "已经": ["到家了", "睡了吗", "吃完", "好了", "在路上"],
    "刚": ["忙完", "看到消息", "到家", "下班", "睡醒", "吃完"],
    "记得": ["吃饭", "早点睡", "带伞", "多穿点", "告诉我", "想我"],
    "别": ["生气了", "太累", "熬夜", "客气", "忘了", "担心"],
    "等": ["你", "一下", "会儿", "有空", "到家告诉我"],
    "去": ["哪吃", "玩", "看看", "洗澡", "睡觉", "上班", "看电影"],
    "看": ["电影", "展", "起来", "你方便", "情况"],
    "喝": ["奶茶", "咖啡", "点东西", "酒", "水"],
    "吃": ["火锅", "烤肉", "日料", "什么", "饭了吗", "宵夜"],
    "越": ["来", "用", "看", "聊", "想", "说", "走", "多", "好", "顺手"],
    "越用": ["越顺手", "越", "越好", "越快", "越香"],
    "越来越": ["好", "顺手", "喜欢", "开心", "多", "快", "晚", "近"],
    "顺手": ["了", "呀", "的", "极了", "好多"],
    "路上": ["小心", "注意安全", "慢点", "顺风"],
    "早点": ["睡", "休息", "回家", "出发"],
    "收到": ["啦", "明白", "马上处理", "谢谢", "好的"],
    "辛苦": ["啦", "了", "你了", "今天"],
    "麻烦": ["你了", "帮我看下", "确认一下", "啦"],
    "方便": ["的话", "吗", "通个电话", "发我一下"],
}


def strip_tone(syl: str) -> str:
    decomposed = unicodedata.normalize("NFD", syl.strip().lower())
    plain = "".join(ch for ch in decomposed if not unicodedata.combining(ch))
    plain = plain.replace("ü", "v").replace("u:", "v")
    return "".join(ch for ch in plain if "a" <= ch <= "z")


def is_cjk_word(word: str) -> bool:
    return bool(word) and all("\u4e00" <= ch <= "\u9fff" for ch in word)


def syllables_to_t9(syls) -> str:
    out = []
    for s in syls:
        for ch in s:
            d = T9_MAP.get(ch)
            if not d:
                return ""
            out.append(d)
    return "".join(out)


def freq_to_bucket(freq: int) -> int:
    """Calibrated logarithmic frequency bucket 1..9 matching modern spoken Chinese distributions."""
    if freq >= 100000:
        return 9
    if freq >= 25000:
        return 8
    if freq >= 6000:
        return 7
    if freq >= 1500:
        return 6
    if freq >= 350:
        return 5
    if freq >= 100:
        return 4
    if freq >= 35:
        return 3
    if freq >= 12:
        return 2
    return 1


def write_sorted_mmap_bin(path: pathlib.Path, magic: bytes, entries: list[tuple[str, str]]) -> tuple[int, int]:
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
        f.write(struct.pack("<4sIII", magic, 1, count, payload_offset))
        f.write(index_bytes)
        f.write(payload)
    return count, path.stat().st_size


def main():
    repo = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent
    src_dir = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else pathlib.Path(
        r"C:\Users\Administrator\.t3\userdata\providers\antigravity\ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32\antigravity-acp\brain\a63749e7-9b4e-464e-8fdb-05ad63da475b\scratch\lm_src"
    )

    jichu_path = src_dir / "jichu.dict.yaml"
    hmm_tr_path = src_dir / "hmm_transition.json"
    dag_phrase_path = src_dir / "dag_phrase.json"
    for p in [jichu_path, hmm_tr_path, dag_phrase_path]:
        assert p.exists(), f"Missing LM source: {p}"

    print("1. Parsing rime-wanxiang jichu.dict.yaml (CC-BY-4.0)...", flush=True)
    # word -> (freq, syllables)
    best_words: dict[tuple[str, str], tuple[int, list[str]]] = {}
    phrase_transitions: dict[str, dict[str, int]] = {}
    bigram_from_phrases: dict[str, list[tuple[int, str]]] = {}

    with open(jichu_path, encoding="utf-8") as f:
        past_header = False
        for line in f:
            s = line.strip()
            if s == "...":
                past_header = True
                continue
            if not past_header or not s or s.startswith("#"):
                continue
            parts = s.split("\t")
            if len(parts) < 3:
                continue
            word = parts[0].strip()
            wlen = len(word)
            if not (2 <= wlen <= 6) or not is_cjk_word(word):
                continue
            try:
                freq = int(parts[2].strip())
            except ValueError:
                continue
            if freq < 18:
                continue
            raw_syls = parts[1].strip().split()
            if len(raw_syls) != wlen:
                continue
            syls = [strip_tone(x) for x in raw_syls]
            if any(not x for x in syls):
                continue
            joined = "".join(syls)
            if len(joined) > 30:
                continue
            key = (word, joined)
            prev = best_words.get(key)
            if prev is None or freq > prev[0]:
                best_words[key] = (freq, syls)

            # Extract high-signal word/subword transitions from 3..5 char high-freq phrases
            if freq >= 900 and 3 <= wlen <= 5:
                if wlen == 3:
                    p2, s1 = word[:2], word[2:]
                    phrase_transitions.setdefault(p2, {})[s1] = phrase_transitions.get(p2, {}).get(s1, 0) + freq
                    bigram_from_phrases.setdefault(p2, []).append((freq, s1))
                    if freq >= 2400:
                        p1, s2 = word[:1], word[1:]
                        phrase_transitions.setdefault(p1, {})[s2] = phrase_transitions.get(p1, {}).get(s2, 0) + freq
                        bigram_from_phrases.setdefault(p1, []).append((freq, s2))
                elif wlen == 4:
                    p2, s2 = word[:2], word[2:]
                    phrase_transitions.setdefault(p2, {})[s2] = phrase_transitions.get(p2, {}).get(s2, 0) + freq
                    bigram_from_phrases.setdefault(p2, []).append((freq, s2))
                    if freq >= 2400:
                        p3, s1 = word[:3], word[3:]
                        phrase_transitions.setdefault(p3, {})[s1] = phrase_transitions.get(p3, {}).get(s1, 0) + freq
                elif wlen == 5 and freq >= 1800:
                    p2, s3 = word[:2], word[2:]
                    phrase_transitions.setdefault(p2, {})[s3] = phrase_transitions.get(p2, {}).get(s3, 0) + freq
                    p3, s2 = word[:3], word[3:]
                    phrase_transitions.setdefault(p3, {})[s2] = phrase_transitions.get(p3, {}).get(s2, 0) + freq

    print(f"   Parsed {len(best_words):,} modern words (freq >= 18) from jichu.dict.yaml", flush=True)

    print("2. Merging Pinyin2Hanzi dag_phrase.json (MIT) + curated modern chat words...", flush=True)
    dag_data = json.loads(dag_phrase_path.read_text(encoding="utf-8"))
    dag_added = 0
    for py_csv, items in dag_data.items():
        syls = [strip_tone(x) for x in py_csv.split(",")]
        if not (2 <= len(syls) <= 5) or any(not x for x in syls):
            continue
        joined = "".join(syls)
        if len(joined) > 26:
            continue
        for word, prob in items[:3]:
            if len(word) != len(syls) or not is_cjk_word(word):
                continue
            est_freq = max(25, int(prob * 8000))
            key = (word, joined)
            if key not in best_words and est_freq >= 40:
                best_words[key] = (est_freq, syls)
                dag_added += 1
    print(f"   Added {dag_added:,} supplemental phrases from Pinyin2Hanzi dag_phrase.json", flush=True)

    for word, syls, bucket in CURATED_MODERN_WORDS:
        joined = "".join(syls)
        boost_freq = {9: 500000, 8: 60000, 7: 15000, 6: 3500}.get(bucket, 1000)
        key = (word, joined)
        prev = best_words.get(key)
        if prev is None or boost_freq > prev[0]:
            best_words[key] = (boost_freq, syls)

    # Sort all words by frequency descending and select top budgets:
    # - GTLX (Full Pinyin): top 220,000 words (~5.5 MB mmap)
    # - GTD9 (Native T9):   top 150,000 words (2..5 chars, ~5.2 MB mmap)
    ranked_words = sorted(best_words.items(), key=lambda kv: (-kv[1][0], len(kv[0][0]), kv[0][0]))

    print("3. Building GTLX (Full-Pinyin Pro Lexicon) & GTD9 (Native T9 2..5 char Index)...", flush=True)
    py_buckets: dict[str, list[tuple[int, int, str]]] = {}
    t9_buckets: dict[str, list[tuple[int, int, str, str]]] = {}

    for idx, ((word, joined), (freq, syls)) in enumerate(ranked_words):
        b = freq_to_bucket(freq)
        if idx < 220_000:
            py_buckets.setdefault(joined, []).append((freq, b, word))
        if idx < 150_000 and 2 <= len(word) <= 5:
            t9 = syllables_to_t9(syls)
            if 4 <= len(t9) <= 24:
                syl_str = "'".join(syls)
                t9_buckets.setdefault(t9, []).append((freq, b, word, syl_str))

    gtlx_entries = []
    for py, items in py_buckets.items():
        seen = set()
        out = []
        for freq, b, word in sorted(items, key=lambda x: (-x[0], len(x[2]), x[2])):
            if word in seen:
                continue
            seen.add(word)
            out.append(f"{word}{b}")
            if len(out) >= 7:
                break
        if out:
            gtlx_entries.append((py, "|".join(out)))

    gtd9_entries = []
    for t9, items in t9_buckets.items():
        seen = set()
        out = []
        for freq, b, word, syl_str in sorted(items, key=lambda x: (-x[0], len(x[2]), x[2])):
            if word in seen:
                continue
            seen.add(word)
            out.append(f"{word}~{syl_str}~{b}")
            if len(out) >= 8:
                break
        if out:
            gtd9_entries.append((t9, "|".join(out)))

    print("4. Building GTLM (Statistical 2-Gram Language Model from Pinyin2Hanzi HMM + Modern Phrases)...", flush=True)
    hmm_tr = json.loads(hmm_tr_path.read_text(encoding="utf-8")).get("data", {})
    lm_map: dict[str, dict[str, int]] = {}

    # 4a. Character-to-character real statistical transition log-probabilities (MIT Pinyin2Hanzi)
    for prev_ch, trans in hmm_tr.items():
        if not is_cjk_word(prev_ch) or not isinstance(trans, dict):
            continue
        scored = []
        for nxt_ch, prob in trans.items():
            if nxt_ch == "default" or not is_cjk_word(nxt_ch):
                continue
            if prob < 0.0025:
                continue
            # Quantize log10(prob) into 18..90 transition score
            q = int(round(94.0 + 22.0 * math.log10(min(0.99, prob))))
            q = max(18, min(90, q))
            scored.append((q, nxt_ch))
        if not scored:
            continue
        scored.sort(key=lambda x: (-x[0], x[1]))
        dest = lm_map.setdefault(prev_ch, {})
        for q, nxt_ch in scored[:20]:
            if q > dest.get(nxt_ch, 0):
                dest[nxt_ch] = q

    # 4b. Multi-char word-to-word transitions extracted from modern jichu phrases
    for prev_tok, nxt_counts in phrase_transitions.items():
        total_c = sum(nxt_counts.values())
        if total_c < 1200:
            continue
        scored = []
        for nxt_tok, c in nxt_counts.items():
            if c < 900:
                continue
            p = c / total_c
            # Combine conditional prob & absolute frequency strength
            q = int(round(52.0 + 16.0 * math.log10(max(0.01, p)) + 8.0 * math.log10(max(10.0, c))))
            q = max(28, min(94, q))
            scored.append((q, nxt_tok))
        if not scored:
            continue
        scored.sort(key=lambda x: (-x[0], x[1]))
        dest = lm_map.setdefault(prev_tok, {})
        for q, nxt_tok in scored[:12]:
            if q > dest.get(nxt_tok, 0):
                dest[nxt_tok] = q

    # 4c. Curated high-frequency conversational transitions (top priority for WeChat daily chat)
    for lead, nxts in CURATED_BIGRAMS.items():
        dest = lm_map.setdefault(lead, {})
        for rank, nxt in enumerate(nxts):
            q = max(62, 92 - rank * 3)
            if q > dest.get(nxt, 0):
                dest[nxt] = q

    gtlm_entries = []
    for lead, nxts in lm_map.items():
        top = sorted(nxts.items(), key=lambda x: (-x[1], x[0]))[:20]
        if top:
            gtlm_entries.append((lead, "|".join(f"{tok}~{sc}" for tok, sc in top)))

    # 5. Build upgraded GTBG (post-commit next-word associations)
    bg_map: dict[str, list[tuple[int, str]]] = {}
    for lead, nxts in CURATED_BIGRAMS.items():
        bg_map[lead] = [(9_000_000 - i * 1000, v) for i, v in enumerate(nxts)]
    for lead, items in bigram_from_phrases.items():
        bg_map.setdefault(lead, []).extend(items)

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

    c_lex, s_lex = write_sorted_mmap_bin(kb_dir / "goutou_lexicon_pro.bin", b"GTLX", gtlx_entries)
    c_t9, s_t9 = write_sorted_mmap_bin(kb_dir / "goutou_t9_pro.bin", b"GTD9", gtd9_entries)
    c_lm, s_lm = write_sorted_mmap_bin(kb_dir / "goutou_lm_pro.bin", b"GTLM", gtlm_entries)
    c_bg, s_bg = write_sorted_mmap_bin(kb_dir / "goutou_bigram_pro.bin", b"GTBG", gtbg_entries)

    # Sync GTLX + GTBG into App/Resources/LexiconPro so LexiconCenterView stays aligned without duplicating T9/LM
    app_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kb_dir / "goutou_lexicon_pro.bin", app_dir / "goutou_lexicon_pro.bin")
    shutil.copy2(kb_dir / "goutou_bigram_pro.bin", app_dir / "goutou_bigram_pro.bin")

    print(f"GTLX: {c_lex:,} pinyin keys, {s_lex/1024/1024:.2f} MB")
    print(f"GTD9: {c_t9:,} T9 digit keys, {s_t9/1024/1024:.2f} MB")
    print(f"GTLM: {c_lm:,} 2-gram leads, {s_lm/1024/1024:.2f} MB")
    print(f"GTBG: {c_bg:,} bigram leads, {s_bg/1024/1024:.2f} MB")
    print(f"TOTAL Keyboard/Resources/LexiconPro: {(s_lex+s_t9+s_lm+s_bg)/1024/1024:.2f} MB")


if __name__ == "__main__":
    main()
