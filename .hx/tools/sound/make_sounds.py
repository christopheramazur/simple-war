"""Writes the game's sounds (data/ui/sound/*.wav) from the recipes below.

    uv run --no-project --with numpy --with pillow python .hx/tools/sound/make_sounds.py [name ...]
        [--sheet out.png] [--check]

Nothing here was recorded: every sound is noise and tones put together
(synth.py), the same each time. A recorded sound can replace any of them: put
its file in data/ui/sound/ under the same name and take the recipe out, so the
next run leaves it alone. How loud a sound is in the game, how often it may
sound and what plays it is data/ui/sound.json, not here: every file is brought
to one loudness.

--sheet draws their spectrograms on one picture, --check measures the files
that are there and writes none. After a run, `hx godot check` imports them.
"""
import argparse
import sys
import wave
from multiprocessing import Pool
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from synth import (SR, band, carry, decay, ends, grains, high, level, loop, loudness, low, n_of, noise, put, room,
                   silence, slide, small_speaker, struck, swell, time, tone, trim, warm)

OUT = Path(__file__).resolve().parents[3] / "data/ui/sound"
BANK = {}

D2, A2, D3, F3, G3, A3, BB3, C4, D4, E4, F4, FS4, G4, A4, D5, A5, D6, E6, A6 = (
    73.42, 110.0, 146.83, 174.61, 196.0, 220.0, 233.08, 261.63, 293.66, 329.63, 349.23, 369.99, 392.0, 440.0, 587.33, 880.0,
    1174.66, 1318.51, 1760.0)


def sound(name, takes=1, rate=SR, loops=False):
    """`takes`: how many variants to make (name_1, name_2, ...), so a sound
    heard often is not the same each time. `rate`: half of SR is enough for
    what has nothing much above 8 kHz."""
    def add(make):
        BANK[name] = {"make": make, "takes": takes, "rate": rate, "loops": loops}
        return make
    return add


# --- shared bodies --------------------------------------------------------------

def tick(rng, f, body=1.0, seconds=0.09):
    """A small hard thing touched: what the interface is made of."""
    x = struck(seconds, [(f, 0.014, 1.0), (f * 2.02, 0.009, 0.45), (f * 3.03, 0.005, 0.25), (f * 0.25, 0.012, 0.7 * body)], rng, 0.01)
    return x + 0.3 * high(noise(seconds, rng), 2500) * decay(seconds, 0.0018, 0.0002)


def tok(rng, f=330.0, seconds=0.14):
    """A wooden piece put down on a map table."""
    x = struck(seconds, [(f, 0.030, 1.0), (f * 1.51, 0.024, 0.7), (f * 2.27, 0.016, 0.5), (f * 4.4, 0.008, 0.3)], rng, 0.015)
    return x + 0.5 * band(noise(seconds, rng), 1900, 0.8) * decay(seconds, 0.004, 0.0003)


def bell(seconds, f, tau, bright=1.6, ratio=2.76):
    t = time(seconds)
    return np.sin(2 * np.pi * f * t + bright * np.exp(-t / (tau * 0.35)) * np.sin(2 * np.pi * f * ratio * t)) * decay(seconds, tau, 0.002)


def horn(seconds, f, rng, bright=1.0, attack=0.05):
    """Three horns on one note: the upper partials come with the breath."""
    t = time(seconds)
    bend = 1 + 0.004 * np.sin(2 * np.pi * 5.2 * t + rng.uniform(0, 6.28)) * np.clip((t - 0.25) / 0.3, 0, 1)
    breath = swell(seconds, (0, 0), (min(attack / seconds, 0.3), 1), (0.4, 0.82), (0.8, 0.7), (1, 0))
    out = np.zeros_like(t)
    for _ in range(3):
        phase = 2 * np.pi * np.cumsum(f * (1 + rng.uniform(-0.003, 0.003)) * bend) / SR
        for k in range(1, 15):
            if f * k > 9000:
                break
            out += breath ** (1 + 0.3 * k / bright) / k ** (1.35 - 0.35 * bright) * np.sin(k * phase + rng.uniform(0, 6.28))
    return low(out / 3, 900 + 2600 * bright * breath) + 0.02 * breath * band(noise(seconds, rng), f * 4, 1.0)


def strings(seconds, f, rng, dark=900.0):
    """Low strings, a few players a little apart."""
    t = time(seconds)
    out = np.zeros_like(t)
    for _ in range(4):
        phase = np.cumsum(np.full_like(t, f * (1 + rng.uniform(-0.004, 0.004)))) / SR + rng.uniform()
        out += 2 * (phase % 1.0) - 1
    return low(out / 4, dark, 0.9)


def taiko(rng, f=60.0, seconds=0.9):
    x = tone(seconds, slide(seconds, f * 1.65, f, 0.045)) * decay(seconds, 0.21, 0.002)
    x += struck(seconds, [(f * 2.7, 0.08, 0.35), (f * 4.1, 0.05, 0.2)], rng, 0.02)
    return carry(x + 0.55 * low(noise(seconds, rng), 900) * decay(seconds, 0.014, 0.0005), 0.6)


def timpani(rng, f, seconds=1.4):
    x = struck(seconds, [(f, 0.45, 1.0), (f * 1.5, 0.32, 0.6), (f * 1.99, 0.25, 0.4), (f * 2.44, 0.18, 0.25), (f * 2.9, 0.14, 0.15)], rng, 0.004)
    return x + 0.5 * low(noise(seconds, rng), 700) * decay(seconds, 0.012, 0.001)


def snare(rng, seconds=0.24):
    x = struck(seconds, [(188, 0.05, 0.8), (331, 0.035, 0.5)], rng, 0.02)
    return x + 0.55 * high(noise(seconds, rng), 1400) * decay(seconds, 0.055, 0.0006)


def boot(rng, seconds=0.16):
    x = 0.8 * tone(seconds, slide(seconds, rng.uniform(100, 125), 60, 0.02)) * decay(seconds, 0.028, 0.002)
    grit = 0.5 + 0.5 * np.abs(low(noise(seconds, rng), 120))
    return x + 0.6 * band(noise(seconds, rng), rng.uniform(1500, 2900), 0.8) * grit * decay(seconds, 0.03, 0.005)


def ping(rng, lo=2600.0, hi=5200.0, seconds=0.3):
    """A bit of metal: a coin, a buckle."""
    f = rng.uniform(lo, hi)
    return struck(seconds, [(f, 0.07, 1.0), (f * 1.51, 0.05, 0.6), (f * 2.34, 0.03, 0.4)], rng, 0.01)


def clang(rng, seconds=0.7, f=870.0, ring=1.0):
    ratios = [(1, 0.12, 0.8), (1.503, 0.16, 1.0), (2.152, 0.18, 0.9), (2.97, 0.14, 0.7), (3.92, 0.10, 0.5), (5.58, 0.07, 0.35), (7.02, 0.04, 0.25)]
    x = struck(seconds, [(f * r, tau * ring, g) for r, tau, g in ratios], rng, 0.03)
    return x + 0.8 * high(noise(seconds, rng), 2500) * decay(seconds, 0.006, 0.0002)


def shard(rng, seconds=0.35):
    f = rng.uniform(2400, 8800)
    return struck(seconds, [(f, rng.uniform(0.04, 0.12), 1.0), (f * 1.34, 0.05, 0.6), (f * 1.87, 0.03, 0.4)], rng, 0.02)


def bubble(rng, lo=300.0, hi=1100.0, seconds=0.09):
    f = rng.uniform(lo, hi)
    return tone(seconds, f * (1 + 0.9 * time(seconds) / seconds)) * decay(seconds, 0.02, 0.003)


def spit(rng, seconds=0.2):
    return band(noise(seconds, rng), slide(seconds, 900, 2300, 0.05), 1.2) * decay(seconds, 0.035, 0.004)


# --- the interface: small, dry, close --------------------------------------------

@sound("press")
def _(rng):
    return tick(rng, A5)


@sound("on")
def _(rng):
    return put(put(silence(0.16), tick(rng, A5), 0, 0.8), tick(rng, D6), 0.05)


@sound("off")
def _(rng):
    return put(put(silence(0.16), tick(rng, D6), 0, 0.8), tick(rng, A5), 0.05)


@sound("slide")
def _(rng):
    return tick(rng, A6, 0.0, 0.035)


@sound("open")
def _(rng):
    x = band(noise(0.2, rng), slide(0.2, 500, 1900, 0.09), 1.1) * swell(0.2, (0, 0), (0.45, 1), (1, 0)) * 0.5
    return put(x, tick(rng, A5), 0.1, 0.8)


@sound("close")
def _(rng):
    x = band(noise(0.2, rng), slide(0.2, 1700, 450, 0.07), 1.1) * swell(0.2, (0, 0), (0.25, 1), (1, 0)) * 0.5
    return put(x, tick(rng, D5), 0.06, 0.8)


@sound("refuse")
def _(rng):
    def knock():
        t = time(0.13)
        buzz = low(np.sign(np.sin(2 * np.pi * 147 * t)), 700) * decay(0.13, 0.03, 0.003)
        return struck(0.13, [(196, 0.035, 1.0), (294, 0.028, 0.6), (400, 0.015, 0.3)], rng, 0.01) + 0.35 * buzz
    return put(put(silence(0.28), knock()), knock(), 0.095, 0.85)


@sound("note")
def _(rng):
    x = put(put(silence(1.0), bell(0.9, A5, 0.22)), bell(0.9, E6, 0.26), 0.09, 0.75)
    return room(x, rng, 0.8, 0.2, 4000)


# --- orders ----------------------------------------------------------------------

@sound("select", takes=2)
def _(rng):
    x = tok(rng, A4)
    return x + 0.35 * band(noise(0.14, rng), 1500, 0.7) * decay(0.14, 0.02, 0.006)


@sound("order", takes=2)
def _(rng):
    x = put(put(silence(0.24), tok(rng, E4)), tok(rng, A3 * 1.12), 0.07, 0.6)
    return room(x, rng, 0.25, 0.12, 2200)


@sound("order_off")
def _(rng):
    x = band(noise(0.2, rng), slide(0.2, 1300, 600, 0.06), 1.0) * swell(0.2, (0, 0), (0.3, 0.5), (1, 0)) * 0.6
    return put(x, tok(rng, 262), 0.05, 0.7)


@sound("radio", takes=3)
def _(rng):
    """An order goes out over the net: key, breath of static, unkey."""
    s = 0.26
    hiss = band(noise(s, rng), 1700, 0.55)
    x = hiss * swell(s, (0, 0), (0.02, 1), (0.16, 0.5), (0.5, 0.28), (0.66, 0.9), (0.72, 0.25), (1, 0))
    put(x, tick(rng, 1500, 0.4), 0.0, 1.2)
    return low(high(warm(x, 2.5), 350), 3400)


# --- the overworld ------------------------------------------------------------------

@sound("march", rate=SR // 2, loops=True)
def _(rng):
    beat, steps = 0.5, 8
    x = silence(beat * steps + 0.5)
    for k in range(steps):
        for _ in range(6):
            put(x, boot(rng), 0.04 + k * beat + abs(rng.normal(0, 0.016)), rng.uniform(0.4, 1.0))
        if k % 2:
            put(x, ping(rng, 3000, 4200), k * beat + 0.09, 0.05)
    n = n_of(beat * steps)
    out = x[:n].copy()
    out[: len(x) - n] += x[n:]  # what rings past the end is heard at the start
    return out


@sound("taken", rate=SR // 2)
def _(rng):
    x = silence(1.3)
    put(x, snare(rng), 0.0, 0.4)
    put(x, snare(rng), 0.035, 0.7)
    put(x, taiko(rng), 0.04, 0.8)
    put(x, horn(0.40, D4, rng), 0.05, 0.8)
    put(x, horn(0.85, A4, rng), 0.36, 0.9)
    return room(x, rng, 1.3, 0.28, 2600)


@sound("lost", rate=SR // 2)
def _(rng):
    x = silence(1.4)
    put(x, taiko(rng, 52), 0.0, 0.9)
    put(x, horn(0.45, D4, rng, 0.55), 0.04, 0.9)
    put(x, horn(1.0, BB3, rng, 0.45), 0.40, 1.0)
    return room(x, rng, 1.4, 0.3, 1700)


@sound("flag")
def _(rng):
    s = 0.5
    flap = 0.5 + 0.5 * np.sin(2 * np.pi * np.cumsum(slide(s, 26, 12, 0.2)) / SR)
    x = band(noise(s, rng), 950, 0.7) * flap ** 3 * decay(s, 0.16, 0.01)
    return room(put(x, tok(rng, 247), 0.0, 0.5), rng, 0.6, 0.2, 1800)


@sound("cache")
def _(rng):
    x = struck(0.8, [(210, 0.05, 1.0), (341, 0.04, 0.7), (523, 0.03, 0.4)], rng, 0.02)
    x += 0.4 * band(noise(0.8, rng), 1100, 0.8) * decay(0.8, 0.012, 0.001)
    x += 0.4 * grains(0.8, rng, 11, ping, 0.12, 0.6, 1.5)
    return room(x, rng, 0.5, 0.18, 4000)


@sound("raised")
def _(rng):
    x = silence(0.95)
    for at, g in [(0, 0.35), (0.085, 0.4), (0.16, 0.5), (0.225, 0.55), (0.285, 0.65), (0.34, 0.8)]:
        put(x, snare(rng), at, g)
    for _ in range(9):
        put(x, boot(rng), 0.47 + abs(rng.normal(0, 0.008)), rng.uniform(0.5, 0.9))
    return room(x, rng, 0.7, 0.2, 2400)


@sound("arrive")
def _(rng):
    x = silence(0.9)
    for at, f, g in [(0.0, 150, 1.0), (0.17, 178, 0.7)]:
        put(x, struck(0.4, [(f, 0.06, 1.0), (f * 1.6, 0.045, 0.6), (f * 2.5, 0.03, 0.4)], rng, 0.03), at, g)
        put(x, low(noise(0.2, rng), 800) * decay(0.2, 0.02, 0.001), at, 0.6 * g)
    x += 0.16 * grains(0.9, rng, 9, lambda r: ping(r, 1700, 3300), 0.05, 0.6)
    return room(x, rng, 0.6, 0.2, 2400)


@sound("sighted", rate=SR // 2)
def _(rng):
    s = 0.95
    shake = 0.72 + 0.28 * np.sin(2 * np.pi * 11.5 * time(s))
    x = (strings(s, A2, rng, 1500) + strings(s, A2 * 1.0595, rng, 1500)) * 1.35 * shake * swell(s, (0, 0), (0.18, 0.4), (0.55, 1), (1, 0)) * 0.7
    put(x, taiko(rng, 56), 0.0, 0.9)
    return room(x, rng, 1.1, 0.25, 1600)


@sound("battle", rate=SR // 2)
def _(rng):
    x = silence(1.8)
    put(x, taiko(rng, 58), 0.0, 0.8)
    put(x, taiko(rng, 54, 1.2), 0.23, 1.2)
    put(x, clang(rng, 1.1, 760, 1.5), 0.25, 0.22)
    put(x, horn(1.3, D3, rng, 1.0), 0.24, 0.8)
    put(x, horn(1.3, A3 * 0.5, rng, 0.9), 0.24, 0.6)
    return room(x, rng, 1.9, 0.32, 1900)


@sound("won", rate=SR // 2)
def _(rng):
    x = silence(2.0)
    put(x, timpani(rng, D2 * 1.5), 0.0, 0.7)
    for at, f, s in [(0.0, D4, 0.3), (0.19, FS4, 0.32), (0.38, A4, 1.5), (0.38, D4, 1.5), (0.40, FS4, 1.5)]:
        put(x, horn(s, f, rng), at, 0.65)
    put(x, timpani(rng, D2 * 2), 0.38, 0.9)
    return room(x, rng, 1.8, 0.3, 2600)


@sound("fell", rate=SR // 2)
def _(rng):
    x = silence(2.2)
    put(x, taiko(rng, 50, 1.4), 0.0, 1.0)
    for at, f, s in [(0.02, D4, 0.55), (0.46, C4, 0.55), (0.90, A3, 1.2), (0.92, F3, 1.2)]:
        put(x, horn(s, f, rng, 0.4, 0.08), at, 0.75)
    return room(x, rng, 1.9, 0.32, 1500)


@sound("defeated", rate=SR // 2)
def _(rng):
    s = 2.8
    x = struck(s, [(98, 1.0, 1.0), (157, 0.85, 0.7), (223, 0.75, 0.6), (331, 0.55, 0.45), (447, 0.42, 0.35), (689, 0.28, 0.25), (1021, 0.16, 0.18)], rng, 0.006)
    x *= swell(s, (0, 0.5), (0.03, 1), (1, 0.6))
    put(x, taiko(rng, 48, 1.4), 0.0, 1.0)
    return room(x, rng, 2.2, 0.3, 1400)


def _anthem(rng, seconds, bars, bright):
    """Horn chords over drums: [(when, [notes], how long, drum)]."""
    x = silence(seconds)
    for at, notes, s, drum in bars:
        for f in notes:
            put(x, horn(s, f, rng, bright, 0.06), at + rng.uniform(0, 0.012), 0.55)
        if drum:
            put(x, timpani(rng, drum), at, 1.0)
    return x


@sound("victory", rate=SR // 2)
def _(rng):
    bars = [(0.0, [D3, A3, D4, FS4], 0.5, D2 * 2), (0.52, [D3, A3, D4, A4], 0.28, 0), (0.80, [G3, D4, G4], 0.75, 98.0),
            (1.58, [A3, E4, A4], 0.75, A2), (2.36, [D3, A3, D4, FS4, A4], 2.2, D2 * 2)]
    x = _anthem(rng, 4.6, bars, 1.0)
    for k in range(9):
        put(x, snare(rng), 1.98 + 0.042 * k, 0.12 + 0.05 * k)
    return room(x, rng, 2.4, 0.3, 2800)


@sound("defeat", rate=SR // 2)
def _(rng):
    bars = [(0.0, [D3, F3, A3], 1.1, D2), (1.1, [BB3 / 2, F3, BB3], 1.1, 58.27), (2.2, [G3 / 2, D3, G3], 1.0, 49.0), (3.2, [D3 / 2, A2, D3, F3], 2.4, D2)]
    return room(_anthem(rng, 5.6, bars, 0.45), rng, 2.6, 0.34, 1400)


# --- the turn ------------------------------------------------------------------------

@sound("turn", rate=SR // 2)
def _(rng):
    s = 1.3
    breath = swell(s, (0, 0), (0.22, 1), (0.5, 0.6), (1, 0))
    x = sum(g * tone(s, f * d) for f, g in [(D3, 0.8), (A3, 0.6), (D4, 0.3)] for d in (0.998, 1.002)) * breath * 0.4
    put(x, bell(1.1, D5, 0.3, 1.0), 0.12, 0.3)
    return room(x, rng, 1.2, 0.25, 3000)


@sound("react")
def _(rng):
    x = silence(0.8)
    for at, f, g in [(0.0, A3, 0.8), (0.13, A3, 0.8), (0.26, D4, 1.0)]:
        put(x, strings(0.3, f, rng, 2200) * decay(0.3, 0.06, 0.006), at, g)
        put(x, tok(rng, f * 1.5), at, 0.4)
    return room(x, rng, 0.7, 0.2, 2600)


# --- weapons: a crack, a body, a push of air and the land answering ----------------------

def shot(rng, crack, body, body_tau, punch, punch_tau, tail, dark, start=170.0, much=0.3):
    s = max(0.12, 5 * body_tau, 5 * punch_tau)
    x = crack * high(noise(s, rng), 1800) * decay(s, 0.006, 0.0002)
    x += 1.3 * band(noise(s, rng), body * rng.uniform(0.94, 1.06), 0.6) * decay(s, body_tau, 0.0004)
    x += punch * tone(s, slide(s, start, 48, 0.018)) * decay(s, punch_tau, 0.001)
    return room(carry(warm(x, 3.0), much), rng, tail, 0.34, dark, 0.008, [(0.085 * rng.uniform(0.9, 1.1), 0.10), (0.16 * rng.uniform(0.9, 1.1), 0.06)])


@sound("rifle", takes=4)
def _(rng):
    return shot(rng, 1.0, 1150, 0.026, 1.1, 0.034, 0.55, 1800)


@sound("gun", takes=4)
def _(rng):
    """A machine gun's round: short, since the next is on its way."""
    return shot(rng, 0.8, 920, 0.021, 1.2, 0.03, 0.3, 1500)


@sound("marksman", takes=2)
def _(rng):
    return shot(rng, 1.3, 800, 0.05, 1.6, 0.06, 1.2, 1700)


@sound("pistol", takes=2)
def _(rng):
    return shot(rng, 1.0, 1500, 0.017, 0.7, 0.024, 0.4, 2000, 210)


@sound("shotgun", takes=2, rate=SR // 2)
def _(rng):
    return shot(rng, 0.9, 640, 0.055, 1.5, 0.07, 0.75, 1300, 135, 0.8)


@sound("rocket", takes=2)
def _(rng):
    s = 0.95
    x = low(noise(s, rng, 2.0), slide(s, 5400, 520, 0.2)) * swell(s, (0, 0), (0.015, 1), (0.25, 0.65), (1, 0))
    x += 0.8 * tone(s, slide(s, 140, 52, 0.03)) * decay(s, 0.06, 0.002)
    return room(warm(x, 2.0), rng, 0.7, 0.25, 1500)


@sound("mortar", takes=2, rate=SR // 2)
def _(rng):
    s = 0.4
    x = sum(g * tone(s, slide(s, f * 1.25, f, 0.02)) * decay(s, tau, 0.002) for f, tau, g in [(94, 0.09, 1.0), (189, 0.06, 0.5), (283, 0.04, 0.3)])
    x += 0.6 * low(noise(s, rng), 950) * decay(s, 0.03, 0.002)
    return room(carry(x, 0.7), rng, 0.6, 0.25, 1100)


def _blast(rng, size):
    s = 0.7 + 0.9 * size
    x = 1.4 * low(noise(s, rng, 3.0), slide(s, 4400, 150, 0.07 + 0.05 * size)) * decay(s, 0.12 + 0.12 * size, 0.002)
    x += 1.1 * tone(s, slide(s, 92, 30, 0.06 + 0.07 * size)) * decay(s, 0.12 + 0.16 * size, 0.003)
    x = warm(x, 2.6)

    def bit(r):
        d = r.uniform(0.01, 0.03)
        return band(noise(d, r), r.uniform(800, 3800), 1.5) * decay(d, d / 3, 0.0005)
    x += 0.12 * grains(s, rng, int(12 + 20 * size), bit, 0.06, 0.75, 1.8)
    return room(x, rng, 0.8 + 0.9 * size, 0.3, 900)


@sound("blast", takes=3, rate=SR // 2)
def _(rng):
    return _blast(rng, 1.0)


@sound("burst", takes=3, rate=SR // 2)
def _(rng):
    return _blast(rng, 0.25)


@sound("arc", takes=3)
def _(rng):
    s = 0.24
    wobble = 1 + 0.10 * low(noise(s, rng), 160)
    x = tone(s, slide(s, 2700, 430, 0.032) * wobble) * decay(s, 0.05, 0.001) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 118 * time(s))))
    x += 0.5 * high(noise(s, rng), 3000) * decay(s, 0.012, 0.0004)
    return room(warm(x, 2.0), rng, 0.35, 0.22, 2600)


@sound("light", takes=2)
def _(rng):
    x = sum(put(silence(0.9), bell(0.85, f * rng.uniform(0.998, 1.002), 0.2, 0.8, 3.01), at, g) for f, at, g in [(D6, 0, 0.8), (1479.98, 0.03, 0.6), (A6, 0.06, 0.6)])
    x += 0.25 * band(noise(0.9, rng), 5200, 1.2) * swell(0.9, (0, 0), (0.08, 1), (1, 0))
    return room(x, rng, 1.3, 0.32, 5000)


@sound("hit", takes=4)
def _(rng):
    s = 0.16
    x = 1.1 * low(noise(s, rng), 780) * decay(s, 0.018, 0.001) + 0.8 * tone(s, slide(s, 170, 78, 0.02)) * decay(s, 0.028, 0.001)
    return carry(x, 0.8) + 0.4 * band(noise(s, rng), rng.uniform(1900, 2700), 1.0) * decay(s, 0.006, 0.0004)


@sound("whizz", takes=3)
def _(rng):
    s = 0.22
    x = band(noise(s, rng), slide(s, rng.uniform(3300, 4100), 1300, 0.09), 4.0) * swell(s, (0, 0), (0.35, 1), (1, 0))
    return x


@sound("down", takes=3)
def _(rng):
    x = silence(0.5)
    for at, g in [(0.0, 0.8), (rng.uniform(0.08, 0.12), 1.0)]:
        put(x, low(noise(0.25, rng), 600) * decay(0.25, 0.028, 0.002) + tone(0.25, slide(0.25, 118, 60, 0.03)) * decay(0.25, 0.04, 0.002), at, g)
    x = carry(x, 1.0)
    x += 0.10 * grains(0.5, rng, 6, lambda r: ping(r, 1800, 3600), 0.1, 0.6)
    return room(x, rng, 0.3, 0.14, 1500)


@sound("swing", takes=3)
def _(rng):
    s = 0.26
    f = np.interp(time(s), [0, 0.12, s], [420, 1750 * rng.uniform(0.9, 1.15), 600])
    return band(noise(s, rng), f, 1.7) * swell(s, (0, 0), (0.42, 1), (1, 0))


@sound("clash", takes=3)
def _(rng):
    x = clang(rng, 0.7, rng.uniform(780, 980))
    x += 0.8 * tone(0.7, slide(0.7, 160, 70, 0.02)) * decay(0.7, 0.035, 0.001)
    return room(x, rng, 0.5, 0.18, 3000)


# --- creatures ------------------------------------------------------------------------

@sound("bite", takes=3)
def _(rng):
    s = 0.34
    t = time(s)
    f = 84 * rng.uniform(0.9, 1.15)
    growl = low(2 * ((np.cumsum(np.full_like(t, f) * (1 + 0.05 * low(noise(s, rng), 30))) / SR) % 1.0) - 1, 720, 1.2)
    x = 0.55 * growl * (0.55 + 0.45 * np.sin(2 * np.pi * 34 * t)) * swell(s, (0, 0), (0.12, 1), (0.6, 0.6), (1, 0))
    for at in (0.0, 0.055):
        put(x, band(noise(0.06, rng), 1500, 1.0) * decay(0.06, 0.007, 0.0004), at, 1.2)
        put(x, tone(0.08, slide(0.08, 290, 140, 0.02)) * decay(0.08, 0.018, 0.001), at, 0.9)
    return x


@sound("spit", takes=3)
def _(rng):
    x = spit(rng)
    return put(x, tone(0.12, slide(0.12, 330, 150, 0.025)) * decay(0.12, 0.022, 0.002), 0.0, 0.9)


@sound("lob", takes=2)
def _(rng):
    s = 0.34
    x = carry(tone(s, slide(s, 260, 100, 0.05)) * decay(s, 0.07, 0.004), 0.5)
    return x + 0.6 * band(noise(s, rng), slide(s, 500, 1100, 0.08), 0.9) * decay(s, 0.05, 0.008)


@sound("splat", takes=3)
def _(rng):
    s = 0.45
    x = 0.9 * low(noise(s, rng), slide(s, 2600, 500, 0.05)) * decay(s, 0.05, 0.002)
    x += 0.8 * tone(s, slide(s, 140, 66, 0.03)) * decay(s, 0.05, 0.002)
    return x + 0.35 * grains(s, rng, 12, lambda r: bubble(r, 260, 900, 0.06), 0.02, 0.6, 1.4)


@sound("beam", takes=2)
def _(rng):
    s = 0.42
    t = time(s)
    f = slide(s, 1250, 760, 0.12)
    x = (tone(s, f) + 0.6 * tone(s, f * 1.505) + 0.35 * tone(s, f * 2.01)) * (0.7 + 0.3 * np.sin(2 * np.pi * 31 * t))
    x = x * swell(s, (0, 0), (0.04, 1), (0.5, 0.7), (1, 0)) + 0.3 * high(noise(s, rng), 3500) * decay(s, 0.05, 0.002)
    return room(x, rng, 0.5, 0.2, 3500)


@sound("puff", takes=3)
def _(rng):
    s = 0.4
    return low(high(noise(s, rng), 350), slide(s, 2600, 900, 0.1)) * swell(s, (0, 0), (0.07, 1), (0.3, 0.45), (1, 0))


# --- the elements ----------------------------------------------------------------------

@sound("ember", takes=2)
def _(rng):
    s = 0.95
    lick = np.clip(0.6 + 0.5 * low(noise(s, rng), 16) * 5, 0.1, 1.6)
    f = np.interp(time(s), [0, 0.16, s], [450, 2700, 380])
    x = low(noise(s, rng, 2.0), f, 0.9) * lick * swell(s, (0, 0), (0.13, 1), (0.45, 0.55), (1, 0))

    def crack(r):
        return high(noise(0.012, r), 1500) * decay(0.012, 0.002, 0.0002)
    return room(x + 0.35 * grains(s, rng, 26, crack, 0.08, 0.9, 1.2), rng, 0.6, 0.16, 1800)


@sound("tide", takes=2)
def _(rng):
    s = 0.9
    x = 0.8 * band(noise(s, rng), slide(s, 2600, 900, 0.2), 0.6) * swell(s, (0, 0), (0.06, 1), (0.3, 0.5), (1, 0))
    x += 0.7 * grains(s, rng, 34, lambda r: bubble(r, 380, 1500, 0.07), 0.05, 0.85, 1.4)
    return room(x, rng, 0.5, 0.18, 2600)


@sound("bloom", takes=2)
def _(rng):
    s = 0.9

    def leaf(r):
        d = r.uniform(0.015, 0.05)
        return band(noise(d, r), r.uniform(2800, 6500), 1.2) * decay(d, d / 3, 0.003)
    x = 0.5 * grains(s, rng, 60, leaf, 0.0, 0.75, 1.2)
    for at, f in [(0.03, D4), (0.12, FS4), (0.21, A4)]:
        put(x, struck(0.5, [(f, 0.10, 1.0), (f * 3.98, 0.03, 0.35), (f * 9.2, 0.01, 0.15)], rng, 0.004), at, 0.55)
    return room(x, rng, 0.7, 0.2, 3200)


@sound("volt", takes=3)
def _(rng):
    s = 0.5
    gate = (low(noise(s, rng), 55) * 6 > -0.2).astype(float)
    gate = np.convolve(gate, np.ones(60) / 60, mode="same")
    saw = 2 * ((np.cumsum(118 * (1 + 0.06 * low(noise(s, rng), 40))) / SR) % 1.0) - 1
    x = low(high(warm(saw + 0.3 * noise(s, rng), 2.5), 500), 5200) * gate * swell(s, (0, 1), (0.35, 0.7), (1, 0))
    put(x, band(noise(0.05, rng), 2800, 0.6) * decay(0.05, 0.006, 0.0002), 0.0, 1.6)
    return room(x, rng, 0.5, 0.2, 3000)


@sound("stone", takes=2)
def _(rng):
    s = 1.0
    x = 1.1 * low(noise(s, rng, 3.0), 210) * swell(s, (0, 0), (0.05, 1), (0.4, 0.6), (1, 0))

    def rock(r):
        f = r.uniform(170, 620)
        return struck(0.2, [(f, 0.035, 1.0), (f * 1.7, 0.025, 0.7), (f * 2.9, 0.012, 0.5)], r, 0.03) + 0.5 * band(noise(0.2, r), 1500, 0.8) * decay(0.2, 0.006, 0.0004)
    x += 0.9 * grains(s, rng, 9, rock, 0.0, 0.7, 1.3)
    return room(x, rng, 0.7, 0.2, 1300)


@sound("frost", takes=2)
def _(rng):
    s = 0.95
    x = 0.6 * grains(s, rng, 18, shard, 0.0, 0.45, 1.3)
    x += 0.22 * high(noise(s, rng), 4500) * swell(s, (0, 0), (0.12, 1), (1, 0))
    return room(x, rng, 1.0, 0.28, 6000)


@sound("gale", takes=2)
def _(rng):
    s = 1.0
    f = np.interp(time(s), [0, 0.38, s], [280, 1250 * rng.uniform(0.9, 1.1), 330])
    return room(band(noise(s, rng, 1.5), f, 2.2) * swell(s, (0, 0), (0.38, 1), (1, 0)), rng, 0.6, 0.18, 1700)


@sound("alloy", takes=2)
def _(rng):
    x = clang(rng, 1.2, rng.uniform(500, 560), 2.4)
    return room(x, rng, 0.9, 0.22, 3600)


@sound("blight", takes=2)
def _(rng):
    s = 0.95
    x = 0.9 * grains(s, rng, 22, lambda r: bubble(r, 110, 480, 0.12), 0.0, 0.8)
    x += 0.35 * band(noise(s, rng), 2400, 0.7) * swell(s, (0, 0), (0.15, 0.8), (0.5, 0.5), (1, 0))
    return room(x, rng, 0.5, 0.16, 1500)


@sound("brawn", takes=3, rate=SR // 2)
def _(rng):
    s = 0.4
    x = put(silence(s), band(noise(0.16, rng), slide(0.16, 500, 1400, 0.06), 1.5) * swell(0.16, (0, 0), (0.8, 1), (1, 0)), 0.0, 0.5)
    put(x, tone(0.28, slide(0.28, 165, 52, 0.03)) * decay(0.28, 0.06, 0.001), 0.12, 1.3)
    put(x, low(noise(0.2, rng), 900) * decay(0.2, 0.018, 0.0006), 0.12, 0.9)
    return room(carry(x, 1.2), rng, 0.35, 0.16, 1400)


@sound("dawn", takes=2)
def _(rng):
    x = silence(1.2)
    for at, f, g in [(0.0, D5, 0.9), (0.05, 739.99, 0.7), (0.10, A5, 0.7), (0.17, D6, 0.6)]:
        put(x, bell(1.0, f, 0.32, 0.7, 2.0), at, g)
    x += 0.12 * band(noise(1.2, rng), 6000, 1.0) * swell(1.2, (0, 0), (0.2, 1), (1, 0))
    return room(x, rng, 1.4, 0.3, 5000)


@sound("dream", takes=2, rate=SR // 2)
def _(rng):
    s = 1.15
    t = time(s)
    x = np.zeros_like(t)
    for f in (E4, G4, 493.88, 659.26):
        for d in (0.994, 1.006):
            x += tone(s, f * d * (1 + 0.008 * np.sin(2 * np.pi * rng.uniform(3, 5) * t + rng.uniform(0, 6.28))), rng.uniform(0, 6.28))
    return room(x * swell(s, (0, 0), (0.7, 1), (0.85, 0.7), (1, 0)), rng, 1.2, 0.35, 3000)


@sound("shade", takes=2, rate=SR // 2)
def _(rng):
    s = 1.0
    x = low(noise(s, rng, 3.0), slide(s, 240, 1500, 0.5), 1.3) * swell(s, (0, 0), (0.72, 1), (0.8, 0.25), (1, 0))
    x += 0.8 * (tone(s, 55) + tone(s, 58.3)) * swell(s, (0, 0), (0.6, 0.8), (1, 0))
    return room(x, rng, 0.9, 0.24, 1100)


# --- abilities of no element: by what they do ------------------------------------------

@sound("mend", takes=2)
def _(rng):
    """Healing: a warm chord that opens upward."""
    x = silence(1.2)
    for at, f, g in [(0.0, D4, 0.9), (0.07, FS4, 0.8), (0.14, A4, 0.8), (0.22, D5, 0.7)]:
        put(x, bell(1.0, f * rng.uniform(0.998, 1.002), 0.28, 0.5, 2.0), at, g)
    x += 0.10 * band(noise(1.2, rng), 2600, 0.8) * swell(1.2, (0, 0), (0.3, 1), (1, 0))
    return room(x, rng, 1.2, 0.3, 3200)


@sound("boost", takes=2)
def _(rng):
    """Something is made stronger: a quick push upward."""
    s = 0.6
    up = slide(s, 196 * rng.uniform(0.98, 1.02), 392, 0.16)
    x = (tone(s, up) + 0.5 * tone(s, up * 1.5) + 0.3 * tone(s, up * 2.01)) * swell(s, (0, 0), (0.35, 1), (1, 0))
    x += 0.35 * band(noise(s, rng), slide(s, 700, 2600, 0.18), 1.6) * swell(s, (0, 0), (0.4, 1), (1, 0))
    return room(x, rng, 0.6, 0.22, 3000)


@sound("hex", takes=2)
def _(rng):
    """Something is made weaker: two notes that sag apart."""
    s = 0.75
    down = slide(s, 370 * rng.uniform(0.98, 1.02), 233, 0.22)
    x = (tone(s, down) + 0.8 * tone(s, down * 1.0595) + 0.4 * tone(s, down * 0.5)) * swell(s, (0, 0), (0.12, 1), (0.5, 0.6), (1, 0))
    x += 0.22 * band(noise(s, rng), slide(s, 1800, 500, 0.2), 1.4) * swell(s, (0, 0), (0.1, 1), (1, 0))
    return room(x, rng, 0.8, 0.26, 1900)


# --- what happens to shots, squads and wards ------------------------------------------------

@sound("ward", takes=3)
def _(rng):
    s = 0.4
    f = 690 * rng.uniform(0.95, 1.06)
    t = time(s)
    x = np.sin(2 * np.pi * f * t + 2.6 * np.exp(-t / 0.05) * np.sin(2 * np.pi * f * 1.41 * t)) * decay(s, 0.075, 0.001)
    return room(x + 0.3 * band(noise(s, rng), 2600, 1.0) * decay(s, 0.01, 0.0005), rng, 0.4, 0.18, 3500)


@sound("shatter", takes=2)
def _(rng):
    s = 0.8
    x = 0.9 * high(noise(s, rng), 2200) * decay(s, 0.028, 0.0005) + 0.55 * grains(s, rng, 24, shard, 0.0, 0.5, 1.8)
    x += 0.5 * tone(s, slide(s, 170, 70, 0.02)) * decay(s, 0.03, 0.001)
    return room(x, rng, 0.7, 0.2, 5000)


@sound("zing", takes=2)
def _(rng):
    s = 0.4
    t = time(s)
    f = slide(s, 3100 * rng.uniform(0.9, 1.1), 1350, 0.16) * (1 + 0.03 * np.sin(2 * np.pi * 38 * t))
    return room((tone(s, f) + 0.35 * tone(s, f * 1.98)) * decay(s, 0.10, 0.002) + 0.6 * high(noise(s, rng), 2500) * decay(s, 0.004, 0.0002), rng, 0.4, 0.2, 3500)


@sound("shove", takes=2)
def _(rng):
    s = 0.45
    x = carry(tone(s, slide(s, 150, 62, 0.03)) * decay(s, 0.045, 0.001) + 0.8 * low(noise(s, rng), 800) * decay(s, 0.02, 0.001), 1.2)
    scrape = band(noise(s, rng), 1200, 0.7) * np.abs(low(noise(s, rng), 70)) * 3
    return x + 0.5 * scrape * swell(s, (0, 0), (0.2, 1), (1, 0))


@sound("land", takes=2, rate=SR // 2)
def _(rng):
    s = 0.7
    x = 1.1 * tone(s, slide(s, 130, 46, 0.05)) * decay(s, 0.10, 0.002) + 1.1 * low(noise(s, rng), slide(s, 1900, 330, 0.08)) * decay(s, 0.08, 0.002)
    return room(carry(warm(x, 1.8), 1.0), rng, 0.7, 0.24, 1000)


@sound("recall")
def _(rng):
    s = 0.8
    x = band(noise(s, rng), slide(s, 500, 3400, 0.45), 2.2) * swell(s, (0, 0), (0.7, 1), (1, 0)) * 0.7
    return room(x + 0.4 * (tone(s, slide(s, 330, 990, 0.45)) * swell(s, (0, 0), (0.75, 1), (1, 0))), rng, 0.7, 0.24, 3500)


# --- places: long, quiet, never the same twice in a minute ----------------------------------

def drift(seconds, rng, every):
    """A slow wandering between 0 and 1."""
    k = int(seconds / every) + 3
    points = rng.uniform(0, 1, k)
    x = time(seconds) / every
    i = x.astype(int)
    u = 0.5 - 0.5 * np.cos(np.pi * (x - i))
    return points[i] * (1 - u) + points[i + 1] * u


def wind(seconds, rng, base, swing):
    d = drift(seconds, rng, 2.4)
    return low(high(noise(seconds, rng, 3.0), 90), base * (1 + swing * d), 0.8) * (0.35 + 0.65 * d)


def _wide(make, rng):
    """Two ears: made twice, so left and right differ."""
    return np.stack([make(np.random.default_rng(rng.integers(1 << 31))) for _ in range(2)])


@sound("air_map", rate=16000, loops=True)
def _(rng):
    length, over = 20.0, 2.0
    both = _wide(lambda r: wind(length + over, r, 420, 1.6), rng)
    for at, side in [(2.6, 0.75), (8.9, 0.2), (15.4, 0.55)]:
        call = silence(1.6)
        base = rng.uniform(2700, 3600)
        for k in range(rng.integers(3, 6)):
            f = base * rng.uniform(0.9, 1.2)
            d = rng.uniform(0.06, 0.12)
            put(call, tone(d, np.linspace(f, f * rng.uniform(0.8, 1.25), n_of(d))) * swell(d, (0, 0), (0.3, 1), (1, 0)), 0.17 * k, rng.uniform(0.6, 1.0))
        far = room(low(call, 3800), rng, 1.6, 0.5, 2200)
        put(both[0], far, at, 0.05 * side)
        put(both[1], far, at, 0.05 * (1 - side))
    return np.stack([loop(c, length, over) for c in both])


@sound("air_field", rate=SR // 4, loops=True)
def _(rng):
    length, over = 20.0, 2.0
    both = _wide(lambda r: wind(length + over, r, 260, 1.2), rng)
    for at, side in [(1.9, 0.3), (6.8, 0.7), (7.3, 0.62), (13.7, 0.45)]:
        s = 2.4
        far = low(noise(s, rng, 3.0), slide(s, 260, 90, 0.4)) * decay(s, 0.5, 0.04)
        put(both[0], far, at, 0.55 * side)
        put(both[1], far, at, 0.55 * (1 - side))
    return np.stack([loop(c, length, over) for c in both])


@sound("air_menu", takes=2, rate=SR // 4, loops=True)
def _(rng):
    """A held chord that breathes and moves. Two voicings trade places over
    the 24 s. One channel, so it is centred and cannot swing from side to
    side (the two-ear version did, with the wind). Every pitch, every swell and every
    breath fits the loop a whole number of times, so it has no seam. Two
    takes: a different chord each time the menu starts it."""
    length = 24.0
    t = time(length)
    trade = 0.5 + 0.5 * np.cos(2 * np.pi * t / length)
    voicings = [
        (trade, [(D2, 1.0), (A2, 0.8), (D3, 0.6), (F3, 0.34), (A3, 0.3), (E4, 0.12)]),
        (1.0 - trade, [(A2, 1.0), (165.0, 0.7), (A3, 0.5), (261.63, 0.36), (E4, 0.26), (G4, 0.1)]),
    ]
    chord = np.zeros_like(t)
    for envelope, notes in voicings:
        for f, g in notes:
            for k in range(1, 6):
                whole = round(f * k * length) / length
                slow = rng.integers(1, 5) / length
                chord += envelope * g / k ** 1.35 * (0.55 + 0.45 * np.sin(2 * np.pi * slow * t + rng.uniform(0, 6.28))) * np.sin(2 * np.pi * whole * t + rng.uniform(0, 6.28))
    breath = loop(wind(length + 2, rng, 300, 1.0), length, 2.0)
    return chord / np.std(chord) + 0.35 * breath / np.std(breath)


# --- the layers of the places (sound.json "places"): each sounds for a while, then rests --------

def _looping(make, length, rng, over=2.0):
    """A loop of `length` seconds, made for both ears by make(seconds, rng)
    over a little more, which runs into its beginning."""
    both = _wide(lambda r: make(length + over, r), rng)
    return np.stack([loop(c, length, over) for c in both])


def _call(rng):
    """One bird's call: a few notes sliding up or down."""
    s = rng.uniform(0.08, 0.2)
    f0 = rng.uniform(2200.0, 4200.0)
    f1 = f0 * rng.uniform(0.7, 1.4)
    pulse = 0.6 + 0.4 * np.sin(2 * np.pi * rng.uniform(18.0, 30.0) * time(s))
    return tone(s, slide(s, f0, f1, s * 0.6)) * pulse * swell(s, (0, 0), (0.15, 1), (1, 0))


def _birds(seconds, rng):
    x = silence(seconds)
    for _ in range(int(rng.integers(3, 7))):
        at = rng.uniform(0, seconds - 1.2)
        for k in range(int(rng.integers(1, 5))):
            put(x, _call(rng), at + k * rng.uniform(0.16, 0.3), rng.uniform(0.4, 1.0))
    return x


@sound("birds", takes=2, rate=16000, loops=True)
def _(rng):
    return _looping(_birds, 20.0, rng)


def _crickets(seconds, rng):
    x = silence(seconds)
    for _ in range(int(rng.integers(2, 4))):
        s = rng.uniform(1.5, 3.5)
        at = rng.uniform(0, seconds - s)
        pulse = np.clip(np.sin(2 * np.pi * rng.uniform(35.0, 55.0) * time(s)), 0, 1) ** 3
        pitch = rng.uniform(3800.0, 5200.0) * (1 + 0.01 * np.sin(2 * np.pi * 3.0 * time(s)))
        put(x, tone(s, pitch) * pulse * swell(s, (0, 0), (0.1, 1), (0.9, 1), (1, 0)), at, rng.uniform(0.3, 0.6))
    return x


@sound("insects", rate=16000, loops=True)
def _(rng):
    return _looping(_crickets, 20.0, rng)


def _rustle(seconds, rng):
    gusts = drift(seconds, rng, 3.0)
    x = grains(seconds, rng, int(seconds * 9), lambda r: band(noise(0.06, r), r.uniform(2000.0, 5000.0), 1.2) * decay(0.06, 0.02, 0.005), 0.0, 1.0)
    return x * (0.25 + 0.75 * gusts)


@sound("leaves", rate=16000, loops=True)
def _(rng):
    return _looping(_rustle, 20.0, rng)


def _distant_water(seconds, rng):
    base = low(high(noise(seconds, rng, 3.0), 260), 900, 0.8)
    ripple = 0.5 + 0.5 * np.sin(2 * np.pi * rng.integers(1, 4) / seconds * time(seconds))
    return base * (0.3 + 0.7 * drift(seconds, rng, 2.2)) * (0.6 + 0.4 * ripple)


@sound("water_far", rate=SR // 4, loops=True)
def _(rng):
    return _looping(_distant_water, 24.0, rng)


def _far_thunder(seconds, rng):
    x = silence(seconds)
    for at in rng.uniform(0.1 * seconds, 0.6 * seconds, int(rng.integers(1, 3))):
        s = rng.uniform(5.0, 8.0)
        roll = low(noise(s, rng, 6.0), slide(s, 140.0, 60.0, 2.0)) * swell(s, (0, 0), (0.04, 1), (0.2, 0.6), (1, 0))
        put(x, roll, at, rng.uniform(0.7, 1.0))
    return x


@sound("thunder_far", rate=SR // 4, loops=True)
def _(rng):
    return _looping(_far_thunder, 24.0, rng)


def _guns(seconds, rng):
    x = silence(seconds)
    for _ in range(int(rng.integers(3, 6))):
        s = rng.uniform(1.2, 2.2)
        boom = low(noise(s, rng, 4.0), slide(s, 180.0, 70.0, 0.25)) * decay(s, 0.45, 0.01)
        put(x, boom, rng.uniform(0, seconds - 2), rng.uniform(0.5, 1.0))
    return x


@sound("guns_far", rate=SR // 4, loops=True)
def _(rng):
    return _looping(_guns, 20.0, rng)


def _caw(rng):
    s = rng.uniform(0.35, 0.55)
    t = time(s)
    f = slide(s, 620.0, 430.0, 0.15) * (1 + 0.25 * np.sin(2 * np.pi * rng.uniform(30.0, 45.0) * t))
    return (tone(s, f) + 0.5 * band(noise(s, rng), 900.0, 2.0)) * swell(s, (0, 0), (0.1, 1), (0.6, 0.7), (1, 0))


def _crows(seconds, rng):
    x = silence(seconds)
    for _ in range(int(rng.integers(2, 4))):
        at = rng.uniform(0, seconds - 1.0)
        for k in range(int(rng.integers(1, 4))):
            put(x, _caw(rng), at + k * rng.uniform(0.5, 0.7), rng.uniform(0.5, 1.0))
    return x


@sound("crows", rate=16000, loops=True)
def _(rng):
    return _looping(_crows, 20.0, rng)


# --- making them ---------------------------------------------------------------------------

def finish(x, spec):
    sides = x if x.ndim == 2 else x[None]
    if spec["loops"]:
        sides = np.stack([c - np.mean(c) for c in sides])
    else:
        sides = np.stack([ends(trim(c)) for c in sides])
    # One gain for both ears.
    mid = np.mean(sides, axis=0)
    lifted = level(mid)
    if len(sides) == 1:
        return lifted[None]
    gain = 10 ** ((loudness(lifted) - loudness(mid)) / 20)
    out = sides * gain
    return out * min(1.0, 0.89 / np.max(np.abs(out)))


def resample(x, rate):
    if rate == SR:
        return x
    n = int(round(x.shape[1] * rate / SR))
    f = np.fft.rfft(x, axis=1)[:, : n // 2 + 1]
    return np.fft.irfft(f, n, axis=1) * n / x.shape[1]


def make(job):
    name, take = job
    spec = BANK[name]
    seed = sum(ord(c) * 31 ** i for i, c in enumerate(name)) % (1 << 31) + 1000 * take
    rng = np.random.default_rng(seed)
    x = resample(finish(spec["make"](rng), spec), spec["rate"])
    file = OUT / (f"{name}.wav" if spec["takes"] == 1 else f"{name}_{take + 1}.wav")
    dither = rng.uniform(-0.5, 0.5, x.shape) + rng.uniform(-0.5, 0.5, x.shape)
    pcm = np.clip(np.round(x * 32767 + dither), -32768, 32767).astype("<i2")
    with wave.open(str(file), "wb") as w:
        w.setnchannels(len(x))
        w.setsampwidth(2)
        w.setframerate(spec["rate"])
        w.writeframes(pcm.T.tobytes())
    return file


def read(file):
    with wave.open(str(file), "rb") as w:
        x = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, w.getnchannels()).T / 32768.0
        return x, w.getframerate()


def measure(file):
    """What can be told of a sound without hearing it."""
    x, rate = read(file)
    mid = np.mean(x, axis=0)
    at_sr = resample(x, SR) if rate == SR else np.stack([np.interp(np.arange(int(x.shape[1] * SR / rate)) * rate / SR, np.arange(x.shape[1]), c) for c in x])
    spec = np.abs(np.fft.rfft(mid)) ** 2
    f = np.fft.rfftfreq(len(mid), 1 / rate)
    name = file.stem.rsplit("_", 1)[0] if file.stem.rsplit("_", 1)[-1].isdigit() else file.stem
    loops = BANK.get(name, {}).get("loops", False)
    peak = 20 * np.log10(np.max(np.abs(x)) + 1e-9)
    faults = []
    small = small_speaker(np.mean(at_sr, axis=0))
    if small > 11.0 and not loops:
        faults.append("lost on a small speaker")
    if peak > -0.8:
        faults.append("clips")
    if abs(np.mean(mid)) > 0.002:
        faults.append("offset")
    if loops:
        step = np.max(np.abs(x[:, 0] - x[:, -1]))
        if step > 4 * np.mean(np.abs(np.diff(x, axis=1))) + 0.01:
            faults.append("seam")
    elif max(np.max(np.abs(x[:, 0])), np.max(np.abs(x[:, -1]))) > 0.01:
        faults.append("click")
    return {"name": file.stem, "seconds": x.shape[1] / rate, "peak": peak, "loud": loudness(np.mean(at_sr, axis=0)),
            "small": small, "centre": float(np.sum(f * spec) / np.sum(spec)), "kb": file.stat().st_size / 1024, "faults": faults}


def sheet(files, path):
    """Every sound's spectrogram (0 to 10 kHz, up to 1.6 s), its wave under it."""
    from PIL import Image, ImageDraw
    w, h, cols = 230, 150, 8
    rows = -(-len(files) // cols)
    img = Image.new("RGB", (cols * w, rows * h), (14, 18, 24))
    d = ImageDraw.Draw(img)
    for i, file in enumerate(files):
        x, rate = read(file)
        mid = np.mean(x, axis=0)[: int(1.6 * rate)]
        hop, win = max(int(1.6 * rate) // (w - 10), 1), 1024
        padded = np.concatenate([np.zeros(win // 2), mid, np.zeros(win)])
        frames = np.stack([padded[k:k + win] * np.hanning(win) for k in range(0, len(mid), hop)])
        s = 20 * np.log10(np.abs(np.fft.rfft(frames, axis=1)) + 1e-6)
        s = s[:, : int(10000 / (rate / 2) * (win // 2))] if rate > 20000 else s
        ys = (np.linspace(0, 1, 96) ** 2 * (s.shape[1] - 1)).astype(int)
        pic = np.clip((s[:, ys].T[::-1] + 50) / 80, 0, 1)
        col = np.stack([255 * pic ** 0.7, 200 * pic ** 1.4, 90 * pic ** 2.5 + 30 * pic], axis=2).astype(np.uint8)
        ox, oy = (i % cols) * w + 5, (i // cols) * h + 16
        img.paste(Image.fromarray(col), (ox, oy))
        for k in range(min(len(mid) // hop, w - 10)):
            a = np.max(np.abs(mid[k * hop:(k + 1) * hop])) * 16
            d.line([(ox + k, oy + 114 - a), (ox + k, oy + 114 + a)], fill=(120, 170, 220))
        d.text((ox, oy - 13), f"{file.stem}  {x.shape[1] / rate:.2f}s", fill=(230, 230, 220))
    img.save(path)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("names", nargs="*", help="only these (default: all)")
    ap.add_argument("--sheet", help="draw the spectrograms here")
    ap.add_argument("--check", action="store_true", help="measure only")
    a = ap.parse_args()
    unknown = [n for n in a.names if n not in BANK]
    if unknown:
        sys.exit(f"no such sound: {', '.join(unknown)}; there are {', '.join(BANK)}")
    jobs = [(n, k) for n, s in BANK.items() if not a.names or n in a.names for k in range(s["takes"])]
    OUT.mkdir(parents=True, exist_ok=True)
    with Pool(8) as pool:
        files = [OUT / (f"{n}.wav" if BANK[n]["takes"] == 1 else f"{n}_{k + 1}.wav") for n, k in jobs] if a.check else pool.map(make, jobs, 1)
        rows = pool.map(measure, files, 1)
    print(f"{'sound':<14}{'s':>6}{'peak':>7}{'LUFS':>7}{'small':>7}{'centre':>8}{'KB':>7}")
    for r in rows:
        print(f"{r['name']:<14}{r['seconds']:>6.2f}{r['peak']:>7.1f}{r['loud']:>7.1f}{-r['small']:>7.1f}{r['centre']:>8.0f}{r['kb']:>7.0f}  {' '.join(r['faults'])}")
    print(f"{len(rows)} files, {sum(r['kb'] for r in rows) / 1024:.1f} MB, {sum(bool(r['faults']) for r in rows)} with faults")
    if a.sheet:
        sheet(files, a.sheet)
    return 1 if any(r["faults"] for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
