"""Paints own sprites for arena creatures (sw-l1su.75, .105), one at a time, and replaces the creature's sprite block.
  python harness/art/arena_sprites_own.py [--port-only] creature ...   (rows from arena_sprites.tsv)
The outline check fails most creature paintings but the baked sheets are fine, so a failed skin is ported anyway
when its sprites folder exists. Log: D:/ai-art/arena_sprites_own.jsonl."""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFS = ROOT / "data/packages/arena/defs"
SKINS = Path("D:/ai-art/skins")
LOG = Path("D:/ai-art/arena_sprites_own.jsonl")
HX = str(ROOT / "harness/bin/hx")


def rows():
    for line in (ROOT / "harness/art/arena_sprites.tsv").read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#"):
            n, s, p = line.split("\t")
            yield n, s, p


def hx(*args):
    return subprocess.run(["C:/Program Files/Git/bin/bash.exe", HX, *args], capture_output=True, text=True, cwd=ROOT)


def replace_sprite(name, block):
    for f in sorted(DEFS.glob("*.json")):
        lines = f.read_text(encoding="utf-8").split("\n")
        for i, line in enumerate(lines):
            if f'"id": "{name}", "kind": "creature"' in line:
                body = line.strip()
                comma = body.endswith(",")
                t = json.loads(body.rstrip(","))
                t["values"]["sprite"] = block
                lead = line[:len(line) - len(line.lstrip())]
                lines[i] = lead + json.dumps(t, ensure_ascii=False) + ("," if comma else "")
                f.write_text("\n".join(lines), encoding="utf-8", newline="\n")
                return True
    return False


def log(d):
    with LOG.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(d) + "\n")


def main():
    args = sys.argv[1:]
    port_only = "--port-only" in args
    only = [a for a in args if not a.startswith("--")]
    table = {n: (s, p) for n, s, p in rows()}
    for name in only:
        subject, paint = table[name]
        skin = f"{subject}-arena-{name}"
        if not port_only:
            print(name, "painting", flush=True)
            r = hx("art", "skin", subject, f"arena-{name}", paint)
            Path(f"D:/ai-art/skin_{name}.log").write_text(r.stdout + r.stderr, encoding="utf-8")
        if not (SKINS / skin / "sprites").exists():
            print(name, "SKIN FAILED", flush=True)
            log({"creature": name, "ok": False, "step": "skin"})
            continue
        r = hx("art", "port", skin, name, "--package", "arena", "--json")
        block = None
        for line in reversed(r.stdout.splitlines()):
            if line.startswith('{"verb"'):
                d = json.loads(line)
                block = d["data"].get("sprite") if d.get("ok") else None
                break
        if block is None or not replace_sprite(name, block):
            print(name, "PORT FAILED", flush=True)
            log({"creature": name, "ok": False, "step": "port"})
            continue
        log({"creature": name, "ok": True})
        print(name, "done", flush=True)


if __name__ == "__main__":
    main()
