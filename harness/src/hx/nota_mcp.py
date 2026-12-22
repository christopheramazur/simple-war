"""Nota MCP driver: apply a stored piece plan to the live Nota session (optional, opt-in).

Nota ships a built-in MCP server ("AI control (optional)" in Preferences; loopback streamable
HTTP at http://127.0.0.1:3900/). The harness's file core (hx/music.py) stays authoritative — this
driver only replays a finished plan there: create tracks with a matched instrument kind, write
the clips' notes and CC lanes, set tempo/time signature (or the master tempo lane), and optionally
export the master. It refuses cleanly when Nota/MCP is not up; it never launches the GUI.

Transport is injectable for tests: transport(url, body_dict, headers) -> (headers_dict, text).
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

from hx import music

PROTOCOL = "2024-11-05"


def _urllib_transport_factory(timeout: float):
    def transport(url, body, headers):
        req = urllib.request.Request(url, data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json",
                                              "Accept": "application/json, text/event-stream", **headers})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return dict(r.headers), r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return dict(e.headers or {}), e.read().decode("utf-8", "replace")
    return transport


def _urllib_transport(url, body, headers):
    return _urllib_transport_factory(60.0)(url, body, headers)


def installed_exe(configured: str = "") -> Path | None:
    """The Nota app: the configured path first, else Nota.App.exe on PATH."""
    if configured and Path(configured).is_file():
        return Path(configured)
    found = shutil.which("Nota.App.exe") or shutil.which("Nota.exe") or shutil.which("nota")
    return Path(found) if found else None


def process_memory_mib() -> int | None:
    """Largest Nota.App.exe working set (MiB), or None when not running."""
    try:
        out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq Nota.App.exe", "/NH"],
                             capture_output=True, text=True, timeout=15).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    best = None
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[-1] == "K":
            try:
                mib = int(parts[-2].replace(",", "")) // 1024
            except ValueError:
                continue
            best = mib if best is None else max(best, mib)
    return best


def process_running() -> bool:
    try:
        out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq Nota.App.exe", "/NH"],
                             capture_output=True, text=True, timeout=15).stdout
    except (OSError, subprocess.SubprocessError):
        return False
    return "Nota.App.exe" in out


def settings_mcp_state(settings_path: Path | None = None) -> tuple[bool | None, int | None]:
    """(McpEnabled, McpPort) peeked read-only from %APPDATA%/Nota/settings.json; (None, None) unreadable."""
    path = settings_path or Path(os.environ.get("APPDATA", "")) / "Nota" / "settings.json"
    try:
        d = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None, None
    return (bool(d["McpEnabled"]) if "McpEnabled" in d else None,
            int(d["McpPort"]) if "McpPort" in d else None)


def _parse_rpc(text: str) -> dict:
    """Streamable HTTP may answer with plain JSON or an SSE stream of data: lines."""
    text = (text or "").strip()
    if text.startswith("{"):
        return json.loads(text)
    found = {}
    for line in text.splitlines():
        if line.startswith("data:"):
            payload = line[5:].strip()
            if payload.startswith("{"):
                try:
                    obj = json.loads(payload)
                except json.JSONDecodeError:
                    continue
                if isinstance(obj, dict) and ("result" in obj or "error" in obj):
                    found = obj
    return found


def _header(headers: dict, name: str) -> str:
    for k, v in (headers or {}).items():
        if k.lower() == name.lower():
            return str(v)
    return ""


class NotaMcpError(RuntimeError):
    pass


class NotaMcp:
    def __init__(self, url: str = "http://127.0.0.1:3900/", transport=None, timeout: float = 60.0):
        self.url = url.rstrip("/") + "/"
        self.transport = transport or _urllib_transport_factory(timeout)
        self.session_id = ""
        self._next_id = 0

    def _send(self, method: str, params: dict | None = None, notify: bool = False) -> dict:
        self._next_id += 1
        body = {"jsonrpc": "2.0", "method": method}
        if not notify:
            body["id"] = self._next_id
        if params is not None:
            body["params"] = params
        headers = {}
        if self.session_id:
            headers["Mcp-Session-Id"] = self.session_id
        try:
            resp_headers, text = self.transport(self.url, body, headers)
        except Exception as e:
            raise NotaMcpError(
                f"cannot reach Nota MCP at {self.url} ({type(e).__name__}: {e}). "
                "Open Nota, enable AI control (Preferences), and retry.") from e
        sid = _header(resp_headers, "Mcp-Session-Id")
        if sid:
            self.session_id = sid
        if notify:
            return {}
        rpc = _parse_rpc(text)
        if "error" in rpc and rpc["error"]:
            raise NotaMcpError(f"Nota MCP {method} failed: {rpc['error']}")
        return rpc.get("result") or {}

    def initialize(self) -> dict:
        result = self._send("initialize", {"protocolVersion": PROTOCOL, "capabilities": {},
                                           "clientInfo": {"name": "hx-music", "version": "1"}})
        self._send("notifications/initialized", notify=True)
        return result

    def call_tool(self, name: str, arguments: dict):
        result = self._send("tools/call", {"name": name, "arguments": arguments})
        if result.get("isError"):
            raise NotaMcpError(f"Nota tool {name} failed: {json.dumps(result)[:300]}")
        contents = result.get("content") or []
        texts = [c.get("text", "") for c in contents if isinstance(c, dict) and c.get("type", "text") == "text"]
        joined = "\n".join(t for t in texts if t)
        try:
            return json.loads(joined) if joined else result.get("structuredContent")
        except json.JSONDecodeError:
            return joined or result.get("structuredContent")

    def list_tools(self) -> list[str]:
        result = self._send("tools/list", {})
        return [t.get("name", "") for t in result.get("tools", []) if isinstance(t, dict)]


# Hint keyword -> preferred kind-name substrings, in order. Nota's built-ins are synths, not
# orchestral instruments ("violin" -> the physical-modelling synth is the closest bowed-string
# stand-in); --instrument-kind on `hx music drive` overrides all of this.
_HINT_SYNONYMS = {
    "violin": ["physical", "sampler"], "viola": ["physical", "sampler"],
    "cello": ["physical", "sampler"], "string": ["physical", "sampler"],
    "bowed": ["physical", "sampler"], "fiddle": ["physical", "sampler"],
    "piano": ["keys", "physical"], "keyboard": ["keys"], "keys": ["keys"],
    "drum": ["drum rack", "rhythm"], "percussion": ["drum rack", "rhythm"],
    "choir": ["consort"], "voice": ["consort"], "vocal": ["consort"],
    "pad": ["aurora", "volt"], "lead": ["volt", "operator"],
}


def choose_instrument_kind(kinds: list[dict], hint: str) -> tuple[int | None, str]:
    """kinds: [{kind|id, name}]. Exact/substring match on the hint, then synonyms, else the first kind."""
    if not kinds:
        return None, "Nota returned no instrument kinds"
    want = (hint or "").strip().lower()
    if want:
        for k in kinds:
            if str(k.get("name", "")).lower() == want:
                return int(k.get("kind", k.get("id"))), f"exact match for {hint!r}"
        for k in kinds:
            name = str(k.get("name", "")).lower()
            if want in name or name in want:
                return int(k.get("kind", k.get("id"))), f"name contains {hint!r}"
        for keyword, preferred in _HINT_SYNONYMS.items():
            if keyword in want:
                for pref in preferred:
                    for k in kinds:
                        if pref in str(k.get("name", "")).lower():
                            return int(k.get("kind", k.get("id"))), \
                                f"{hint!r} -> {k.get('name')!r} via synonym {keyword!r}"
    k0 = kinds[0]
    return int(k0.get("kind", k0.get("id"))), f"no kind matched {hint!r}; using first kind {k0.get('name')!r}"


# General MIDI program -> factory preset, for tracks that carry a program (hx music --score pieces).
GM_PRESETS = {0: "mosaic/Felt Piano Bright", 4: "keys/Mk I Stage", 8: "physical/Glockenspiel", 9: "physical/Glockenspiel",
              11: "physical/Vibraphone", 12: "physical/Marimba", 14: "physical/Tubular", 19: "volt/Organ Tone",
              24: "mosaic/Nylon Guitar", 32: "bass/Finger Bass", 33: "bass/Finger Bass", 36: "bass/Funk Slap",
              38: "volt/Acid Bass", 39: "volt/Acid Bass", 40: "twin/Solo Viola", 41: "twin/Solo Viola",
              42: "twin/Bowed Cello", 43: "twin/Bowed Cello", 44: "twin/Slow Violins", 45: "twin/Pizzicato",
              46: "physical/Harp Pluck", 47: "physical/Membrane", 48: "twin/Ensemble Strings", 49: "twin/Slow Violins",
              50: "volt/String Machine", 52: "volt/Choir Pad", 56: "twin/Brass Section", 57: "twin/Mellow Brass",
              58: "twin/Mellow Brass", 60: "twin/Soft Horns", 61: "twin/Brass Section", 62: "pentad/Poly Brass",
              68: "operator/Reed Lead", 69: "operator/Reed Lead", 70: "pentad/Sub Drone", 71: "operator/Reed Lead",
              73: "monolith/Soft Flute", 75: "physical/Pan Flute", 80: "twin/Square Lead", 81: "volt/Bright Saw Lead",
              87: "bass/Acid 303", 88: "twin/Dark Ambient Pad", 89: "volt/Warm Pad", 95: "pentad/Sweep Pad",
              110: "twin/Solo Viola", 116: "physical/Membrane", 117: "physical/Membrane", 118: "physical/Sub Thump"}


def preset_for_program(presets: list[dict], program) -> tuple[str | None, str, int | None]:
    want = GM_PRESETS.get(program)
    p = next((p for p in presets if isinstance(p, dict) and p.get("id") == want), None)
    return (want, f"General MIDI {program}", p.get("builtinKind")) if p else (None, "", None)


def choose_preset(presets: list[dict], hint: str) -> tuple[str | None, str, int | None]:
    """Best factory-preset (id, why, builtin_kind) for an instrument hint, or (None, why, None).

    Kinds alone sound wrong (Nota Physical's init patch is a mallet/marimba — live bug:
    a "violin" piece that sounded like a xylophone). Score instrument presets by name:
    literal hint stem (violin -> "Slow Violins") > close bowed relatives (viola, bowed)
    > generic strings. Category "Strings" breaks ties toward bowed presets.
    """
    cands = [p for p in presets if isinstance(p, dict) and p.get("isInstrument")]
    if not cands:
        return None, "no factory instrument presets listed", None
    want = (hint or "").strip().lower()
    if not want:
        return None, "no instrument hint", None
    stem = want.rstrip("s")
    relatives = {"violin": ["viola", "bowed", "string ensemble", "strings"],
                 "viola": ["violin", "bowed", "string ensemble", "strings"],
                 "cello": ["bowed", "strings"], "fiddle": ["violin", "viola", "bowed"],
                 "string": ["strings", "ensemble"], "strings": ["ensemble"],
                 "drums": ["percussion", "drum"], "drum": ["percussion", "drum"],
                 "bass": ["bass"], "vocals": ["choir", "voices", "vocal"],
                 "vocal": ["choir", "voices"], "voice": ["choir", "voices"],
                 "french horn": ["horn", "brass"], "horn": ["horn", "brass"],
                 "acoustic piano": ["piano", "keys"], "piano": ["keys", "piano"]}
    wanted = relatives.get(want, [want])

    def name_score(p: dict) -> int:
        name = str(p.get("displayName", "")).lower()
        if stem and stem in name:
            return 100
        s = 0
        for i, rel in enumerate(wanted):
            if rel in name:
                s = max(s, 60 - i * 10)
        # Category match (e.g. hint "drums" -> category "Percussion", "bass" -> "Bass"):
        # weaker than a name hit, stronger than nothing.
        cat = str(p.get("category", "")).lower()
        if stem and stem in cat:
            s = max(s, 50)
        else:
            for i, rel in enumerate(wanted):
                if rel in cat:
                    s = max(s, 45 - i * 5)
        return s

    def score(p: dict) -> tuple[int, int, int]:
        cat = str(p.get("category", "")).lower()
        return (name_score(p), 1 if "string" in cat else 0, -int(p.get("builtinKind", 0) or 0))

    best = max(cands, key=score)
    if name_score(best) <= 0:
        return None, f"no factory preset matched {hint!r}", None
    return (str(best.get("id")), f"{best.get('displayName')!r} scored {score(best)[0]} for {hint!r}",
            int(best["builtinKind"]) if best.get("builtinKind") is not None else None)


MIMIC_CHUNK_S = 10.0   # Nota 0.62.3 crashes coreclr transcribing long clips (144 s even
                       # arrangement-trimmed; 10 s stereo proven fine, sw-uaob). Chunked.


STEM_NAMES = ("Drums", "Bass", "Other", "Vocals")   # separate_stems order (IClipAi.ApplyStems)


def _chunk_audio_clip(client: NotaMcp, path: Path) -> tuple[int, int]:
    """Chunk file -> (audio track id, arrangement clip index), placed at beat 0."""
    audio_track = int(client.call_tool("add_audio_track", {}))
    ok = client.call_tool("add_session_audio_file",
                          {"trackId": audio_track, "scene": 0, "path": str(path)})
    if ok is False:
        raise NotaMcpError(f"Nota refused the audio file {path!r} (want WAV/FLAC/MP3)")
    clip_index = int(client.call_tool("session_slot_to_arrangement",
                                       {"trackId": audio_track, "scene": 0, "startBeat": 0.0}))
    return audio_track, clip_index


def _convert_clip(client: NotaMcp, audio_track: int, clip_index: int, mode: str) -> dict:
    """convert_audio_to_midi + readback for one arrangement audio clip."""
    converted = client.call_tool("convert_audio_to_midi",
                                 {"trackId": audio_track, "clipIndex": clip_index, "mode": mode}) or {}
    if not isinstance(converted, dict):
        raise NotaMcpError(f"convert_audio_to_midi returned {converted!r}, expected a result object")
    midi_track = converted.get("trackId", converted.get("TrackId"))
    midi_clip = converted.get("clipIndex", converted.get("ClipIndex", 0))
    if midi_track is None:
        raise NotaMcpError(f"convert_audio_to_midi returned no track id: {converted!r}")
    midi_track, midi_clip = int(midi_track), int(midi_clip)
    raw_notes = client.call_tool("get_clip_notes", {"trackId": midi_track, "clipIndex": midi_clip}) or []
    offset = 0.0
    ov = client.call_tool("get_overview", {}) or {}
    for t in ov.get("tracks", []) if isinstance(ov, dict) else []:
        if t.get("id") == midi_track:
            for clip in t.get("clips", []):
                if clip.get("index") == midi_clip:
                    offset = float(clip.get("startBeat", 0.0))
    lanes = client.call_tool("get_clip_controllers",
                             {"trackId": midi_track, "clipIndex": midi_clip}) or []
    return {"audio_track": audio_track, "midi_track": midi_track, "midi_clip": midi_clip,
            "notes": [n for n in raw_notes if isinstance(n, dict)],
            "lanes": [l for l in lanes if isinstance(l, dict) and l.get("points")],
            "offset_beats": offset}


def _transcribe_chunk(client: NotaMcp, path: Path, mode: str) -> dict:
    """One chunk file -> converted readback (see _convert_clip)."""
    audio_track, clip_index = _chunk_audio_clip(client, path)
    return _convert_clip(client, audio_track, clip_index, mode)


def _accumulate(group: dict, got: dict, offset_s: float, sec_per_beat: float,
                skip_from_s: float | None = None, stats: dict | None = None) -> None:
    """Add one chunk's notes in seconds; notes starting at/after skip_from_s (the next
    chunk's overlap region, where that chunk has full context) are dropped and counted."""
    base_s = offset_s + got["offset_beats"] * sec_per_beat
    for n in got["notes"]:
        start_s = base_s + float(n.get("start", 0.0)) * sec_per_beat
        if skip_from_s is not None and start_s >= skip_from_s - 1e-6:
            if stats is not None:
                stats["boundary_dropped"] = stats.get("boundary_dropped", 0) + 1
            continue
        group["notes_s"].append({"pitch": int(n["pitch"]), "start_s": start_s,
                                 "length_s": float(n.get("length", 1.0)) * sec_per_beat,
                                 "velocity": float(n.get("velocity", 0.8))})
    for lane in got["lanes"]:
        ctl = int(lane.get("ctl", 1))
        pts = [{"beat_s": base_s + float(p.get("beat", 0.0)) * sec_per_beat,
                "value": int(round(float(p.get("value", 0.0)) * 127))}
               for p in lane["points"] if isinstance(p, dict)
               and (skip_from_s is None or base_s + float(p.get("beat", 0.0)) * sec_per_beat < skip_from_s - 1e-6)]
        if pts:
            group["lanes_s"].setdefault(ctl, []).extend(pts)


def _new_group() -> dict:
    return {"notes_s": [], "lanes_s": {}, "midi_tracks": []}


def mimic_audio(audio_path: str, client: NotaMcp | None = None, mode: str = "melody",
                tempo_bpm: float | None = None, dry_run: bool = False,
                remove_tracks: bool = False, chunk_s: float = MIMIC_CHUNK_S,
                stems: bool = True, drums_pitched: bool = False, overlap_s: float = 2.0,
                apply_tempo_to_project: bool = False, mix_melody: bool = True) -> dict:
    """Transcribe an audio file to editable notes via Nota's AI models.

    Preflights (fail before touching the project): basic-pitch always; htdemucs when
    stems=True — only the user can install them (Settings -> Downloads -> AI Models).
    Transcription runs in <=chunk_s file slices (a long single clip deterministically
    crashes Nota 0.62.3's coreclr — reproduced; 10 s stereo is proven safe). With
    stems, each chunk is separated (drums/bass/other/vocals) and every stem is
    transcribed (drums in harmony mode, the rest in `mode`); without, the chunk is
    transcribed directly. Notes accumulate in seconds across chunks and return as
    absolute beats at the effective tempo, grouped as `tracks` (per-stem when stems)
    plus a flattened `notes` for compatibility. Afterwards carrier/stem audio tracks
    and surplus MIDI tracks are removed and each kept track's clip is rewritten with
    its merged notes (unless remove_tracks, which removes the kept tracks too).
    """
    if mode not in ("melody", "harmony"):
        raise NotaMcpError(f"mode must be 'melody' or 'harmony', got {mode!r}")
    client = client or NotaMcp()
    client.initialize()
    models = client.call_tool("list_ai_models", {}) or []
    by_id = {m.get("id"): m for m in models if isinstance(m, dict)}
    bp = by_id.get("basic-pitch")
    if bp is None or not bp.get("installed"):
        size = bp.get("downloadMb") if bp else "?"
        raise NotaMcpError(
            f"Nota's basic-pitch model isn't installed (download {size} MB): install it in Nota "
            "Preferences -> Downloads -> AI Models ('Convert to MIDI'), then re-run. No tracks were created.")
    if stems:
        ht = by_id.get("htdemucs")
        if ht is None or not ht.get("installed"):
            size = ht.get("downloadMb") if ht else "?"
            raise NotaMcpError(
                f"Nota's htdemucs (stems) model isn't installed (download {size} MB): install it in Nota "
                "Preferences -> Downloads -> AI Models ('Separate Stems'), then re-run — or pass "
                "--no-stems for the single-track path. No tracks were created.")
    overview = client.call_tool("get_overview", {}) or {}
    project_bpm = float(overview.get("bpm") or 120.0) if isinstance(overview, dict) else 120.0
    effective_bpm = float(tempo_bpm or project_bpm)
    report = {"mode": mode, "stems": stems, "project_bpm": project_bpm,
              "audio_track_id": None, "midi_track_id": None}
    if dry_run:
        report["dry_run"] = True
        return {"notes": [], "cc_lanes": [], "tracks": [], "tempo_bpm": effective_bpm,
                "offset_beats": 0.0, "report": report}
    if apply_tempo_to_project and abs(effective_bpm - project_bpm) > 0.01:
        try:
            client.call_tool("set_tempo", {"bpm": effective_bpm})
            report["project_tempo_set"] = effective_bpm
            project_bpm = effective_bpm
        except NotaMcpError:
            report["project_tempo_set"] = None    # tempo automated/refused; seconds-domain math still holds
    src = Path(audio_path)
    try:
        chunks = music.slice_wav(src, chunk_s, overlap_s=overlap_s if chunk_s > overlap_s else 0.0)
    except music.MusicError:
        chunks = [(0.0, src)]
        overlap_s = 0.0
    report["chunks"] = len(chunks)
    sec_per_beat = 60.0 / project_bpm
    groups: dict[str, dict] = {}
    audio_tracks: list[int] = []
    stem_audio_tracks: list[int] = []
    group_tracks: list[int] = []
    total_s = 0.0
    # Stems run per chunk (separate_stems on each chunk clip, as originally shipped):
    # the separate-once + export_stems route was tried 2026-12-15 and abandoned —
    # export_stems renders those stem clips silent (verified: RMS 0 on every stem
    # file). Per-chunk separation leaks ~14 MB/call in Nota's process, so a mimic run
    # wants a reasonably fresh Nota instance (see hx music status memory hint).
    return _mimic_chunks(client, chunks, mode, stems, effective_bpm, project_bpm,
                         sec_per_beat, report, remove_tracks, src, drums_pitched,
                         chunk_s, overlap_s, mix_melody)


def _cleanup_tracks(client, track_ids: list[int]) -> None:
    for tid in reversed(track_ids):
        try:
            client.call_tool("remove_track", {"trackId": tid})
        except Exception:
            pass


def _mimic_chunks(client, chunks, mode, stems, effective_bpm, project_bpm,
                  sec_per_beat, report, remove_tracks, src, drums_pitched=False,
                  chunk_s=MIMIC_CHUNK_S, overlap_s=0.0, mix_melody=True) -> dict:
    groups: dict[str, dict] = {}
    audio_tracks: list[int] = []
    stem_audio_tracks: list[int] = []
    group_tracks: list[int] = []
    drums_audio_tracks: list[int] = []
    total_s = 0.0
    try:
        return _mimic_chunks_inner(client, chunks, mode, stems, effective_bpm, project_bpm,
                                   sec_per_beat, report, remove_tracks, src, drums_pitched,
                                   groups, audio_tracks, stem_audio_tracks, group_tracks,
                                   drums_audio_tracks, chunk_s, overlap_s, mix_melody)
    except Exception:
        created = (list(audio_tracks) + list(stem_audio_tracks) + list(group_tracks)
                   + list(drums_audio_tracks)
                   + [tid for g in groups.values() for tid, _ in g["midi_tracks"]])
        _cleanup_tracks(client, created)
        raise


def _mimic_chunks_inner(client, chunks, mode, stems, effective_bpm, project_bpm,
                        sec_per_beat, report, remove_tracks, src, drums_pitched,
                        groups, audio_tracks, stem_audio_tracks, group_tracks,
                        drums_audio_tracks, chunk_s=MIMIC_CHUNK_S, overlap_s=0.0,
                        mix_melody=True) -> dict:
    total_s = 0.0
    removed: set[int] = set()

    def drop(tid: int) -> None:
        # Per-chunk cleanup: a full run otherwise accumulates ~90 MIDI + ~70 audio
        # tracks before merge-back (the 16:44 final-run crash had exactly that shape).
        if tid not in removed:
            removed.add(tid)
            try:
                client.call_tool("remove_track", {"trackId": tid})
            except Exception:
                pass

    for ci, (offset_s, chunk_path) in enumerate(chunks):
        total_s = offset_s
        print(f"[mimic] chunk {ci + 1}/{len(chunks)} at {offset_s:.0f}s stems={stems}", file=sys.stderr, flush=True)
        skip_from = (offset_s + (chunk_s - overlap_s)
                     if overlap_s > 0 and ci < len(chunks) - 1 else None)
        if not stems:
            got = _transcribe_chunk(client, chunk_path, mode)
            audio_tracks.append(got["audio_track"])
            g = groups.setdefault("", _new_group())
            first = not g["midi_tracks"]
            g["midi_tracks"].append((got["midi_track"], got["midi_clip"]))
            _accumulate(g, got, offset_s, sec_per_beat, skip_from, report)
            drop(got["audio_track"])
            if not first:
                drop(got["midi_track"])
            continue
        audio_track, clip_index = _chunk_audio_clip(client, chunk_path)
        audio_tracks.append(audio_track)
        if mix_melody:
            # Primary line from the full mix (measured cleaner than any single stem on
            # LoM: chroma .754 with 201 notes vs .655/708 for all stems pitched).
            try:
                got_mix = _convert_clip(client, audio_track, clip_index, "melody")
                g = groups.setdefault("Melody (mix)", _new_group())
                first_mix = not g["midi_tracks"]
                g["midi_tracks"].append((got_mix["midi_track"], got_mix["midi_clip"]))
                _accumulate(g, got_mix, offset_s, sec_per_beat, skip_from, report)
                if not first_mix:
                    drop(got_mix["midi_track"])
            except NotaMcpError as e:
                report.setdefault("stem_errors", []).append(
                    {"chunk_offset_s": offset_s, "stem": "Melody (mix)", "error": str(e)[:200]})
        sep = client.call_tool("separate_stems",
                               {"trackId": audio_track, "clipIndex": clip_index}) or {}
        if not isinstance(sep, dict):
            raise NotaMcpError(f"separate_stems returned {sep!r}, expected a result object")
        stem_ids = sep.get("stemTrackIds") or sep.get("StemTrackIds") or []
        group_id = sep.get("groupTrackId", sep.get("GroupTrackId"))
        if group_id is not None:
            group_tracks.append(int(group_id))
        if not stem_ids:
            raise NotaMcpError(f"separate_stems returned no stem tracks: {sep!r}")
        ov = client.call_tool("get_overview", {}) or {}
        by_track = {t.get("id"): t for t in ov.get("tracks", []) if isinstance(ov, dict) and isinstance(t, dict)}
        chunk_stem_ids: list[int] = []
        for idx, stem_id in enumerate(stem_ids):
            stem_id = int(stem_id)
            info = by_track.get(stem_id) or {}
            sname = str(info.get("name") or (STEM_NAMES[idx] if idx < len(STEM_NAMES) else f"Stem {idx + 1}"))
            clips = info.get("clips") or []
            if not clips:
                continue
            if sname.lower().startswith("drum") and not drums_pitched:
                # Pitched transcription of a drum stem is mostly artefacts (LoM: chroma
                # .49/F1 .19, sw-hw72). Keep the stem audio (grouped at the end) instead.
                drums_audio_tracks.append(stem_id)
                continue
            stem_audio_tracks.append(stem_id)
            chunk_stem_ids.append(stem_id)
            stem_clip = int(clips[0].get("index", 0))
            smode = "harmony" if sname.lower().startswith("drum") else mode
            try:
                got = _convert_clip(client, stem_id, stem_clip, smode)
            except NotaMcpError as e:
                # A silent/percussion-only stem chunk has no pitched notes for basic-pitch
                # to find (observed live on LoM chunk 1) — skip it, don't fail the piece.
                report.setdefault("stem_errors", []).append(
                    {"chunk_offset_s": offset_s, "stem": sname, "error": str(e)[:200]})
                continue
            g = groups.setdefault(sname, _new_group())
            first_stem = not g["midi_tracks"]
            g["midi_tracks"].append((got["midi_track"], got["midi_clip"]))
            _accumulate(g, got, offset_s, sec_per_beat, skip_from, report)
            if not first_stem:
                drop(got["midi_track"])
        for tid in chunk_stem_ids:
            drop(tid)
        if group_id is not None:
            drop(int(group_id))
        drop(audio_track)
    return _finalize_mimic(client, groups, stems=stems, effective_bpm=effective_bpm,
                           total_s=total_s, src=src, report=report, remove_tracks=remove_tracks,
                           drums_audio_tracks=drums_audio_tracks,
                           stem_audio_tracks=stem_audio_tracks, group_tracks=group_tracks,
                           audio_tracks=audio_tracks, drop=drop)


def _finalize_mimic(client, groups, *, stems, effective_bpm, total_s, src, report,
                    remove_tracks, drums_audio_tracks, stem_audio_tracks, group_tracks,
                    audio_tracks, drop) -> dict:
    """Merge accumulated seconds-domain groups into beat tracks, rewrite kept Nota
    tracks with the merged notes, group kept drums audio, remove carriers."""
    dur = music.audio_duration_s(src)
    if dur:
        total_s = dur
    to_beats = effective_bpm / 60.0
    total_beats = max(1.0, total_s * effective_bpm / 60.0)

    def beats_of(group: dict) -> tuple[list[dict], list[dict]]:
        notes = [{"pitch": n["pitch"], "start": n["start_s"] * to_beats,
                  "length": max(0.05, n["length_s"] * to_beats), "velocity": n["velocity"]}
                 for n in sorted(group["notes_s"], key=lambda n: n["start_s"])]
        lanes = [{"controller": ctl,
                  "points": [{"beat": p["beat_s"] * to_beats, "value": p["value"]}
                             for p in sorted(pts, key=lambda p: p["beat_s"])]}
                 for ctl, pts in sorted(group["lanes_s"].items())]
        return notes, lanes

    tracks_out = []
    for sname, g in groups.items():
        notes, lanes = beats_of(g)
        tracks_out.append({"name": sname, "notes": notes, "cc_lanes": lanes})
    if stems and len(tracks_out) > 1:
        tracks_out, gate_stats = music.dedupe_and_gate_tracks(tracks_out, effective_bpm)
        report["gate_stats"] = gate_stats
    by_name = {t["name"]: t["notes"] for t in tracks_out}
    all_notes: list[dict] = []
    for sname, g in groups.items():
        notes = by_name.get(sname, [])
        all_notes.extend(notes)
        report[f"notes_{sname or 'mimic'}"] = len(notes)
        if g["midi_tracks"]:
            keep_track, keep_clip = g["midi_tracks"][0]
            if len(g["midi_tracks"]) > 1:
                try:
                    client.call_tool("trim_clip", {"trackId": keep_track, "clipIndex": keep_clip,
                                                   "newStartBeat": 0.0, "newLengthBeats": total_beats})
                    client.call_tool("set_clip_notes",
                                     {"trackId": keep_track, "clipIndex": keep_clip,
                                      "notes": [{"pitch": n["pitch"], "start": n["start"],
                                                 "length": n["length"], "velocity": n["velocity"]} for n in notes]})
                except NotaMcpError:
                    pass     # merged rewrite is best-effort; the saved plan/MIDI is authoritative
            if stems and sname:
                try:
                    client.call_tool("rename_track", {"trackId": keep_track, "name": sname})
                except NotaMcpError:
                    pass
            for tid, _clip in g["midi_tracks"][1:]:
                drop(tid)
            if remove_tracks:
                drop(keep_track)
    if drums_audio_tracks:
        report["drums_audio_tracks"] = list(drums_audio_tracks)
        if remove_tracks:
            _cleanup_tracks(client, drums_audio_tracks)
        else:
            try:
                if len(drums_audio_tracks) == 1:
                    client.call_tool("rename_track", {"trackId": drums_audio_tracks[0], "name": "Drums (audio)"})
                else:
                    gid = client.call_tool("group_tracks", {"trackIds": list(drums_audio_tracks)})
                    if isinstance(gid, int) and gid >= 0:
                        report["drums_group_track"] = gid
                        client.call_tool("rename_track", {"trackId": gid, "name": "Drums (audio)"})
            except NotaMcpError:
                pass     # grouping is cosmetic; the tracks stay readable either way
    for tid in stem_audio_tracks + group_tracks + audio_tracks:
        drop(tid)
    first = next((g for g in groups.values() if g["midi_tracks"]), None)
    report["audio_track_id"] = audio_tracks[0] if audio_tracks else None
    report["midi_track_id"] = first["midi_tracks"][0][0] if first else None
    report["note_count"] = len(all_notes)
    if remove_tracks:
        report["removed_tracks"] = True
    return {"notes": sorted(all_notes, key=lambda n: n["start"]),
            "cc_lanes": tracks_out[0]["cc_lanes"] if tracks_out else [],
            "tracks": tracks_out, "tempo_bpm": effective_bpm,
            "offset_beats": 0.0, "report": report}


def drive_piece(piece: dict, client: NotaMcp | None = None, export_path: str = "",
                export_format: str = "wav", instrument_kind=None) -> dict:
    """Replay a piece plan into the open Nota project. Returns a small report dict."""
    client = client or NotaMcp()
    client.initialize()
    s = piece["settings"]
    total = music.piece_length_beats(piece)
    overview = client.call_tool("get_overview", {}) or {}
    master_id = overview.get("masterTrackId") if isinstance(overview, dict) else None

    kinds = client.call_tool("list_instrument_kinds", {}) or []
    kinds = kinds if isinstance(kinds, list) else []
    try:
        factory_presets = client.call_tool("list_factory_presets", {}) or []
    except NotaMcpError:
        factory_presets = []
    factory_presets = factory_presets if isinstance(factory_presets, list) else []
    fixed_kind = instrument_kind
    report: dict = {"tracks": [], "tempo": None, "export": None}

    def kind_for(hint: str):
        if fixed_kind is not None:
            return int(fixed_kind), "forced by --instrument-kind"
        return choose_instrument_kind(kinds, hint)

    for t in piece["tracks"]:
        hint = t.get("instrument_hint") or s.get("instrument_hint", "")
        preset_id, preset_note, preset_kind = preset_for_program(factory_presets, t.get("program"))
        if not preset_id:
            preset_id, preset_note, preset_kind = choose_preset(factory_presets, hint)
        kind, why = kind_for(hint)
        if fixed_kind is None and preset_kind is not None:
            # Create at the preset's own kind: apply-in-place across kinds only re-tags the
            # slot (verified live — a Twin preset on a Physical track kept the mallet patch).
            kind, why = preset_kind, f"preset kind ({why})"
        if kind is None:
            raise NotaMcpError(f"no instrument kind available for track {t['name']!r}: {why}")
        track_id = client.call_tool("add_instrument_track", {"kind": kind})
        track_id = int(track_id)
        if preset_id:
            try:
                warn = client.call_tool("apply_factory_preset_in_place",
                                        {"id": preset_id, "trackId": track_id, "deviceIndex": -1})
                if warn:
                    preset_note += f" (warning: {warn})"
            except NotaMcpError as e:
                preset_id, preset_note = None, f"preset {preset_id!r} refused ({e}); kind init patch kept"
        clip = int(client.call_tool("add_midi_clip", {"trackId": track_id, "startBeat": 0.0,
                                                      "lengthBeats": max(1.0, total)}))
        notes = [{"pitch": n["pitch"], "start": n["start"], "length": n["length"], "velocity": n["velocity"]}
                 for n in t["notes"]]
        if notes:
            client.call_tool("set_clip_notes", {"trackId": track_id, "clipIndex": clip, "notes": notes})
        for lane in t["cc_lanes"]:
            points = [{"beat": p["beat"], "value": p["value"] / 127.0} for p in lane["points"]]
            if points:
                client.call_tool("set_clip_controller",
                                 {"trackId": track_id, "clipIndex": clip, "ctl": str(lane["controller"]),
                                  "points": points})
        client.call_tool("rename_track", {"trackId": track_id, "name": t["name"]})
        report["tracks"].append({"name": t["name"], "track_id": track_id, "kind": kind, "kind_note": why,
                                 "notes": len(notes), "preset": preset_id or "-", "preset_note": preset_note})

    client.call_tool("set_time_signature", {"numerator": int(s["beats_per_bar"]), "denominator": int(s["beat_unit"])})
    tempo_map = piece.get("tempo_map") or []
    if len(tempo_map) > 1 and master_id is not None:
        lane = None
        existing = client.call_tool("list_automation", {"trackId": int(master_id)}) or []
        for row in existing if isinstance(existing, list) else []:
            if isinstance(row, dict) and row.get("target") == "tempo":
                lane = int(row.get("index", -1))
                break
        if lane is None or lane < 0:
            lane = client.call_tool("add_automation_lane", {"trackId": int(master_id), "target": "tempo"})
        if isinstance(lane, int) and lane >= 0:
            client.call_tool("set_automation_points",
                             {"trackId": int(master_id), "laneIndex": lane,
                              "points": [{"beat": p["beat"], "value": p["bpm"], "curve": 0} for p in tempo_map]})
            report["tempo"] = f"master tempo lane ({len(tempo_map)} points)"
        else:
            client.call_tool("set_tempo", {"bpm": float(s["tempo_bpm"])})
            report["tempo"] = f"{s['tempo_bpm']} BPM (tempo lane refused)"
    else:
        client.call_tool("set_tempo", {"bpm": float(s["tempo_bpm"])})
        report["tempo"] = f"{s['tempo_bpm']} BPM"

    if export_path:
        out = client.call_tool("export_master", {"path": export_path, "totalBeats": total, "format": export_format})
        report["export"] = str(out)
    return report
