"""GDScript support for graphify (https://github.com/Graphify-Labs/graphify), Simple War's code knowledge graph.

Installed into graphify's own tool environment by `hx graph install`; graphify_gdscript.pth calls autopatch() at
interpreter start, so the `graphify` CLI, its MCP server, git hooks and the /graphify skill all read .gd files.
"""

from __future__ import annotations


def autopatch() -> None:
    """Called from graphify_gdscript.pth: hooks graphify's imports, cheaply. Never raises."""
    try:
        from graphify_gdscript.patch import install

        install()
    except Exception as e:  # noqa: BLE001 - never break interpreter start
        import sys

        print(f"graphify-gdscript: not installed ({e})", file=sys.stderr)
