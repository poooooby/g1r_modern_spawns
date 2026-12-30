"""Cut the Japanese display face of src/look (dev tool, not shipped): M PLUS 1p Black down to the
kana, Latin and punctuation, plus whatever lang/ja.lua uses.

    python tools/look_ja_font.py [path/to/MPLUS1p-Black.ttf]     (needs fonttools)

Default source: the sibling WoobOS checkout. Rerun after a new kanji in lang/ja.lua.
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parent / "wooble_os/assets/fonts/mplus/MPLUS1p-Black.ttf"
OUT = ROOT / "assets/fonts/mplus/MPLUS1p-Black-kana.ttf"
chars = {chr(c) for r in ((0x20, 0x7F), (0x3000, 0x3100), (0xFF01, 0xFF5F)) for c in range(*r)}
chars |= set((ROOT / "lang/ja.lua").read_text(encoding="utf-8")) - {"\n", "\r"}
subprocess.check_call([sys.executable, "-m", "fontTools.subset", str(SRC), "--text=" + "".join(sorted(chars)),
                       "--output-file=" + str(OUT)])
print(OUT, OUT.stat().st_size)
