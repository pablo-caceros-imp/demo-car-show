#!/usr/bin/env bash
#
# Creates a PR for the current implementation branch via the GitHub CLI
# (`gh`), or returns the existing one if a PR for this branch already
# exists (idempotent — never opens a second PR for the same branch).
# Records the PR URL/number/status into the ticket's workflow state
# (.ai-dlc/workflow/<TICKET>/state.json, via
# scripts/workspace/orchestration-state.sh set-pr) so
# scripts/hooks/validate-agent-completion.sh can verify it before Stop.
#
# Unlike the Jira scripts in scripts/task-manager/, `gh` is a real
# authenticated CLI the agent can run directly — no MCP hand-off needed
# here, this script actually creates the PR.
#
# Requires: bash, git, the GitHub CLI (`gh`, authenticated: `gh auth
# status`), and one JSON tool: jq (preferred) or python3.
#
# Usage:
#   scripts/source-control/github/create-pr.sh [--ticket AIDLC-123] \
#     [--title "..."] [--body "..."] [--base main] [--draft] [--json]
#
# Flags:
#   --ticket <id>   Work item id, e.g. AIDLC-123. Optional — inferred
#                    from the current branch/worktree the same way
#                    scripts/workspace/validate-worktree.sh does. Used to
#                    build a default title/body when --title/--body are
#                    omitted.
#   --title <text>  PR title (default: "<ticket>: <branch, humanized>").
#   --body <text>   PR body (default: a short "Implements <ticket>." stub).
#   --base <ref>    Base branch (default: origin's default branch).
#   --config <file> Path to ai-dlc-config.yaml (default: alongside this scripts tree — .ai-dlc/ai-dlc-config.yaml once installed).
#   --draft         Create as a draft PR.
#   --json          Print the result as JSON instead of plain text.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
ORCHESTRATION_STATE_SCRIPT="$REPO_ROOT/scripts/workspace/orchestration-state.sh"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

ticket=""
title=""
body=""
base_ref=""
config_file=""
draft=0
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --title) title="${2:-}"; shift 2 ;;
    --body) body="${2:-}"; shift 2 ;;
    --base) base_ref="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --draft) draft=1; shift ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

command -v gh >/dev/null 2>&1 || die "This script requires the GitHub CLI (gh). See https://cli.github.com/."
[[ -x "$ORCHESTRATION_STATE_SCRIPT" ]] || die "Missing $ORCHESTRATION_STATE_SCRIPT."
gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository."
worktree_abs="$(git rev-parse --show-toplevel)"
current_branch="$(git branch --show-current 2>/dev/null || true)"
[[ -n "$current_branch" ]] || die "HEAD is detached; check out the implementation branch first."

config_path="${config_file:-$REPO_ROOT/ai-dlc-config.yaml}"

trim_yaml_value() {
  sed -E "s/^[[:space:]]*//; s/[[:space:]]*(#.*)?\$//; s/^[\"']//; s/[\"']\$//"
}
read_workspace_field() {
  local file="$1" field="$2"
  [[ -f "$file" ]] || return 0
  awk -v field="$field" '
    /^[[:space:]]*workspace:[[:space:]]*$/ { found=1; next }
    found {
      if ($0 ~ "^[[:space:]]*" field ":[[:space:]]*") {
        line = $0; sub("^[[:space:]]*" field ":[[:space:]]*", "", line); print line; exit
      }
      if ($0 ~ /^[^[:space:]]/) { found = 0 }
    }
  ' "$file" | trim_yaml_value
}
read_protected_list() {
  local raw
  raw="$(read_workspace_field "$config_path" "protectedBranches" || true)"
  raw="${raw#\[}"; raw="${raw%\]}"
  if [[ -n "${raw//[[:space:]]/}" ]]; then
    IFS=',' read -ra items <<<"$raw"
    for item in "${items[@]}"; do printf '%s\n' "$item" | trim_yaml_value; done
  else
    printf 'main\nmaster\n'
  fi
}

mapfile -t protected_branches < <(read_protected_list)
for p in "${protected_branches[@]}"; do
  [[ -n "$p" && "$current_branch" == "$p" ]] && die "Refusing to open a PR from protected branch '$current_branch'."
done

branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
branch_prefix="${branch_prefix:-ai/}"
if [[ -z "$ticket" && "$current_branch" == "$branch_prefix"* ]]; then
  ticket="${current_branch#"$branch_prefix"}"
fi
[[ -z "$ticket" ]] && ticket="$(basename "$worktree_abs")"

if [[ -z "$base_ref" ]]; then
  base_ref="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's@^origin/@@' || true)"
  if [[ -z "$base_ref" ]]; then
    for candidate in main master; do
      if git show-ref --verify --quiet "refs/remotes/origin/$candidate" || git show-ref --verify --quiet "refs/heads/$candidate"; then
        base_ref="$candidate"; break
      fi
    done
  fi
  [[ -z "$base_ref" ]] && die "Couldn't determine a base branch. Pass --base <ref> explicitly."
fi

if [[ -z "$title" ]]; then
  if [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
    title="$ticket: ${current_branch#"$branch_prefix"}"
  else
    title="$current_branch"
  fi
fi
[[ -z "$body" ]] && body="Implements $ticket."

# --- Record the PR into the ticket's workflow state ------------------

record_pr() {
  local url="$1" number="$2" status="$3"
  if [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
    "$ORCHESTRATION_STATE_SCRIPT" set-pr --ticket "$ticket" \
      --pr-url "$url" --pr-number "$number" --pr-status "$status" >/dev/null \
      || die "Failed to record the PR into .ai-dlc/workflow/$ticket/state.json."
  else
    log "Warning: \"$ticket\" doesn't look like a work item id; not recording the PR into workflow state."
  fi
}

emit_result() {
  local status="$1" url="$2" number="$3"
  if [[ "$json_output" -eq 1 ]]; then
    if command -v jq >/dev/null 2>&1; then
      jq -n --arg s "$status" --arg u "$url" --argjson n "$number" --arg t "$ticket" \
        '{status: $s, url: $u, number: $n, ticketId: $t}'
    else
      python3 -c 'import json,sys; print(json.dumps({"status":sys.argv[1],"url":sys.argv[2],"number":int(sys.argv[3]),"ticketId":sys.argv[4]}))' \
        "$status" "$url" "$number" "$ticket"
    fi
  else
    echo "PR $status: $url (#$number)"
  fi
}

# --- Idempotency: return the existing PR for this branch if there is one --

existing_json="$(gh pr view "$current_branch" --json url,number,state 2>/dev/null || true)"
if [[ -n "$existing_json" ]]; then
  existing_state="$(printf '%s' "$existing_json" | (command -v jq >/dev/null 2>&1 && jq -r '.state' || python3 -c 'import json,sys;print(json.load(sys.stdin).get("state",""))'))"
  existing_url="$(printf '%s' "$existing_json" | (command -v jq >/dev/null 2>&1 && jq -r '.url' || python3 -c 'import json,sys;print(json.load(sys.stdin).get("url",""))'))"
  existing_number="$(printf '%s' "$existing_json" | (command -v jq >/dev/null 2>&1 && jq -r '.number' || python3 -c 'import json,sys;print(json.load(sys.stdin).get("number",0))'))"
  if [[ "$existing_state" == "OPEN" ]]; then
    log "PR already exists for '$current_branch'; not creating another one."
    record_pr "$existing_url" "$existing_number" "OPEN"
    emit_result "existing" "$existing_url" "$existing_number"
    exit 0
  fi
fi

# --- Create the PR ------------------------------------------------------

create_args=(pr create --base "$base_ref" --head "$current_branch" --title "$title" --body "$body")
[[ "$draft" -eq 1 ]] && create_args+=(--draft)

if ! new_url="$(gh "${create_args[@]}" 2>&1)"; then
  die "gh pr create failed: $new_url"
fi
new_url="$(printf '%s' "$new_url" | tail -1)"

created_json="$(gh pr view "$current_branch" --json url,number 2>/dev/null || true)"
new_number="$(printf '%s' "$created_json" | (command -v jq >/dev/null 2>&1 && jq -r '.number' || python3 -c 'import json,sys;print(json.load(sys.stdin).get("number",0))'))"

record_pr "$new_url" "$new_number" "OPEN"
emit_result "created" "$new_url" "$new_number"
