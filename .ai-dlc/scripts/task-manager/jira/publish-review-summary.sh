#!/usr/bin/env bash
#
# Builds the exact MCP tool call payload to post a code-review summary
# (verdict + short summary + PR link) as an ADF panel comment on a Jira
# issue.
#
# Like scripts/task-manager/jira/create-work-item.sh and
# publish-progress.sh, this script does NOT talk to Jira itself — it has
# no MCP/OAuth session. It only renders the comment body (as ADF, since
# the header uses a `panel` node with no Markdown equivalent — see
# jira-work-item-authoring's "Jira description formatting (ADF)" section)
# and assembles the tool arguments. The caller (an agent, via
# scripts/work-items/publish-review-summary.sh) takes the printed JSON
# and calls `mcp_call_tool`.
#
# The comment always has the same shape, verified against real posted
# comments on this project's Jira board:
#   - A panel containing one paragraph: "**Reviewer** | <VERDICT>",
#     panelType "warning" for CHANGES_REQUIRED, "info" for APPROVED.
#   - A separate paragraph after the panel with the plain summary text.
#
# Intentionally does NOT build a transition call — posting this comment
# never moves the ticket's workflow status. The reviewer role must never
# transition tickets; see agents/reviewer.md. Deciding and applying the
# next status (Done / In Progress) based on the verdict is the
# Orchestrator's job, via scripts/task-manager/jira/transition-work-item.sh.
#
# Requires: bash, jq (>= 1.6).
#
# Usage:
#   scripts/task-manager/jira/publish-review-summary.sh --ticket AIDLC-123 \
#     --verdict APPROVED --summary "Looks good, minor nits only." \
#     --pr-url https://github.com/org/repo/pull/42
#
# Flags:
#   --ticket <id>    Jira issue key, e.g. AIDLC-123. Required.
#   --verdict <v>    APPROVED or CHANGES_REQUIRED. Required.
#   --summary <text> Short review summary. Required.
#   --pr-url <url>   URL of the reviewed PR. Optional but recommended.
#   --config <file>  Path to ai-dlc-config.yaml to source cloudId from
#                     (default: alongside this scripts tree —
#                     .ai-dlc/ai-dlc-config.yaml once installed).
#   --out <file>     Write the resulting payload JSON to a file instead
#                     of stdout.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=../../lib/config.sh
source "$REPO_ROOT/scripts/lib/config.sh"

usage() {
  sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if ! command -v jq >/dev/null 2>&1; then
  echo "This script requires jq (https://jqlang.github.io/jq/). Please install it and retry." >&2
  exit 1
fi

ticket=""
verdict=""
summary=""
pr_url=""
config_file=""
out_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --verdict) verdict="${2:-}"; shift 2 ;;
    --summary) summary="${2:-}"; shift 2 ;;
    --pr-url) pr_url="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --out) out_file="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -z "$ticket" ]] && { echo "Missing required --ticket <issue-key>." >&2; exit 1; }
[[ -z "$summary" ]] && { echo "Missing required --summary <text>." >&2; exit 1; }

case "$verdict" in
  APPROVED|CHANGES_REQUIRED) ;;
  "") echo "Missing required --verdict <APPROVED|CHANGES_REQUIRED>." >&2; exit 1 ;;
  *) echo "Invalid --verdict '$verdict'. Must be exactly APPROVED or CHANGES_REQUIRED." >&2; exit 1 ;;
esac

if ! [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  echo "\"$ticket\" doesn't look like a Jira issue key (expected e.g. AIDLC-123)." >&2
  exit 1
fi

config_path="${config_file:-$(ai_dlc_config_yaml)}"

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

cloud_id="$(read_cloud_id "$config_path" || true)"

case "$verdict" in
  APPROVED) panel_type="info" ;;
  CHANGES_REQUIRED) panel_type="warning" ;;
esac

comment_adf="$(jq -n \
  --arg verdict "$verdict" \
  --arg summary "$summary" \
  --arg panelType "$panel_type" \
  '{
    type: "doc",
    version: 1,
    content: [
      {
        type: "panel",
        attrs: { panelType: $panelType },
        content: [
          {
            type: "paragraph",
            content: [
              { type: "text", text: "Reviewer", marks: [{ type: "strong" }] },
              { type: "text", text: (" | " + $verdict) }
            ]
          }
        ]
      },
      {
        type: "paragraph",
        content: [ { type: "text", text: $summary } ]
      }
    ]
  }'
)"

payload="$(jq -n \
  --arg cloudId "$cloud_id" \
  --arg issueKey "$ticket" \
  --arg verdict "$verdict" \
  --argjson bodyDoc "$comment_adf" \
  '{
    tool: "addCommentToJiraIssue",
    arguments: ({
      issueIdOrKey: $issueKey,
      commentBody: ($bodyDoc | tostring),
      contentFormat: "adf"
    } + (if ($cloudId | length) > 0 then {cloudId: $cloudId} else {} end)),
    meta: { ticket: $issueKey, verdict: $verdict }
  }'
)"

if [[ -n "$out_file" ]]; then
  printf '%s\n' "$payload" >"$out_file"
  echo "Wrote payload to $out_file" >&2
else
  printf '%s\n' "$payload"
fi
