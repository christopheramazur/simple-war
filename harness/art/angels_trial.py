"""Can the local model build 3D models in Blender? (sw-0rao) "Strange and wonderful angels of likeness unknown."

Run on ComfyUI's Python with the normal local model server stopped:  angels_trial.py [OUT_DIR] [--count 4]

1. The local model (Qwen4, with its image reader, from config/llm.toml [profile.vision]) invents the angels.
2. For each, it writes a Blender script defining build(); angels_blender.py runs it and renders three views.
   A Blender error goes back to the model, which sends the whole script again (at most REPAIRS times).
3. It looks at its own render twice: blind ("what is this?"), then against the description (match, wonder).
Writes OUT_DIR/<n>-<name>/ (attempt scripts, renders, model.blend, model.glb), results.json and sheet.png.
"""

import argparse
import base64
import io
import json
import re
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
import walk  # noqa: E402

PORT = 8093
URL = f"http://127.0.0.1:{PORT}"
REPAIRS = 2
BLENDER = walk.CFG["blender"]
WRAPPER = Path(__file__).with_name("angels_blender.py")

INVENT = """Invent {n} strange and wonderful angels of likeness unknown: celestial beings no one has pictured before, in the spirit
of the old descriptions (wheels within wheels, many eyes, many wings, fire) but each your own. Each must be buildable as a
3D model from simple parts (spheres, tori, cylinders, cones, curves, arrays of repeated parts). Give each a short name
and a description of its visible form in 2 to 4 sentences: shapes, how the parts are arranged, materials and colors.
Answer with JSON only: {{"angels": [{{"name": "...", "look": "..."}}]}}"""

SYSTEM = """You write Python scripts for Blender 4.2 that build 3D models. Rules:
- Define build(), which creates the model in the current (empty) scene. Module level: imports and helper functions only.
- Use bpy, bmesh, math, mathutils and random (seeded) only. No file access, no camera, no lights, no render settings, no world.
- bpy.ops.mesh.primitive_*_add and bpy.ops.object.modifier_add work; avoid operators that need a 3D View or edit mode context.
- Materials: node-based Principled BSDF. Its inputs in 4.2 are named "Base Color", "Metallic", "Roughness", "Alpha",
  "Emission Color", "Emission Strength", "Transmission Weight", "Coat Weight".
- The model stands about 2 units tall, centered near the origin. Aim for something striking and well made: clear structure,
  repeated parts placed with math, a few distinct materials, some glow where it belongs.
- Answer with the complete script in one ```python block."""

BLIND = ("This is a render of a 3D model. Without guessing at any intent, describe what you see in two sentences: shapes, "
         "arrangement, materials. Then one line of JSON: {\"looks_like\": \"<a few words>\"}")
JUDGE = ("This render was meant to show: {look}\nJudge it honestly. One line of JSON: {{\"match\": 0-10 (how well it shows the "
         "description), \"wonder\": 0-10 (how strange and wonderful it is as an object), \"craft\": 0-10 (how well made it looks), "
         "\"missing\": [\"what the description has that the render lacks\"]}}")


def chat(messages, max_tokens, thinking=True, temperature=None, timeout=1800):
    body = {"messages": messages, "max_tokens": max_tokens, "seed": 7, "chat_template_kwargs": {"enable_thinking": thinking}}
    if temperature is not None:
        body["temperature"] = temperature
    t0 = time.time()
    d = walk.post(URL + "/v1/chat/completions", body, timeout)
    m = d["choices"][0]["message"]
    u = d.get("usage") or {}
    return m.get("content") or "", {"seconds": round(time.time() - t0, 1), "out_tokens": u.get("completion_tokens"),
                                    "thinking_chars": len(m.get("reasoning_content") or "")}


def image(path):
    b = io.BytesIO()
    Image.open(path).convert("RGB").save(b, "PNG")
    return {"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()}}


def code_of(text):
    blocks = re.findall(r"```(?:python)?\s*\n(.*?)(?:```|$)", text, re.S)  # an unclosed block still counts
    return blocks[-1] if blocks else text


def render(script, out):
    p = subprocess.run([BLENDER, "-b", "--factory-startup", "--python", str(WRAPPER), "--", str(script), str(out)],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=1200)
    f = out / "result.json"
    if f.exists():
        return json.loads(f.read_text(encoding="utf-8"))
    return {"ok": False, "error": "Blender stopped without a result:\n" + (p.stdout + p.stderr)[-2000:]}


def sheet(rows, out):
    w, h, cap = 320, 320, 54
    ok = [r for r in rows if r.get("ok")]
    if not ok:
        return
    im = Image.new("RGB", (w * 3, (h + cap) * len(ok)), (20, 20, 26))
    dr = ImageDraw.Draw(im)
    for i, r in enumerate(ok):
        y = i * (h + cap)
        for j, v in enumerate(("front", "three_quarter", "above")):
            im.paste(Image.open(Path(r["dir"]) / f"{v}.png").convert("RGB").resize((w, h)), (j * w, y + cap))
        s = r.get("judge") or {}
        dr.text((8, y + 6), f"{r['name']}   attempts {r['attempts']}   match {s.get('match', '-')}  wonder {s.get('wonder', '-')}  "
                f"craft {s.get('craft', '-')}", fill=(235, 225, 190))
        dr.text((8, y + 26), f"blind: {(r.get('blind') or {}).get('looks_like', '-')}"[:150], fill=(170, 175, 190))
    im.save(out / "sheet.png")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out", nargs="?", default=str(walk.ROOT / "angels"))
    ap.add_argument("--count", type=int, default=4)
    ap.add_argument("--reuse", help="results.json of an earlier run: build the same angels again")
    ap.add_argument("--think", action="store_true", help="let the model think before each script (in the first run "
                    "24k tokens were all thinking: no attempt reached the script)")
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    v = walk.CFG["vision"]
    args = [x for x in v["args"]]
    args[args.index("-c") + 1] = "49152"
    proc = walk.start([v["exe"], "-m", v["model"], "--mmproj", v["mmproj"], "--host", "127.0.0.1", "--port", str(PORT), *args],
                      URL + "/health", out / "server.log")
    rows = []
    try:
        if a.reuse:
            angels = [{"name": r["name"], "look": r["look"]} for r in json.loads(Path(a.reuse).read_text(encoding="utf-8"))]
        else:
            text, stat = chat([{"role": "user", "content": INVENT.format(n=a.count)}], 8000)
            angels = walk.parse_json(text)["angels"][:a.count]
            walk.say(f"invented {len(angels)} angels in {stat['seconds']}s")
        for n, angel in enumerate(angels, 1):
            d = out / f"{n}-{re.sub(r'[^a-z0-9]+', '_', angel['name'].lower()).strip('_')[:40]}"
            d.mkdir(exist_ok=True)
            row = {"name": angel["name"], "look": angel["look"], "dir": str(d), "attempts": 0, "calls": []}
            messages = [{"role": "system", "content": SYSTEM},
                        {"role": "user", "content": f"Build this angel.\nName: {angel['name']}\nLook: {angel['look']}"}]
            for attempt in range(1, REPAIRS + 2):
                text, stat = chat(messages, 24000 if a.think else 16000, thinking=a.think)
                row["calls"].append(stat)
                script = d / f"attempt{attempt}.py"
                script.write_text(code_of(text), encoding="utf-8")
                res = render(script, d)
                row["attempts"] = attempt
                walk.say(f"{angel['name']}: attempt {attempt} {'ok' if res['ok'] else 'failed'} ({stat['seconds']}s, {stat['out_tokens']} tokens)")
                if res["ok"]:
                    row |= res
                    break
                row["error"] = res["error"][-600:]
                messages += [{"role": "assistant", "content": text},
                             {"role": "user", "content": f"Blender raised this error:\n{res['error'][-2500:]}\nSend the whole corrected script."}]
            if row.get("ok"):
                pic = image(d / "three_quarter.png")
                t, _ = chat([{"role": "user", "content": [pic, {"type": "text", "text": BLIND}]}], 400, thinking=False, temperature=0)
                row["blind_text"], row["blind"] = t, walk.parse_json(t)
                t, _ = chat([{"role": "user", "content": [pic, {"type": "text", "text": JUDGE.format(look=angel["look"])}]}], 400,
                            thinking=False, temperature=0)
                row["judge"] = walk.parse_json(t)
            rows.append(row)
            walk.save_json(out / "results.json", rows)
    finally:
        walk.kill(proc)
    sheet(rows, out)
    walk.say(f"done: {sum(bool(r.get('ok')) for r in rows)}/{len(rows)} built; {out / 'sheet.png'}")


if __name__ == "__main__":
    main()
