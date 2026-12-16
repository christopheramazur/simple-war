"""The GPU lease broker and profiles (sw-vh75.7), on a fake GPU."""

import json

import pytest
from conftest import FakeGPU, fake_profiles, harness_server

from hx import gpu

PROVIDERS = """local_model = "qwen4"
[provider.qwen4]
name = "Q"
kind = "local"
models = [{ alias = "nothink", model = "Q4" }]
[provider.qwen4.server]
exe = "s.exe"
model = "m.gguf"
port = 8081
ctx = 65536
[provider.bonsai]
name = "B"
kind = "local"
[provider.bonsai.server]
exe = "s.exe"
model = "b.gguf"
port = 8080
"""
LLM = """default_text = "text"
[profile.text]
provider = "@local_model"
api = "openai"
shared = true
[profile.vision]
api = "openai"
exe = "llama.exe"
model = "q.gguf"
port = 8091
args = ["-c", "16384"]
cmd = ["{exe}", "-m", "{model}", "--port", "{port}", "{args}", "--log", "{art_root}/v.log"]
[profile.blender-job]
kind = "job"
vram_mib = 4000
"""


def _broker(be=None, pid=1000, log=None):
    return gpu.Broker(backend=be or FakeGPU(), profiles=fake_profiles(), log=(log.append if log is not None else lambda m: None), pid=pid)


# ---------------- profiles ----------------

def test_profiles_from_config_and_providers(tmp_path):
    (tmp_path / "llm.toml").write_text(LLM)
    (tmp_path / "providers.toml").write_text(PROVIDERS)
    (tmp_path / "art.toml").write_text('root = "D:/art"\n')
    ps = gpu.load(tmp_path / "llm.toml", tmp_path / "providers.toml", tmp_path / "art.toml")
    assert ps["text"].provider == "qwen4" and ps["text"].url == "http://127.0.0.1:8081" and ps["text"].model == "Q4"
    assert ps["vision"].cmd == ["llama.exe", "-m", "q.gguf", "--port", "8091", "-c", "16384", "--log", "D:/art/v.log"]
    assert ps["blender-job"].kind == "job" and ps["blender-job"].url is None and ps["blender-job"].vram_mib == 4000
    assert ps["bonsai"].provider == "bonsai", "a local provider no profile names gets its own profile"
    assert "qwen4" not in ps, "qwen4 is served by text, not twice"


def test_resolve_by_name_provider_or_default(tmp_path, monkeypatch):
    ps = fake_profiles()
    monkeypatch.setattr(gpu, "default_text", lambda path=None: "text")
    assert gpu.resolve(None, ps).name == "text"
    assert gpu.resolve("qwen4", ps).name == "text", "a provider id finds its profile"
    assert gpu.resolve("vision", ps).name == "vision"
    assert gpu.profile_for_provider("qwen4", ps).name == "text" and gpu.profile_for_provider("nope", ps) is None
    with pytest.raises(KeyError):
        gpu.resolve("nope", ps)


def test_real_config_parses():
    ps = gpu.load()
    assert {"text", "vision", "comfy", "blender-job"} <= set(ps)
    assert ps["vision"].port == 8091 and ps["comfy"].port == 8190 and ps["text"].api == "openai"


# ---------------- acquire ----------------

def test_acquire_starts_a_stopped_server_and_records_it(fake_gpu):
    b, be = fake_gpu
    le = b.acquire("text", "hx delegate")
    assert le.action == "started" and be.log == ["start"]
    rec = b.record(b.profiles["text"])
    assert rec["started_by"] == "hx delegate" and rec["idle_stop"] is True
    assert [x.id for x in b.leases()] == [le.id]
    b.release(le)
    assert b.leases() == []


def test_shared_server_is_joined_not_restarted(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    other = _broker(be, pid=2000)
    held = other.acquire("text", "hx worker")
    le = b.acquire("text", "hx delegate")
    assert le.action == "running" and be.log == [], "joined the running server; nothing started or stopped"
    assert {x.purpose for x in b.leases()} == {"hx worker", "hx delegate"}
    other.release(held)


def test_mode_running_refuses_when_down(fake_gpu):
    b, _ = fake_gpu
    with pytest.raises(gpu.Refused) as e:
        b.acquire("text", "hx delegate", mode="running")
    assert e.value.code == "down"


def test_refuses_when_another_process_holds_it_exclusively(fake_gpu):
    b, be = fake_gpu
    art = _broker(be, pid=2000)
    art.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    log = []
    with pytest.raises(gpu.Refused) as e:
        _broker(be, pid=3000, log=log).acquire("text", "hx delegate")
    assert e.value.code == "leased" and "hx art walk" in e.value.reason and "pid 2000" in e.value.reason
    assert any(m.startswith("refused:") and "hx art walk" in m for m in log), "the refusal is said, with the holder"


def test_exclusive_stops_an_idle_harness_server_and_restores_it(fake_gpu):
    b, be = fake_gpu
    harness_server(b, idle_stop=False)
    le = b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve", restore=True)
    assert le.action == "reserved" and be.log == ["stop"] and not be.up["text"]
    assert le.displaced[0]["profile"] == "text"
    assert b.release(le) == [("text", True, "restored")] and be.log == ["stop", "start"]
    assert b.record(b.profiles["text"])["idle_stop"] is False, "restored as it was: kept up"


def test_exclusive_refuses_a_busy_or_leased_or_foreign_holder(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    be.busy_["text"] = True
    with pytest.raises(gpu.Refused) as e:
        b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    assert e.value.code == "busy" and be.log == []
    be.busy_["text"] = False
    w = _broker(be, pid=2000)
    held = w.acquire("text", "hx worker")
    with pytest.raises(gpu.Refused) as e:
        b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    assert e.value.code == "leased" and "hx worker" in e.value.reason
    w.release(held)
    (gpu.state_dir() / "servers" / "text.json").unlink()  # running, but nobody in the harness started it
    with pytest.raises(gpu.Refused) as e:
        b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    assert e.value.code == "foreign" and "did not start" in e.value.reason and be.log == []


def test_may_stop_false_refuses_instead_of_stopping(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    with pytest.raises(gpu.Refused) as e:
        b.acquire("vision", "rater", may_stop=False)
    assert e.value.code == "nostop" and be.up["text"]


def test_non_exclusive_start_displaces_only_when_vram_is_short(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    le = b.acquire("blender-job", "hx art skin", exclusive=False, mode="reserve")
    assert be.log == [] and be.up["text"], "1000 MiB fits beside the text model"
    b.release(le)
    le = b.acquire("vision", "rater")
    assert be.log == ["stop", "start"] and be.up["vision"] and not be.up["text"]
    b.release(le)


def test_not_enough_vram_refuses_with_numbers_and_restores(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    be.extra = 1500  # something outside the harness holds 1.5 GB: comfy no longer fits
    with pytest.raises(gpu.Refused) as e:
        b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve", restore=True)
    assert e.value.code == "vram" and "MiB free" in e.value.reason
    assert be.log == ["stop", "start"], "the text model was put back after the refusal"


def test_failed_start_is_a_refusal(fake_gpu):
    b, be = fake_gpu
    be.fail_start.add("text")
    with pytest.raises(gpu.Refused) as e:
        b.acquire("text", "hx delegate")
    assert e.value.code == "failed" and "boom" in e.value.reason and b.leases() == []


# ---------------- crash recovery ----------------

def test_stale_lease_of_a_dead_process_is_released(fake_gpu):
    b, be = fake_gpu
    gone = _broker(be, pid=2000)
    gone.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    be.dead.add(2000)  # the art run crashed without releasing
    log = []
    le = _broker(be, pid=3000, log=log).acquire("text", "hx delegate")
    assert le.action == "started"
    assert any("stale lease" in m and "hx art walk" in m and "pid 2000" in m for m in log)
    assert [x.pid for x in b.leases()] == [3000]


def test_stale_broker_lock_is_broken(fake_gpu):
    b, be = fake_gpu
    (gpu.state_dir() / "broker.lock").write_text(json.dumps({"pid": 2000, "purpose": "hx worker", "ts": 0}))
    be.dead.add(2000)
    assert b.acquire("text", "hx delegate").action == "started"
    assert not (gpu.state_dir() / "broker.lock").exists()


def test_reused_pid_is_not_the_holder(fake_gpu, monkeypatch):
    b, _ = fake_gpu
    real = gpu.Backend()
    monkeypatch.setattr(gpu, "pid_alive", lambda pid: True)
    monkeypatch.setattr(gpu, "pid_ctime", lambda pid: 500.0)
    assert real.pid_alive(7, 500.0) and not real.pid_alive(7, 100.0)


def test_this_process_is_alive():
    import os
    assert gpu.pid_alive(os.getpid()) and gpu.pid_ctime(os.getpid()) is not None


# ---------------- idle stop and manual stop ----------------

def test_idle_stop_only_for_on_demand_harness_servers(fake_gpu):
    b, be = fake_gpu
    harness_server(b, idle_stop=True, last_used=b.clock() - 700)
    assert b.stop_if_idle("text", 600) and be.log == ["stop"] and b.record(b.profiles["text"]) is None
    harness_server(b, idle_stop=False, last_used=b.clock() - 7000)
    assert not b.stop_if_idle("text", 600), "started by hand (hx llm start): kept"
    harness_server(b, idle_stop=True, last_used=b.clock() - 100)
    assert not b.stop_if_idle("text", 600), "used recently"
    harness_server(b, idle_stop=True, last_used=b.clock() - 700)
    held = _broker(be, pid=2000).acquire("text", "hx delegate")
    assert not b.stop_if_idle("text", 600), "leased"
    assert be.log == ["stop"]
    del held


def test_release_restarts_the_idle_clock(fake_gpu):
    b, _ = fake_gpu
    harness_server(b, last_used=1.0)
    b.release(b.acquire("text", "hx delegate"))
    assert b.clock() - b.record(b.profiles["text"])["last_used"] < 5


def test_manual_stop_refuses_leased_and_foreign(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    held = _broker(be, pid=2000).acquire("text", "hx worker")
    with pytest.raises(gpu.Refused):
        b.stop("text")
    _broker(be, pid=2000).release(held)
    assert b.stop("text") == "stopped text" and not be.up["text"]
    be.up["text"] = True  # running with no record
    with pytest.raises(gpu.Refused) as e:
        b.stop("text")
    assert e.value.code == "foreign"


def test_manual_start_keeps_it_up(fake_gpu):
    b, _ = fake_gpu
    assert b.start("text") == "started"
    assert b.record(b.profiles["text"])["idle_stop"] is False and b.leases() == []


def test_legacy_server_pid_counts_as_harness_started(fake_gpu):
    """A server hx bonsai started before the broker (data/qwen4/server.pid, the worker's .started marker)."""
    from hx import paths
    b, be = fake_gpu
    be.up["text"] = True
    (paths.data_dir() / "qwen4").mkdir(parents=True)
    (paths.data_dir() / "qwen4" / "server.pid").write_text("1672")
    (paths.data_dir() / "worker").mkdir(parents=True)
    (paths.data_dir() / "worker" / "qwen4.started").write_text("x")
    rec = b.record(b.profiles["text"])
    assert rec["server_pid"] == 1672 and rec["idle_stop"] is True
    le = b.acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    assert be.log == ["stop"] and not (paths.data_dir() / "worker" / "qwen4.started").exists()
    b.release(le)


# ---------------- the verb ----------------

def test_llm_verb_profiles_status_lease(fake_gpu):
    from hx.cli import build_parser
    from hx.commands import llm
    b, be = fake_gpu
    harness_server(b)
    _broker(be, pid=2000).acquire("text", "hx worker")

    def verb(*argv):
        return llm.run(build_parser().parse_args(["llm", *argv]), b)
    r = verb("profiles")
    assert [x["profile"] for x in r.tables["profiles"]] == ["text", "vision", "comfy", "blender-job"]
    assert r.tables["profiles"][0]["running"] == "yes"
    r = verb("status")
    assert r.tables["servers"][0]["leases"].startswith("hx worker") and r.exit_code == 0
    assert verb("lease").tables["leases"][0]["purpose"] == "hx worker"
    assert verb("stop", "text").exit_code == 1, "leased by the worker: refused"
    r = verb("status", "nope")
    assert r.exit_code == 1


def test_bonsai_is_an_alias(fake_gpu, capsys):
    from hx.cli import build_parser
    from hx.commands import bonsai
    b, _ = fake_gpu
    r = bonsai.run(build_parser().parse_args(["bonsai", "start", "--provider", "qwen4"]), b)
    assert r.exit_code == 0 and r.data["url"] == "http://127.0.0.1:8081/v1"
    assert "deprecated" in capsys.readouterr().err


# ---------------- the client ----------------

def test_llm_call_leases_starts_calls_and_logs(fake_gpu):
    from hx import llm, paths
    b, be = fake_gpu
    seen = []

    def transport(url, body, timeout, headers):
        seen.append((url, body["model"], body["chat_template_kwargs"], [x.purpose for x in b.leases()]))
        return {"model": "Q4", "choices": [{"message": {"content": 'ok {"a": 1}'}}], "usage": {"prompt_tokens": 5, "completion_tokens": 2}}
    r = llm.call("text", [{"role": "user", "content": "hi"}], purpose="test", broker=b, transport=transport)
    assert r.ok and r.text.startswith("ok") and r.json() == {"a": 1} and r.lease_action == "started"
    assert seen == [("http://127.0.0.1:8081/v1/chat/completions", "local", {"enable_thinking": False}, ["test"])]
    assert b.leases() == [], "released after the call"
    rows = [json.loads(x) for f in (paths.data_dir() / "raw" / "llm").glob("*.jsonl") for x in f.read_text().splitlines()]
    assert rows[-1]["profile"] == "text" and rows[-1]["output_tokens"] == 2 and "hi" not in json.dumps(rows)


def test_llm_call_refusal_is_an_error_not_an_exception(fake_gpu):
    from hx import llm
    b, be = fake_gpu
    _broker(be, pid=2000).acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    r = llm.call(None, [{"role": "user", "content": "hi"}], broker=b, transport=lambda *a: pytest.fail("no call"))
    assert not r.ok and r.error.startswith("gpu: ") and "hx art walk" in r.error


def test_with_images_builds_one_message():
    from hx import llm
    m = llm.with_images("what?", [b"png"])
    assert m[0]["content"][0]["image_url"]["url"].startswith("data:image/png;base64,") and m[0]["content"][1]["text"] == "what?"


def test_delegate_holds_a_lease_for_a_local_call(fake_gpu, monkeypatch):
    from hx import delegate
    from hx.gateway import process
    from hx.providers import Provider
    b, be = fake_gpu
    harness_server(b)
    monkeypatch.setattr(process, "alive", lambda: True)
    roster = {"qwen4": Provider(id="qwen4", name="Q", kind="local", server={"port": 8081})}
    assert delegate._ready({"provider": "qwen4", "target": "qwen4/nothink"}, roster, True) is None
    assert [x.purpose for x in b.leases()] == ["hx delegate"]
    delegate._release("qwen4")
    assert b.leases() == []
    _broker(be, pid=2000).acquire("comfy", "hx art walk", exclusive=True, mode="reserve")
    why = delegate._ready({"provider": "qwen4", "target": "qwen4/nothink"}, roster, True)
    assert why.startswith("skipped_local:") and "hx art walk" in why


# ---------------------------------------------------------------- scaling down to fit (sw-rdsm)

def test_a_short_card_starts_the_text_model_scaled_down(fake_gpu):
    b, be = fake_gpu
    b.profiles["text"].scale = {"flag": "--n-cpu-moe", "base": 28, "limit": 40, "mib_per_step": 425}
    b.profiles["text"].provider = None  # take the base from scale.base, not providers.toml
    be.extra = 12288 - 600 - 9200  # 9,200 MiB free; the full setting needs 10,000
    le = b.acquire("text", "test")
    assert be.log == ["start {'--n-cpu-moe': 30}"]  # 2 layers x 425 = 850 -> 9,150 fits
    assert b.record(b.profiles["text"])["scaled"] == {"--n-cpu-moe": 30}
    b.release(le)


def test_scaling_refuses_when_even_the_limit_does_not_fit(fake_gpu):
    from hx.gpu import Refused
    b, be = fake_gpu
    b.profiles["text"].scale = {"flag": "--n-cpu-moe", "base": 28, "limit": 30, "mib_per_step": 425}
    b.profiles["text"].provider = None
    be.extra = 12288 - 600 - 8000
    with pytest.raises(Refused, match="even scaled down to --n-cpu-moe 30"):
        b.acquire("text", "test")
    assert be.log == []


def test_no_scale_knob_still_refuses_as_before(fake_gpu):
    from hx.gpu import Refused
    b, be = fake_gpu
    be.extra = 12288 - 600 - 9200
    with pytest.raises(Refused, match="not enough free VRAM"):
        b.acquire("text", "test")


def test_a_lease_needing_more_context_restarts_a_smaller_server(fake_gpu):
    """sw-ydt3.9: text up at its configured 64k; a 100k lease restarts it (alone), joins when it is big enough."""
    b, be = fake_gpu
    harness_server(b)                                      # no ctx in the record: the configured 65536 is assumed
    assert b.profiles["text"].ctx == 65536
    le = b.acquire("text", "autopilot local", exclusive=True, ctx=100000)
    assert be.log == ["stop", "start"] and le.action == "started"
    assert b.record(b.profiles["text"])["ctx"] == 100000
    b.release(le)
    be.log.clear()
    again = b.acquire("text", "hx delegate", ctx=100000)   # big enough now: joined, nothing restarted
    assert again.action == "running" and be.log == []
    small = b.acquire("text", "hx tag", ctx=32768)
    assert small.action == "running" and be.log == []
    b.release(again), b.release(small)


def test_context_restart_refuses_while_someone_uses_the_server(fake_gpu):
    b, be = fake_gpu
    harness_server(b)
    other = _broker(be, pid=2000)
    held = other.acquire("text", "hx worker")
    with pytest.raises(gpu.Refused, match="smaller one"):
        b.acquire("text", "autopilot local", ctx=100000)
    assert be.log == []
    other.release(held)
