+++
id = "autonomy"
order = 61
fixed = false
+++
## 6. Working rules: autonomy
- **Work autonomously through the backlog.** When a task is done: run the tests, `bd close` it, commit, push, then claim the next `bd ready` task and keep going without asking.
  - Stop and ask only for one of these:
    - billing or funding
    - guardrails (the list above, secrets, safety)
    - a blocking design decision that the GDD and `~/harness/DESIGN.md` don't settle
    - work only the user can do (accounts, logins)
  - Otherwise make the call, record it in the task notes, and move on.
