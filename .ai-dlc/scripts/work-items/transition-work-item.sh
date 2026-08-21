#!/usr/bin/env bash
#
# Transitions a work item's workflow status, through whichever task
# manager this project is configured for (providers.taskManager.type in
# ai-dlc-config.yaml). Mirrors publish-progress-report.sh's provider
# dispatch pattern, including its two-step prepare/--confirm shape:
# .ai-dlc/workflow/<TICKET>/state.json's ticket.status is only ever
# updated (via scripts/workspace/orchestration-state.sh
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
#      in ai-dlc-config.yaml (read dynamically) — the same states
#      scripts/workspace/orchestration-state.sh manages.
#   2. It's resolved to a literal task-manager status name via
#      `providers.taskManager.workflow.statusByLifecycle` in the same
#      file (also read dynamically). If that lifecycle state maps to the
#      literal string `INHERIT` (currently only BLOCKED), this is a
#      deliberate no-op: BLOCKED always resumes back to the state it was
#      blocked from, so the ticket's visible status shouldn't change.
# Both lists live solely in ai-dlc-config.yaml; if either is missing or
# incomplete, this script fails loudly rather than guessing.
#
# Like the other scripts/work-items/ scripts, this has no MCP/OAuth
# session of its own — for providers whose only integration is via MCP
# (currently jira), it delegates to that provider's renderer script to
# build the exact MCP tool call, and the caller must actually execute it
# via `mcp_call_tool`.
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
#   --config <file>          Path to ai-dlc-config.yaml (default: alongside this scripts tree — .ai-dlc/ai-dlc-config.yaml once installed).
#   --confirm                Record the resolved status into
#                              .ai-dlc/workflow/<TICKET>/state.json now
#                              that the MCP call above actually succeeded,
#                              instead of preparing a new payload. No-op
#                              (nothing to confirm) when the lifecycle
#                              state maps to INHERIT.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ORCHESTRATION_STATE_SCRIPT="$REPO_ROOT/scripts/workspace/orchestration-state.sh"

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

[[ -z "$lifecycle_state" ]] && die "Missing required --lifecycle-state <STATE> (see lifecycle.states in ai-dlc-config.yaml)."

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
read_lifecycle_states() {
  # Prints every key under `lifecycle.states` in ai-dlc-config.yaml, one
  # per line. This is the sole source of truth for which ai-dlc lifecycle
  # states exist — never hardcode that list here.
  local file="$1"
  [[ -f "$file" ]] || return 0
  awk '
    /^lifecycle:[[:space:]]*$/ { in_lifecycle=1; next }
    in_lifecycle && /^[[:space:]]*states:[[:space:]]*$/ { in_states=1; next }
    in_states {
      if ($0 ~ /^[[:space:]]+[A-Za-z0-9_]+:/) {
        line=$0
        sub(/^[[:space:]]*/, "", line)
        sub(/:.*$/, "", line)
        print line
        next
      }
      if ($0 ~ /^[^[:space:]]/) { exit }
    }
  ' "$file"
}
read_status_by_lifecycle() {
  # Resolves a single ai-dlc lifecycle state to its literal task-manager
  # status name (or the literal string INHERIT) via
  # providers.taskManager.workflow.statusByLifecycle in ai-dlc-config.yaml.
  # Never hardcode this mapping — always resolve it from the config file.
  local file="$1" state="$2"
  [[ -f "$file" ]] || return 0
  awk -v want="$state" '
    /^providers:[[:space:]]*$/ { p=1; next }
    p && /^[[:space:]]*taskManager:[[:space:]]*$/ { tm=1; next }
    tm && /^[[:space:]]*workflow:[[:space:]]*$/ { wf=1; next }
    wf && /^[[:space:]]*statusByLifecycle:[[:space:]]*$/ { sbl=1; next }
    sbl {
      if ($0 ~ /^[[:space:]]{8,}[A-Za-z0-9_]+:/) {
        if ($0 ~ "^[[:space:]]*" want ":") {
          line=$0
          sub("^[[:space:]]*" want ":[[:space:]]*", "", line)
          print line
          exit
        }
        next
      }
      if ($0 ~ /^[[:space:]]{0,7}[A-Za-z]/) { exit }
    }
  ' "$file" | trim_yaml_value
}

if [[ -z "$ticket" ]]; then
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    worktree_abs="$(git rev-parse --show-toplevel)"
    branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
    branch_prefix="${branch_prefix:-ai/}"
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

mapfile -t known_lifecycle_states < <(read_lifecycle_states "$config_path")
[[ "${#known_lifecycle_states[@]}" -gt 0 ]] || die "No lifecycle.states configured in $config_path."
lifecycle_state_known=0
for s in "${known_lifecycle_states[@]}"; do
  [[ "$s" == "$lifecycle_state" ]] && lifecycle_state_known=1
done
[[ "$lifecycle_state_known" -eq 1 ]] || die "\"$lifecycle_state\" is not one of lifecycle.states in $config_path (${known_lifecycle_states[*]})."

mapped_status="$(read_status_by_lifecycle "$config_path" "$lifecycle_state")"
[[ -n "$mapped_status" ]] || die "providers.taskManager.workflow.statusByLifecycle has no entry for '$lifecycle_state' in $config_path. Run the ai-dlc-setup skill (orientation stage) to (re)populate it."

if [[ "$mapped_status" == "INHERIT" ]]; then
  log "$lifecycle_state maps to INHERIT in providers.taskManager.workflow.statusByLifecycle — no task-manager status change for $ticket."
  exit 0
fi

# --- Confirm mode: the MCP call succeeded; record the status now -------

if [[ "$confirm" -eq 1 ]]; then
  [[ -x "$ORCHESTRATION_STATE_SCRIPT" ]] || die "Missing $ORCHESTRATION_STATE_SCRIPT."
  "$ORCHESTRATION_STATE_SCRIPT" set-ticket-status --ticket "$ticket" --status "$mapped_status" >/dev/null \
    || die "Failed to record ticket.status into .ai-dlc/workflow/$ticket/state.json."
  log "Recorded $ticket's ticket.status as '$mapped_status' (lifecycle state: $lifecycle_state)."
  exit 0
fi

provider_type="$(read_task_manager_type "$config_path" || true)"
[[ -z "$provider_type" ]] && die "providers.taskManager.type is not set in $config_path. Run the ai-dlc-setup skill (recon stage) first."

case "$provider_type" in
  jira)
    provider_script="$REPO_ROOT/scripts/task-manager/jira/transition-work-item.sh"
    ;;
  *)
    die "No transition-work-item renderer for taskManager type '$provider_type'. Add scripts/task-manager/$provider_type/transition-work-item.sh (see scripts/task-manager/jira/transition-work-item.sh for the pattern)."
    ;;
esac

[[ -x "$provider_script" ]] || die "Provider script not found or not executable: $provider_script"

payload="$("$provider_script" --ticket "$ticket" --status "$mapped_status" --config "$config_path")" \
  || die "Failed to build the $provider_type transition-work-item payload."

log "Call mcp_call_tool with the payload below to transition $ticket to $mapped_status (lifecycle state: $lifecycle_state)."
log "Once it succeeds, re-run: $(basename "${BASH_SOURCE[0]}") --confirm --ticket $ticket --lifecycle-state $lifecycle_state"
printf '%s\n' "$payload"
