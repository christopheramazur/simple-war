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
