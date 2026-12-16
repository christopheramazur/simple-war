"""MuScriptor runner: multi-instrument transcription via the muscriptor CLI.

    from hx import muscriptor
    mid = muscriptor.transcribe(audio_wav, instruments="violin,acoustic_piano,french_horn,drums")
    tracks, tempo_map = muscriptor.midi_tracks(mid)   # seconds-domain -> beat tracks

MuScriptor (Kyutai/Mirelo; MIT code, CC BY-NC weights) transcribes a recording to a
multi-track MIDI with per-instrument track names and its own tempo/time-signature
detection written into the file. Weights live outside the repo (config/music.toml
[muscriptor] model_path, default D:/muscriptor/large/model.safetensors, downloaded
with `hf download MuScriptor/muscriptor-large --local-dir ...` after accepting the
HF license). Inference runs on the GPU under the broker's exclusive lease (the llama
text server is stopped to make room, as `hx llm probe` does); the CLI is invoked via
`uvx --torch-backend=cu128 muscriptor ...` with UTF-8 output (its rich console
crashes on cp1252 pipes).

Trialled on LoM.mp3 2026-12-15 (sw-61nw): unhinted large gave piano/bass/strings/drums
(chroma .915 vs source); with --instruments violin,acoustic_piano,french_horn,drums
it separated all four requested parts (coverage .77). This replaces the htdemucs
stems + basic-pitch path as the mimic default when weights are present.
"""

from __future__ import annotations

import os
import statistics
import subprocess
import sys
from pathlib import Path

from hx import gpu, music

DEFAULT_INSTRUMENTS = "violin,acoustic_piano,french_horn,drums"


class MuscriptorError(music.MusicError):
    pass


def model_path(config: dict, size: str | None = None) -> Path | None:
    """Local safetensors for a size (config [muscriptor] model_path / D:/muscriptor/<size>/...)."""
    cfg = config.get("muscriptor", {})
    size = size or str(cfg.get("model_size", "large"))
    configured = str(cfg.get("model_path", ""))
    if configured and Path(configured).is_file():
        return Path(configured)
    for cand in (Path("D:/muscriptor") / size / "model.safetensors",
                 Path("D:/muscriptor") / f"muscriptor-{size}.safetensors"):
        if cand.is_file():
            return cand
    return None


def build_command(audio: Path, output_mid: Path, model: str, instruments: str = "",
                  device: str = "cuda", beat_scale: float = 1.0, extra: list[str] | None = None,
                  sampling: bool = False, temperature: float = 1.0, beam_size: int = 1,
                  cfg_coef: float = 1.0) -> list[str]:
    cmd = ["uvx", "--torch-backend=cu128", "muscriptor", "transcribe", str(audio),
           "--model", model, "--device", device, "--output", str(output_mid)]
    if instruments:
        cmd += ["--instruments", instruments]
    if beat_scale and beat_scale != 1.0:
        cmd += ["--beat-scale", str(beat_scale)]
    if beam_size and beam_size > 1:
        cmd += ["--beam-size", str(beam_size)]
    elif sampling:
        cmd += ["--sampling"]
        if temperature != 1.0:
            cmd += ["--temperature", str(temperature)]
    if cfg_coef and cfg_coef != 1.0:
        cmd += ["--cfg-coef", str(cfg_coef)]
    cmd += list(extra or [])
    return cmd


# Multi-pass presets (sw-p8a1): diversity in conditioning + decoding. Beam search is
# the fidelity lever; sampling gives diverse alternatives for segment selection.
PASS_PRESETS = [
    {"label": "hinted-greedy", "instruments": None, "sampling": False, "beam_size": 1},
    {"label": "unhinted-greedy", "instruments": "", "sampling": False, "beam_size": 1},
    {"label": "hinted-beam4", "instruments": None, "sampling": False, "beam_size": 4},
    {"label": "hinted-sampling", "instruments": None, "sampling": True, "beam_size": 1},
]


def transcribe(audio: Path, output_mid: Path, config: dict, *, model_size: str | None = None,
               instruments: str = DEFAULT_INSTRUMENTS, device: str = "cuda",
               beat_scale: float = 1.0, sampling: bool = False, temperature: float = 1.0,
               beam_size: int = 1, cfg_coef: float = 1.0, runner=None) -> Path:
    """Run the muscriptor CLI under an exclusive GPU lease; returns the MIDI path.

    runner(cmd, env) -> (returncode, stderr-tail) is injectable for tests.
    """
    cfg = config.get("muscriptor", {})
    path = model_path(config, model_size)
    if path is None and runner is None:
        raise MuscriptorError(
            "MuScriptor weights not found (config [muscriptor] model_path / D:/muscriptor/<size>/model.safetensors). "
            "Accept the license at https://huggingface.co/MuScriptor then: "
            "hf download MuScriptor/muscriptor-large --local-dir D:/muscriptor/large")
    model_arg = str(path) if path else (model_size or str(cfg.get("model_size", "large")))
    cmd = build_command(Path(audio), Path(output_mid), model_arg,
                        instruments=instruments,
                        device=str(cfg.get("device", device)),
                        beat_scale=beat_scale, sampling=sampling, temperature=temperature,
                        beam_size=beam_size, cfg_coef=cfg_coef)
    env = {**os.environ, "PYTHONIOENCODING": "utf-8"}

    def _run() -> None:
        if runner is not None:
            rc, tail = runner(cmd, env)
        else:
            p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8",
                               errors="replace", env=env)
            rc, tail = p.returncode, (p.stderr or "")[-2000:]
        if rc != 0 or not Path(output_mid).is_file():
            raise MuscriptorError(f"muscriptor transcribe failed (exit {rc}): {tail[-600:]}")

    try:
        broker = gpu.broker()
        # reserve-mode leases never stop the profile's OWN server (the probe pattern
        # assumes the caller checked) — an idle llama would fail the VRAM check below.
        # Stop it first if it is up and unleased (broker refuses while leased/busy).
        try:
            broker.stop(None, purpose="hx music muscriptor")
        except gpu.Refused:
            pass
        with broker.lease(None, "hx music muscriptor", exclusive=True, mode="reserve"):
            _run()
    except gpu.Refused as e:
        raise MuscriptorError(f"GPU refused for muscriptor transcription: {e.reason}") from e
    return Path(output_mid)


def _seconds_at_beat(tempo_points: list[tuple[float, float]], beat: float) -> float:
    """Integrate a deduped tempo map [(beat, bpm)] up to `beat` (seconds)."""
    total = 0.0
    for i, (b0, bpm) in enumerate(tempo_points):
        b1 = tempo_points[i + 1][0] if i + 1 < len(tempo_points) else beat
        if beat <= b0:
            break
        total += (min(beat, b1) - b0) * 60.0 / bpm
        if beat <= b1:
            break
    return total


def midi_tracks(mid_path: Path) -> tuple[list[dict], list[dict], float, int, int]:
    """Parse a MuScriptor MIDI into plan tracks at the file's median tempo.

    Returns (tracks, tempo_map_points, median_bpm, beats_per_bar, beat_unit).
    Note times are converted beat->seconds through the tempo map, then seconds->beats
    at the median tempo, so absolute timing is preserved at the plan tempo."""
    raw = music.read_midi(Path(mid_path).read_bytes())
    dedup: dict[float, float] = {}
    for p in raw.get("tempo_map", []):
        dedup.setdefault(round(float(p["beat"]), 6), float(p["bpm"]))
    points = sorted(dedup.items())
    if not points:
        points = [(0.0, float(raw["settings"]["tempo_bpm"]))]
    median_bpm = statistics.median(b for _beat, b in points)
    tracks = []
    for t in raw["tracks"]:
        notes = []
        for n in t["notes"]:
            s0 = _seconds_at_beat(points, float(n["start"]))
            s1 = _seconds_at_beat(points, float(n["start"]) + float(n["length"]))
            notes.append({"pitch": int(n["pitch"]), "start": s0 * median_bpm / 60.0,
                          "length": max(0.05, (s1 - s0) * median_bpm / 60.0),
                          "velocity": float(n["velocity"]),
                          "start_s": s0, "length_s": max(0.01, s1 - s0)})
        notes.sort(key=lambda n: n["start"])
        lanes = [{"controller": int(l["controller"]),
                  "points": [{"beat": _seconds_at_beat(points, float(p["beat"])) * median_bpm / 60.0,
                              "value": int(p["value"])} for p in l["points"]]}
                 for l in t.get("cc_lanes", [])]
        tracks.append({"name": t["name"], "instrument_hint": t["name"], "channel": int(t["channel"]),
                       "notes": notes, "cc_lanes": lanes})
    tempo_map = [{"beat": round(b, 4), "bpm": round(v, 2)} for b, v in points]
    return tracks, tempo_map, median_bpm, int(raw["settings"]["beats_per_bar"]), int(raw["settings"]["beat_unit"])


_INSTRUMENT_SYNONYMS = {
    "violin": ["violin", "string", "strings", "bowed", "fiddle"],
    "string ensemble": ["string", "strings", "ensemble", "violin"],
    "synth strings": ["string", "strings", "synth"],
    "viola": ["viola", "string", "strings"],
    "cello": ["cello", "string", "strings", "bowed"],
    "contrabass": ["contrabass", "bass", "string"],
    "acoustic piano": ["piano", "keys", "keyboard", "acoustic"],
    "electric piano": ["piano", "keys", "electric"],
    "piano": ["piano", "keys", "keyboard"],
    "french horn": ["horn", "french", "brass"],
    "horn": ["horn", "brass"],
    "trumpet": ["trumpet", "brass"], "trombone": ["trombone", "brass"],
    "tuba": ["tuba", "brass"], "brass section": ["brass", "horn"],
    "drums": ["drum", "drums", "percussion", "kit"],
    "electric bass": ["bass", "electric", "low"],
    "acoustic bass": ["bass", "acoustic", "low"],
    "bass": ["bass", "low"],
    "voice": ["voice", "vocal", "choir"], "choir": ["choir", "voice"],
}


def _instrument_vector(name: str) -> dict[str, float]:
    """Binary token vector over an instrument name expanded with synonyms."""
    key = name.lower().replace("_", " ").strip()
    tokens = set(key.split()) | set(_INSTRUMENT_SYNONYMS.get(key, []))
    for synonym_key, words in _INSTRUMENT_SYNONYMS.items():
        if synonym_key in key:
            tokens |= set(words)
    return {t: 1.0 for t in sorted(tokens)}


def _vector_cosine(a: dict[str, float], b: dict[str, float]) -> float:
    num = sum(a[k] * b.get(k, 0.0) for k in a)
    da = sum(v * v for v in a.values()) ** 0.5
    db = sum(v * v for v in b.values()) ** 0.5
    return num / (da * db) if da > 0 and db > 0 else 0.0


def match_tracks_to_instruments(tracks: list[dict], wanted: list[str]) -> tuple[list[dict], dict]:
    """Vector-match detected tracks onto an explicit wanted-instrument list.

    Each detected track is assigned to the wanted instrument with the highest token-vector
    cosine (its notes merge into that instrument's track); tracks scoring 0 against every
    wanted instrument are dropped. This is the only place a track cap applies: with an
    explicit --instruments list the output has at most len(wanted) tracks, named by the list.
    Returns (tracks, {detected_name: {matched, score}} report).
    """
    wanted_vecs = [(w, _instrument_vector(w)) for w in wanted]
    merged: dict[str, dict] = {}
    report: dict[str, dict] = {}
    for t in tracks:
        vec = _instrument_vector(t["name"])
        best_w, best_score = None, 0.0
        for w, wv in wanted_vecs:
            score = _vector_cosine(vec, wv)
            if score > best_score:
                best_w, best_score = w, score
        report[t["name"]] = {"matched": best_w, "score": round(best_score, 3)}
        if best_w is None or best_score <= 0:
            continue
        display = best_w.replace("_", " ")
        slot = merged.setdefault(best_w.lower(), {"name": display,
                                                   "instrument_hint": display,
                                                   "notes": [], "cc_lanes": []})
        slot["notes"].extend(t.get("notes", []))
        slot["cc_lanes"].extend(t.get("cc_lanes", []))
    out = list(merged.values())
    for t in out:
        t["notes"].sort(key=lambda n: n.get("start", 0.0))
    return out, report


def _seg_chroma(audio_wav: Path, segment_s: float, n_seg: int) -> list[list[float]]:
    """Per-segment chroma from sliced WAV pieces (falls back to whole-file chroma)."""
    try:
        slices = music.slice_wav(Path(audio_wav), segment_s)
    except music.MusicError:
        whole = music.audio_chroma(Path(audio_wav))
        return [whole] * n_seg
    out = []
    for _off, p in slices:
        out.append(music.audio_chroma(p, max_seconds=segment_s))
    while len(out) < n_seg:
        out.append(out[-1] if out else [0.0] * 12)
    return out


def select_best_segments(passes_tracks: list[list[dict]], audio_wav: Path,
                         segment_s: float = 10.0) -> tuple[list[dict], list[dict]]:
    """Per (instrument, segment), keep the pass whose notes best explain the audio.

    Score = 0.5 * onset F1 (segment audio onsets vs candidate note onsets, ±0.12 s)
    + 0.5 * chroma cosine (segment audio chroma vs candidate pitch-class histogram).
    Pass tracks are midi_tracks() output (notes carry start_s/length_s). Returns
    (tracks with notes_s picked, choices report list).
    """
    audio_onsets = music.audio_onset_times(Path(audio_wav))
    dur = music.audio_duration_s(Path(audio_wav)) or (max(audio_onsets) if audio_onsets else 0.0)
    n_seg = max(1, int(dur / segment_s) + (1 if dur % segment_s else 0))
    seg_chromas = _seg_chroma(Path(audio_wav), segment_s, n_seg)
    names: dict[str, str] = {}
    for tracks in passes_tracks:
        for t in tracks:
            names.setdefault(t["name"].lower(), t["name"])
    out_tracks: list[dict] = []
    choices: list[dict] = []
    tol = 0.12
    for key, display in names.items():
        picked: list[dict] = []
        for seg in range(n_seg):
            lo, hi = seg * segment_s, (seg + 1) * segment_s
            seg_onsets = [t for t in audio_onsets if lo <= t < hi]
            best = None
            for pi, tracks in enumerate(passes_tracks):
                cand = []
                for t in tracks:
                    if t["name"].lower() != key:
                        continue
                    for n in t["notes"]:
                        if lo <= n.get("start_s", 0.0) < hi:
                            cand.append(n)
                if not cand:
                    score = 0.0 if not seg_onsets else -1.0
                    f1 = chroma = 0.0
                else:
                    cand_onsets = sorted(n["start_s"] for n in cand)
                    matched_audio = sum(1 for at in seg_onsets
                                        if any(abs(at - ct) <= tol for ct in cand_onsets))
                    matched_notes = sum(1 for ct in cand_onsets
                                        if any(abs(ct - at) <= tol for at in seg_onsets))
                    cov = matched_audio / len(seg_onsets) if seg_onsets else 0.0
                    prec = matched_notes / len(cand_onsets) if cand_onsets else 0.0
                    f1 = 2 * cov * prec / (cov + prec) if (cov + prec) > 0 else 0.0
                    hist = [0.0] * 12
                    for n in cand:
                        hist[int(n["pitch"]) % 12] += float(n.get("length_s", 0.1)) * float(n["velocity"])
                    tot = sum(hist)
                    hist = [h / tot for h in hist] if tot > 0 else hist
                    chroma = music._cosine(seg_chromas[seg], hist)
                    score = 0.5 * f1 + 0.5 * chroma
                if best is None or score > best[0]:
                    best = (score, pi, cand, f1 if cand else 0.0, chroma if cand else 0.0)
            if best and best[2]:
                picked.extend(best[2])
                choices.append({"instrument": display, "segment_s": seg * segment_s,
                                "pass": best[1], "score": round(best[0], 3),
                                "f1": round(best[3], 3), "chroma": round(best[4], 3),
                                "notes": len(best[2])})
        picked.sort(key=lambda n: n["start_s"])
        if picked:
            out_tracks.append({"name": display, "instrument_hint": display,
                               "notes_s": picked})
    return out_tracks, choices
