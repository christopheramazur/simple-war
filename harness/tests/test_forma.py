"""hx forma: the verb is registered and, where Node is installed, runs the pinned build."""

import shutil

import pytest

from hx.cli import build_parser
from hx.commands import forma


def test_the_verb_passes_everything_through():
    args = build_parser().parse_args(["forma", "eval", "--strict", "--out", "x.glb", "x.forma"])
    assert args.forma_args == ["eval", "--strict", "--out", "x.glb", "x.forma"]


@pytest.mark.skipif(shutil.which("node") is None or shutil.which("npm") is None, reason="needs Node.js")
def test_spec_runs():
    r = forma.run(build_parser().parse_args(["forma", "spec"]))
    assert r.data.get("exit") == 0, r.data
    assert "box(" in r.data.get("output", "")
