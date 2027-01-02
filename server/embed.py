"""把一句中文变成一串数字，意思近的数字也近。在电脑上几毫秒算完，不联网、不占显卡。

模型是 bge-small-zh-v1.5（MIT），24 MB，放在 `~/.goutou_brain/embed`。没装就返回 None，调用方自己想别的办法。
装：`python server/embed.py --install`
"""

from __future__ import annotations

import hashlib
import os
import subprocess
import sys
import threading
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

try:
    import numpy as np
except ImportError:
    np = None  # type: ignore[assignment]

HOME = Path(os.environ.get("GOUTOU_EMBED_HOME") or Path.home() / ".goutou_brain" / "embed")
SOURCE = "https://huggingface.co/Xenova/bge-small-zh-v1.5/resolve/main/"
FILES = {
    "model.onnx": ("onnx/model_quantized.onnx", "15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc"),
    "vocab.txt": ("vocab.txt", "45bbac6b341c319adc98a532532882e91a9cefc0329aa57bac9ae761c27b291c"),
}
MAX_TOKENS = 200


class Embedder:
    """用到才加载；加载不了就一直返回 None。"""

    def __init__(self, home: Optional[Path] = None) -> None:
        self.home = Path(home) if home else HOME
        self._lock = threading.Lock()
        self._session: Any = None
        self._vocab: Dict[str, int] = {}
        self._broken = np is None

    def ready(self) -> bool:
        return not self._broken and all((self.home / f).exists() for f in FILES)

    def _load(self) -> bool:
        if self._session is not None:
            return True
        if not self.ready():
            return False
        try:
            import onnxruntime as ort

            options = ort.SessionOptions()
            options.intra_op_num_threads, options.log_severity_level = 2, 3
            self._vocab = {w: i for i, w in enumerate((self.home / "vocab.txt").read_text(encoding="utf-8").split("\n"))}
            self._session = ort.InferenceSession(str(self.home / "model.onnx"), options, providers=["CPUExecutionProvider"])
            return True
        except Exception:
            self._broken = True
            return False

    def _ids(self, text: str) -> List[int]:
        """一个汉字一格；字母数字连在一起的按词表拆。"""
        unknown, out = self._vocab.get("[UNK]", 100), []
        word = ""
        for ch in text.lower() + " ":
            if ch.isascii() and ch.isalnum():
                word += ch
                continue
            start = 0
            while start < len(word):
                end = next((e for e in range(len(word), start, -1) if ("##" if start else "") + word[start:e] in self._vocab), 0)
                if not end:
                    out.append(unknown)
                    break
                out.append(self._vocab[("##" if start else "") + word[start:end]])
                start = end
            word = ""
            if not ch.isspace():
                out.append(self._vocab.get(ch, unknown))
        return [self._vocab["[CLS]"], *out[: MAX_TOKENS - 2], self._vocab["[SEP]"]]

    def __call__(self, texts: Sequence[str]) -> Any:
        """→ 每句一行、长度归一的矩阵；用不了返回 None。"""
        with self._lock:
            if not texts or not self._load():
                return None
            try:
                rows = [self._ids(t) for t in texts]
                order = sorted(range(len(rows)), key=lambda i: len(rows[i]))
                out = np.zeros((len(rows), 512), dtype="float32")
                for at in range(0, len(order), 64):
                    part = order[at : at + 64]
                    wide = max(len(rows[i]) for i in part)
                    ids = np.zeros((len(part), wide), dtype="int64")
                    for k, i in enumerate(part):
                        ids[k, : len(rows[i])] = rows[i]
                    got = self._session.run(None, {"input_ids": ids, "attention_mask": (ids > 0).astype("int64"), "token_type_ids": np.zeros_like(ids)})[0][:, 0]
                    out[part] = got / np.linalg.norm(got, axis=1, keepdims=True)
                return out
            except Exception:
                self._broken = True
                return None


def install(home: Optional[Path] = None) -> bool:
    """下载并核对；断了再跑一次就行。走系统代理（HTTPS_PROXY）。"""
    folder = Path(home) if home else HOME
    folder.mkdir(parents=True, exist_ok=True)
    for name, (remote, want) in FILES.items():
        path = folder / name
        if path.exists() and hashlib.sha256(path.read_bytes()).hexdigest() == want:
            continue
        subprocess.run(["curl", "-sSL", "--retry", "3", *(["--ssl-no-revoke"] if os.name == "nt" else []), "-o", str(path) + ".part", SOURCE + remote], check=False)
        part = Path(str(path) + ".part")
        if not part.exists() or hashlib.sha256(part.read_bytes()).hexdigest() != want:
            return False
        part.replace(path)
    return True


if __name__ == "__main__":
    if "--install" in sys.argv:
        print("装好了" if install() else "没下全，再跑一次")
    else:
        print("装好了" if Embedder().ready() else "还没装：python server/embed.py --install")
