+++
id = "commands-automation"
order = 72
fixed = false
+++
## 7. Build & test: automation
| Do | Command |
|---|---|
| Headless Claude on the backlog | `harness/bin/hx autopilot start` (`stop`, `status`, `run --once`); one bead at a time inside the Claude plan's 5-hour and weekly limits, caps in `harness/config/autopilot.toml` |
| Owner's inbox | `harness/bin/hx human` (interactive; `--list`; `answer <id> "text" --then release\|close\|note`): beads labelled `needs-human`, `human` or `autopilot-blocked`; an answer goes to the bead notes, beads it names, the beads it blocks (on close) and `docs/owner-answers.md`, and release resets autopilot's attempts. Agents: label a bead `needs-human` to ask the owner |
