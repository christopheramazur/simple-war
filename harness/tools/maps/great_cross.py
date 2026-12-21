"""Writes data/packages/core/defs/great_cross.json: a 256x256 four-player
overworld laid out like a "cross" random template. Four corner homelands
behind a mountain wall, each with two forted passes, around a rich, strongly
guarded cross of wastes.

    uv run --no-project --with pillow python harness/tools/maps/great_cross.py [--preview out.png]

One quadrant (north-west, player 1) is authored here and reflected to the
north-east (player 3); the map's `mirror` rotates both to the south (players
2 and 4). The land is fixed; loot and camps are `scatter` passes, so they
vary with the match seed. Edit the numbers here, not the JSON.
"""
import json
import math
import random
import sys
from pathlib import Path

N = 256
HALF = N // 2
EDGE = 96  # the homelands are EDGE x EDGE corners; the rest is the cross
ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / "data/packages/core/defs/great_cross.json"
HOME = (36, 36)
PASS_E, PASS_S = (EDGE, 44), (44, EDGE)  # the two ways out of the homeland
CENTRE = (124, 124)
rng = random.Random(256)


def reflect(c, r):
    """East-west mirror of an odd-r hex (exact: odd rows sit half a hex right)."""
    return (N - 1 - c if r % 2 == 0 else N - 2 - c), r


def neighbours(c, r):
    odd = r & 1
    for dc, dr in ((1, 0), (-1, 0), (odd, -1), (odd - 1, -1), (odd, 1), (odd - 1, 1)):
        if 0 <= c + dc < N and 0 <= r + dr < N:
            yield c + dc, r + dr


def walk(points):
    """A chain of neighbouring hexes through the points."""
    out = [points[0]]
    for goal in points[1:]:
        gx, gr = goal[0] + 0.5 * (goal[1] & 1), goal[1]
        while out[-1] != goal:
            out.append(min(neighbours(*out[-1]), key=lambda h: (
                math.hypot((h[0] + 0.5 * (h[1] & 1) - gx) * 1.732, (h[1] - gr) * 1.5), h)))
    return out


def rects(cells):
    """Cells as few row-merged rectangles."""
    left, out = set(cells), []
    for c, r in sorted(cells, key=lambda h: (h[1], h[0])):
        if (c, r) not in left:
            continue
        w = 1
        while (c + w, r) in left:
            w += 1
        h = 1
        while all((c + i, r + h) in left for i in range(w)):
            h += 1
        left -= {(c + i, r + j) for i in range(w) for j in range(h)}
        out.append((c, r, w, h))
    return out


def blob(cx, cy, size):
    """A ragged patch around a hex, inside the quadrant."""
    ph = [rng.uniform(0, 6.28) for _ in range(3)]
    out = set()
    for r in range(max(0, int(cy - size * 1.5)), min(HALF, int(cy + size * 1.5) + 1)):
        for c in range(max(0, int(cx - size * 1.5)), min(HALF, int(cx + size * 1.5) + 1)):
            a = math.atan2(r - cy, c - cx)
            edge = size * (1 + 0.25 * math.sin(2 * a + ph[0]) + 0.15 * math.sin(3 * a + ph[1]) + 0.1 * math.sin(5 * a + ph[2]))
            if math.hypot(c - cx, (r - cy) * 0.9) <= edge:
                out.add((c, r))
    return out


def in_cross(c, r):
    return c >= EDGE or r >= EDGE


# --- the quadrant ----------------------------------------------------------
# Sites: (feature, col, row, owned from the start).
SITES = [
    ("hex_village", *HOME, True), ("hex_mine", 31, 40, True), ("hex_barracks", 41, 33, False),
    ("hex_depot", 33, 30, False), ("hex_mine", 45, 42, False), ("hex_ore_deposit", 27, 33, False),
    ("hex_ore_deposit", 40, 45, False), ("hex_shrine", 24, 24, False),
    # the outer homeland: villages and mines, some under a camp (CAMPS)
    ("hex_village", 72, 22, False), ("hex_village", 22, 72, False), ("hex_village", 74, 74, False),
    ("hex_mine", 80, 30, False), ("hex_mine", 30, 80, False), ("hex_mine", 60, 60, False), ("hex_mine", 12, 12, False),
    ("hex_barracks", 66, 80, False), ("hex_depot", 80, 62, False), ("hex_depot", 58, 14, False),
    ("hex_ore_deposit", 14, 56, False), ("hex_ore_deposit", 56, 34, False), ("hex_ore_deposit", 86, 86, False),
    ("hex_shrine", 84, 10, False), ("hex_shrine", 10, 84, False),
    # the cross: strong guards, rich pay, nothing for free
    ("hex_gold_mine", 112, 20, False), ("hex_gold_mine", 20, 112, False), ("hex_gold_mine", 110, 70, False),
    ("hex_gold_mine", 70, 110, False), ("hex_gold_mine", 108, 108, False),
    ("hex_village", 118, 46, False), ("hex_village", 46, 118, False), ("hex_barracks", 100, 118, False),
    ("hex_depot", 118, 96, False),
    ("hex_vault", 122, 8, False), ("hex_vault", 8, 122, False), ("hex_vault", 104, 88, False), ("hex_vault", 88, 104, False),
    ("hex_vault", 116, 114, False), ("hex_vault", 114, 122, False), ("hex_citadel", *CENTRE, False),
]
CAMPS = [(72, 22), (22, 72), (74, 74), (60, 60), (66, 80), (118, 46), (46, 118), (100, 118), (118, 96)]
ROADS = [
    [HOME, (60, 40), PASS_E, (118, 46), (120, 72), (118, 96), CENTRE],
    [HOME, (40, 60), PASS_S, (46, 118), (72, 120), (100, 118), CENTRE],
    [(60, 40), (72, 22)], [(40, 60), (22, 72)], [(60, 40), (60, 60), (74, 74)],
    # on to the neighbours' halves
    [(118, 46), (HALF - 1, 46)], [(46, 118), (46, HALF - 1)],
    [CENTRE, (HALF - 1, 124)], [CENTRE, (124, HALF - 1)],
]
road = {h for way in ROADS for h in walk(way)}
site_at = {(c, r) for _, c, r, _ in SITES}
forts = {PASS_E, PASS_S}

# The wall: a wavering mountain band on the homeland's edge, closed but for
# one road hex at each pass.
wall = set()
for i in range(EDGE + 3):
    near = min(abs(i - PASS_E[1]), abs(i - EDGE))
    off = 0 if near < 9 else round(1.6 * math.sin(i / 7.0) + 1.1 * math.sin(i / 3.1 + 1))
    for t in range(-2, 2 + (i % 5 == 0)):
        wall |= {(EDGE + off + t, i), (i, EDGE + off + t)}
wall -= road | site_at

keep = {n for h in road | site_at | forts for n in [h, *neighbours(*h)]}
lakes, forest, hills, ridges = set(), set(), set(), set()
for c, r, size in [(52, 24, 4), (24, 52, 4), (84, 50, 5), (50, 84, 5), (8, 34, 4), (110, 34, 3), (34, 110, 3),
                   (104, 56, 4), (56, 104, 4), (124, 84, 4), (84, 124, 4)]:
    lakes |= blob(c, r, size)
for _ in range(34):
    forest |= blob(rng.randrange(2, EDGE - 4), rng.randrange(2, EDGE - 4), rng.uniform(2.5, 6.5))
for _ in range(14):
    hills |= blob(rng.randrange(2, EDGE - 4), rng.randrange(2, EDGE - 4), rng.uniform(2, 5))
left = 22
while left:  # the cross is broken ground
    c, r = rng.randrange(HALF), rng.randrange(HALF)
    if in_cross(c, r):
        hills |= blob(c, r, rng.uniform(2, 5))
        left -= 1
for c, r in [(106, 12), (12, 106), (106, 96), (96, 106), (122, 60), (60, 122), (112, 82), (82, 112)]:
    ridges |= blob(c, r, 2.6)
mountain = wall | (ridges - keep)
lakes -= keep | mountain
hills -= mountain | lakes | site_at
forest -= mountain | lakes | hills | site_at
wastes = {(c, r) for c in range(HALF) for r in range(HALF) if in_cross(c, r)}


# --- passes ------------------------------------------------------------------
def both(cells):
    """The quadrant's cells and their reflections: the top half of the map."""
    out = set(cells) | {reflect(*h) for h in cells}
    # Odd rows' last column has no partner: it takes its neighbour's ground.
    return out | {(N - 1, r) for r in range(1, HALF, 2) if (N - 2, r) in out}


GROUND = {"hex_wastes": both(wastes), "hex_forest": both(forest), "hex_hills": both(hills),
          "hex_lake": both(lakes), "hex_mountain": both(mountain)}
ROAD = both(road)
PLACED = [("hex_pass_fort", *h, False) for h in sorted(forts)] + SITES + [("hex_bandit_camp", *h, False) for h in CAMPS]

passes = [{"op": "fill", "feature": "hex_plains"}]
for f, cells in [*GROUND.items(), ("hex_road", ROAD)]:
    for c, r, w, h in rects(cells):
        passes.append({"op": "place", "feature": f, "col": c, "row": r} if w == h == 1 else
                      {"op": "rect", "feature": f, "col": c, "row": r, "w": w, "h": h})
for f, c, r, owned in PLACED:
    for (x, y), owner in (((c, r), 1), (reflect(c, r), 3)):
        passes.append({"op": "place", "feature": f, "col": x, "row": y, **({"owner": owner} if owned else {})})
LOOT = ["hex_bandit_camp", "hex_supply_cache", "hex_arms_cache"]
AVOID = ["hex_mountain", "hex_lake", "hex_road", "hex_pass_fort", *sorted({s[0] for s in SITES}), *LOOT]
HOMES = [(0, 0, EDGE - 5, EDGE - 5), (N - EDGE + 5, 0, EDGE - 5, EDGE - 5)]
CROSS = [(EDGE + 5, 0, N - 2 * EDGE - 10, EDGE + 4), (0, EDGE + 5, N, HALF - EDGE - 5)]
for areas, table in [
    (HOMES, [("hex_bandit_camp", 12, 6), ("hex_supply_cache", 36, 3), ("hex_arms_cache", 6, 8)]),
    (CROSS, [("hex_vault", 5, 12), ("hex_bandit_camp", 14, 6), ("hex_supply_cache", 30, 3), ("hex_arms_cache", 10, 6)]),
]:
    for c, r, w, h in areas:
        for f, count, spacing in table:
            passes.append({"op": "scatter", "feature": f, "count": count, "spacing": spacing,
                           "col": c, "row": r, "w": w, "h": h, "avoid": AVOID})
starts = []
for player, turn in ((1, lambda c, r: (c, r)), (3, reflect)):
    for commander, at in (("field_commander", (HOME[0] + 1, HOME[1])), ("outrider", (HOME[0], HOME[1] + 1))):
        c, r = turn(*at)
        starts.append({"player": player, "commander": commander, "col": c, "row": r})

FEATURES = [
    ("hex_wastes", {"layer": "ground", "draw_order": 1, "color": "a08a5c", "tile": "kn_hex_wastes", "name": "Wastes", "move_cost": 2}),
    ("hex_mountain", {"layer": "ground", "draw_order": 4, "color": "55504a", "tile": "kn_hex_mountain", "name": "Mountains", "impassable": True}),
    ("hex_pass_fort", {"layout_priority": 4, "color": "8c5a4a", "icon": "icon_barracks", "name": "Pass fort", "controllable": True,
                       "interaction": "stable", "sight": 4, "guard": ["rifle_squad", "heavy_weapons_team", "mortar_team"]}),
    ("hex_gold_mine", {"layout_priority": 2, "color": "c9a23c", "icon": "icon_mine", "name": "Gold mine", "controllable": True,
                       "interaction": "stable", "value_per_turn": 8, "sight": 2, "guard": ["rifle_squad", "assault_squad"]}),
    ("hex_vault", {"layout_priority": 2, "color": "d8b84a", "icon": "icon_arms_cache", "name": "Vault", "interaction": "stable", "cache_value": 30,
                   "items": [{"item": "lmg_kit", "count": 2}, {"item": "marksman_rifle_kit", "count": 2}, {"item": "carapace_plates", "count": 6}],
                   "guard": ["rifle_squad", "heavy_weapons_team", "assault_squad"]}),
    ("hex_citadel", {"layout_priority": 5, "color": "e0c878", "tile": "kn_hex_barracks", "name": "Citadel", "controllable": True,
                     "interaction": "stable", "value_per_turn": 15, "sight": 6, "activities": ["recruit"], "owner_actions": ["buy", "rally"],
                     "recruits": [{"squad": "heavy_weapons_team", "cost": 7}, {"squad": "marksman_team", "cost": 6}, {"squad": "rocket_team", "cost": 7}],
                     "guard": ["heavy_weapons_team", "heavy_weapons_team", "assault_squad", "mortar_team"]}),
]


def write():
    head = {"name": "Great cross (256 x 256, 4 players)", "width": N, "height": N, "base_move_cost": 7,
            "battleforce": {"squads": 4, "value": 450}, "battle_scenario": "ow_field", "convoy_movement": 60,
            "elimination": True, "mirror": True}
    out = ['{"templates": [']
    out += ["\t%s," % json.dumps({"id": i, "kind": "hex_feature", "values": v}) for i, v in FEATURES]
    out.append('\t{"id": "skirmish_great_cross", "kind": "overworld_map", "values": {')
    out += ["\t\t%s: %s," % (json.dumps(k), json.dumps(v)) for k, v in head.items()]
    out.append('\t\t"passes": [')
    out.append(",\n".join("\t\t\t" + json.dumps(p) for p in passes))
    out.append('\t\t],\n\t\t"starts": %s' % json.dumps(starts))
    out.append("\t}}\n]}")
    OUT.write_bytes(("\n".join(out) + "\n").encode())


def check():
    """Homeland and cross meet only at the forts, and every site is reachable."""
    shut = GROUND["hex_mountain"] | GROUND["hex_lake"]

    def flood(blocked):
        seen, todo = {HOME}, [HOME]
        while todo:
            for h in neighbours(*todo.pop()):
                if h[1] < HALF and h not in seen and h not in blocked:
                    seen.add(h)
                    todo.append(h)
        return seen

    home = flood(shut | both(forts))
    leaks = [h for h in home if h[0] > EDGE + 6 or h[1] > EDGE + 6]
    assert not leaks, f"the wall leaks at {leaks[:5]}"
    seen = flood(shut)
    lost = [s for s in PLACED if (s[1], s[2]) not in seen or reflect(s[1], s[2]) not in seen]
    assert not lost, f"unreachable: {lost}"
    return len(home)


def preview(path):
    from PIL import Image
    colour = {"hex_wastes": (160, 138, 92), "hex_forest": (63, 90, 64), "hex_hills": (110, 106, 82),
              "hex_lake": (45, 79, 110), "hex_mountain": (60, 54, 50)}
    im = Image.new("RGB", (N, N), (93, 107, 76))
    top = {h: colour[f] for f, cells in GROUND.items() for h in cells}
    top |= {h: (205, 195, 170) for h in ROAD}
    for f, c, r, owned in PLACED:
        for h in ((c, r), reflect(c, r)):
            top[h] = (255, 60, 60) if f in ("hex_pass_fort", "hex_bandit_camp") else (255, 255, 255) if owned else (255, 210, 60)
    for (c, r), v in top.items():
        im.putpixel((c, r), v)
        im.putpixel((N - 1 - c, N - 1 - r), v)
    im.resize((N * 4, N * 4), 0).save(path)


if __name__ == "__main__":
    size = check()
    write()
    print(f"{OUT.name}: {len(passes)} passes, {OUT.stat().st_size // 1024} KB; homeland {size} hexes")
    if "--preview" in sys.argv:
        preview(sys.argv[sys.argv.index("--preview") + 1])
