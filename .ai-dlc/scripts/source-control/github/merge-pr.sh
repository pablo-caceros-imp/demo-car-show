#!/usr/bin/env bash
#
# Merges a GitHub PR via the GitHub CLI (`gh`). Deterministic, no LLM
# calls. Idempotent: if the PR is already merged, reports success instead
# of erroring, so re-running this after a partial failure (e.g. the
# transition or cleanup step failed afterwards) is always safe.
#
# This is an Orchestrator-only action — the reviewer must never call
# this script; see agents/reviewer.md and agents/orchestrator.md.
#
# Before merging, this re-checks mergeability itself (via
# check-mergeability.sh) as a safety net, even if the Orchestrator already
# checked it — so this script can never merge a CONFLICTING PR by
# accident, regardless of call order. A CONFLICTING or UNKNOWN result
# blocks the merge; see scripts/source-control/github/check-mergeability.sh
# and agents/merge-conflict-resolver.md for the recovery flow.
#
# Requires: bash, the GitHub CLI (`gh`, authenticated: `gh auth status`).
#
# Usage:
#   scripts/source-control/github/merge-pr.sh
#   scripts/source-control/github/merge-pr.sh --pr https://github.com/org/repo/pull/42 --method squash
#
# Flags:
#   --pr <url|number>  PR to merge. Optional — defaults to the PR open
#                       for the current branch (`gh pr view`).
#   --method <m>        merge | squash | rebase (default: squash).
#   --skip-mergeability-check  Skip the pre-merge mergeability re-check
#                       (the Orchestrator has already handled it). Use
#                       sparingly — it's the one thing standing between
#                       this script and merging a conflicting PR.
#   --json               Print the result as JSON instead of plain text.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

pr_target=""
method="squash"
json_output=0
skip_mergeability_check=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pr) pr_target="${2:-}"; shift 2 ;;
    --method) method="${2:-}"; shift 2 ;;
    --skip-mergeability-check) skip_mergeability_check=1; shift ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

command -v gh >/dev/null 2>&1 || die "This script requires the GitHub CLI (gh). See https://cli.github.com/."
gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."

case "$method" in
  merge|squash|rebase) ;;
  *) die "Invalid --method '$method'. Must be one of: merge, squash, rebase." ;;
esac

if [[ -z "$pr_target" ]]; then
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository and no --pr given."
  current_branch="$(git branch --show-current 2>/dev/null || true)"
  [[ -n "$current_branch" ]] || die "HEAD is detached and no --pr given."
  pr_target="$current_branch"
fi

emit_result() {
  local status="$1" url="$2"
  if [[ "$json_output" -eq 1 ]]; then
    if command -v jq >/dev/null 2>&1; then
      jq -n --arg s "$status" --arg u "$url" '{status: $s, url: $u}'
    else
      python3 -c 'import json,sys; print(json.dumps({"status":sys.argv[1],"url":sys.argv[2]}))' "$status" "$url"
    fi
  else
    echo "PR $status: $url"
  fi
}

pr_json="$(gh pr view "$pr_target" --json url,number,state 2>/dev/null || true)"
[[ -z "$pr_json" ]] && die "No PR found for '$pr_target'."

get_field() {
  local field="$1"
  printf '%s' "$pr_json" | (command -v jq >/dev/null 2>&1 \
    && jq -r --arg f "$field" '.[$f]' \
    || python3 -c 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1],""))' "$field")
}

pr_state="$(get_field state)"
pr_url="$(get_field url)"

case "$pr_state" in
  MERGED)
    emit_result "already-merged" "$pr_url"
    exit 0
    ;;
  OPEN)
    if [[ "$skip_mergeability_check" -ne 1 ]]; then
      mergeability="$("$SCRIPT_DIR/check-mergeability.sh" --pr "$pr_target" 2>&1)" \
        || die "Failed to check mergeability: $mergeability"
      case "$mergeability" in
        MERGEABLE) ;;
        CONFLICTING)
          die "PR $pr_url has merge conflicts with its base branch; refusing to merge. Resolve them first (see agents/merge-conflict-resolver.md) and get the PR re-reviewed."
          ;;
        *)
          die "PR $pr_url mergeability is '$mergeability', not confirmed MERGEABLE; refusing to merge. Re-run scripts/source-control/github/check-mergeability.sh, or pass --skip-mergeability-check if you've already verified it."
          ;;
      esac
    fi

    if ! merge_output="$(gh pr merge "$pr_target" "--$method" 2>&1)"; then
      die "gh pr merge failed: $merge_output"
    fi
    emit_result "merged" "$pr_url"
    exit 0
    ;;
  *)
    die "PR $pr_url is '$pr_state' (neither OPEN nor MERGED); cannot merge it automatically."
    ;;
esac
