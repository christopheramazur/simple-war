"""hx music: LLM-composed pieces for Nota (file core, MCP drive optional).

  hx music create "<prompt>" [--name N] [--llm TARGET] [--set k=v ...] [--dry-run]
      e.g. hx music create "violin scale with emphasis on every other note and consistent vibrato"
      writes D:/ai-music/<name>/ (<name>.mid, plan.json, settings.json, prompt.txt)
  hx music edit <name> "<prompt>" [--track T] [--range A:B] [--llm TARGET] [--set k=v ...] [--dry-run]
      e.g. hx music edit violin-scale "slow this piece down a bit in the middle"
      (a snapshot of the previous version lands in <name>/history/ first)
  hx music show <name>                summary of a stored piece
  hx music list                       every piece under piece_root
  hx music promote <name> [--force]   explicit opt-in copy into data/music/<name>/ (off by default)
  hx music drive <name> [--export FILE.wav] [--instrument-kind N] [--url URL]
      replay the stored plan into the open Nota project over its MCP server
  hx music mimic <audio> [--name N] [--mode melody|harmony] [--tempo BPM] [--remove-tracks] [--dry-run]
      transcribe a recording (WAV/FLAC/MP3) with Nota's basic-pitch model into an editable
      piece under piece_root (plan.json + .mid + a copy of the source audio). Needs Nota
      running with AI control on and the basic-pitch model installed (Settings -> Downloads
      -> AI Models); fails cleanly before creating any track otherwise. The audio and
      transcribed tracks stay lined up in the open Nota project unless --remove-tracks.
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
ACTIONS = ("create", "edit", "show", "list", "promote", "drive", "status", "mimic")


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    for name in ACTIONS:
        sp = sub.add_parser(name)
        sp.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
        sp.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)
        if name == "create":
            sp.add_argument("prompt", help="what to compose, in words")
            sp.add_argument("--name", help="piece folder name (default: from the piece title)")
        if name == "edit":
            sp.add_argument("name", help="piece name under piece_root")
            sp.add_argument("prompt", help="the edit to make, in words")
            sp.add_argument("--track", help="scope the edit to this track (name or index)")
            sp.add_argument("--range", metavar="A:B", help="scope the edit to beats A..B, e.g. 8:16")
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
    if src.suffix.lower() not in (".wav", ".wave"):
        sent = music_core.decode_to_wav(src, Path(tempfile.gettempdir()) / "hx-music" / f"{src.stem}.wav")
        r.data["decoded_wav"] = str(sent)
    url = args.url or str(config.get("nota", {}).get("mcp_url", "http://127.0.0.1:3900/"))
    client = nota_mcp.NotaMcp(url, timeout=1800.0)
    try:
        result = nota_mcp.mimic_audio(str(sent.resolve()), client=client, mode=args.mode,
                                      tempo_bpm=args.tempo, dry_run=args.dry_run,
                                      remove_tracks=args.remove_tracks)
    except nota_mcp.NotaMcpError as e:
        r.checks.append(Check("mimic", FAIL, str(e)))
        return r
    rep = result.get("report", {}) if isinstance(result, dict) else {}
    if args.dry_run:
        r.data["audio"] = str(src)
        r.data["mode"] = args.mode
        r.checks.append(Check("preflight", OK, "basic-pitch installed; nothing was created"))
        return r
    overrides = _overrides(args.set)
    if args.instrument:
        overrides["instrument_hint"] = args.instrument
    s = music_core.resolved_settings(config, None, overrides or None)
    title = src.stem
    piece = music_core.piece_from_transcription(
        title, title, result["notes"], result["cc_lanes"], result["tempo_bpm"], s)
    piece["prompt"] = f"mimic: {src.name} mode={args.mode} (Nota basic-pitch via MCP, tempo {result['tempo_bpm']})"
    directory = music_core.piece_dir(args.name or music_core.slugify(title), config, getattr(args, "out", None))
    if directory.exists() and (directory / "plan.json").exists():
        raise music_core.MusicError(
            f"{directory} already exists; edit it instead or pick --name")
    music_core.save_piece(piece, directory, piece["prompt"])
    shutil.copy2(src, directory / f"source{src.suffix.lower()}")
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


ACTION = {"create": _create, "edit": _edit, "show": _show, "list": _list, "promote": _promote, "drive": _drive,
          "status": _status, "mimic": _mimic}
