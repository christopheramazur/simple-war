"""Recolours two of the package's CC0 Kenney hexes into wastes and mountains:
uv run --no-project --with pillow python harness/tools/maps/great_cross_tiles.py"""
from pathlib import Path

from PIL import Image

HEX = Path(__file__).resolve().parents[3] / "data/packages/core/art/kenney/hex"
for src, dst, tint, gain in (("plains", "wastes", (201, 170, 112), 1.0), ("hills", "mountain", (128, 122, 118), 0.8)):
    im = Image.open(HEX / f"{src}.png").convert("RGBA")
    grey = [(r * 3 + g * 6 + b) // 10 for r, g, b, a in im.getdata() if a]
    mean = sum(grey) / len(grey)
    im.putdata([(*(min(255, round(t * gain * ((r * 3 + g * 6 + b) / 10) / mean)) for t in tint), a) for r, g, b, a in im.getdata()])
    im.save(HEX / f"{dst}.png")
    print(dst, im.size)
