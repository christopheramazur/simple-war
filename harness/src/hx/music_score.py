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


def chord_spans(chords: list[str], bars: int, bpb: int) -> list[tuple[float, float, list[int], int]]:
    """(start, length, tones, bass) over the section; a short chord list repeats."""
    if not chords:
        raise MusicError("a section needs chords")
    spans = []
    for b in range(bars):
        names = re.split(r"[\s|]+", str(chords[b % len(chords)]).strip())
        for i, name in enumerate(names):
            spans.append((b * bpb + i * bpb / len(names), bpb / len(names), *parse_chord(name)))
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


def check_form(raw: dict) -> dict:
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
        if pitched > 15:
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


def assemble(title: str, form: dict, sections: list[tuple[dict, dict]], settings: dict) -> dict:
    """Consecutive (plan, built) sections -> one hx music piece."""
    bpb, at = form["beats_per_bar"], 0.0
    tracks = {t["name"]: {"name": t["name"], "instrument_hint": t["role"][:60] or t["name"], "channel": t["channel"],
                          **({} if t["gm"] == "drums" else {"program": t["gm"]}), "notes": [], "cc_lanes": []}
              for t in form["tracks"]}
    lanes: dict[tuple[str, int], list[dict]] = {}
    tempo, markers = [], []
    for sec, built in sections:
        beats = sec["bars"] * bpb
        markers.append({"beat": at, "text": sec["name"]})
        steps = sec["bars"] if sec["bpm"] != sec["bpm_end"] else 1
        tempo += [{"beat": at + beats * i / steps,
                   "bpm": round(sec["bpm"] + (sec["bpm_end"] - sec["bpm"]) * i / steps, 2)} for i in range(steps)]
        for name, got in built["tracks"].items():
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


def describe_reference(ref: dict, max_bars: int = 16) -> str:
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
        for b in sorted(bars)[:max_bars]:
            text = " ".join(bars[b][:24])
            rows.append(f"  bar {b + 1}: " + ("same" if text == prev else text))
            prev = text
        out += [f"Track \"{t['name']}\" ({len(t['notes'])} notes):", *rows]
    return "\n".join(out)


# ---------------------------------------------------------------- the run

def _ask(call, messages: list[dict], accept, attempts: int, save, label: str):
    """Call the model until `accept(reply)` passes; each refusal goes back to it as the next message."""
    error = ""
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
    (directory / "NOTES.md").write_text(notes_md(form, {k: b["warnings"] for k, b in built.items()}), encoding="utf-8",
                                        newline="\n")
    return piece, directory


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
