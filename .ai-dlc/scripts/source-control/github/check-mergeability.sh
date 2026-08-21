#!/usr/bin/env bash
#
# Checks whether a GitHub PR can be merged cleanly, via the GitHub CLI
# (`gh`). Deterministic, no LLM calls — prints exactly one of:
#
#   MERGEABLE    no conflicts with the base branch
#   CONFLICTING  merging would produce conflicts
#   UNKNOWN      GitHub hasn't finished computing mergeability yet
#                (rare; retried a bounded number of times below)
#
# GitHub computes mergeability asynchronously after a push, so a
# freshly-opened or freshly-updated PR can briefly report UNKNOWN. This
# script retries a fixed number of times with a fixed delay — bounded and
# deterministic, not an open-ended poll — and returns whatever the last
# attempt reported.
#
# Requires: bash, the GitHub CLI (`gh`, authenticated: `gh auth status`).
#
# Usage:
#   scripts/source-control/github/check-mergeability.sh
#   scripts/source-control/github/check-mergeability.sh --pr https://github.com/org/repo/pull/42
#
# Flags:
#   --pr <url|number>  PR to check. Optional — defaults to the PR open
#                       for the current branch (`gh pr view`).
#   --retries <n>       Max attempts while GitHub reports UNKNOWN (default: 3).
#   --interval <secs>   Delay between retries (default: 2).
#   --json              Print the result as JSON instead of plain text.

set -uo pipefail

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

pr_target=""
retries=3
interval=2
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pr) pr_target="${2:-}"; shift 2 ;;
    --retries) retries="${2:-}"; shift 2 ;;
    --interval) interval="${2:-}"; shift 2 ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

command -v gh >/dev/null 2>&1 || die "This script requires the GitHub CLI (gh). See https://cli.github.com/."
gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."

if [[ -z "$pr_target" ]]; then
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository and no --pr given."
  current_branch="$(git branch --show-current 2>/dev/null || true)"
  [[ -n "$current_branch" ]] || die "HEAD is detached and no --pr given."
  pr_target="$current_branch"
fi

get_field() {
  local json="$1" field="$2"
  printf '%s' "$json" | (command -v jq >/dev/null 2>&1 \
    && jq -r --arg f "$field" '.[$f]' \
    || python3 -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1],""))' "$field")
}

attempt=1
mergeable="UNKNOWN"
pr_url=""
pr_number=""
merge_state=""
while [[ "$attempt" -le "$retries" ]]; do
  pr_json="$(gh pr view "$pr_target" --json url,number,mergeable,mergeStateStatus 2>/dev/null || true)"
  [[ -z "$pr_json" ]] && die "No PR found for '$pr_target'."

  mergeable="$(get_field "$pr_json" mergeable)"
  pr_url="$(get_field "$pr_json" url)"
  pr_number="$(get_field "$pr_json" number)"
  merge_state="$(get_field "$pr_json" mergeStateStatus)"

  [[ "$mergeable" != "UNKNOWN" ]] && break
  [[ "$attempt" -lt "$retries" ]] && sleep "$interval"
  attempt=$((attempt + 1))
done

case "$mergeable" in
  MERGEABLE|CONFLICTING|UNKNOWN) ;;
  *) mergeable="UNKNOWN" ;;
esac

if [[ "$json_output" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n --arg m "$mergeable" --arg u "$pr_url" --argjson n "${pr_number:-0}" --arg s "$merge_state" \
      '{mergeable: $m, url: $u, number: $n, mergeStateStatus: $s}'
  else
    python3 -c 'import json,sys; print(json.dumps({"mergeable":sys.argv[1],"url":sys.argv[2],"number":int(sys.argv[3] or 0),"mergeStateStatus":sys.argv[4]}))' \
      "$mergeable" "$pr_url" "${pr_number:-0}" "$merge_state"
  fi
else
  echo "$mergeable"
fi
