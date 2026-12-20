"""hx music: LLM-composed pieces for Nota (file core, MCP drive optional).

  hx music create "<prompt>" [--name N] [--llm TARGET] [--set k=v ...] [--dry-run]
      e.g. hx music create "violin scale with emphasis on every other note and consistent vibrato"
      writes D:/ai-music/<name>/ (<name>.mid, plan.json, settings.json, prompt.txt)
  hx music create "<prompt>" --score [--reference FILE]
      long pieces: plans the form, then writes it section by section (music_score.py). Also writes
      sections/*.mid, <name>-loop.mid when the prompt wants a background loop, NOTES.md and stages/.
      --reference takes a Nota project or .mid as source material (tune, riff, rhythm)
  hx music edit <name> "<prompt>" [--track T] [--range A:B] [--llm TARGET] [--set k=v ...] [--dry-run]
      e.g. hx music edit violin-scale "slow this piece down a bit in the middle"
      (a snapshot of the previous version lands in <name>/history/ first)
  hx music revise <name> "<feedback>" --as NEW [--other DIR]
      a feedback round on a --score piece: the model keeps, borrows (from DIR/sections/*.mid) or
      rewrites sections, and the result is a new piece; the old one is not touched
  hx music show <name>                summary of a stored piece
  hx music list                       every piece under piece_root
  hx music promote <name> [--force]   explicit opt-in copy into data/music/<name>/ (off by default)
  hx music drive <name> [--export FILE.wav] [--instrument-kind N] [--url URL]
      replay the stored plan into the open Nota project over its MCP server
  hx music mimic <audio> [--name N] [--mode melody|harmony] [--no-stems] [--tempo BPM] [--time-sig 4/4]
      [--no-check] [--remove-tracks] [--dry-run]
      transcribe a recording (WAV/FLAC/MP3) with Nota's AI models into an editable piece
      under piece_root (plan.json + .mid + a copy of the source audio). By default the
      audio is separated into stems (drums/bass/other/vocals via htdemucs) and each stem
      transcribed in 10 s chunks; --no-stems does the single-track transcription. Tempo
      and time signature are estimated from the audio (heuristic; --tempo/--time-sig win)
      and a similarity check (deterministic metrics + local-LLM verdict, similarity.json)
      runs by default (--no-check skips). Needs Nota running with AI control on and the
      basic-pitch (and, for stems, htdemucs) models installed (Settings -> Downloads ->
      AI Models); fails cleanly before creating any track otherwise.
  hx music status                       Nota install, running?, MCP reachable? (drive preflight)

Defaults come from harness/config/music.toml; --set KEY=VALUE (dotted keys like vibrato.enabled=true
work) and the prompt's own derived settings override them. The LLM defaults to the local text
profile (hx.llm.call, GPU-broker leased); --llm accepts a profile name or a gateway route
"provider/alias" to override. Every run records the resolved settings next to the piece.
"""

from __future__ import annotations

import argparse

from hx import music
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Compose/edit MIDI pieces with the local LLM (Nota workflow): create | edit | show | list | promote | drive"
ACTIONS = ("create", "edit", "revise", "show", "list", "promote", "drive", "status", "mimic")


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    for name in ACTIONS:
        sp = sub.add_parser(name)
        sp.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
        sp.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)
        if name == "create":
            sp.add_argument("prompt", help="what to compose, in words")
            sp.add_argument("--name", help="piece folder name (default: from the piece title)")
            sp.add_argument("--score", action="store_true",
                            help="long multi-section piece: form plan, one MIDI per section, optional loop, notes")
            sp.add_argument("--reference", metavar="FILE", help="with --score: a .nota project or .mid to build on")
        if name == "edit":
            sp.add_argument("name", help="piece name under piece_root")
            sp.add_argument("prompt", help="the edit to make, in words")
            sp.add_argument("--track", help="scope the edit to this track (name or index)")
            sp.add_argument("--range", metavar="A:B", help="scope the edit to beats A..B, e.g. 8:16")
        if name == "revise":
            sp.add_argument("name", help="a --score piece under piece_root")
            sp.add_argument("prompt", help="the listener's feedback, in words (@FILE reads a file)")
            sp.add_argument("--as", dest="new_name", required=True, metavar="NEW", help="name of the new version")
            sp.add_argument("--other", metavar="DIR", help="another version to borrow from (a folder with sections/*.mid)")
            sp.add_argument("--llm", metavar="TARGET", help="LLM profile or gateway route provider/alias")
            sp.add_argument("--out", metavar="DIR", help="piece root override (default: music.toml piece_root)")
        if name in ("show", "promote", "drive"):
            sp.add_argument("name", help="piece name under piece_root")
            sp.add_argument("--out", metavar="DIR", help="piece root override (default: music.toml piece_root)")
        if name == "promote":
            sp.add_argument("--force", action="store_true", help="overwrite an existing data/music/<name>/")
        if name in ("create", "edit"):
            sp.add_argument("--llm", metavar="TARGET",
                            help="LLM profile (default: config/music.toml [llm] profile, else the text profile) or gateway route provider/alias")
            sp.add_argument("--set", action="append", default=[], metavar="KEY=VALUE",
                            help="override a default, e.g. tempo_bpm=90, vibrato.enabled=true, accent_every=2")
            sp.add_argument("--out", metavar="DIR", help="piece root override (default: music.toml piece_root)")
            sp.add_argument("--dry-run", action="store_true", help="plan and validate; write nothing")
        if name == "drive":
            sp.add_argument("--export", metavar="FILE", help="also export_master to this path (e.g. D:/ai-music/x/x.wav)")
            sp.add_argument("--instrument-kind", type=int, help="force this Nota instrument kind for every track")
            sp.add_argument("--url", help="Nota MCP URL (default: music.toml [nota] mcp_url)")
        if name == "mimic":
            sp.add_argument("audio", help="recording to transcribe (WAV/FLAC/MP3)")
            sp.add_argument("--name", help="piece folder name (default: the audio file's stem)")
            sp.add_argument("--mode", choices=("melody", "harmony"), default="melody",
                            help="melody = one strongest line; harmony = every note (chords/polyphony)")
            sp.add_argument("--tempo", type=float, help="tempo for the saved piece (default: the Nota project's)")
            sp.add_argument("--instrument", metavar="HINT", help="instrument hint recorded on the track (default: config default)")
            sp.add_argument("--no-stems", action="store_true", help="single-track transcription instead of per-stem tracks")
            sp.add_argument("--drums-pitched", action="store_true",
                            help="also pitch-transcribe the drums stem (default: kept as grouped audio in Nota, no pitched notes)")
            sp.add_argument("--no-mix-melody", action="store_true",
                            help="skip the melody-from-full-mix primary track (stems only)")
            sp.add_argument("--engine", choices=("muscriptor", "nota"), default=None,
                            help="transcription engine (default: muscriptor when its weights are present, else nota)")
            sp.add_argument("--instruments", metavar="LIST",
                            help="muscriptor instrument groups expected, comma-separated (default: config [muscriptor] instruments)")
            sp.add_argument("--model-size", choices=("small", "medium", "large"), default=None,
                            help="muscriptor model size (default: config [muscriptor] model_size)")
            sp.add_argument("--beat-scale", type=float, default=1.0,
                            help="muscriptor detected-tempo scale: 2 or 0.5 fixes half/double-time detection")
            sp.add_argument("--passes", type=int, default=1,
                            help="muscriptor multi-pass count (1=single hinted greedy; >1 adds unhinted/beam/sampling passes and keeps the best-scoring 10 s segment per instrument)")
            sp.add_argument("--time-sig", metavar="N/D", help="time signature override, e.g. 3/4 (default: detected, else config)")
            sp.add_argument("--llm", metavar="TARGET", help="LLM for the similarity verdict (default: config [llm] profile / text)")
            sp.add_argument("--no-check", action="store_true", help="skip the similarity check")
            sp.add_argument("--set", action="append", default=[], metavar="KEY=VALUE", help="override a default, e.g. key_root=G")
            sp.add_argument("--out", metavar="DIR", help="piece root override (default: music.toml piece_root)")
            sp.add_argument("--url", help="Nota MCP URL (default: music.toml [nota] mcp_url)")
            sp.add_argument("--remove-tracks", action="store_true",
                            help="delete the temp audio+MIDI tracks from Nota after extracting the notes")
            sp.add_argument("--dry-run", action="store_true", help="preflight only (file + model); create nothing")


def _overrides(items) -> dict:
    out: dict = {}
    for item in items or []:
        key, value = music.parse_set_item(item)
        if isinstance(value, dict) and isinstance(out.get(key), dict):
            out[key].update(value)
        else:
            out[key] = value
    return out


def _range(text):
    if not text:
        return None
    try:
        a, b = text.split(":", 1)
        return (float(a), float(b))
    except ValueError as e:
        raise music.MusicError(f"--range wants A:B beats, got {text!r}") from e


def _track_ref(text):
    if text is None:
        return None
    return int(text) if str(text).isdigit() else text


def run(args) -> Result:
    r = Result(f"music {args.action}")
    config = music.load_config()
    try:
        return ACTION[args.action](args, config, r)
    except music.MusicError as e:
        r.checks.append(Check(args.action, FAIL, str(e)))
        return r


def _create(args, config, r: Result) -> Result:
    overrides = _overrides(args.set)
    if args.reference and not args.score:
        raise music.MusicError("--reference needs --score")
    if args.score:
        if args.dry_run:
            raise music.MusicError("--score has no --dry-run (pick a scratch --out instead)")
        import sys

        from hx import music_score
        piece, directory = music_score.create_score(
            args.prompt, args.name, config, target=_llm_target(args, config), overrides=overrides,
            out_root=getattr(args, "out", None), reference=args.reference,
            log=lambda m: print(m, file=sys.stderr, flush=True))
        r.data["piece"], r.data["directory"] = directory.name, str(directory)
        r.tables["summary"] = _summary_rows(piece)
        r.checks.append(Check("create", OK, f"wrote {directory / (directory.name + '.mid')}, sections/ and NOTES.md"))
        return r
    # Explicit flags are folded into settings by the prompt-derived layer: --set already covers
    # tempo/key/etc.; --llm selects the model.
    piece, directory = music.create_piece(args.prompt, name=args.name, config=config,
                                          target=_llm_target(args, config), overrides=overrides,
                                          out_root=getattr(args, "out", None), dry_run=args.dry_run)
    r.data["piece"] = directory.name
    r.data["directory"] = str(directory)
    r.tables["summary"] = _summary_rows(piece)
    r.checks.append(Check("create", OK, "dry run: nothing written" if args.dry_run
                          else f"wrote {directory / (directory.name + '.mid')}"))
    return r


def _revise(args, config, r: Result) -> Result:
    import sys
    from pathlib import Path

    from hx import music_score
    text = Path(args.prompt[1:]).read_text(encoding="utf-8").strip() if args.prompt.startswith("@") else args.prompt
    piece, directory = music_score.revise_score(
        args.name, text, args.new_name, config, target=_llm_target(args, config), other=args.other,
        out_root=getattr(args, "out", None), log=lambda m: print(m, file=sys.stderr, flush=True))
    r.data["piece"], r.data["directory"] = directory.name, str(directory)
    r.tables["summary"] = _summary_rows(piece)
    r.checks.append(Check("revise", OK, f"wrote {directory / (directory.name + '.mid')}; {args.name} is unchanged"))
    return r


def _edit(args, config, r: Result) -> Result:
    new_piece, directory, ops = music.edit_piece(
        args.name, args.prompt, config=config, target=_llm_target(args, config),
        track_hint=_track_ref(args.track), range_hint=_range(args.range),
        out_root=getattr(args, "out", None), dry_run=args.dry_run)
    r.data["piece"] = directory.name
    r.data["directory"] = str(directory)
    r.tables["ops"] = [{"op": op.get("op", "?")} for op in ops]
    r.tables["summary"] = _summary_rows(new_piece)
    r.checks.append(Check("edit", OK, "dry run: nothing written" if args.dry_run
                          else f"applied {len(ops)} op(s); previous version in history/"))
    return r


def _show(args, config, r: Result) -> Result:
    directory = music.piece_dir(args.name, config, getattr(args, "out", None))
    piece = music.load_piece(directory)
    r.data["directory"] = str(directory)
    r.tables["summary"] = _summary_rows(piece)
    return r


def _list(args, config, r: Result) -> Result:
    rows = music.list_pieces(config)
    r.tables["pieces"] = [{"name": p["name"], "title": p["title"], "tracks": p["tracks"], "notes": p["notes"],
                           "beats": p["beats"], "bpm": p["tempo_bpm"]} for p in rows]
    if not rows:
        r.data["pieces"] = f"none under {music.piece_root(config)}"
    return r


def _promote(args, config, r: Result) -> Result:
    dest = music.promote(args.name, config, force=args.force)
    r.data["promoted_to"] = str(dest)
    r.checks.append(Check("promote", OK, f"copied {args.name} into the game"))
    return r


def _drive(args, config, r: Result) -> Result:
    from hx import nota_mcp
    directory = music.piece_dir(args.name, config, getattr(args, "out", None))
    piece = music.load_piece(directory)
    url = args.url or str(config.get("nota", {}).get("mcp_url", "http://127.0.0.1:3900/"))
    client = nota_mcp.NotaMcp(url)
    try:
        report = nota_mcp.drive_piece(piece, client=client, export_path=args.export or "",
                                      export_format=str(config.get("nota", {}).get("export_format", "wav")),
                                      instrument_kind=args.instrument_kind)
    except nota_mcp.NotaMcpError as e:
        r.checks.append(Check("drive", FAIL, str(e)))
        return r
    r.tables["tracks"] = report["tracks"]
    r.data["tempo"] = report["tempo"]
    if report.get("export"):
        r.data["export"] = report["export"]
    r.checks.append(Check("drive", OK, f"replayed {directory.name} into Nota at {url}"))
    return r


def _llm_target(args, config):
    target = getattr(args, "llm", None)
    return target if target else (config.get("llm", {}).get("profile") or None)


def _summary_rows(piece: dict) -> list[dict]:
    s = music.summarise(piece)
    rows = [{"field": k, "value": str(v)} for k, v in s.items() if k != "tracks"]
    for t in s["tracks"]:
        rows.append({"field": f"track {t['name']}", "value": f"{t['notes']} notes, pitches "
                                                              f"{t['pitch_min']}..{t['pitch_max']}, "
                                                              f"instrument {t['instrument_hint'] or '-'}, "
                                                              f"CC lanes {','.join(map(str, t['cc_lanes'])) or '-'}"})
    return rows


def _status(args, config, r: Result) -> Result:
    from hx import nota_mcp
    nota_cfg = config.get("nota", {})
    exe = nota_mcp.installed_exe(str(nota_cfg.get("exe", "")))
    r.data["exe"] = str(exe) if exe else f"not found (configured: {nota_cfg.get('exe', '-') or 'none'})"
    r.checks.append(Check("install", OK if exe else FAIL,
                          "found" if exe else "Nota.App.exe not found; set [nota] exe in config/music.toml"))
    running = nota_mcp.process_running()
    r.data["running"] = "yes" if running else "no"
    r.checks.append(Check("app", OK if running else WARN, "" if running else "Nota is not running"))
    mem = nota_mcp.process_memory_mib()
    if mem is not None:
        r.data["memory_mib"] = mem
        # separate_stems leaks ~15-25 MB per call in Nota's process (measured, sw-hw72);
        # a bloated instance eventually crashes mid-mimic. Restart Nota between long runs.
        r.checks.append(Check("memory", WARN if mem > 1200 else OK,
                              f"{mem} MiB" + ("; restart Nota before a long mimic run (AI-model leak accumulates)" if mem > 1200 else "")))
    enabled, port = nota_mcp.settings_mcp_state()
    r.data["mcp_enabled_in_settings"] = "yes" if enabled else "no" if enabled is False else "unknown"
    url = getattr(args, "url", None) or str(nota_cfg.get("mcp_url", "http://127.0.0.1:3900/"))
    r.data["mcp_url"] = url
    client = nota_mcp.NotaMcp(url, timeout=4.0)
    try:
        client.initialize()
        tools = client.list_tools()
        r.data["mcp_tools"] = len(tools)
        r.checks.append(Check("mcp", OK, f"reachable ({len(tools)} tools)"))
    except Exception as e:
        hint = ("open Nota and enable AI control (Preferences -> Remote control; McpEnabled is currently off)"
                if enabled is False else
                "open Nota and enable AI control (Preferences -> Remote control)")
        r.checks.append(Check("mcp", WARN, f"not reachable at {url} ({type(e).__name__}); {hint}"))
    if port:
        r.data["mcp_port_in_settings"] = port
    r.data["piece_root"] = str(music.piece_root(config))
    return r


def _mimic(args, config, r: Result) -> Result:
    import shutil
    import tempfile
    from pathlib import Path

    from hx import nota_mcp
    from hx import music as music_core

    src = Path(args.audio)
    if not src.is_file():
        raise music_core.MusicError(f"audio file not found: {src}")
    if src.suffix.lower() not in (".wav", ".wave", ".flac", ".mp3", ".aif", ".aiff"):
        raise music_core.MusicError(f"unsupported audio {src.suffix!r} (want WAV/FLAC/MP3)")
    # Nota 0.62.3 crashes coreclr converting MP3 directly (reproduced 3x, sw-uaob):
    # decode everything non-WAV to WAV first. Conversion of a long clip can also take
    # minutes, so the client gets a long timeout (the 60 s default would give up early).
    sent = src
    if src.suffix.lower() not in (".wav", ".wave") or not music_core._is_pcm16_wav(src):
        sent = music_core.decode_to_wav(src, Path(tempfile.gettempdir()) / "hx-music" / f"{src.stem}.wav")
        r.data["decoded_wav"] = str(sent)
    overrides = _overrides(args.set)
    # 1) Tempo / time signature from the audio itself (heuristic; explicit flags win).
    detection = music_core.detect_tempo_and_timesig(sent)
    r.data["detected_bpm"] = detection.get("bpm")
    r.data["detected_time_sig"] = f"{detection.get('beats_per_bar')}/{detection.get('beat_unit')}"
    r.data["detection_confidence"] = detection.get("confidence")
    detected_sig = None
    if getattr(args, "time_sig", None):
        try:
            num, den = args.time_sig.split("/", 1)
            detected_sig = (int(num), int(den))
        except ValueError as e:
            raise music_core.MusicError(f"--time-sig wants N/D, got {args.time_sig!r}") from e
    elif detection.get("bpm") and detection.get("time_sig_confidence", 0) >= 0.25:
        detected_sig = (int(detection["beats_per_bar"]), int(detection["beat_unit"]))
    tempo_for_mimic = args.tempo
    tempo_from_detection = False
    if tempo_for_mimic is None and "tempo_bpm" in overrides:
        tempo_for_mimic = float(overrides["tempo_bpm"])
    if tempo_for_mimic is None and detection.get("bpm") and detection.get("confidence", 0) >= 0.3:
        tempo_for_mimic = float(detection["bpm"])
        tempo_from_detection = True
    from hx import muscriptor as _mx
    engine = args.engine or ("muscriptor" if _mx.model_path(config, args.model_size) else "nota")
    if engine == "muscriptor":
        return _mimic_muscriptor(args, config, r, src, sent, detection, overrides)
    url = args.url or str(config.get("nota", {}).get("mcp_url", "http://127.0.0.1:3900/"))
    client = nota_mcp.NotaMcp(url, timeout=1800.0)
    try:
        result = nota_mcp.mimic_audio(str(sent.resolve()), client=client, mode=args.mode,
                                      tempo_bpm=tempo_for_mimic, dry_run=args.dry_run,
                                      remove_tracks=args.remove_tracks,
                                      stems=not args.no_stems,
                                      drums_pitched=args.drums_pitched,
                                      apply_tempo_to_project=tempo_from_detection,
                                      mix_melody=not args.no_mix_melody)
    except nota_mcp.NotaMcpError as e:
        r.checks.append(Check("mimic", FAIL, str(e)))
        return r
    rep = result.get("report", {}) if isinstance(result, dict) else {}
    if args.dry_run:
        r.data["audio"] = str(src)
        r.data["mode"] = args.mode
        r.data["stems"] = not args.no_stems
        r.checks.append(Check("preflight", OK, "models installed; nothing was created"))
        return r
    if args.instrument:
        overrides["instrument_hint"] = args.instrument
    s = music_core.resolved_settings(config, None, overrides or None)
    title = src.stem
    hints = {"drums": "drums", "bass": "bass"}
    tracks_in = []
    for t in result.get("tracks") or []:
        hint = hints.get(t["name"].lower(), args.instrument or s.instrument_hint)
        tracks_in.append({**t, "instrument_hint": hint})
    if not tracks_in:
        tracks_in = [{"name": title, "notes": result["notes"], "cc_lanes": result["cc_lanes"]}]
    piece = music_core.piece_from_tracks(title, tracks_in, result["tempo_bpm"], s,
                                         beats_per_bar=detected_sig[0] if detected_sig else None,
                                         beat_unit=detected_sig[1] if detected_sig else None)
    piece["prompt"] = (f"mimic: {src.name} mode={args.mode} stems={not args.no_stems} "
                       f"(Nota basic-pitch/htdemucs via MCP, tempo {result['tempo_bpm']})")
    # Second opinion: tempo from the transcribed note onsets themselves. When the audio
    # estimate was not confident enough to apply, a confident note tempogram retimes the
    # piece (seconds-domain timing is unchanged; beats rescale to the new tempo).
    note_tempo = music_core.detect_tempo_from_onsets(
        sorted(n["start"] * 60.0 / float(piece["settings"]["tempo_bpm"])
               for t in piece["tracks"] for n in t["notes"]))
    piece["source_analysis"] = {"tempo_detection": detection, "note_tempo": note_tempo,
                                "mimic_report": rep}
    # Consensus: two independent estimates (audio tempogram, note tempogram) agreeing
    # within 6% is strong evidence even when each is individually low-confidence.
    consensus_bpm = None
    if (detection.get("bpm") and note_tempo.get("bpm")
            and detection.get("confidence", 0) >= 0.15 and note_tempo.get("confidence", 0) >= 0.15):
        a, b = float(detection["bpm"]), float(note_tempo["bpm"])
        if abs(a - b) <= 0.06 * (a + b) / 2:
            wa, wb = detection["confidence"], note_tempo["confidence"]
            consensus_bpm = (a * wa + b * wb) / (wa + wb)
    piece["source_analysis"]["tempo_consensus_bpm"] = round(consensus_bpm, 1) if consensus_bpm else None
    retime_to = consensus_bpm
    if retime_to is None and note_tempo.get("bpm") and note_tempo.get("confidence", 0) >= 0.5:
        retime_to = float(note_tempo["bpm"])
    if (not tempo_from_detection and args.tempo is None and "tempo_bpm" not in overrides
            and retime_to
            and abs(retime_to - float(piece["settings"]["tempo_bpm"]))
            > 0.02 * float(piece["settings"]["tempo_bpm"])):
        piece = music_core.retime_piece(piece, float(retime_to))
        piece["source_analysis"]["retimed_to_bpm"] = round(float(retime_to), 1)
        r.data["retimed_to_bpm"] = round(float(retime_to), 1)
    directory = music_core.piece_dir(args.name or music_core.slugify(title), config, getattr(args, "out", None))
    if directory.exists() and (directory / "plan.json").exists():
        raise music_core.MusicError(
            f"{directory} already exists; edit it instead or pick --name")
    music_core.save_piece(piece, directory, piece["prompt"])
    shutil.copy2(src, directory / f"source{src.suffix.lower()}")
    # 3) Similarity check (on by default): deterministic metrics + local-LLM verdict.
    if not args.no_check:
        metrics = music_core.similarity_metrics(sent, piece)
        verdict = music_core.similarity_verdict(metrics, config, target=_llm_target(args, config))
        import json as _json
        (directory / "similarity.json").write_text(_json.dumps(verdict, indent=1), encoding="utf-8")
        r.data["similarity_verdict"] = verdict.get("verdict")
        r.data["similarity"] = metrics
        r.checks.append(Check("similarity", OK if verdict.get("verdict") == "similar" else WARN,
                              f"{verdict.get('verdict')} (chroma {metrics['chroma_cosine']}, "
                              f"onset F1 {metrics['onset_f1']}); details in similarity.json"))
    r.data["piece"] = directory.name
    r.data["directory"] = str(directory)
    r.data["source_audio"] = str(directory / f"source{src.suffix.lower()}")
    r.data["nota_audio_track"] = rep.get("audio_track_id")
    r.data["nota_midi_track"] = rep.get("midi_track_id")
    r.tables["summary"] = _summary_rows(piece)
    r.checks.append(Check("mimic", OK, f"transcribed {len(result['notes'])} note(s) -> {directory.name}.mid "
                                      f"(editable via hx music edit / in Nota; tracks "
                                      f"{'removed from' if args.remove_tracks else 'left lined up in'} Nota)"))
    return r


def _mimic_muscriptor(args, config, r: Result, src, sent, detection, overrides) -> Result:
    import json as _json
    import shutil
    import sys
    import tempfile
    from pathlib import Path

    from hx import music as music_core
    from hx import muscriptor as mx

    cfg = config.get("muscriptor", {})
    instruments = args.instruments if getattr(args, "instruments", None) is not None \
        else str(cfg.get("instruments", mx.DEFAULT_INSTRUMENTS))
    if args.dry_run:
        if mx.model_path(config, getattr(args, "model_size", None)) is None and getattr(args, "model_size", None):
            r.checks.append(Check("preflight", FAIL, "muscriptor weights not found for that size (see config [muscriptor])"))
            return r
        r.data["audio"] = str(src)
        r.data["engine"] = "muscriptor"
        r.data["instruments"] = instruments
        r.checks.append(Check("preflight", OK, "muscriptor weights present; nothing was created"))
        return r
    passes_n = max(1, int(getattr(args, "passes", 1) or 1))
    mid = Path(tempfile.gettempdir()) / "hx-music" / f"{src.stem}-muscriptor.mid"
    pass_mids: list[Path] = []
    pass_reports: list[dict] = []
    choices: list[dict] = []
    try:
        if passes_n > 1:
            passes_tracks = []
            for pi, preset in enumerate(mx.PASS_PRESETS[:passes_n]):
                if preset["beam_size"] > 1:
                    dur = music_core.audio_duration_s(sent)
                    if dur and dur > 60.0:
                        # Beam-4 on a 144 s file ran 85+ min without finishing (measured
                        # 2026-12-15, sw-tk2z) — greedy/sampling passes only for long audio.
                        pass_reports.append({"label": preset["label"], "skipped": f"beam search on {dur:.0f}s audio (too slow; use --passes with greedy/sampling)"})
                        continue
                pmid = Path(tempfile.gettempdir()) / "hx-music" / f"{src.stem}-muscriptor-pass{pi}.mid"
                inst = instruments if preset["instruments"] is None else preset["instruments"]
                mx.transcribe(sent, pmid, config, model_size=getattr(args, "model_size", None),
                              instruments=inst, beat_scale=getattr(args, "beat_scale", 1.0),
                              sampling=preset["sampling"], beam_size=preset["beam_size"])
                ptr, _ptm, pmed, _pbpb, _pbu = mx.midi_tracks(pmid)
                passes_tracks.append(ptr)
                pass_mids.append(pmid)
                pass_reports.append({"label": preset["label"], "instruments": inst,
                                     "median_bpm": round(pmed, 1),
                                     "notes": sum(len(t["notes"]) for t in ptr)})
                print(f"[mimic] pass {pi} ({preset['label']}) done: {pass_reports[-1]['notes']} notes",
                      file=sys.stderr, flush=True)
            selected, choices = mx.select_best_segments(passes_tracks, sent)
            _t0, tempo_map, median_bpm, bpb, bu = mx.midi_tracks(pass_mids[0])
            tracks = [{"name": t["name"], "instrument_hint": t["name"],
                       "notes_s": t["notes_s"]} for t in selected]
        else:
            mx.transcribe(sent, mid, config, model_size=getattr(args, "model_size", None),
                          instruments=instruments, beat_scale=getattr(args, "beat_scale", 1.0))
            pass_mids = [mid]
            tracks, tempo_map, median_bpm, bpb, bu = mx.midi_tracks(mid)
            selected = None
    except mx.MuscriptorError as e:
        r.checks.append(Check("mimic", FAIL, str(e)))
        return r
    if args.instrument:
        overrides["instrument_hint"] = args.instrument
        for t in tracks:
            t["instrument_hint"] = args.instrument
    s = music_core.resolved_settings(config, None, overrides or None)
    # Time signature: explicit --time-sig / --set wins, else MuScriptor's detected meter.
    sig = None
    if getattr(args, "time_sig", None):
        try:
            num, den = args.time_sig.split("/", 1)
            sig = (int(num), int(den))
        except ValueError as e:
            raise music_core.MusicError(f"--time-sig wants N/D, got {args.time_sig!r}") from e
    elif "beats_per_bar" not in overrides and "beat_unit" not in overrides:
        sig = (bpb, bu)
    if args.tempo is None and "tempo_bpm" in overrides:
        tempo_plan = float(overrides["tempo_bpm"])
    elif args.tempo is not None:
        tempo_plan = float(args.tempo)
    else:
        tempo_plan = float(median_bpm)
    title = src.stem
    if passes_n > 1:
        tracks = [{"name": t["name"], "instrument_hint": t.get("instrument_hint", t["name"]),
                   "notes": [{"pitch": n["pitch"], "start": n["start_s"] * tempo_plan / 60.0,
                              "length": max(0.05, n["length_s"] * tempo_plan / 60.0),
                              "velocity": n["velocity"]} for n in t["notes_s"]],
                   "cc_lanes": []} for t in tracks]
    piece_extra: dict = {}
    # Track cap semantics (sw-p8a1): the config max_tracks cap only applies when the user
    # gave an explicit --instruments list, in which case detected tracks are vector-matched
    # onto exactly that list. Without an explicit list there is no cap: keep every track
    # the transcription produced (replace the cap with the actual count for validation).
    if getattr(args, "instruments", None) is not None:
        wanted = [w.strip() for w in instruments.split(",") if w.strip()]
        tracks, match_report = mx.match_tracks_to_instruments(tracks, wanted)
        piece_extra["instrument_match"] = match_report
    s = s.merge({"max_tracks": max(1, len(tracks))})
    piece = music_core.piece_from_tracks(title, tracks, tempo_plan, s,
                                         beats_per_bar=sig[0] if sig else None,
                                         beat_unit=sig[1] if sig else None)
    if abs(tempo_plan - median_bpm) > 0.01:
        piece = music_core.retime_piece(piece, tempo_plan)
    else:
        piece["tempo_map"] = tempo_map
    piece["prompt"] = (f"mimic: {src.name} engine=muscriptor instruments={instruments} "
                       f"passes={passes_n} (median tempo {median_bpm:.1f} BPM from its tempo map)")
    piece["source_analysis"] = {
        "tempo_detection": detection,
        **piece_extra,
        "muscriptor": {"instruments": instruments, "median_bpm": round(median_bpm, 1),
                       "passes": pass_reports, "segment_choices": choices,
                       "model_size": getattr(args, "model_size", None) or cfg.get("model_size", "large")}}
    directory = music_core.piece_dir(args.name or music_core.slugify(title), config, getattr(args, "out", None))
    if directory.exists() and (directory / "plan.json").exists():
        raise music_core.MusicError(f"{directory} already exists; edit it instead or pick --name")
    music_core.save_piece(piece, directory, piece["prompt"])
    shutil.copy2(src, directory / f"source{src.suffix.lower()}")
    for pm in pass_mids:
        dest_name = pm.name.replace(f"{src.stem}-", "") if passes_n > 1 else "muscriptor-raw.mid"
        shutil.copy2(pm, directory / dest_name)
    r.data["engine"] = "muscriptor"
    r.data["passes"] = pass_reports or None
    r.data["muscriptor_median_bpm"] = round(median_bpm, 1)
    if not args.no_check:
        metrics = music_core.similarity_metrics(sent, piece)
        verdict = music_core.similarity_verdict(metrics, config, target=_llm_target(args, config))
        (directory / "similarity.json").write_text(_json.dumps(verdict, indent=1), encoding="utf-8")
        r.data["similarity_verdict"] = verdict.get("verdict")
        r.data["similarity"] = metrics
        r.checks.append(Check("similarity", OK if verdict.get("verdict") == "similar" else WARN,
                              f"{verdict.get('verdict')} (chroma {metrics['chroma_cosine']}, "
                              f"coverage {metrics['onset_coverage']}); details in similarity.json"))
    r.data["piece"] = directory.name
    r.data["directory"] = str(directory)
    r.data["source_audio"] = str(directory / f"source{src.suffix.lower()}")
    r.tables["summary"] = _summary_rows(piece)
    r.checks.append(Check("mimic", OK, f"muscriptor transcribed {len(piece['tracks'])} instrument track(s) "
                                      f"({sum(len(t['notes']) for t in piece['tracks'])} notes) -> {directory.name}.mid"))
    return r


ACTION = {"create": _create, "edit": _edit, "revise": _revise, "show": _show, "list": _list, "promote": _promote, "drive": _drive,
          "status": _status, "mimic": _mimic}
