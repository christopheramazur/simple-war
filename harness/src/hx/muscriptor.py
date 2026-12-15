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
                  device: str = "cuda", beat_scale: float = 1.0, extra: list[str] | None = None) -> list[str]:
    cmd = ["uvx", "--torch-backend=cu128", "muscriptor", "transcribe", str(audio),
           "--model", model, "--device", device, "--output", str(output_mid)]
    if instruments:
        cmd += ["--instruments", instruments]
    if beat_scale and beat_scale != 1.0:
        cmd += ["--beat-scale", str(beat_scale)]
    cmd += list(extra or [])
    return cmd


def transcribe(audio: Path, output_mid: Path, config: dict, *, model_size: str | None = None,
               instruments: str = DEFAULT_INSTRUMENTS, device: str = "cuda",
               beat_scale: float = 1.0, runner=None) -> Path:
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
                        beat_scale=beat_scale)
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
                          "velocity": float(n["velocity"])})
        notes.sort(key=lambda n: n["start"])
        lanes = [{"controller": int(l["controller"]),
                  "points": [{"beat": _seconds_at_beat(points, float(p["beat"])) * median_bpm / 60.0,
                              "value": int(p["value"])} for p in l["points"]]}
                 for l in t.get("cc_lanes", [])]
        tracks.append({"name": t["name"], "instrument_hint": t["name"], "channel": int(t["channel"]),
                       "notes": notes, "cc_lanes": lanes})
    tempo_map = [{"beat": round(b, 4), "bpm": round(v, 2)} for b, v in points]
    return tracks, tempo_map, median_bpm, int(raw["settings"]["beats_per_bar"]), int(raw["settings"]["beat_unit"])
