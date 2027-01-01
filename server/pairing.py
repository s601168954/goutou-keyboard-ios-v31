"""One-time pairing codes and a tiny QR encoder (byte mode, ECC M, versions 1-10) with zero dependencies."""

from __future__ import annotations

import hmac
import secrets
import threading
import time
from typing import Dict, List, Optional, Tuple

PAIR_TTL_SECONDS = 300
MAX_WRONG_TRIES = 5


class PairingDesk:
    """Holds at most one live code: 5 minutes, single use, burned after 5 wrong tries."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._code = ""
        self._expires = 0.0
        self._wrong = 0

    def issue(self) -> Dict[str, object]:
        with self._lock:
            self._code = secrets.token_urlsafe(12)
            self._expires = time.time() + PAIR_TTL_SECONDS
            self._wrong = 0
            return {"code": self._code, "expires_in": PAIR_TTL_SECONDS}

    def claim(self, code: str) -> bool:
        with self._lock:
            if not self._code or time.time() > self._expires:
                self._code = ""
                return False
            if hmac.compare_digest(str(code or "").encode("utf-8"), self._code.encode("utf-8")):
                self._code = ""
                return True
            self._wrong += 1
            if self._wrong >= MAX_WRONG_TRIES:
                self._code = ""
            return False


# --- QR ----------------------------------------------------------------------------------------------------------

# version: (ecc codewords per block, [(block count, data codewords), ...]) at level M
_BLOCKS: Dict[int, Tuple[int, List[Tuple[int, int]]]] = {
    1: (10, [(1, 16)]), 2: (16, [(1, 28)]), 3: (26, [(1, 44)]), 4: (18, [(2, 32)]), 5: (24, [(2, 43)]),
    6: (16, [(4, 27)]), 7: (18, [(4, 31)]), 8: (22, [(2, 38), (2, 39)]), 9: (22, [(3, 36), (2, 37)]),
    10: (26, [(4, 43), (1, 44)]),
}
_ALIGN = {1: [], 2: [6, 18], 3: [6, 22], 4: [6, 26], 5: [6, 30], 6: [6, 34], 7: [6, 22, 38], 8: [6, 24, 42],
          9: [6, 26, 46], 10: [6, 28, 50]}

_EXP, _LOG = [0] * 512, [0] * 256
_x = 1
for _i in range(255):
    _EXP[_i], _LOG[_x] = _x, _i
    _x = (_x << 1) ^ (0x11D if _x & 0x80 else 0)
for _i in range(255, 512):
    _EXP[_i] = _EXP[_i - 255]


def _mul(a: int, b: int) -> int:
    return _EXP[_LOG[a] + _LOG[b]] if a and b else 0


def _ecc(data: List[int], n: int) -> List[int]:
    gen = [1]
    for i in range(n):
        nxt = [0] * (len(gen) + 1)
        for j, g in enumerate(gen):
            nxt[j] ^= g
            nxt[j + 1] ^= _mul(g, _EXP[i])
        gen = nxt
    rem = [0] * n
    for d in data:
        f = d ^ rem[0]
        rem = rem[1:] + [0]
        for i in range(n):
            rem[i] ^= _mul(gen[i + 1], f)
    return rem


def _bch(value: int, poly: int, bits: int) -> int:
    rem = value << bits
    while rem.bit_length() > bits:
        rem ^= poly << (rem.bit_length() - poly.bit_length())
    return (value << bits) | rem


def qr_matrix(text: str) -> List[List[bool]]:
    raw = text.encode("utf-8")
    for ver, (ecc_len, groups) in _BLOCKS.items():
        capacity = sum(c * d for c, d in groups)
        if 4 + (8 if ver < 10 else 16) + 8 * len(raw) <= capacity * 8:
            break
    else:
        raise ValueError("text too long for a QR code")

    bits = "0100" + format(len(raw), "08b" if ver < 10 else "016b") + "".join(format(b, "08b") for b in raw)
    bits += "0" * min(4, capacity * 8 - len(bits))
    bits += "0" * (-len(bits) % 8)
    words = [int(bits[i:i + 8], 2) for i in range(0, len(bits), 8)]
    while len(words) < capacity:
        words.append(0xEC if (len(words) - len(bits) // 8) % 2 == 0 else 0x11)
    blocks, pos = [], 0
    for count, size in groups:
        for _ in range(count):
            blocks.append(words[pos:pos + size])
            pos += size
    eccs = [_ecc(b, ecc_len) for b in blocks]
    stream = [b[i] for i in range(max(map(len, blocks))) for b in blocks if i < len(b)]
    stream += [e[i] for i in range(ecc_len) for e in eccs]
    payload = "".join(format(w, "08b") for w in stream)

    n = 17 + 4 * ver
    grid: List[List[Optional[bool]]] = [[None] * n for _ in range(n)]

    def put(r: int, c: int, v: bool) -> None:
        if 0 <= r < n and 0 <= c < n:
            grid[r][c] = v

    for r0, c0 in ((0, 0), (0, n - 7), (n - 7, 0)):
        for r in range(-1, 8):
            for c in range(-1, 8):
                ring = max(abs(r - 3), abs(c - 3))
                put(r0 + r, c0 + c, ring != 2 and ring != 4)
    for a in _ALIGN[ver]:
        for b in _ALIGN[ver]:
            if grid[a][b] is None:
                for r in range(-2, 3):
                    for c in range(-2, 3):
                        put(a + r, b + c, max(abs(r), abs(c)) != 1)
    for i in range(8, n - 8):
        grid[6][i] = grid[i][6] = i % 2 == 0
    if ver >= 7:
        info = _bch(ver, 0x1F25, 12)
        for i in range(18):
            v = bool(info >> i & 1)
            grid[i // 3][n - 11 + i % 3] = grid[n - 11 + i % 3][i // 3] = v

    def write_format(target: List[List[Optional[bool]]], mask: int) -> None:
        info = _bch(mask, 0x537, 10) ^ 0x5412  # level M = 00
        for i in range(15):
            v = bool(info >> i & 1)
            if i < 8:
                target[8][n - 1 - i] = v
                target[i if i < 6 else i + 1][8] = v
            else:
                target[n - 15 + i][8] = v
                target[8][7 if i == 8 else 14 - i] = v
        target[n - 8][8] = True

    write_format(grid, 0)
    free = [[grid[r][c] is None for c in range(n)] for r in range(n)]
    k, col, up = 0, n - 1, True
    while col > 0:
        if col == 6:
            col -= 1
        for r in (range(n - 1, -1, -1) if up else range(n)):
            for c in (col, col - 1):
                if free[r][c]:
                    grid[r][c] = k < len(payload) and payload[k] == "1"
                    k += 1
        col, up = col - 2, not up

    masks = [
        lambda r, c: (r + c) % 2 == 0, lambda r, c: r % 2 == 0, lambda r, c: c % 3 == 0, lambda r, c: (r + c) % 3 == 0,
        lambda r, c: (r // 2 + c // 3) % 2 == 0, lambda r, c: r * c % 2 + r * c % 3 == 0,
        lambda r, c: (r * c % 2 + r * c % 3) % 2 == 0, lambda r, c: ((r + c) % 2 + r * c % 3) % 2 == 0,
    ]

    def penalty(m: List[List[bool]]) -> int:
        score = 0
        for lines in (m, list(zip(*m))):
            for line in lines:
                s = "".join("1" if x else "0" for x in line)
                run = 1
                for i in range(1, n + 1):
                    if i < n and s[i] == s[i - 1]:
                        run += 1
                    else:
                        score += run - 2 if run >= 5 else 0
                        run = 1
                score += 40 * (s.count("10111010000") + s.count("00001011101"))
        score += 3 * sum(m[r][c] == m[r][c + 1] == m[r + 1][c] == m[r + 1][c + 1] for r in range(n - 1) for c in range(n - 1))
        dark = sum(map(sum, m))
        return score + 10 * (abs(dark * 20 - n * n * 10) // (n * n))

    best: Optional[Tuple[int, List[List[bool]]]] = None
    for idx, fn in enumerate(masks):
        cand = [[bool(grid[r][c]) ^ (free[r][c] and fn(r, c)) for c in range(n)] for r in range(n)]
        write_format(cand, idx)  # type: ignore[arg-type]
        p = penalty(cand)
        if best is None or p < best[0]:
            best = (p, cand)
    assert best is not None
    return best[1]


def qr_terminal(matrix: List[List[bool]]) -> str:
    """Two rows per character line; light modules are drawn so it scans on a dark terminal."""
    n = len(matrix)
    dark = lambda r, c: 0 <= r < n and 0 <= c < n and matrix[r][c]
    glyph = {(False, False): "█", (False, True): "▀", (True, False): "▄", (True, True): " "}
    return "\n".join(
        "".join(glyph[(dark(r, c), dark(r + 1, c))] for c in range(-3, n + 3)) for r in range(-3, n + 3, 2)
    )


def qr_svg(matrix: List[List[bool]], scale: int = 8) -> str:
    n = len(matrix)
    size = (n + 8) * scale
    path = "".join(f"M{c + 4} {r + 4}h1v1h-1z" for r in range(n) for c in range(n) if matrix[r][c])
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {n + 8} {n + 8}" '
        f'shape-rendering="crispEdges"><rect width="100%" height="100%" fill="#fff"/><path d="{path}"/></svg>'
    )
