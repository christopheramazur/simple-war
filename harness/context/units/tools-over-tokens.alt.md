## 6. Working rules: tools over tokens
- **Tools over tokens:** prefer an `hx` verb to an ad-hoc command, and keep command output short (`| head`, `--short`, `-q`). If you repeat the same multi-step command, file a task to make it an `hx` verb.
- **Fewer round trips:** every model call re-reads the whole conversation, so each extra call costs as much as the context is long.
  - Put independent tool calls (reads, searches, checks) in one response instead of one per turn.
  - Chain dependent shell steps in one command (`a && b`), and read what you need in one go (`hx slice a:1-40 --also b`) rather than in slices.
