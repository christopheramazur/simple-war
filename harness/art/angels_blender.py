"""Blender side of angels_trial.py (sw-0rao): run a model-written build(), then frame, light and render it.

  blender -b --factory-startup --python angels_blender.py -- SCRIPT OUT_DIR

The script only builds geometry and materials; camera, lights, world and render settings are fixed here, so the
trial measures modelling. Writes OUT_DIR/result.json ({"ok", "error" | stats}), front/three_quarter/above.png,
model.blend and model.glb.
"""

import json
import math
import sys
import traceback
from pathlib import Path

import bpy
import mathutils

argv = sys.argv[sys.argv.index("--") + 1:]
script, out = Path(argv[0]).resolve(), Path(argv[1]).resolve()
out.mkdir(parents=True, exist_ok=True)
VIEWS = {"front": (0.0, -1.0, 0.12), "three_quarter": (0.85, -1.0, 0.45), "above": (0.35, -0.45, 1.25)}
SHAPES = {"MESH", "CURVE", "SURFACE", "META", "FONT"}


def finish(data):
    (out / "result.json").write_text(json.dumps(data, indent=1), encoding="utf-8")
    sys.exit(0)


bpy.ops.wm.read_factory_settings(use_empty=True)
try:
    ns = {"__name__": "angel"}
    exec(compile(script.read_text(encoding="utf-8"), str(script), "exec"), ns)
    if "build" not in ns:
        raise NameError("the script defines no build() function")
    ns["build"]()
except BaseException:  # noqa: BLE001 - any failure goes back to the model as text
    finish({"ok": False, "error": traceback.format_exc()[-3000:]})

scene = bpy.context.scene
deps = bpy.context.evaluated_depsgraph_get()
objs = [o for o in scene.objects if o.type in SHAPES and not o.hide_render]
pts, verts, faces, mods, mats, glow = [], 0, 0, set(), set(), False
for o in objs:
    oe = o.evaluated_get(deps)
    pts += [oe.matrix_world @ mathutils.Vector(c) for c in oe.bound_box]
    mods |= {m.type for m in o.modifiers}
    for slot in o.material_slots:
        if slot.material:
            mats.add(slot.material.name)
            for n in (slot.material.node_tree.nodes if slot.material.use_nodes else []):
                if n.type == "EMISSION" or (n.type == "BSDF_PRINCIPLED" and n.inputs["Emission Strength"].default_value > 0
                                            and any(n.inputs["Emission Color"].default_value[:3])):
                    glow = True
    try:
        me = oe.to_mesh()
        verts, faces = verts + len(me.vertices), faces + len(me.polygons)
        oe.to_mesh_clear()
    except RuntimeError:
        pass
if not pts:
    finish({"ok": False, "error": "build() ran but made nothing that renders (no mesh, curve or text objects)"})

lo = mathutils.Vector([min(p[i] for p in pts) for i in range(3)])
hi = mathutils.Vector([max(p[i] for p in pts) for i in range(3)])
center, radius = (lo + hi) / 2, max((hi - lo).length / 2, 0.01)

for o in [o for o in scene.objects if o.type in {"CAMERA", "LIGHT"}]:  # the script was told not to; ours win
    bpy.data.objects.remove(o)
world = bpy.data.worlds.new("trial")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.035, 0.035, 0.05, 1)
scene.world = world


def light(name, kind, energy, direction, size):
    d = bpy.data.lights.new(name, kind)
    d.energy, d.size = energy * radius * radius, size * radius
    o = bpy.data.objects.new(name, d)
    scene.collection.objects.link(o)
    o.location = center + mathutils.Vector(direction).normalized() * radius * 4
    o.rotation_euler = (center - o.location).to_track_quat("-Z", "Y").to_euler()


light("key", "AREA", 260, (-1.0, -1.2, 1.4), 2.0)
light("fill", "AREA", 70, (1.3, -0.6, 0.3), 3.0)
light("rim", "AREA", 220, (0.3, 1.5, 0.9), 1.5)

cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.lens = 50
fov = 2 * math.atan(cam.data.sensor_width / 2 / cam.data.lens)
dist = radius / math.sin(fov / 2) * 1.08
cam.data.clip_end = dist * 10

scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 48
scene.cycles.use_denoising = True
scene.render.resolution_x = scene.render.resolution_y = 640
scene.render.image_settings.file_format = "PNG"
for view, d in VIEWS.items():
    cam.location = center + mathutils.Vector(d).normalized() * dist
    cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = str(out / f"{view}.png")
    bpy.ops.render.render(write_still=True)

bpy.ops.wm.save_as_mainfile(filepath=str(out / "model.blend"))
try:
    bpy.ops.export_scene.gltf(filepath=str(out / "model.glb"), export_format="GLB")
except Exception:  # noqa: BLE001 - the renders are what count
    pass
finish({"ok": True, "objects": len(objs), "verts": verts, "faces": faces, "materials": len(mats), "glow": glow,
        "modifiers": sorted(mods), "size": [round(x, 2) for x in hi - lo]})
