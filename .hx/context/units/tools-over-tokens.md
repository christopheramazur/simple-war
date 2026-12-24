+++
id = "tools-over-tokens"
order = 62
fixed = false
metric = "cache_reads"  # alt asks for batched tool calls: compare tools/resp (sw-ydt3.5)
+++
## 6. Working rules: tools over tokens
- **Tools over tokens:** prefer an `hx` verb to an ad-hoc command, and keep command output short (`| head`, `--short`, `-q`). If you repeat the same multi-step command, file a task to make it an `hx` verb.
