"""Creature Arena move library generator (sw-l1su.99, docs/design/arena/13-move-library.md).

Writes, from the tables below:
  data/packages/arena/defs/moves_<element>.json  one per element: 58 active abilities
                                                 (29 damaging, 29 other) and their bundles
  data/packages/arena/defs/moves_terrain.json    the hazard and wall features they place
  data/packages/arena/defs/roster_new_types.json the creatures of the five new elements
and patches:
  every creature template's "learnable" list (12 library moves from its element and role),
  the manifest's data list, and the generated tables in 13-move-library.md.

Run from the repo root:  python harness/tools/arena_moves/gen_arena_moves.py
It is deterministic: the same tables give byte-identical files. Hand edits to the
generated files are lost on the next run; change the tables here instead.
"""
import hashlib
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DEFS = ROOT / "data/packages/arena/defs"
MANIFEST = ROOT / "data/packages/arena/manifest.json"
DOC = ROOT / "docs/design/arena/13-move-library.md"
CREATURE_FILES = ["creatures.json", "terrain.json", "roster.json", "lineup.json", "roster_new_types.json"]
LEARNABLE = 12

# --- elements ----------------------------------------------------------------------
# id: name, what the moves are made of (texts), name words, hazard feature, wall feature
# (None: the element sets a landing trap instead of raising a wall).
ELEMENTS = {
    "ember": ("Ember", "fire", ["Cinder", "Kiln", "Pyre", "Ashen", "Scorch", "Forge", "Char", "Smoulder", "Magma", "Hearth", "Brand", "Furnace"], "cinder_bed", None),
    "tide": ("Tide", "water", ["Brine", "Surf", "Swell", "Breaker", "Current", "Deluge", "Spray", "Shoal", "Fathom", "Maelstrom", "Wave", "Foam"], "shallows", None),
    "bloom": ("Bloom", "thorn and sap", ["Thorn", "Bramble", "Petal", "Sap", "Root", "Briar", "Moss", "Pollen", "Vine", "Blossom", "Seed", "Verdant"], "bramble", "vine_wall"),
    "volt": ("Volt", "lightning", ["Spark", "Arc", "Static", "Storm", "Thunder", "Surge", "Ion", "Flash", "Coil", "Jolt", "Crackle", "Tesla"], "static_ground", None),
    "stone": ("Stone", "stone", ["Crag", "Boulder", "Granite", "Quarry", "Shale", "Bedrock", "Flint", "Slate", "Basalt", "Cairn", "Ridge", "Tor"], "scree", "barrier"),
    "gale": ("Gale", "wind", ["Gust", "Squall", "Cyclone", "Zephyr", "Draft", "Tempest", "Whirl", "Breeze", "Sky", "Updraft", "Howling", "Kite"], "dust_drift", None),
    "frost": ("Frost", "ice", ["Rime", "Hoar", "Glacier", "Sleet", "Floe", "Icicle", "Winter", "Chill", "Snow", "Permafrost", "Crystal", "Hail"], "rime", "ice_wall"),
    "shade": ("Shade", "shadow", ["Gloom", "Dusk", "Night", "Murk", "Umbral", "Eclipse", "Midnight", "Veil", "Raven", "Hollow", "Twilight", "Penumbra"], "murk", "gloom_wall"),
    "alloy": ("Alloy", "metal", ["Gilded", "Chrome", "Rivet", "Anvil", "Cobalt", "Gear", "Bronze", "Plated", "Tungsten", "Mercury", "Ingot", "Burnished"], "caltrops", "iron_wall"),
    "blight": ("Blight", "venom and rot", ["Venom", "Rot", "Miasma", "Bile", "Canker", "Fester", "Toxin", "Plague", "Blister", "Ichor", "Wither", "Sepsis"], "rot_mire", None),
    "dream": ("Dream", "illusion", ["Reverie", "Lucid", "Mirage", "Trance", "Slumber", "Echo", "Daydream", "Oracle", "Vision", "Phantasm", "Somnus", "Mindspire"], "mirage", None),
    "brawn": ("Brawn", "raw force", ["Knuckle", "Fist", "Palm", "Fury", "Valor", "Titan", "Rampage", "Onslaught", "Spirit", "Champion", "Haymaker", "Dojo"], "rubble", None),
    "dawn": ("Dawn", "light", ["Radiant", "Halo", "Sunrise", "Aurora", "Gleam", "Daybreak", "Lumen", "Prism", "Beacon", "Glory", "Zenith", "Solstice"], "glass_field", "light_wall"),
}
ORDER = list(ELEMENTS)
ADJECTIVES = {"Ashen", "Verdant", "Howling", "Umbral", "Gilded", "Plated", "Burnished", "Lucid", "Radiant"}
NEW = ["alloy", "blight", "dream", "brawn", "dawn"]

# Features the library places (the new ones are written to moves_terrain.json).
FEATURES = {
    "cinder_bed": {"name": "Cinder bed", "color": "7a3b22", "cost_pct": 200, "bundle": "cinder_bed_fx"},
    "static_ground": {"name": "Static ground", "color": "c9b84a", "cost_pct": 180, "bundle": "static_ground_fx"},
    "dust_drift": {"name": "Dust drift", "color": "cfc6a8", "cost_pct": 130, "concealment_pct": 30},
    "murk": {"name": "Murk", "color": "2e2a3a", "cost_pct": 120, "concealment_pct": 45},
    "caltrops": {"name": "Caltrops", "color": "6b7680", "cost_pct": 280, "bundle": "caltrops_fx"},
    "rot_mire": {"name": "Rot mire", "color": "5d6b2a", "cost_pct": 230, "bundle": "rot_mire_fx"},
    "mirage": {"name": "Mirage", "color": "d9c2e8", "concealment_pct": 45},
    "glass_field": {"name": "Glassed ground", "color": "e8e2c4", "cost_pct": 180},
    "iron_wall": {"name": "Iron wall", "color": "707a84", "blocks_los": True, "opaque": True, "impassable": True, "hp": 30, "breaks_to": "rubble"},
    "vine_wall": {"name": "Vine wall", "color": "3e5a26", "blocks_los": True, "opaque": True, "impassable": True, "hp": 15, "breaks_to": "bramble"},
    "light_wall": {"name": "Light wall", "color": "f3ecc0", "impassable": True, "hp": 15},
}
# Existing features the library reuses (their numbers, for the texts).
OLD_FEATURES = {
    "shallows": {"name": "shallows", "cost_pct": 150},
    "bramble": {"name": "bramble", "cost_pct": 260, "concealment_pct": 25},
    "scree": {"name": "loose scree", "cost_pct": 260},
    "rime": {"name": "rime", "cost_pct": 220},
    "rubble": {"name": "rubble", "cost_pct": 150},
    "barrier": {"name": "stone", "blocks_los": True, "hp": 20},
    "ice_wall": {"name": "ice", "hp": 15},
    "gloom_wall": {"name": "shadow", "blocks_los": True, "hp": 20},
}


def feat(fid):
    return FEATURES.get(fid) or OLD_FEATURES[fid]


# Each element's lasting-harm rider (the "Lingering" move): extra effects, text, damage a second.
RIDERS = {
    "ember": ([{"op": "modify", "stat": "weapon.modes.*.damage", "mod": "increased", "amount": -10}], "; while it burns its bites and shots hit 10% softer", 2),
    "tide": ([{"op": "modify", "stat": "defense.resist_pct.volt", "mod": "flat", "amount": -20}], "; while it is soaked Volt abilities hurt it 20% more", 2),
    "bloom": ([{"op": "modify", "stat": "movement.walk", "mod": "increased", "amount": -15}, {"op": "modify", "stat": "movement.run", "mod": "increased", "amount": -15}], "; creeping roots make it move 15% slower", 2),
    "volt": ([{"op": "modify", "stat": "weapon.modes.*.cooldown_ticks", "mod": "increased", "amount": 25}], "; while jolted it takes 25% longer between shots", 2),
    "stone": ([{"op": "modify", "stat": "defense.evasion_pct", "mod": "flat", "amount": -10}], "; grit in its eyes makes it 10% easier to hit", 2),
    "gale": ([{"op": "modify", "stat": "weapon.modes.*.accuracy", "mod": "increased", "amount": -15}], "; buffeting wind makes it aim 15% worse", 2),
    "frost": ([{"op": "modify", "stat": "movement.walk", "mod": "increased", "amount": -25}, {"op": "modify", "stat": "movement.run", "mod": "increased", "amount": -25}], "; while chilled it moves 25% slower", 2),
    "shade": ([{"op": "pool_flow", "pool": "morale", "amount": -6, "when": "apply"}], "; it also loses 6 Morale at once", 2),
    "alloy": ([{"op": "modify", "stat": "defense.resist_pct.kinetic", "mod": "flat", "amount": -15}], "; shrapnel in its hide makes bites and shots (kinetic) hurt it 15% more", 2),
    "blight": ([], "; the venom is the strongest of the lingering harms", 3),
    "dream": ([{"op": "modify", "stat": "weapon.modes.*.accuracy", "mod": "increased", "amount": -20}], "; while dazed it aims 20% worse", 2),
    "brawn": ([{"op": "modify", "stat": "defense.flat", "mod": "flat", "amount": -1}], "; while bruised every hit on it does 1 more damage", 2),
    "dawn": ([{"op": "modify", "stat": "squad.concealment_pct", "mod": "flat", "amount": -30}, {"op": "modify", "stat": "defense.evasion_pct", "mod": "flat", "amount": -10}], "; it glows, 30% easier to see and 10% easier to hit", 2),
}

# Names that must not be produced: move names from other creature-battle and fantasy
# games (normalised: lower case, letters only). The words above avoid most by design.
BLOCK = set("""
absorb acidarmor acidspray aerialace aeroblast agility aircutter airslash ancientpower aquajet aquaring aquatail
armthrust aromatherapy assurance astonish attackorder aurasphere aurorabeam avalanche barrage barrier batonpass
beatup bellydrum bind bite blastburn blazekick blizzard block blueflare bodyslam boltstrike boneclub bonerush
bonemerang bounce bravebird brickbreak brine bubble bubblebeam bugbite bugbuzz bulkup bulldoze bulletpunch
bulletseed calmmind charge chargebeam chatter clamp closecombat coil cometpunch confuseray confusion constrict
cottonguard counter covet crabhammer crosschop crosspoison crunch crushclaw cut darkpulse darkvoid dazzlinggleam
defendorder defensecurl destinybond detect dig disable discharge dive dizzypunch doomdesire doublehit doublekick
doubleslap doubleteam doubleedge dracometeor dragonbreath dragonclaw dragondance dragonpulse dragonrage dragonrush
dragontail drainpunch drainingkiss dreameater drillpeck drillrun dualchop dynamicpunch earthpower earthquake
echoedvoice eggbomb electroball electroweb ember encore endeavor endure energyball eruption explosion extrasensory
extremespeed facade fairywind fakeout faketears falseswipe featherdance feint feintattack fierydance finalgambit
fireblast firefang firepunch firespin fissure flail flameburst flamecharge flamewheel flamethrower flareblitz flash
flashcannon flatter fling fly focusblast focusenergy focuspunch followme forcepalm foresight foulplay frenzyplant
frostbreath frustration furyattack furycutter furyswipes fusionbolt fusionflare futuresight gastroacid geargrind
gigadrain gigaimpact glaciate glare grassknot grasswhistle gravity growl growth grudge guardsplit guardswap
guillotine gunkshot gust gyroball hail hammerarm harden haze headcharge headsmash headbutt healbell healorder
healpulse heartstamp heatcrash heatwave heavyslam helpinghand hex hiddenpower highjumpkick hornattack horndrill
hornleech howl hurricane hydrocannon hydropump hyperbeam hyperfang hypervoice hypnosis iceball icebeam iceburn
icefang icepunch iceshard iciclecrash iciclespear icywind imprison incinerate inferno ingrain irondefense ironhead
irontail judgment jumpkick karatechop kinesis knockoff lastresort lavaplume leafblade leafstorm leaftornado
leechlife leechseed leer lick lightscreen lockon lovelykiss lowkick lowsweep luckychant lunardance lusterpurge
machpunch magiccoat magicalleaf magmastorm magnetbomb magnetrise magnitude meanlook meditate megadrain megakick
megapunch megahorn memento metalburst metalclaw metalsound meteormash meteorbeam metronome milkdrink mimic
mindreader minimize miracleeye mirrorcoat mirrormove mirrorshot mist mistball moonblast moonlight morningsun
mudbomb mudshot mudsport mudslap muddywater nastyplot naturepower needlearm nightdaze nightshade nightslash
nightmare octazooka odorsleuth ominouswind outrage overheat painsplit payday payback peck perishsong petaldance
petalblizzard pinmissile pluck poisonfang poisongas poisonjab poisonpowder poisonsting poisontail pound powdersnow
powergem powertrick powerwhip protect psybeam psychup psychic psychoboost psychocut psychoshift psyshock psystrike
psywave punishment pursuit quickattack quickguard quiverdance rage ragepowder raindance rapidspin razorleaf
razorshell razorwind recover recycle reflect reflecttype refresh rest retaliate return revenge reversal roar
roaroftime rockblast rockclimb rockpolish rockslide rocksmash rockthrow rocktomb rockwrecker roleplay rollingkick
rollout roost round sacredfire sacredsword safeguard sandattack sandtomb sandstorm scald scaryface scratch screech
searingshot secretpower secretsword seedbomb seedflare seismictoss selfdestruct shadowball shadowclaw shadowforce
shadowpunch shadowsneak sharpen sheercold shellsmash shiftgear shockwave signalbeam silverwind simplebeam sing
sketch skillswap skullbash skyattack skydrop skyuppercut slackoff slam slash sleeppowder sleeptalk sludge
sludgebomb sludgewave smackdown smellingsalts smog smokescreen snarl snatch snore soak softboiled solarbeam
sonicboom spacialrend spark spiderweb spikecannon spikes spitup spite splash spore stealthrock steamroller
steelwing stockpile stomp stoneedge storedpower stormthrow strength stringshot struggle stunspore submission
substitute suckerpunch sunnyday superfang superpower supersonic surf swagger swallow sweetkiss sweetscent swift
switcheroo swordsdance synchronoise synthesis tackle tailglow tailslap tailwhip tailwind takedown taunt
technoblast teeterdance telekinesis teleport thief thrash thunder thunderfang thunderpunch thundershock
thunderwave thunderbolt thunderclap tickle torment toxic toxicspikes transform triattack trick trickroom
triplekick trumpcard twineedle twister uturn uproar vacuumwave vcreate vicegrip vinewhip vitalthrow voltswitch
volttackle wakeupslap waterfall watergun waterpulse watersport waterspout weatherball whirlpool whirlwind
wideguard wildcharge willowisp wingattack wish withdraw woodhammer workup worryseed wrap wringout xscissor yawn
zapcannon zenheadbutt liquidation burnup firelash powertrip lashout expandingforce steelbeam scaleshot
scorchingsands grassyglide risingvoltage terrainpulse poltergeist corrosivegas flipturn tripleaxel ragingfury
wavecrash chloroblast mountaingale victorydance headlongrush barbbarrage esperwing bittermalice shelter
triplearrows infernalparade ceaselessedge bleakwindstorm wildboltstorm sandsearstorm lunarblessing takeheart
axekick lastrespects luminacrash jetpunch spinout populationbomb icespinner glaiverush revivalblessing saltcure
tripledive mortalspin flowertrick torchsong aquastep ragingbull makeitrain ruination collisioncourse electrodrift
shedtail chillyreception tidyup snowscape pounce trailblaze chillingwater hyperdrill twinbeam ragefist armorcannon
bitterblade doubleshock gigatonhammer comeuppance aquacutter bloodmoon syrupbomb ivycudgel electroshot
terastarstorm burningbulwark mightycleave tachyoncutter hardpress dragoncheer alluringvoice temperflare
supercellslam psychicnoise upperhand malignantchain thousandarrows thousandwaves landswrath originpulse
precipiceblades dragonascent diamondstorm steameruption mysticalfire partingshot nobleroar fairylock kingsshield
playnice confide mistyterrain electricterrain grassyterrain psychicterrain stickyweb venomdrench powder geomancy
magneticflux electrify iondeluge nuzzle infestation poweruppunch oblivionwing playrough fellstinger freezedry
disarmingvoice boomburst craftyshield flowershield rototiller forestscurse topsyturvy matblock belch aromaticmist
eerieimpulse spikyshield stormstrike frostbolt shadowbolt frostnova holynova firebolt flamestrike earthshock
frostshock chainlightning arcanemissiles icelance shadowstrike holylight divinestorm thunderstorm moonfire
starfall
""".split())


def norm(name):
    return re.sub(r"[^a-z]", "", name.lower())


# --- costs --------------------------------------------------------------------------
# The sw-l1su.70 tiers (08-lineup.md §8.1): light about 5 points (3 s), standard about 7
# (3-6 s), strong about 13 over two pools (6 s and up). Stamina pays strikes and stances,
# Prowess casts, Instinct reading or fooling the field.
S5 = {"stamina": 5}
P5 = {"prowess": 5}
I5 = {"instinct": 5}
S5P2 = {"stamina": 5, "prowess": 2}
P6S1 = {"prowess": 6, "stamina": 1}
P6I1 = {"prowess": 6, "instinct": 1}
P5I2 = {"prowess": 5, "instinct": 2}
I5P2 = {"instinct": 5, "prowess": 2}
S5I2 = {"stamina": 5, "instinct": 2}
I5S2 = {"instinct": 5, "stamina": 2}
S9P4 = {"stamina": 9, "prowess": 4}
P9S4 = {"prowess": 9, "stamina": 4}
P8I5 = {"prowess": 8, "instinct": 5}
P9I4 = {"prowess": 9, "instinct": 4}
S8I5 = {"stamina": 8, "instinct": 5}


def tier(costs):
    n = sum(costs.values())
    return "light" if n <= 5 else ("standard" if n <= 8 else "strong")


# --- effect helpers -------------------------------------------------------------------
def strike(el, p):
    return {"op": "strike", "element": el, "power": p, "accuracy_pm": 1000, "when": "apply"}


def blow(el, p):
    # A contact strike (sw-l1su.20): hooks with has_tag "contact" answer it.
    return dict(strike(el, p), contact=True)


def mod(stat, amount, kind="increased", target=None):
    e = {"op": "modify", "stat": stat, "mod": kind, "amount": amount}
    if target:
        e["target"] = target
    return e


def speed(amount, target=None):
    return [mod("movement.walk", amount, target=target), mod("movement.run", amount, target=target)]


def pool(p, amount):
    return {"op": "pool_flow", "pool": p, "amount": amount, "when": "apply"}


def dps(el, n, target=None):
    e = {"op": "damage", "amount": n, "damage_type": el, "when": "every", "every_s": 1}
    if target:
        e["target"] = target
    return e


def turns(n):
    return {"turns": n}


# --- the kit ---------------------------------------------------------------------------
# Every kind returns a spec: activation (targeting, costs, cooldown, wind-up, range, radius,
# affects, charges, lose_on), effects, duration, bundle tags, ability tags, extra bundles
# (id suffix -> bundle values) and the text. `c` is the element context.

def k_jab(c):
    return dict(t="squad", costs=S5, cd=3, ready="0.3", range=6, fx=[blow(c.el, 28)],
                text=f"A lightning-quick strike of {c.stuff} at one foe within 6 m that winds up in only 0.3 s, so it lands first: {c.N} damage (power 28).")


def k_dart(c):
    return dict(t="squad", costs=P5, cd=3, ready="0.4", range=16, fx=[strike(c.el, 22)], fly=dict(speed_mps=32, weight=25),
                text=f"Flicks a fast dart of {c.stuff} at one foe within 16 m: {c.N} damage (power 22).")


def k_strike(c):
    return dict(t="squad", costs=S5P2, cd=3, ready="0.4", range=6, fx=[blow(c.el, 36)],
                text=f"A full-bodied blow wrapped in {c.stuff} at one foe within 6 m: {c.N} damage (power 36).")


def k_bolt(c):
    return dict(t="squad", costs=P6S1, cd=3, ready="0.5", range=20, fx=[strike(c.el, 30)], fly=dict(speed_mps=22, weight=45),
                text=f"Fires a bolt of {c.stuff} at one foe within 20 m: {c.N} damage (power 30).")


def k_burst(c):
    return dict(t="point", costs=P6S1, cd=3, ready="0.5", range=18, radius=5, affects="enemies", fx=[strike(c.el, 22)],
                fly=dict(speed_mps=16, arc="lobbed", weight=40),
                text=f"Bursts {c.stuff} over a spot up to 18 m away: {c.N} damage (power 22) to every foe within 5 m of it.")


def k_nova(c):
    return dict(t="point", costs=S5P2, cd=6, ready="0.5", range=1, radius=6, affects="enemies", fx=[strike(c.el, 26)], tags=["aim_self"],
                text=f"Erupts {c.stuff} from its own body: {c.N} damage (power 26) to every foe within 6 m of it.")


def k_barrage(c):
    return dict(t="squad", costs=P6S1, cd=3, ready="0.5", range=18, fx=[strike(c.el, 11)] * 3, fly=dict(speed_mps=26, weight=35),
                text=f"Looses a barrage of three {c.stuff} shots at one foe within 18 m: three hits of {c.N} damage (power 11 each, 33 in all).")


def k_flurry(c):
    return dict(t="squad", costs=S5P2, cd=3, ready="0.3", range=5, fx=[strike(c.el, 9)] * 4,
                text=f"A blurring flurry of four {c.stuff}-charged blows at one foe within 5 m: four hits of {c.N} damage (power 9 each, 36 in all).")


def k_hunt(c):
    return dict(t="squad", costs=S5I2, cd=3, ready="0.3", range=14,
                fx=[strike(c.el, 22), dict(strike(c.el, 16), condition={"moving": True})],
                text=f"Runs down one foe within 14 m: {c.N} damage (power 22), and another 16 if the foe is on the move when it lands, so a fleeing or kiting foe takes both.")


def k_finale(c):
    return dict(t="squad", costs=S5I2, cd=3, ready="0.4", range=8,
                fx=[strike(c.el, 24), dict(strike(c.el, 22), condition={"hp_below_pct": 50})],
                text=f"A finishing blow at one foe within 8 m: {c.N} damage (power 24), and another 22 if it was already under half HP.")


def k_siphon(c):
    return dict(t="squad", costs=P6S1, cd=3, ready="0.5", range=12,
                fx=[strike(c.el, 24), {"op": "apply_bundle", "bundle": c.sub("heal"), "when": "apply", "target": {"select": "source"}}],
                extra={"heal": {"name": f"{c.name} (drink)", "effects": [{"op": "heal", "amount": 8, "when": "apply"}]}},
                text=f"Draws the strength out of one foe within 12 m: {c.N} damage (power 24), and it heals itself 8 HP.")


# Elements whose lasting harm is a shared status bundle (data/packages/arena/defs/field.json,
# sw-l1su.21/.22): the move applies it, so its immunity, exclusivity and cures hold.
STATUS_LINGER = {"ember": "status_burn"}
STATUS_BIND = {"dream": "status_sleep"}


def k_linger(c):
    if c.el in STATUS_LINGER:
        return dict(t="squad", costs=P5I2, cd=6, ready="0.5", range=16,
                    fx=[strike(c.el, 16), {"op": "apply_bundle", "bundle": STATUS_LINGER[c.el], "when": "apply"}], btags=["debuff"],
                    text=f"Strikes one foe within 16 m with clinging {c.stuff}: {c.N} damage (power 16), and it burns for 6 s: 2 {c.N} damage every second that always lands (12 in all), and its bites and shots hit 10% softer. {c.N} creatures cannot burn; wet ground and rain put it out.")
    rider_fx, rider_text, n = RIDERS[c.el]
    return dict(t="squad", costs=P5I2, cd=6, ready="0.5", range=16, fx=[strike(c.el, 16), dps(c.el, n)] + rider_fx,
                dur=turns(2), btags=["debuff"],
                text=f"Strikes one foe within 16 m with clinging {c.stuff}: {c.N} damage (power 16), then {n} {c.N} damage every second for 2 turns (6 s, {n * 6} in all){rider_text}.")


def k_sunder(c):
    return dict(t="squad", costs=S5P2, cd=6, ready="0.4", range=8, fx=[strike(c.el, 20), mod("defense.resist_pct.kinetic", -20, "flat")],
                dur=turns(2), btags=["debuff"],
                text=f"Cracks the guard of one foe within 8 m: {c.N} damage (power 20), and for 2 turns (6 s) bites and shots (kinetic) hurt it 20% more.")


def k_mark(c):
    return dict(t="squad", costs=P5I2, cd=6, ready="0.5", range=20, fx=[strike(c.el, 16), mod(f"defense.resist_pct.{c.el}", -25, "flat")],
                dur=turns(2), btags=["debuff"],
                text=f"Brands one foe within 20 m with a mark of {c.stuff}: {c.N} damage (power 16), and for 2 turns (6 s) {c.N} abilities hurt it 25% more.")


def k_stagger(c):
    return dict(t="squad", costs=S5P2, cd=6, ready="0.4", range=5,
                fx=[strike(c.el, 20), {"op": "order", "order": "hold", "when": "apply"}, mod("weapon.modes.*.cooldown_ticks", 150)] + speed(-70),
                dur={"seconds": "1.5"}, btags=["debuff"],
                text=f"A ringing blow of {c.stuff} at one foe within 5 m: {c.N} damage (power 20), and it reels for 1.5 s: it stops where it is, moves 70% slower and shoots at 40% of its rate (two and a half times the wait).")


def k_hobble(c):
    return dict(t="squad", costs=P6S1, cd=6, ready="0.5", range=20, fx=[strike(c.el, 18)] + speed(-30),
                dur=turns(2), btags=["debuff"],
                text=f"A crippling shot of {c.stuff} at one foe within 20 m: {c.N} damage (power 18), and it moves 30% slower for 2 turns (6 s).")


def k_dread(c):
    return dict(t="squad", costs=I5P2, cd=6, ready="0.4", range=14, fx=[strike(c.el, 18), pool("morale", -12)], btags=["debuff"],
                text=f"A terrifying flash of {c.stuff} at one foe within 14 m: {c.N} damage (power 18), and it loses 12 Morale at once.")


def k_fatigue(c):
    return dict(t="squad", costs=I5P2, cd=6, ready="0.4", range=16, fx=[strike(c.el, 14), pool("stamina", -10), pool("prowess", -8)], btags=["debuff"],
                text=f"A draining touch of {c.stuff} at one foe within 16 m: {c.N} damage (power 14), and it loses 10 Stamina and 8 Prowess at once, so it has less to strike and cast with.")


def k_crusher(c):
    return dict(t="squad", costs=S9P4, cd=6, ready="0.6", range=5, fx=[blow(c.el, 48), {"op": "push", "distance_m": 3, "when": "apply"}],
                text=f"A crushing two-limbed blow of {c.stuff} at one foe within 5 m: heavy {c.N} damage (power 48), and it knocks the foe 3 m back (less for a big one; a braced foe stands).")


def k_lance(c):
    return dict(t="squad", costs=P9S4, cd=6, ready="0.8", range=28, fx=[strike(c.el, 40)],
                text=f"Focuses a lance-straight beam of {c.stuff} on one foe within 28 m: heavy {c.N} damage (power 40).")


def k_cataclysm(c):
    return dict(t="point", costs=P9S4, cd=6, ready="0.9", range=30, radius=7, affects="enemies", fx=[strike(c.el, 25)],
                text=f"Brings down a storm of {c.stuff} on a spot up to 30 m away: {c.N} damage (power 25) to every foe within 7 m of it.")


def k_reckless(c):
    return dict(t="squad", costs=S9P4, cd=6, ready="0.4", range=5,
                fx=[strike(c.el, 56), {"op": "apply_bundle", "bundle": c.sub("recoil"), "when": "apply", "target": {"select": "source"}}],
                extra={"recoil": {"name": f"{c.name} (recoil)", "effects": [{"op": "damage", "amount": 9, "damage_type": "kinetic", "when": "apply"}]}},
                text=f"Hurls its whole body, wreathed in {c.stuff}, at one foe within 5 m: very heavy {c.N} damage (power 56), but it takes 9 damage itself from the impact.")


def k_cannon(c):
    return dict(t="squad", costs=P9I4, cd=9, ready="1.0", range=32, lose_on=["damaged"], fx=[strike(c.el, 58)],
                text=f"Charges a cannon blast of {c.stuff} for 1 s, then fires it at one foe within 32 m: very heavy {c.N} damage (power 58). A hit while it charges breaks the charge, and the cost stays spent.")


def k_rush(c):
    return dict(t="squad", costs=S8I5, cd=6, ready="0.3", range=10,
                fx=[blow(c.el, 34), {"op": "apply_bundle", "bundle": c.sub("momentum"), "when": "apply", "target": {"select": "source"}}],
                extra={"momentum": {"name": f"{c.name} (momentum)", "effects": speed(30), "duration": turns(1), "tags": ["buff"]}},
                text=f"Rushes up to 10 m onto one foe in a trail of {c.stuff}: {c.N} damage (power 34), and the momentum carries it 30% faster for 1 turn (3 s).")


def k_requiem(c):
    return dict(t="squad", costs=S5P2, cd=3, ready="0.3", range=10, charges=1, tags=["low_hp"], fx=[strike(c.el, 54)],
                text=f"Once a battle, a last all-out strike of {c.stuff} at one foe within 10 m: very heavy {c.N} damage (power 54). Fighting freely, it saves this until it is under 40% HP.")


def k_cleave(c):
    return dict(t="point", costs=S9P4, cd=6, ready="0.6", range=1, radius=4, affects="enemies", fx=[strike(c.el, 36)], tags=["aim_self"],
                text=f"Spins in a full circle trailing {c.stuff}: {c.N} damage (power 36) to every foe within 4 m of it.")


def k_needle(c):
    return dict(t="squad", costs=I5P2, cd=6, ready="1.0", range=40, lose_on=["damaged"], fx=[strike(c.el, 27)],
                text=f"Takes 1 s to aim a needle of {c.stuff} at one foe within 40 m, then fires: {c.N} damage (power 27). A hit while it aims spoils the shot, and the cost stays spent.")


def k_domain(c):
    ring = {"select": "enemies", "within": 12}
    return dict(t="self", costs=P8I5, cd=15, ready="0.8", fx=[dps(c.el, 1, ring)] + speed(-20, ring), dur=turns(3), btags=["field"], tags=["field"],
                text=f"Spreads a domain of {c.stuff} in a 12 m ring around itself for 3 turns (9 s); the ring moves with it. Every foe in it takes 1 {c.N} damage a second (up to 9) and moves 20% slower. It ends if it faints or is dispelled.")


def k_meteor(c):
    f = feat(c.hazard)
    e = {"op": "place_terrain", "feature": c.hazard, "size": 3, "lifetime_turns": 3, "crush_in": 4, "damage_type": c.el, "when": "apply"}
    return dict(t="point", costs=P9S4, cd=6, ready="0.9", range=24, radius=4, affects="enemies", fx=[e, strike(c.el, 27)],
                text=f"Calls down a meteor of {c.stuff} on a spot up to 24 m away: {c.N} damage (power 27) to every foe within 4 m of it, 4 more to anyone in the 3 m square where it lands, and that square is left {f['name'].lower()} for 3 turns (9 s){hazard_text(f)}.")


def hazard_text(f):
    bits = []
    if f.get("cost_pct", 100) != 100:
        bits.append(f"costs {f['cost_pct'] / 100:g} times as much to cross")
    if f.get("concealment_pct"):
        bits.append(f"hides whoever stands in it ({f['concealment_pct']}% harder to see)")
    return (": it " + " and ".join(bits)) if bits else ""


def k_wrath(c):
    return dict(t="self", costs=S5, cd=6, ready="0.3", fx=[mod("weapon.modes.*.damage", 30)], dur=turns(2), btags=["buff"],
                text=f"Stokes its {c.stuff} for 2 turns (6 s): its bites and shots (its basic attack) hit 30% harder.")


def k_guard(c):
    return dict(t="self", costs=S5, cd=6, ready="0.3", fx=[mod("defense.resist_pct.kinetic", 25, "flat"), mod("defense.flat", 1, "flat")], dur=turns(2), btags=["buff"],
                text=f"Hardens a guard of {c.stuff} for 2 turns (6 s): bites and shots (kinetic) hurt it 25% less, and every hit loses 1 more point.")


def k_stride(c):
    return dict(t="self", costs=S5, cd=6, ready="0.3", fx=speed(35), dur=turns(2), btags=["buff"],
                text=f"Rides a rush of {c.stuff} for 2 turns (6 s): it moves 35% faster.")


def k_sidestep(c):
    return dict(t="self", costs=I5, cd=6, ready="0.3", fx=[mod("defense.evasion_pct", 35, "flat")], dur=turns(1), btags=["buff"],
                text=f"Reads the next blow and slips aside in a blur of {c.stuff}: for 1 turn (3 s) it is 35% harder to hit.")


def k_focus(c):
    return dict(t="self", costs=I5, cd=6, ready="0.3", fx=[mod("weapon.modes.*.accuracy", 25), mod("squad.sight", 15)], dur=turns(2), btags=["buff"],
                text=f"Narrows its senses to a point of {c.stuff} for 2 turns (6 s): its shots aim 25% truer and it sees 15% farther.")


def k_ward(c):
    fx = [mod(f"defense.resist_pct.{x}", 30, "flat") for x in c.counters]
    names = " and ".join(ELEMENTS[x][0] for x in c.counters)
    return dict(t="self", costs=P5I2, cd=6, ready="0.4", fx=fx, dur=turns(2), btags=["buff"],
                text=f"Wraps itself in a ward of {c.stuff} against what it fears for 2 turns (6 s): {names} abilities hurt it 30% less.")


def k_gathering(c):
    return dict(t="self", costs=S5P2, cd=6, ready="0.6", fx=[mod("weapon.modes.*.damage", 45)] + speed(-30), dur=turns(1), btags=["buff"],
                text=f"Gathers its {c.stuff} for one big push: for 1 turn (3 s) its bites and shots hit 45% harder, but it moves 30% slower while it holds the charge.")


def k_frenzy(c):
    return dict(t="self", costs=S5P2, cd=6, ready="0.3",
                fx=[mod("weapon.modes.*.damage", 35), mod("weapon.modes.*.cooldown_ticks", -15), mod("defense.resist_pct.kinetic", -20, "flat")],
                dur=turns(2), btags=["buff"],
                text=f"Throws caution to the {c.stuff} for 2 turns (6 s): its bites and shots hit 35% harder and come 15% sooner, but bites and shots (kinetic) hurt it 20% more.")


def k_bastion(c):
    fx = [mod("defense.resist_pct.kinetic", 40, "flat")] + [mod(f"defense.resist_pct.{x}", 20, "flat") for x in c.counters] + speed(-40)
    names = " and ".join(ELEMENTS[x][0] for x in c.counters)
    return dict(t="self", costs=S5P2, cd=6, ready="0.4", fx=fx, dur=turns(2), btags=["buff"],
                text=f"Sets itself like a bastion of {c.stuff} for 2 turns (6 s): bites and shots (kinetic) hurt it 40% less and {names} abilities 20% less, but it moves 40% slower.")


def k_counter(c):
    return dict(t="self", costs=S5P2, cd=6, ready="0.3",
                fx=[mod("defense.resist_pct.kinetic", 20, "flat"), {"op": "damage", "amount": 4, "damage_type": c.el, "when": "damaged", "target": {"select": "other"}, "cooldown_s": 1}],
                dur=turns(2), btags=["buff"],
                text=f"Takes a counter stance of {c.stuff} for 2 turns (6 s): bites and shots (kinetic) hurt it 20% less, and whatever hurts it takes 4 {c.N} damage back (at most once a second).")


def k_renewal(c):
    return dict(t="self", costs=P5I2, cd=9, ready="0.5", fx=[{"op": "heal", "amount": 2, "when": "every", "every_s": 1}], dur=turns(3), btags=["buff"],
                text=f"Draws on its {c.stuff} to knit itself whole: it heals 2 HP a second for 3 turns (9 s, 18 in all).")


def k_mend(c):
    return dict(t="squad", costs=P6I1, cd=6, ready="0.5", range=16, fx=[{"op": "heal", "amount": 16, "when": "apply"}],
                text=f"Pours mending {c.stuff} into one ally within 16 m, or itself: it heals 16 HP at once.")


def k_sanctuary(c):
    return dict(t="point", costs=P9I4, cd=9, ready="0.8", range=16, radius=7, affects="allies",
                fx=[{"op": "heal", "amount": 3, "when": "every", "every_s": 1}], dur=turns(2), btags=["buff"],
                text=f"Consecrates a sanctuary of {c.stuff} over a spot up to 16 m away: every ally within 7 m of it, itself included, heals 3 HP a second for 2 turns (6 s, 18 in all).")


def k_cleanse(c):
    return dict(t="squad", costs=I5P2, cd=6, ready="0.4", range=16, fx=[{"op": "dispel", "tags": ["debuff"], "when": "apply"}, pool("morale", 6)], btags=["buff"],
                text=f"Washes one ally within 16 m, or itself, clean with {c.stuff}: every debuff on it ends at once and it gains 6 Morale.")


def k_aegis(c):
    return dict(t="squad", costs=S5P2, cd=6, ready="0.4", range=12, fx=[mod("defense.resist_pct.kinetic", 30, "flat"), mod("defense.evasion_pct", 10, "flat")],
                dur=turns(2), btags=["buff"],
                text=f"Throws an aegis of {c.stuff} over one ally within 12 m, or itself, for 2 turns (6 s): bites and shots (kinetic) hurt it 30% less, and it is 10% harder to hit.")


def k_rally(c):
    return dict(t="point", costs=I5S2, cd=9, ready="0.4", range=1, radius=12, affects="allies", tags=["aim_self"],
                fx=[pool("morale", 10), mod("weapon.modes.*.accuracy", 15)], dur=turns(2), btags=["buff"],
                text=f"A rallying cry of {c.stuff}: every ally within 12 m of it, itself included, gains 10 Morale at once and aims 15% truer for 2 turns (6 s).")


def k_refresh(c):
    return dict(t="squad", costs=I5P2, cd=6, ready="0.4", range=16, fx=[pool("stamina", 16), pool("prowess", 12)], btags=["buff"],
                text=f"Breathes fresh {c.stuff} into one ally within 16 m, or itself: it recovers 16 Stamina and 12 Prowess at once.")


def k_challenge(c):
    src = {"select": "source"}
    return dict(t="point", costs=I5P2, cd=6, ready="0.4", range=1, radius=10, affects="enemies", tags=["aim_self"],
                fx=[{"op": "order", "order": "attack", "when": "apply", "target": src}, {"op": "order", "order": "attack", "when": "every", "every_s": 1, "target": src}],
                dur=turns(1), btags=["debuff"],
                text=f"A blazing challenge of {c.stuff}: every foe within 10 m of it must attack it, and nothing else, for 1 turn (3 s).")


def k_roar(c):
    return dict(t="point", costs=I5P2, cd=9, ready="0.4", range=1, radius=14, affects="enemies", tags=["aim_self"],
                fx=[mod("weapon.modes.*.damage", -20), pool("morale", -8)], dur=turns(2), btags=["debuff"],
                text=f"A roar that shakes with {c.stuff}: every foe within 14 m of it loses 8 Morale at once and its bites and shots hit 20% softer for 2 turns (6 s).")


def k_drag(c):
    return dict(t="squad", costs=P5I2, cd=6, ready="0.5", range=18, fx=speed(-35) + [mod("ability.activation.cooldown_s", 25)], dur=turns(2), btags=["debuff"],
                text=f"Weighs one foe within 18 m down with {c.stuff} for 2 turns (6 s): it moves 35% slower and takes 25% longer to recover its abilities.")


def k_haze(c):
    return dict(t="point", costs=I5P2, cd=6, ready="0.5", range=20, radius=6, affects="enemies", fx=[mod("weapon.modes.*.accuracy", -35)], dur=turns(2), btags=["debuff"],
                text=f"Spreads a haze of {c.stuff} over a spot up to 20 m away: foes within 6 m of it aim 35% worse with their shots for 2 turns (6 s).")


def k_bind(c):
    if c.el in STATUS_BIND:
        return dict(t="squad", costs=P6I1, cd=9, ready="0.5", range=16,
                    fx=[{"op": "apply_bundle", "bundle": STATUS_BIND[c.el], "when": "apply"}], btags=["debuff"],
                    text=f"Lulls one foe within 16 m to sleep with {c.stuff} for 3 s (1 turn): it cannot move, fire or use abilities; a hit wakes it the next tick. {c.N} creatures cannot be put to sleep.")
    return dict(t="squad", costs=P6I1, cd=9, ready="0.5", range=16,
                fx=[{"op": "order", "order": "hold", "when": "apply"}, {"op": "order", "order": "hold", "when": "every", "every_s": 1},
                    mod("weapon.modes.*.cooldown_ticks", 150)] + speed(-60) + [mod("defense.evasion_pct", -15, "flat")],
                dur={"seconds": 3}, btags=["debuff"],
                text=f"Binds one foe within 16 m in {c.stuff} for 3 s (1 turn): it stops where it is, moves 60% slower, shoots at 40% of its rate (two and a half times the wait) and is 15% easier to hit.")


def k_curse(c):
    return dict(t="squad", costs=P5I2, cd=6, ready="0.5", range=18, fx=[mod("weapon.modes.*.damage", -25), mod("defense.resist_pct.kinetic", -15, "flat")],
                dur=turns(2), btags=["debuff"],
                text=f"Lays a curse of {c.stuff} on one foe within 18 m for 2 turns (6 s): its bites and shots hit 25% softer, and bites and shots (kinetic) hurt it 15% more.")


def k_unmaking(c):
    return dict(t="squad", costs=P8I5, cd=6, ready="0.4", range=14, tags=["breaker"], fx=[{"op": "dispel", "tags": ["field", "buff"], "when": "apply"}], btags=["debuff"],
                text=f"Unpicks the power of one foe within 14 m with {c.stuff}: every field and buff it holds ends at once (a field-setter's ring goes with it).")


def k_hex(c):
    fx = [mod(f"ability.activation.costs.{p}", 100) for p in ("stamina", "instinct", "prowess")] + [mod("ability.activation.ready_s", 60)]
    return dict(t="squad", costs=I5P2, cd=6, ready="0.4", range=14, fx=fx, dur=turns(2), btags=["debuff"],
                text=f"Hexes one foe within 14 m with {c.stuff} for 2 turns (6 s): its abilities cost twice as much Stamina, Instinct and Prowess and take 60% longer to wind up.")


def k_cloak(c):
    return dict(t="self", costs=I5, cd=6, ready="0.3", fx=[mod("squad.concealment_pct", 50, "flat"), mod("defense.evasion_pct", 15, "flat")], dur=turns(2), btags=["buff"],
                text=f"Cloaks itself in {c.stuff} for 2 turns (6 s): 50% harder to see and 15% harder to hit.")


def k_tempo(c):
    return dict(t="self", costs=P5I2, cd=9, ready="0.4", fx=[mod("ability.activation.cooldown_s", -30), mod("weapon.modes.*.cooldown_ticks", -20)], dur=turns(2), btags=["buff"],
                text=f"Quickens its own rhythm with {c.stuff} for 2 turns (6 s): its abilities recover 30% sooner and it takes 20% less time between shots.")


def k_season(c):
    ring = {"select": "squads", "within": 25}
    kin = {"select": "squads", "within": 25, "tags": [f"el_{c.el}"]}
    fx = [mod(f"defense.resist_pct.{c.el}", -15, "flat", ring), mod(f"defense.resist_pct.{c.el}", -15, "flat")]
    for x in c.counters:
        fx += [mod(f"defense.resist_pct.{x}", 25, "flat", ring), mod(f"defense.resist_pct.{x}", 25, "flat")]
    fx += speed(15, kin) + speed(15) + [mod("weapon.modes.*.cooldown_ticks", -10, target=kin), mod("weapon.modes.*.cooldown_ticks", -10)]
    names = " and ".join(ELEMENTS[x][0] for x in c.counters)
    return dict(t="self", costs=P8I5, cd=24, ready="1.0", fx=fx, dur=turns(4), btags=["field"], tags=["field"],
                text=f"Turns the weather to {c.stuff} in a 25 m ring around itself for 4 turns (12 s); the ring moves with it. Everyone in it takes 15% more {c.N} damage and 25% less {names} damage from abilities; {c.N} creatures in it, of either side, move 15% faster and take 10% less time between shots. It ends if it faints.")


def k_ground(c):
    if c.wall:
        f = feat(c.wall)
        sight = " and sight" if f.get("blocks_los") else ""
        e = {"op": "place_terrain", "feature": c.wall, "shape": "line", "length": 8, "lifetime_turns": 3, "when": "apply"}
        return dict(t="point", costs=S5P2, cd=6, ready="0.6", range=14, radius=0, fx=[e], pattern="{w} Rampart",
                    text=f"Raises an 8 m wall of {f['name'].lower()} across a spot up to 14 m away for 3 turns (9 s): it blocks movement{sight}, and each metre takes {f['hp']} damage to break.")
    f = feat(c.hazard)
    e = {"op": "place_terrain", "feature": c.hazard, "size": 6, "lifetime_turns": 5, "crush_in": 3, "damage_type": c.el, "when": "apply"}
    return dict(t="point", costs=S5P2, cd=6, ready="0.8", range=50, radius=0, tags=["aim_landing"], fx=[e], pattern="{w} Snarefield",
                text=f"Sows {f['name'].lower()} over a 6 m square up to 50 m away, aimed at the ground where foes land from the bench, for 5 turns (15 s){hazard_text(f)}, so a creature landing in it is slow to get clear; anyone standing there when it lands takes 3 {c.N} damage.")


# key, category, name pattern, builder
KINDS = [
    ("jab", "damage", "{w} Jab", k_jab),
    ("dart", "damage", "{w} Dart", k_dart),
    ("strike", "damage", "{w} Strike", k_strike),
    ("bolt", "damage", "{w} Bolt", k_bolt),
    ("burst", "damage", "{w} Burst", k_burst),
    ("nova", "damage", "{w} Nova", k_nova),
    ("barrage", "damage", "{w} Barrage", k_barrage),
    ("flurry", "damage", "Hundred {w} Strikes", k_flurry),
    ("hunt", "damage", "{w} Hunt", k_hunt),
    ("finale", "damage", "{w} Finale", k_finale),
    ("siphon", "damage", "{w} Siphon", k_siphon),
    ("linger", "damage", "Lingering {w}", k_linger),
    ("sunder", "damage", "{w} Sunder", k_sunder),
    ("mark", "damage", "{w} Mark", k_mark),
    ("stagger", "damage", "{w} Stagger", k_stagger),
    ("hobble", "damage", "{w} Hobble", k_hobble),
    ("dread", "damage", "{w} Dread", k_dread),
    ("fatigue", "damage", "{w} Fatigue", k_fatigue),
    ("crusher", "damage", "{w} Crusher", k_crusher),
    ("lance", "damage", "{w} Lance", k_lance),
    ("cataclysm", "damage", "{w} Cataclysm", k_cataclysm),
    ("reckless", "damage", "Reckless {w}", k_reckless),
    ("cannon", "damage", "{w} Cannon", k_cannon),
    ("rush", "damage", "{w} Rush", k_rush),
    ("requiem", "damage", "{w} Requiem", k_requiem),
    ("cleave", "damage", "{w} Cleave", k_cleave),
    ("needle", "damage", "{w} Needle", k_needle),
    ("domain", "damage", "{w} Domain", k_domain),
    ("meteor", "damage", "{w} Meteor", k_meteor),
    ("wrath", "ability", "{w} Wrath", k_wrath),
    ("guard", "ability", "{w} Guard", k_guard),
    ("stride", "ability", "{w} Stride", k_stride),
    ("sidestep", "ability", "{w} Sidestep", k_sidestep),
    ("focus", "ability", "{w} Focus", k_focus),
    ("ward", "ability", "{w} Ward", k_ward),
    ("gathering", "ability", "{w} Gathering", k_gathering),
    ("frenzy", "ability", "{w} Frenzy", k_frenzy),
    ("bastion", "ability", "{w} Bastion", k_bastion),
    ("counter", "ability", "{w} Counter", k_counter),
    ("renewal", "ability", "{w} Renewal", k_renewal),
    ("mend", "ability", "{w} Mend", k_mend),
    ("sanctuary", "ability", "{w} Sanctuary", k_sanctuary),
    ("cleanse", "ability", "{w} Cleanse", k_cleanse),
    ("aegis", "ability", "{w} Aegis", k_aegis),
    ("rally", "ability", "{w} Rally", k_rally),
    ("refresh", "ability", "{w} Refresh", k_refresh),
    ("challenge", "ability", "{w} Challenge", k_challenge),
    ("roar", "ability", "{w} Roar", k_roar),
    ("drag", "ability", "{w} Drag", k_drag),
    ("haze", "ability", "{w} Haze", k_haze),
    ("bind", "ability", "{w} Bind", k_bind),
    ("curse", "ability", "{w} Curse", k_curse),
    ("unmaking", "ability", "{w} Unmaking", k_unmaking),
    ("hex", "ability", "{w} Hex", k_hex),
    ("cloak", "ability", "{w} Cloak", k_cloak),
    ("tempo", "ability", "{w} Tempo", k_tempo),
    ("season", "ability", "{w} Season", k_season),
    ("ground", "ability", None, k_ground),
]
KIND_KEYS = [k[0] for k in KINDS]

# Role -> library kinds a creature of that role learns: the first 8 always, then 4 of
# the next 8 picked by the creature's ID (so two of one element and role still differ).
ROLE_KINDS = {
    "sweeper": ["strike", "crusher", "rush", "flurry", "finale", "reckless", "wrath", "frenzy",
                "stride", "gathering", "hunt", "requiem", "cleave", "jab", "sunder", "siphon"],
    "tank": ["guard", "bastion", "counter", "challenge", "renewal", "crusher", "sunder", "ground",
             "stagger", "cleave", "roar", "cleanse", "aegis", "nova", "ward", "strike"],
    "support": ["mend", "sanctuary", "cleanse", "aegis", "rally", "refresh", "ward", "season",
                "dart", "bolt", "tempo", "renewal", "haze", "stride", "guard", "burst"],
    "artillery": ["bolt", "lance", "cataclysm", "cannon", "barrage", "needle", "burst", "mark",
                  "focus", "meteor", "linger", "haze", "dart", "tempo", "hobble", "ward"],
    "controller": ["domain", "season", "drag", "bind", "ground", "hex", "burst", "hobble",
                   "haze", "linger", "curse", "tempo", "meteor", "mark", "roar", "bolt"],
    "disruptor": ["unmaking", "hex", "fatigue", "dread", "stagger", "bind", "challenge", "dart",
                  "cloak", "sidestep", "curse", "jab", "hunt", "haze", "drag", "mark"],
    "skirmisher": ["jab", "dart", "hunt", "rush", "sidestep", "stride", "cloak", "flurry",
                   "siphon", "hobble", "finale", "focus", "strike", "needle", "requiem", "barrage"],
}


class Ctx:
    def __init__(self, el, counters):
        self.el = el
        self.N, self.stuff, self.words, self.hazard, self.wall = ELEMENTS[el]
        self.counters = counters
        self.kind = ""
        self.name = ""

    def sub(self, suffix):
        return f"mv_{self.el}_{self.kind}_{suffix}_fx"


def move_id(el, kind):
    return f"mv_{el}_{kind}"


def read_chart():
    data = json.loads((DEFS / "elements.json").read_text(encoding="utf-8"))
    for t in data["templates"]:
        if t["kind"] == "element_chart":
            return {r["attack"]: r["against"] for r in t["values"]["rows"]}
    sys.exit("no element chart")


def counters_of(chart, el):
    """Elements that hit `el` for 200, in ORDER."""
    return [a for a in ORDER if chart.get(a, {}).get(el) == 200]


def existing_names():
    out = set()
    for f in DEFS.glob("*.json"):
        if f.name.startswith("moves_") or f.name == "roster_new_types.json":
            continue
        for t in json.loads(f.read_text(encoding="utf-8"))["templates"]:
            if t["kind"] in ("ability", "move", "creature"):
                out.add(norm(t["values"].get("name", "")))
    return out


def pick_name(c, ei, ki, pattern, used, taken, word_use):
    words = c.words
    cap = math.ceil(len(KINDS) / len(words)) + 1
    for step in range(len(words) * 2):
        w = words[(ki * 5 + ei * 3 + step) % len(words)]
        # "Lingering {w}", "Reckless {w}" and "Hundred {w} Strikes" want a noun.
        if w in ADJECTIVES and not pattern.startswith("{w}"):
            continue
        if w.lower() in pattern.lower() or (step < len(words) and word_use.get(w, 0) >= cap):
            continue
        name = pattern.format(w=w)
        n = norm(name)
        if n in BLOCK or n in used or n in taken:
            continue
        word_use[w] = word_use.get(w, 0) + 1
        used.add(n)
        return name
    sys.exit(f"no name for {c.el} {pattern}")


def build_element(el, ei, chart, taken):
    c = Ctx(el, counters_of(chart, el))
    templates = []
    rows = []
    used = set()
    word_use = {}
    for ki, (kind, cat, pattern, fn) in enumerate(KINDS):
        c.kind = kind
        spec = fn(c)
        pattern = spec.get("pattern", pattern)
        c.name = pick_name(c, ei, ki, pattern, used, taken, word_use)
        spec = fn(c)  # again, so extra bundle names carry the move's name
        mid = move_id(el, kind)
        act = {"targeting": spec["t"], "costs": spec["costs"], "cooldown_s": spec["cd"], "ready_s": spec["ready"]}
        for k in ("range", "radius", "affects", "charges", "lose_on"):
            if k in spec:
                act[k] = spec[k]
        tags = ["creature_active", "library", f"library_{cat}"] + spec.get("tags", [])
        if "aim_self" in tags:
            # Centred on the user when ordered; 3 m of reach keeps a creature
            # that moves during the wind-up from fizzling its own burst.
            act["range"] = 3
        bundle = {"name": c.name, "effects": spec["fx"]}
        if "dur" in spec:
            bundle["duration"] = spec["dur"]
        if spec.get("btags"):
            bundle["tags"] = spec["btags"]
        templates.append({"id": f"{mid}_fx", "kind": "bundle", "values": bundle})
        for suffix, bv in spec.get("extra", {}).items():
            templates.append({"id": c.sub(suffix), "kind": "bundle", "values": bv})
        text = f"{c.N}: {spec['text']}"
        ab = {"name": c.name, "text": text, "bundle": f"{mid}_fx", "tags": tags, "activation": act}
        if "fly" in spec:
            # Delivered (sw-l1su.81): it flies, so a foe can read and dodge it.
            fly = spec["fly"]
            ab["delivery"] = fly
            how = "lobbed" if fly.get("arc") == "lobbed" else "flying"
            ab["text"] = f"{text} The shot is {how} at {fly['speed_mps']} m/s: a quick foe can step aside."
        templates.append({"id": mid, "kind": "ability", "values": ab})
        rows.append({"id": mid, "kind": kind, "cat": cat, "name": c.name, "costs": spec["costs"], "tier": tier(spec["costs"]),
                     "ready": spec["ready"], "cd": spec["cd"], "text": spec["text"], "act": act})
    return templates, rows


# --- new creatures (the five new elements) ------------------------------------------------
# id, name, element, role, pace, hp, attack, defence, body, sight, size, archetype,
# simpl (S, I, M, P), training, prefers, library abilities (default loadout), sprite donor, text
NEW_CREATURES = [
    ("rivetusk", "Rivetusk", "alloy", "tank", "slow", 128, 112, 140, "body_bulwark", 24, "large", "arch_bulwark", (4, 2, 4, 3), 4,
     ["threat", "nearest"], ["ground", "counter", "crusher"], "pebblewarden",
     "A riveted, plate-backed boar that bolts walls into place and dares anything to hit it."),
    ("gildwing", "Gildwing", "alloy", "skirmisher", "fast", 62, 120, 95, "body_lancer", 34, "small", "arch_skirmisher", (4, 4, 3, 3), 3,
     ["wounded", "nearest"], ["jab", "hunt", "sidestep"], "glintwing",
     "A gilt-feathered dart of a bird whose wings ring like blades as it cuts across the field."),
    ("mirefang", "Mirefang", "blight", "disruptor", "fast", 72, 115, 85, "body_sprinter", 34, "small", "arch_stalker", (4, 4, 3, 3), 4,
     ["casters", "wounded"], ["linger", "fatigue", "cloak"], "duskprowl",
     "A low, oily marsh-cat whose bite leaves a venom that works on long after it has gone."),
    ("bilemaw", "Bilemaw", "blight", "controller", "slow", 90, 95, 115, "body_sporer", 30, "large", "arch_warden", (3, 3, 4, 4), 4,
     ["nearest", "element_edge"], ["domain", "ground", "drag"], "gloomcap",
     "A bloated bog-toad that breathes a ring of rot around itself and sows mire where foes land."),
    ("lullmoth", "Lullmoth", "dream", "controller", "medium", 64, 100, 90, "body_glider", 36, "medium", "arch_warden", (3, 4, 3, 4), 4,
     ["casters", "threat"], ["bind", "haze", "hex"], "driftmantle",
     "A great soft-winged moth whose wingbeats send foes into a waking sleep."),
    ("reverine", "Reverine", "dream", "support", "medium", 66, 90, 105, "body_spitter", 32, "medium", "arch_warden", (3, 4, 4, 4), 5,
     ["nearest"], ["mend", "cleanse", "bolt"], "tidewisp",
     "A pale, drifting deer-spirit that soothes its friends and lets fly bright bolts of thought."),
    ("knucklehorn", "Knucklehorn", "brawn", "sweeper", "medium", 92, 130, 115, "body_brawler", 26, "large", "arch_bruiser", (5, 3, 4, 2), 3,
     ["nearest", "element_edge"], ["flurry", "gathering", "crusher"], "quarrymaw",
     "A knuckle-walking horned brute that trains on boulders and fights in blurring flurries."),
    ("palmstrider", "Palmstrider", "brawn", "skirmisher", "fast", 70, 120, 90, "body_sprinter", 32, "medium", "arch_berserker", (5, 3, 3, 3), 3,
     ["wounded", "nearest"], ["jab", "rush", "counter"], "sparkhound",
     "A lean, long-limbed ape that closes the gap in a heartbeat and turns every blow back on its giver."),
    ("haloquill", "Haloquill", "dawn", "artillery", "medium", 56, 105, 90, "body_skylobber", 40, "medium", "arch_artillery", (3, 4, 3, 4), 4,
     ["element_edge", "wounded"], ["lance", "burst"], "zephyrkit",
     "A crested sky-bird ringed in light that lances foes from far back and rains glare on them."),
    ("dawnmane", "Dawnmane", "dawn", "tank", "slow", 116, 105, 125, "body_bulwark", 26, "large", "arch_bulwark", (4, 3, 5, 3), 5,
     ["threat", "nearest"], ["aegis", "ground", "challenge"], "ridgebuck",
     "A heavy golden-maned beast that raises walls of light and calls every foe to face it."),
]
VALUES = {"tank": 5, "skirmisher": 4, "disruptor": 4, "controller": 5, "support": 5, "sweeper": 5, "artillery": 5}

# Team-preview move names for the new creatures (the inert "move" kind; 03 Data Model).
PREVIEW_MOVES = {
    "alloy": [("rivet_snap", "Rivet Snap", "A snapping bite of riveted metal at close range", "standard", 40, 2), ("anvil_shove", "Anvil Shove", "A heavy, flat-plated shove", "standard", 50, 2)],
    "blight": [("bile_spit", "Bile Spit", "A gob of bile spat at range", "standard", 40, 12), ("canker_bite", "Canker Bite", "A festering bite", "standard", 45, 2)],
    "dream": [("reverie_flicker", "Reverie Flicker", "A flicker of half-seen thought thrown at range", "standard", 40, 14), ("trance_pulse", "Trance Pulse", "A slow pulse that dulls the mind", "support", 0, 10)],
    "brawn": [("knuckle_rap", "Knuckle Rap", "A sharp knuckle blow", "standard", 45, 2), ("palm_heel", "Palm Heel", "A driving palm strike", "standard", 50, 2)],
    "dawn": [("gleam_dart", "Gleam Dart", "A dart of hard light thrown at range", "standard", 40, 16), ("halo_pulse", "Halo Pulse", "A ring of warm light", "support", 0, 10)],
}


def sprite_of(donor):
    for f in CREATURE_FILES[:-1]:
        for t in json.loads((DEFS / f).read_text(encoding="utf-8"))["templates"]:
            if t["id"] == donor:
                return t["values"]["sprite"]
    sys.exit(f"no sprite donor {donor}")


def keep_sprite(cid, donor):
    """The creature's sprite: its own block in roster_new_types.json if it has
    one (painted art, sw-l1su.105), else its donor's (sw-l1su.106)."""
    donor_sprite = sprite_of(donor)
    path = DEFS / CREATURE_FILES[-1]
    if path.exists():
        for t in json.loads(path.read_text(encoding="utf-8"))["templates"]:
            if t["id"] == cid:
                own = t.get("values", {}).get("sprite")
                if own and own != donor_sprite:
                    return own
    return donor_sprite


def learnable_for(cid, el, role, defaults):
    kinds = ROLE_KINDS[role]
    head = [k for k in kinds[:8]]
    tail = sorted(kinds[8:], key=lambda k: hashlib.md5(f"{cid}:{k}".encode()).hexdigest())
    out = []
    for k in head + tail:
        mid = move_id(el, k)
        if mid in defaults or mid in out:
            continue
        out.append(mid)
        if len(out) == LEARNABLE:
            break
    return out


def new_creature_templates():
    out = []
    for el, moves in PREVIEW_MOVES.items():
        for mid, name, what, cls, power, rng in moves:
            out.append({"id": mid, "kind": "move", "values": {
                "name": name, "text": f"{what} ({ELEMENTS[el][0]}). Team preview names its attack after this move; in battle it fights with its body's weapon (see Basic attack).",
                "element": el, "class": cls, "power": power, "accuracy_pm": 1000 if cls == "support" else 950,
                "contact": rng <= 2, "range_m": rng, "points": 10 if cls == "support" else 15, "cooldown_turns": 1 if cls == "support" else 0,
                "costs": {"arena_energy": 1}}})
    for (cid, name, el, role, pace, hp, atk, dfn, body, sight, size, arch, simpl, training, prefers, abil, donor, text) in NEW_CREATURES:
        abilities = [move_id(el, k) for k in abil]
        out.append({"id": cid, "kind": "creature", "values": {
            "name": name, "text": text, "element": el, "role": role, "pace": pace, "hp": hp, "value": VALUES[role],
            "attack": atk, "defence": dfn, "unit": body, "sight": sight, "size_class": size,
            "moves": [m[0] for m in PREVIEW_MOVES[el]], "abilities": abilities,
            "learnable": learnable_for(cid, el, role, abilities), "archetype": arch,
            "simpl": {"stamina": simpl[0], "instinct": simpl[1], "morale": simpl[2], "prowess": simpl[3]},
            "training": training, "prefers": prefers, "sprite": keep_sprite(cid, donor)}})
    return out


def dump(path, templates, header):
    lines = ["{", '"templates": [']
    lines.append(",\n".join("\t" + json.dumps(t, ensure_ascii=False) for t in templates))
    lines += ["]", "}", ""]
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def patch_learnable():
    """Writes each existing creature's learnable list into its own line."""
    for f in CREATURE_FILES[:-1]:
        p = DEFS / f
        src = p.read_text(encoding="utf-8")
        out = []
        for line in src.split("\n"):
            if '"kind": "creature"' in line:
                t = json.loads(line.strip().rstrip(","))
                v = t["values"]
                learn = learnable_for(t["id"], v["element"], v.get("role", "sweeper"), v.get("abilities", []))
                line = re.sub(r', "learnable": \[[^\]]*\]', "", line)
                abl = re.search(r'"abilities": \[[^\]]*\]', line)
                if abl is None:
                    sys.exit(f"{f}: {t['id']} has no abilities list")
                ins = ', "learnable": ' + json.dumps(learn)
                line = line[:abl.end()] + ins + line[abl.end():]
                json.loads(line.strip().rstrip(","))
            out.append(line)
        p.write_text("\n".join(out), encoding="utf-8", newline="\n")


def patch_manifest(files):
    src = MANIFEST.read_text(encoding="utf-8")
    missing = [f for f in files if f'"defs/{f}"' not in src]
    if missing:
        m = re.search(r'\n(\s*)"defs/lineup\.json",', src)
        add = "".join(f'\n{m.group(1)}"defs/{f}",' for f in missing)
        src = src[:m.end()] + add + src[m.end():]
        MANIFEST.write_text(src, encoding="utf-8", newline="\n")


def costs_text(costs):
    return " ".join(f"{p[0].upper()}{n}" for p, n in costs.items())


def doc_tables(all_rows, chart):
    first = all_rows[ORDER[0]]
    mark = {200: "**2×**", 50: "½", 0: "0"}
    out = ["<!-- generated by harness/tools/arena_moves/gen_arena_moves.py: do not edit by hand -->", "",
           "### The chart (the row attacks the column; blank is 1×)", "",
           "| Attack → | " + " | ".join(ELEMENTS[e][0] for e in ORDER) + " |", "|---|" + "---|" * len(ORDER)]
    for a in ORDER:
        out.append(f"| {ELEMENTS[a][0]} | " + " | ".join(mark.get(chart[a].get(d, 100), "") for d in ORDER) + " |")
    out += ["",
           "### The kit (every element has all 58, in its own element)", "",
           "| # | Kind | Class | Tier | Cost | Wind-up, cooldown | Ember's version says |", "|---|---|---|---|---|---|---|"]
    for i, r in enumerate(first):
        a = r["act"]
        extra = []
        if a.get("charges"):
            extra.append(f"{a['charges']} charge")
        if a.get("lose_on"):
            extra.append("lost if hit")
        wc = f"{r['ready']} s, {r['cd']} s" + (f" ({', '.join(extra)})" if extra else "")
        out.append(f"| {i + 1} | {r['kind']} | {r['cat']} | {r['tier']} | {costs_text(r['costs'])} | {wc} | {r['text']} |")
    out += ["", "Kind `ground` is a wall (`{w} Rampart`) for elements with a wall feature and a landing trap (`{w} Snarefield`) for the rest. Kind `linger` adds each element's own rider (§13.3).", ""]
    for group, title in ((ORDER[:8], "The first eight"), (ORDER[8:], "The five new elements")):
        out += [f"### Names: {title.lower()}", "", "| Kind | " + " | ".join(ELEMENTS[e][0] for e in group) + " |",
                "|---|" + "---|" * len(group)]
        for i, k in enumerate(KIND_KEYS):
            out.append(f"| {k} | " + " | ".join(all_rows[e][i]["name"] for e in group) + " |")
        out.append("")
    return "\n".join(out)


def patch_doc(tables):
    if not DOC.exists():
        return
    src = DOC.read_text(encoding="utf-8")
    a, b = "<!-- moves:begin -->", "<!-- moves:end -->"
    if a not in src or b not in src:
        return
    src = src[:src.index(a) + len(a)] + "\n" + tables + "\n" + src[src.index(b):]
    DOC.write_text(src, encoding="utf-8", newline="\n")


def main():
    chart = read_chart()
    for el in ORDER:
        if el not in chart:
            sys.exit(f"elements.json has no chart row for {el}")
    taken = existing_names()
    all_rows = {}
    files = []
    for ei, el in enumerate(ORDER):
        templates, rows = build_element(el, ei, chart, taken)
        for r in rows:
            taken.add(norm(r["name"]))
        all_rows[el] = rows
        name = f"moves_{el}.json"
        dump(DEFS / name, templates, f"Generated by harness/tools/arena_moves/gen_arena_moves.py (sw-l1su.99): the {ELEMENTS[el][0]} move library.")
        files.append(name)
    feats = [{"id": fid, "kind": "feature", "values": v} for fid, v in FEATURES.items()]
    dump(DEFS / "moves_terrain.json", feats, "Generated by harness/tools/arena_moves/gen_arena_moves.py (sw-l1su.99): terrain the move library places.")
    dump(DEFS / "roster_new_types.json", new_creature_templates(), "Generated by harness/tools/arena_moves/gen_arena_moves.py (sw-l1su.99): creatures of the five new elements.")
    patch_learnable()
    patch_manifest(["moves_terrain.json"] + files + ["roster_new_types.json"])
    patch_doc(doc_tables(all_rows, chart))
    counts = {el: (sum(r["cat"] == "damage" for r in rows), sum(r["cat"] == "ability" for r in rows)) for el, rows in all_rows.items()}
    print("moves per element (damaging, other):", counts)


if __name__ == "__main__":
    main()
