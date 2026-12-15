"""hx music: settings precedence, deterministic materialisation, MIDI round trip, scoped edits,
promote gating, and the Nota MCP replay against a fake transport (no LLM, no Nota, no GPU)."""

from __future__ import annotations

import json

import pytest

from hx import music, nota_mcp


def _config(tmp_path=None):
    return {"piece_root": str(tmp_path / "ai-music") if tmp_path else "D:/ai-music",
            "promote_root": "data/music",
            "defaults": {"tempo_bpm": 120.0, "beats_per_bar": 4, "beat_unit": 4, "key_root": "C",
                         "key_mode": "major", "bars": 4, "velocity": 0.8, "accent_velocity": 1.0,
                         "accent_every": 0, "instrument_hint": "violin", "max_tracks": 4,
                         "vibrato": {"enabled": False, "controller": 1, "depth_cc": 64, "rate_hz": 5.0,
                                     "delay_beats": 0.5},
                         "tempo_shape": {"kind": "none", "percent": -20.0, "region": "middle"}},
            "llm": {"profile": "", "temperature": 0.3, "max_tokens": 8192, "timeout_s": 900},
            "nota": {"mcp_url": "http://127.0.0.1:3900/", "export_format": "wav"}}


def _scale_plan(**settings):
    notes = [{"pitch": 60 + i, "start": float(i), "length": 1.0, "velocity": 0.5} for i in range(8)]
    s = {"tempo_bpm": 100.0, "accent_every": 2, "accent_velocity": 0.95, "velocity": 0.7,
         "vibrato": {"enabled": True, "depth_cc": 50, "rate_hz": 5.0, "delay_beats": 0.25}}
    s.update(settings)
    return {"title": "Violin Scale", "settings": s,
            "tracks": [{"name": "Lead", "instrument_hint": "violin", "notes": notes, "cc_lanes": []}]}


# ---------------------------------------------------------------- settings

def test_settings_precedence_config_then_prompt_then_set():
    cfg = _config()
    s = music.resolved_settings(cfg, {"tempo_bpm": 90.0}, {"tempo_bpm": 70.0})
    assert s.tempo_bpm == 70.0                     # explicit wins over prompt-derived
    s = music.resolved_settings(cfg, {"tempo_bpm": 90.0, "key_root": "G"})
    assert (s.tempo_bpm, s.key_root) == (90.0, "G")  # prompt wins over config file
    s = music.resolved_settings(cfg)
    assert (s.tempo_bpm, s.key_root, s.instrument_hint) == (120.0, "C", "violin")


def test_parse_set_item_dotted_and_coercion():
    assert music.parse_set_item("tempo_bpm=90") == ("tempo_bpm", 90)
    assert music.parse_set_item("vibrato.enabled=true") == ("vibrato", {"enabled": True})
    assert music.parse_set_item("vibrato.depth_cc=40")[1]["depth_cc"] == 40


def test_pitch_names():
    assert music.parse_pitch("C4") == 60
    assert music.parse_pitch("Bb3") == 58
    assert music.parse_pitch(69) == 69
    with pytest.raises(music.MusicError):
        music.parse_pitch("H2")


# ---------------------------------------------------------------- materialisation

def test_accent_every_other_note_and_vibrato_lane():
    piece = music.validate_piece(_scale_plan(), music.resolved_settings(_config(), _scale_plan()["settings"]))
    vels = [n["velocity"] for n in piece["tracks"][0]["notes"]]
    assert vels == [0.7, 0.95, 0.7, 0.95, 0.7, 0.95, 0.7, 0.95]     # every 2nd (1-based) emphasised
    lanes = piece["tracks"][0]["cc_lanes"]
    assert len(lanes) == 1 and lanes[0]["controller"] == 1 and lanes[0]["generated"] is True
    assert all(0 <= p["value"] <= 127 for p in lanes[0]["points"])
    assert max(p["value"] for p in lanes[0]["points"]) == 50        # depth honoured
    assert music.validate_piece(piece, music.Settings.from_dict(piece["settings"]))["tracks"][0]["notes"] == \
        piece["tracks"][0]["notes"]                                  # idempotent


def test_vibrato_lane_on_short_notes_still_generates():
    # 8th notes (0.5 beats) with the default 0.5-beat delay: regression (sw-fgpa live drive) —
    # the lane used to come out empty because vib_start >= note end for every note.
    notes = [{"pitch": 60 + i, "start": i * 0.5, "length": 0.5, "velocity": 0.8} for i in range(8)]
    plan = {"title": "t", "tracks": [{"name": "Lead", "notes": notes, "cc_lanes": []}]}
    s = music.Settings(vibrato={"enabled": True, "controller": 1, "depth_cc": 64, "rate_hz": 5.0,
                                "delay_beats": 0.5})
    piece = music.validate_piece(plan, s)
    lanes = piece["tracks"][0]["cc_lanes"]
    assert len(lanes) == 1 and len(lanes[0]["points"]) >= 8
    assert max(p["value"] for p in lanes[0]["points"]) == 64


def test_tempo_shape_dip_middle_third():
    s = music.Settings(tempo_bpm=100.0)
    piece = music.validate_piece(_scale_plan(), s)
    music.apply_tempo_shape(piece, -20.0)
    tm = piece["tempo_map"]
    assert tm[0] == {"beat": 0.0, "bpm": 100.0, "generated": True}
    assert tm[1]["bpm"] == 80.0                                       # -20% of 100
    assert 0 < tm[1]["beat"] < tm[2]["beat"] < 8.0
    assert tm[2]["bpm"] == 100.0


def test_validation_rejects_and_clamps():
    with pytest.raises(music.MusicError):
        music.validate_piece({"tracks": []}, music.Settings())
    plan = _scale_plan()
    plan["tracks"][0]["notes"][0]["pitch"] = "C4"
    plan["tracks"][0]["notes"][0]["velocity"] = 9.0
    piece = music.validate_piece(plan, music.resolved_settings(_config()))
    assert piece["tracks"][0]["notes"][0]["pitch"] == 60
    assert piece["tracks"][0]["notes"][0]["velocity"] == 1.0         # clamped to <= 1 (no accent pattern here)


# ---------------------------------------------------------------- create with a fake LLM

def test_create_piece_writes_folder_and_midi(tmp_path):
    cfg = _config(tmp_path)
    piece, directory = music.create_piece("violin scale…", name="violin-scale", config=cfg,
                                          call=lambda messages: _scale_plan())
    assert (directory / "violin-scale.mid").is_file()
    assert (directory / "prompt.txt").read_text().startswith("violin scale")
    saved = json.loads((directory / "settings.json").read_text())
    assert saved["accent_every"] == 2 and saved["vibrato"]["enabled"] is True
    assert music.load_piece(directory)["tracks"][0]["notes"] == piece["tracks"][0]["notes"]


def test_create_refuses_to_overwrite_existing(tmp_path):
    cfg = _config(tmp_path)
    music.create_piece("x", name="dup", config=cfg, call=lambda m: _scale_plan())
    with pytest.raises(music.MusicError, match="already exists"):
        music.create_piece("x", name="dup", config=cfg, call=lambda m: _scale_plan())


# ---------------------------------------------------------------- MIDI round trip

def test_midi_round_trip_notes_tempo_and_cc():
    piece = music.validate_piece(_scale_plan(), music.resolved_settings(_config(), _scale_plan()["settings"]))
    music.apply_tempo_shape(piece, -20.0)
    back = music.read_midi(music.write_midi(piece))
    assert back["settings"]["tempo_bpm"] == piece["tempo_map"][0]["bpm"]
    notes = back["tracks"][0]["notes"]
    assert [(n["pitch"], n["start"]) for n in notes] == [(n["pitch"], n["start"]) for n in piece["tracks"][0]["notes"]]
    assert [round(n["velocity"], 2) for n in notes] == [round(n["velocity"], 2) for n in piece["tracks"][0]["notes"]]
    cc = [l for l in back["tracks"][0]["cc_lanes"] if l["controller"] == 1]
    assert cc and len(cc[0]["points"]) >= 8
    assert back["tempo_map"][1]["bpm"] == pytest.approx(80.0)


# ---------------------------------------------------------------- scoped edits

def test_edit_ops_scoped_replace_and_tempo(tmp_path):
    cfg = _config(tmp_path)
    music.create_piece("scale", name="p", config=cfg, call=lambda m: _scale_plan())
    new_piece, directory, _ops = music.edit_piece(
        "p", "slow the middle down", config=cfg,
        call=lambda m: {"ops": [
            {"op": "set_tempo_map", "points": [{"beat": 0, "bpm": 100}, {"beat": 3, "bpm": 80}, {"beat": 6, "bpm": 100}]},
            {"op": "replace_notes", "track": "Lead", "range": [6, 8],
             "notes": [{"pitch": 72, "start": 6.0, "length": 1.0, "velocity": 0.9},
                       {"pitch": 74, "start": 7.0, "length": 1.0, "velocity": 0.9}]},
        ]})
    notes = new_piece["tracks"][0]["notes"]
    assert [n["pitch"] for n in notes] == [60, 61, 62, 63, 64, 65, 72, 74]   # only beats 6..8 replaced
    assert new_piece["tempo_map"][1]["bpm"] == 80.0
    assert list((directory / "history").iterdir())                            # snapshot taken


def test_edit_op_outside_range_is_rejected_atomically(tmp_path):
    cfg = _config(tmp_path)
    music.create_piece("scale", name="p", config=cfg, call=lambda m: _scale_plan())
    before = (music.piece_dir("p", cfg) / "p.mid").read_bytes()
    with pytest.raises(music.MusicError, match="outside its op range"):
        music.edit_piece("p", "bad", config=cfg,
                         call=lambda m: {"ops": [{"op": "replace_notes", "track": 0, "range": [0, 2],
                                                  "notes": [{"pitch": 60, "start": 5.0, "length": 1.0}]}]})
    assert (music.piece_dir("p", cfg) / "p.mid").read_bytes() == before      # nothing written


def test_transpose_and_velocity_ops():
    piece = music.validate_piece(_scale_plan(), music.resolved_settings(_config()))
    out = music.apply_ops(piece, [
        {"op": "transpose", "track": "Lead", "range": [0, 4], "semitones": 12},
        {"op": "set_velocities", "track": 0, "range": [4, 8], "velocity": 0.3},
    ])
    notes = out["tracks"][0]["notes"]
    assert [n["pitch"] for n in notes] == [72, 73, 74, 75, 64, 65, 66, 67]
    assert [n["velocity"] for n in notes[4:]] == [0.3] * 4


# ---------------------------------------------------------------- promote (opt-in, off by default)

def test_promote_is_explicit_and_gated(tmp_path, monkeypatch):
    cfg = _config(tmp_path)
    import hx.paths as paths
    monkeypatch.setattr(paths, "repo_root", lambda: tmp_path)
    music.create_piece("scale", name="p", config=cfg, call=lambda m: _scale_plan())
    dest = tmp_path / "data" / "music" / "p"
    assert not dest.exists()                                                 # nothing implicit
    out = music.promote("p", cfg)
    assert out == dest.resolve() and (dest / "p.mid").is_file()
    assert not (dest / "prompt.txt").exists()                                # workshop notes stay out of the game
    with pytest.raises(music.MusicError, match="already has files"):
        music.promote("p", cfg)
    music.promote("p", cfg, force=True)                                      # --force overwrites


# ---------------------------------------------------------------- Nota MCP replay (fake transport)

class _FakeNota:
    def __init__(self):
        self.calls = []
        self.next_track = 100

    def __call__(self, url, body, headers):
        method = body.get("method")
        if method == "initialize":
            return {"Mcp-Session-Id": "s1"}, json.dumps({"jsonrpc": "2.0", "id": body["id"],
                                                          "result": {"serverInfo": {"name": "Nota"}}})
        if method.startswith("notifications/"):
            return {}, ""
        name = body["params"]["name"]
        args = body["params"].get("arguments", {})
        self.calls.append((name, args))
        results = {
            "get_overview": {"masterTrackId": 999, "tracks": []},
            "list_instrument_kinds": [{"kind": 1, "name": "Synth"}, {"kind": 7, "name": "String Violin"}],
            "list_factory_presets": [
                {"id": "physical/Marimba", "displayName": "Marimba", "isInstrument": True,
                 "builtinKind": 2, "isMidiEffect": False, "category": "Mallets"},
                {"id": "twin/Slow Violins", "displayName": "Slow Violins", "isInstrument": True,
                 "builtinKind": 18, "isMidiEffect": False, "category": "Strings"},
                {"id": "volt/String Ensemble", "displayName": "String Ensemble", "isInstrument": True,
                 "builtinKind": 6, "isMidiEffect": False, "category": "Pads"}],
            "apply_factory_preset_in_place": "",
            "add_instrument_track": self._track(),
            "add_midi_clip": 0,
            "set_tempo": None, "add_automation_lane": 0, "set_automation_points": None, "list_automation": [],
            "export_master": "Exported x.wav",
        }
        result = results.get(name)
        text = json.dumps(result) if not isinstance(result, str) else result
        payload = json.dumps({"jsonrpc": "2.0", "id": body["id"],
                              "result": {"content": [{"type": "text", "text": text}]}})
        return {}, payload

    def _track(self):
        self.next_track += 1
        return self.next_track


def test_drive_piece_replays_plan_via_mcp():
    piece = music.validate_piece(_scale_plan(), music.resolved_settings(_config(), _scale_plan()["settings"]))
    music.apply_tempo_shape(piece, -20.0)
    fake = _FakeNota()
    report = nota_mcp.drive_piece(piece, client=nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake),
                                  export_path="D:/ai-music/p/p.wav")
    names = [n for n, _a in fake.calls]
    assert "set_clip_notes" in names and "set_clip_controller" in names      # vibrato CC1 lane replayed
    assert "set_automation_points" in names                                  # tempo dip on the master lane
    assert report["tracks"][0]["kind"] == 18                                 # created at the preset's kind (Twin)
    assert report["tracks"][0]["preset"] == "twin/Slow Violins"              # preset applied in place, not mallet init
    assert "apply_factory_preset_in_place" in names
    assert report["export"] == "Exported x.wav"
    notes_arg = [a for n, a in fake.calls if n == "set_clip_notes"][0]["notes"]
    assert notes_arg[0] == {"pitch": 60, "start": 0.0, "length": 1.0, "velocity": piece["tracks"][0]["notes"][0]["velocity"]}


def test_drive_refuses_when_nota_is_down():
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/",
                               transport=lambda u, b, h: (_ for _ in ()).throw(OSError("refused")))
    with pytest.raises(nota_mcp.NotaMcpError, match="enable AI control"):
        client.initialize()


def test_status_helpers_exe_and_settings(tmp_path):
    exe = tmp_path / "Nota.App.exe"
    assert nota_mcp.installed_exe(str(exe)) is None            # configured but absent
    exe.write_bytes(b"")
    assert nota_mcp.installed_exe(str(exe)) == exe
    settings = tmp_path / "settings.json"
    settings.write_text(json.dumps({"McpEnabled": False, "McpPort": 3900}), encoding="utf-8")
    assert nota_mcp.settings_mcp_state(settings) == (False, 3900)
    assert nota_mcp.settings_mcp_state(tmp_path / "missing.json") == (None, None)


def test_music_status_reports_install_and_unreachable_mcp(monkeypatch):
    from hx.commands import music as music_cmd
    import hx.nota_mcp as nm
    monkeypatch.setattr(nm, "installed_exe", lambda configured="": nm.Path("D:/Program Files/Nota/Nota.App.exe"))
    monkeypatch.setattr(nm, "process_running", lambda: False)
    monkeypatch.setattr(nm, "settings_mcp_state", lambda p=None: (False, 3900))

    class _Down:
        def __init__(self, *a, **kw):
            pass

        def initialize(self):
            raise nm.NotaMcpError("refused")

    monkeypatch.setattr(nm, "NotaMcp", _Down)
    args = type("A", (), {"action": "status"})()
    result = music_cmd._status(args, _config(), music_cmd.Result("music status"))
    statuses = {c.name: c.status for c in result.checks}
    assert statuses["install"] == "ok" and statuses["app"] == "warn" and statuses["mcp"] == "warn"
    assert result.data["mcp_enabled_in_settings"] == "no"


def test_choose_preset_prefers_literal_violin_over_mallet():
    presets = [
        {"id": "physical/Marimba", "displayName": "Marimba", "isInstrument": True, "builtinKind": 2, "category": "Mallets"},
        {"id": "twin/Slow Violins", "displayName": "Slow Violins", "isInstrument": True, "builtinKind": 18, "category": "Strings"},
        {"id": "twin/Solo Viola", "displayName": "Solo Viola", "isInstrument": True, "builtinKind": 18, "category": "Strings"},
        {"id": "fx/String Chorus", "displayName": "String Chorus", "isInstrument": False, "builtinKind": 25, "category": "Ensemble"}]
    assert nota_mcp.choose_preset(presets, "violin")[0] == "twin/Slow Violins"
    assert nota_mcp.choose_preset(presets, "cello")[0] is None
    assert nota_mcp.choose_preset([], "violin")[0] is None


class _FakeMimicNota:
    """Minimal Nota stand-in for mimic: model gate, session->arrangement, convert, readback."""

    def __init__(self, installed=True, stems_installed=True):
        self.installed = installed
        self.stems_installed = stems_installed
        self.calls = []

    def __call__(self, url, body, headers):
        method = body.get("method")
        if method == "initialize":
            return {"Mcp-Session-Id": "s1"}, json.dumps({"jsonrpc": "2.0", "id": body["id"], "result": {}})
        if method.startswith("notifications/"):
            return {}, ""
        name = body["params"]["name"]
        args = body["params"].get("arguments", {})
        self.calls.append((name, args))
        results = {
            "list_ai_models": [{"id": "basic-pitch", "name": "basic-pitch", "feature": "Convert to MIDI",
                                "installed": self.installed, "downloadMb": 14.1},
                               {"id": "htdemucs", "name": "htdemucs", "feature": "Separate Stems",
                                "installed": self.stems_installed, "downloadMb": 166.2}],
            "separate_stems": {"groupTrackId": 90, "stemTrackIds": [91, 92, 93, 94]},
            "rename_track": None,
            "get_overview": {"bpm": 132, "masterTrackId": 1000000, "tracks": [
                {"id": 43, "name": "x", "type": "instrument", "clips": [
                    {"index": 0, "startBeat": 2.0, "lengthBeats": 8, "isMidi": True}]},
                *[{"id": sid, "name": nm, "type": "audio", "clips": [
                    {"index": 0, "startBeat": 0.0, "lengthBeats": 8, "isMidi": False}]}
                    for sid, nm in ((91, "Drums"), (92, "Bass"), (93, "Other"), (94, "Vocals"))]]},
            "add_audio_track": 42,
            "add_session_audio_file": True,
            "session_slot_to_arrangement": 0,
            "convert_audio_to_midi": {"trackId": 43, "clipIndex": 0, "notes": 3},
            "get_clip_notes": [{"pitch": 60, "start": 0.0, "length": 0.5, "velocity": 0.9},
                               {"pitch": 64, "start": 0.5, "length": 0.5, "velocity": 0.7},
                               {"pitch": 67, "start": 1.0, "length": 1.0, "velocity": 0.8}],
            "get_clip_controllers": [{"ctl": 1, "name": "Mod wheel",
                                      "points": [{"beat": 0.25, "value": 0.5}]}],
            "remove_track": True,
            "trim_clip": None,
            "set_clip_notes": None,
        }
        result = results.get(name)
        text = json.dumps(result) if not isinstance(result, str) else result
        return {}, json.dumps({"jsonrpc": "2.0", "id": body["id"],
                                "result": {"content": [{"type": "text", "text": text}]}})


def test_mimic_refuses_before_creating_tracks_when_model_missing():
    fake = _FakeMimicNota(installed=False)
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    with pytest.raises(nota_mcp.NotaMcpError, match="basic-pitch.*isn't installed"):
        nota_mcp.mimic_audio("D:/rec.wav", client=client)
    assert [n for n, _ in fake.calls] == ["list_ai_models"]          # nothing created


def test_mimic_transcribes_to_absolute_notes_and_cleans_up():
    fake = _FakeMimicNota()
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    out = nota_mcp.mimic_audio("D:/rec.wav", client=client, mode="melody", remove_tracks=True, stems=False)
    names = [n for n, _ in fake.calls]
    assert "convert_audio_to_midi" in names and "add_session_audio_file" in names
    assert [n["pitch"] for n in out["notes"]] == [60, 64, 67]
    assert [n["start"] for n in out["notes"]] == [2.0, 2.5, 3.0]      # clip offset applied
    assert out["tempo_bpm"] == 132.0                                   # project tempo
    assert out["cc_lanes"][0]["points"][0] == {"beat": 2.25, "value": 64}
    assert names.count("remove_track") == 2
    piece = music.piece_from_transcription("rec", "rec", out["notes"], out["cc_lanes"],
                                           out["tempo_bpm"], music.Settings())
    assert music.read_midi(music.write_midi(piece))["tracks"][0]["notes"][0]["pitch"] == 60


def test_mimic_dry_run_creates_nothing():
    fake = _FakeMimicNota()
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    out = nota_mcp.mimic_audio("D:/rec.wav", client=client, dry_run=True, stems=False)
    assert out["report"]["dry_run"] is True
    assert all(not n.startswith(("add_", "session_", "convert")) for n, _ in fake.calls)


def test_mimic_stems_preflight_and_split():
    fake = _FakeMimicNota(stems_installed=False)
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    with pytest.raises(nota_mcp.NotaMcpError, match="htdemucs.*isn't installed"):
        nota_mcp.mimic_audio("D:/rec.wav", client=client)
    assert [n for n, _ in fake.calls] == ["list_ai_models"]

    fake = _FakeMimicNota()
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    out = nota_mcp.mimic_audio("D:/rec.wav", client=client, mode="melody")
    names = [n for n, _ in fake.calls]
    assert names.count("separate_stems") == 1 and names.count("convert_audio_to_midi") == 4
    modes = [a.get("mode") for n, a in fake.calls if n == "convert_audio_to_midi"]
    assert modes[0] == "harmony" and modes[1:] == ["melody"] * 3        # drums always harmony
    assert [t["name"] for t in out["tracks"]] == ["Drums", "Bass", "Other", "Vocals"]
    assert all(len(t["notes"]) == 3 for t in out["tracks"])
    assert [round(n["start"], 2) for n in out["tracks"][0]["notes"]] == [2.0, 2.5, 3.0]
    assert names.count("rename_track") == 4
    assert names.count("remove_track") == 6                              # 4 stem audio + group + carrier


def test_decode_to_wav_passthrough_and_duration(tmp_path):
    import wave as wavmod
    src = tmp_path / "tone.wav"
    with wavmod.open(str(src), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(48000)
        w.writeframes(b"\x00\x00" * 48000 * 2)
    assert music.decode_to_wav(src, tmp_path / "out.wav") == src          # WAV passes through
    assert music.audio_duration_s(src) == pytest.approx(1.0)
    out = music.decode_to_wav(src.with_suffix(".wav"), tmp_path / "x.wav")
    assert out == src


def test_decode_to_wav_converts_other_containers(tmp_path):
    # A WAV renamed .flac would fail miniaudio header sniffing by content, so instead decode
    # a real WAV through the non-WAV path by copying bytes to a .wav source is passthrough;
    # cover the converter itself on the smuggled extension via miniaudio-readable WAV->WAV:
    import wave as wavmod
    weird = tmp_path / "tone.aif"
    with wavmod.open(str(weird), "wb") as w:      # WAV container, AIFF name: miniaudio sniffs content
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(44100)
        w.writeframes(b"\x01\x00" * 4410)
    dst = music.decode_to_wav(weird, tmp_path / "out.wav")
    with wavmod.open(str(dst), "rb") as w:
        # miniaudio decode_file upmixes to stereo; rate is preserved, frames are the content.
        assert w.getframerate() == 44100 and w.getnframes() == 4410


def test_mimic_chunks_long_audio_and_merges(tmp_path):
    import wave as wavmod
    src = tmp_path / "long.wav"
    with wavmod.open(str(src), "wb") as w:      # 25 s stereo: 3 chunks at 10 s
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(48000)
        w.writeframes(b"\x00\x00" * 48000 * 25 * 2)
    fake = _FakeMimicNota()
    client = nota_mcp.NotaMcp("http://127.0.0.1:3900/", transport=fake)
    out = nota_mcp.mimic_audio(str(src), client=client, mode="harmony", stems=False)
    names = [n for n, _ in fake.calls]
    assert out["report"]["chunks"] == 3
    assert names.count("convert_audio_to_midi") == 3
    assert len(out["notes"]) == 9                                        # 3 per chunk, offsets applied
    starts = [round(n["start"], 2) for n in out["notes"]]
    assert starts == [2.0, 2.5, 3.0, 24.0, 24.5, 25.0, 46.0, 46.5, 47.0]  # 10 s at 132 bpm = 22 beats
    merged = [a for n, a in fake.calls if n == "set_clip_notes"]
    assert len(merged) == 1 and len(merged[0]["notes"]) == 9             # rewritten onto first track
    assert names.count("remove_track") == 5                              # 3 carrier audio + 2 extra MIDI


def test_slice_wav_chunks(tmp_path):
    import wave as wavmod
    src = tmp_path / "a.wav"
    with wavmod.open(str(src), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(8000)
        w.writeframes(b"\x00\x00" * 8000 * 25)
    chunks = music.slice_wav(src, 10.0, tmp_path / "chunks")
    assert [o for o, _ in chunks] == [0.0, 10.0, 20.0]
    assert all(p.is_file() for _, p in chunks)


def _click_wav(path, bpm=120.0, seconds=32.0, sr=22050, beats_per_bar=4, freq=261.63):
    import wave as wavmod
    import struct as _st
    beat_s = 60.0 / bpm
    n = int(sr * seconds)
    samples = [0.0] * n
    t = beat_s
    beat_i = 0
    while t < seconds - 0.1:
        amp = 1.0 if beat_i % beats_per_bar == 0 else 0.45
        for k in range(int(sr * 0.06)):
            idx = int(t * sr) + k
            if idx >= n:
                break
            env = amp * (2.71828 ** (-k / (sr * 0.015)))
            samples[idx] += env * (1 if (k // 7) % 2 == 0 else -1) * (0.6 + 0.4 * ((k * freq / sr) % 1))
        beat_i += 1
        t += beat_s
    with wavmod.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(b"".join(_st.pack("<h", max(-32767, min(32767, int(s * 20000)))) for s in samples))
    return path


def test_detect_tempo_and_timesig_on_click_track(tmp_path):
    wav = _click_wav(tmp_path / "clicks.wav", bpm=120.0)
    det = music.detect_tempo_and_timesig(wav)
    assert det["bpm"] == pytest.approx(120.0, abs=4.0)
    assert det["confidence"] > 0.3
    assert det["beats_per_bar"] in (4, 2, 8)          # accent every 4th; 2/8 are its divisors/multiples


def test_similarity_metrics_and_verdict(tmp_path):
    wav = _click_wav(tmp_path / "clicks.wav", bpm=120.0)
    s = music.Settings(tempo_bpm=120.0)
    notes = [{"pitch": 60, "start": float(i), "length": 0.8, "velocity": 0.9} for i in range(64)]
    piece = music.piece_from_transcription("t", "t", notes, [], 120.0, s)
    m = music.similarity_metrics(wav, piece)
    assert m["notes"] == 64 and m["duration_ratio"] == pytest.approx(1.0, abs=0.1)
    assert m["onset_f1"] > 0.5                         # note onsets sit on the clicks
    verdict = music.similarity_verdict(m, _config(),
                                       call=lambda msgs: {"verdict": "similar", "confidence": 0.9, "reasons": ["aligned"]})
    assert verdict["verdict"] == "similar" and verdict["metrics"] is m
    bad = music.similarity_verdict(m, _config(), call=lambda msgs: {"nope": 1})
    assert bad["verdict"] == "metrics-only"
    down = music.similarity_verdict(m, _config(), call=lambda msgs: (_ for _ in ()).throw(RuntimeError("gpu busy")))
    assert down["verdict"] == "metrics-only" and "gpu busy" in down["reasons"][0]


def test_choose_instrument_kind_fallback():
    kinds = [{"kind": 3, "name": "Piano"}]
    assert nota_mcp.choose_instrument_kind(kinds, "violin")[0] == 3
    assert nota_mcp.choose_instrument_kind([], "violin")[0] is None


def test_choose_instrument_kind_violin_synonym_prefers_physical():
    kinds = [{"kind": 1, "name": "Nota Sampler"}, {"kind": 2, "name": "Nota Physical"},
             {"kind": 6, "name": "Nota Volt"}]
    kind, why = nota_mcp.choose_instrument_kind(kinds, "violin")
    assert kind == 2 and "Physical" in why
    kind, _why = nota_mcp.choose_instrument_kind(
        [{"kind": 16, "name": "Nota Keys"}, {"kind": 2, "name": "Nota Physical"}], "piano")
    assert kind == 16
