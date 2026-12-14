import pytest

from hx import localmodel, providers
from hx.commands.llm import _size
from hx.localmodel import ProbeResult as R

CFG = """
[provider.bonsai]
name = "Bonsai"
kind = "local"
base_url = "http://127.0.0.1:8080/v1"
models = [{ alias = "think", model = "B.gguf" }]

# keep this comment
[provider.bonsai.server]
root = "C:/llm"
exe = "bin/llama-server.exe"
model = "models/B.gguf"
port = 8080
ctx = 32768  # probe result
args = ["-ngl", "99", "--jinja"]

[provider.other]
name = "Other"
kind = "local"

[provider.other.server]
root = "x"
exe = "e"
model = "m"
ctx = 1
args = ["--agent"]
"""


@pytest.fixture
def cfg(tmp_path, monkeypatch):
    f = tmp_path / "providers.toml"
    f.write_text(CFG)
    monkeypatch.setattr(providers, "PROVIDERS_FILE", f)
    return f


def test_command_built_from_config(cfg):
    cmd = localmodel.command("bonsai")
    assert cmd[0].replace("\\", "/") == "C:/llm/bin/llama-server.exe"
    assert cmd[cmd.index("-c") + 1] == "32768" and "--jinja" in cmd
    assert localmodel.command("bonsai", ctx=65536)[cmd.index("-c") + 1] == "65536"


def test_agent_flag_refused(cfg):
    with pytest.raises(ValueError, match="--agent"):
        localmodel.command("other")


def test_apply_ctx_rewrites_only_server_section(cfg):
    localmodel.apply_ctx("bonsai", 98304)
    text = cfg.read_text()
    assert "ctx = 98304" in text and "# keep this comment" in text
    assert "ctx = 1\n" in text  # other provider untouched
    assert providers.load()["bonsai"].server["ctx"] == 98304
    with pytest.raises(ValueError):
        localmodel.apply_ctx("nope", 1)


def test_choose_largest_fit_at_full_speed():
    results = [
        R(204800, loaded=False, error="out of memory"),
        R(163840, loaded=True, fill_ok=True, gen_tps=6.0),   # loaded but spilled to shared memory
        R(131072, loaded=True, fill_ok=False, gen_tps=24.0),  # prefill failed
        R(98304, loaded=True, fill_ok=True, gen_tps=24.5),
        R(32768, loaded=True, fill_ok=True, gen_tps=25.0),
    ]
    assert localmodel.choose(results) == 98304
    assert localmodel.choose([R(1, loaded=False)]) is None


def test_size_parse():
    assert _size("96k") == 98304 and _size("32768") == 32768


def test_required_free_uses_measured_footprint(cfg, tmp_path, monkeypatch):
    monkeypatch.setattr(localmodel, "state_dir", lambda pid="bonsai": tmp_path)
    assert localmodel.required_free_mib("bonsai") == localmodel.FALLBACK_FREE_MIB
    localmodel._save_footprint("bonsai", 32768, 9400)
    assert localmodel.required_free_mib("bonsai") == 9400 + localmodel.MARGIN_MIB
    assert localmodel.required_free_mib("bonsai", ctx=65536) == localmodel.FALLBACK_FREE_MIB
    monkeypatch.setattr(localmodel, "vram_used_mib", lambda: 2300)
    monkeypatch.setattr(localmodel, "vram_total_mib", lambda: 12288)
    assert localmodel.can_start("bonsai") is None
    monkeypatch.setattr(localmodel, "vram_used_mib", lambda: 3000)
    assert "need 9912" in localmodel.can_start("bonsai")


def test_bonsai_verb_takes_another_local_provider(cfg, monkeypatch, tmp_path):
    """hx bonsai --provider ID (now hx llm) drives any local provider (sw-ajgw: Qwen4 beside Bonsai), through the broker."""
    import argparse

    from hx import gpu
    from hx.commands import bonsai

    class NoGPU(gpu.Backend):
        def healthy(self, p):
            return False

        def vram(self):
            return 0, 12288

    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    p = argparse.ArgumentParser()
    bonsai.add_args(p)
    started = []
    monkeypatch.setattr(localmodel, "start", lambda pid, ctx=None, overrides=None: (started.append(pid), (True, "ok"))[1])
    b = gpu.Broker(backend=NoGPU(), log=lambda m: None)
    r = bonsai.run(p.parse_args(["start", "--provider", "other"]), b)
    assert started == ["other"] and r.data["url"] == "http://127.0.0.1:8080/v1"
    bonsai.run(p.parse_args(["start"]), b)
    assert started[-1] == "bonsai", "without --provider: the text profile = local_model (unset here, so Bonsai)"


def test_local_model_setting_picks_the_default(cfg):
    """sw-0rao: one top-level setting says which local model everything uses."""
    assert providers.local_model() == "bonsai", "unset: Bonsai, as before"
    cfg.write_text('local_model = "other"\n' + CFG)
    assert localmodel.default() == "other"
    assert localmodel.state_dir().name == "other"


def test_routing_skips_disabled_providers():
    from hx.bench import routing
    from hx.providers import Provider
    roster = {"old": Provider(id="old", name="o", kind="local", enabled=False),
              "new": Provider(id="new", name="n", kind="local")}
    targets = {"o": {"provider": "old", "model": "o"}, "n": {"provider": "new", "model": "n"}}
    rows = [{"suite_version": routing.SUITE_VERSION, "target": t, "task_class": "c", "size": "s", "level": "L1",
             "passed": True, "latency_s": lat} for t, lat in (("o", 1.0), ("n", 9.0))]
    (route,) = routing.build(rows, targets, roster)
    assert route["target"] == "n" and [c["target"] for c in route["candidates"]] == ["n"]
