"""GPU profiles and the lease broker (DESIGN.md §7, sw-vh75.7).

One 12 GB card runs one big thing at a time: the text model (Qwen4 on 8081), the vision model (Qwen4 + mmproj
on 8091), ComfyUI (8190) or a Blender render. Every caller asks the broker for a profile (config/llm.toml) and
holds a lease while it uses it. The broker answers, and says why on stderr:

- is the profile running and healthy, and who started it;
- what else holds the GPU (other leases, other harness servers, programs outside the harness);
- may it stop the current holder and start the requested profile: only when the holder is idle (no request
  running), was started by the harness, and no other live process leases it;
- otherwise it refuses with the holder and the reason (`Refused`).

State lives in data/gpu/: leases/<pid>-<n>.json (one per live lease; a lease whose process is gone is stale and
is dropped on sight, so a crash releases it), servers/<profile>.json (a server the harness started: by whom, and
whether it may be stopped when idle) and broker.lock (decisions are made one at a time).
"""

from __future__ import annotations

import ctypes
import json
import os
import sys
import time
import tomllib
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from hx import paths

LLM_FILE = paths.HARNESS_ROOT / "config" / "llm.toml"
ART_FILE = paths.HARNESS_ROOT / "config" / "art.toml"
MARGIN_MIB = 512
LOCK_WAIT_S = 900       # how long a caller waits for another broker decision (a server start can take minutes)
LOCK_STALE_S = 1800     # a broker.lock older than this is broken even if its pid looks alive (pid reuse)


# ---------------- profiles ----------------

@dataclass
class Profile:
    name: str
    kind: str = "server"              # server | job
    provider: str | None = None       # launch settings from providers.toml
    api: str | None = None            # "openai" = chat at {url}/v1
    shared: bool = False
    launched_by: str = "broker"       # broker | engine
    host: str = "127.0.0.1"
    port: int | None = None
    health: str = "/health"
    vram_mib: int = 11000
    cmd: list[str] = field(default_factory=list)
    log: str | None = None
    model: str | None = None          # the model name to send in chat requests
    raw: dict = field(default_factory=dict)
    scale: dict = field(default_factory=dict)  # [profile.X.scale]: start with fewer layers on the GPU (sw-rdsm)
    ctx: int | None = None            # configured context size (provider profiles), when the server starts without one

    @property
    def url(self) -> str | None:
        return f"http://{self.host}:{self.port}" if self.port else None

    @property
    def is_server(self) -> bool:
        return self.kind == "server"

    def describe(self) -> str:
        where = f" on {self.host}:{self.port}" if self.port else ""
        src = f" (provider {self.provider})" if self.provider else ""
        return f"{self.name}{src}{where}"


def _art_root(path: Path | None = None) -> str:
    try:
        return tomllib.loads((path or ART_FILE).read_text(encoding="utf-8")).get("root", ".")
    except OSError:
        return "."


def _fill(s: str, keys: dict) -> list[str]:
    """One cmd item with {key} filled; "{args}" alone expands to the args list."""
    if s == "{args}":
        return [str(a) for a in keys.get("args", [])]
    return [s.format_map(keys)]


def build_cmd(raw: dict, art_root: str) -> list[str]:
    keys = {k: v for k, v in raw.items() if not isinstance(v, (dict, list))} | {"art_root": art_root, "args": raw.get("args", [])}
    keys.setdefault("host", "127.0.0.1")
    return [x for s in raw.get("cmd", []) for x in _fill(s, keys)]


def load(path: Path | None = None, providers_path: Path | None = None, art_path: Path | None = None) -> dict[str, Profile]:
    """Profiles from config/llm.toml, plus one per local provider with launch settings that no profile names."""
    from hx import providers
    data = tomllib.loads((path or LLM_FILE).read_text(encoding="utf-8")) if (path or LLM_FILE).exists() else {}
    roster = providers.load(providers_path)
    local = providers.local_model(providers_path)
    art_root = _art_root(art_path)
    out: dict[str, Profile] = {}
    for name, raw in data.get("profile", {}).items():
        pid = raw.get("provider")
        pid = local if pid == "@local_model" else pid
        p = Profile(name=name, kind=raw.get("kind", "server"), provider=pid, api=raw.get("api"), shared=raw.get("shared", False),
                    launched_by=raw.get("launched_by", "broker"), host=raw.get("host", "127.0.0.1"), port=raw.get("port"),
                    health=raw.get("health", "/health"), vram_mib=raw.get("vram_mib", 11000),
                    log=(raw["log"].format(art_root=art_root) if raw.get("log") else None), raw=raw,
                    scale=raw.get("scale", {}))
        if pid:
            _from_provider(p, roster.get(pid))
        else:
            from hx import settings  # [llama.<profile>] in config/settings.toml (sw-vh75.6)
            p.cmd = settings.llama_args(name, build_cmd(raw, art_root))
            p.model = raw.get("model_name") or (Path(raw["model"]).stem if raw.get("model") else None)
        out[name] = p
    named = {p.provider for p in out.values() if p.provider}
    for pid, prov in roster.items():
        if prov.kind == "local" and prov.server and pid not in named and pid not in out:
            p = Profile(name=pid, provider=pid, api="openai", shared=True)
            _from_provider(p, prov)
            out[pid] = p
    return out


def _from_provider(p: Profile, prov) -> None:
    if prov is None or not prov.server:
        raise ValueError(f"profile {p.name}: provider {p.provider!r} has no [provider.{p.provider}.server] in providers.toml")
    s = prov.server
    p.host, p.port, p.health = s.get("host", "127.0.0.1"), s.get("port", 8080), "/health"
    p.model = prov.models[0]["model"] if prov.models else None
    p.ctx = s.get("ctx")


def default_text(path: Path | None = None) -> str:
    data = tomllib.loads((path or LLM_FILE).read_text(encoding="utf-8")) if (path or LLM_FILE).exists() else {}
    return data.get("default_text", "text")


def resolve(name: str | None, profiles: dict[str, Profile] | None = None) -> Profile:
    """A profile by name, or by the provider id it serves (qwen4 -> text); None = the default text profile."""
    profiles = profiles if profiles is not None else load()
    name = name or default_text()
    if name in profiles:
        return profiles[name]
    for p in profiles.values():
        if p.provider == name:
            return p
    raise KeyError(f"no GPU profile {name!r}; known: {', '.join(profiles)} (config/llm.toml)")


def profile_for_provider(pid: str, profiles: dict[str, Profile] | None = None) -> Profile | None:
    profiles = profiles if profiles is not None else load()
    return next((p for p in profiles.values() if p.provider == pid), None)


# ---------------- processes ----------------

def pid_ctime(pid: int) -> float | None:
    """Process creation time (seconds), so a reused pid is not mistaken for the lease holder; None if unknown."""
    if sys.platform == "win32":
        k = ctypes.windll.kernel32
        h = k.OpenProcess(0x1000, False, int(pid))  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return None
        try:
            c, e, kt, ut = (ctypes.c_ulonglong() for _ in range(4))
            if not k.GetProcessTimes(h, ctypes.byref(c), ctypes.byref(e), ctypes.byref(kt), ctypes.byref(ut)):
                return None
            return c.value / 1e7
        finally:
            k.CloseHandle(h)
    try:
        return float(Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19])
    except (OSError, IndexError, ValueError):
        return None


def pid_alive(pid: int) -> bool:
    if sys.platform == "win32":  # os.kill(pid, 0) would send CTRL_C_EVENT on Windows
        k = ctypes.windll.kernel32
        h = k.OpenProcess(0x1000, False, int(pid))
        if not h:
            return False
        try:
            code = ctypes.c_ulong()
            return bool(k.GetExitCodeProcess(h, ctypes.byref(code))) and code.value == 259  # STILL_ACTIVE
        finally:
            k.CloseHandle(h)
    try:
        os.kill(int(pid), 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


# ---------------- backend (the real GPU; tests pass a fake) ----------------

class Backend:
    """Everything the broker asks of the machine. Provider profiles go through hx.localmodel, so its footprint
    measurement (data/<provider>/footprint.json) and launch rules (never --agent) stay in one place."""

    def healthy(self, p: Profile) -> bool:
        if p.provider:
            from hx import localmodel
            return localmodel.alive(p.provider)
        if not p.url:
            return False
        try:
            with urllib.request.urlopen(p.url + p.health, timeout=2) as r:
                body = r.read()
            return p.health != "/health" or json.loads(body or b"{}").get("status") == "ok"
        except (urllib.error.URLError, OSError, ValueError):
            return False

    def busy(self, p: Profile) -> bool:
        """A request is running right now (llama-server /slots); unknown counts as idle."""
        if p.api != "openai" or not p.url:
            return False
        try:
            with urllib.request.urlopen(p.url + "/slots", timeout=3) as r:
                return any(s.get("is_processing") for s in json.loads(r.read()))
        except (urllib.error.URLError, OSError, ValueError, AttributeError):
            return False

    def start(self, p: Profile, ctx: int | None = None, overrides: dict | None = None) -> tuple[bool, str, int | None]:
        if p.provider:
            from hx import localmodel
            ok, msg = localmodel.start(p.provider, ctx, overrides=overrides)
            pf = localmodel.state_dir(p.provider) / "server.pid"
            return ok, msg, int(pf.read_text().strip()) if ok and pf.exists() else None
        from hx import background
        if not p.cmd:
            return False, f"{p.name} has no launch command", None
        from hx import localmodel
        cmd = localmodel.with_overrides(p.cmd, overrides)
        log = Path(p.log) if p.log else state_dir() / f"{p.name}.log"
        before = self.vram()[0]
        proc = background.spawn(cmd, Path(cmd[0]).parent if Path(cmd[0]).is_absolute() else Path.cwd(), None, log)
        deadline = time.time() + 600
        while time.time() < deadline:
            if self.healthy(p):
                after = self.vram()[0]
                if before is not None and after is not None and after > before:
                    save_footprint(variant_name(p.name, overrides), after - before)
                return True, f"pid {proc.pid}" + (f", {overrides}" if overrides else ""), proc.pid
            if proc.poll() is not None:
                return False, f"exited with {proc.returncode}; see {log}", None
            time.sleep(1)
        background.kill_tree(proc.pid)
        return False, f"not healthy after 600s; see {log}", None

    def stop(self, p: Profile, server_pid: int | None) -> str:
        if p.provider:
            from hx import localmodel
            return localmodel.stop(p.provider)
        from hx import background
        if not server_pid:
            return "no pid recorded"
        background.kill_tree(server_pid)
        for _ in range(20):  # wait for VRAM to be released before anything measures it
            if not self.healthy(p):
                break
            time.sleep(0.5)
        return f"stopped pid {server_pid}"

    def vram(self) -> tuple[int | None, int | None]:
        from hx import localmodel
        return localmodel.vram_used_mib(), localmodel.vram_total_mib()

    def need_mib(self, p: Profile, overrides: dict | None = None) -> tuple[int, str]:
        """VRAM that must be free to run it (with these scale overrides), and where the figure comes from."""
        if overrides:
            if p.provider:
                from hx import localmodel
                mib = localmodel.measured_mib(p.provider, None, overrides)
            else:
                mib = measured_mib(variant_name(p.name, overrides))
            if mib:
                return mib + MARGIN_MIB, "measured footprint at that setting + margin"
            base, src = self.need_mib(p)
            steps = abs(int(next(iter(overrides.values()))) - scale_base(p))
            per = int(p.scale.get("mib_per_step", 400))
            return max(base - steps * per, 0), f"{src}, less {per} MiB per layer moved (estimate)"
        if p.provider:
            from hx import localmodel
            mib = localmodel.measured_mib(p.provider)
            if mib:
                return mib + MARGIN_MIB, "measured footprint + margin"
        else:
            mib = measured_mib(p.name)
            if mib:
                return mib + MARGIN_MIB, "measured footprint + margin"
        return p.vram_mib, "vram_mib in config/llm.toml"

    def gpu_apps(self) -> list[dict]:
        """Processes on the GPU that matter (llama-server, Python, Blender); the Windows desktop is left out."""
        import subprocess
        try:
            out = subprocess.run(["nvidia-smi", "--query-compute-apps=pid,process_name,used_memory", "--format=csv,noheader"],
                                 capture_output=True, text=True, timeout=10).stdout
        except (OSError, subprocess.SubprocessError):
            return []
        apps = []
        for line in out.splitlines():
            parts = [x.strip() for x in line.split(",")]
            if len(parts) >= 2 and any(w in parts[1].lower() for w in ("llama", "python", "blender", "comfy")):
                apps.append({"pid": int(parts[0]), "name": Path(parts[1].replace("\\", "/")).name,
                             "mib": parts[2] if len(parts) > 2 else ""})
        return apps

    def pid_alive(self, pid: int, ctime: float | None = None) -> bool:
        if not pid_alive(pid):
            return False
        if ctime is None:
            return True
        now = pid_ctime(pid)
        return now is None or abs(now - ctime) < 2


# ---------------- state ----------------

def state_dir() -> Path:
    d = paths.data_dir() / "gpu"
    (d / "leases").mkdir(parents=True, exist_ok=True)
    (d / "servers").mkdir(parents=True, exist_ok=True)
    return d


def measured_mib(profile: str) -> int | None:
    f = state_dir() / "footprint" / f"{profile}.json"
    try:
        return json.loads(f.read_text()).get("default")
    except (OSError, ValueError):
        return None


def variant_name(profile: str, overrides: dict | None) -> str:
    return profile + ("@" + ",".join(f"{k.lstrip('-')}{v}" for k, v in sorted(overrides.items())) if overrides else "")


def scale_base(p: Profile) -> int:
    """The scale flag's normal value: from the launch command (or providers.toml args), else scale.base."""
    flag = p.scale.get("flag", "--n-cpu-moe")
    args = list(p.cmd)
    if p.provider:
        try:
            from hx import providers
            args = list(providers.load()[p.provider].server.get("args", []))
        except Exception:
            args = []
    if flag in args and args.index(flag) + 1 < len(args):
        return int(args[args.index(flag) + 1])
    return int(p.scale.get("base", 0))


def save_footprint(profile: str, mib: int) -> None:
    f = state_dir() / "footprint" / f"{profile}.json"
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(json.dumps({"default": mib}))


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _ago(ts: float | None, now: float) -> str:
    if not ts:
        return "?"
    s = max(0, int(now - ts))
    return f"{s}s ago" if s < 90 else f"{s // 60} min ago" if s < 5400 else f"{s // 3600} h ago"


@dataclass
class Lease:
    id: str
    profile: str
    purpose: str
    pid: int
    ctime: float | None
    exclusive: bool
    since: float
    action: str = ""                      # running | started | reserved: what acquire did
    displaced: list[dict] = field(default_factory=list)  # servers stopped for this lease: restored on release if asked
    restore: bool = False

    def who(self) -> str:
        return f"{self.purpose} (pid {self.pid}{', exclusive' if self.exclusive else ''})"


class Refused(Exception):
    """The broker said no. `code`: busy | leased | foreign | vram | down | nostop | failed."""

    def __init__(self, code: str, reason: str, holder: str = ""):
        super().__init__(reason)
        self.code, self.reason, self.holder = code, reason, holder


def _log_stderr(msg: str) -> None:
    print(f"[gpu] {msg}", file=sys.stderr, flush=True)


# ---------------- broker ----------------

class Broker:
    def __init__(self, backend: Backend | None = None, profiles: dict[str, Profile] | None = None,
                 log: Callable[[str], None] | None = None, clock: Callable[[], float] = time.time,
                 pid: int | None = None):
        self.backend = backend or Backend()
        self._profiles = profiles
        self.log = log or _log_stderr
        self.clock = clock
        self.pid = pid or os.getpid()
        self._seq = 0

    @property
    def profiles(self) -> dict[str, Profile]:
        if self._profiles is None:
            self._profiles = load()
        return self._profiles

    def profile(self, name: str | None) -> Profile:
        return resolve(name, self.profiles)

    # ---- the lock around decisions ----

    @contextmanager
    def _locked(self, purpose: str) -> Iterator[None]:
        f = state_dir() / "broker.lock"
        waited, said = 0.0, False
        while True:
            try:
                fd = os.open(f, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
                os.write(fd, json.dumps({"pid": self.pid, "purpose": purpose, "ts": self.clock()}).encode())
                os.close(fd)
                break
            except FileExistsError:
                try:
                    held = json.loads(f.read_text() or "{}")
                except (OSError, ValueError):
                    held = {}
                if (held.get("pid") and not self.backend.pid_alive(held["pid"])) or self.clock() - held.get("ts", self.clock()) > LOCK_STALE_S:
                    self.log(f"broker lock of pid {held.get('pid')} ({held.get('purpose', '?')}) is stale: process gone; taking it")
                    f.unlink(missing_ok=True)
                    continue
                if held.get("pid") == self.pid:  # re-entrant within one process
                    yield
                    return
                if waited >= LOCK_WAIT_S:
                    raise Refused("leased", f"the GPU broker is busy deciding for {held.get('purpose', '?')} (pid {held.get('pid')}) "
                                            f"for over {LOCK_WAIT_S}s", holder=str(held.get("purpose")))
                if not said:
                    self.log(f"waiting: pid {held.get('pid')} ({held.get('purpose', '?')}) is starting or stopping a server")
                    said = True
                time.sleep(1)
                waited += 1
        try:
            yield
        finally:
            f.unlink(missing_ok=True)

    # ---- leases ----

    def leases(self, clean: bool = True) -> list[Lease]:
        """Live leases; with clean, stale ones (their process is gone) are removed and said."""
        out = []
        for f in sorted((state_dir() / "leases").glob("*.json")):
            try:
                le = Lease(**json.loads(f.read_text(encoding="utf-8")))
            except (OSError, ValueError, TypeError):
                f.unlink(missing_ok=True)
                continue
            if self.backend.pid_alive(le.pid, le.ctime):
                out.append(le)
            elif clean:
                self.log(f"released a stale lease: {le.purpose} (pid {le.pid}) held {le.profile} "
                         f"since {_ago(le.since, self.clock())} and its process is gone")
                f.unlink(missing_ok=True)
        return out

    def _write_lease(self, le: Lease) -> None:
        (state_dir() / "leases" / f"{le.id}.json").write_text(json.dumps(asdict(le)), encoding="utf-8")

    # ---- server records ----

    def record(self, p: Profile) -> dict | None:
        """Who started this server, if the harness did. Servers `hx bonsai` started before the broker existed are
        recognised by their data/<provider>/server.pid (and the worker's old .started marker)."""
        f = state_dir() / "servers" / f"{p.name}.json"
        if f.exists():
            try:
                return json.loads(f.read_text(encoding="utf-8"))
            except ValueError:
                return None
        if p.provider:
            from hx import localmodel
            pf = localmodel.state_dir(p.provider) / "server.pid"
            if pf.exists():
                marker = paths.data_dir() / "worker" / f"{p.provider}.started"
                return {"server_pid": int(pf.read_text().strip() or 0), "started_by": "hx bonsai (before the broker)",
                        "by_pid": None, "started_at": pf.stat().st_mtime, "idle_stop": marker.exists(),
                        "last_used": marker.stat().st_mtime if marker.exists() else pf.stat().st_mtime, "legacy": True}
        return None

    def _write_record(self, p: Profile, rec: dict) -> None:
        (state_dir() / "servers" / f"{p.name}.json").write_text(json.dumps(rec), encoding="utf-8")

    def _drop_record(self, p: Profile) -> None:
        (state_dir() / "servers" / f"{p.name}.json").unlink(missing_ok=True)
        if p.provider:
            (paths.data_dir() / "worker" / f"{p.provider}.started").unlink(missing_ok=True)

    def touch(self, p: Profile) -> None:
        rec = self.record(p)
        if rec and not rec.get("legacy"):
            rec["last_used"] = self.clock()
            self._write_record(p, rec)

    # ---- what holds the GPU ----

    def running(self) -> list[Profile]:
        return [p for p in self.profiles.values() if p.is_server and self.backend.healthy(p)]

    def holder_text(self, p: Profile, leases: list[Lease]) -> str:
        rec = self.record(p)
        on = [le.who() for le in leases if le.profile == p.name]
        by = f"started by {rec['started_by']} {_ago(rec.get('started_at'), self.clock())}" if rec else "started outside the harness"
        return f"{p.describe()}: {by}" + (f"; leased by {', '.join(on)}" if on else "; no lease")

    def _why_not_stop(self, p: Profile, others: list[Lease]) -> tuple[str, str] | None:
        """(code, reason) when this running server may not be stopped for someone else."""
        on = [le for le in others if le.profile == p.name]
        if on:
            return "leased", f"{p.name} is in use: leased by {', '.join(le.who() for le in on)}"
        if self.record(p) is None:
            return "foreign", (f"{p.name} is running but the harness did not start it (no record in data/gpu/servers); "
                               f"stop it yourself, or `hx llm stop {p.name} --force`")
        if self.backend.busy(p):
            return "busy", f"{p.name} is answering a request right now (/slots)"
        return None

    def _stop(self, p: Profile, why: str) -> dict:
        rec = self.record(p) or {}
        self.log(f"stopping {p.describe()} ({why}); it was started by {rec.get('started_by', '?')}")
        msg = self.backend.stop(p, rec.get("server_pid"))
        self.log(f"  {p.name}: {msg}")
        self._drop_record(p)
        return {"profile": p.name, "idle_stop": rec.get("idle_stop", True), "started_by": rec.get("started_by")}

    def fit(self, p: Profile, free: int) -> tuple[dict | None, int, str]:
        """(overrides, need, source): the full setting if it fits, else the smallest scale-down that fits free
        VRAM (more MoE expert layers on the CPU, or fewer layers on the GPU: slower, but it runs). Refused when
        even the furthest setting does not fit."""
        need, src = self.backend.need_mib(p)
        if free >= need or not p.scale:
            if free < need:
                raise Refused("vram", self._vram_text(p, free, need, src))
            return None, need, src
        flag, base = p.scale.get("flag", "--n-cpu-moe"), scale_base(p)
        limit = int(p.scale.get("limit", base))
        sign = -1 if p.scale.get("direction", "up") == "down" else 1
        v = base
        while (v - limit) * sign < 0:
            v += sign
            n, s = self.backend.need_mib(p, {flag: v})
            if free >= n:
                return {flag: v}, n, s
        n, s = self.backend.need_mib(p, {flag: limit})
        raise Refused("vram", self._vram_text(p, free, need, src) + f"; even scaled down to {flag} {limit} it needs {n} ({s})")

    def _start(self, p: Profile, purpose: str, idle_stop: bool, ctx: int | None = None) -> None:
        used, total = self.backend.vram()
        if used is None or total is None:
            raise Refused("vram", "can't read VRAM (nvidia-smi)")
        free = total - used
        overrides, need, src = self.fit(p, free)
        if overrides:
            flag, v = next(iter(overrides.items()))
            self.log(f"scaling {p.name} down to fit {free} MiB free: {flag} {v} instead of {scale_base(p)} "
                     f"({abs(v - scale_base(p))} more layer(s) off the GPU; slower), needs {need} by {src}")
        self.log(f"starting {p.describe()} for {purpose} ({free} MiB free, needs {need} by {src})")
        t0 = self.clock()
        ok, msg, spid = self.backend.start(p, ctx, overrides)
        if not ok:
            raise Refused("failed", f"{p.name} failed to start: {msg}")
        self._write_record(p, {"server_pid": spid, "started_by": purpose, "by_pid": self.pid, "started_at": self.clock(),
                               "idle_stop": idle_stop, "last_used": self.clock(), "scaled": overrides,
                               "ctx": ctx or p.ctx})
        self.log(f"  {p.name} is up ({msg}, {self.clock() - t0:.0f}s){'; the worker stops it after idling' if idle_stop else ''}")

    def _vram_text(self, p: Profile, free: int, need: int, src: str) -> str:
        apps = ", ".join(f"{a['name']} pid {a['pid']}" for a in self.backend.gpu_apps())
        return (f"not enough free VRAM for {p.name}: {free} MiB free, needs {need} ({src})"
                + (f"; on the GPU: {apps}" if apps else ""))

    def acquire(self, profile: str | None, purpose: str, *, exclusive: bool | None = None, mode: str = "start",
                may_stop: bool = True, idle_stop: bool = True, restore: bool = False, ctx: int | None = None) -> Lease:
        """A lease on `profile` for `purpose`, or Refused.

        mode: "start" starts the server if it is down; "running" refuses when it is down; "reserve" only clears room
        on the card (the caller launches it, as hx art's engines do; always so for job profiles).
        exclusive: no one else may use the GPU meanwhile (default: profiles that aren't shared).
        may_stop: idle, harness-started servers in the way may be stopped. idle_stop: a server started here may be
        stopped by the worker once idle. restore: on release, start again what this lease stopped."""
        p = self.profile(profile)
        if not p.is_server:
            mode = "reserve"
        exclusive = (not p.shared) if exclusive is None else exclusive
        self.log(f"{purpose} asks for {p.describe()}{' exclusively' if exclusive else ''}")
        with self._locked(purpose):
            others = [le for le in self.leases() if le.pid != self.pid]
            excl = [le for le in others if le.exclusive]
            if excl:
                raise self._refuse("leased", f"the GPU is leased exclusively by {excl[0].who()} for {excl[0].profile} "
                                             f"since {_ago(excl[0].since, self.clock())}", excl[0].who())
            if exclusive and others:
                raise self._refuse("leased", f"{purpose} needs the whole GPU but {', '.join(le.who() + ' on ' + le.profile for le in others)} "
                                             "holds a lease", others[0].who())
            running = self.running()
            up = p.name in {q.name for q in running}
            if up and ctx and mode == "start" and ((self.record(p) or {}).get("ctx") or p.ctx or 0) < ctx:
                # Up with a smaller context than this lease needs (sw-ydt3.9): joining it would overflow, so restart
                # it at `ctx`, which is only allowed while nobody else is using it.
                users = [le for le in others if le.profile == p.name]
                if users:
                    raise self._refuse("leased", f"{purpose} needs {p.name} with ctx {ctx}, but it runs with a smaller one "
                                                 f"and {users[0].who()} is using it", users[0].who())
                blocked = self._why_not_stop(p, others)
                if blocked:
                    raise self._refuse(blocked[0], f"{purpose} needs {p.name} restarted with ctx {ctx}, but {blocked[1]}", p.name)
                self._stop(p, f"{purpose} needs ctx {ctx}")
                up = False
            if up and not exclusive and mode != "reserve":
                if not p.shared and any(le.profile == p.name for le in others):
                    raise self._refuse("leased", f"{p.name} is not shared and {others[0].who()} is using it", others[0].who())
                self.log(f"{self.holder_text(p, others)}; healthy, joining it")
                return self._grant(p, purpose, exclusive, "running", [], restore)
            # Everything else running is in the way of an exclusive lease; otherwise only when VRAM is short.
            in_way = [q for q in running if q.name != p.name]
            if not exclusive and in_way:
                needs_room = (mode == "start" and not up) or mode == "reserve"
                if not needs_room or not self._short(p):
                    for q in in_way:
                        self.log(f"also on the GPU: {self.holder_text(q, others)}; leaving it")
                    in_way = []
            if mode == "running" and not up:
                raise self._refuse("down", f"{p.name} is not running and this caller doesn't start it "
                                           f"(start it with `hx llm start {p.name}`)")
            for q in in_way:
                blocked = self._why_not_stop(q, others)
                if blocked:
                    raise self._refuse(blocked[0], f"{purpose} needs {q.name} stopped, but {blocked[1]}", q.name)
                if not may_stop:
                    raise self._refuse("nostop", f"{purpose} would need {q.name} stopped, and it doesn't stop servers "
                                                 f"({self.holder_text(q, others)})", q.name)
            displaced = [self._stop(q, f"{purpose} needs the GPU") for q in in_way]
            try:
                if mode == "start" and not up:
                    self._start(p, purpose, idle_stop, ctx)
                    action = "started"
                elif mode == "reserve":
                    need, src = self.backend.need_mib(p)
                    used, total = self.backend.vram()
                    if used is not None and total is not None and total - used < need:
                        raise Refused("vram", self._vram_text(p, total - used, need, src))
                    action = "reserved"
                else:
                    action = "running"
            except Refused as e:
                self.log(f"refused: {e.reason}")
                if displaced:
                    self._restore(displaced, "after a refused start")
                raise
            return self._grant(p, purpose, exclusive, action, displaced, restore)

    def _short(self, p: Profile) -> bool:
        need, _ = self.backend.need_mib(p)
        used, total = self.backend.vram()
        return used is None or total is None or total - used < need

    def _refuse(self, code: str, reason: str, holder: str = "") -> Refused:
        self.log(f"refused: {reason}")
        return Refused(code, reason, holder)

    def _grant(self, p: Profile, purpose: str, exclusive: bool, action: str, displaced: list[dict], restore: bool) -> Lease:
        self._seq += 1
        le = Lease(id=f"{self.pid}-{self._seq}-{int(self.clock() * 1000) % 100000}", profile=p.name, purpose=purpose,
                   pid=self.pid, ctime=pid_ctime(self.pid) if self.pid == os.getpid() else None, exclusive=exclusive,
                   since=self.clock(), action=action, displaced=displaced, restore=restore)
        self._write_lease(le)
        self.log(f"lease {le.id}: {purpose} holds {p.name} ({action}); released when it finishes or its process ends")
        return le

    def release(self, le: Lease) -> list[tuple[str, bool, str]]:
        """Drop the lease; restore what it stopped if it asked to. [(profile, ok, message)] for each restore."""
        (state_dir() / "leases" / f"{le.id}.json").unlink(missing_ok=True)
        p = self.profiles.get(le.profile)
        if p and p.is_server:
            self.touch(p)
        self.log(f"lease {le.id} released ({le.purpose}, {le.profile})")
        if le.restore and le.displaced:
            with self._locked(le.purpose):
                return self._restore(le.displaced, f"after {le.purpose}")
        return []

    def _restore(self, displaced: list[dict], when: str) -> list[tuple[str, bool, str]]:
        out = []
        for d in displaced:
            p = self.profiles.get(d["profile"])
            if p is None or self.backend.healthy(p):
                continue
            self.log(f"restoring {p.describe()} {when} (it was running before)")
            try:
                self._start(p, d.get("started_by") or "restore", d.get("idle_stop", True))
                out.append((p.name, True, "restored"))
            except Refused as e:
                self.log(f"  could not restore {p.name}: {e.reason}")
                out.append((p.name, False, e.reason))
        return out

    @contextmanager
    def lease(self, profile: str | None, purpose: str, **kw) -> Iterator[Lease]:
        le = self.acquire(profile, purpose, **kw)
        try:
            yield le
        finally:
            self.release(le)

    # ---- stopping ----

    def stop_if_idle(self, profile: str | None, idle_s: float) -> bool:
        """Stop a server the harness started on demand once nobody has used it for idle_s. True if stopped."""
        p = self.profile(profile)
        rec = self.record(p)
        if not rec or not rec.get("idle_stop"):
            return False
        if self.clock() - (rec.get("last_used") or 0) < idle_s:
            return False
        if any(le.profile == p.name for le in self.leases()):
            return False
        if not self.backend.healthy(p):
            self._drop_record(p)
            return False
        if self.backend.busy(p):
            return False
        with self._locked("idle stop"):
            self._stop(p, f"idle {_ago(rec.get('last_used'), self.clock()).replace(' ago', '')}")
        return True

    def stop(self, profile: str | None, force: bool = False, purpose: str = "hx llm stop") -> str:
        """Stop a server by hand. Refuses while another process leases it, or if the harness didn't start it (unless force)."""
        p = self.profile(profile)
        with self._locked(purpose):
            if not self.backend.healthy(p) and self.record(p) is None:
                return f"{p.name} is not running"
            others = [le for le in self.leases() if le.pid != self.pid and le.profile == p.name]
            if others:
                raise self._refuse("leased", f"{p.name} is leased by {', '.join(le.who() for le in others)}; not stopping it")
            rec = self.record(p)
            if rec is None and not force:
                raise self._refuse("foreign", f"{p.name} was not started by the harness; pass --force to stop it anyway")
            if rec is None:
                apps = [a for a in self.backend.gpu_apps() if a["name"].lower().startswith(("llama", "python"))]
                self.log(f"--force: {p.name} has no record; ask its owner, or kill it from Task Manager ({apps})")
                return f"{p.name}: no record of its process; not killed (see Task Manager)"
            self._stop(p, purpose)
            return f"stopped {p.name}"

    def start(self, profile: str | None, purpose: str = "hx llm start", ctx: int | None = None, idle_stop: bool = False) -> str:
        """Start a server and keep it (no lease): by hand, so the worker won't idle it unless idle_stop."""
        le = self.acquire(profile, purpose, mode="start", idle_stop=idle_stop, ctx=ctx, exclusive=False)
        self.release(le)
        p = self.profile(profile)
        rec = self.record(p)
        if rec and rec.get("idle_stop") and not idle_stop:
            rec["idle_stop"] = False
            rec.pop("legacy", None)
            self._write_record(p, rec)
            self.log(f"{p.name} is kept up now: the worker won't stop it when idle (`hx llm stop {p.name}` does)")
        return le.action

    # ---- the picture ----

    def snapshot(self) -> dict:
        leases = self.leases()
        used, total = self.backend.vram()
        rows = []
        for p in self.profiles.values():
            up = p.is_server and self.backend.healthy(p)
            rec = self.record(p) if p.is_server else None
            need, src = self.backend.need_mib(p)
            rows.append({"profile": p.name, "kind": p.kind, "url": p.url or "", "running": up,
                         "busy": up and self.backend.busy(p), "started_by": (rec or {}).get("started_by") or ("outside the harness" if up else ""),
                         "idle_stop": bool((rec or {}).get("idle_stop")), "leases": [le.who() for le in leases if le.profile == p.name],
                         "scaled": (rec or {}).get("scaled") if up else None,
                         "need_mib": need, "need_from": src})
        return {"vram_used_mib": used, "vram_total_mib": total, "profiles": rows,
                "leases": [asdict(le) for le in leases], "gpu_apps": self.backend.gpu_apps()}


_default: Broker | None = None


def broker() -> Broker:
    """The process-wide broker on the real GPU."""
    global _default
    if _default is None:
        _default = Broker()
    return _default
