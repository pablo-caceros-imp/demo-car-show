#!/usr/bin/env bash
#
# Builds the exact `createJiraIssue` MCP tool call payload for a work item
# (epic/story/task), from a structured JSON input following the standard
# template (see the WorkItemSections shape documented below).
#
# This script does NOT talk to Jira itself — it has no MCP/OAuth session.
# It only renders the Markdown description and assembles the tool
# arguments. The caller (an agent following the `jira-work-item-authoring`
# skill) takes the printed JSON and calls `mcp_call_tool`.
#
# Requires: bash, jq (>= 1.6).
#
# Usage:
#   scripts/task-manager/jira/create-work-item.sh --input item.json
#   scripts/task-manager/jira/create-work-item.sh < item.json
#   echo '{...}' | scripts/task-manager/jira/create-work-item.sh
#
# Flags:
#   --input <file>   Path to a JSON file matching the WorkItemInput shape.
#                     If omitted, reads JSON from stdin.
#   --config <file>  Path to ai-dlc-config.yaml to source default
#                     cloudId/projectKey from (default: alongside this
#                     scripts tree — .ai-dlc/ai-dlc-config.yaml once
#                     installed).
#   --out <file>     Write the resulting payload JSON to a file instead
#                     of stdout.
#
# Input JSON shape (WorkItemInput):
#   {
#     "level": "epic" | "story" | "task",
#     "title": "...",
#     "sections": {
#       "goal": "...",              (required)
#       "context": "...",           (required)
#       "requirements": ["..."],    (required, non-empty)
#       "scopeIn": ["..."],
#       "scopeOut": ["..."],
#       "constraints": ["..."],
#       "acceptanceCriteria": ["..."], (required, non-empty)
#       "testNotes": ["..."],
#       "dependsOn": ["KAN-12"]     (Jira issue keys; required format for "task" level)
#     },
#     "projectKey": "KAN",          (falls back to ai-dlc-config.yaml)
#     "issueTypeName": "...",       (defaults to Epic/Story/Task per level)
#     "parentKey": "...",
#     "labels": ["..."],
#     "priority": "High",
#     "assigneeAccountId": "...",
#     "additionalFields": { ... }
#   }

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=../../lib/config.sh
source "$REPO_ROOT/scripts/lib/config.sh"

usage() {
  sed -n '2,42p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if ! command -v jq >/dev/null 2>&1; then
  echo "This script requires jq (https://jqlang.github.io/jq/). Please install it and retry." >&2
  exit 1
fi

input_file=""
config_file=""
out_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input)
      input_file="${2:-}"
      shift 2
      ;;
    --config)
      config_file="${2:-}"
      shift 2
      ;;
    --out)
      out_file="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -n "$input_file" ]]; then
  raw="$(cat -- "$input_file")"
else
  raw="$(cat)"
fi

if [[ -z "${raw//[[:space:]]/}" ]]; then
  echo "No input provided. Pass --input <file> or pipe JSON via stdin." >&2
  exit 1
fi

if ! jq_parse_error="$(printf '%s' "$raw" | jq empty 2>&1 1>/dev/null)"; then
  echo "Invalid JSON input: ${jq_parse_error}" >&2
  exit 1
fi

config_path="${config_file:-$(ai_dlc_config_yaml)}"

# Minimal, targeted extraction of providers.taskManager.cloudId and
# providers.taskManager.project.key from ai-dlc-config.yaml, without
# pulling in a YAML dependency. Only used to supply defaults; explicit
# input fields always win.
trim_yaml_value() {
  # Strips surrounding quotes and a trailing "# comment", then trims
  # leading/trailing whitespace.
  sed -E "s/^[[:space:]]*//; s/[[:space:]]*(#.*)?\$//; s/^[\"']//; s/[\"']\$//"
}

read_cloud_id() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  grep -m1 -E '^[[:space:]]*cloudId:[[:space:]]*' "$file" \
    | sed -E 's/^[[:space:]]*cloudId:[[:space:]]*//' \
    | trim_yaml_value
}

read_project_key() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  awk '
    /^[[:space:]]*project:[[:space:]]*$/ { found=1; next }
    found {
      if ($0 ~ /^[[:space:]]*key:[[:space:]]*/) {
        line = $0
        sub(/^[[:space:]]*key:[[:space:]]*/, "", line)
        print line
        exit
      }
      found = 0
    }
  ' "$file" | trim_yaml_value
}

default_cloud_id="$(read_cloud_id "$config_path" || true)"
default_project_key="$(read_project_key "$config_path" || true)"

defaults_json="$(jq -n \
  --arg cloudId "$default_cloud_id" \
  --arg projectKey "$default_project_key" \
  '{
    cloudId: (if ($cloudId | length) > 0 then $cloudId else null end),
    projectKey: (if ($projectKey | length) > 0 then $projectKey else null end)
  }')"

# The jq program below mirrors the validation + Markdown rendering rules
# from the standard work-item template (Goal, Context, Requirements,
# Scope & Constraints, Acceptance criteria, Test notes, Depends on).
JQ_PROGRAM='
def trim: gsub("^\\s+|\\s+$"; "");

def req_str(f; $field):
  if (f == null) or ((f | type) != "string") then
    error("\"" + $field + "\" is required and must be a non-empty string")
  else
    (f | trim) as $t
    | if ($t == "") then error("\"" + $field + "\" is required and must be a non-empty string") else $t end
  end;

def req_arr(f; $field):
  if (f == null) or ((f | type) != "array") or ((f | length) == 0) then
    error("\"" + $field + "\" is required and must be a non-empty array")
  else
    [ f | to_entries[] | req_str(.value; $field + "[" + (.key | tostring) + "]") ]
  end;

def opt_arr(f; $field):
  if f == null then null
  elif (f | type) != "array" then error("\"" + $field + "\" must be an array when provided")
  else [ f | to_entries[] | req_str(.value; $field + "[" + (.key | tostring) + "]") ]
  end;

def bullet_list(items):
  if (items == null) or ((items | length) == 0) then null
  else ([items[] | "- " + .] | join("\n"))
  end;

def numbered_list(items):
  if (items == null) or ((items | length) == 0) then null
  else ([items | to_entries[] | ((.key + 1) | tostring) + ". " + .value] | join("\n"))
  end;

def section(heading; body):
  if body == null then "" else "## " + heading + "\n" + body + "\n" end;

def scope_and_constraints($sections):
  ([
    (if (($sections.scopeIn // []) | length) > 0 then "**In scope**\n" + bullet_list($sections.scopeIn) else empty end),
    (if (($sections.scopeOut // []) | length) > 0 then "**Out of scope**\n" + bullet_list($sections.scopeOut) else empty end),
    (if (($sections.constraints // []) | length) > 0 then "**Constraints**\n" + bullet_list($sections.constraints) else empty end)
  ]) as $parts
  | if ($parts | length) == 0 then null else ($parts | join("\n\n")) end;

def render_description($sections):
  [
    section("Goal"; $sections.goal),
    section("Context"; $sections.context),
    section("Requirements"; bullet_list($sections.requirements)),
    section("Scope & Constraints"; scope_and_constraints($sections)),
    section("Acceptance criteria"; numbered_list($sections.acceptanceCriteria)),
    section("Test notes"; bullet_list($sections.testNotes)),
    section("Depends on"; (bullet_list($sections.dependsOn) // (if ($sections.dependsOn == null) then null else "None" end)))
  ] | map(select(. != "")) | join("\n");

{epic: "Epic", story: "Story", task: "Task"} as $default_issue_type
| . as $input
| $input.level as $level
| (if ($level != "epic" and $level != "story" and $level != "task") then
     error("\"level\" must be one of \"epic\" | \"story\" | \"task\", got: " + ($level | tostring))
   else $level end) as $level
| req_str($input.title; "title") as $title
| $input.sections as $rawSections
| (if ($rawSections == null) or (($rawSections | type) != "object") then error("\"sections\" is required") else $rawSections end) as $rawSections
| {
    goal: req_str($rawSections.goal; "sections.goal"),
    context: req_str($rawSections.context; "sections.context"),
    requirements: req_arr($rawSections.requirements; "sections.requirements"),
    scopeIn: opt_arr($rawSections.scopeIn; "sections.scopeIn"),
    scopeOut: opt_arr($rawSections.scopeOut; "sections.scopeOut"),
    constraints: opt_arr($rawSections.constraints; "sections.constraints"),
    acceptanceCriteria: req_arr($rawSections.acceptanceCriteria; "sections.acceptanceCriteria"),
    testNotes: opt_arr($rawSections.testNotes; "sections.testNotes"),
    dependsOn: opt_arr($rawSections.dependsOn; "sections.dependsOn")
  } as $sections
| (if ($level == "task") and ($sections.dependsOn != null)
      and ([$sections.dependsOn[] | (test("^[A-Z][A-Z0-9]*-[0-9]+$") | not)] | any)
   then error("\"sections.dependsOn\" entries must be Jira issue keys (e.g. \"KAN-12\")")
   else . end)
| render_description($sections) as $description
| ($input.additionalFields // {}) as $baseAdditional
| ($baseAdditional
    + (if (($input.labels // []) | length) > 0 then {labels: $input.labels} else {} end)
    + (if ($input.priority != null) then {priority: {name: $input.priority}} else {} end)
  ) as $additionalFields
| ($input.projectKey // $defaults.projectKey) as $projectKey
| (if ($projectKey == null) then
     error("\"projectKey\" is required: pass it on the input, or set providers.taskManager.project.key in ai-dlc-config.yaml")
   else $projectKey end) as $projectKey
| (
    {
      cloudId: $defaults.cloudId,
      projectKey: $projectKey,
      issueTypeName: ($input.issueTypeName // $default_issue_type[$level]),
      summary: $title,
      description: $description,
      contentFormat: "markdown"
    }
    + (if ($input.parentKey != null) then {parent: $input.parentKey} else {} end)
    + (if ($input.assigneeAccountId != null) then {assignee_account_id: $input.assigneeAccountId} else {} end)
    + (if (($additionalFields | length) > 0) then {additional_fields: $additionalFields} else {} end)
  ) as $args
| {
    tool: "createJiraIssue",
    arguments: $args,
    meta: {
      level: $level,
      dependsOn: ($sections.dependsOn // [])
    }
  }
'

if ! payload="$(printf '%s' "$raw" | jq -e --argjson defaults "$defaults_json" "$JQ_PROGRAM" 2>&1)"; then
  # jq prints errors as "jq: error (at <stdin>:N): <message>"; surface just
  # the message when possible, else fall back to the raw jq output.
  message="$(printf '%s' "$payload" | sed -n 's/^jq: error[^:]*: //p' | tail -1)"
  echo "Failed to build work item payload: ${message:-$payload}" >&2
  exit 1
fi

if [[ -n "$out_file" ]]; then
  printf '%s\n' "$payload" >"$out_file"
  echo "Wrote payload to $out_file" >&2
else
  printf '%s\n' "$payload"
fi
