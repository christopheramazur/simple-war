"""hx music core: LLM plan -> validated piece -> Standard MIDI File in D:/ai-music/<name>/.

    piece = music.create_piece("violin scale, accent every other note, steady vibrato",
                               name="violin-scale", llm="text")     # llm=None -> default text profile
    music.edit_piece("violin-scale", "slow it down a bit in the middle")

The LLM (hx.llm.call: lease -> ensure server -> call -> log; GPU broker in hx/gpu.py) returns one
JSON plan. The harness resolves settings (config/music.toml defaults <- prompt-derived <- --set/flags),
validates and clamps the plan, then materialises the deterministic parts itself — accent pattern,
vibrato CC lane, tempo-shape points — because a local 35B model should not be trusted to count
"every other note". Edits come back as scoped ops (one track x beat-range x lane each) applied
atomically over the stored plan; a snapshot of the previous plan/MIDI lands in history/ first.

Pieces live outside the repo (piece_root). `promote()` is the separate, explicit step that copies a
finished piece into data/music/<name>/ for the game; nothing promotes implicitly.

MIDI in/out is pure Python (no new dependency): format-1 writer with a conductor track (tempo map,
time signature, key signature) and one track per plan track (notes + CC lanes); a tolerant reader
(running status, format 0/1) so an existing .mid can be edited the same way.
"""

from __future__ import annotations

import copy
import json
import math
import re
import struct
import tomllib
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from hx import paths

CONFIG = paths.HARNESS_ROOT / "config" / "music.toml"
PPQ = 480

NOTE_NAMES = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
              "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
_MAJOR_FIFTHS = {"C": 0, "G": 1, "D": 2, "A": 3, "E": 4, "B": 5, "F#": 6, "Gb": -6, "F": -1, "Bb": -2,
                 "Eb": -3, "Ab": -4, "Db": -5, "Cb": -7}
_MINOR_FIFTHS = {"A": 0, "E": 1, "B": 2, "F#": 3, "C#": 4, "G#": 5, "D#": 6, "D": -1, "G": -2, "C": -3,
                 "F": -4, "Bb": -5, "Eb": -6}


class MusicError(ValueError):
    pass


@dataclass
class Settings:
    tempo_bpm: float = 120.0
    beats_per_bar: int = 4
    beat_unit: int = 4
    key_root: str = "C"
    key_mode: str = "major"
    bars: float = 4.0
    velocity: float = 0.8
    accent_velocity: float = 1.0
    accent_every: int = 0
    instrument_hint: str = "violin"
    max_tracks: int = 4
    vibrato: dict = field(default_factory=lambda: {"enabled": False, "controller": 1, "depth_cc": 64,
                                                    "rate_hz": 5.0, "delay_beats": 0.5})
    tempo_shape: dict = field(default_factory=lambda: {"kind": "none", "percent": -20.0, "region": "middle"})

    @classmethod
    def from_dict(cls, d: dict | None) -> "Settings":
        s = cls()
        for k, v in (d or {}).items():
            if k in ("vibrato", "tempo_shape") and isinstance(v, dict):
                getattr(s, k).update(v)
            elif hasattr(s, k):
                setattr(s, k, v)
        return s

    def to_dict(self) -> dict:
        return {"tempo_bpm": self.tempo_bpm, "beats_per_bar": self.beats_per_bar, "beat_unit": self.beat_unit,
                "key_root": self.key_root, "key_mode": self.key_mode, "bars": self.bars,
                "velocity": self.velocity, "accent_velocity": self.accent_velocity,
                "accent_every": self.accent_every, "instrument_hint": self.instrument_hint,
                "max_tracks": self.max_tracks, "vibrato": dict(self.vibrato), "tempo_shape": dict(self.tempo_shape)}

    def merge(self, overrides: dict) -> "Settings":
        """Settings with overrides applied (prompt-derived or --set); nested dicts merge key-wise."""
        d = self.to_dict()
        for k, v in (overrides or {}).items():
            if k in ("vibrato", "tempo_shape") and isinstance(v, dict) and isinstance(d.get(k), dict):
                d[k].update(v)
            else:
                d[k] = v
        return Settings.from_dict(d)


def load_config(path: Path = CONFIG) -> dict:
    with path.open("rb") as f:
        return tomllib.load(f)


def resolved_settings(config: dict, prompt_settings: dict | None = None, overrides: dict | None = None) -> Settings:
    """Precedence: config file defaults <- prompt-derived (LLM) <- explicit --set/flags."""
    s = Settings.from_dict({**config.get("defaults", {}),
                            "vibrato": {**Settings().vibrato, **config.get("defaults", {}).get("vibrato", {})},
                            "tempo_shape": {**Settings().tempo_shape, **config.get("defaults", {}).get("tempo_shape", {})}})
    if prompt_settings:
        s = s.merge(prompt_settings)
    if overrides:
        s = s.merge(overrides)
    return validate_settings(s)


def parse_set_item(item: str) -> tuple[str, object]:
    if "=" not in item:
        raise MusicError(f"--set needs KEY=VALUE, got {item!r}")
    key, raw = item.split("=", 1)
    key = key.strip()
    if key.startswith("vibrato."):
        return "vibrato", {key.split(".", 1)[1]: _coerce(raw)}
    if key.startswith("tempo_shape."):
        return "tempo_shape", {key.split(".", 1)[1]: _coerce(raw)}
    return key, _coerce(raw)


def _coerce(raw: str):
    raw = raw.strip()
    for cast in (int, float):
        try:
            return cast(raw)
        except ValueError:
            pass
    if raw.lower() in ("true", "false"):
        return raw.lower() == "true"
    return raw


def parse_pitch(p) -> int:
    if isinstance(p, (int, float)):
        return int(round(p))
    m = re.fullmatch(r"([A-Ga-g])([#b]?)(-?\d+)", str(p).strip())
    if not m:
        raise MusicError(f"bad pitch {p!r} (want a MIDI number or a name like C#4)")
    letter, acc, octv = m.group(1).upper(), m.group(2), int(m.group(3))
    name = letter + ("#" if acc == "#" else "b" if acc == "b" else "")
    if name not in NOTE_NAMES:
        raise MusicError(f"bad pitch name {p!r}")
    return NOTE_NAMES[name] + (octv + 1) * 12


# ---------------------------------------------------------------- plan validation / materialisation

def validate_settings(s: Settings) -> Settings:
    s.tempo_bpm = min(300.0, max(20.0, float(s.tempo_bpm)))
    s.beats_per_bar = max(1, int(s.beats_per_bar))
    s.beat_unit = int(s.beat_unit) if int(s.beat_unit) in (1, 2, 4, 8, 16, 32) else 4
    s.key_mode = "minor" if str(s.key_mode).lower().startswith("min") else "major"
    s.velocity = min(1.0, max(0.0, float(s.velocity)))
    s.accent_velocity = min(1.0, max(0.0, float(s.accent_velocity)))
    s.accent_every = max(0, int(s.accent_every))
    s.bars = max(0.25, float(s.bars))
    v = s.vibrato
    v["enabled"] = bool(v.get("enabled", False))
    v["controller"] = int(v.get("controller", 1))
    v["depth_cc"] = min(127, max(0, int(v.get("depth_cc", 64))))
    v["rate_hz"] = min(20.0, max(0.1, float(v.get("rate_hz", 5.0))))
    v["delay_beats"] = max(0.0, float(v.get("delay_beats", 0.5)))
    ts = s.tempo_shape
    ts["kind"] = str(ts.get("kind", "none")).lower()
    ts["percent"] = max(-90.0, min(200.0, float(ts.get("percent", -20.0))))
    return s


def validate_note(n: dict) -> dict:
    if not isinstance(n, dict) or "pitch" not in n:
        raise MusicError(f"bad note {n!r} (needs pitch)")
    start = float(n.get("start", n.get("start_beat", 0.0)))
    length = float(n.get("length", n.get("length_beats", n.get("duration", 1.0))))
    vel = float(n.get("velocity", 0.8))
    return {"pitch": min(127, max(0, parse_pitch(n["pitch"]))), "start": max(0.0, start),
            "length": max(0.05, length), "velocity": min(1.0, max(0.0, vel))}


def validate_point(p: dict, kind: str) -> dict:
    beat = float(p.get("beat", 0.0))
    if kind == "tempo":
        return {"beat": max(0.0, beat), "bpm": min(300.0, max(20.0, float(p.get("bpm", p.get("value", 120)))))}
    return {"beat": max(0.0, beat), "value": min(127, max(0, int(round(float(p.get("value", 0))))))}


def validate_piece(plan: dict, s: Settings) -> dict:
    """Normalise an LLM (or on-disk) plan into the stored piece shape; raises MusicError on nonsense."""
    tracks_in = plan.get("tracks") or []
    if not tracks_in:
        raise MusicError("plan has no tracks")
    if len(tracks_in) > int(s.max_tracks):
        raise MusicError(f"plan has {len(tracks_in)} tracks, max_tracks is {s.max_tracks}")
    tracks = []
    for i, t in enumerate(tracks_in):
        if not isinstance(t, dict):
            raise MusicError(f"bad track {t!r}")
        notes = sorted((validate_note(n) for n in t.get("notes", [])), key=lambda n: (n["start"], n["pitch"]))
        lanes = []
        for lane in t.get("cc_lanes", []):
            ctl = int(lane.get("controller", 1))
            pts = sorted((validate_point(p, "cc") for p in lane.get("points", [])), key=lambda p: p["beat"])
            lanes.append({"controller": ctl, "points": pts, **({"generated": True} if lane.get("generated") else {})})
        tracks.append({"name": str(t.get("name") or f"Track {i + 1}"),
                       "instrument_hint": str(t.get("instrument_hint") or s.instrument_hint),
                       "channel": int(t.get("channel", i % 16)), "notes": notes, "cc_lanes": lanes})
    piece = {"title": str(plan.get("title") or "untitled"), "settings": s.to_dict(),
             "tracks": tracks, "tempo_map": []}
    if isinstance(plan.get("tempo_map"), list) and plan["tempo_map"]:
        piece["tempo_map"] = sorted((validate_point(p, "tempo") for p in plan["tempo_map"]), key=lambda p: p["beat"])
    materialise(piece)
    return piece


def piece_length_beats(piece: dict) -> float:
    end = 0.0
    for t in piece["tracks"]:
        for n in t["notes"]:
            end = max(end, n["start"] + n["length"])
        for lane in t["cc_lanes"]:
            for p in lane["points"]:
                end = max(end, p["beat"])
    return end or float(piece["settings"].get("bars", 4)) * int(piece["settings"]["beats_per_bar"])


def materialise(piece: dict) -> dict:
    """Deterministic transforms from settings: accents, generated vibrato lane, tempo shape.

    Idempotent: re-running over an already materialised piece reproduces the same velocities/lanes
    because accents overwrite velocities and generated lanes are rebuilt from scratch.
    """
    s = Settings.from_dict(piece["settings"])
    for t in piece["tracks"]:
        notes = sorted(t["notes"], key=lambda n: (n["start"], n["pitch"]))
        if s.accent_every:
            for i, n in enumerate(notes, start=1):
                n["velocity"] = s.accent_velocity if i % s.accent_every == 0 else s.velocity
        t["notes"] = notes
        t["cc_lanes"] = [l for l in t["cc_lanes"] if not l.get("generated")]
        if s.vibrato.get("enabled") and notes:
            # The generated lane replaces any lane the LLM drew for the same controller.
            t["cc_lanes"] = [l for l in t["cc_lanes"] if l["controller"] != int(s.vibrato["controller"])]
            lane = vibrato_lane(notes, s)
            if lane["points"]:
                t["cc_lanes"].append(lane)
    if not any(p.get("generated") for p in piece.get("tempo_map", [])) and s.tempo_shape.get("kind") == "dip":
        piece["tempo_map"] = tempo_dip_points(s, piece_length_beats(piece))
    return piece


def vibrato_lane(notes: list[dict], s: Settings) -> dict:
    v = s.vibrato
    depth, rate, delay = int(v["depth_cc"]), float(v["rate_hz"]), float(v["delay_beats"])
    spb = 60.0 / s.tempo_bpm                     # seconds per beat at base tempo (lane is beat-based)
    period_beats = max(0.05, 1.0 / (rate * spb)) if spb else 0.25
    points: list[dict] = []
    for n in notes:
        start, end = n["start"], n["start"] + n["length"]
        # Ease-in scales down on short notes: a fixed 0.5-beat delay on an 8th note would
        # otherwise skip vibrato entirely (live bug found via hx music drive, sw-fgpa).
        vib_start = start + min(delay, n["length"] * 0.4)
        if vib_start >= end:
            continue
        points.append({"beat": round(start, 4), "value": 0})
        points.append({"beat": round(vib_start, 4), "value": 0})
        t = vib_start
        k = 0
        while t < end:
            k += 1
            phase = (k % 2)
            points.append({"beat": round(min(t + period_beats / 2, end), 4), "value": depth if phase else 0})
            t += period_beats / 2
        points.append({"beat": round(end, 4), "value": 0})
    seen: dict[float, int] = {}
    for p in points:
        seen[p["beat"]] = p["value"]
    return {"controller": int(v["controller"]), "generated": True,
            "points": [{"beat": b, "value": val} for b, val in sorted(seen.items())]}


def tempo_dip_points(s: Settings, total_beats: float, base_bpm: float | None = None) -> list[dict]:
    base = float(base_bpm if base_bpm is not None else s.tempo_bpm)
    region = s.tempo_shape.get("region", "middle")
    if isinstance(region, (list, tuple)) and len(region) == 2:
        start, end = float(region[0]), float(region[1])
    else:
        start, end = total_beats / 3.0, 2.0 * total_beats / 3.0
    dipped = min(300.0, max(20.0, base * (1.0 + float(s.tempo_shape.get("percent", -20)) / 100.0)))
    pts = [{"beat": 0.0, "bpm": round(base, 2)},
           {"beat": round(start, 4), "bpm": round(dipped, 2)},
           {"beat": round(end, 4), "bpm": round(base, 2)}]
    for p in pts:
        p["generated"] = True
    return pts


def apply_tempo_shape(piece: dict, percent: float, region="middle") -> dict:
    s = Settings.from_dict(piece["settings"])
    s.tempo_shape = {"kind": "dip", "percent": float(percent), "region": region}
    piece["settings"] = s.to_dict()
    piece["tempo_map"] = tempo_dip_points(s, piece_length_beats(piece))
    return piece


# ---------------------------------------------------------------- MIDI (SMF format 1)

def _vlq(n: int) -> bytes:
    out = bytearray([n & 0x7F])
    n >>= 7
    while n:
        out.append(0x80 | (n & 0x7F))
        n >>= 7
    return bytes(reversed(out))


def _track(events: list[tuple[int, int, bytes]]) -> bytes:
    """events: (tick, order, payload-without-delta)."""
    events.sort(key=lambda e: (e[0], e[1]))
    body, last = bytearray(), 0
    for tick, _order, payload in events:
        body += _vlq(max(0, tick - last)) + payload
        last = max(last, tick)
    body += _vlq(0) + b"\xff\x2f\x00"
    return b"MTrk" + struct.pack(">I", len(body)) + bytes(body)


def _meta(kind: int, data: bytes) -> bytes:
    return b"\xff" + bytes([kind]) + _vlq(len(data)) + data


def write_midi(piece: dict) -> bytes:
    s = piece["settings"]
    tempo_map = piece.get("tempo_map") or [{"beat": 0.0, "bpm": float(s["tempo_bpm"])}]
    conductor: list[tuple[int, int, bytes]] = [(0, 0, _meta(0x03, piece.get("title", "untitled").encode()[:64]))]
    num, den = int(s["beats_per_bar"]), int(s["beat_unit"])
    conductor.append((0, 1, _meta(0x58, bytes([num, int(math.log2(den)), 24, 8]))))
    fifths = (_MAJOR_FIFTHS if s["key_mode"] == "major" else _MINOR_FIFTHS).get(str(s["key_root"]).upper())
    if fifths is not None:
        conductor.append((0, 2, _meta(0x59, struct.pack(">bB", fifths, 1 if s["key_mode"] == "minor" else 0))))
    for p in tempo_map:
        mpq = int(round(60_000_000 / float(p["bpm"])))
        conductor.append((int(round(p["beat"] * PPQ)), 3, _meta(0x51, mpq.to_bytes(3, "big"))))
    for m in piece.get("markers", []):
        conductor.append((int(round(m["beat"] * PPQ)), 2, _meta(0x06, str(m["text"]).encode()[:64])))
    tracks = [conductor]
    for t in piece["tracks"]:
        ch = int(t["channel"]) % 16
        events: list[tuple[int, int, bytes]] = [(0, 0, _meta(0x03, t["name"].encode()[:64]))]
        if t.get("program") is not None:
            for beat in t.get("program_beats") or [0]:
                events.append((int(round(beat * PPQ)), 0, bytes([0xC0 | ch, int(t["program"]) & 0x7F])))
        for lane in t["cc_lanes"]:
            for p in lane["points"]:
                events.append((int(round(p["beat"] * PPQ)), 1, bytes([0xB0 | ch, int(lane["controller"]) & 0x7F, int(p["value"]) & 0x7F])))
        for n in t["notes"]:
            vel = max(1, min(127, int(round(float(n["velocity"]) * 127))))
            on = int(round(n["start"] * PPQ))
            off = int(round((n["start"] + n["length"]) * PPQ))
            events.append((on, 2, bytes([0x90 | ch, n["pitch"] & 0x7F, vel])))
            events.append((off, 1, bytes([0x80 | ch, n["pitch"] & 0x7F, 0])))
        tracks.append(events)
    out = bytearray(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks), PPQ))
    for ev in tracks:
        out += _track(ev)
    return bytes(out)


def _read_vlq(data: bytes, i: int) -> tuple[int, int]:
    n = 0
    while True:
        b = data[i]
        i += 1
        n = (n << 7) | (b & 0x7F)
        if not b & 0x80:
            return n, i


def read_midi(data: bytes) -> dict:
    """Parse an SMF into a piece dict (settings default-filled; caller resolves against config)."""
    if data[:4] != b"MThd":
        raise MusicError("not a MIDI file (missing MThd)")
    _hlen, fmt, ntrk, div = struct.unpack(">IHHH", data[4:14])
    if div & 0x8000:
        raise MusicError("SMPTE-division MIDI files are not supported")
    i = 14
    tempo_map: list[dict] = []
    time_sig = (4, 4)
    tracks: list[dict] = []
    for _ in range(ntrk):
        if data[i:i + 4] != b"MTrk":
            raise MusicError("bad MIDI chunk (expected MTrk)")
        length = struct.unpack(">I", data[i + 4:i + 8])[0]
        end = i + 8 + length
        j, tick, running = i + 8, 0, 0
        open_notes: dict[tuple[int, int], tuple[int, int]] = {}
        notes: list[dict] = []
        lanes: dict[tuple[int, int], list[dict]] = {}
        name, program, used = "", None, []
        while j < end:
            delta, j = _read_vlq(data, j)
            tick += delta
            status = data[j]
            if status == 0xFF:
                kind = data[j + 1]
                mlen, k = _read_vlq(data, j + 2)
                payload = data[k:k + mlen]
                if kind == 0x51 and len(payload) == 3:
                    tempo_map.append({"beat": tick / PPQ, "bpm": round(60_000_000 / int.from_bytes(payload, "big"), 2)})
                elif kind == 0x58 and len(payload) >= 2:
                    time_sig = (payload[0], 1 << payload[1])
                elif kind == 0x03:
                    name = payload.decode("utf-8", "replace")
                j = k + mlen
                running = 0
                continue
            if status & 0x80:
                running = status
                j += 1
            elif running == 0:
                raise MusicError("MIDI data running status without a status byte")
            st = running
            hi, lo = st & 0xF0, st & 0x0F
            if hi in (0xC0, 0xD0):
                if hi == 0xC0 and program is None:
                    program = data[j]
                j += 1
                continue
            d1, d2 = data[j], data[j + 1]
            j += 2
            if hi == 0x90 and d2 > 0:
                open_notes[(lo, d1)] = (tick, d2)
                used.append(lo)
            elif hi in (0x80, 0x90):
                if (lo, d1) in open_notes:
                    on_tick, vel = open_notes.pop((lo, d1))
                    notes.append({"pitch": d1, "start": on_tick / PPQ,
                                  "length": max(0.05, (tick - on_tick) / PPQ), "velocity": vel / 127})
            elif hi == 0xB0:
                lanes.setdefault((lo, d1), []).append({"beat": tick / PPQ, "value": d2})
        for (ch, pitch), (on_tick, vel) in open_notes.items():
            notes.append({"pitch": pitch, "start": on_tick / PPQ, "length": 1.0, "velocity": vel / 127})
        if notes or lanes:
            channel = used[0] if used else min(c for c, _ in lanes)
            tracks.append({"name": name or f"Track {len(tracks) + 1}", "instrument_hint": "",
                           "channel": channel, **({} if program is None else {"program": program}),
                           "notes": sorted(notes, key=lambda n: n["start"]),
                           "cc_lanes": [{"controller": ctl, "points": sorted(pts, key=lambda p: p["beat"])}
                                        for (_c, ctl), pts in sorted(lanes.items())]})
        i = end
    if not tracks:
        raise MusicError("MIDI file has no notes")
    tempo = tempo_map[0]["bpm"] if tempo_map else 120.0
    s = Settings(tempo_bpm=float(tempo), beats_per_bar=time_sig[0], beat_unit=time_sig[1]).to_dict()
    return {"title": "imported", "settings": s, "tracks": tracks,
            "tempo_map": sorted(tempo_map, key=lambda p: p["beat"])}


# ---------------------------------------------------------------- LLM planning

CREATE_SYSTEM = """You compose short MIDI pieces as JSON only. No prose, no markdown fences.

Output exactly this shape:
{"title": str, "settings": {"tempo_bpm": number, "beats_per_bar": int, "beat_unit": int,
  "key_root": str, "key_mode": "major"|"minor", "bars": number, "velocity": 0..1,
  "accent_every": int (0 = none; N = emphasise every Nth note), "accent_velocity": 0..1,
  "instrument_hint": str,
  "vibrato": {"enabled": bool, "controller": 1, "depth_cc": 0..127, "rate_hz": number, "delay_beats": number},
  "tempo_shape": {"kind": "dip"|"none", "percent": number (negative = slower), "region": "middle"}},
 "tempo_map": [{"beat": number, "bpm": number}],
 "tracks": [{"name": str, "instrument_hint": str, "notes": [{"pitch": MIDI number (60=C4),
             "start": beats from 0, "length": beats, "velocity": 0..1}],
             "cc_lanes": [{"controller": int, "points": [{"beat": number, "value": 0..127}]}]}]}

Rules: pitches are MIDI numbers. Encode musical instructions in settings where the shape allows
(accent pattern -> accent_every, vibrato -> vibrato settings, "slow down in the middle" ->
tempo_shape percent/region) and write plain notes; the harness materialises those deterministically.
Include only the settings the prompt actually implies; omit the rest. One track unless asked for more."""

EDIT_SYSTEM = """You edit an existing MIDI piece as JSON only. No prose, no markdown fences.

Output exactly: {"ops": [ ... ]} where each op touches ONE track, ONE beat range and ONE thing:
 {"op":"replace_notes","track": name-or-index,"range":[startBeat,endBeat],"notes":[...absolute beats...]}
 {"op":"add_notes","track":...,"range":[start,end],"notes":[...]}
 {"op":"transpose","track":...,"range":[start,end],"semitones": int}
 {"op":"set_velocities","track":...,"range":[start,end],"velocity": 0..1}        (or "accent_every": N, "accent_velocity": x)
 {"op":"set_tempo_map","points":[{"beat":n,"bpm":n}]}                            (for "slow down in the middle": dip the middle third, e.g. -15..-25%)
 {"op":"set_cc_lane","track":...,"controller":1,"points":[{"beat":n,"value":0..127}]}
 {"op":"rename_track","track":...,"to": str}
Never rewrite the whole piece in one op; never mix tracks or ranges in one op. Notes use absolute
beats from 0 and MIDI pitch numbers (60 = C4). Order ops as they should be applied."""


def _default_llm(target, messages, config) -> dict:
    from hx import llm
    llm_cfg = config.get("llm", {})
    reply = llm.call(target, messages, purpose="hx music",
                     max_tokens=int(llm_cfg.get("max_tokens", 8192)),
                     temperature=float(llm_cfg.get("temperature", 0.3)),
                     timeout=float(llm_cfg.get("timeout_s", 900)))
    if reply.error:
        raise MusicError(f"LLM call failed ({reply.profile or target}): {reply.error}")
    return reply.json()


def plan_from_prompt(prompt: str, config: dict, target: str | None,
                     overrides: dict | None = None, call=None) -> dict:
    call = call or (lambda messages: _default_llm(target, messages, config))
    defaults = resolved_settings(config).to_dict()
    messages = [{"role": "system", "content": CREATE_SYSTEM},
                {"role": "user", "content": f"Defaults (override only what the prompt implies): {json.dumps(defaults)}\n\nPrompt: {prompt}"}]
    raw = call(messages)
    if not isinstance(raw, dict) or "tracks" not in raw:
        raise MusicError("LLM reply was not a piece plan JSON object with tracks")
    prompt_settings = raw.get("settings") if isinstance(raw.get("settings"), dict) else {}
    s = resolved_settings(config, prompt_settings, overrides)
    piece = validate_piece({**raw, "settings": s.to_dict()}, s)
    piece["prompt"] = prompt
    return piece


def ops_from_prompt(prompt: str, piece: dict, config: dict, target: str | None,
                    track_hint: str | None = None, range_hint: tuple[float, float] | None = None,
                    call=None) -> list[dict]:
    call = call or (lambda messages: _default_llm(target, messages, config))
    summary = {"title": piece.get("title"), "settings": piece["settings"], "tempo_map": piece.get("tempo_map", []),
               "length_beats": piece_length_beats(piece),
               "tracks": [{"name": t["name"], "channel": t["channel"], "note_count": len(t["notes"]),
                           "notes": t["notes"], "cc_lanes": t["cc_lanes"]} for t in piece["tracks"]]}
    scope = []
    if track_hint:
        scope.append(f"Track scope given by the user: {track_hint}")
    if range_hint:
        scope.append(f"Beat range given by the user: [{range_hint[0]}, {range_hint[1]}]")
    messages = [{"role": "system", "content": EDIT_SYSTEM},
                {"role": "user", "content": ("Existing piece (notes are absolute beats):\n" + json.dumps(summary)
                                              + ("\n" + "\n".join(scope) if scope else "")
                                              + f"\n\nInstruction: {prompt}")}]
    raw = call(messages)
    if not isinstance(raw, dict) or not isinstance(raw.get("ops"), list) or not raw["ops"]:
        raise MusicError("LLM reply was not an edit JSON object with a non-empty ops list")
    return raw["ops"]


def _track_index(piece: dict, ref) -> int:
    tracks = piece["tracks"]
    if isinstance(ref, int):
        if 0 <= ref < len(tracks):
            return ref
    else:
        for i, t in enumerate(tracks):
            if t["name"].lower() == str(ref).lower():
                return i
    raise MusicError(f"no track {ref!r} (tracks: {[t['name'] for t in tracks]})")


def _in_range(note: dict, rng) -> bool:
    return rng is None or (note["start"] < rng[1] and note["start"] + note["length"] > rng[0])


def apply_ops(piece: dict, ops: list[dict]) -> dict:
    """Apply scoped ops atomically: validate every op first, then apply to a copy, then materialise."""
    piece = copy.deepcopy(piece)
    s = Settings.from_dict(piece["settings"])
    prepared = []
    for op in ops:
        if not isinstance(op, dict) or "op" not in op:
            raise MusicError(f"bad op {op!r}")
        kind = op["op"]
        if kind in ("replace_notes", "add_notes", "transpose", "set_velocities", "set_cc_lane", "rename_track"):
            ti = _track_index(piece, op.get("track", 0))
            rng = op.get("range")
            rng = (float(rng[0]), float(rng[1])) if isinstance(rng, (list, tuple)) and len(rng) == 2 else None
            if kind in ("replace_notes", "add_notes"):
                notes = [validate_note(n) for n in op.get("notes", [])]
                for n in notes:
                    if not _in_range(n, rng):
                        raise MusicError(f"{kind} note at beat {n['start']} is outside its op range {rng}")
                prepared.append((kind, ti, rng, notes))
            elif kind == "transpose":
                prepared.append((kind, ti, rng, int(op.get("semitones", 0))))
            elif kind == "set_velocities":
                prepared.append((kind, ti, rng, op))
            elif kind == "set_cc_lane":
                ctl = int(op.get("controller", 1))
                pts = sorted((validate_point(p, "cc") for p in op.get("points", [])), key=lambda p: p["beat"])
                prepared.append((kind, ti, rng, (ctl, pts)))
            else:
                prepared.append((kind, ti, rng, str(op.get("to", ""))))
        elif kind == "set_tempo_map":
            pts = sorted((validate_point(p, "tempo") for p in op.get("points", [])), key=lambda p: p["beat"])
            if not pts:
                raise MusicError("set_tempo_map needs at least one point")
            for p in pts:
                p.pop("generated", None)
            piece["tempo_map"] = pts
            prepared.append((kind, None, None, pts))
        else:
            raise MusicError(f"unknown op {kind!r}")
    for kind, ti, rng, payload in prepared:
        if kind == "set_tempo_map":
            continue
        t = piece["tracks"][ti]
        if kind == "replace_notes":
            t["notes"] = [n for n in t["notes"] if not _in_range(n, rng)] + payload
        elif kind == "add_notes":
            t["notes"] = t["notes"] + payload
        elif kind == "transpose":
            for n in t["notes"]:
                if _in_range(n, rng):
                    n["pitch"] = min(127, max(0, n["pitch"] + payload))
        elif kind == "set_velocities":
            scoped = [n for n in t["notes"] if _in_range(n, rng)]
            scoped.sort(key=lambda n: (n["start"], n["pitch"]))
            every = int(payload.get("accent_every", 0) or 0)
            for i, n in enumerate(scoped, start=1):
                if every and i % every == 0:
                    n["velocity"] = float(payload.get("accent_velocity", s.accent_velocity))
                elif "velocity" in payload:
                    n["velocity"] = min(1.0, max(0.0, float(payload["velocity"])))
                elif every:
                    n["velocity"] = s.velocity
        elif kind == "set_cc_lane":
            ctl, pts = payload
            t["cc_lanes"] = [l for l in t["cc_lanes"] if l["controller"] != ctl]
            if pts:
                t["cc_lanes"].append({"controller": ctl, "points": pts})
        elif kind == "rename_track":
            if payload:
                t["name"] = payload
        t["notes"] = sorted(t["notes"], key=lambda n: (n["start"], n["pitch"]))
    if not any(k == "set_tempo_map" for k, *_ in prepared):
        materialise(piece)
    else:
        dedupe_cc_lanes(piece)
    return piece


def dedupe_cc_lanes(piece: dict) -> dict:
    """One lane per controller per track: the generated vibrato lane wins when vibrato is
    enabled, otherwise the last lane for that controller (e.g. an explicit set_cc_lane op)."""
    s = Settings.from_dict(piece["settings"])
    vib_ctl = int(s.vibrato.get("controller", 1)) if s.vibrato.get("enabled") else None
    for t in piece["tracks"]:
        by_ctl: dict[int, dict] = {}
        for lane in t["cc_lanes"]:
            ctl = lane["controller"]
            if ctl == vib_ctl and lane.get("generated"):
                by_ctl[ctl] = lane
            elif ctl == vib_ctl and ctl in by_ctl and by_ctl[ctl].get("generated"):
                continue
            else:
                by_ctl[ctl] = lane
        t["cc_lanes"] = [by_ctl[c] for c in sorted(by_ctl)]
    return piece


# ---------------------------------------------------------------- piece folders

def piece_root(config: dict | None = None, override: str | None = None) -> Path:
    cfg = config if config is not None else load_config()
    root = Path(override) if override else Path(str(cfg.get("piece_root", "D:/ai-music")))
    return root


def piece_dir(name: str, config: dict | None = None, override: str | None = None) -> Path:
    if not re.fullmatch(r"[A-Za-z0-9._-]+", name or ""):
        raise MusicError(f"bad piece name {name!r} (letters, digits, -, _, .)")
    return piece_root(config, override) / name


def slugify(text: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")[:48] or "piece"
    return slug


def save_piece(piece: dict, directory: Path, prompt: str = "") -> Path:
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "plan.json").write_text(json.dumps(piece, indent=1), encoding="utf-8")
    (directory / "settings.json").write_text(json.dumps(piece["settings"], indent=1), encoding="utf-8")
    (directory / f"{directory.name}.mid").write_bytes(write_midi(piece))
    if prompt:
        (directory / "prompt.txt").write_text(prompt + "\n", encoding="utf-8")
    return directory


def load_piece(directory: Path) -> dict:
    plan = directory / "plan.json"
    if plan.is_file():
        return json.loads(plan.read_text(encoding="utf-8"))
    mid = directory / f"{directory.name}.mid"
    if not mid.is_file():
        mids = sorted(directory.glob("*.mid"))
        if not mids:
            raise MusicError(f"no plan.json or .mid in {directory}")
        mid = mids[0]
    return read_midi(mid.read_bytes())


def snapshot(directory: Path) -> Path:
    """Copy current plan/MIDI into history/<timestamp>/ before an edit overwrites them."""
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    dest = directory / "history" / stamp
    dest.mkdir(parents=True, exist_ok=True)
    for name in ("plan.json", "settings.json", "prompt.txt"):
        src = directory / name
        if src.is_file():
            (dest / name).write_bytes(src.read_bytes())
    for mid in directory.glob("*.mid"):
        (dest / mid.name).write_bytes(mid.read_bytes())
    return dest


def create_piece(prompt: str, name: str | None = None, config: dict | None = None,
                 target: str | None = None, overrides: dict | None = None,
                 out_root: str | None = None, call=None, dry_run: bool = False) -> tuple[dict, Path]:
    config = config if config is not None else load_config()
    if not target:
        target = config.get("llm", {}).get("profile") or None
    piece = plan_from_prompt(prompt, config, target, overrides, call=call)
    directory = piece_dir(name or slugify(piece.get("title") or prompt), config, out_root)
    if directory.exists() and (directory / "plan.json").exists() and not dry_run:
        raise MusicError(f"{directory} already exists; edit it instead (hx music edit {directory.name} \"…\") or pick --name")
    if not dry_run:
        save_piece(piece, directory, prompt)
    return piece, directory


def edit_piece(name: str, prompt: str, config: dict | None = None, target: str | None = None,
               track_hint: str | None = None, range_hint: tuple[float, float] | None = None,
               out_root: str | None = None, call=None, dry_run: bool = False) -> tuple[dict, Path, list[dict]]:
    config = config if config is not None else load_config()
    if not target:
        target = config.get("llm", {}).get("profile") or None
    directory = piece_dir(name, config, out_root)
    if not directory.is_dir():
        raise MusicError(f"no piece {name!r} at {directory} (hx music list)")
    piece = load_piece(directory)
    if piece.get("settings") is None:
        piece["settings"] = resolved_settings(config).to_dict()
    ops = ops_from_prompt(prompt, piece, config, target, track_hint, range_hint, call=call)
    new_piece = apply_ops(piece, ops)
    hist = None
    if not dry_run:
        hist = snapshot(directory)
        save_piece(new_piece, directory, prompt)
    return new_piece, directory, ops


def promote(name: str, config: dict | None = None, force: bool = False) -> Path:
    """Explicit opt-in copy of a finished piece into the game: data/music/<name>/ in this repo."""
    import shutil
    config = config if config is not None else load_config()
    src = piece_dir(name, config)
    if not src.is_dir():
        raise MusicError(f"no piece {name!r} at {src}")
    dest = paths.repo_root() / str(config.get("promote_root", "../data/music")) / name
    dest = dest.resolve()
    if dest.exists() and any(dest.iterdir()) and not force:
        raise MusicError(f"{dest} already has files; pass --force to overwrite")
    dest.mkdir(parents=True, exist_ok=True)
    for f in sorted(src.iterdir()):
        if f.is_file() and f.name not in ("prompt.txt",):
            shutil.copy2(f, dest / f.name)
    return dest


def list_pieces(config: dict | None = None, override: str | None = None) -> list[dict]:
    root = piece_root(config, override)
    out = []
    if not root.is_dir():
        return out
    for d in sorted(p for p in root.iterdir() if p.is_dir()):
        try:
            piece = load_piece(d)
            out.append({"name": d.name, "title": piece.get("title", ""), "tracks": len(piece["tracks"]),
                        "notes": sum(len(t["notes"]) for t in piece["tracks"]),
                        "beats": round(piece_length_beats(piece), 2),
                        "tempo_bpm": piece["settings"].get("tempo_bpm")})
        except Exception as e:  # a half-written folder should not break listing
            out.append({"name": d.name, "title": f"(unreadable: {e})", "tracks": 0, "notes": 0, "beats": 0, "tempo_bpm": ""})
    return out


def _is_pcm16_wav(src: Path) -> bool:
    import wave as wavmod
    try:
        with wavmod.open(str(src), "rb") as w:
            return w.getsampwidth() == 2
    except (wavmod.Error, OSError):
        return False


def slice_wav(src: Path, chunk_s: float = 10.0, out_dir: Path | None = None,
              overlap_s: float = 0.0) -> list[tuple[float, Path]]:
    """Slice a PCM16 WAV into chunk_s pieces stepped by (chunk_s - overlap_s).

    Nota 0.62.3 crashes coreclr (deterministic AV, reproduced) when one transcription
    reads a long clip (144 s crashed even arrangement-trimmed; 10 s stereo is fine).
    Chunking at the file level is the workaround. With overlap_s > 0 consecutive
    chunks share audio so boundary notes get context from both sides; the caller
    drops notes starting in a chunk's overlap tail (keeping the next chunk's version).
    """
    import tempfile
    import wave as wavmod
    if not _is_pcm16_wav(src):
        raise MusicError(f"{src} is not a PCM16 WAV; decode it first (decode_to_wav)")
    if not (0.0 <= overlap_s < chunk_s):
        raise MusicError(f"overlap_s must be in [0, chunk_s), got {overlap_s} for chunk {chunk_s}")
    out_dir = out_dir or (Path(tempfile.gettempdir()) / "hx-music" / "chunks" / src.stem)
    out_dir.mkdir(parents=True, exist_ok=True)
    chunks: list[tuple[float, Path]] = []
    with wavmod.open(str(src), "rb") as r:
        params = r.getparams()
        sr = r.getframerate()
        frame_bytes = r.getnchannels() * r.getsampwidth()
        per_chunk = int(chunk_s * sr)
        step = int((chunk_s - overlap_s) * sr)
        total = r.getnframes()
        offset = 0
        i = 0
        while offset < total:
            r.setpos(offset)
            frames = r.readframes(min(per_chunk, total - offset))
            if not frames:
                break
            dst = out_dir / f"{src.stem}-{i:03d}.wav"
            with wavmod.open(str(dst), "wb") as w:
                w.setparams(params)
                w.writeframes(frames)
            chunks.append((offset / sr, dst))
            frames_read = len(frames) // frame_bytes
            if offset + frames_read >= total:
                break
            offset += step
            i += 1
    if not chunks:
        raise MusicError(f"{src} has no audio frames")
    return chunks


def decode_to_wav(src: Path, dst: Path) -> Path:
    """Decode an audio file to a 16-bit PCM WAV at its native rate (miniaudio).

    Needed because Nota 0.62.3 deterministically crashes (access violation in coreclr,
    reproduced 3x 2026-12-15, sw-uaob) when convert_audio_to_midi reads an MP3 clip;
    the same audio decoded to WAV converts fine. WAV inputs pass through untouched.
    """
    if src.suffix.lower() in (".wav", ".wave") and _is_pcm16_wav(src):
        return src
    try:
        import miniaudio
    except ImportError as e:
        raise MusicError("miniaudio is not installed (uv sync --project harness); cannot decode "
                         f"{src.suffix!r} to WAV") from e
    import wave as wavmod
    try:
        decoded = miniaudio.decode_file(str(src))
        frames = miniaudio.convert_frames(decoded.sample_format, decoded.nchannels, decoded.sample_rate,
                                          bytes(decoded.samples.tobytes()),
                                          miniaudio.SampleFormat.SIGNED16,
                                          decoded.nchannels, decoded.sample_rate)
    except Exception as e:
        raise MusicError(f"could not decode {src} to WAV: {type(e).__name__}: {e}") from e
    dst.parent.mkdir(parents=True, exist_ok=True)
    with wavmod.open(str(dst), "wb") as w:
        w.setnchannels(decoded.nchannels)
        w.setsampwidth(2)
        w.setframerate(decoded.sample_rate)
        w.writeframes(frames)
    return dst


def audio_duration_s(path: Path) -> float | None:
    """Duration via the WAV header or miniaudio; None when it cannot be read cheaply."""
    if path.suffix.lower() in (".wav", ".wave"):
        import wave as wavmod
        try:
            with wavmod.open(str(path), "rb") as w:
                return w.getnframes() / float(w.getframerate() or 1)
        except (wavmod.Error, OSError):
            return None
    try:
        import miniaudio
        info = miniaudio.get_file_info(str(path))
        return info.duration if info.duration and info.duration > 0 else None
    except Exception:
        return None


# ---------------------------------------------------------------- audio analysis (mimic support)
#
# Pure-Python (no numpy): energy-flux onset envelope + tempogram autocorrelation for tempo,
# bar-period folding for time signature, and a small radix-2 FFT for chroma. Deliberately
# heuristic — every estimate carries a confidence, and --tempo/--time-sig always win.

def _read_pcm16_mono(path: Path, target_sr: int = 22050, max_seconds: float = 240.0) -> tuple[list[float], int]:
    import wave as wavmod
    with wavmod.open(str(path), "rb") as w:
        nch, sw, sr, nframes = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        if sw != 2:
            raise MusicError(f"{path} is not PCM16 (sample width {sw}); decode it first (decode_to_wav)")
        raw = w.readframes(min(nframes, int(sr * max_seconds) + 1))
    import array
    vals = array.array("h")
    vals.frombytes(raw)
    mono = [vals[i] / 32768.0 for i in range(0, len(vals) - nch + 1, nch)] if nch > 1 else \
        [v / 32768.0 for v in vals]
    if sr > target_sr:
        step = max(1, sr // target_sr)
        dec = []
        for i in range(0, len(mono) - step + 1, step):
            dec.append(sum(mono[i:i + step]) / step)
        mono, sr = dec, sr // step
    return mono, sr


def _onset_envelope(samples: list[float], sr: int, hop: int = 256) -> tuple[list[float], float]:
    """Log-energy flux per hop (positive spectral-change proxy), lightly smoothed."""
    win = hop * 2
    rms: list[float] = []
    for i in range(0, max(0, len(samples) - win), hop):
        acc = 0.0
        for v in samples[i:i + win]:
            acc += v * v
        rms.append((acc / win) ** 0.5)
    env: list[float] = []
    prev = 0.0
    for r in rms:
        cur = math.log(r + 1e-9)
        env.append(max(0.0, cur - prev))
        prev = cur
    sm = []
    for i in range(len(env)):
        lo, hi = max(0, i - 1), min(len(env), i + 2)
        sm.append(sum(env[lo:hi]) / (hi - lo))
    mean = sum(sm) / len(sm) if sm else 0.0
    return [max(0.0, v - mean) for v in sm], sr / hop


def _autocorr_at(env: list[float], lag: int) -> float:
    n = len(env) - lag
    if n <= 0:
        return 0.0
    num = sum(env[i] * env[i + lag] for i in range(n))
    den_a = sum(v * v for v in env[:n]) ** 0.5
    den_b = sum(v * v for v in env[lag:lag + n]) ** 0.5
    return num / (den_a * den_b) if den_a > 0 and den_b > 0 else 0.0


def detect_tempo_and_timesig(path: Path, max_seconds: float = 120.0) -> dict:
    """Estimate (bpm, beats_per_bar) from the onset tempogram. Heuristic, with confidence."""
    samples, sr = _read_pcm16_mono(Path(path), max_seconds=max_seconds)
    env, fps = _onset_envelope(samples, sr)
    result = {"bpm": None, "confidence": 0.0, "beats_per_bar": 4, "beat_unit": 4,
              "time_sig_confidence": 0.0, "method": "onset-tempogram"}
    if len(env) < int(fps * 4):
        result["method"] = "too short to analyse"
        return result
    best = (0.0, None)
    scored: list[tuple[float, float]] = []
    bpm = 40.0
    while bpm <= 240.0:
        lag = int(round(60.0 * fps / bpm))
        if lag >= 2:
            v = _autocorr_at(env, lag)
            weight = 1.12 if 80.0 <= bpm <= 170.0 else 1.0     # mild prior against octave extremes
            scored.append((v * weight, bpm))
            if v * weight > best[0]:
                best = (v * weight, bpm)
        bpm += 0.5
    if best[1] is None or best[0] < 0.05:
        return result
    # Parabolic refinement around the winning lag.
    lag0 = int(round(60.0 * fps / best[1]))
    y0, y1, y2 = _autocorr_at(env, max(1, lag0 - 1)), _autocorr_at(env, lag0), _autocorr_at(env, lag0 + 1)
    shift = 0.5 * (y0 - y2) / (y0 - 2 * y1 + y2) if (y0 - 2 * y1 + y2) != 0 else 0.0
    est_bpm = 60.0 * fps / (lag0 + shift) if lag0 + shift > 0 else best[1]
    second = max((s for s, b in scored if abs(b - best[1]) > 3.0), default=0.0)
    result["bpm"] = round(est_bpm, 1)
    result["confidence"] = round(min(1.0, best[0] * (1.0 + max(0.0, best[0] - second))), 3)
    # Time signature: fold the onset envelope at k beats per bar; the true meter shows the
    # strongest accent pattern (variance across phase bins, downbeat bin strongest).
    beat_frames = 60.0 * fps / est_bpm
    priors = {2: 0.9, 3: 1.05, 4: 1.1, 5: 0.8, 6: 0.95, 7: 0.7, 8: 0.7}
    sig_scores: dict[int, float] = {}
    for k, prior in priors.items():
        bins = [0.0] * k
        counts = [0] * k
        for i, v in enumerate(env):
            b = int(i / beat_frames) % k
            bins[b] += v
            counts[b] += 1
        means = [bins[i] / counts[i] if counts[i] else 0.0 for i in range(k)]
        m = sum(means) / k
        var = (sum((x - m) ** 2 for x in means) / k) ** 0.5
        sig_scores[k] = (var / m if m > 0 else 0.0) * prior
    ranked = sorted(sig_scores.items(), key=lambda kv: -kv[1])
    result["beats_per_bar"] = ranked[0][0]
    ratio = ranked[0][1] / ranked[1][1] if len(ranked) > 1 and ranked[1][1] > 0 else 1.0
    result["time_sig_confidence"] = round(min(1.0, max(0.0, (ratio - 1.0) * 2.0)), 3)
    result["time_sig_scores"] = {str(k): round(v, 3) for k, v in sorted(sig_scores.items())}
    return result


_FFT_TWIDDLES: dict[int, list[complex]] = {}


def _fft_mag(samples: list[float]) -> list[float]:
    n = len(samples)
    if n not in _FFT_TWIDDLES:
        _FFT_TWIDDLES[n] = [complex(math.cos(-2 * math.pi * k / n), math.sin(-2 * math.pi * k / n))
                            for k in range(n // 2)]
    tw = _FFT_TWIDDLES[n]
    a = [complex(v, 0.0) for v in samples]
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            a[i], a[j] = a[j], a[i]
    length = 2
    while length <= n:
        half = length // 2
        step = n // length
        for i in range(0, n, length):
            for k in range(half):
                w = tw[k * step]
                u = a[i + k]
                v = a[i + k + half] * w
                a[i + k] = u + v
                a[i + k + half] = u - v
        length *= 2
    return [abs(x) for x in a[:n // 2]]


def audio_chroma(path: Path, max_seconds: float = 120.0) -> list[float]:
    """Pitch-class energy profile of a WAV (12 bins, magnitude-weighted, silence-skipped)."""
    samples, sr = _read_pcm16_mono(Path(path), max_seconds=max_seconds)
    win, hop = 4096, sr // 4
    window = [0.5 - 0.5 * math.cos(2 * math.pi * i / win) for i in range(win)]
    chroma = [0.0] * 12
    frames_rms = []
    spans = []
    for start in range(0, max(0, len(samples) - win), hop):
        seg = samples[start:start + win]
        rms = (sum(v * v for v in seg) / win) ** 0.5
        spans.append((seg, rms))
        frames_rms.append(rms)
    if not frames_rms:
        return chroma
    thresh = sorted(frames_rms)[len(frames_rms) // 2] * 0.5
    for seg, rms in spans:
        if rms < thresh or rms == 0:
            continue
        mag = _fft_mag([seg[i] * window[i] for i in range(win)])
        for b in range(1, len(mag)):
            f = b * sr / win
            if f < 27.5 or f > 4186.0:
                continue
            midi = int(round(69 + 12 * math.log2(f / 440.0)))
            chroma[midi % 12] += mag[b]
    total = sum(chroma)
    return [c / total for c in chroma] if total > 0 else chroma


def pitch_class_hist(piece: dict) -> list[float]:
    hist = [0.0] * 12
    for t in piece["tracks"]:
        for n in t["notes"]:
            hist[int(n["pitch"]) % 12] += float(n["length"]) * float(n.get("velocity", 0.8))
    total = sum(hist)
    return [h / total for h in hist] if total > 0 else hist


def _cosine(a: list[float], b: list[float]) -> float:
    num = sum(x * y for x, y in zip(a, b))
    da = sum(x * x for x in a) ** 0.5
    db = sum(y * y for y in b) ** 0.5
    return num / (da * db) if da > 0 and db > 0 else 0.0


def audio_onset_times(path: Path, max_seconds: float = 240.0) -> list[float]:
    samples, sr = _read_pcm16_mono(Path(path), max_seconds=max_seconds)
    env, fps = _onset_envelope(samples, sr)
    if not env:
        return []
    mean = sum(env) / len(env)
    std = (sum((v - mean) ** 2 for v in env) / len(env)) ** 0.5
    thresh = mean + 0.8 * std
    times: list[float] = []
    last = -10
    for i in range(1, len(env) - 1):
        if env[i] > thresh and env[i] >= env[i - 1] and env[i] >= env[i + 1] and i - last >= max(1, int(fps * 0.05)):
            times.append(i / fps)
            last = i
    return times


def similarity_metrics(audio_path: Path, piece: dict) -> dict:
    """Deterministic mimic quality metrics: chroma cosine, onset alignment F1, duration ratio."""
    s = Settings.from_dict(piece["settings"])
    sec_per_beat = 60.0 / s.tempo_bpm
    note_onsets = sorted(n["start"] * sec_per_beat for t in piece["tracks"] for n in t["notes"])
    audio_onsets = audio_onset_times(Path(audio_path))
    tol = 0.12
    matched = 0
    used = [False] * len(audio_onsets)
    j = 0
    for t in note_onsets:
        while j < len(audio_onsets) and audio_onsets[j] < t - tol:
            j += 1
        k = j
        hit = False
        while k < len(audio_onsets) and audio_onsets[k] <= t + tol:
            if not used[k]:
                used[k] = True
                hit = True
                break
            k += 1
        matched += 1 if hit else 0
    precision = matched / len(note_onsets) if note_onsets else 0.0
    recall = matched / len(audio_onsets) if audio_onsets else 0.0
    f1 = 2 * precision * recall / (precision + recall) if (precision + recall) > 0 else 0.0
    chroma_cos = _cosine(audio_chroma(Path(audio_path)), pitch_class_hist(piece))
    dur_audio = audio_duration_s(Path(audio_path))
    dur_piece = piece_length_beats(piece) * sec_per_beat
    pitches = sorted(n["pitch"] for t in piece["tracks"] for n in t["notes"])
    # Multi-stem transcriptions legitimately stack several notes on one audio onset, so
    # per-note precision has a structural ceiling of audio_onsets/notes (708 notes vs
    # 287 onsets caps it at 0.405). Onset *coverage* (fraction of audio onsets explained
    # by >=1 note; equals recall under the 1:1 greedy match) is the primary metric.
    return {"chroma_cosine": round(chroma_cos, 3),
            "onset_coverage": round(recall, 3), "onset_recall": round(recall, 3),
            "onset_precision": round(precision, 3),
            "precision_ceiling": round(min(1.0, len(audio_onsets) / len(note_onsets)), 3) if note_onsets else 0.0,
            "onset_f1": round(f1, 3),
            "duration_audio_s": round(dur_audio, 2) if dur_audio else None,
            "duration_piece_s": round(dur_piece, 2),
            "duration_ratio": round(dur_piece / dur_audio, 3) if dur_audio else None,
            "notes": len(note_onsets), "audio_onsets": len(audio_onsets),
            "pitch_median": pitches[len(pitches) // 2] if pitches else None,
            "pitch_min": pitches[0] if pitches else None, "pitch_max": pitches[-1] if pitches else None}


def similarity_verdict(metrics: dict, config: dict, target: str | None = None, call=None) -> dict:
    """Local-LLM verdict over the deterministic metrics (metrics are always kept either way)."""
    call = call or (lambda messages: _default_llm(target, messages, config))
    system = ("You judge whether a MIDI transcription matches its source recording, from "
              "computed metrics only (you cannot hear the audio). Output JSON only: "
              "{\"verdict\": \"similar\"|\"divergent\"|\"uncertain\", \"confidence\": 0..1, "
              "\"reasons\": [short strings]}. chroma_cosine near 1 = same pitch classes; "
              "onset_coverage near 1 = nearly every audio onset is explained by a note (primary timing metric); "
              "onset_precision is capped by precision_ceiling on multi-stem pieces — judge it relative to that cap, "
              "not against 1; duration_ratio near 1 = same length.")
    try:
        raw = call([{"role": "system", "content": system},
                    {"role": "user", "content": f"Metrics: {json.dumps(metrics)}"}])
    except Exception as e:
        return {"verdict": "metrics-only", "confidence": 0.0, "reasons": [f"LLM unavailable: {e}"],
                "metrics": metrics}
    if isinstance(raw, dict) and raw.get("verdict") in ("similar", "divergent", "uncertain"):
        return {**raw, "metrics": metrics}
    return {"verdict": "metrics-only", "confidence": 0.0,
            "reasons": ["LLM reply was not a verdict object"], "metrics": metrics}


_STEM_PRIORITY = {"vocals": 0, "melody (mix)": 1, "other": 2, "bass": 3, "drums": 9}
_REGISTER_GATES = {"bass": (None, 55), "vocals": (50, None)}   # (min_pitch, max_pitch) inclusive


def dedupe_and_gate_tracks(tracks: list[dict], bpm: float) -> tuple[list[dict], dict]:
    """Post-transcription cleanup (sw-hw72 #2), measured on LoM: register-gate per stem
    (Bass notes above 55 and Vocals below 50 are usually leakage) and drop cross-stem
    duplicates (same pitch, onsets within 0.12 s — htdemucs leakage/doubling; keep the
    highest-priority stem's note, tie-break higher velocity). Returns (tracks, stats)."""
    stats = {"gated_out": 0, "deduped_out": 0}
    sec_per_beat = 60.0 / float(bpm or 120.0)
    gated = []
    for t in tracks:
        name = str(t.get("name", ""))
        lo_hi = _REGISTER_GATES.get(name.lower())
        notes = []
        for n in t["notes"]:
            if lo_hi:
                lo, hi = lo_hi
                if (lo is not None and n["pitch"] < lo) or (hi is not None and n["pitch"] > hi):
                    stats["gated_out"] += 1
                    continue
            notes.append(n)
        gated.append({**t, "notes": notes})
    flat = []
    for ti, t in enumerate(gated):
        prio = _STEM_PRIORITY.get(t["name"].lower(), 5)
        for n in t["notes"]:
            flat.append((n["start"] * sec_per_beat, n["pitch"], prio, -float(n.get("velocity", 0.8)), ti, id(n)))
    flat.sort()
    keep_ids: set[int] = set()
    i = 0
    while i < len(flat):
        j = i
        cluster = []
        while j < len(flat) and flat[j][0] - flat[i][0] <= 0.12:
            cluster.append(flat[j])
            j += 1
        by_pitch: dict[int, list] = {}
        for item in cluster:
            by_pitch.setdefault(item[1], []).append(item)
        for pitch, items in by_pitch.items():
            items.sort(key=lambda x: (x[2], x[3]))
            keep_ids.add(items[0][5])
            stats["deduped_out"] += len(items) - 1
        i = j
    out = []
    for t in gated:
        out.append({**t, "notes": [n for n in t["notes"] if id(n) in keep_ids]})
    return out, stats


def detect_tempo_from_onsets(onset_times_s: list[float]) -> dict:
    """Tempo from transcribed note onsets (impulse-train tempogram) — the second opinion
    to the audio onset tempogram (sw-hw72 #5). Onsets are already segmented per-note, so
    this is sharper than the raw-audio estimate on clean material."""
    result = {"bpm": None, "confidence": 0.0, "method": "note-onset-tempogram"}
    if len(onset_times_s) < 16:
        return result
    dur = max(onset_times_s)
    fps = 100.0
    env = [0.0] * int(dur * fps) + [1]
    for t in onset_times_s:
        env[min(len(env) - 1, int(round(t * fps)))] = 1.0
    # Smooth: basic-pitch timings jitter by tens of ms, which destroys bin-exact
    # autocorrelation at the true period (measured: 0.195 at lag 0.5 s vs 0.274 at 1.0 s).
    for _ in range(3):
        env = [(env[max(0, i - 1)] + 2 * env[i] + env[min(len(env) - 1, i + 1)]) / 4.0
               for i in range(len(env))]
    best = (0.0, None)
    bpm = 40.0
    while bpm <= 240.0:
        lag = int(round(60.0 * fps / bpm))
        if lag >= 2:
            v = _autocorr_at(env, lag)
            w = v * (1.12 if 80.0 <= bpm <= 170.0 else 1.0)
            if w > best[0]:
                best = (w, bpm)
        bpm += 0.5
    if best[1] is None:
        return result
    result["bpm"] = round(best[1], 1)
    result["confidence"] = round(min(1.0, best[0]), 3)
    return result


def retime_piece(piece: dict, new_bpm: float) -> dict:
    """Rescale a piece's beat positions from its current tempo to new_bpm (timing in
    seconds is preserved; note lengths/starts scale by old/new). Tempo map is dropped."""
    import copy as _copy
    piece = _copy.deepcopy(piece)
    old = float(piece["settings"]["tempo_bpm"])
    if old == float(new_bpm):
        return piece
    scale = old / float(new_bpm)
    for t in piece["tracks"]:
        for n in t["notes"]:
            n["start"] *= scale
            n["length"] *= scale
        for lane in t.get("cc_lanes", []):
            for p in lane["points"]:
                p["beat"] *= scale
    piece["tempo_map"] = []
    s = Settings.from_dict(piece["settings"]).merge({"tempo_bpm": float(new_bpm)})
    piece["settings"] = s.to_dict()
    return piece


def piece_from_tracks(title: str, tracks: list[dict], tempo_bpm: float, s: Settings,
                      beats_per_bar: int | None = None, beat_unit: int | None = None) -> dict:
    """A piece from transcribed tracks ([{name, notes, cc_lanes}], absolute beats)."""
    plan = {"title": title, "tracks": [{"name": t["name"], "instrument_hint": t.get("instrument_hint", s.instrument_hint),
                                        "notes": t["notes"], "cc_lanes": t.get("cc_lanes", [])}
                                       for t in tracks if t["notes"]]}
    if not plan["tracks"]:
        raise MusicError("transcription produced no notes")
    over = {"tempo_bpm": float(tempo_bpm)}
    if beats_per_bar:
        over["beats_per_bar"] = int(beats_per_bar)
    if beat_unit:
        over["beat_unit"] = int(beat_unit)
    return validate_piece(plan, s.merge(over))


def piece_from_transcription(title: str, track_name: str, notes: list[dict], cc_lanes: list[dict],
                             tempo_bpm: float, s: Settings) -> dict:
    """A piece from transcribed notes (already absolute beats): one track, settings resolved by caller."""
    return piece_from_tracks(title, [{"name": track_name, "notes": notes, "cc_lanes": cc_lanes}],
                             tempo_bpm, s)


def summarise(piece: dict) -> dict:
    s = piece["settings"]
    return {"title": piece.get("title"), "tempo_bpm": s.get("tempo_bpm"), "key": f"{s.get('key_root')} {s.get('key_mode')}",
            "time_signature": f"{s.get('beats_per_bar')}/{s.get('beat_unit')}", "length_beats": round(piece_length_beats(piece), 2),
            "tempo_map": piece.get("tempo_map", []),
            "tracks": [{"name": t["name"], "instrument_hint": t.get("instrument_hint", ""), "notes": len(t["notes"]),
                        "pitch_min": min((n["pitch"] for n in t["notes"]), default=None),
                        "pitch_max": max((n["pitch"] for n in t["notes"]), default=None),
                        "cc_lanes": [l["controller"] for l in t["cc_lanes"]]} for t in piece["tracks"]]}
