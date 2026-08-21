#!/usr/bin/env bash
#
# Publishes a code review (verdict + detailed comment) on a GitHub PR via
# the GitHub CLI (`gh`). Deterministic: no LLM calls — it only formats and
# submits whatever verdict/comment the reviewer already decided on.
#
# Intentionally does NOT merge the PR, close it, or touch the branch —
# only `gh pr review` (post a review) is available here. The reviewer
# role must never merge PRs; see agents/reviewer.md.
#
# Requires: bash, the GitHub CLI (`gh`, authenticated: `gh auth status`).
#
# Usage:
#   scripts/source-control/github/publish-pr-review.sh \
#     --verdict APPROVED --comment "$(cat review.md)"
#   scripts/source-control/github/publish-pr-review.sh \
#     --pr https://github.com/org/repo/pull/42 \
#     --verdict CHANGES_REQUIRED --comment "..."
#
# Flags:
#   --pr <url|number>  PR to review. Optional — defaults to the PR open
#                       for the current branch (`gh pr view`).
#   --verdict <v>       APPROVED or CHANGES_REQUIRED. Required.
#   --comment <text>    Detailed review comment (markdown). Required.
#   --json              Print the result as JSON instead of plain text.

set -uo pipefail

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

pr_target=""
verdict=""
comment=""
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pr) pr_target="${2:-}"; shift 2 ;;
    --verdict) verdict="${2:-}"; shift 2 ;;
    --comment) comment="${2:-}"; shift 2 ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

command -v gh >/dev/null 2>&1 || die "This script requires the GitHub CLI (gh). See https://cli.github.com/."
gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."

case "$verdict" in
  APPROVED) review_flag="--approve" ;;
  CHANGES_REQUIRED) review_flag="--request-changes" ;;
  "") die "Missing required --verdict <APPROVED|CHANGES_REQUIRED>." ;;
  *) die "Invalid --verdict '$verdict'. Must be exactly APPROVED or CHANGES_REQUIRED." ;;
esac

[[ -z "$comment" ]] && die "Missing required --comment <text>."

if [[ -z "$pr_target" ]]; then
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository and no --pr given."
  current_branch="$(git branch --show-current 2>/dev/null || true)"
  [[ -n "$current_branch" ]] || die "HEAD is detached and no --pr given."
  pr_target="$current_branch"
fi

state="$(gh pr view "$pr_target" --json state -q .state 2>/dev/null || true)"
[[ -z "$state" ]] && die "No PR found for '$pr_target'."
[[ "$state" == "OPEN" ]] || die "PR for '$pr_target' is not open (state: $state); nothing to review."

if ! output="$(gh pr review "$pr_target" "$review_flag" --body "$comment" 2>&1)"; then
  die "gh pr review failed: $output"
fi

pr_url="$(gh pr view "$pr_target" --json url -q .url 2>/dev/null || true)"

if [[ "$json_output" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n --arg v "$verdict" --arg u "$pr_url" '{status: "reviewed", verdict: $v, url: $u}'
  else
    python3 -c 'import json,sys; print(json.dumps({"status":"reviewed","verdict":sys.argv[1],"url":sys.argv[2]}))' "$verdict" "$pr_url"
  fi
else
  echo "Published $verdict review on $pr_url"
fi
