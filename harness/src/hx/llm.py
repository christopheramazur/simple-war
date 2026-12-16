"""One client for the local models (DESIGN.md §7, sw-vh75.7): lease -> ensure the server -> call -> log.

    from hx import llm
    reply = llm.call("text", [{"role": "user", "content": "..."}], purpose="hx tag")
    reply = llm.call("vision", llm.with_images("Is the sprite damaged? JSON.", [png_bytes]), purpose="rater")
    reply = llm.call("qwen4/nothink", messages, purpose="...")   # gateway route: provider/alias

A profile name (config/llm.toml) talks straight to that server's OpenAI-compatible /v1/chat/completions while
holding a GPU lease. A "provider/alias" route goes through the gateway (cost and quota logging there), holding a
lease on the provider's profile when it is a local one. Every call adds one row to data/raw/llm/<day>.jsonl
(no prompt or reply text). The broker prints on stderr what it did: joined a running server, started one,
stopped another, or refused and why.
"""

from __future__ import annotations

import base64
import json
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from datetime import datetime, timezone

from hx import gpu, paths

THINK_OFF = {"chat_template_kwargs": {"enable_thinking": False}}


@dataclass
class Reply:
    text: str = ""
    error: str | None = None
    status: int | None = None
    model: str | None = None
    profile: str | None = None
    lease_action: str | None = None
    input_tokens: int | None = None
    output_tokens: int | None = None
    latency_s: float = 0.0
    raw: dict = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return self.error is None

    def json(self) -> dict:
        """The reply's first JSON object (models wrap it in prose or ``` fences)."""
        t = self.text
        a, b = t.find("{"), t.rfind("}")
        return json.loads(t[a:b + 1]) if a >= 0 and b > a else {}


def with_images(text: str, images: list[bytes], mime: str = "image/png") -> list[dict]:
    """A one-message conversation with pictures, for a vision profile."""
    content: list[dict] = [{"type": "image_url", "image_url": {"url": f"data:{mime};base64," + base64.b64encode(b).decode()}}
                           for b in images]
    return [{"role": "user", "content": [*content, {"type": "text", "text": text}]}]


def post(url: str, body: dict, timeout: float, headers: dict | None = None) -> dict:
    req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json", **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def call(target: str | None, messages: list[dict], *, purpose: str = "hx.llm", max_tokens: int = 2048,
         temperature: float = 0.0, think: bool = False, timeout: float = 900, start: bool = True,
         extra: dict | None = None, broker: gpu.Broker | None = None, transport=post) -> Reply:
    """Call a local profile (None = the default text profile) or a gateway route "provider/alias".

    Refusals by the GPU broker come back as Reply.error ("gpu: ..."), never as exceptions, so callers can fall back."""
    broker = broker or gpu.broker()
    t0 = time.perf_counter()
    route = target if target and "/" in target else None
    out = Reply()
    lease = None
    try:
        if route:
            from hx import providers
            pid = route.split("/", 1)[0]
            prof = gpu.profile_for_provider(pid, broker.profiles)
            roster = providers.load()
            if pid in roster and roster[pid].kind == "local" and prof:
                lease = broker.acquire(prof.name, purpose, mode="start" if start else "running")
                out.profile = prof.name
            from hx import keystore
            from hx.gateway import process
            if not process.alive():
                ok, msg = process.start()
                if not ok:
                    raise RuntimeError(f"gateway down: {msg}")
            url = process.base_url() + "/v1/chat/completions"
            headers = {"Authorization": f"Bearer {keystore.get('HX_GATEWAY_KEY') or ''}"}
            model = route
        else:
            prof = broker.profile(target)
            if prof.api != "openai":
                raise ValueError(f"profile {prof.name} has no chat API (api = \"openai\" in config/llm.toml)")
            lease = broker.acquire(prof.name, purpose, mode="start" if start else "running", exclusive=False)
            out.profile = prof.name
            url, headers, model = prof.url + "/v1/chat/completions", {}, prof.model or "local"
        out.lease_action = lease.action if lease else None
        body = {"model": model, "messages": messages, "max_tokens": max_tokens, "temperature": temperature,
                **({} if think else THINK_OFF), **(extra or {})}
        data = transport(url, body, timeout, headers)
        out.raw = data
        msg = (data.get("choices") or [{}])[0].get("message") or {}
        out.text = msg.get("content") or ""
        out.model = data.get("model") or model
        usage = data.get("usage") or {}
        out.input_tokens, out.output_tokens = usage.get("prompt_tokens"), usage.get("completion_tokens")
    except gpu.Refused as e:
        out.error = f"gpu: {e.reason}"
    except urllib.error.HTTPError as e:
        out.status = e.code
        out.error = f"HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:300]}"
    except (urllib.error.URLError, OSError, ValueError, KeyError, RuntimeError) as e:
        out.error = f"{type(e).__name__}: {str(e)[:300]}"
    finally:
        if lease:
            broker.release(lease)
    out.latency_s = round(time.perf_counter() - t0, 2)
    _log(out, target, purpose)
    return out


def _log(out: Reply, target: str | None, purpose: str) -> None:
    """Raw record (data/raw/llm/<day>.jsonl); the prompt and reply text are not kept."""
    d = paths.data_dir() / "raw" / "llm"
    d.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc)
    row = {"ts": now.isoformat(timespec="seconds"), "target": target, "profile": out.profile, "purpose": purpose,
           "model": out.model, "lease": out.lease_action, "ok": out.ok, "error": (out.error or "")[:200] or None,
           "input_tokens": out.input_tokens, "output_tokens": out.output_tokens, "latency_s": out.latency_s}
    with (d / f"{now:%Y%m%d}.jsonl").open("a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(row) + "\n")
