"""hx music create --score: notation, patterns, form checks and the staged run with a scripted model."""

from __future__ import annotations

import json

import pytest

from hx import music
from hx import music_score as ms
from hx.music import MusicError


def test_chords_and_degrees():
    assert ms.parse_chord("Am7/G") == ([9, 12, 16, 19], 7)
    assert ms.parse_chord("Ebmaj7")[0] == [3, 7, 10, 14]
    assert [ms.degree_pitch([0, 4, 7], 3, d) for d in (1, 3, 5, 8, 10)] == [48, 52, 55, 60, 64]
    with pytest.raises(MusicError):
        ms.parse_chord("H7")


def test_bars_are_cut_padded_and_tied():
    warns = []
    notes = ms.parse_bars(["C4:3 D4:2", "~:1 E4+G4:1", "x9:1 C5:4"], 3, 4, 0.5, warns.append)
    assert [(n["pitch"], n["start"], n["length"]) for n in notes] == [
        (60, 0, 3), (62, 3, 2), (64, 5, 1), (67, 5, 1), (72, 8, 4)]
    assert any("padded" in w for w in warns) and any("skipped" in w for w in warns)


def test_patterns_follow_chords_and_stay_in_range():
    sec = {"bars": 2, "chords": ["C G", "Am/E"]}
    bass = ms.render_part({"track": "b", "pattern": "bass", "octave": 2, "rhythm": [0, 2]}, sec, 4, print)["notes"]
    assert [n["pitch"] for n in bass] == [36, 43, 40, 40]
    arp = ms.render_part({"track": "a", "pattern": "arp", "step": 0.5, "ring": 3, "from_bar": 2}, sec, 4, print)["notes"]
    assert arp[0]["start"] == 4 and max(n["start"] + n["length"] for n in arp) <= 8
    fade = ms.render_part({"track": "a", "pattern": "sustain", "volume": [0, 1]}, sec, 4, print)["lanes"][11]
    assert fade[0]["value"] == 0 and fade[-1]["value"] > 100


def test_late_entry_is_not_delayed_twice():
    sec = {"bars": 4, "chords": ["C"]}
    for bars in (["", "", "C4:4", "D4:4"], ["C4:4", "D4:4"]):
        got = ms.render_part({"track": "h", "from_bar": 3, "bars": bars}, sec, 4, print)["notes"]
        assert [(n["pitch"], n["start"]) for n in got] == [(60, 8), (62, 12)]


def _form(bars=4):
    sec = {"bars": bars, "bpm": 120, "bpm_end": 120, "chords": ["C", "G"], "parts": {"Piano": "tune", "Kit": "beat"}}
    return {"title": "T", "key_root": "C", "key_mode": "major", "beats_per_bar": 4, "target_seconds": [16, 16],
            "tracks": [{"name": "Piano", "gm": 0}, {"name": "Kit", "gm": "drums"}, {"name": "Horn", "gm": 60}],
            "motifs": [{"name": "m", "bars": ["C4:4"], "use": "all"}],
            "sections": [{**sec, "name": "One"}, {**sec, "name": "Two"}], "loop": {**sec, "name": "Bed"}}


def test_form_length_is_checked():
    assert ms.check_form(_form())["seconds"] == 16
    with pytest.raises(MusicError, match="change the number of bars"):
        ms.check_form(_form(bars=16))


def test_staged_run_retries_and_writes_everything(tmp_path):
    good = {"parts": [{"track": "piano", "bars": ["C4:1 E4:1 G4:2"], "velocity": 0.8},
                      {"track": "Kit", "hits": {"kick": [0, 2]}}]}
    script = [_form(bars=16), _form(), good, {"parts": []}, good, good]
    seen = []

    def call(messages, label, think):
        seen.append((label, messages[-1]["content"]))
        return json.loads(json.dumps(script.pop(0)))

    config = {**music.load_config(), "piece_root": str(tmp_path)}
    piece, d = ms.create_score("a tune", "tune", config, call=call)
    assert [s for s, _ in seen] == ["form", "form", "section-loop", "section-01", "section-01", "section-02"]
    assert "rejected" in seen[1][1]
    assert {p.name for p in d.glob("sections/*.mid")} == {"01-one.mid", "02-two.mid"}
    assert (d / "tune-loop.mid").is_file() and (d / "NOTES.md").is_file()
    back = music.read_midi((d / "tune.mid").read_bytes())
    assert [(t["name"], t["channel"], t.get("program")) for t in back["tracks"]] == [("Piano", 0, 0), ("Kit", 9, None)]
    assert len(back["tracks"][0]["notes"]) == len(piece["tracks"][0]["notes"]) == 24
    assert piece["settings"]["bars"] == 8


def test_reference_from_nota_project(tmp_path):
    p = tmp_path / "x.nota"
    p.mkdir()
    (p / "project.json").write_text(json.dumps({"transport": {"bpm": 90, "timeSigNumerator": 4}, "tracks": [
        {"instrument": {"preset": {"name": "Pad"}}, "midiClips": [
            {"startBeat": 4, "notes": [{"pitch": 60, "start": 0, "length": 1, "velocity": 1}]}]}]}))
    text = ms.describe_reference(ms.load_reference(p))
    assert "90 BPM" in text and 'Track "Pad"' in text and "bar 2: 0=C4:1" in text


def test_revision_keeps_borrows_and_writes(tmp_path):
    good = {"parts": [{"track": "Piano", "bars": ["C4:1 E4:1 G4:2"]}, {"track": "Kit", "hits": {"kick": [0, 2]}}]}
    config = {**music.load_config(), "piece_root": str(tmp_path)}
    replies = [_form(), good, good, good]
    ms.create_score("a tune", "one", config, call=lambda m, label, think: json.loads(json.dumps(replies.pop(0))))
    other = tmp_path / "theirs" / "sections"
    other.mkdir(parents=True)
    note = {"pitch": 60, "start": 0.0, "length": 4.0, "velocity": 0.5}
    (other / "02-unused.mid").write_bytes(music.write_midi({"title": "x", "settings": music.Settings().to_dict(), "tracks": [
        {"name": "Synth Brass", "channel": 3, "program": 62, "notes": [note], "cc_lanes": []}]}))
    (other / "01-big-tune.mid").write_bytes(music.write_midi({"title": "x", "settings": music.Settings().to_dict(), "tracks": [
        {"name": "Violins", "channel": 2, "program": 48, "notes": [note], "cc_lanes": []},
        {"name": "Their Drums", "channel": 9, "notes": [{**note, "pitch": 36}], "cc_lanes": []}]}))
    plan = {"title": "Two", "concept": "c", "new_tracks": [{"name": "Lead", "gm": 81, "role": "lead"}], "sections": [
        {"use": "other", "section": "1", "transpose": 2}, {"use": "current", "section": "02"},
        {"use": "new", "based_on": "02", "name": "Turn", "bars": 2, "bpm": 120, "bpm_end": 60, "chords": ["Cm"],
         "parts": {"Lead": "line", "Synth Brass": "stab"}}]}
    seen = []
    script = [{**plan, "sections": [{"use": "other", "section": "9"}]}, plan,
              {"parts": [{"track": "Lead", "bars": ["Eb5:4"]}, {"track": "Synth Brass", "bars": ["C4:1"]}]}]

    def call(messages, label, think):
        seen.append((label, messages[-1]["content"]))
        return json.loads(json.dumps(script.pop(0)))
    piece, d = ms.revise_score("one", "borrow the big tune", "two", config, other=str(tmp_path / "theirs"), call=call)
    assert [s for s, _ in seen] == ["form", "form", "section-03"] and "rejected" in seen[1][1]
    by = {t["name"]: t for t in piece["tracks"]}
    assert by["Violins"]["notes"][0]["pitch"] == 62 and by["Lead"]["notes"][0]["start"] == 20
    assert by["Synth Brass"]["program"] == 62
    assert (d / "two-loop.mid").read_bytes() == (tmp_path / "one" / "one-loop.mid").read_bytes()
    assert 36 in {n["pitch"] for n in by["Kit"]["notes"]} and "Their Drums" not in by
    assert len({t["channel"] for t in piece["tracks"]}) == len(piece["tracks"])
    assert len(list((d / "sections").glob("*.mid"))) == 3 and (d / "two-loop.mid").is_file()
    assert ms.load_score(d)[0]["sections"][2]["name"] == "Turn"
    assert ms.load_score(tmp_path / "one")[1]["01"] == good


def test_channels_are_shared_only_between_tracks_never_heard_together():
    form = {"tracks": [{"name": f"T{i}", "gm": i} for i in range(18)]}
    tracks = {t["name"]: {} for t in form["tracks"]}
    active = [{f"T{i}" for i in range(10)}, {f"T{i}" for i in range(8, 18)}]
    ms.share_channels(form, active, tracks)
    for a in active:
        chans = [tracks[n]["channel"] for n in a]
        assert len(set(chans)) == len(chans) and 9 not in chans and max(chans) <= 15


def test_drive_preset_comes_from_the_midi_program():
    from hx import nota_mcp
    presets = [{"id": "twin/Soft Horns", "isInstrument": True, "builtinKind": 18, "displayName": "Soft Horns"}]
    assert nota_mcp.preset_for_program(presets, 60)[::2] == ("twin/Soft Horns", 18)
    assert nota_mcp.preset_for_program(presets, 0)[0] is None and ms.gm_name(60) == "french horn"


def test_spelled_chords_words_and_rests_are_understood():
    spans = ms.chord_spans(["D3+F3+A3:2 Bb2+D3+F3:2", "r", "G minor: G2:1 Bb2:1", "Dm7 r"], 4, 4)
    assert [(s[0], s[2], s[3]) for s in spans] == [(0, [2, 5, 9], 2), (2, [10, 14, 17], 10), (4, [10, 14, 17], 10),
                                                   (8, [7, 10, 14], 7), (12, [2, 5, 9, 12], 2)]


def test_a_saved_reply_is_used_before_asking_again():
    kept = []
    got = ms._ask(None, [], lambda raw: raw["ok"], 1, lambda label, raw: kept.append(label), "form", [{}, {"ok": 5}])
    assert got == 5 and kept == ["form-1"]
