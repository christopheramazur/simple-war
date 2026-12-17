# Shared helpers for behaviour-experiment hooks (sw-ydt3.2). Source it after reading the hook JSON:
#   input=$(cat); . "$(dirname "${BASH_SOURCE[0]}")/lib/hook-lib.sh"
# These hooks run on every tool call, and on Windows each process (even a subshell) costs tens of
# milliseconds, so the not-enrolled path uses only bash builtins and only an enrolled session pays for jq.
# Cohorts come from the session's state file, written by `hx experiment assign` (the SessionStart hook).
# A session without one, or without the experiment, is left alone: a hook never rolls mid-session, so a
# session's cohort always covers the whole session.

HX_HERE="${BASH_SOURCE[0]%/*}/../.."
HX_SID=""
[[ $input =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] && HX_SID=${BASH_REMATCH[1]}
# Harness data lives in the main checkout, also when the hook runs from a worktree (hx.paths.data_dir);
# a worktree has no harness/data (git-ignored), so only there is git asked for the main checkout.
HX_DATA="${HX_DATA_DIR:-$HX_HERE/data}"
if [ -z "${HX_DATA_DIR:-}" ] && [ ! -d "$HX_DATA" ] && [ -n "$HX_SID" ]; then
  _common=$(git -C "$HX_HERE" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
  [ -n "$_common" ] && [ -d "${_common%/.git}/harness/data" ] && HX_DATA="${_common%/.git}/harness/data"
fi
HX_STATE="$HX_DATA/experiment/sessions/$HX_SID.json"

# hx_cohort EXP: sets HX_COHORT to the session's cohort of EXP, or "" (no state, or not assigned). A variable,
# not output, so callers need no subshell. HX_EXP="budget=on" forces a cohort, as for `hx experiment assign`.
hx_cohort() {
  HX_COHORT=""
  if [[ ",${HX_EXP:-}," =~ ,[[:space:]]*$1=([a-zA-Z0-9_-]+)[[:space:]]*, ]]; then HX_COHORT=${BASH_REMATCH[1]}; return; fi
  [ -f "$HX_STATE" ] || return 0
  local state
  state=$(<"$HX_STATE")
  [[ $state =~ \"$1\":[[:space:]]*\"([a-zA-Z0-9_-]+)\" ]] && HX_COHORT=${BASH_REMATCH[1]}
  return 0
}

# hx_hook_fields [EXP KEY=DEFAULT...]: one jq call that sets HX_AGENT, HX_AGENT_TYPE and HX_TRANSCRIPT (this
# thread's transcript) from the hook JSON and, given EXP, HX_PARAMS (an array) from the cohort's params in
# the state file, each key falling back to its default. In a subagent the hook's transcript_path is still the
# parent's; the subagent's own is <session dir>/subagents/agent-<agent_id>.jsonl (checked on 2.1.316).
hx_hook_fields() {
  local tp e="${1:-}" kv extra="" st="$HX_STATE" rest
  [ -n "$e" ] && shift
  for kv in "$@"; do extra="$extra, (\$st[0].params[\$e][\"${kv%%=*}\"] // \"${kv#*=}\" | tostring)"; done
  [ -f "$st" ] || st=/dev/null
  IFS=$'\x1f' read -r HX_AGENT HX_AGENT_TYPE tp rest < <(printf '%s' "$input" \
    | jq -r --arg e "$e" --slurpfile st "$st" \
      "[.agent_id // \"\", .agent_type // \"\", .transcript_path // \"\"$extra] | join(\"\\u001f\")" 2>/dev/null | tr -d '\r')
  IFS=$'\x1f' read -r -a HX_PARAMS <<< "$rest"
  if [ -n "$HX_AGENT" ]; then HX_TRANSCRIPT="${tp%.jsonl}/subagents/agent-$HX_AGENT.jsonl"; else HX_TRANSCRIPT="$tp"; fi
}

# hx_context_tokens: prompt size of this thread's latest model call (input + cache read + cache write), the
# number every further call re-reads. Empty when unknown. Call hx_hook_fields first.
hx_context_tokens() {
  [ -f "$HX_TRANSCRIPT" ] || return 0
  tail -c 400000 "$HX_TRANSCRIPT" 2>/dev/null | awk '
    /"usage"/ { line = $0 }
    function num(key,   hit) {
      if (!match(line, "\"" key "\"[ \t]*:[ \t]*[0-9]+")) return 0
      hit = substr(line, RSTART, RLENGTH); match(hit, /[0-9]+$/); return substr(hit, RSTART, RLENGTH) + 0
    }
    END { if (line != "") print num("input_tokens") + num("cache_read_input_tokens") + num("cache_creation_input_tokens") }'
}

# hx_effect EXP COHORT EFFECT [VALUE] [DETAIL]: record an applied effect (raw/experiment/effects.jsonl,
# ingested as event kind exp_effect), so a report can tell how often each cohort's hook acted.
hx_effect() {
  local agent=${HX_AGENT:-}
  mkdir -p "$HX_DATA/raw/experiment"
  jq -cn --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg s "$HX_SID" --arg a "$agent" --arg e "$1" --arg c "$2" \
    --arg fx "$3" --arg v "${4:-}" --arg d "${5:-}" \
    '{ts:$ts, session_id:$s, agent_id:(if $a == "" then null else $a end), experiment:$e, cohort:$c, effect:$fx,
      value:(if $v == "" then null else ($v|tonumber) end), detail:$d}' >> "$HX_DATA/raw/experiment/effects.jsonl"
}
