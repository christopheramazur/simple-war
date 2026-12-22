"""GDScript (.gd) extractor for graphify, in the shape of graphify's own per-language extractors.

One file in, ``{"nodes", "edges", "raw_calls"}`` out, built from the tree-sitter-gdscript AST:

- the file, its ``class_name`` (or the file itself when it has none), inner classes, functions, signals and enums;
- ``inherits`` for ``extends Type`` and ``imports`` for ``extends "res://..."``, ``preload("res://...")`` and
  ``load("res://...")``;
- ``calls`` inside one file (EXTRACTED), and raw calls that graphify's shared cross-file pass binds by name
  (bare calls, and ``Type.static_call()`` on a capitalised receiver: a ``class_name`` or a preloaded const);
- ``uses`` for type annotations and capitalised receivers (``BattleRules.LOS_DEPTH``), as sourceless stubs that
  graphify's corpus pass collapses onto the real ``class_name`` definition.

Engine types (Node, Vector2, ...) are left out: they are defined nowhere in the repo, so they would only add
unresolved stubs.
"""

from __future__ import annotations

import os
from pathlib import Path

from graphify.extractors.base import _file_stem, _make_id, _read_source_bytes, _read_text
from graphify.ids import DeclIdRegistry

# Built-in and engine types that are never a class of ours. A capitalised name not listed here and defined
# nowhere in the repo stays a stub; listing the common ones keeps the graph free of them.
BUILTIN_TYPES = frozenset("""
void bool int float String StringName NodePath Variant Object RefCounted Resource Node Node2D Node3D Control
Array Dictionary Callable Signal Color Rect2 Rect2i Vector2 Vector2i Vector3 Vector3i Vector4 Vector4i
Transform2D Transform3D Basis Quaternion Plane AABB Projection RID PackedByteArray PackedInt32Array
PackedInt64Array PackedFloat32Array PackedFloat64Array PackedStringArray PackedVector2Array PackedVector3Array
PackedColorArray PackedVector4Array SceneTree Viewport Window CanvasItem CanvasLayer Camera2D Camera3D Sprite2D
Sprite3D Label Button RichTextLabel LineEdit TextEdit Panel PanelContainer Container HBoxContainer VBoxContainer
GridContainer MarginContainer ScrollContainer CenterContainer TabContainer OptionButton CheckBox CheckButton
SpinBox Slider HSlider VSlider ProgressBar TextureRect ColorRect ItemList Tree TreeItem PopupMenu Popup
AcceptDialog ConfirmationDialog FileDialog Timer Tween Texture2D ImageTexture Image Font FontFile Theme StyleBox
StyleBoxFlat InputEvent InputEventKey InputEventMouseButton InputEventMouseMotion InputEventJoypadButton
InputEventAction Input OS Engine Time JSON FileAccess DirAccess ConfigFile ResourceLoader ResourceSaver
PackedScene AnimationPlayer AudioStreamPlayer AudioStream Mesh MeshInstance3D Material ShaderMaterial
StandardMaterial3D Environment WorldEnvironment DirectionalLight3D Area2D Area3D CollisionShape2D Shape2D
SubViewport SubViewportContainer HTTPRequest Thread Mutex Semaphore RandomNumberGenerator Expression RegEx
RegExMatch ProjectSettings DisplayServer ClassDB Performance EditorPlugin EditorInterface Callable GDScript
Script MultiplayerAPI ENetMultiplayerPeer HashingContext Marshalls Geometry2D Geometry3D Engine TranslationServer
ThemeDB TextServer TextLine TextParagraph Line2D Polygon2D Path2D Curve Curve2D Gradient AStar2D AStarGrid2D
Separator HSeparator VSeparator ReferenceRect NinePatchRect TextureButton MenuButton LinkButton BaseButton
Range ButtonGroup Shortcut InputMap Range GraphEdit GraphNode SplitContainer HSplitContainer VSplitContainer
FlowContainer HFlowContainer VFlowContainer AspectRatioContainer BoxContainer Os Error MainLoop
""".split())

# Calls that are GDScript or engine built-ins, never a function of ours.
BUILTIN_CALLS = frozenset("""
print prints printt printerr print_rich push_error push_warning str int float bool len range abs absf absi
min max mini maxi minf maxf clamp clampi clampf floor ceil round sqrt pow sign signi signf lerp lerpf
inverse_lerp snapped is_instance_valid is_zero_approx is_equal_approx typeof type_string var_to_str
str_to_var assert preload load get_node get_tree get_parent get_viewport add_child remove_child queue_free
emit connect disconnect is_connected call_deferred set_deferred super new duplicate hash randi randf
randi_range randf_range seed deg_to_rad rad_to_deg posmod fmod wrapi wrapf instance_from_id weakref
Vector2 Vector2i Vector3 Vector3i Color Rect2 Rect2i Array Dictionary PackedStringArray PackedInt32Array
PackedFloat32Array PackedVector2Array PackedByteArray Callable StringName NodePath await
""".split())


def _project_root(path: Path) -> Path | None:
    """The folder holding project.godot above `path` (res:// is relative to it)."""
    p = path.resolve().parent
    for d in (p, *p.parents):
        if (d / "project.godot").is_file():
            return d
    return None


def extract_gdscript(path: Path) -> dict:
    """Extract the classes, functions, signals, enums, imports, calls and type uses of a .gd file."""
    try:
        import tree_sitter_gdscript as tsgd
        from tree_sitter import Language, Parser
    except ImportError:
        return {"nodes": [], "edges": [], "error": "tree-sitter-gdscript not installed"}
    try:
        source = _read_source_bytes(path)
        root = Parser(Language(tsgd.language())).parse(source).root_node
    except Exception as e:  # noqa: BLE001 - graphify extractors report, never raise
        return {"nodes": [], "edges": [], "error": str(e)}

    stem = _file_stem(path)
    str_path = str(path)
    nodes: list[dict] = []
    edges: list[dict] = []
    raw_calls: list[dict] = []
    seen: set[str] = set()
    project = _project_root(path)

    def text(n) -> str:
        return _read_text(n, source)

    def line_of(n) -> int:
        return n.start_point[0] + 1

    def add_node(nid: str, label: str, line: int, **extra) -> None:
        if nid not in seen:
            seen.add(nid)
            nodes.append({"id": nid, "label": label, "file_type": "code", "source_file": str_path,
                          "source_location": f"L{line}", **extra})

    def add_edge(src: str, tgt: str, relation: str, line: int, confidence: str = "EXTRACTED",
                 context: str | None = None) -> None:
        e = {"source": src, "target": tgt, "relation": relation, "confidence": confidence,
             "source_file": str_path, "source_location": f"L{line}", "weight": 1.0}
        if context:
            e["context"] = context
        edges.append(e)

    def stub(name: str) -> str:
        """A sourceless node for a name defined in another file; graphify's corpus pass rewires it."""
        nid = _make_id(name)
        if nid not in seen:
            seen.add(nid)
            nodes.append({"id": nid, "label": name, "file_type": "code", "source_file": "",
                          "source_location": "", "origin_file": str_path})
        return nid

    def file_id_of(res: str) -> str | None:
        """The graph id of the file a res:// path names, in the same form graphify gave this file."""
        if project is None or not res.startswith("res://"):
            return None
        target = project / res[len("res://"):]
        if not target.suffix == ".gd" or not target.is_file():
            return None
        if path.is_absolute():
            return _make_id(str(target.resolve()))
        return _make_id(os.path.relpath(target.resolve(), Path.cwd()))

    def string_value(n) -> str:
        return text(n).strip().strip("\"'")

    file_nid = _make_id(str_path)
    add_node(file_nid, path.name, 1)
    registry = DeclIdRegistry(reserved_ids=(file_nid,))

    def decl(name: str, kind: str, *scope: str) -> str:
        return registry.resolve(_make_id(stem, *scope, name), name, kind, seen)

    local_funcs: dict[str, str] = {}        # name -> node id, for same-file calls
    preload_consts: dict[str, str] = {}     # const name -> file id it preloads
    bodies: list[tuple[str, object]] = []

    def use_type(type_node, scope_nid: str) -> None:
        if type_node is None:
            return
        for ident in _identifiers(type_node):
            name = text(ident)
            if name[:1].isupper() and name not in BUILTIN_TYPES and name not in preload_consts:
                add_edge(scope_nid, stub(name), "uses", line_of(ident), confidence="INFERRED", context="type")

    def child(n, kind: str):
        return next((c for c in n.children if c.type == kind), None)

    def walk(n, scope_nid: str, class_scope: tuple[str, ...]) -> None:
        for c in n.children:
            t = c.type
            if t == "class_name_statement":
                name_n = child(c, "name")
                if name_n is not None:
                    cls = decl(text(name_n), "type")
                    add_node(cls, text(name_n), line_of(c))
                    add_edge(file_nid, cls, "contains", line_of(c))
                    nonlocal_state["class_nid"] = cls
            elif t == "extends_statement":
                owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                _extends(c, owner)
            elif t == "class_definition":
                name_n = child(c, "name")
                if name_n is None:
                    continue
                name = text(name_n)
                owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                cls = decl(name, "type", *class_scope)
                add_node(cls, name, line_of(c))
                add_edge(owner, cls, "contains", line_of(c))
                ext = child(c, "extends_statement")
                if ext is not None:
                    _extends(ext, cls)
                body = child(c, "class_body")
                if body is not None:
                    walk(body, cls, (*class_scope, name))
            elif t in ("function_definition", "constructor_definition"):
                name_n = child(c, "name")
                name = text(name_n) if name_n is not None else "_init"
                owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                fn = decl(name, "fn", *class_scope)
                add_node(fn, f"{name}()", line_of(c))
                add_edge(owner, fn, "method" if owner != file_nid else "contains", line_of(c))
                if not class_scope:
                    local_funcs.setdefault(name, fn)
                params = child(c, "parameters")
                if params is not None:
                    for p in params.children:
                        use_type(child(p, "type"), fn)
                use_type(child(c, "type"), fn)
                body = child(c, "body")
                if body is not None:
                    bodies.append((fn, body))
            elif t == "signal_statement":
                name_n = child(c, "name")
                if name_n is not None:
                    owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                    sig = decl(text(name_n), "signal", *class_scope)
                    add_node(sig, text(name_n), line_of(c), metadata={"kind": "signal"})
                    add_edge(owner, sig, "contains", line_of(c))
            elif t == "enum_definition":
                name_n = child(c, "name")
                if name_n is not None:
                    owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                    en = decl(text(name_n), "type", *class_scope)
                    add_node(en, text(name_n), line_of(c))
                    add_edge(owner, en, "contains", line_of(c))
                    members = child(c, "enumerator_list")
                    for m in (members.children if members is not None else []):
                        if m.type == "enumerator" and m.children:
                            mn = _make_id(stem, *class_scope, text(name_n), text(m.children[0]))
                            add_node(mn, text(m.children[0]), line_of(m))
                            add_edge(en, mn, "case_of", line_of(m))
            elif t in ("const_statement", "variable_statement"):
                name_n = child(c, "name")
                value = c.children[-1] if c.children else None
                res = _preloaded(value)
                if res is not None:
                    target = file_id_of(res)
                    if target is not None:
                        add_edge(file_nid, target, "imports", line_of(c), context="preload")
                        if name_n is not None:
                            preload_consts[text(name_n)] = target
                owner = nonlocal_state["class_nid"] if scope_nid == file_nid else scope_nid
                use_type(child(c, "type"), owner)
                if value is not None and res is None:
                    bodies.append((owner, value))

    def _preloaded(value) -> str | None:
        """'res://...' when `value` is preload("res://...") or load("res://...")."""
        if value is None or value.type != "call" or not value.children:
            return None
        if text(value.children[0]) not in ("preload", "load"):
            return None
        args = child(value, "arguments")
        s = child(args, "string") if args is not None else None
        return string_value(s) if s is not None else None

    def _extends(ext, owner: str) -> None:
        s = child(ext, "string")
        if s is not None:
            target = file_id_of(string_value(s))
            if target is not None:
                add_edge(owner, target, "imports", line_of(ext), context="extends")
            return
        type_n = child(ext, "type")
        if type_n is not None:
            name = text(type_n).split(".")[0]
            if name and name not in BUILTIN_TYPES:
                add_edge(owner, stub(name), "inherits", line_of(ext))

    nonlocal_state = {"class_nid": file_nid}
    walk(root, file_nid, ())

    def raw_call(caller: str, callee: str, n) -> None:
        raw_calls.append({"caller_nid": caller, "callee": callee, "is_member_call": False,
                          "source_file": str_path, "source_location": f"L{line_of(n)}"})

    def walk_calls(n, caller: str) -> None:
        t = n.type
        if t in ("function_definition", "class_definition", "lambda"):
            return
        if t == "call" and n.children:
            head = n.children[0]
            if head.type == "identifier":
                name = text(head)
                if name in local_funcs:
                    if local_funcs[name] != caller:
                        add_edge(caller, local_funcs[name], "calls", line_of(n), context="call")
                elif name not in BUILTIN_CALLS and not name[:1].isupper():
                    raw_call(caller, name, n)
                elif name[:1].isupper() and name not in BUILTIN_TYPES:
                    add_edge(caller, stub(name), "uses", line_of(n), confidence="INFERRED", context="call")
        elif t == "attribute" and n.children:
            recv = n.children[0]
            first_call = child(n, "attribute_call")
            if recv.type == "identifier":
                rname = text(recv)
                if rname == "self" and first_call is not None and first_call.children:
                    m = text(first_call.children[0])
                    if m in local_funcs and local_funcs[m] != caller:
                        add_edge(caller, local_funcs[m], "calls", line_of(n), context="call")
                elif rname[:1].isupper() and rname not in BUILTIN_TYPES:
                    if rname in preload_consts:
                        add_edge(caller, preload_consts[rname], "uses", line_of(n), confidence="INFERRED")
                    else:
                        add_edge(caller, stub(rname), "uses", line_of(n), confidence="INFERRED", context="access")
                    if first_call is not None and first_call.children:
                        m = text(first_call.children[0])
                        if m not in BUILTIN_CALLS:
                            raw_call(caller, m, n)
        for c in n.children:
            walk_calls(c, caller)

    for caller, body in bodies:
        walk_calls(body, caller)

    return {"nodes": nodes, "edges": edges, "raw_calls": raw_calls}


def _identifiers(n):
    if n.type == "identifier":
        yield n
        return
    for c in n.children:
        yield from _identifiers(c)
