+++
id = "session-start"
order = 20
fixed = false
+++
## 2. Start of every session
1. `harness/bin/hx status`: branch, dirty files, Godot version, autoloads, in-progress and ready tasks.
2. Pick or confirm a task, then **claim it before working**: `bd update <id> --claim`. Run `bd close <id>` when done.
   Telemetry assigns token spend to tasks from these two commands, so unclaimed work counts as `(none)`.
3. Read only what the task needs (§4).
