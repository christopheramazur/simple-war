import json

import pytest

from hx import settings as st


@pytest.fixture
def files(tmp_path, monkeypatch):
    f, sj = tmp_path / "settings.toml", tmp_path / "settings.json"
    sj.write_text(json.dumps({"hooks": {"x": 1}, "env": {"OTHER": "keep", "DISABLE_AUTO_COMPACT": "1"}}))
    monkeypatch.setattr(st, "FILE", f)
    monkeypatch.setattr(st, "CLAUDE_SETTINGS", sj)
    return f, sj


def test_set_validates_and_round_trips(files):
    assert st.set_value("claude-code", "prompt_cache_ttl", "1h") == "1h"
    assert st.set_value("llama.qwen4", "cache_type_k", "q8_0") == "q8_0"
    assert st.set_value("llama.qwen4", "context_shift", "off") is False
    with pytest.raises(ValueError, match="5m"):
        st.set_value("claude-code", "prompt_cache_ttl", "2h")
    with pytest.raises(ValueError, match="no setting"):
        st.set_value("claude-code", "nope", "1")
    vals = st.flat(st.load())
    assert vals["claude-code"]["prompt_cache_ttl"] == "1h" and vals["llama.qwen4"]["cache_type_k"] == "q8_0"
    assert "CLAUDE_CODE_PROMPT_CACHE_TTL" in files[0].read_text()  # every knob is documented in the file


def test_apply_claude_merges_env_only(files):
    st.set_value("claude-code", "prompt_cache_ttl", "1h")
    st.set_value("claude-code", "autocompact_pct", "70")
    out = st.apply_claude()
    data = json.loads(files[1].read_text())
    assert data["hooks"] == {"x": 1}
    assert data["env"] == {"OTHER": "keep", "CLAUDE_CODE_PROMPT_CACHE_TTL": "1h", "CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "70"}
    assert out["removed"] == ["DISABLE_AUTO_COMPACT"]  # unset in settings.toml -> Claude Code's default
    assert st.apply_claude() == {"set": {}, "removed": []}


def test_llama_args_replace_append_and_skip(files):
    st.set_value("llama.qwen4", "ctx", "32768")
    st.set_value("llama.qwen4", "cache_type_k", "q8_0")
    st.set_value("llama.qwen4", "cache_prompt", "false")
    cmd = ["D:/x/llama-server.exe", "-m", "m.gguf", "-c", "65536", "--cache-type-k", "q4_0", "--jinja"]
    out = st.llama_args("qwen4", cmd)
    assert out[:3] == cmd[:3] and "--jinja" in out
    assert out[out.index("-c") + 1] == "32768" and out.count("-c") == 1
    assert out[out.index("--cache-type-k") + 1] == "q8_0" and out.count("--cache-type-k") == 1
    assert "--no-cache-prompt" in out
    assert st.llama_args("other", cmd) == cmd
    assert st.llama_args("qwen4", ["python.exe", "main.py"]) == ["python.exe", "main.py"]
