"""hx music create --score: long, multi-section pieces from one prompt.

A local 35B model cannot write two thousand notes as one JSON reply, and it miscounts beats. So the work is split:

  1. form: the model plans instruments, motifs, sections (bars, tempo, one chord entry per bar, what each part
     does), an optional background loop, and the notes for the listener;
  2. writing: one call per section (the loop first). Parts are bar strings ("E4:1 G4:.5 r:.5") or patterns
     (arpeggio, chords, bass, drone, drum hits) that this module expands over the section's chords;
  3. this module does the counting: bars are cut or padded to the barline, fades become CC 11, the filter CC 74.

Output: the whole piece, one MIDI per section, the loop, NOTES.md, and every model reply under stages/.
"""

from __future__ import annotations

import json
import math
import re
from pathlib import Path

from hx import music
from hx.music import MusicError, parse_pitch

DRUMS = {"kick": 36, "snare": 38, "rim": 37, "clap": 39, "closed_hat": 42, "pedal_hat": 44, "open_hat": 46,
         "low_tom": 45, "mid_tom": 47, "high_tom": 50, "crash": 49, "ride": 51, "splash": 55, "shaker": 70,
         "tambourine": 54}
QUALITIES = {"": (0, 4, 7), "maj": (0, 4, 7), "m": (0, 3, 7), "min": (0, 3, 7), "5": (0, 7), "6": (0, 4, 7, 9),
             "m6": (0, 3, 7, 9), "7": (0, 4, 7, 10), "maj7": (0, 4, 7, 11), "m7": (0, 3, 7, 10),
             "mmaj7": (0, 3, 7, 11), "9": (0, 4, 10, 14), "maj9": (0, 4, 11, 14), "m9": (0, 3, 10, 14),
             "add9": (0, 4, 7, 14), "madd9": (0, 3, 7, 14), "sus2": (0, 2, 7), "sus4": (0, 5, 7), "sus": (0, 5, 7),
             "7sus4": (0, 5, 7, 10), "dim": (0, 3, 6), "dim7": (0, 3, 6, 9), "m7b5": (0, 3, 6, 10),
             "aug": (0, 4, 8), "+": (0, 4, 8), "7b9": (0, 4, 10, 13), "7#9": (0, 4, 10, 15), "7b5": (0, 4, 6, 10),
             "7#5": (0, 4, 8, 10), "maj7#11": (0, 4, 11, 18), "maj7#5": (0, 4, 8, 11), "11": (0, 5, 10, 14),
             "m11": (0, 3, 10, 17), "13": (0, 4, 10, 21)}

GM = ("0 piano, 4 electric piano, 8 celesta, 9 glockenspiel, 11 vibraphone, 12 marimba, 14 tubular bells, 19 church "
      "organ, 24 nylon guitar, 25 steel guitar, 29 overdriven guitar, 30 distortion guitar, 32 acoustic bass, 33 "
      "finger bass, 36 slap bass, 38 synth bass, 39 hard synth bass, 40 violin, 41 viola, 42 cello, 43 contrabass, "
      "44 tremolo strings, 45 pizzicato strings, 46 harp, 47 timpani, 48 string ensemble, 49 slow strings, 50 synth "
      "strings, 52 choir, 55 orchestra hit, 56 trumpet, 57 trombone, 58 tuba, 60 french horn, 61 brass section, 62 "
      "synth brass, 68 oboe, 69 english horn, 70 bassoon, 71 clarinet, 73 flute, 74 recorder, 75 pan flute, 79 "
      "ocarina, 80 square lead, 81 saw lead, 87 bass and lead, 88 new age pad, 89 warm pad, 92 bowed pad, 95 sweep "
      "pad, 104 sitar, 105 banjo, 107 koto, 110 fiddle, 116 taiko, 117 melodic tom, 118 synth drum")

NOTATION = """Notation. Pitch names with octave, C4 = middle C. A bar string is tokens "pitch:beats" played one after
another; "r:1" is a rest, "D4+F#4+A4:2" is a chord, "~:1" at the start of a bar ties the previous note over the barline.
The beats in every bar string must add up to the beats per bar."""

FORM_SYSTEM = f"""You are a composer and orchestrator planning an instrumental piece. You plan it here; you write the
notes later, section by section. Reply with one JSON object only, no prose around it:
{{"title": str, "concept": "how the whole piece tells its story, 3-6 sentences",
 "key_root": str, "key_mode": "major"|"minor", "beats_per_bar": int, "target_seconds": [min, max],
 "tracks": [{{"name": str, "gm": int or "drums", "role": "what it does, and its playable register"}}],
 "motifs": [{{"name": str, "bars": [bar strings], "use": "where it returns and how it changes"}}],
 "sections": [{{"name": str, "bars": int, "bpm": number, "bpm_end": number, "story": str, "inspiration": str,
   "chords": ["one entry per bar; two chords in a bar are separated by a space"],
   "parts": {{"track name": "what this track plays here: motif, figure, register, loudness, entry bar"}}}}],
 "loop": null or {{same fields as a section}}}}
{NOTATION}
Chord names: root, quality, optional bass: C, Am7, Fmaj7, Gsus4, Bdim, Caug, Dm7b5, G7b9, C/E.
General MIDI numbers for "gm": {GM}.
Craft:
- 8 to 15 tracks including at most one drum track. Instruments enter and leave; not everything plays all the time.
- One or two memorable motifs of 2 to 8 bars, with rhythmic variety and a clear contour. Develop them: new
  instrument, register, harmony, fragment, inversion, changed notes.
- Sections differ in density, register, rhythm and harmony. Say who has the foreground in each.
- Length: seconds = bars * beats_per_bar * 60 / bpm, summed over the sections (the loop is extra). Work it out.
- If the piece must grow out of or fade into background music, plan "loop": quiet, sparse, seamless, 8 to 16 bars, at the
  tempo of the first and last sections, sharing their key and instruments.
- A named composer or game is a source of style (harmony, orchestration, texture). Never quote its melodies."""

SECTION_SYSTEM = f"""You are a composer writing one section of a planned piece. Reply with one JSON object only:
{{"parts": [part, ...]}}. {NOTATION}
Each part names a track from the plan and uses exactly one of these forms:
 written line:  {{"track": str, "bars": ["F4:1.5 G4:.5 A4:1", "~:1 r:2", ...]}}  one string per bar, "" = silent bar
 arpeggio:      {{"track": str, "pattern": "arp", "octave": 3, "degrees": [1,3,5,8,5,3], "step": 0.5, "ring": 1.5}}
 chords:        {{"track": str, "pattern": "chords", "octave": 4, "rhythm": [0, 1.5, 2.5], "length": 0.4}}
 held chords:   {{"track": str, "pattern": "sustain", "octave": 3}}
 bass notes:    {{"track": str, "pattern": "bass", "octave": 2, "rhythm": [0, 2], "length": 1.5}}
 repeated note: {{"track": str, "pattern": "drone", "pitch": "A3", "rhythm": [0, 1, 2], "length": 0.25}}
 drums:         {{"track": str, "hits": {{"kick": [0, 2], "snare": [1, 3], "closed_hat": [0.5, 1.5, 2.5]}}}}
Drum names: {", ".join(DRUMS)}.
Every part may add: "from_bar" and "to_bar" (1-based, inclusive; bars[0] is from_bar), "velocity" 0..1, "volume": [start, end]
0..1 for a fade, "filter": [start, end] 0..1 for a synth filter sweep.
Patterns follow the section's chords by themselves; "degrees" are chord tones (1 root, 3 third, 5 fifth, 7 seventh, 8 root
above, 10 third above). A list of bars shorter than its range repeats, which suits ostinatos.
A track may appear in several parts with different bar ranges.
Craft:
- Write the foreground melody, countermelodies and fills as written lines, bar by bar, based on the motifs. Patterns are
  for accompaniment.
- Give every track in this section's plan its part. Follow the story, the entries and the loudness given there.
- Melody notes on strong beats fit the chord unless the story asks for dissonance.
- Balance: foreground velocity 0.7 to 0.9, accompaniment 0.35 to 0.6. Leave room: lines breathe."""


# ---------------------------------------------------------------- harmony and bars

def parse_chord(name: str) -> tuple[list[int], int]:
    """'Am7/G' -> ([pitch classes as offsets from 0, root first], bass pitch class)."""
    m = re.fullmatch(r"([A-G][#b]?)([^/]*)(?:/([A-G][#b]?))?", str(name).strip())
    if not m:
        raise MusicError(f"bad chord {name!r}")
    q = (m.group(2).strip().replace("(", "").replace(")", "").replace("♭", "b").replace("♯", "#")
         .replace("M7", "maj7").replace("M9", "maj9").replace("°", "dim").replace("-", "m"))
    if q not in QUALITIES:
        q = next((k for k in sorted(QUALITIES, key=len, reverse=True) if k and q.startswith(k)), None)
        if q is None:
            raise MusicError(f"unknown chord quality in {name!r}")
    root = parse_pitch(m.group(1) + "4") % 12
    return [root + i for i in QUALITIES[q]], (parse_pitch(m.group(3) + "4") % 12 if m.group(3) else root)


def bar_chords(entry: str) -> list[tuple[list[int], int]]:
    """One plan entry -> its chords. Names ("Dm7 G7"), words ("D minor: ...") and spelled notes ("D3+F3+A3:2") all work."""
    entry = str(entry).strip()
    words = re.match(r"([A-G][#b]?)\s+(major|minor|suspended|diminished|augmented)", entry)
    if words:
        short = {"major": "", "minor": "m", "suspended": "sus4", "diminished": "dim", "augmented": "aug"}[words.group(2)]
        return [parse_chord(words.group(1) + short)]
    out = []
    for tok in re.split(r"[\s|]+", entry):
        if tok.lower() in ("", "r", "r:1", "r:2", "r:4", "n.c.", "nc", "-", "~"):
            continue
        if "+" in tok and re.match(r"[A-G][#b]?-?\d\+", tok):
            notes = [parse_pitch(x) for x in tok.split(":")[0].split("+")]
            root = min(notes) % 12
            out.append((sorted({root + (n - root) % 12 for n in notes}), root))
        else:
            out.append(parse_chord(tok))
    return out


def chord_spans(chords: list[str], bars: int, bpb: int) -> list[tuple[float, float, list[int], int]]:
    """(start, length, tones, bass) over the section; a short chord list repeats."""
    if not chords:
        raise MusicError("a section needs chords")
    spans: list = []
    for b in range(bars):
        found = bar_chords(chords[b % len(chords)]) or ([spans[-1][2:]] if spans else [])      # a rest keeps the harmony
        if not found:
            raise MusicError(f"bar {b + 1} has no chord")
        for i, chord in enumerate(found):
            spans.append((b * bpb + i * bpb / len(found), bpb / len(found), *chord))
    return spans


def degree_pitch(tones: list[int], octave: int, degree: int) -> int:
    """Chord tone for a scale-style degree: 1 3 5 7 are the chord's tones in order, 8 10 12 an octave up."""
    octs, d = divmod(int(degree) - 1, 7)
    idx = min({0: 0, 1: 0, 2: 1, 3: 1, 4: 2, 5: 2, 6: 3}[d], len(tones) - 1)
    return tones[idx] + 12 * (octs + octave + 1)


def parse_bars(bars: list[str], count: int, bpb: int, vel: float, warn) -> list[dict]:
    """Bar strings -> notes from beat 0. Each bar is cut or padded to the barline; a short list repeats."""
    notes: list[dict] = []
    last: list[dict] = []
    if not bars:
        return notes
    for b in range(count):
        t = 0.0
        for tok in re.split(r"[\s|]+", str(bars[b % len(bars)] or "").strip()):
            if not tok:
                continue
            name, _, dur = tok.partition(":")
            try:
                length = float(dur or 1)
                pitches = [] if name.lower() in ("r", "rest", "~", "-") else [parse_pitch(p) for p in name.split("+")]
            except (ValueError, MusicError):
                warn(f"bar {b + 1}: skipped {tok!r}")
                continue
            if length <= 0:
                continue
            if t >= bpb - 1e-6:
                warn(f"bar {b + 1}: too many beats, cut at the barline")
                break
            length = min(length, bpb - t)
            if name in ("~", "-"):
                for n in last:
                    n["length"] += length
            else:
                last = [{"pitch": min(127, max(0, p)), "start": b * bpb + t, "length": length, "velocity": vel}
                        for p in pitches]
                notes += last
            t += length
        if 0 < t < bpb - 0.01:
            warn(f"bar {b + 1}: {t:g} of {bpb} beats, padded with a rest")
    return notes


# ---------------------------------------------------------------- a part -> notes and controllers

def _num(v, default: float, lo: float, hi: float) -> float:
    try:
        return min(hi, max(lo, float(v)))
    except (TypeError, ValueError):
        return default


def _beats(v, default, bpb) -> list[float]:
    out = [float(x) for x in v if isinstance(x, (int, float)) and 0 <= x < bpb] if isinstance(v, list) else []
    return sorted(set(out)) or default


def render_part(part: dict, section: dict, bpb: int, warn) -> dict:
    bars = section["bars"]
    a = int(_num(part.get("from_bar"), 1, 1, bars))
    z = int(_num(part.get("to_bar"), bars, a, bars))
    t0, t1, count = (a - 1) * bpb, z * bpb, z - a + 1
    vel = _num(part.get("velocity"), 0.6, 0.05, 1)
    octave = int(_num(part.get("octave"), 3, 0, 7))
    spans = [s for s in chord_spans(section["chords"], bars, bpb) if t0 <= s[0] < t1]
    pattern, notes = part.get("pattern"), []

    def add(pitch, start, length, v=vel):
        if start < t1 - 1e-6:
            notes.append({"pitch": min(127, max(0, int(pitch))), "start": start,
                          "length": max(0.05, min(length, t1 - start)), "velocity": v})

    def chord_at(beat):
        return next(s for s in reversed(spans) if s[0] <= beat + 1e-6)

    if isinstance(part.get("bars"), list):
        lines = part["bars"]
        # Models often list the whole section and also give from_bar; the leading bars must not be counted twice.
        if a > 1 and len(lines) >= z and (len(lines) == bars or not any(str(x or "").strip() for x in lines[:a - 1])):
            lines = lines[a - 1:z]
        notes = parse_bars(lines, count, bpb, vel, warn)
        for n in notes:
            n["start"] += t0
            if (n["start"] % bpb) == 0:
                n["velocity"] = min(1.0, n["velocity"] + 0.05)
    elif isinstance(part.get("hits"), dict):
        for name, beats in part["hits"].items():
            key = DRUMS.get(str(name).lower())
            if key is None:
                warn(f"unknown drum {name!r}")
                continue
            for b in range(count):
                for x in _beats(beats, [], bpb):
                    add(key, t0 + b * bpb + x, 0.2, vel if x % 1 == 0 else vel * 0.85)
    elif pattern == "arp":
        degrees = [int(_num(d, 1, 1, 22)) for d in part.get("degrees") or [1, 3, 5, 8]]
        step, i = _num(part.get("step"), 0.5, 0.125, 4), 0
        ring = _num(part.get("ring"), step, 0.1, 8)
        for k in range(int(round((t1 - t0) / step))):
            beat = t0 + k * step
            start, _, tones, _ = chord_at(beat)
            i = 0 if abs(beat - start) < 1e-6 else i + 1
            add(degree_pitch(tones, octave, degrees[i % len(degrees)]), beat, ring, vel if beat % 1 == 0 else vel * 0.88)
    elif pattern == "sustain":
        for start, length, tones, _ in spans:
            for t in tones:
                add((t % 12) + 12 * (octave + 1), start, length * 0.98)
    elif pattern in ("chords", "bass", "drone"):
        rhythm, length = _beats(part.get("rhythm"), [0.0], bpb), _num(part.get("length"), 0.9, 0.05, bpb)
        for b in range(count):
            for x in rhythm:
                beat = t0 + b * bpb + x
                _, _, tones, bass = chord_at(beat)
                pitches = ([parse_pitch(part.get("pitch") or "C3")] if pattern == "drone" else
                           [bass + 12 * (octave + 1)] if pattern == "bass" else
                           [(t % 12) + 12 * (octave + 1) for t in tones])
                for p in pitches:
                    add(p, beat, length, vel if x == 0 else vel * 0.9)
    else:
        raise MusicError(f"part for {part.get('track')!r} has no bars, hits or known pattern")

    lanes = {}
    for key, ctl in (("volume", 11), ("filter", 74)):
        v = part.get(key)
        if isinstance(v, (int, float)):
            v = [v, v]
        if isinstance(v, list) and len(v) >= 2:
            lo, hi = _num(v[0], 1, 0, 1), _num(v[-1], 1, 0, 1)
            steps = max(1, int((t1 - t0) * 2)) if lo != hi else 1
            lanes[ctl] = [{"beat": t0 + (t1 - t0) * i / steps, "value": round(127 * (lo + (hi - lo) * i / steps))}
                          for i in range(steps)]
    if 11 not in lanes:
        lanes[11] = [{"beat": float(t0), "value": 110}]
    return {"notes": notes, "lanes": lanes}


def clean_overlaps(notes: list[dict]) -> list[dict]:
    """One note per pitch at a time: merge doubles, and end a note where the same pitch restarts."""
    out: dict[int, list[dict]] = {}
    for n in sorted(notes, key=lambda n: (n["pitch"], n["start"], -n["velocity"])):
        row = out.setdefault(n["pitch"], [])
        if row and abs(row[-1]["start"] - n["start"]) < 1e-6:
            row[-1]["length"] = max(row[-1]["length"], n["length"])
            continue
        if row:
            row[-1]["length"] = min(row[-1]["length"], n["start"] - row[-1]["start"])
        row.append(dict(n))
    return sorted((n for row in out.values() for n in row), key=lambda n: (n["start"], n["pitch"]))


# ---------------------------------------------------------------- form and section checks

def section_seconds(sec: dict, bpb: int) -> float:
    a, b, beats = sec["bpm"], sec["bpm_end"], sec["bars"] * bpb
    return beats * 60 / a if abs(a - b) < 0.01 else beats * 60 * math.log(b / a) / (b - a)


def check_form(raw: dict, channels: bool = True) -> dict:
    if not isinstance(raw, dict) or not raw.get("sections") or not raw.get("tracks"):
        raise MusicError("the form needs tracks and sections")
    form = dict(raw)
    form["beats_per_bar"] = int(_num(raw.get("beats_per_bar"), 4, 2, 12))
    form["key_mode"] = "minor" if str(raw.get("key_mode", "major")).lower().startswith("min") else "major"
    tracks, pitched = [], 0
    for t in raw["tracks"]:
        drums = str(t.get("gm")).lower().startswith("drum")
        if drums and any(x["channel"] == 9 for x in tracks):
            raise MusicError("only one track may have gm = \"drums\"")
        if not drums:
            pitched += 1
        if channels and pitched > 15:
            raise MusicError("at most 15 pitched tracks")
        channel = 9 if drums else (pitched - 1 if pitched <= 9 else pitched)
        tracks.append({"name": str(t["name"]), "gm": "drums" if drums else int(_num(t.get("gm"), 0, 0, 127)),
                       "role": str(t.get("role", "")), "channel": channel})
    form["tracks"] = tracks
    sections = [*raw["sections"], *([raw["loop"]] if isinstance(raw.get("loop"), dict) else [])]
    for s in sections:
        s["name"] = str(s.get("name") or "section")
        s["bars"] = int(_num(s.get("bars"), 8, 1, 64))
        s["bpm"] = _num(s.get("bpm"), 120, 30, 240)
        s["bpm_end"] = _num(s.get("bpm_end"), s["bpm"], 30, 240)
        s["parts"] = s["parts"] if isinstance(s.get("parts"), dict) else {}
        chord_spans(s.get("chords") or [], s["bars"], form["beats_per_bar"])
    form["loop"] = raw["loop"] if isinstance(raw.get("loop"), dict) else None
    form["seconds"] = round(sum(section_seconds(s, form["beats_per_bar"]) for s in form["sections"]), 1)
    want = raw.get("target_seconds")
    if isinstance(want, list) and len(want) == 2 and not (0.95 * want[0] <= form["seconds"] <= 1.05 * want[1]):
        per = ", ".join(f"{s['name']} {section_seconds(s, form['beats_per_bar']):.0f}s" for s in form["sections"])
        raise MusicError(f"the sections last {form['seconds']:.0f} s in total ({per}) but target_seconds is {want}; "
                         "change the number of bars")
    return form


def build_section(raw: dict, sec: dict, form: dict) -> dict:
    """Model reply -> {'tracks': {name: {'notes', 'lanes'}}, 'warnings': [...]}; raises when too little is usable."""
    by_name = {t["name"].lower(): t["name"] for t in form["tracks"]}
    warnings: list[str] = []
    tracks: dict[str, dict] = {}
    parts = raw.get("parts") if isinstance(raw, dict) else None
    if not isinstance(parts, list) or not parts:
        raise MusicError('the reply needs {"parts": [...]}')
    for part in parts:
        name = by_name.get(str(part.get("track", "")).lower()) if isinstance(part, dict) else None
        if not name:
            warnings.append(f"unknown track {part.get('track') if isinstance(part, dict) else part!r}")
            continue
        try:
            got = render_part(part, sec, form["beats_per_bar"], lambda w, n=name: warnings.append(f"{n}: {w}"))
        except (MusicError, TypeError, ValueError, StopIteration) as e:
            warnings.append(f"{name}: {e}")
            continue
        t = tracks.setdefault(name, {"notes": [], "lanes": {}})
        t["notes"] += got["notes"]
        for ctl, pts in got["lanes"].items():
            t["lanes"].setdefault(ctl, []).extend(pts)
    for t in tracks.values():
        t["notes"] = clean_overlaps(t["notes"])
    tracks = {k: t for k, t in tracks.items() if t["notes"]}
    missing = [n for n in sec["parts"] if by_name.get(n.lower()) and by_name[n.lower()] not in tracks]
    if missing:
        warnings.append(f"planned but silent: {', '.join(missing)}")
    if not tracks or len(missing) > max(1, len(sec["parts"]) // 3):
        raise MusicError("too many parts missing or unusable: " + "; ".join(warnings)[:800])
    return {"tracks": tracks, "warnings": warnings}


def share_channels(form: dict, active: list[set], tracks: dict) -> None:
    """MIDI has 15 pitched channels. Keep one per track while they last, else share between tracks never heard together."""
    pitched = [t["name"] for t in form["tracks"] if t["gm"] != "drums" and any(t["name"] in a for a in active)]
    if len(pitched) <= 15:
        for i, name in enumerate(pitched):
            tracks[name]["channel"] = i if i < 9 else i + 1
        return
    groups: list[set] = []
    for name in pitched:
        where = {i for i, a in enumerate(active) if name in a}
        slot = None if len(groups) < 9 else next((i for i, g in enumerate(groups) if not g & where), None)
        if slot is None:
            slot = len(groups)
            groups.append(set())
        groups[slot] |= where
        if slot > 14:
            raise MusicError("more than 15 instruments play in the same section")
        tracks[name]["channel"] = slot if slot < 9 else slot + 1


def assemble(title: str, form: dict, sections: list[tuple[dict, dict]], settings: dict) -> dict:
    """Consecutive (plan, built) sections -> one hx music piece."""
    bpb, at = form["beats_per_bar"], 0.0
    tracks = {t["name"]: {"name": t["name"], "instrument_hint": "drums" if t["gm"] == "drums" else gm_name(t["gm"]), "channel": t["channel"],
                          **({} if t["gm"] == "drums" else {"program": t["gm"]}), "notes": [], "cc_lanes": []}
              for t in form["tracks"]}
    share_channels(form, [set(built["tracks"]) for _, built in sections], tracks)
    lanes: dict[tuple[str, int], list[dict]] = {}
    tempo, markers = [], []
    for sec, built in sections:
        beats = sec["bars"] * bpb
        markers.append({"beat": at, "text": sec["name"]})
        steps = sec["bars"] if sec["bpm"] != sec["bpm_end"] else 1
        tempo += [{"beat": at + p["beat"], "bpm": p["bpm"]} for p in sec["tempo_points"]] if sec.get("tempo_points") else [{"beat": at + beats * i / steps,
                   "bpm": round(sec["bpm"] + (sec["bpm_end"] - sec["bpm"]) * i / steps, 2)} for i in range(steps)]
        for name, got in built["tracks"].items():
            if "program" in tracks[name]:
                tracks[name].setdefault("program_beats", []).append(at)
            tracks[name]["notes"] += [{**n, "start": n["start"] + at} for n in got["notes"]]
            for ctl, pts in got["lanes"].items():
                lanes.setdefault((name, ctl), []).extend({"beat": p["beat"] + at, "value": p["value"]} for p in pts)
        at += beats
    for (name, ctl), pts in lanes.items():
        tracks[name]["cc_lanes"].append({"controller": ctl, "points": sorted(pts, key=lambda p: p["beat"])})
    s = {**settings, "tempo_bpm": tempo[0]["bpm"], "beats_per_bar": bpb, "key_root": str(form.get("key_root", "C")),
         "key_mode": form["key_mode"], "bars": at / bpb, "max_tracks": 16, "accent_every": 0}
    return {"title": title, "settings": s, "tracks": [t for t in tracks.values() if t["notes"]], "tempo_map": tempo,
            "markers": markers}


# ---------------------------------------------------------------- a reference file as text

def load_reference(path: Path) -> dict:
    """A Nota project (folder or project.json) or a .mid, as [{name, notes}]."""
    path = Path(path)
    if path.is_dir():
        path = path / "project.json"
    if not path.is_file():
        raise MusicError(f"no reference file {path}")
    if path.suffix.lower() in (".mid", ".midi"):
        piece = music.read_midi(path.read_bytes())
        return {"name": path.name, "bpm": piece["settings"]["tempo_bpm"], "bpb": piece["settings"]["beats_per_bar"],
                "tracks": [{"name": t["name"], "notes": t["notes"]} for t in piece["tracks"]]}
    d = json.loads(path.read_text(encoding="utf-8"))
    tracks = []
    for i, t in enumerate(d.get("tracks", [])):
        notes = [{**n, "start": n["start"] + c.get("startBeat", 0)} for c in t.get("midiClips", []) for n in c["notes"]]
        if notes:
            preset = ((t.get("instrument") or {}).get("preset") or {}).get("name")
            tracks.append({"name": t.get("name") or preset or f"track {i}", "notes": notes})
    tr = d.get("transport", {})
    return {"name": path.parent.name, "bpm": tr.get("bpm", 120), "bpb": tr.get("timeSigNumerator", 4), "tracks": tracks}


def gm_name(program: int) -> str:
    """The listed General MIDI name at or below this number ("60" -> "french horn")."""
    table = {int(x.split(" ", 1)[0]): x.split(" ", 1)[1] for x in GM.split(", ")}
    return table[max(k for k in table if k <= int(program))]


def describe_reference(ref: dict, max_bars: int = 16, last: bool = False) -> str:
    """The first bars where each track plays, as onset lists; the model reads these far better than raw JSON."""
    names = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    out = [f"Reference \"{ref['name']}\": {ref['bpm']:g} BPM, {ref['bpb']} beats per bar. Each bar lists beat=pitch:length."]
    for t in ref["tracks"]:
        bars: dict[int, list[str]] = {}
        for n in sorted(t["notes"], key=lambda n: (n["start"], n["pitch"])):
            p = int(n["pitch"])
            bars.setdefault(int(n["start"] // ref["bpb"]), []).append(
                f"{n['start'] % ref['bpb']:g}={names[p % 12]}{p // 12 - 1}:{n['length']:g}")
        rows, prev = [], None
        for b in (sorted(bars)[-max_bars:] if last else sorted(bars)[:max_bars]):
            text = " ".join(bars[b][:24])
            rows.append(f"  bar {b + 1}: " + ("same" if text == prev else text))
            prev = text
        out += [f"Track \"{t['name']}\" ({len(t['notes'])} notes):", *rows]
    return "\n".join(out)


# ---------------------------------------------------------------- the run

def write_files(directory: Path, form: dict, order: list, built: dict, settings: dict, prompt: str) -> dict:
    """The joined piece, one MIDI per section, the loop, form.json and NOTES.md."""
    title = str(form.get("title") or directory.name)
    piece = assemble(title, form, [(s, built[k]) for k, s in order if k != "loop"], settings)
    piece["prompt"] = prompt
    music.save_piece(piece, directory, prompt)
    (directory / "sections").mkdir(exist_ok=True)
    for key, sec in order:
        one = music.write_midi(assemble(sec["name"], form, [(sec, built[key])], settings))
        dest = directory / f"{directory.name}-loop.mid" if key == "loop" else \
            directory / "sections" / f"{key}-{music.slugify(sec['name'])}.mid"
        dest.write_bytes(one)
    (directory / "form.json").write_text(json.dumps(form, indent=1), encoding="utf-8")
    (directory / "NOTES.md").write_text(notes_md(form, {k: b["warnings"] for k, b in built.items()}), encoding="utf-8",
                                        newline="\n")
    return piece


def _ask(call, messages: list[dict], accept, attempts: int, save, label: str, saved: list | None = None):
    """Call the model until `accept(reply)` passes; each refusal goes back to it as the next message.
    `saved` replies of an interrupted run are tried first."""
    error = ""
    for raw in saved or []:
        try:
            got = accept(raw)
            save(f"{label}-1", raw)
            return got
        except (MusicError, KeyError, TypeError, ValueError):
            continue
    for i in range(attempts):
        think = i == 0
        try:
            raw = call(messages, label=label, think=think)
            save(f"{label}-{i + 1}", raw)
            return accept(raw)
        except (MusicError, KeyError, TypeError, ValueError) as e:
            error = f"{type(e).__name__}: {e}"
            save(f"{label}-{i + 1}-error", {"error": error})
            messages = [*messages[:2], {"role": "user", "content": f"Your last reply was rejected: {error}\n"
                                                                  "Send the complete corrected JSON object."}]
    raise MusicError(f"{label}: no usable reply after {attempts} attempts ({error})")


def _llm_call(target, config):
    from hx import llm
    cfg, score = config.get("llm", {}), config.get("score", {})

    def call(messages, label, think):
        think = think and label in score.get("think", ["form"])
        reply = llm.call(target, messages, purpose=f"hx music score: {label}", think=think,
                         max_tokens=int(score.get("max_tokens", 16384)),
                         temperature=float(score.get("temperature", 0.7)),
                         timeout=float(cfg.get("timeout_s", 900)) * 2,
                         extra=None if think else {"response_format": {"type": "json_object"}})
        if reply.error:
            raise RuntimeError(reply.error)
        got = reply.json()
        if not got:
            raise MusicError(f"no JSON in the reply ({reply.output_tokens} tokens)")
        return got
    return call


def _brief(form: dict) -> str:
    keep = {k: form.get(k) for k in ("title", "concept", "key_root", "key_mode", "beats_per_bar", "motifs")}
    keep["tracks"] = [{k: t[k] for k in ("name", "gm", "role")} for t in form["tracks"]]
    keep["sections"] = [{k: s.get(k) for k in ("name", "bars", "bpm", "bpm_end", "story")} for s in form["sections"]]
    return json.dumps(keep)


def create_score(prompt: str, name: str | None, config: dict, target: str | None = None, overrides: dict | None = None,
                 out_root: str | None = None, reference: str | None = None, call=None, log=lambda m: None) -> tuple[dict, Path]:
    call = call or _llm_call(target, config)
    attempts = int(config.get("score", {}).get("attempts", 3))
    ref = describe_reference(load_reference(Path(reference))) if reference else ""
    directory = music.piece_dir(name, config, out_root) if name else None
    if directory and directory.exists():
        raise MusicError(f"{directory} already exists; pick another --name")
    replies: list[tuple[str, dict]] = []
    save = lambda label, raw: replies.append((label, raw))          # noqa: E731
    try:
        ask = f"The request:\n{prompt}" + (f"\n\nThe requester's own sketch, as source material:\n{ref}" if ref else "")
        log("planning the form")
        form = _ask(call, [{"role": "system", "content": FORM_SYSTEM}, {"role": "user", "content": ask}],
                    check_form, attempts, save, "form")
        log(f"form: {len(form['sections'])} sections, {form['seconds']:.0f} s, {len(form['tracks'])} tracks")
        directory = directory or music.piece_dir(music.slugify(form.get("title") or prompt), config, out_root)
        order = ([("loop", form["loop"])] if form["loop"] else []) + [(f"{i + 1:02}", s) for i, s in enumerate(form["sections"])]
        built, written = {}, {}
        for key, sec in order:
            context = [f"The whole plan: {_brief(form)}"]
            if ref:
                context.append(ref)
            if key in ("01", f"{len(form['sections']):02}") and "loop" in written:
                context.append("The background loop this section must grow out of or fade back into, as written: "
                               + json.dumps(written["loop"]))
            if key not in ("loop", "01"):
                context.append("The section before this one, as written: " + json.dumps(written[f"{int(key) - 1:02}"]))
            what = "the background loop" if key == "loop" else f"section {int(key)}"
            context.append(f"Write {what} now. {sec['bars']} bars of {form['beats_per_bar']} beats. Its plan: {json.dumps(sec)}")

            def accept(raw, sec=sec, key=key):
                built[key] = build_section(raw, sec, form)
                written[key] = raw
                return built[key]
            _ask(call, [{"role": "system", "content": SECTION_SYSTEM}, {"role": "user", "content": "\n\n".join(context)}],
                 accept, attempts, save, f"section-{key}")
            notes = sum(len(t["notes"]) for t in built[key]["tracks"].values())
            log(f"{what} \"{sec['name']}\": {notes} notes, {len(built[key]['warnings'])} repairs")
    except RuntimeError as e:
        raise MusicError(f"LLM call failed: {e}") from e
    finally:
        if replies and directory:
            (directory / "stages").mkdir(parents=True, exist_ok=True)
            for label, raw in replies:
                (directory / "stages" / f"{label}.json").write_text(json.dumps(raw, indent=1), encoding="utf-8")
    settings = music.resolved_settings(config, None, overrides).to_dict()
    return write_files(directory, form, order, built, settings, prompt), directory


def notes_md(form: dict, warnings: dict) -> str:
    bpb = form["beats_per_bar"]
    out = [f"# {form.get('title', 'Untitled')}", "", str(form.get("concept", "")), "",
           f"{form['seconds']:.0f} seconds, {form.get('key_root')} {form['key_mode']}.", "", "## Motifs"]
    out += [f"- **{m.get('name')}**: `{' | '.join(map(str, m.get('bars') or []))}`. {m.get('use', '')}"
            for m in form.get("motifs") or [] if isinstance(m, dict)]
    for s in [*form["sections"], *([form["loop"]] if form["loop"] else [])]:
        loop = " (background loop)" if s is form["loop"] else ""
        out += ["", f"## {s['name']}{loop}", f"{s['bars']} bars, {s['bpm']:g} to {s['bpm_end']:g} BPM, "
                f"{section_seconds(s, bpb):.0f} s. Chords: {' | '.join(map(str, s['chords']))}", "",
                str(s.get("story", "")), "", f"Inspiration: {s.get('inspiration', '-')}"]
    fixes = [f"- {k}: {w}" for k, ws in warnings.items() for w in ws]
    if fixes:
        out += ["", "## Repairs made to the model's notation", *fixes]
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------- feedback rounds

REVISE_SYSTEM = f"""You are the composer revising a piece after the listener's feedback. You decide the new running order.
You may keep sections of the current piece, borrow sections from the other version, and plan sections to write anew.
Reply with one JSON object only:
{{"title": str, "concept": "what changed and why, 3-6 sentences", "target_seconds": [min, max],
 "new_tracks": [{{"name": str, "gm": int, "role": str}}],
 "sections": [
   {{"use": "current", "section": "03"}},
   {{"use": "other", "section": "02", "transpose": 0}},
   {{"use": "new", "based_on": "05" or null, "name": str, "bars": int, "bpm": number, "bpm_end": number, "story": str,
     "inspiration": str, "chords": ["one entry per bar, two chords separated by a space"],
     "parts": {{"track name": "what it plays: motif, figure, register, loudness, fades, entry bar"}}}}]}}
{NOTATION}
"chords" takes chord names only, never spelled notes: Dm, Bbmaj7, Gsus4, A7b9, Dm/C, or "Dm7 G7" for two in one bar.
General MIDI numbers: {GM}.
Rules:
- The listener's words decide. Keep or borrow what they praise, replace what they reject. Times they give are seconds
  into each version; use the tables to find the section.
- A "new" section based on an existing one of the current piece develops it: same ideas, with the changes asked for.
- Sections must connect: matching key (use "transpose" in semitones on borrowed sections), tempo and instruments. Plan
  the last bars before and the first bars after every join.
- Only tracks in the lists or in new_tracks exist. At most one drum track, and it exists already.
- Give every fade and filter sweep in words with start and end levels."""


def load_score(directory: Path) -> tuple[dict, dict]:
    """(form, {key: model-written parts or None}) of a piece made by create_score or revise_score."""
    stages = directory / "stages"

    def latest(label):
        found = [p for p in stages.glob(f"{label}-*.json") if re.fullmatch(rf"{label}-\d+", p.stem)]
        return json.loads(max(found, key=lambda p: int(p.stem.rsplit("-", 1)[1])).read_text(encoding="utf-8")) if found else None
    saved = directory / "form.json"
    form = json.loads(saved.read_text(encoding="utf-8")) if saved.is_file() else latest("form")
    if not form:
        raise MusicError(f"{directory} is not a --score piece (no form.json or stages/)")
    form = check_form({k: v for k, v in form.items() if k != "target_seconds"})
    keys = [f"{i + 1:02}" for i in range(len(form["sections"]))] + (["loop"] if form["loop"] else [])
    return form, {k: latest(f"section-{k}") for k in keys}


def section_from_midi(path: Path, transpose: int = 0) -> tuple[dict, dict, list[dict]]:
    """A section file -> (section plan, built section, its tracks as form entries)."""
    piece = music.read_midi(path.read_bytes())
    bpb = piece["settings"]["beats_per_bar"]
    tempo = piece["tempo_map"] or [{"beat": 0.0, "bpm": piece["settings"]["tempo_bpm"]}]
    end = max(n["start"] + n["length"] for t in piece["tracks"] for n in t["notes"])
    sec = {"name": re.sub(r"^\d+-", "", path.stem).replace("-", " ").title(), "bars": max(1, math.ceil(end / bpb - 0.1)),
           "bpm": tempo[0]["bpm"], "bpm_end": tempo[-1]["bpm"], "tempo_points": tempo, "chords": ["C"], "parts": {}}
    tracks, entries = {}, []
    for t in piece["tracks"]:
        if not t["notes"]:
            continue
        drums = t["channel"] == 9
        notes = [{**n, "pitch": min(127, max(0, n["pitch"] + (0 if drums else transpose)))} for n in t["notes"]]
        tracks[t["name"]] = {"notes": notes, "lanes": {l["controller"]: l["points"] for l in t["cc_lanes"]}}
        entries.append({"name": t["name"], "gm": "drums" if drums else t.get("program") or 0, "role": "", "channel": t["channel"]})
    return sec, {"tracks": tracks, "warnings": []}, entries


def _table(paths: list[tuple[str, Path]]) -> str:
    rows, at = [], 0.0
    for key, p in paths:
        sec, built, _ = section_from_midi(p)
        bpb = music.read_midi(p.read_bytes())["settings"]["beats_per_bar"]
        pts = [*sec["tempo_points"], {"beat": sec["bars"] * bpb, "bpm": 0}]
        s = sum((b["beat"] - a["beat"]) * 60 / a["bpm"] for a, b in zip(pts, pts[1:]))
        rows.append(f"  {key} \"{sec['name']}\": {at:.0f}-{at + s:.0f} s, {sec['bars']} bars, {sec['bpm']:g} to {sec['bpm_end']:g} "
                    f"BPM, plays: {', '.join(built['tracks'])}")
        at += s
    return "\n".join(rows)


def _section_files(directory: Path) -> dict[str, Path]:
    return {p.stem.split("-", 1)[0]: p for p in sorted((directory / "sections").glob("*.mid"))}


def revise_score(name: str, feedback: str, new_name: str, config: dict, target: str | None = None,
                 other: str | None = None, out_root: str | None = None, call=None, log=lambda m: None) -> tuple[dict, Path]:
    """A new version of a score from feedback; the old piece is not touched."""
    call = call or _llm_call(target, config)
    attempts = int(config.get("score", {}).get("attempts", 3))
    old_dir, directory = music.piece_dir(name, config, out_root), music.piece_dir(new_name, config, out_root)
    if (directory / "form.json").exists():
        raise MusicError(f"{directory} already exists; pick another --as")
    # an interrupted or failed round left its replies: use the good ones instead of asking again
    earlier = {}
    for f in sorted((directory / "stages").glob("*.json")):
        if not f.stem.endswith("-error"):
            earlier.setdefault(f.stem.rsplit("-", 1)[0], []).append(json.loads(f.read_text(encoding="utf-8")))
    old, written_old = load_score(old_dir)
    files = {"current": _section_files(old_dir), "other": _section_files(Path(other)) if other else {}}
    if other and not files["other"]:
        raise MusicError(f"no sections/*.mid in {other}")
    other_key, pool = "", {}
    if other:
        for p in files["other"].values():
            pool.update({e["name"].lower(): e for e in section_from_midi(p)[2] if e["gm"] != "drums"})
        sample = music.read_midi(next(iter(files["other"].values())).read_bytes())
        hist = music.pitch_class_hist(sample)
        other_key = f" (most used notes of its first section: {', '.join(_top_notes(hist))})"
    replies: list[tuple[str, dict]] = []
    save = lambda label, raw: replies.append((label, raw))          # noqa: E731
    names = {t["name"].lower() for t in old["tracks"]}

    def accept_plan(raw):
        if not isinstance(raw, dict) or not isinstance(raw.get("sections"), list) or not raw["sections"]:
            raise MusicError("the revision needs a list of sections")
        tracks = [dict(t) for t in old["tracks"]]
        have = set(names)
        for t in raw.get("new_tracks") or []:
            if str(t["name"]).lower() not in have and not str(t.get("gm")).lower().startswith("drum"):
                tracks.append({"name": str(t["name"]), "gm": int(_num(t.get("gm"), 0, 0, 127)), "role": str(t.get("role", "")), "channel": 0})
                have.add(str(t["name"]).lower())
        drum = next((t["name"] for t in tracks if t["gm"] == "drums"), None)
        secs, ready = [], {}
        for i, s in enumerate(raw["sections"]):
            key, use = f"{i + 1:02}", s.get("use")
            if use in ("current", "other"):
                ref = str(s.get("section", "")).zfill(2)
                if ref not in files[use]:
                    raise MusicError(f"section {i + 1}: no section {ref!r} in the {use} version (it has {', '.join(files[use])})")
                sec, built, entries = section_from_midi(files[use][ref], int(_num(s.get("transpose"), 0, -11, 11)) if use == "other" else 0)
                if use == "current":
                    sec = {**old["sections"][int(ref) - 1], "tempo_points": sec["tempo_points"]}
                for e in entries:
                    if e["gm"] == "drums" and drum and e["name"] != drum:
                        built["tracks"][drum] = built["tracks"].pop(e["name"])
                    elif e["name"].lower() not in have:
                        tracks.append({**e, "role": f"from the other version ({gm_name(e['gm']) if e['gm'] != 'drums' else 'drums'})"})
                        have.add(e["name"].lower())
                sec["story"] = s.get("story") or sec.get("story") or f"Taken from the {use} version, section {ref}."
                ready[key] = built
            elif use == "new":
                sec = {k: v for k, v in s.items() if k != "use"}
                for part in sec.get("parts") or {}:                    # an instrument of the other version, newly used here
                    e = pool.get(part.lower())
                    if e and part.lower() not in have:
                        tracks.append({**e, "role": "from the other version"})
                        have.add(part.lower())
                if not sec.get("parts"):
                    raise MusicError(f"section {i + 1} is new and needs parts")
            else:
                raise MusicError(f"section {i + 1}: \"use\" must be current, other or new")
            secs.append(sec)
        form = {**{k: old.get(k) for k in ("key_root", "key_mode", "beats_per_bar", "motifs")}, "title": raw.get("title") or old.get("title"),
                "concept": raw.get("concept", ""), "target_seconds": raw.get("target_seconds"), "tracks": tracks, "sections": secs,
                "loop": old["loop"]}
        if sum(t["gm"] != "drums" for t in tracks) > 15:
            used = {n.lower() for b in ready.values() for n in b["tracks"]} | {n.lower() for s in secs for n in s.get("parts") or {}}
            form["tracks"] = [t for t in tracks if t["name"].lower() in used or t["gm"] == "drums"]
        return check_form(form, channels=False), ready

    ask = [f"The current piece, \"{old.get('title')}\", in {old.get('key_root')} {old['key_mode']}:\n{_table(list(files['current'].items()))}",
           "Its plan: " + _brief(old)]
    if other:
        ask.append(f"The other version{other_key}:\n{_table(list(files['other'].items()))}")
    ask.append(f"The listener's feedback:\n{feedback}\n\nPlan the revision.")
    log("planning the revision")
    built: dict[str, dict] = {}
    try:
        form, ready = _ask(call, [{"role": "system", "content": REVISE_SYSTEM}, {"role": "user", "content": "\n\n".join(ask)}],
                           accept_plan, attempts, save, "form", earlier.get("form"))
        log("order: " + ", ".join(f"{s['name']} ({'ready' if f'{i + 1:02}' in ready else 'to write'})" for i, s in enumerate(form["sections"]))
            + f"; {form['seconds']:.0f} s")
        built.update(ready)
        for i, sec in enumerate(form["sections"]):
            key = f"{i + 1:02}"
            if key in built:
                continue
            context = [f"The whole plan: {_brief(form)}", f"The listener's feedback, for this revision:\n{feedback}"]
            based = str(sec.get("based_on") or "").zfill(2)
            if written_old.get(based):
                context.append(f"The section this one is based on, as it was written: {json.dumps(written_old[based])}")
            for j, where in ((i - 1, "before"), (i + 1, "after")):
                near = built.get(f"{j + 1:02}")
                if near:
                    ref = {"name": form["sections"][j]["name"], "bpm": form["sections"][j]["bpm"], "bpb": form["beats_per_bar"],
                           "tracks": [{"name": n, "notes": t["notes"]} for n, t in near["tracks"].items()]}
                    context.append(f"The section {where} this one, its {'last' if where == 'before' else 'first'} bars as played. Connect to it.\n"
                                   + describe_reference(ref, 3, last=where == "before"))
            context.append(f"Write section {i + 1} now. {sec['bars']} bars of {form['beats_per_bar']} beats. Its plan: {json.dumps(sec)}")

            def accept(raw, sec=sec):
                return build_section(raw, sec, form)
            built[key] = _ask(call, [{"role": "system", "content": SECTION_SYSTEM}, {"role": "user", "content": "\n\n".join(context)}],
                              accept, attempts, save, f"section-{key}", earlier.get(f"section-{key}"))
            log(f"section {i + 1} \"{sec['name']}\": {sum(len(t['notes']) for t in built[key]['tracks'].values())} notes, "
                f"{len(built[key]['warnings'])} repairs")
    except RuntimeError as e:
        raise MusicError(f"LLM call failed: {e}") from e
    finally:
        if replies:
            (directory / "stages").mkdir(parents=True, exist_ok=True)
            for label, raw in replies:
                (directory / "stages" / f"{label}.json").write_text(json.dumps(raw, indent=1), encoding="utf-8")
    order = [(f"{i + 1:02}", s) for i, s in enumerate(form["sections"])]
    settings = music.resolved_settings(config, None, None).to_dict()
    piece = write_files(directory, form, order, built, settings, feedback)
    loop = old_dir / f"{old_dir.name}-loop.mid"
    if loop.is_file():                                                 # unchanged, with its own instruments
        (directory / f"{directory.name}-loop.mid").write_bytes(loop.read_bytes())
    return piece, directory


def _top_notes(hist: list[float]) -> list[str]:
    names = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    return [names[i] for i in sorted(range(12), key=lambda i: -hist[i])[:5]]
