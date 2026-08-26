#!/usr/bin/env bash
#
# Stop hook adapter: completion gate for implementation agents. Kept
# intentionally small — it only checks that a PR exists for the ticket
# and that an IMPLEMENTATION_PROGRESS message for the current
# implementation cycle was actually published to the work item. (Clean
# working tree / pushed branch / tests-lint-build can be added here
# later without changing the overall lifecycle.)
#
# Only enforced for implementation roles (backend-developer,
# frontend-developer) — other roles are not gated by this hook.
#
# Stop/SubagentStop and PostToolUse are the events that use the shared
# top-level `{"decision":"block","reason":...}` JSON schema on BOTH
# Claude Code and Devin CLI (unlike PreToolUse, which differs between the
# two) — see Claude Code's hooks reference, "Decision control". So this
# adapter's output format works unmodified on both runtimes.
#
# Context (env vars):
#   AI_DLC_AGENT_ROLE  Required to activate the check, e.g.
#                      "backend-developer" / "frontend-developer".
#   AI_DLC_TICKET_ID   Work item id, e.g. "AIDLC-123". Optional — if
#                      unset, inferred from the current branch/worktree
#                      the same way scripts/workspace/validate-worktree.sh
#                      does.
#
# Completion signal:
#   Before trying to stop, the implementation agent must have:
#     1. Opened/found a PR for the ticket — scripts/source-control/github/
#        create-pr.sh records it into .ai-dlc/workflow/<TICKET>/state.json
#        (implementation.pr.url), via `workflow-fact.sh pr`.
#     2. Actually published the implementation report to the ticket —
#        scripts/work-items/publish-progress-report.sh --confirm records
#        an IMPLEMENTATION_PROGRESS message for the ticket's *current*
#        implementation cycle (.ai-dlc/workflow/<TICKET>/messages.jsonl,
#        via `workflow-message.sh record`).
#   This hook does not create the PR or publish the report itself — it
#   only reads .ai-dlc/workflow/<TICKET>/ (via workflow-show.sh / workflow-message.sh) to
#   verify the agent already did both, and tells it exactly what's still
#   missing otherwise. Never edits those files itself.
#
# Requires: bash, git, python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKFLOW_SHOW_SCRIPT="$SCRIPT_DIR/../workflow/workflow-show.sh"
WORKFLOW_MESSAGE_SCRIPT="$SCRIPT_DIR/../workflow/workflow-message.sh"

# Drain stdin (the hook payload) — nothing in it is needed for this check.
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

json_field() {
  # Reads a dotted-path string field (e.g. "implementation.pr.url") from
  # a JSON blob on stdin, via python3. Prints nothing if missing/absent.
  local path="$1"
  python3 -c '
import json, sys
path = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
val = data
for key in path.split("."):
    if not isinstance(val, dict):
        val = None
        break
    val = val.get(key)
if val is not None:
    sys.stdout.write(str(val))
' "$path"
}

# Dual-signal: stdout JSON for the shared decision schema, stderr text as
# the fallback reason if a runtime's schema validation rejects it.
emit_block() {
  local reason="$1"
  printf '%s\n' "$reason" >&2
  printf '{"decision":"block","reason":%s}\n' "$(json_escape "$reason")"
}

emit_allow_context() {
  local text="$1"
  printf '{"hookSpecificOutput":{"hookEventName":"Stop","additionalContext":%s}}\n' "$(json_escape "$text")"
}

role="${AI_DLC_AGENT_ROLE:-}"
case "$role" in
  backend-developer|frontend-developer) ;;
  *)
    # Not an implementation session — nothing to enforce.
    exit 0
    ;;
esac

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  # Nothing to validate against; don't block a non-git session over this.
  exit 0
fi

worktree_abs="$(git rev-parse --show-toplevel)"
# .ai-dlc/ only exists in the main checkout, not per-worktree — resolve
# the main repo root via git-common-dir, same convention as
# clean-worktree.sh/validate-worktree.sh, rather than this worktree's own
# top-level directory.
main_repo_root="$(git rev-parse --git-common-dir)"
main_repo_root="$(cd "$main_repo_root/.." && pwd)"

# --- Identify the current work item (same convention as
# scripts/workspace/validate-worktree.sh, kept minimal here) -----------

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
        line = $0
        sub("^[[:space:]]*" field ":[[:space:]]*", "", line)
        print line
        exit
      }
      if ($0 ~ /^[^[:space:]]/) { found = 0 }
    }
  ' "$file" | trim_yaml_value
}

if [[ -f "$main_repo_root/.ai-dlc/ai-dlc-config.yaml" ]]; then
  config_path="$main_repo_root/.ai-dlc/ai-dlc-config.yaml"
else
  config_path="$main_repo_root/ai-dlc-config.yaml"
fi
branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
branch_prefix="${branch_prefix:-ai/}"
current_branch="$(git branch --show-current 2>/dev/null || true)"

ticket_id="${AI_DLC_TICKET_ID:-}"
if [[ -z "$ticket_id" && -n "$current_branch" && "$current_branch" == "$branch_prefix"* ]]; then
  ticket_id="${current_branch#"$branch_prefix"}"
fi
[[ -z "$ticket_id" ]] && ticket_id="$(basename "$worktree_abs")"

command -v python3 >/dev/null 2>&1 || { emit_block "Cannot validate completion: python3 is not available."; exit 2; }
[[ -x "$WORKFLOW_SHOW_SCRIPT" ]] || { emit_block "Cannot validate completion: missing $WORKFLOW_SHOW_SCRIPT."; exit 2; }
[[ -x "$WORKFLOW_MESSAGE_SCRIPT" ]] || { emit_block "Cannot validate completion: missing $WORKFLOW_MESSAGE_SCRIPT."; exit 2; }

# --- Read the ticket's workflow state and latest progress message ------

missing=()

if ! state_json="$("$WORKFLOW_SHOW_SCRIPT" --ticket "$ticket_id" --json 2>&1)"; then
  emit_block "Cannot stop yet: no workflow state found for $ticket_id (.ai-dlc/workflow/$ticket_id/). The Orchestrator should have initialized it before spawning this session."
  exit 2
fi

pr_url="$(printf '%s' "$state_json" | json_field "implementation.pr.url")"
implementation_cycle="$(printf '%s' "$state_json" | json_field "lifecycle.cycle")"

[[ -z "$pr_url" ]] && missing+=("No PR recorded for $ticket_id — run scripts/source-control/github/create-pr.sh for branch '$current_branch'.")

latest_progress="$("$WORKFLOW_MESSAGE_SCRIPT" latest --ticket "$ticket_id" --type IMPLEMENTATION_PROGRESS --role "$role" 2>/dev/null || true)"
if [[ -z "$latest_progress" || "$latest_progress" == "null" ]]; then
  missing+=("No implementation progress report published yet — run scripts/work-items/publish-progress-report.sh, call mcp_call_tool, then re-run it with --confirm.")
else
  message_cycle="$(printf '%s' "$latest_progress" | json_field "cycle")"
  message_pr_url="$(printf '%s' "$latest_progress" | json_field "pr.url")"
  if [[ -n "$implementation_cycle" && "$message_cycle" != "$implementation_cycle" ]]; then
    missing+=("The latest published progress report is for implementation cycle $message_cycle, but the current cycle is $implementation_cycle — publish a fresh report for this cycle.")
  fi
  [[ -z "$message_pr_url" ]] && missing+=("The latest published progress report has no PR URL recorded.")
fi

if [[ "${#missing[@]}" -gt 0 ]]; then
  reason="Cannot stop yet — implementation completion is not fully validated for $ticket_id:"
  for m in "${missing[@]}"; do
    reason="$reason
- $m"
  done
  emit_block "$reason"
  exit 2
fi

emit_allow_context "Completion validated for $ticket_id: PR $pr_url, progress report published."
exit 0
