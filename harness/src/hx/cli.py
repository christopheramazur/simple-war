"""hx: the single entry point for the harness (DESIGN.md §1).

Each verb lives in hx.commands.<verb> and exposes:
    HELP: str
    add_args(parser) -> None      (optional)
    run(args) -> hx.output.Result
"""

from __future__ import annotations

import argparse
import importlib
import sys

from hx import __version__

# Verbs by area (sw-vh75.10): `hx --help` lists them in these groups. Add a verb to its group.
GROUPS = {
    "orient & read": ["status", "doctor", "task", "find", "scan", "slice", "wt-status", "graph"],
    "game": ["godot", "sim", "factory", "arena", "workshop", "visual", "ui"],
    "content": ["do", "art", "forma", "music"],
    "agent context & experiments": ["context", "experiment", "ab", "settings"],
    "local models & providers": ["llm", "delegate", "bench", "providers", "secrets", "gateway", "mcp", "bonsai"],
    "telemetry": ["ingest", "report", "otel", "tag", "mine", "reflect", "worker"],
    "automation": ["autopilot", "human"],
}
VERBS = [v for vs in GROUPS.values() for v in vs]


def grouped_help() -> str:
    width = max(len(g) for g in GROUPS)
    return "verbs by area:\n" + "\n".join(f"  {g:<{width}}  {' '.join(vs)}" for g, vs in GROUPS.items()) + \
        "\n\nhx <verb> --help for a verb's options; every verb takes --json and -v."


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="hx", description="Simple War agent harness", epilog=grouped_help(),
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--version", action="version", version=f"hx {__version__}")
    sub = p.add_subparsers(dest="verb", required=True, metavar="<verb>", help=argparse.SUPPRESS)
    for name in VERBS:
        mod = importlib.import_module(f"hx.commands.{name.replace('-', '_')}")
        sp = sub.add_parser(name, help=mod.HELP, description=mod.HELP)
        sp.add_argument("--json", action="store_true", help="machine-readable output")
        sp.add_argument("-v", "--verbose", action="store_true", help="show passing checks too")
        if hasattr(mod, "add_args"):
            mod.add_args(sp)
        sp.set_defaults(_mod=mod)
    return p


def main(argv: list[str] | None = None) -> int:
    # Windows consoles default to cp1252; keep output UTF-8 for agents.
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    args = build_parser().parse_args(argv)
    result = args._mod.run(args)
    print(result.to_json() if args.json else result.to_text(verbose=args.verbose))
    return result.exit_code


if __name__ == "__main__":
    sys.exit(main())
