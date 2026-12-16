+++
id = "long-sessions"
order = 65
fixed = false
+++
## 6. Working rules: long sessions
- **Long sessions:** at each milestone, record goal, decisions, next step and blockers with `hx task note <id> "…"`.
  - **Checkpoint before compaction:** when the context is about 70% full, or a compaction looks imminent, first write a short checkpoint to the claimed task with `hx task note <id> "CHECKPOINT: goal; files touched; failing tests; next step"`. After a compaction, read that note first (`hx task show <id>`) instead of re-deriving the context.
  - After about 2 compactions in one session, or near the context limit, write that hand-off and continue in a fresh session that starts from the note.
  - A blocked task always gets its blocker written down.
