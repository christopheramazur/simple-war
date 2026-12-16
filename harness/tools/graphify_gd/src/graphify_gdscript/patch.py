"""Teach an installed graphify about .gd files: one extension, one extractor, one language family.

graphify has no extractor plugin hook yet (its extractors/__init__.py calls the registry "a later step"), so this
adds GDScript to the same tables graphify's own languages sit in, each mutated in place so modules that imported a
table by name see the change. It runs lazily: an import hook patches graphify.detect, graphify.extract and
graphify.build just after each one loads, so commands that never load them (the Read/Grep hook guard) pay nothing.
The graphify version is pinned (harness/tools/graphify_gd/pyproject.toml); `hx graph doctor` reports when a table
this needs has moved.
"""

from __future__ import annotations

import importlib.abc
import importlib.machinery
import sys

EXT = ".gd"
LANG = "gdscript"
TARGETS = ("graphify.detect", "graphify.extract", "graphify.build")
missing: list[str] = []


def _put(mod, name: str, value=None) -> None:
    table = getattr(mod, name, None)
    if isinstance(table, dict):
        table.setdefault(EXT, value)
    elif isinstance(table, set):
        table.add(EXT)
    else:
        missing.append(f"{mod.__name__}.{name}")


def patch_module(mod) -> None:
    """Add GDScript to the tables of one graphify module."""
    name = mod.__name__
    if name == "graphify.detect":
        _put(mod, "CODE_EXTENSIONS")
    elif name == "graphify.extract":
        from graphify_gdscript.extractor import extract_gdscript

        _put(mod, "_DISPATCH", extract_gdscript)
        _put(mod, "_LANG_FAMILY_BY_EXT", LANG)
        # The language-name table beside _LANG_FAMILY_BY_EXT (".jl": "julia", ...), when this version has one.
        for key, table in list(vars(mod).items()):
            if isinstance(table, dict) and table.get(".jl") == "julia" and key != "_LANG_FAMILY_BY_EXT":
                table.setdefault(EXT, LANG)
        try:
            from graphify import extractors

            extractors.LANGUAGE_EXTRACTORS.setdefault(LANG, extract_gdscript)
        except Exception:  # noqa: BLE001
            pass
    elif name == "graphify.build":
        _put(mod, "_EDGE_LANG_FAMILY", LANG)


class _Loader(importlib.abc.Loader):
    def __init__(self, inner):
        self.inner = inner

    def create_module(self, spec):
        return self.inner.create_module(spec)

    def exec_module(self, module):
        self.inner.exec_module(module)
        try:
            patch_module(module)
        except Exception as e:  # noqa: BLE001 - never break graphify itself
            missing.append(f"{module.__name__}: {e}")
        if missing:
            print(f"graphify-gdscript: not applied to {', '.join(missing)}", file=sys.stderr)


class _Finder(importlib.abc.MetaPathFinder):
    def find_spec(self, fullname, path, target=None):
        if fullname not in TARGETS:
            return None
        spec = importlib.machinery.PathFinder.find_spec(fullname, path)
        if spec is not None and spec.loader is not None:
            spec.loader = _Loader(spec.loader)
        return spec


def install() -> None:
    """Patch modules already loaded and hook the rest."""
    if not any(isinstance(f, _Finder) for f in sys.meta_path):
        sys.meta_path.insert(0, _Finder())
    for name in TARGETS:
        if name in sys.modules:
            patch_module(sys.modules[name])


def apply() -> list[str]:
    """Load and patch every target now (tests and `hx graph doctor`). Returns the tables not found."""
    install()
    import importlib

    for name in TARGETS:
        importlib.import_module(name)
    return list(missing)
