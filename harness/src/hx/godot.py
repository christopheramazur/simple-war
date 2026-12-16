"""Read-only facts about the Godot project (no engine launch)."""

from __future__ import annotations

import os
import re
from pathlib import Path

_BIN_RE = re.compile(r"^Godot_v(?P<ver>[\w.\-]+?)-stable_win64(?P<console>_console)?\.exe$")


def binaries(root: Path) -> dict[str, Path]:
    """Map 'editor'/'console' -> binary path for the newest version at repo root.
    A git worktree has no Godot binaries (they are untracked), so it falls back to the main checkout."""
    found = _scan(root)
    if not found:
        from hx import paths
        main = paths.main_root(root)
        if main != root.resolve():
            found = _scan(main)
    return found


def _scan(root: Path) -> dict[str, Path]:
    found: dict[str, tuple[str, Path]] = {}
    for p in root.glob("Godot_v*-stable_win64*.exe"):
        m = _BIN_RE.match(p.name)
        if not m:
            continue
        kind = "console" if m["console"] else "editor"
        if kind not in found or _vkey(m["ver"]) > _vkey(found[kind][0]):
            found[kind] = (m["ver"], p)
    return {k: v[1] for k, v in found.items()}


def binary_version(path: Path) -> str | None:
    m = _BIN_RE.match(path.name)
    return m["ver"] if m else None


def _vkey(v: str) -> tuple[int, ...]:
    return tuple(int(x) for x in re.findall(r"\d+", v))


def read_project(root: Path) -> dict:
    """Parse the bits of project.godot we report on."""
    f = root / "project.godot"
    if not f.exists():
        return {}
    section, info, autoloads = "", {}, []
    for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
        elif "=" in line and not line.startswith(";"):
            key, val = line.split("=", 1)
            if section == "application" and key == "run/main_scene":
                info["main_scene"] = val.strip('"')
            elif section == "application" and key == "config/features":
                info["features"] = re.findall(r'"([^"]+)"', val)
            elif section == "autoload":
                autoloads.append(key)
    info["autoloads"] = autoloads
    return info


def res_to_path(root: Path, res: str) -> Path | None:
    return root / res[len("res://"):] if res.startswith("res://") else None


# a declaration: the name ends at whitespace, a comment or the line end (skips a class_name inside a string template)
CLASS_NAME = re.compile(r"^class_name\s+(\w+)(?=[ \t#\r\n]|$)", re.M)
CACHE_ENTRY = re.compile(r'"class": &"(\w+)".*?"path": "([^"]+)"', re.S)
CACHE = ".godot/global_script_class_cache.cfg"


def class_cache_stale(root: Path) -> list[str]:
    """Why Godot's global class cache is out of date, one reason per problem (empty when it is current).

    A script with a top-level class_name must have an entry in .godot/global_script_class_cache.cfg with the same
    path, and must not be newer than that cache. Godot writes the cache on import, so a checkout with new
    class_name scripts and no import makes GUT report false null failures. Folders with a .gdignore are skipped,
    as Godot skips them."""
    scripts: dict[str, tuple[str, Path]] = {}  # res path -> (class_name, file)
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and not (Path(dirpath, d) / ".gdignore").exists()]
        for name in filenames:
            if not name.endswith(".gd"):
                continue
            f = Path(dirpath, name)
            m = CLASS_NAME.search(f.read_text(encoding="utf-8", errors="replace"))
            if m:
                scripts[f.relative_to(root).as_posix()] = (m.group(1), f)
    if not scripts:
        return []
    cache = root / CACHE
    if not cache.is_file():
        return [f"{CACHE} is missing"]
    entries = CACHE_ENTRY.findall(cache.read_text(encoding="utf-8", errors="replace"))
    known = {path[len("res://"):]: name for name, path in entries}
    why = []
    for rel, (name, f) in sorted(scripts.items()):
        if known.get(rel) != name:
            why.append(f"{name} ({rel}) not in the class cache")
        elif f.stat().st_mtime > cache.stat().st_mtime:
            why.append(f"{rel} is newer than the class cache")
    return why
