#!/usr/bin/env bash
#
# Builds the exact MCP tool call payload to transition a Jira issue to a
# new workflow status.
#
# Like the other scripts in scripts/task-manager/jira/, this script does
# NOT talk to Jira itself — it has no MCP/OAuth session. It only resolves
# the target status name and assembles the tool arguments. The caller (an
# agent, via scripts/work-items/transition-work-item.sh) takes the printed
# JSON and calls `mcp_call_tool`.
#
# This script never hardcodes which statuses are valid — `--status` must
# be one of the literal names listed in providers.taskManager.workflow.statuses
# in ai-dlc-config.yaml, read dynamically at runtime. If that list changes
# (e.g. a re-run of ai-dlc-setup's orientation stage), this script picks it up
# without needing a code change. scripts/work-items/transition-work-item.sh
# is the one that resolves an ai-dlc lifecycle state to one of these
# literal names (via providers.taskManager.workflow.statusByLifecycle) —
# by the time this script runs, `--status` is already a literal status
# name, not a lifecycle state.
#
# Requires: bash, jq (>= 1.6).
#
# Usage:
#   scripts/task-manager/jira/transition-work-item.sh --ticket AIDLC-123 --status "Done"
#
# Flags:
#   --ticket <id>    Jira issue key, e.g. AIDLC-123. Required.
#   --status <s>     Literal target status name — must exactly match one
#                     of the entries in providers.taskManager.workflow.statuses
#                     in ai-dlc-config.yaml (e.g. "To Do", "In Progress",
#                     "Done"). Required.
#   --config <file>  Path to ai-dlc-config.yaml to source cloudId/statuses
#                     from (default: alongside this scripts tree —
#                     .ai-dlc/ai-dlc-config.yaml once installed).
#   --out <file>     Write the resulting payload JSON to a file instead
#                     of stdout.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

usage() {
  sed -n '2,37p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if ! command -v jq >/dev/null 2>&1; then
  echo "This script requires jq (https://jqlang.github.io/jq/). Please install it and retry." >&2
  exit 1
fi

ticket=""
status_token=""
config_file=""
out_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --status) status_token="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --out) out_file="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -z "$ticket" ]] && { echo "Missing required --ticket <issue-key>." >&2; exit 1; }
[[ -z "$status_token" ]] && { echo "Missing required --status <literal status name>." >&2; exit 1; }

if ! [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  echo "\"$ticket\" doesn't look like a Jira issue key (expected e.g. AIDLC-123)." >&2
  exit 1
fi

config_path="${config_file:-$REPO_ROOT/ai-dlc-config.yaml}"

trim_yaml_value() {
  sed -E "s/^[[:space:]]*//; s/[[:space:]]*(#.*)?\$//; s/^[\"']//; s/[\"']\$//"
}

read_cloud_id() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  grep -m1 -E '^[[:space:]]*cloudId:[[:space:]]*' "$file" \
    | sed -E 's/^[[:space:]]*cloudId:[[:space:]]*//' \
    | trim_yaml_value
}

read_workflow_statuses() {
  # Reads providers.taskManager.workflow.statuses, in either the inline
  # flow-list form (`statuses: [To Do, In Progress, Done]`) or the
  # multi-line block-list form (`statuses:` followed by `  - To Do` etc.),
  # and prints one trimmed status name per line either way.
  local file="$1"
  [[ -f "$file" ]] || return 0
  awk '
    /^[[:space:]]*statuses:[[:space:]]*\[/ {
      line = $0
      sub(/^[[:space:]]*statuses:[[:space:]]*\[/, "", line)
      sub(/\][[:space:]]*(#.*)?$/, "", line)
      n = split(line, items, ",")
      for (i = 1; i <= n; i++) print items[i]
      exit
    }
    /^[[:space:]]*statuses:[[:space:]]*$/ { in_list = 1; next }
    in_list {
      if ($0 ~ /^[[:space:]]*-[[:space:]]*/) {
        line = $0
        sub(/^[[:space:]]*-[[:space:]]*/, "", line)
        print line
        next
      }
      if ($0 ~ /^[[:space:]]*#/ || $0 ~ /^[[:space:]]*$/) { next }
      exit
    }
  ' "$file" | trim_yaml_value
}

cloud_id="$(read_cloud_id "$config_path" || true)"
mapfile -t configured_statuses < <(read_workflow_statuses "$config_path")

target_status=""
for s in "${configured_statuses[@]}"; do
  if [[ "$s" == "$status_token" ]]; then
    target_status="$s"
    break
  fi
done

if [[ -z "$target_status" ]]; then
  echo "Status '$status_token' does not match any of providers.taskManager.workflow.statuses in $config_path (${configured_statuses[*]:-none configured}). Run the ai-dlc-setup skill (orientation stage) to (re)populate that list." >&2
  exit 1
fi

payload="$(jq -n \
  --arg cloudId "$cloud_id" \
  --arg issueKey "$ticket" \
  --arg status "$target_status" \
  '{
    tool: "transitionJiraIssue",
    arguments: ({
      issueIdOrKey: $issueKey,
      status: $status
    } + (if ($cloudId | length) > 0 then {cloudId: $cloudId} else {} end)),
    meta: { ticket: $issueKey, status: $status }
  }'
)"

if [[ -n "$out_file" ]]; then
  printf '%s\n' "$payload" >"$out_file"
  echo "Wrote payload to $out_file" >&2
else
  printf '%s\n' "$payload"
fi
