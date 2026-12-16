#!/usr/bin/env bash
# Paints and ports every arena creature in arena_sprites.tsv that has no sprite yet (sw-l1su.53).
#   harness/art/arena_sprites.sh [creature ...]     (default: every row; a creature with sheets is skipped)
# Per creature: hx art skin <subject> arena-<creature> "<paint>" (10-12 min on the GPU), then
# hx art port <subject>-arena-<creature> <creature> --package arena. Results go to D:/ai-art/arena_sprites.jsonl;
# harness/art/arena_sprites_apply.py pastes the sprite blocks into the creature templates.
set -u
cd "$(dirname "$0")/../.."
LOG="D:/ai-art/arena_sprites.jsonl"
want=" $* "
while IFS=$'\t' read -r name subject paint; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  [[ $# -gt 0 && "$want" != *" $name "* ]] && continue
  if [[ -f "data/packages/arena/art/sprites/${name}_idle.png" ]]; then
    echo "$name: has sprites, skipped"; continue
  fi
  echo "$(date +%H:%M) $name: painting ($subject)"
  if ! harness/bin/hx art skin "$subject" "arena-$name" "$paint" > "D:/ai-art/skin_${name}.log" 2>&1; then
    echo "$(date +%H:%M) $name: skin FAILED (D:/ai-art/skin_${name}.log)"
    printf '{"creature": "%s", "ok": false, "step": "skin"}\n' "$name" >> "$LOG"
    continue
  fi
  out=$(harness/bin/hx art port "${subject}-arena-${name}" "$name" --package arena --json 2>/dev/null)
  if [[ $? -ne 0 ]]; then
    echo "$(date +%H:%M) $name: port FAILED"
    printf '{"creature": "%s", "ok": false, "step": "port"}\n' "$name" >> "$LOG"
    continue
  fi
  printf '{"creature": "%s", "ok": true, "skin": "%s-arena-%s", "port": %s}\n' "$name" "$subject" "$name" "$(echo "$out" | tr -d '\n')" >> "$LOG"
  echo "$(date +%H:%M) $name: done"
done < harness/art/arena_sprites.tsv
echo "batch finished"
