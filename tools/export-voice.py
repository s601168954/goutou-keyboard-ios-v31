"""把 server/voice.py 里的范例和把关规则导出给手机端：python tools/export-voice.py

电脑端是唯一的源头，手机端读这份 JSON，两边挑出来的候选才一样。单测会检查导出的是不是最新。
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from server import voice  # noqa: E402

TARGET = ROOT / "Shared" / "Voice" / "voice.json"

if __name__ == "__main__":
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_text(json.dumps(voice.export(), ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(TARGET, TARGET.stat().st_size, "bytes")
