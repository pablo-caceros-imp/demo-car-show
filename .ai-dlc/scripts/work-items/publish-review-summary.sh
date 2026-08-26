#!/usr/bin/env bash
#
# Publishes a short code-review summary (verdict + summary + PR link) to
# the work item, through whichever task manager this project is
# configured for (providers.taskManager.type in ai-dlc-config.yaml), and
# records the verdict as a REVIEW_FEEDBACK message in the ticket's
# workflow (.ai-dlc/workflow/<TICKET>/messages.jsonl, via
# scripts/workflow/workflow-message.sh record).
# Mirrors scripts/work-items/publish-progress-report.sh's provider
# dispatch and two-step prepare/--confirm shape: a message is only ever
# recorded once the external publish has actually succeeded.
#
# Like publish-progress-report.sh, this script has no MCP/OAuth session
# of its own — for providers whose only integration is via MCP (currently
# jira), it delegates to that provider's renderer script to build the
# exact MCP tool call, and the caller must actually execute it via
# `mcp_call_tool`.
#
# Intentionally does not transition the ticket's workflow status — that
# decision belongs to the Orchestrator, not the reviewer. See
# agents/reviewer.md and scripts/task-manager/jira/publish-review-summary.sh.
#
# Usage:
#   scripts/work-items/publish-review-summary.sh --ticket AIDLC-123 \
#     --verdict APPROVED --summary "Looks good, minor nits only." \
#     --pr-url https://github.com/org/repo/pull/42 --run-id run-005
#   # ... agent calls mcp_call_tool with the printed payload, then posts
#   #     the PR review via publish-pr-review.sh ...
#   scripts/work-items/publish-review-summary.sh --confirm --ticket AIDLC-123 \
#     --run-id run-005 --verdict APPROVED --summary "Looks good, minor nits only." \
#     --pr-url https://github.com/org/repo/pull/42 \
#     --published-external-id comment-960 [--pr-review-external-id review-431]
#
# Flags:
#   --ticket <id>    Work item id, e.g. AIDLC-123. Optional — inferred
#                     from the current branch/worktree the same way
#                     scripts/workspace/validate-worktree.sh does.
#   --run-id <id>    The reviewer's current run id (e.g. run-005, from
#                     `workflow-run.sh start`). Required —
#                     every message is linked to the run that produced it.
#   --verdict <v>    APPROVED or CHANGES_REQUIRED. Required.
#   --summary <text> Short review summary. Required.
#   --pr-url <url>   URL of the reviewed PR. Optional but recommended.
#   --config <file>  Path to ai-dlc-config.yaml (default: alongside this scripts tree —
#                     .ai-dlc/ai-dlc-config.yaml once installed).
#   --confirm        Record the REVIEW_FEEDBACK message now that the MCP
#                     call above actually succeeded (requires
#                     --published-external-id).
#   --published-external-id <id>  The task manager's comment id returned
#                     by the MCP call. Required with --confirm.
#   --pr-review-external-id <id>  The PR review id returned by
#                     publish-pr-review.sh, if posted. Optional.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
TM_SCRIPT="$REPO_ROOT/scripts/work-items/tm.sh"
source "$REPO_ROOT/scripts/lib/config.sh"
WORKFLOW_MESSAGE_SCRIPT="$REPO_ROOT/scripts/workflow/workflow-message.sh"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,52p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

ticket=""
run_id=""
verdict=""
summary=""
pr_url=""
config_file=""
confirm=0
published_external_id=""
pr_review_external_id=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --run-id) run_id="${2:-}"; shift 2 ;;
    --verdict) verdict="${2:-}"; shift 2 ;;
    --summary) summary="${2:-}"; shift 2 ;;
    --pr-url) pr_url="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --confirm) confirm=1; shift ;;
    --published-external-id) published_external_id="${2:-}"; shift 2 ;;
    --pr-review-external-id) pr_review_external_id="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

case "$verdict" in
  APPROVED|CHANGES_REQUIRED) ;;
  "") die "Missing required --verdict <APPROVED|CHANGES_REQUIRED>." ;;
  *) die "Invalid --verdict '$verdict'. Must be exactly APPROVED or CHANGES_REQUIRED." ;;
esac
[[ -z "$summary" ]] && die "Missing required --summary <text>."
[[ -z "$run_id" ]] && die "Missing required --run-id <id>."

[[ -n "$config_file" ]] && export AI_DLC_CONFIG_JSON="$config_file"
config_path="$(ai_dlc_config_json)"

if [[ -z "$ticket" ]]; then
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    worktree_abs="$(git rev-parse --show-toplevel)"
    branch_prefix="$(cfg_branch_prefix)"
    current_branch="$(git branch --show-current 2>/dev/null || true)"
    if [[ -n "$current_branch" && "$current_branch" == "$branch_prefix"* ]]; then
      ticket="${current_branch#"$branch_prefix"}"
    else
      ticket="$(basename "$worktree_abs")"
    fi
  fi
fi
if ! [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  die "\"$ticket\" doesn't look like a work item id (expected e.g. AIDLC-123). Pass --ticket explicitly."
fi

provider_type="$(cfg_task_manager_type)"

# --- Confirm mode: the MCP call succeeded; record the message now ------

if [[ "$confirm" -eq 1 ]]; then
  [[ -z "$published_external_id" ]] && die "Missing required --published-external-id <id> (the task manager's comment id returned by mcp_call_tool)."

  [[ -x "$WORKFLOW_MESSAGE_SCRIPT" ]] || die "Missing $WORKFLOW_MESSAGE_SCRIPT."
  args=(record --ticket "$ticket" --role reviewer --run-id "$run_id" \
    --type REVIEW_FEEDBACK --verdict "$verdict" --message "$summary" \
    --published-provider "$provider_type" --published-external-id "$published_external_id")
  [[ -n "$pr_url" ]] && args+=(--pr-url "$pr_url")
  [[ -n "$pr_review_external_id" ]] && args+=(--pr-review-external-id "$pr_review_external_id")

  "$WORKFLOW_MESSAGE_SCRIPT" "${args[@]}" >/dev/null \
    || die "Failed to record the REVIEW_FEEDBACK message for $ticket."

  log "Recorded a REVIEW_FEEDBACK message ($verdict) for $ticket."
  exit 0
fi

# --- Prepare mode: render the provider's payload; persist nothing yet --

[[ -z "$provider_type" ]] && die "providers.taskManager.type is not set in $(ai_dlc_config_yaml). Run the ai-dlc-setup skill (recon stage) first."

[[ -x "$TM_SCRIPT" ]] || die "Missing $TM_SCRIPT."

args=(--ticket "$ticket" --verdict "$verdict" --summary "$summary")
[[ -n "$pr_url" ]] && args+=(--pr-url "$pr_url")

payload="$("$TM_SCRIPT" publish-review-summary "${args[@]}")" || die "Failed to build the $provider_type publish-review-summary payload."

log "Call mcp_call_tool with the payload below to post the review summary on $ticket."
printf '%s\n' "$payload"
