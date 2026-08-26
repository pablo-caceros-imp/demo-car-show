#!/usr/bin/env bash
#
# Transitions a work item's workflow status, through whichever task
# manager this project is configured for (providers.taskManager.type in
# ai-dlc-config.yaml). Mirrors publish-progress-report.sh's provider
# dispatch pattern, including its two-step prepare/--confirm shape:
# .ai-dlc/workflow/<TICKET>/state.json's ticket.status is only ever
# updated (via scripts/workflow/
# set-ticket-status) once the external transition has actually
# succeeded — Jira/the task manager remains the authoritative record;
# this is just the local mirror of it (see agents/orchestrator.md).
#
# This is an Orchestrator-only action, driven by the ai-dlc lifecycle
# state the Orchestrator is transitioning the ticket to — the reviewer
# must never call this script; see agents/reviewer.md and
# agents/orchestrator.md.
#
# This script never hardcodes lifecycle states or task-manager statuses:
#   1. `--lifecycle-state` must be one of the keys under `lifecycle.states`
#      in ai-dlc-config.json (read dynamically) — the same states
#      scripts/workflow/ manages.
#   2. It's resolved to a literal task-manager status name via
#      `taskManager.statusByLifecycle` in the same file. If that lifecycle
#      state maps to the literal string `INHERIT` (currently only
#      BLOCKED), this is a deliberate no-op: BLOCKED always resumes back
#      to the state it was blocked from, so the ticket's visible status
#      shouldn't change.
# Both lists live solely in ai-dlc-config.json; if either is missing or
# incomplete, this script fails loudly rather than guessing.
#
# Like the other scripts/work-items/ scripts, this has no MCP/OAuth
# session of its own — it dispatches through scripts/work-items/tm.sh to
# the configured provider's renderer, which builds the exact MCP tool
# call for the caller to execute via `mcp_call_tool`.
#
# Usage:
#   scripts/work-items/transition-work-item.sh --ticket AIDLC-123 --lifecycle-state COMPLETED
#   # ... agent calls mcp_call_tool with the printed payload ...
#   scripts/work-items/transition-work-item.sh --confirm --ticket AIDLC-123 --lifecycle-state COMPLETED
#
# Flags:
#   --ticket <id>            Work item id, e.g. AIDLC-123. Optional —
#                              inferred from the current branch/worktree
#                              the same way scripts/workspace/validate-worktree.sh
#                              does.
#   --lifecycle-state <s>    An ai-dlc lifecycle state (e.g. IMPLEMENTING,
#                              COMPLETED) — must be a key under
#                              `lifecycle.states` in ai-dlc-config.yaml.
#                              Required.
#   --config <file>          Path to ai-dlc-config.json (default: alongside
#                              this scripts tree — .ai-dlc/ai-dlc-config.json
#                              once installed).
#   --confirm                Record the resolved status into
#                              .ai-dlc/workflow/<TICKET>/state.json now
#                              that the MCP call above actually succeeded,
#                              instead of preparing a new payload. No-op
#                              (nothing to confirm) when the lifecycle
#                              state maps to INHERIT.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
WORKFLOW_FACT_SCRIPT="$REPO_ROOT/scripts/workflow/workflow-fact.sh"
TM_SCRIPT="$REPO_ROOT/scripts/work-items/tm.sh"
source "$REPO_ROOT/scripts/lib/config.sh"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,57p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

ticket=""
lifecycle_state=""
config_file=""
confirm=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --lifecycle-state) lifecycle_state="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --confirm) confirm=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -z "$lifecycle_state" ]] && die "Missing required --lifecycle-state <STATE> (see lifecycle.states in ai-dlc-config.json)."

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

mapfile -t known_lifecycle_states < <(cfg_lifecycle_states)
[[ "${#known_lifecycle_states[@]}" -gt 0 ]] || die "No lifecycle.states configured in $config_path."
cfg_lifecycle_state_known "$lifecycle_state" \
  || die "\"$lifecycle_state\" is not one of lifecycle.states in $config_path (${known_lifecycle_states[*]})."

mapped_status="$(cfg_status_for_lifecycle "$lifecycle_state")"
[[ -n "$mapped_status" ]] || die "taskManager.statusByLifecycle has no entry for '$lifecycle_state' in $config_path. Run the ai-dlc-setup skill (orientation stage) to (re)populate it."

if [[ "$mapped_status" == "INHERIT" ]]; then
  log "$lifecycle_state maps to INHERIT in taskManager.statusByLifecycle — no task-manager status change for $ticket."
  exit 0
fi

# --- Confirm mode: the MCP call succeeded; record the status now -------

if [[ "$confirm" -eq 1 ]]; then
  [[ -x "$WORKFLOW_FACT_SCRIPT" ]] || die "Missing $WORKFLOW_FACT_SCRIPT."
  "$WORKFLOW_FACT_SCRIPT" ticket-status --ticket "$ticket" --status "$mapped_status" >/dev/null \
    || die "Failed to record ticket.status into .ai-dlc/workflow/$ticket/state.json."
  log "Recorded $ticket's ticket.status as '$mapped_status' (lifecycle state: $lifecycle_state)."
  exit 0
fi

provider_type="$(cfg_task_manager_type)"
[[ -n "$provider_type" ]] || die "providers.taskManager.type is not set in $(ai_dlc_config_yaml). Run the ai-dlc-setup skill (recon stage) first."

[[ -x "$TM_SCRIPT" ]] || die "Missing $TM_SCRIPT."
payload="$("$TM_SCRIPT" transition-work-item --ticket "$ticket" --status "$mapped_status")" \
  || die "Failed to build the $provider_type transition-work-item payload."

log "Call mcp_call_tool with the payload below to transition $ticket to $mapped_status (lifecycle state: $lifecycle_state)."
log "Once it succeeds, re-run: $(basename "${BASH_SOURCE[0]}") --confirm --ticket $ticket --lifecycle-state $lifecycle_state"
printf '%s\n' "$payload"
