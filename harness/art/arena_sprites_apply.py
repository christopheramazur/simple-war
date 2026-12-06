"""Finishes the arena sprite batch (sw-l1su.53): ports every painted skin in arena_sprites.tsv that the batch
did not (a skin that only failed the outline check still renders its sheets; look at its choices.png), and
pastes each creature's sprite block into its template in data/packages/arena/defs/*.json.

  python harness/art/arena_sprites_apply.py [creature ...]   (hx art port is cheap: no GPU, seconds a creature)
Run it on a creature only once its skin has finished (the batch paints them one at a time).
"""
import json
import os
import sys
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFS = ROOT / "data/packages/arena/defs"
SKINS = Path("D:/ai-art/skins")
SPRITES = ROOT / "data/packages/arena/art/sprites"


def rows():
    for line in (ROOT / "harness/art/arena_sprites.tsv").read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#"):
            name, subject, paint = line.split("\t")
            yield name, subject, paint


def port(name, subject):
    p = subprocess.run(["uv", "run", "--project", str(ROOT / "harness"), "--quiet", "hx", "art", "port",
                        f"{subject}-arena-{name}", name, "--package", "arena", "--json"],
                       capture_output=True, text=True, cwd=ROOT, env={**os.environ, "PYTHONPATH": str(ROOT / "harness/src")})
    for line in reversed(p.stdout.splitlines()):
        if line.startswith("{\"verb\""):
            d = json.loads(line)
            return d["data"].get("sprite") if d.get("ok") else None
    return None


def paste(name, block):
    """Writes `block` as the creature's sprite in whichever defs file holds it; True when changed."""
    for f in sorted(DEFS.glob("*.json")):
        s = f.read_text(encoding="utf-8")
        m = re.search(r'\{"id": "%s", "kind": "creature",' % re.escape(name), s)
        if not m:
            continue
        depth, i = 0, m.start()
        while True:
            c = s[i]
            depth += (c == "{") - (c == "}")
            if depth == 0:
                break
            i += 1
        tmpl = s[m.start():i + 1]
        if '"sprite"' in tmpl:
            return False
        # Insert before the closing braces of "values" and the template.
        new = tmpl[:-2].rstrip() + ',\n\t\t"sprite": ' + json.dumps(block) + "}}"
        f.write_text(s[:m.start()] + new + s[i + 1:], encoding="utf-8")
        json.loads(f.read_text(encoding="utf-8"))
        return True
    return False


def has_sprite(name):
    for f in DEFS.glob("*.json"):
        for t in json.loads(f.read_text(encoding="utf-8")).get("templates", []):
            if t["id"] == name and t["kind"] == "creature":
                return "sprite" in t["values"]
    return False


def main():
    only = set(sys.argv[1:])
    for name, subject, _ in rows():
        if only and name not in only:
            continue
        if has_sprite(name):
            print(f"{name}: has its sprite")
            continue
        if not (SKINS / f"{subject}-arena-{name}" / "sprites").exists():
            print(f"{name}: not painted yet")
            continue
        block = port(name, subject)
        if block is None:
            print(f"{name}: port failed")
            continue
        print(f"{name}: sprite pasted" if paste(name, block) else f"{name}: template not found")


if __name__ == "__main__":
    main()
