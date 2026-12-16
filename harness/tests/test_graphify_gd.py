"""GDScript extractor for graphify (harness/tools/graphify_gd). Runs in graphify's own uv tool environment, since
graphify is not a harness dependency; skipped when `hx graph install` has not been run."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

from hx.commands.graph import tool_python

FIXTURE = Path(__file__).parent / "fixtures" / "graphify_gd"
SCRIPT = """
import json, sys
from pathlib import Path
from graphify_gdscript.patch import apply
from graphify_gdscript.extractor import extract_gdscript
missing = apply()
from graphify import detect, extract
out = {"missing": missing, "registered": ".gd" in detect.CODE_EXTENSIONS and ".gd" in extract._DISPATCH,
       "files": {p: extract_gdscript(Path(p)) for p in sys.argv[1:]}}
print(json.dumps(out))
"""


@pytest.fixture(scope="module")
def extracted():
    py = tool_python()
    if py is None:
        pytest.skip("graphify not installed (hx graph install)")
    files = [str(FIXTURE / "src" / "thing.gd"), str(FIXTURE / "src" / "base_thing.gd")]
    p = subprocess.run([py, "-c", SCRIPT, *files], capture_output=True, text=True, encoding="utf-8")
    if "No module named 'graphify_gdscript'" in p.stderr:
        pytest.skip("graphify installed without the GDScript extractor (hx graph install)")
    assert p.returncode == 0, p.stderr
    return json.loads(p.stdout)


def _labels(result):
    return {n["id"]: n["label"] for n in result["nodes"]}


def test_patch_registers_gd_with_every_table(extracted):
    assert extracted["missing"] == []
    assert extracted["registered"]


def test_declarations_become_nodes(extracted):
    thing = next(v for k, v in extracted["files"].items() if k.endswith("thing.gd") and "base" not in k)
    labels = set(_labels(thing).values())
    assert {"thing.gd", "Thing", "Part", "spin()", "run()", "helper_step()", "Kind", "SMALL", "LARGE"} <= labels
    base = next(v for k, v in extracted["files"].items() if k.endswith("base_thing.gd"))
    assert {"BaseThing", "changed", "make()"} <= set(_labels(base).values())


def test_edges_cover_inheritance_imports_calls_and_uses(extracted):
    thing = next(v for k, v in extracted["files"].items() if k.endswith("thing.gd") and "base" not in k)
    labels = _labels(thing)
    edges = {(labels.get(e["source"], e["source"]), e["relation"], labels.get(e["target"], e["target"]))
             for e in thing["edges"]}
    assert ("Thing", "inherits", "BaseThing") in edges
    assert ("run()", "calls", "helper_step()") in edges
    assert ("run()", "uses", "BaseThing") in edges
    assert ("Thing", "method", "run()") in edges
    assert ("Part", "method", "spin()") in edges
    preloads = [e for e in thing["edges"] if e["relation"] == "imports" and e.get("context") == "preload"]
    assert len(preloads) == 1 and "base_thing" in preloads[0]["target"], "preload(res://...) links the two files"
    callees = {c["callee"] for c in thing["raw_calls"]}
    assert "make" in callees, "Type.static_call() goes to graphify's cross-file pass"
    assert "print" not in callees and "emit" not in callees, "built-ins are left out"
