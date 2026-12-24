+++
id = "approvals"
order = 60
fixed = true
reason = "guardrail: the owner-approval list (changing it needs the owner)"
+++
## 6. Working rules: freedom and approvals
- **Agents may change things freely**, including commits and `git push` to `origin`. Never force-push or rewrite history.
- **Ask the user first** for any of these:
  - spending money or raising any budget in `~/harness/config/`
  - deleting ledger, transcript or tracker history
  - publishing or posting anything externally
  - changing this list
