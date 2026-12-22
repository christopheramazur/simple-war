# Simple War Agent Harness — Design Record

Settled 2026-10-31 in a design-tree interview (Q1–Q44). This file is the record of *what was decided and why*.
Change it by proposal (reflection loop or human), not silently.

## 0. Goals
1. Track task, duration, model, token spend (and further metrics as they surface).
2. Turn repetitive tasks into cheap tool calls.
3. Reduce tokens via output encoding/compression.
4. Benchmark local Bonsai 2 27B as a subagent — *what complexity of task can be handed off*, not speed.
5. Model/provider-agnostic continual harness improvement (reflection loop).

Order of work (Q5): telemetry → seed tools → gateway/providers → encoding A/B → Bonsai ladder → worker/tagging → reflection → AGENTS.md rewrite.
Scope (Q7/Q17): a thin slice of every goal first, then back to game work; the harness improves in the background.

## 1. Shape
| Decision | Choice | Ref |
|---|---|---|
| Clients | Client-agnostic: Claude Code, OpenCode, Codex, Antigravity CLI, any OpenAI-compatible endpoint. Thin adapter per client. | Q1 |
| Location | Top-level `harness/`, self-contained, extractable to its own repo. Game-specific helpers stay in `scripts/`. | Q2 |
| Language | Python via `uv` (PEP 723 inline deps), thin `.ps1`/`.cmd` shims. Go only if hook latency is measured as a problem. | Q12 |
| Entry point | One CLI: `hx <verb>`. Compact output by default, `--json` on every verb. | Q12, Q40 |
| Host | Windows-native. Agents use Git Bash. WSL/Docker only for sandboxes (L5 bench) and optional services (Phoenix). | Q27, Q32 |
| Tests | pytest for `hx` (importers, budgets, adapter contracts); runs before every auto-merge. | Q41 |
| Worktrees | State, telemetry and sim results (`sim.duckdb`, runs) stay in the main checkout's `harness/data/` from any worktree, so one store is comparable across batches. A worktree uses the main checkout's Godot exes and imports its own stale class cache before a run. A batch where Godot wrote no report for any run is not stored. Per-worktree stores would fragment `sim report`/fitness. Override: `HX_DATA_DIR`. | sw-mcu6 |

## 2. Telemetry
- **Ledger (Q11):** append-only DuckDB at `harness/data/ledger.duckdb`, plus raw source copies in `harness/data/raw/` (gitignored). Importers are re-runnable; the schema can evolve.
  Core tables: `session`, `call`, `tool_use`, `task_tag`, `quota_snapshot`, `job`.
- **Sources:**
  - Claude Code transcript JSONL importer + backfill of all existing history (Q20a); dedupe by `message.id`.
  - Claude Code OpenTelemetry → small Python OTLP receiver in `hx` (Q20b), right after the importer. No double counting.
  - OpenCode session importer (Q37).
  - LiteLLM gateway logs (Q19).
- **Retention (Q44):** keep everything indefinitely. User-level `cleanupPeriodDays` = 3650. The importer copies raw transcripts on import.
- **Unit of work (Q3):** a tracker task (`bead_id`). Untagged sessions are still aggregated and auto-tagged (Q13).
- **Spend (Q4):** tokens (input/output/cache read/cache write) plus an API-price USD estimate from a local price table. Local runs record wall time.
- **Metrics (Q39):** cache hit rate; tool-output size per tool/command; friction (retries, tool errors, denials, interrupts, compactions); human-wait vs agent-work time; outcome rate and cost per completed task; delegation acceptance rate; quota burn projection.
- **Views (Q21):** `hx report` (CLI) and `hx report --html` (static dashboard, no server). Phoenix (WSL/Docker) later, if trace drill-down is needed.
- **Status line:** Claude Pro 5-hour and weekly usage (`rate_limits.*`), cost per completed task, quota burn, unpushed auto-merges, advisory model hint (Q42).
- **Reports use local time (UTC+10).**

- *OTLP receiver (sw-lbm.6):* `hx otel` runs a stdlib HTTP receiver on 127.0.0.1:4318 (OTLP http/json only). The SessionStart hook starts it, and `.claude/settings.json` `env` turns on Claude Code's exporter with delta temporality.
  - **Storage:** payloads go to `data/raw/otel/<day>.jsonl` with account identity (`user.email`, `user.account_*`, `user.id`, `organization.id`) removed on receipt. Prompt and response text arrive redacted, Claude Code's default.
  - **No double counting:** ingest keeps only what transcripts lack, as events: `api_latency` (ms, per model), `tool_run` (ms, success, tool_use_id, which joins to `tool_use`), `tool_decision`, `api_error_otel`, `active_s`, `lines_changed`. Calls, tokens and cost stay with the transcript importer.
  - Event names and attributes were verified against a live `claude -p` run on 2026-11-01. Export applies to sessions started after the settings change.
- *OpenCode importer (sw-lbm.7):* OpenCode 2.x keeps sessions in SQLite (`~/.local/share/opencode/opencode.db`; override with `HX_OPENCODE_DB`).
  - `hx ingest` exports each changed session (only `session_v2` and `session_message`; the DB also holds account tokens and credentials) to `data/raw/opencode/<id>.jsonl`, then parses it into the same ledger tables.
  - Calls OpenCode sent through our gateway get `source = 'opencode-gateway'`. The gateway logs them too (client `gateway`), ingest marks the gateway's copy `gateway-dup` (same model and output tokens, gateway prompt = OpenCode input + cache read, within 2 min), and every total skips it (sw-lbm.23).
  - Tagging and mining read OpenCode sessions as well.

## 3. Session tagging (Q13)
Taxonomy, versioned in `harness/config/taxonomy.toml`:
- **kind**: feature / bugfix / refactor / content-data / research / harness / ops / chat
- **area**: free text, mapped to GDD systems where possible
- **complexity**: 1–5
- **outcome**: completed / partial / abandoned / blocked
- **friction**: computed, not judged

Tagged after each session by Bonsai, with confidence. *Built (sw-lbm.17):*
- The worker's `tag_session` job runs after every `session_end`, and from `hx worker tick` (Stop hook, at most every 6 h) for untagged sessions idle 12 h: long sessions never fire SessionEnd, and from 2026-11-13 to 11-17 none of the follow-ups ran (sw-55p).
- The digest holds up to 6 human prompts (600 characters each), the end of the final reply, and ledger stats.
- Activity facts are counted from the transcript, not judged (sw-jljn): human turns, assistant text replies, files edited (repo-relative), shell command heads. The tagger's tie-break rules use them: `harness` only when every edited file is agent tooling, `ops` for git/env/deploy chores, `research` only when nothing was edited, `chat` with no edits or shell work. Deterministic check: a chat with one human turn and no assistant reply is `abandoned` (`rule: chat-abandoned` on the row; tagger only, the audit stays independent). Taxonomy version 2 marks tags made with these rules.
- Friction is the share of tool calls that errored or were denied, plus 0.1 per interrupt and 0.05 per API error or compaction.
- The audit uses `claude-sonnet-5-5`, picked by a hash of the session id. Tags are raw rows in `data/raw/tags/`; join them to the ledger on session_id.
- First backfill: 18 sessions, 0 invalid. On the 2 audit pairs, kind and complexity agree but outcome does not: on one-word smoke sessions Bonsai says `abandoned` where Sonnet says `completed` or `blocked`.
 A random 10% is re-tagged by a stronger model to measure tagger accuracy (this doubles as a benchmark task). The reflection loop may propose new tags.

## 4. Gateway, providers, budgets
- **Hybrid capture (Q19):** Claude Code on the Pro subscription talks to Anthropic directly; Anthropic's terms allow a proxy only for your own Claude Code traffic, so we keep it out. Everything else goes through a native LiteLLM gateway (uv, no Docker, no Postgres), which logs into the ledger via OTel or a custom-logger callback.
- **Client-only free models (Q37):** OpenCode Zen free models (and possibly Antigravity CLI) can't be reached through the gateway. They are delegation targets run via headless OpenCode, tracked from imported data rather than enforced up front.
- **Config (Q30):** `harness/config/providers.toml`, one entry per provider:
  - `monthly_budget_usd`: default 0
  - `hard_stop`: default true
  - `billing`: default `"unknown"`. LiteLLM prices free-tier calls at list price, so on 2026-11-01 one Gemini call was recorded as $0.0025 and tripped the $0 hard stop. Only an account with no payment method (`billing = "none"`, set by the user) records that price as `list_usd` instead of spend.
  - OpenRouter (2026-11-01): the user bought the one-time $10 credit, which lifts `:free` models to 1,000 requests a day. Budget stays $0 with hard stop and billing stays `unknown`, because the account now holds credit that paid models could spend. The gateway serves only the `:free` model.
  - Antigravity is disabled until it runs. The OpenCode desktop app needs `HX_GATEWAY_KEY` in the user environment: `hx secrets export HX_GATEWAY_KEY --user-env`, run by the user (sw-lbm.22).
  - `enabled`: false keeps a provider on the roster but skips it everywhere. Mistral is disabled because Experiment-tier keys are no longer issued.
  - `alert_at`: e.g. 50/80/100%
  - free-tier RPM/RPD/TPD limits and reset timezone
  - `trains_on_data` flag
  The gateway enforces these before each call: an over-budget or over-quota provider gets an HTTP 429 that names the limit.
  - *Built (sw-lbm.10):* fallback is done by the **caller** (`hx delegate`), not LiteLLM. LiteLLM's pre-call hook only sees the first model of a fallback chain, so per-provider enforcement would be bypassed.
  - The caller moves to the next ladder-passing model on a 429.
  - LiteLLM 1.106.6 is pinned, run via `uvx` on Python 3.14 with no database.
  - Calls are logged raw to `data/raw/gateway/`.
  - Port 4000 requires a locally generated `HX_GATEWAY_KEY`.
- **Roster (Q24/Q37):**
  | Provider | Notes |
  |---|---|
  | Claude Pro | Tracked, not enforced |
  | Bonsai (local) | |
  | OpenRouter | Free models; one-time $10 for 1,000 requests/day. The unlock counts lifetime purchases. |
  | Gemini API free tier | |
  | Groq | |
  | Mistral | Experiment plan |
  | Cloudflare Workers AI | |
  | OpenCode Zen free models | |
  | Antigravity CLI | Quota to be checked |
  Dropped: GitHub Models (retired), Cerebras (trial only), Qwen Code (free tier reportedly shut down). NVIDIA NIM is unclear.
- **Policy (Q16):** one account per provider; stay within published limits; back off on 429; no key rotation to dodge limits.
- **Secrets (Q31):** Windows Credential Manager via `keyring`; fallback `%USERPROFILE%\.hx\secrets.env` for WSL and containers. Never in the repo; `hx doctor` scans for committed keys. The user creates accounts and pastes keys (checklist provided).

## 5. Repetitive tasks → tools
- **Seed verbs (Q40):** `hx status`, `hx godot check`, `hx godot test`, `hx godot mock` (UI mocks to PNG, E4Q3), `hx task`, `hx report`, `hx delegate`, `hx bench`, `hx worker`, `hx doctor`.
- **Mining (Q26):** transcripts from all projects plus OpenCode history, mined frequently by the local model as a post-session worker job (not monthly). Candidates are filed as tasks; use and tokens saved are measured per verb.
  - *Built (sw-lbm.18):* `hx mine` groups ledger shell commands into shapes. Wrappers are read through (`uv run pytest`). The verbs come from the ledger, so all Claude Code projects are covered; OpenCode follows with sw-lbm.7.
  - Thresholds: at least 3 sessions and 5 uses. Filing: at most 3 per run, at most every 6 h, deduplicated by shape.
  - Savings: each filed shape keeps its tokens per use as a baseline, to compare with the verb's tokens per use in `hx mine --report`.
  - First run (2026-11-01): no shape yet meets the 3-session bar. Only 2 sessions have real shell activity, and the top shape is `uv run pytest` with 17 uses in 1 session.
  - Built (sw-xs1): `hx find <regex> [path] [-C N] [--max N]` for the `sed && grep` / `grep && sed` pairs (94 uses). Output is capped, so no hand-written sed ranges. Check next week's mining counts.
  - Declined candidates (sw-0l2): `hx ls` (Get-ChildItem, 34 uses). It lists directories mostly outside the repo; the Glob tool and `ls` already give short output, so a verb would not cut tokens.
  - Declined candidates (sw-sy8): `hx read` (Get-Content, 12 uses). The Read tool already reads files with line ranges, and the example target was a config outside the repo; a verb would only duplicate it.
  - Declined candidates (sw-wv7): `hx status` (git status, 9 uses). `hx status` already exists and is a superset (branch, dirty counts, last commit, Godot, autoloads, tasks); the mined calls were raw `git status`, so use the existing verb.
  - Declined candidates (sw-ywf): `hx update <project> [--claim]` (`bd update`, 6 uses). The proposal misread `bd update` as a project updater; the real shape is `bd update <id> --claim/--append-notes`, which `hx task claim` and `hx task note` already wrap, and ~44 tokens per use is too small for a new verb.
  - Declined candidates (sw-k5a): `hx extract` (`sed -n A,Bp file; grep -n pat file`, 119 uses). `hx find <regex> <path> -C N --max N` already gives bounded `file:line: text` with context, and the Read tool takes offset/limit; a verb would duplicate both.
  - Declined candidates (sw-8v9): `hx show -n A,B file` (`grep && sed`, 43 uses). Same shape as sw-k5a: the Read tool takes offset/limit for a line range and `hx find <regex> <path> -C N` gives the match with context, so a verb would duplicate both.
  - Declined candidates (sw-8o1): `hx cat-sed` (`cat && sed`, 8 uses). Same shape as sw-k5a/sw-8v9: it reads two files with a line range, which the Read tool (offset/limit, parallel calls) already does; a verb would only duplicate it.
  - Declined candidates (sw-hw2): `hx find WarRoom tests` (`ls && grep`, 12 uses). The verb already exists: `hx find <regex> <path>` searches recursively with bounded output, and the Glob tool covers the `ls` half; the miner just never saw it used.
  - Declined candidates (sw-591): `hx bd create` (`bd create`, 11 uses). The example was `bd create --help`; the real shape is `bd create --title/--description/...`, which `hx task new` already wraps, and the cost is mostly the long description text the agent must write anyway, so a verb saves nothing.
   - Declined candidates (sw-i6q): `hx inspect` (`cat && grep`, 17 uses). Same shape as sw-k5a/sw-8o1: a whole-file read plus a pattern search, which the Read tool and `hx find <regex> <path> -C N` already cover; a verb would duplicate both.
  - Declined candidates (sw-i7r): `hx gut-run --dir ... --grep ... --head N` (raw Godot console GUT run piped to `grep -B6 | head`, 31 uses). `hx godot test --dir tests/sim` already runs GUT headlessly and prints only the summary and failures, so the manual grep/head filter is what the verb replaces; a second verb would duplicate it.
  - Declined candidates (sw-3fn): `hx searchlist <pattern> <file> <dir>` (`grep && ls`, 16 uses). Two unrelated commands glued together: `hx find <regex> <path> --max N` already gives the bounded search and the Glob tool lists a directory, so a verb would only fuse two independent calls (which can run in parallel) and its fixed argument shape would fit few real uses.
  - Declined candidates (sw-pie): `hx inspect -f <file> -r A-B -s <pattern> -d <dir>` (`sed && grep && ls`, 8 uses). Same shape as sw-k5a/sw-3fn: the Read tool takes offset/limit, `hx find <regex> <path> -C N` does the bounded search, and Glob lists a directory; three unrelated calls fused into one rigid argument shape that can already run in parallel.
  - Declined candidates (sw-4ei): `hx init-build` (`bd init`, 7 uses). The proposal (a build-directory initializer) does not match the shape: it is `bd init --help`, the beads CLI's one-time workspace setup, and the Godot project has no build directory to initialize (export is `export-builds`). A one-time command run in 3 sessions is mostly `--help` lookups, so a verb would save nothing.
  - Declined candidates (sw-9tr): `hx grep-multi <pattern> <path> --include` (`grep && echo ---- && grep`, 6 uses). The example is two different searches on different files joined by a separator echo. `hx find <regex> [path ...] --glob '*.gd' --max N` already does the bounded search with multiple paths, and `A|B` alternation covers multiple patterns; two independent calls can run in parallel, so a verb would only fuse them.
  - Declined candidates (sw-7hx): `hx diff` (`git diff`, 9 uses, ~571 tokens each). A wrapper that prints the uncommitted changes is `git diff` renamed: the saving would have to come from truncating or summarising the diff, which hides the very lines the caller needs, and `rtk` already compresses `git diff` output in Git Bash. For a bounded view, `git diff --stat` or `git diff -- <path>` is enough; `hx status` lists the dirty files.
  - Declined candidates (sw-9th): `hx test` (`uv run pytest`, 30 uses, ~130 tokens each). The command is already one short line (`uv run --project harness pytest -q`) and the `| tail -4` is the only part a verb would save; `hx godot test` covers the game side, and a second `hx test` would blur which suite it runs. Not worth a verb.
  - Declined candidates (sw-9n2): `hx updgrep <id> <pattern> <file>` (`bd update --claim && grep`, 6 uses, ~698 tokens each). The proposal ("updates the battle data") misreads `bd update --claim`, which claims a bead; fusing a claim with an unrelated search couples a tracker write to a read-only lookup, so a failed claim or empty grep would muddy both. `hx task claim <id>` and `hx find <regex> <path> --max N` already cover each half in a bounded form, and the two calls can run in parallel. The token cost is in the surrounding output, not the pair. Not worth a verb.
  - Declined candidates (sw-bzu): `hx bundles list [--all]` (`bd list`, 10 uses, ~127 tokens each). The proposal misread `bd list` as listing bundles; it is the tracker's issue list. `hx task ready` and `bd list --status=...` already give it, rtk compresses the output, and ~127 tokens per use is too small for a new verb.
  - Declined candidates (sw-3xk): `hx show-block <id>` (`bd show <id> | head -40`, 21 uses, ~233 tokens each). The proposal misread `bd show` as showing a "block"; it shows a tracker issue. `hx task show <id>` already wraps it (the tracker swap-point), and rtk compresses the output; a second verb would duplicate it. Not worth a verb.
  - Declined candidates (sw-1ga): `hx build ready` (`bd ready`, 8 uses, ~624 tokens each). The proposal misread `bd ready` as readying a build directory; it lists unblocked tracker issues. `hx task ready` already wraps it (the tracker swap-point) and `hx status` shows the ready tasks; the ~624 tokens is the list itself, which a verb cannot shrink. Not worth a verb.
  - Declined candidates (sw-hje): `hx history [-n N]` (`git log --oneline -3`, 15 uses, ~158 tokens each). `git log --oneline -N` is already one compact line per commit, so a wrapper only renames the flags and saves nothing; rtk compresses git output and `hx status` already shows the branch state. ~158 tokens per use is too small for a new verb. Not worth a verb.
  - Declined candidates (sw-9a9): `hx git-diff` (`git -C <worktree> diff main...HEAD`, 36 uses, ~383 tokens each). Same reasoning as sw-7hx: a wrapper is `git diff` renamed, and truncating the diff hides the lines the caller needs. rtk already compresses git output in Git Bash; `git diff --stat main...HEAD` gives a bounded view. Not worth a verb.
  - Declined candidates (sw-2yz): `hx show <commit-hash>` (`git show <hash> | head -80`, 24 uses, ~377 tokens each). A wrapper is `git show` renamed; the `| head` truncation is the caller's choice of how much to see, and a fixed cut hides lines they need. rtk already compresses git output in Git Bash, and `git show --stat <hash>` gives a bounded view. Not worth a verb.
  - Declined candidates (sw-5oz): `hx show` (`ls && cat`, 18 uses, ~665 tokens each). Same shape as sw-k5a/sw-i6q: the example was `ls data/ui/themes/; cat data/ui/styles.json | head -60`, a directory listing plus a bounded file read. The Glob tool lists a directory and the Read tool takes offset/limit, and the two calls can run in parallel; the ~665 tokens are the file content itself, which a verb would still print. Not worth a verb.
  - Declined candidates (sw-3y7): `hx stamp [--utc] [--format %Y%m%d-%H%M]` (`date -u +%Y%m%d-%H%M`, 8 uses, ~16 tokens each). `date -u +%Y%m%d-%H%M` is already one short command; a verb name plus flags is no shorter to type, and ~16 tokens per use is far below the cost of maintaining and documenting a new verb. Not worth a verb.
  - Declined candidates (sw-n0y): `hx wait <task-id> --until "checks:" --tail 25 [--interval 5]` (`until grep -q … output; do sleep 5; done; tail -25 …`, 9 uses in 9 sessions, ~187 tokens each). The proposed `<task-id>` cannot be resolved by hx: the mined loop polls Claude Code's internal background-task output file under `$TEMP/claude/…/tasks/`, which hx does not know about. A verb that takes a plain file path would be a `grep` loop with a sleep, and the harness already provides the wait itself (Monitor, which takes an until-loop and reports only matching output). The saving is ~187 tokens per use against a new verb to maintain. Not worth a verb.
  - Declined candidates (sw-s7p): `hx swarm peek [--dir ...] [--tail N]` (`ls && tail -c 3000 events.jsonl`, 15 uses, ~462 tokens each). It fuses two unrelated reads (a directory listing and a log tail) that can run in parallel, and the tokens are in the log content, not the pair. The swarm is a temporary run (ends 2026-11-24) and `hx swarm` already has status/report verbs, so a peek verb would not pay back.
  - Declined candidates (sw-rwm): `hx swarm inspect [path]` (`cat && ls`, 11 uses in 10 sessions, ~723 tokens each). Same shape as sw-5oz: a file read plus a directory listing that Read and Glob do in parallel; the tokens are the file content, which a verb would still print. The swarm is temporary (ends 2026-11-24). Not worth a verb.
  - Declined candidates (sw-58u): `hx commit <paths...> -m <message>` (`git add && git commit && git log --oneline -1`, 13 uses in 12 sessions, ~150 tokens each). The tokens are the commit message and paths, which the verb would still need as arguments; the saving is only the `git add`/`git log` glue. A wrapper would also hide which paths get staged and duplicate git behavior (hooks, quoting, `-q`). The swarm that produced the pattern ends 2026-11-24. Not worth a verb.
  - Declined candidates (sw-1rf): `hx recent [path] [-n N] [--ref REF]` (`ls && git log`, 10 uses in 10 sessions, ~265 tokens each). Same shape as sw-s7p/sw-rwm: a directory listing fused with `git log --oneline -N`, two unrelated reads that run in parallel (Glob or `ls -t | head`, and one short git command). The tokens are the output, which a verb would still print; `hx status` already shows the last commit. Not worth a verb.
  - Declined candidates (sw-dqv): `hx peek <worker-id> [--commit SHA] [-n N]` (`git -C <worktree> show --stat SHA | head -20; ls -t <worker log dir> | head -3`, 11 uses in 9 sessions, ~664 tokens each). Same shape as sw-1rf/sw-3fn: a git stat of one worktree fused with a listing of an unrelated log directory. Each half is already one short bounded command and the two run in parallel; the tokens are the output a verb would still print, and the worker/worktree/log path mapping would be hard-coded to the swarm layout, which ends 2026-11-24. Not worth a verb.
  - Declined candidates (sw-erw): `hx changes --range main..HEAD --search min_cost --path src` (`git log --oneline main..HEAD && grep -rn min_cost src`, 10 uses in 10 sessions, ~335 tokens each). The `git log --oneline main..HEAD` half is already one compact line per commit (a wrapper only renames it), and `hx find min_cost src --glob '*.gd' --max 20` already gives the bounded `file:line: text` grep with context. Fusing two independent reads into one rigid argument shape saves nothing the two parallel calls do not. Not worth a verb.
  - Declined candidates (sw-2re): `hx status --log 3` (`git log --oneline -3 && git status --short | head -5`, 9 uses in 9 sessions, ~134 tokens each). The verb already exists: `hx status --short --log N` prints the branch, dirty counts, changed files and the last N commits in one call (the `--log` flag is in `harness/src/hx/commands/status.py`). It is a superset of the mined pair, not a cheaper one: on this worktree the verb's output is ~347 chars against ~210 for the raw pair, so the agent gains nothing by switching. Keep the raw command or use the verb when the branch line is wanted; no new verb.
  - Declined candidates (sw-q8i): `hx summary --extract "Game Design Document/04*.md:55-100" --` (`sed -n && ls && grep`, 10 uses in 9 sessions). It is a three-part composite of verbs that exist: `hx slice <path>:<a>-<b>` gives the numbered range, `hx scan <dir>` the listing, and `hx find <regex> <path>` the bounded matches. Each returns short output in one call, so a wrapper would only join them. The shell glob in the example also does not expand in Git Bash, which `hx slice` avoids by taking an exact path.
  - Declined candidates (sw-0h1): `hx swarm config [--paths] [--raw]` (`grep && cat harness/swarm/swarm.toml`, 11 uses in 9 sessions, ~847 tokens each). It fuses two independent reads: the resolved STATE/DOCS/ROOT constants in `harness/src/hx/swarm.py` (module-level paths, no CLI output) and a small TOML file the Read tool already prints whole. Both calls can run in parallel, and the ~847 tokens are the TOML content, which a verb would still print. The paths are swarm-layout constants a verb would only re-echo, and the swarm ends 2026-11-24. Not worth a verb.
  - Declined candidates (sw-ybid): `hx inspect <command>` (`cat && grep && ls`, 6 uses in 6 sessions, ~1694 tokens each). Same shape as sw-i6q, which declined `hx inspect` for `cat && grep`: a whole-file read, a pattern search of the CLI registration, and a directory listing of sibling files. `hx find "add_parser|def main" harness/src/hx/cli.py` gives the registration lines with line numbers, `hx scan harness/src/hx/commands --name "find*"` lists the siblings, and Read takes offset/limit for the implementation head; the three calls run in parallel. A verb would fuse them into one fixed report that duplicates all three. Not worth a verb.
  - Declined candidates (sw-fxx9): `hx scan <files> --find <pattern> [--limit N]` (`wc -l <files> && grep -rn "<a>|<b>" src --include=*.gd | head -20`, 9 uses in 8 sessions, ~587 tokens each). The grep half is already `hx find <regex> src --glob '*.gd' --max 20`: on the mined pattern it prints the same `file:line: text` matches at about the same size (1325 vs 1261 chars, the `-C 0` run adds `--` separators), so the bounded output does not shrink. The wc half is two line counts that one short `wc -l` call gives, and a verb would add a `--find` that duplicates `hx find` for ~30 tokens of output. `hx scan` already names a directory listing, so the proposed verb would overload it. Not worth a verb.
  - Declined candidates (sw-d49y): `hx explore <file> <directory> <pattern>` (`cat && ls && grep -n "func "`, 7 uses in 6 sessions, ~1382 tokens each). Same shape as sw-i6q/sw-ybid: a whole-file read, a directory listing and a pattern search, which the Read tool (offset/limit), `hx scan <dir>` (or Glob) and `hx find <regex> <file> -C N --max N` already cover, and the three calls run in parallel. On the mined example, `hx find "^func " src/api/match_driver.gd --max 60` gives the bounded `file:line: text` matches and `hx scan src/api` the listing. A verb would print the same file content and fuse three independent reads into a rigid argument shape. Not worth a verb.

## 6. Encoding (Q27)
- **rtk** command-line tool only (Apache-2.0; not the BUSL proxy). Hook for Claude Code and OpenCode.
- rtk only rewrites the Bash tool, so agents use Git Bash by default; PowerShell only for Windows-only operations wrapped by `hx`.
- **A/B:** compression on/off randomized per session, recorded in the ledger. Keep if it saves ≥20% of tool-output tokens without more retries.

- *Built (sw-lbm.11):*
  - **Install:** `rtk-oss` v1.1.0, the Apache-2.0-only build without the BUSL engine; the plain `rtk` build bundles BUSL code, and `rtk-proxy` is BUSL. SHA-256 verified against the release checksums, installed to `~/.local/bin/rtk.exe` (already on PATH). Telemetry stays off: it's opt-in and was never enabled.
  - **Hook:** `harness/bin/rtk-hook` is a PreToolUse hook on Bash, plain bash so it adds no Python start-up. It picks the arm from a hash of the session id (on → `rtk hook claude`, off → unchanged); `HX_RTK=on|off` forces an arm. Before the arm, it denies any command over `HX_BASH_MAX` (7000) characters: Claude Code's Bash tool on Windows truncates commands at about 7.5K, which surfaces as an unmatched-quote error and silently drops the work (sw-2xq). The deny tells the agent to write a script file instead.
  - **Measurement:** each session's arm goes once to `data/raw/rtk/arms.jsonl`, which ingest loads as event `ab_rtk`. `hx ab rtk` compares Bash output tokens per call and error rate, and reports keep or drop once each arm has 10 unforced sessions.
  - Cost of the on arm is about 0.25 s per Bash call.
  - OpenCode (sw-lbm.24): `.opencode/plugins/hx.js` registers `api.tool.hook("execute.before")`. OpenCode runs the tool with the hook's returned input, which is undocumented in 2.2 and was read from the binary. For `shell` calls it pipes the command through the same `rtk-hook`, so both clients share one arm hash and one arms log.
  - Verified: an OpenCode run forced on raised rtk's command count by one, and the output was rtk's compact `git status`. The stored transcript still shows the model's original command.

- *Cohort experiments (sw-vh75.1, owner 2026-12-14):* rtk's arm is now its cohort in the general framework (`hx experiment`, `config/experiments.toml`): assigned once per session by `hx experiment assign` (SessionStart hook; the rtk hook assigns on the first Bash call for clients without one), stored in `data/experiment/sessions/<id>.json`, logged to `data/raw/experiment/`. The old hash is only a fallback. The hook still writes `arms.jsonl`, so `hx ab rtk` and the legacy history carry on. Next: every context unit (rule, skill index) becomes such an experiment (sw-vh75.2).

- *Context units (sw-vh75.2, owner 2026-12-14):* AGENTS.md is split into units in `harness/context/units/`, each not-fixed unit its own cohort experiment (`ctx.<id>`: default / alt / blank, weights 50 / 50 / 5 by default, so each unit is left out of about 9% of sessions). Claude Code gets its session's build from SessionStart hooks (`hx context emit`); `AGENTS.md` is the generated default build for the clients that are not randomised. Fixed: the preamble, environment (OS, shell, binaries) and the approval list.
  - Measured 2026-12-14: Claude Code persists a hook's `additionalContext` over 10,000 characters to a file and shows the model a 2 KB preview (9,900 arrived whole, 10,100 did not); the limit is per hook, and several hooks' outputs arrive in any order. So the build goes out in parts of at most 9,400 characters, cut between units.
  - The same limit had cut `bd prime`'s 10,634-character hook output to a preview in every session. It is now the command unit `beads-prime` inside those parts (and an experiment of its own); the separate `bd prime` hook is gone.
  - `bd setup` may rewrite the beads blocks in AGENTS.md directly; move such a change into `task-tracking.md` and rebuild (a test fails while AGENTS.md is stale).

- *Ratings (sw-vh75.4, owner 2026-12-14):* sessions are rated on a schedule (weekly by default, `hx experiment schedule`) and on demand over a date range with a chosen rater (`hx experiment evaluate --since 7d --model claude:opus-5.5:medium`). Raters see the tagger's digest only, so they are blind to cohorts. Claude raters run as sessions of kind `rater`, kept out of comparisons and rated by later runs. Human ratings (`hx experiment rate`) are kept apart from model ratings, so the model raters can be checked against them.
  - First local run (2026-12-14): the broker refused Qwen4 with 9,840 MiB free against 10,297 needed (desktop apps held 2.4 GB). Scheduled runs retry over a two-period window; `--fallback` names a second rater, unset by default because a cloud rater would see the owner's prompts.

## 7. Local model and delegation
- **Bonsai 2 27B** (PQ2_0 ternary, llama.cpp PrismML CUDA build, `:8080`) on an RTX 3060 12 GB.
- **Agent loop (Q23):** OpenCode drives Bonsai's tool use (`--jinja` tool calls). llama-server `--agent` is off for benchmark and delegate runs; fine for web-UI chat.
- **Delegation:** `hx delegate --level Ln --task …`, as a CLI and an MCP tool, routed through the gateway.
  - *Built (sw-lbm.15):* reads `config/routing.toml`. Lookup goes exact route → same class at a larger size → targets `auto` on every route of the level.
  - Candidates go through the gateway; the Claude subscription goes through `claude -p`. Fallback to the next candidate happens on a local model that can't start, a 429, or an error.
  - Nothing usable gives exit code 2 (escalate). A `review` verdict flags the output for checking.
  - `--agent` uses headless OpenCode, limited to models in `opencode.json`. The MCP tool is the stdlib `hx mcp` server; its `.mcp.json` entry is slated for removal (sw-68h; `.mcp.json` is a protected file, so the user removes it).
  - Raw call records without prompt or output go to `data/raw/delegate/`; ledger ingest is not done yet.
- **Lifecycle (Q33):** `hx worker` starts the local model on demand (through the GPU broker since sw-vh75.7) when about 11 GB of VRAM is free and stops it after 10 idle minutes. Jobs are queued in the ledger from client hooks (Claude Code SessionEnd/Stop, an OpenCode plugin). `hx delegate` calls jump the queue.
- *Worker as built (sw-lbm.16):*
  - The queue is SQLite (`data/worker/queue.sqlite`), not the ledger: DuckDB locks its file across processes.
  - Jobs retry 3 times. Jobs left running by a killed worker are recovered, and pending jobs are deduplicated per session.
  - Bonsai is stopped on idle only if the worker started it. `hx delegate` holds `data/worker/delegate.lock` so local jobs wait. (Superseded by GPU leases, sw-vh75.7.)
  - Hook enqueue costs about 480 ms, mostly hx startup (`uv run python` alone is 170 ms). The hook is async, so it's acceptable.
- *Start rule refined (sw-7si, from the first reflection run):*
  - `localmodel.start` measures Bonsai's own VRAM footprint (used after start minus used before) and saves it per context size in `data/bonsai/footprint.json`.
  - The local model starts when footprint + 512 MiB is free. Until a measurement exists, it falls back to Q33's ~11 GB.
  - Measured at 128k: 9,364 MiB, so it now starts with 9,876 MiB free. With desktop apps using ~2.2 GB, the old 11 GB rule never fired, and every tagging call fell back to OpenRouter's 50/day.
  - `hx delegate` also checks each provider once per call instead of once per target.
- *OpenCode shell (sw-68o):* OpenCode 2.2 picks its shell from config `shell`, then `$SHELL`, then pwsh, PowerShell, Git Bash and cmd. Unset, it ran pwsh, so models' bash idioms (`2>/dev/null`, `| head`, `grep`) caused most of the 79/403 shell errors. `opencode.json` now sets `"shell": "bash"`, which resolves to Git Bash (verified). That matches AGENTS.md's Git Bash rule and opens the way for the rtk hook (sw-lbm.24).
- *Worker idle clock (bug fixed 2026-11-01):* idle time now counts from the harness-started marker's mtime, and `hx delegate` touches the marker after each local call. Before, a worker that had been up for an hour killed a freshly started Bonsai on the next tick.
- *OpenCode 2.2 findings:*
  - Plugins are `export default { id, setup(api) }`. `api.event.subscribe({})` is an async iterable; its `types` filter delivered nothing.
  - A turn ends with `session.execution.succeeded`/`failed`.
  - `opencode run` attaches to the desktop app's background service by default, which uses that service's environment and working directory. `hx delegate --agent` uses `--standalone` and passes `HX_GATEWAY_KEY`.
  - The desktop app itself can't use the `hx` provider until `HX_GATEWAY_KEY` is in its environment.
- **Decision (sw-68h, 2026-11-23): retire the MCP registration, keep the rest; do not repair bonsai now.**
  - Evidence: the `delegate` MCP tool had 0 calls; `hx delegate` ran 9 times, all by 2026-11-01; all 150 `gateway_failure` and 62 `gateway_refused` events fell in 2026-10-31 to 11-01 (the launch and swarm-guard period); local Bonsai never started on the 12 GB card (~2.3 GB short, sw-hbz).
  - Retire: the `hx` entry in `.mcp.json` (protected file; the autopilot can't edit it, so the user empties it to `{"mcpServers": {}}`). It costs context in every Claude Code session for a tool nobody called. `hx mcp` stays in the CLI; re-add the entry if agents ever need it.
  - Kept: `hx delegate`, the gateway and the benchmark ladder. The session tagger, the worker and the swarm all route through them, and cloud candidates (Cloudflare, OpenRouter) do serve calls. sw-hbz already stops the doomed Bonsai start.
  - Not done: a smaller local model. Revisit only if the weekly reflection shows tagging or delegate spend that a local model would save; the benchmark ladder (§8) is the way to qualify one.
- **Decision (sw-0rao, owner 2026-12-06): Qwen4 35B-A3B replaces Bonsai as the local model.**
  - One setting names it: top-level `local_model = "qwen4"` in `providers.toml`. The worker, `hx delegate` (through `routing.toml`), `hx bonsai` (now `hx llm`, sw-vh75.7; `--provider` picks another) and `hx art` (stopping and restoring the server; `[vision]` in `art.toml` is Qwen4 with its mmproj) all follow it.
  - Bonsai stays in the roster with `enabled = false`; `hx bench route` skips disabled providers, so every route went to Qwen4 (filter_sort l with thinking, on one run). To switch back: `local_model = "bonsai"`, enable it, point `[vision]` back, `hx bench route --write`.
  - Weights on the NVMe F: (`F:/llm/models/qwen4-35b-a3b`); llama.cpp b13007 on D: (`D:/llm/llama.cpp/b13007`). The first download, on D:, is the owner's to keep or delete.
- **Decision (sw-vh75.7, owner 2026-12-14): one local-LLM layer: GPU profiles, a lease broker, one client; `hx llm` replaces `hx bonsai`.**
  - *Profiles* (`config/llm.toml`): `text` (the providers.toml `local_model`, Qwen4 on 8081, shared by many short calls), `vision` (Qwen4 + mmproj on 8091), `comfy` (ComfyUI on 8190) and `blender-job` (no server). Each has its launch command and VRAM need; a start measures the real footprint (`data/<provider>/footprint.json`, `data/gpu/footprint/<profile>.json`) and that wins over `vram_mib`. `[comfy]` and `[vision]` moved out of `art.toml`; the art engines (ComfyUI's Python, no hx package) read the profiles from `llm.toml`. A local provider no profile names (bonsai) gets a profile of its own name.
  - *Broker* (`hx.gpu`): a caller asks for a profile and holds a lease (`data/gpu/leases/<pid>-<n>.json`) while it uses it. The broker joins a healthy server, starts a stopped one when VRAM allows, and stops another server only when that one is idle (no request in `/slots`), was started by the harness (`data/gpu/servers/<profile>.json`, or the legacy `server.pid`) and no other live process leases it. Otherwise it refuses with the holder and the reason (`Refused.code`: busy, leased, foreign, vram, down, nostop, failed). An exclusive lease (hx art runs) clears the card and can restore what it stopped. A lease whose pid is gone (checked with the process start time, against pid reuse) is released on sight, so a crash frees the GPU. Every decision is printed on stderr with a `[gpu]` prefix.
  - *Replaced:* `data/worker/delegate.lock` (hx delegate now holds a lease on `text`; the worker takes no local jobs while another process leases it or anything holds the card exclusively); the worker's `<provider>.started` marker and mtime idle clock (the server record says `idle_stop` and `last_used`, which every release touches); art's `bonsai_busy`/`free_mib`/stop-and-restore in `with_gpu` (an exclusive lease on `comfy` or `vision` with restore; Blender steps take a shared `blender-job` lease).
  - *Client* (`hx.llm.call(profile_or_route, messages, …)`): lease → ensure the server → OpenAI-compatible call → a row in `data/raw/llm/<day>.jsonl` (no text). A profile name calls the server directly; `provider/alias` goes through the gateway with a lease on the provider's profile. A refusal is `Reply.error = "gpu: …"`, never an exception. `hx delegate` (and tagging through it) keeps its gateway call path and takes its lease from the broker; the art engines' vision calls stay in the engines (they run in ComfyUI's Python), under the lease `hx art` holds.
  - *Verb:* `hx llm profiles | status | lease | start | stop | probe`; `hx bonsai` is a deprecated alias. `hx llm start` keeps a server up (the worker won't idle it); a server started on demand is stopped after 10 idle minutes.
- **Context (Q18c):** 200k may not fit (estimated 10.4 GiB). The benchmark finds the best context size for the VRAM that's free.
  - *Measured (sw-lbm.12, `hx bonsai probe`):* every size up to 200k loads and fills on the RTX 3060.
  - Short-prompt generation speed is 34.5 t/s up to 128k, then 31.1 at 160k and 25.2 at 200k. Generation on a short prompt shouldn't depend on context size, so the drop means the driver is spilling into shared memory.
  - Chosen: **128k**. It runs at full speed, uses 10.4 GB with others' usage included, and leaves about 1.8 GB of headroom.
  - `hx llm start` (formerly `hx bonsai start`) launches llama-server directly from `providers.toml`, never with `--agent`.
- **OpenCode:** the desktop app's bundled CLI is v2.2.0. The project `opencode.json` routes OpenCode through the gateway as provider `hx`, with models `hx/bonsai/nothink` and `hx/bonsai/think`. The key comes from `HX_GATEWAY_KEY`, and force-push and history rewrites are denied. Verified end to end: a headless `opencode run --auto` created a file through a tool call, with every model call logged by the gateway.

- *Cache and compaction settings (sw-vh75.6, owner 2026-12-14):* `hx settings` (config/settings.toml) exposes the knobs each client really reads: Claude Code's env vars (names read from the 2.1.316 binary: `CLAUDE_CODE_PROMPT_CACHE_TTL`, `CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL`, `ENABLE_PROMPT_CACHING_1H`, `FORCE_PROMPT_CACHING_5M`, `DISABLE_PROMPT_CACHING`, `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE`, `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `DISABLE_AUTO_COMPACT`, `DISABLE_COMPACT`) and llama-server's flags (b13007). Everything starts unset (each client's default).
  - Baseline, 14 days to 2026-12-14: Claude Code main conversation 98.0% cache hit with every write 1h (the subscription default); subagents 97.9% with every write 5m; gateway calls report no cache reads.
  - Limits: Claude Code reads these at start-up, so they can't vary per session through hooks; an experiment over them needs launches hx controls (autopilot, evaluate, bench). llama-server values are per server start.

- *Retired (sw-vh75.8, owner 2026-12-14):* the swarm (`hx swarm`, `harness/swarm/`, its supervisor, workers and tests; the run ended 2026-11-24) and the `hx` entry in `.mcp.json` (the `delegate` MCP tool had no calls; `hx mcp` stays in the CLI). The parts autopilot and `hx human` use (git, the file lock, the merge gate, the backlog picker, bd calls) moved to `hx/repo.py`; its `PROTECTED` list now also guards `context/units/approvals.md`. `docs/swarm/` stays as history.

- *Recipes (sw-vh75.9, owner 2026-12-14):* `hx do` runs end-to-end toolchains from `config/recipes.toml`: `sprite` (concept, then Qwen4's vision model picks the design, then pick; the owner chose to let Qwen4 pick), `sprite-update`, and `wireframe-body` (Qwen4 writes a body for `art/wireframes.py`, renders, scores and revises; its code passes an AST allowlist and runs with the drawing helpers and a few builtins only). There was no local-LLM Blender workflow for wireframes: they are drawn by code, and the part format is far easier for the model than Blender scripts (the angels trial lost fine detail). First live run (2026-12-14): the broker refused the vision profile, 9,898 MiB free against its unmeasured 11,000 estimate.

- *Scaling down to fit (sw-rdsm, owner 2026-12-14):* a profile in `config/llm.toml` may carry `scale = { flag, limit, mib_per_step }`. When free VRAM is short of the full setting, the broker starts it with the flag moved one step at a time toward `limit` until it fits (Qwen4: `--n-cpu-moe` 28 to 40, about 425 MiB per expert layer moved to the CPU, from the 2026-11 measurements 28 = 10.2 GB and 24 = 11.9 GB). It says so, records the setting with the server (`hx llm status`) and measures that setting's footprint on its own, so the full-speed figure stays as it was. A scaled server is slower; it stays scaled until it is stopped (the worker stops idle ones).

- *GPU work waits (sw-nqkg, owner 2026-12-14):* a worker job the GPU broker turns away (busy, leased, short of VRAM) goes to status `waiting` without using an attempt, is tried again every 2 minutes, and fails only after waiting a day; the worker stays up while anything waits. `hx worker status` lists what waits and why. Interactive callers queue themselves when turned away: `hx do` (job `do_resume` continues the run; `--no-queue` fails instead), `hx context draft` (`catalog_draft`) and `hx experiment evaluate` with the local rater (`evaluate`, with the same window). Verified 2026-12-14: a draft refused under an exclusive lease waited, then ran when the lease ended.

## 8. Benchmark ladder (Q9/Q15/Q25/Q34)
| Level | Class | Checker |
|---|---|---|
| L1 | Reformat / transform | Exact diff |
| L2 | Schema data-fill (GDD-derived models) | Schema validation + rules |
| L3 | Summarize / classify / tag | Agreement with strong-model labels |
| L4 | GDScript from spec / template | `--check-only` + GUT |
| L5 | Multi-step repo edit with tools | Tests pass + diff stays in scope (sandboxed) |

- Each level runs across output sizes and context sizes (8k / 32k / 128k / max-fit), with thinking on and off, against Haiku as baseline.
- **Every roster model** runs the same ladder.
- **Routing table:** for each task class, the cheapest model that passes. Order: local → free → subscription, with quota headroom as the tie-break. ≥90% pass = automatic handoff; 70–90% = draft plus review by a stronger model. Time and VRAM are logged, not decisive.
- **First ladder (2026-11-01, suite v1, sw-lbm.14):** Haiku passes 20/20. Bonsai no-think (3 runs) is `auto` on 17 of 20 and holds through 96k of context padding on every small task.
  - Bonsai fails: filter_sort m (0/3; it miscounts) and l, and json_to_table l (scores 0.994, one row off).
  - Thinking mode is worse on large outputs: it runs into the 16k output cap on csv_to_json l and rename_drop m/l, and on command_mutates. It rescues only filter_sort m (n=1).
  - So `config/routing.toml` sends 18 routes to Bonsai (17 no-think, 1 think) and filter_sort l and json_to_table l to Haiku. Only 4 targets are tested so far; free-tier APIs are untested until their keys exist (sw-lbm.21).
- **Free-tier ladder (2026-11-01):**
  - OpenRouter `nemotron-3-ultra-550b:free` passes 19/20. It solves filter_sort m and l, which Bonsai fails, and misses only json_to_table l (149/161 rows). L1 large outputs are slow, about 3–4 min.
  - filter_sort l now routes to OpenRouter; only json_to_table l still goes to Haiku.
  - After the user confirmed no card on Gemini, Groq or Cloudflare (`billing = "none"`), full ladders ran. Pass rates exclude gate refusals:
    - Cloudflare gpt-oss-120b: 21/21
    - Gemini 3.5 Flash: 19/20
    - Groq gpt-oss-120b: 17/18, with output capped at 6k by its 8k TPM free tier, so the large tasks can't fit
  - Every route now has a free model; Haiku remains a fallback candidate only. filter_sort l and json_to_table l go to Gemini.
  - Bench calls retry upstream 429s that carry a "try again in Xs" hint.
  - Routing ignores gate refusals and connection errors: they say nothing about the model.
- **Qwen4 35B-A3B ladder (2026-12-06, sw-ajgw):** a candidate to replace Bonsai, run on the same RTX 3060 against Bonsai's 2026-11-01 suite v1 runs.
  - Setup: ggml-org Q4_K_M GGUF (31 GB, a 10 GB n-gram table read from disk on demand) on llama.cpp b13007 (official; `qwen4_moe` needs PR 33626, which the PrismML fork lacks). Provider `qwen4`, port 8081, `hx bonsai start --provider qwen4`.
  - Disk: the weights must sit on an SSD. Served from the HDD D:, a cold start ran at 4-5 t/s until the page cache filled; from the NVMe F: the first call ran at 32 t/s.
  - Placement: 28 of 40 layers' experts on the CPU (`--n-cpu-moe 28`) uses 10.2 GB of VRAM at 41 t/s; 24 reaches 11.9 GB and 20 spills to shared memory (23 t/s). Probe: 64k context at full speed (34 t/s generation, 423 t/s prefill); 128k spills (28.5 t/s).
  - No-think, 3 runs: 19/20 `auto` (Bonsai 17/20). It passes filter_sort m and json_to_table l, which Bonsai fails; only filter_sort l fails (as for Bonsai). p50 latency is 20-60% lower, partly from fewer tokens per output (csv_to_json l: 6.4k against 11.2k).
  - Think, 1 run: 18/20. It solves filter_sort l, misses json_to_table m and l by one row, and never hits the 16k output cap (Bonsai think: 7/12 on L1).
  - Padded context, small tasks: no-think 5/6 at 32k and 48k; filter_sort s answers `[]` (misses its one row) at both. Thinking mode passes it. Bonsai held 6/6 to 96k.
  - Through the gateway (`qwen4/nothink`): L3 5/5.
  - Verdict: better than Bonsai on every short-context measure, faster, and leaves the GPU the same headroom; weaker on a needle under long padding without thinking. Owner switched on 2026-12-06 (sw-0rao, §7).
- **Qwen4 as the art judge (2026-12-06, sw-0rao):** `art/touchup_trial.py` plants five kinds of flaw in finished skin paintings; 120 crops (20 clean) against Bonsai's 108 (18 clean, 2026-12-03).
  - Flaws found: free question 90% (Bonsai 73%), yes/no per flaw 90% (81%), yes/no beside the plain model 93% (69%), the before/after duel 92% (91%).
  - False alarms on clean crops: 6/20, 3/20, 4/20 (Bonsai 0/18, 1/18, 0/18). It is more sensitive and more jumpy; its flags only ask a person to look, and touchup's choice rests on the duel.
- **Qwen4 writing Blender models (2026-12-06, sw-0rao):** `art/angels_trial.py` has it invent four "strange and wonderful angels", write a `build()` script for each (Blender runs it, `art/angels_blender.py` lights and renders it), then describe its render blind and score it against the description.
  - With thinking on, every attempt spent its 24k tokens thinking and never wrote the script (0/4, about 10 minutes per attempt). Build with thinking off (the default; `--think` to try again).
  - Thinking off: 4/4 built, 3 on the first try (one `mathutils.Vector` misuse, fixed from the traceback). 2,500 to 6,000 tokens and 1 to 2.5 minutes a script; 215 to 1,033 objects, 5 to 8 materials, glow in all four.
  - Its own scores against the description: match 3 to 7, wonder 6 to 9. They agree with a reviewer's view: big structure and materials land (rings, cages, stacked bells, fern wings), while fine parts named in the description (eyes, strings, slatted wings) go missing or come out too small to read.
  - Usable for props and sketch-level shapes from a description; not yet for finished assets without a person (or a critique loop on its own renders) in the loop. forma (`hx forma`) stays the tool for game props.
- **Fixtures:** frozen in `harness/bench/`, sourced from:
  - GD-Agentic-Skills `.gd` files (held-out functions, L4)
  - GDD plus schemas (L2)
  - ledger transcripts (L3)
  - synthetic repos (L5)
- **Model advice (Q42):** the routing table also suggests which Claude model the main session should use. Advisory only.

## 9. Reflection and autonomy
- **Engine (Q29):** our own continual loop modelled on harness2's propose → probe → compose. It reads the ledger and transcripts, finds friction, and proposes changes. The thin slice is proposals only, filed as tasks, weekly.
- *Built (sw-lbm.19):* `hx reflect`, plus a worker job that runs at most every 7 days.
  - **Evidence** is mechanical: spend by client and provider with billing status, failing tools and command shapes, events, sessions by kind, high-friction sessions, tag-audit agreement, delegate fallbacks, gateway failures, unfiled mining shapes.
  - **Propose:** Sonnet, through `claude -p`, gives at most 5 proposals, each citing evidence keys.
  - **Probe** rejects a proposal that cites no evidence, falls outside the allowed areas, duplicates an open task (title word overlap ≥ 0.6), or asks for money or deletion. Negated mentions are allowed.
  - **Compose:** bd tasks labelled `reflection`. The full run is kept in `data/raw/reflection/`.
  - First run (2026-11-01) filed 4 tasks: PowerShell-safe verbs (OpenCode's shell tool failed 79/403), skipping Bonsai early when VRAM is short, compaction checkpoints, and failing fast on web tools.
- **Auto-apply (Q8/Q14), once the eval set exists:**
  1. Change made on an `auto/*` branch.
  2. pytest plus the ladder must pass with no score drop, within the change's token budget.
  3. Auto-merge, with a daily summary to the user.
  4. Auto-revert if live metrics regress over the next N sessions.
- **Agent freedom (Q35/Q38):** agents are broadly free to change things; push to `origin` is allowed; no force-push or history rewrite. Restrictions get added later only if needed.
- **Always needs user approval (Q38):**
  - raising any budget above its cap or otherwise spending money
  - deleting ledger or tracker history
  - publishing or posting externally
  - the loop editing this approval list

## 10. Task tracking (Q10/Q22)
- **beads** (`bd`, target ≥1.3.2), fresh database, embedded mode. Accessed only via `hx task ready|show|claim|close|new`, so the tracker can be swapped (td, Backlog.md) by replacing one adapter.
- Switch to beads' server mode only if parallel agents actually hit write contention.

## 11. Repo housekeeping
- AGENTS.md is canonical and was rewritten once monitoring was live (sw-lbm.20); `CLAUDE.md` is just `@AGENTS.md` (Q28). The bd-generated blocks keep their markers so `bd setup` can maintain them.
- The Godot-rules distillation now lives at `GD-Agentic-Skills/godot-skill-distillation.md` (restored by the user). Its integration is a deferred game-side task.
- Godot binary is 4.7.2; docs should match.
- `project.godot` main scene points at the removed `src/ui/main_menu.tscn`; that's a game-side task.

## 12. Open facts to verify during build
- Antigravity CLI free quota.
- Groq free-tier limits and training policy.
- Whether LiteLLM's custom-logger callback is in the open-source edition (OTel callback is a known-good fallback).
- Python hook latency on Windows (decides whether hooks are written in Go).
- Bonsai's best context size on 12 GB.
