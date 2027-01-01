"""Cut the Retro look's reading type of src/look (dev tool, not shipped): WoobOS's Galmuri11
(regular and semibold, made by its tools/build_fonts.py) down to Latin, kana and signs, plus
whatever lang/ uses.

    python tools/look_retro_font.py [path/to/woob_os/assets/fonts/galmuri]     (needs fonttools)

Default source: the sibling WoobOS checkout. Rerun after a new character in lang/.
"""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parent / "woob_os/assets/fonts/galmuri"
OUT = ROOT / "assets/fonts/galmuri"
RANGES = ((0x20, 0x7F), (0xA0, 0x180), (0x2010, 0x2040), (0x20A0, 0x20C0), (0x2190, 0x21FF),
          (0x25A0, 0x2700), (0x3000, 0x3100), (0xFF01, 0xFF5F))
chars = {chr(c) for r in RANGES for c in range(*r)}
for path in (ROOT / "lang").glob("*.lua"):
    chars |= set(path.read_text(encoding="utf-8"))
chars -= {"\n", "\r", "\t"}
OUT.mkdir(parents=True, exist_ok=True)
for name in ("Galmuri11-Regular.ttf", "Galmuri11-SemiBold.ttf"):
    subprocess.check_call([sys.executable, "-m", "fontTools.subset", str(SRC / name), "--text=" + "".join(sorted(chars)),
                           "--layout-features=*", "--output-file=" + str(OUT / name)])
    print(OUT / name, (OUT / name).stat().st_size)
shutil.copyfile(SRC / "OFL.txt", OUT / "OFL.txt")
