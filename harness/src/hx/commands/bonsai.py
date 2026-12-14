"""hx bonsai: deprecated alias of `hx llm` (sw-vh75.7). Same actions; --provider ID still picks the profile."""

from __future__ import annotations

import sys

from hx.commands import llm

HELP = "Deprecated: use hx llm (same actions)"
add_args = llm.add_args


def run(args, broker=None):
    print("hx bonsai is deprecated; use hx llm (same actions, plus profiles and lease)", file=sys.stderr, flush=True)
    return llm.run(args, broker)
