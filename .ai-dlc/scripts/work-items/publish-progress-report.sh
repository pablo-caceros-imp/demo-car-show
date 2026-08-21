#!/usr/bin/env bash
#
# Publishes a short implementation progress report (PR link + summary) to
# the work item, through whichever task manager this project is
# configured for (providers.taskManager.type in ai-dlc-config.yaml), and
# records the result as an IMPLEMENTATION_PROGRESS message in the
# ticket's workflow (.ai-dlc/workflow/<TICKET>/messages.jsonl, via
# scripts/workspace/orchestration-state.sh record-message) so
# scripts/hooks/validate-agent-completion.sh can verify it before Stop.
#
# Like scripts/task-manager/jira/create-work-item.sh, this script has no
# MCP/OAuth session of its own — for providers whose only integration is
# via MCP (currently jira), it delegates to that provider's renderer
# script to build the exact MCP tool call, and the calling agent must
# actually execute it via `mcp_call_tool`. That's why publishing is a
# two-step, explicit process rather than one shot:
#
#   1. Prepare (default): renders the payload for the configured
#      provider and prints it for the agent to feed into `mcp_call_tool`.
#      Nothing is persisted yet — a message is only ever recorded once
#      the external publish has actually succeeded (see
#      scripts/workspace/orchestration-state.sh, "Publishing" in
#      agents/orchestrator.md: only persist publishedTo.externalId after
#      the external operation succeeds).
#   2. Confirm (--confirm --published-external-id <id>): once the agent
#      has actually executed the MCP call successfully, re-run with
#      --confirm and the comment id it returned to append the
#      IMPLEMENTATION_PROGRESS message.
#
# Usage:
#   scripts/work-items/publish-progress-report.sh --ticket AIDLC-123 \
#     --pr-url https://github.com/org/repo/pull/42 \
#     --summary "Implemented X, added tests, updated docs." \
#     --run-id run-004
#   # ... agent calls mcp_call_tool with the printed payload ...
#   scripts/work-items/publish-progress-report.sh --confirm --ticket AIDLC-123 \
#     --run-id run-004 --pr-url https://github.com/org/repo/pull/42 \
#     --summary "Implemented X, added tests, updated docs." \
#     --published-external-id comment-891
#
# Flags:
#   --ticket <id>    Work item id, e.g. AIDLC-123. Optional — inferred
#                     from the current branch/worktree the same way
#                     scripts/workspace/validate-worktree.sh does.
#   --run-id <id>    The developer's current run id (e.g. run-004, from
#                     `orchestration-state.sh start-run`). Required —
#                     every message is linked to the run that produced it.
#   --pr-url <url>   URL of the PR implementing the ticket. Required.
#   --summary <text> Short implementation summary. Required.
#   --config <file>  Path to ai-dlc-config.yaml (default: alongside this scripts tree —
#                     .ai-dlc/ai-dlc-config.yaml once installed).
#   --confirm        Record the message now that the MCP call above
#                     actually succeeded (requires --published-external-id).
#   --published-external-id <id>  The task manager's comment id returned
#                     by the MCP call. Required with --confirm.
#   --json           Print the result as JSON instead of plain text.
#
# Requires: bash, git, python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ORCHESTRATION_STATE_SCRIPT="$REPO_ROOT/scripts/workspace/orchestration-state.sh"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,58p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

ticket=""
run_id=""
pr_url=""
summary=""
config_file=""
confirm=0
published_external_id=""
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --run-id) run_id="${2:-}"; shift 2 ;;
    --pr-url) pr_url="${2:-}"; shift 2 ;;
    --summary) summary="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --confirm) confirm=1; shift ;;
    --published-external-id) published_external_id="${2:-}"; shift 2 ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

command -v python3 >/dev/null 2>&1 || die "This script requires python3."
[[ -x "$ORCHESTRATION_STATE_SCRIPT" ]] || die "Missing $ORCHESTRATION_STATE_SCRIPT."

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository."
worktree_abs="$(git rev-parse --show-toplevel)"

# --- Identify the work item (same convention as
# scripts/workspace/validate-worktree.sh) -----------------------------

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
read_task_manager_type() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  awk '
    /^providers:[[:space:]]*$/ { p=1; next }
    p && /^[[:space:]]*taskManager:[[:space:]]*$/ { tm=1; next }
    tm {
      if ($0 ~ /^[[:space:]]*type:[[:space:]]*/) {
        line=$0; sub(/^[[:space:]]*type:[[:space:]]*/,"",line); print line; exit
      }
      if ($0 ~ /^[a-zA-Z]/) { exit }
    }
  ' "$file" | trim_yaml_value
}

branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
branch_prefix="${branch_prefix:-ai/}"
current_branch="$(git branch --show-current 2>/dev/null || true)"

if [[ -z "$ticket" && -n "$current_branch" && "$current_branch" == "$branch_prefix"* ]]; then
  ticket="${current_branch#"$branch_prefix"}"
fi
[[ -z "$ticket" ]] && ticket="$(basename "$worktree_abs")"

if ! [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  die "\"$ticket\" doesn't look like a work item id (expected e.g. AIDLC-123). Pass --ticket explicitly."
fi

provider_type="$(read_task_manager_type "$config_path" || true)"

emit_result() {
  local status="$1" message="$2"
  if [[ "$json_output" -eq 1 ]]; then
    python3 -c '
import json, sys
print(json.dumps({"status": sys.argv[1], "message": sys.argv[2], "ticketId": sys.argv[3], "prUrl": sys.argv[4]}))
' "$status" "$message" "$ticket" "$pr_url"
  else
    echo "$message"
  fi
}

# --- Confirm mode: the MCP call succeeded; record the message now ------

if [[ "$confirm" -eq 1 ]]; then
  [[ -z "$run_id" ]] && die "Missing required --run-id <id>."
  [[ -z "$pr_url" ]] && die "Missing required --pr-url <url>."
  [[ -z "$summary" ]] && die "Missing required --summary <text>."
  [[ -z "$published_external_id" ]] && die "Missing required --published-external-id <id> (the task manager's comment id returned by mcp_call_tool)."

  "$ORCHESTRATION_STATE_SCRIPT" record-message --ticket "$ticket" --role "${AI_DLC_AGENT_ROLE:-backend-developer}" \
    --run-id "$run_id" --type IMPLEMENTATION_PROGRESS --message "$summary" --pr-url "$pr_url" \
    --published-provider "$provider_type" --published-external-id "$published_external_id" >/dev/null \
    || die "Failed to record the IMPLEMENTATION_PROGRESS message for $ticket."

  emit_result "published" "Recorded the implementation report for $ticket as an IMPLEMENTATION_PROGRESS message."
  exit 0
fi

# --- Prepare mode: render the provider's payload; persist nothing yet --

[[ -z "$run_id" ]] && die "Missing required --run-id <id>."
[[ -z "$pr_url" ]] && die "Missing required --pr-url <url>."
[[ -z "$summary" ]] && die "Missing required --summary <text>."

[[ -z "$provider_type" ]] && die "providers.taskManager.type is not set in $config_path. Run the ai-dlc-setup skill (recon stage) first."

case "$provider_type" in
  jira)
    provider_script="$REPO_ROOT/scripts/task-manager/jira/publish-progress.sh"
    ;;
  *)
    die "No publish-progress renderer for taskManager type '$provider_type'. Add scripts/task-manager/$provider_type/publish-progress.sh (see scripts/task-manager/jira/publish-progress.sh for the pattern)."
    ;;
esac

[[ -x "$provider_script" ]] || die "Provider script not found or not executable: $provider_script"

payload="$("$provider_script" --ticket "$ticket" --pr-url "$pr_url" --summary "$summary" \
  --role "${AI_DLC_AGENT_ROLE:-backend-developer}" --config "$config_path")" \
  || die "Failed to build the $provider_type publish-progress payload."

log "Call mcp_call_tool with the payload below. Once it succeeds, re-run with the comment id it returned:"
log "  $(basename "${BASH_SOURCE[0]}") --confirm --ticket $ticket --run-id $run_id --pr-url $pr_url --summary \"$summary\" --published-external-id <comment id>"
log ""
printf '%s\n' "$payload"
