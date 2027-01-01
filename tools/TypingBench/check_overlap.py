#!/usr/bin/env python3
"""Check verbatim sentence overlap between a typing eval TSV and all lexicon sources.

Fails with exit code 1 if > 3.0% of eval sentences appear verbatim in any of:
1. Keyboard/Resources/LexiconPro/goutou_lexicon_pro.bin (GTLX)
2. Keyboard/Resources/LexiconPro/goutou_t9_pro.bin (GTD9)
3. Keyboard/pinyin-words.tsv
4. tools/build-lm-assets.py hardcoded tables (CURATED_MODERN_WORDS / CURATED_BIGRAMS)
"""
import ast
import pathlib
import struct
import sys

MAX_OVERLAP_RATIO = 0.03


def parse_eval_sentences(eval_path: pathlib.Path) -> list[str]:
    sentences: list[str] = []
    for raw in eval_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        cols = [c.strip() for c in line.split("\t")]
        if len(cols) >= 3 and cols[0]:
            sentences.append(cols[0])
    return sentences


def parse_mmap_words(bin_path: pathlib.Path, expected_magic: str) -> set[str]:
    data = bin_path.read_bytes()
    magic = data[:4].decode("ascii")
    if magic != expected_magic:
        raise ValueError(f"{bin_path}: expected magic {expected_magic}, got {magic}")
    _ver, count, payload_offset = struct.unpack("<III", data[4:16])
    words: set[str] = set()
    pos = 16
    for _ in range(count):
        off, klen, vlen = struct.unpack("<IHH", data[pos : pos + 8])
        pos += 8
        vstart = payload_offset + off + klen
        val = data[vstart : vstart + vlen].decode("utf-8", errors="ignore")
        for item in val.split("|"):
            if not item:
                continue
            word = item.rstrip("0123456789") if expected_magic == "GTLX" else item.split("~", 1)[0]
            if word:
                words.add(word)
    return words


def parse_pinyin_words_tsv(tsv_path: pathlib.Path) -> set[str]:
    words: set[str] = set()
    for line in tsv_path.read_text(encoding="utf-8").splitlines():
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        for item in parts[1].split("|"):
            word = item.rstrip("0123456789").strip()
            if word:
                words.add(word)
    return words


def parse_build_lm_hardcoded(py_path: pathlib.Path) -> set[str]:
    words: set[str] = set()
    tree = ast.parse(py_path.read_text(encoding="utf-8"))
    for node in ast.walk(tree):
        if not isinstance(node, ast.Assign):
            continue
        for target in node.targets:
            if not isinstance(target, ast.Name):
                continue
            if target.id not in ("CURATED_MODERN_WORDS", "CURATED_BIGRAMS"):
                continue
            value = ast.literal_eval(node.value)
            if isinstance(value, list):
                for row in value:
                    if isinstance(row, (tuple, list)) and row and isinstance(row[0], str):
                        words.add(row[0])
            elif isinstance(value, dict):
                for lead, nexts in value.items():
                    if isinstance(lead, str):
                        words.add(lead)
                    if isinstance(nexts, list):
                        for nxt in nexts:
                            if isinstance(nxt, str):
                                words.add(nxt)
                                if isinstance(lead, str):
                                    words.add(lead + nxt)
    return words


def main() -> int:
    if len(sys.argv) < 3:
        print("Usage: check_overlap.py <repoDir> <evalTsv>", file=sys.stderr)
        return 2

    repo = pathlib.Path(sys.argv[1])
    eval_path = pathlib.Path(sys.argv[2])
    sentences = parse_eval_sentences(eval_path)
    if not sentences:
        print(f"ERROR: no valid sentences in {eval_path}", file=sys.stderr)
        return 2

    gtlx = parse_mmap_words(repo / "Keyboard/Resources/LexiconPro/goutou_lexicon_pro.bin", "GTLX")
    gtd9 = parse_mmap_words(repo / "Keyboard/Resources/LexiconPro/goutou_t9_pro.bin", "GTD9")
    pw = parse_pinyin_words_tsv(repo / "Keyboard/pinyin-words.tsv")
    hardcoded = parse_build_lm_hardcoded(repo / "tools/build-lm-assets.py")

    sources = [
        ("goutou_lexicon_pro.bin", gtlx),
        ("goutou_t9_pro.bin", gtd9),
        ("pinyin-words.tsv", pw),
        ("build-lm-assets.py", hardcoded),
    ]

    hits: list[tuple[str, list[str]]] = []
    for s in sentences:
        matched = [name for name, vocab in sources if s in vocab]
        if matched:
            hits.append((s, matched))

    ratio = len(hits) / len(sentences)
    print(
        f"Eval lexicon overlap: {len(hits)}/{len(sentences)} ({ratio * 100:.2f}%), "
        f"threshold <= {MAX_OVERLAP_RATIO * 100:.1f}%"
    )
    for sent, matched in hits:
        print(f"  overlap: {sent} <- {', '.join(matched)}")

    if ratio > MAX_OVERLAP_RATIO:
        print(
            f"FAIL: eval overlap {ratio * 100:.2f}% exceeds {MAX_OVERLAP_RATIO * 100:.1f}% limit!",
            file=sys.stderr,
        )
        return 1
    print("OK: eval lexicon overlap within limit")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
