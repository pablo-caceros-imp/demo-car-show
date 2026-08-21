#!/usr/bin/env bash
#
# Deterministic check that a worktree has no unresolved merge conflicts.
# No LLM calls — this is the objective gate the merge-conflict-resolver
# agent must pass before committing/pushing its resolution (see
# agents/merge-conflict-resolver.md), and before sending the PR back to
# the Reviewer.
#
# Checks, in order:
#   1. No merge/rebase/cherry-pick/revert still in progress.
#   2. No unmerged ("U") paths in `git status --porcelain`.
#   3. No leftover conflict markers (<<<<<<<, =======, >>>>>>>) in any
#      tracked file — catches a file that was saved without fully
#      resolving the markers, even if git itself thinks it's resolved.
#
# Usage:
#   scripts/workspace/check-no-conflicts.sh [path]
#
# Flags:
#   --json   Print the result as JSON instead of plain text.
#
# Exit code 0 and "CLEAN" if nothing is found; exit 1 and a specific
# reason otherwise.

set -uo pipefail

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

target_path=""
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "Unknown argument: $1" ;;
    *)
      [[ -n "$target_path" ]] && die "Unexpected extra argument: $1"
      target_path="$1"; shift ;;
  esac
done

target_path="${target_path:-$PWD}"
git -C "$target_path" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository: $target_path"

emit() {
  local status="$1" reason="$2"
  if [[ "$json_output" -eq 1 ]]; then
    if command -v jq >/dev/null 2>&1; then
      jq -n --arg s "$status" --arg r "$reason" '{status: $s, reason: ($r | select(length > 0))}'
    else
      python3 -c 'import json,sys; print(json.dumps({"status":sys.argv[1],"reason":sys.argv[2] or None}))' "$status" "$reason"
    fi
  else
    if [[ -n "$reason" ]]; then
      echo "$status: $reason"
    else
      echo "$status"
    fi
  fi
}

# 1. No merge/rebase/cherry-pick/revert in progress.
for state_path in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply; do
  resolved="$(git -C "$target_path" rev-parse --git-path "$state_path" 2>/dev/null || true)"
  if [[ -n "$resolved" && -e "$resolved" ]]; then
    emit "CONFLICTS_REMAIN" "An operation is still in progress ($state_path) — finish or abort it."
    exit 1
  fi
done

# 2. No unmerged paths.
unmerged="$(git -C "$target_path" status --porcelain | awk '$1 ~ /U/ || ($1 == "AA") || ($1 == "DD") {print}')"
if [[ -n "$unmerged" ]]; then
  emit "CONFLICTS_REMAIN" "Unmerged paths present: $(printf '%s' "$unmerged" | tr '\n' ';')"
  exit 1
fi

# 3. No leftover conflict markers in tracked files.
markers="$(git -C "$target_path" grep -n -I -E '^(<<<<<<< |=======$|>>>>>>> )' -- . 2>/dev/null || true)"
if [[ -n "$markers" ]]; then
  emit "CONFLICTS_REMAIN" "Conflict markers found in tracked files: $(printf '%s' "$markers" | tr '\n' ';')"
  exit 1
fi

emit "CLEAN" ""
exit 0
