"""Claim/close detection in shell commands (sw-e0a): every importer uses claude_code.task_events."""

import pytest

from hx.importers.claude_code import task_events


@pytest.mark.parametrize("cmd,expect", [
    ("bd update sw-1 --claim", [("claim", "sw-1")]),
    ("cd x && bd update sw-1.2 --claim -q 2>&1 | tail -1", [("claim", "sw-1.2")]),
    ("bd close sw-1", [("close", "sw-1")]),
    ("bd close sw-1 sw-2 --reason=\"done\" && git push", [("close", "sw-1"), ("close", "sw-2")]),
    ("bd close sw-1 2>&1 | tail -1", [("close", "sw-1")]),
    ("hx task claim sw-3", [("claim", "sw-3")]),
    ("hx task close sw-3 --reason x", [("close", "sw-3")]),
    ("bd create --title='x --claim' --type=task", []),
    ("bd update $ID --claim", []),
    ("bd show sw-1", []),
])
def test_task_events_forms(cmd, expect):
    rows = task_events(cmd, "s1", "T")
    assert [(r["source"], r["task_id"]) for r in rows] == expect
    assert all(r["session_id"] == "s1" and r["ts"] == "T" for r in rows)
