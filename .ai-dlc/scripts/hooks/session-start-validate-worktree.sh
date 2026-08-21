#!/usr/bin/env bash
#
# SessionStart hook adapter: bridges the CLI hook I/O contract (JSON on
# stdin; a JSON decision on stdout; exit 0 = continue, exit 2 = block) to
# scripts/workspace/validate-worktree.sh.
#
# Only enforced for implementation roles (backend-developer,
# frontend-developer) — planning/coordination roles (orchestrator,
# architect, researcher, reviewer) are expected to run from the main
# checkout and are not gated by this hook.
#
# Context (env vars), set by whatever starts the agent session for a
# ticket (e.g. the Orchestrator, when delegating to an implementation
# role):
#   AI_DLC_AGENT_ROLE      Required to activate the check, e.g.
#                          "backend-developer" / "frontend-developer".
#   AI_DLC_TICKET_ID       Work item id the session was assigned, e.g.
#                          "AIDLC-123". Optional — if set, it's cross-
#                          checked against the current branch/worktree
#                          (catches "assigned AIDLC-123 but sitting in
#                          AIDLC-999's worktree" mistakes).
#   AI_DLC_AGENT_ID        Agent identity, for the workspace-lock check.
#   AI_DLC_LIFECYCLE_STATE Ticket workflow status (e.g. "In Progress").
#   AI_DLC_WORKSPACE_STATUS Workspace lifecycle status (default: active).
#   AI_DLC_OPENSPEC_CHANGE OpenSpec change slug backing this ticket.
#
# Requires: bash, git, scripts/workspace/validate-worktree.sh. Uses jq if
# available for safe JSON construction, falls back to manual escaping.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VALIDATE_SCRIPT="$SCRIPT_DIR/../workspace/validate-worktree.sh"

# Drain stdin (the hook payload) — SessionStart's `source` field isn't
# needed for this check, but the pipe must be consumed.
cat >/dev/null || true

json_escape() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$1" | jq -Rs .
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json, sys; sys.stdout.write(json.dumps(sys.argv[1]))' "$1"
  else
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e ':a;N;$!ba;s/\n/\\n/g' | sed -e 's/^/"/' -e 's/$/"/'
  fi
}

emit_context() {
  local text="$1"
  printf '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":%s}}\n' "$(json_escape "$text")"
}

emit_block() {
  # NOTE (platform caveat): Devin CLI treats SessionStart like other
  # blockable events (exit 2 = block). Claude Code does NOT block
  # SessionStart on exit 2 — it only shows stderr to the user as a notice
  # and the session proceeds regardless (see Claude Code hooks reference,
  # "Exit code 2 behavior per event"). Printing to both stdout (Devin) and
  # stderr (Claude Code notice) is still the right universal signal; on
  # Claude Code this becomes an unmissable warning rather than a hard
  # block, which is the best this event can do there.
  local reason="$1"
  printf '%s\n' "$reason" >&2
  printf '{"decision":"block","reason":%s}\n' "$(json_escape "$reason")"
}

role="${AI_DLC_AGENT_ROLE:-}"

case "$role" in
  backend-developer|frontend-developer) ;;
  *)
    # Not an implementation session — nothing to enforce.
    exit 0
    ;;
esac

args=(--role "$role")
[[ -n "${AI_DLC_AGENT_ID:-}" ]] && args+=(--agent-id "$AI_DLC_AGENT_ID")
[[ -n "${AI_DLC_LIFECYCLE_STATE:-}" ]] && args+=(--lifecycle-state "$AI_DLC_LIFECYCLE_STATE")
[[ -n "${AI_DLC_WORKSPACE_STATUS:-}" ]] && args+=(--status "$AI_DLC_WORKSPACE_STATUS")
[[ -n "${AI_DLC_OPENSPEC_CHANGE:-}" ]] && args+=(--openspec-change "$AI_DLC_OPENSPEC_CHANGE")
args+=(--json)
[[ -n "${AI_DLC_TICKET_ID:-}" ]] && args=("$AI_DLC_TICKET_ID" "${args[@]}")

if ! command -v "$VALIDATE_SCRIPT" >/dev/null 2>&1 && [[ ! -x "$VALIDATE_SCRIPT" ]]; then
  emit_block "validate-worktree.sh not found or not executable at $VALIDATE_SCRIPT"
  exit 2
fi

if report="$("$VALIDATE_SCRIPT" "${args[@]}" 2>&1)"; then
  emit_context "Workspace validated for role '$role': $report"
  exit 0
else
  reason="$(printf '%s' "$report" | sed -n 's/^Error: //p' | tail -1)"
  emit_block "Workspace validation failed: ${reason:-$report}"
  exit 2
fi
