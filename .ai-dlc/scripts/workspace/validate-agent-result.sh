#!/usr/bin/env bash
#
# Deterministically validates a spawned agent's structured result against
# the shared result contract, before the Orchestrator trusts it for
# anything. No LLM calls, no "interpret the prose" fallback — malformed
# or unsupported results are rejected outright (see agents/orchestrator.md,
# "Structured results, not workflow control").
#
# Contract (shared shape, role-specific constraints below):
#   {
#     "result": "<TOKEN>",        Required. One of the tokens allowed for
#                                  --role (see table below).
#     "summary": "...",           Required, non-empty.
#     "blockingReason": "...",    Required, non-empty, iff result == BLOCKED.
#     "prUrl": "...",             Required, non-empty, iff role is a
#                                  developer role and result ==
#                                  IMPLEMENTATION_COMPLETE.
#     "issues": ["...", ...],     Required, non-empty array, iff role ==
#                                  reviewer and result == CHANGES_REQUIRED.
#     "changedFiles": ["...],     Optional; must be an array if present.
#     "comments": "...",          Optional free text (e.g. reviewer's
#                                  detailed PR comment, already published
#                                  separately — this is just carried for
#                                  the record).
#   }
#
# Allowed (role -> result) pairs:
#   researcher                        -> RESEARCH_COMPLETE | BLOCKED
#   architect                         -> PLANNING_COMPLETE | BLOCKED
#   backend-developer/frontend-developer -> IMPLEMENTATION_COMPLETE | BLOCKED
#   reviewer                          -> APPROVED | CHANGES_REQUIRED | BLOCKED
#   conflict-resolver                 -> CONFLICTS_RESOLVED | BLOCKED
#
# This script never returns the next lifecycle state — that mapping is
# scripts/workspace/orchestration-state.sh's `map-result` command. This
# script only says whether the result is well-formed for the role that
# produced it.
#
# Requires: bash, jq (>= 1.6).
#
# Usage:
#   scripts/workspace/validate-agent-result.sh --role reviewer --input result.json
#   echo '{...}' | scripts/workspace/validate-agent-result.sh --role reviewer
#
# Flags:
#   --role <role>   Required. The agent role that produced the result.
#   --input <file>  Path to the result JSON. If omitted, reads from stdin.

set -euo pipefail

usage() {
  sed -n '2,38p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

if ! command -v jq >/dev/null 2>&1; then
  echo "This script requires jq (https://jqlang.github.io/jq/). Please install it and retry." >&2
  exit 1
fi

role=""
input_file=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --role) role="${2:-}"; shift 2 ;;
    --input) input_file="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

[[ -z "$role" ]] && { echo "Missing required --role <role>." >&2; exit 1; }

case "$role" in
  researcher|architect|backend-developer|frontend-developer|reviewer|conflict-resolver) ;;
  *)
    echo "Unknown role '$role'. Must be one of: researcher, architect, backend-developer, frontend-developer, reviewer, conflict-resolver." >&2
    exit 1
    ;;
esac

if [[ -n "$input_file" ]]; then
  raw="$(cat -- "$input_file")"
else
  raw="$(cat)"
fi

if [[ -z "${raw//[[:space:]]/}" ]]; then
  echo "No result JSON provided. Pass --input <file> or pipe it via stdin." >&2
  exit 1
fi

if ! parse_error="$(printf '%s' "$raw" | jq empty 2>&1 1>/dev/null)"; then
  echo "Invalid JSON result: ${parse_error}" >&2
  exit 1
fi

# jq program: raises a descriptive error() on the first violation found;
# prints the (unmodified) input back out on success so callers can pipe
# straight into orchestration-state.sh complete-run / map-result.
JQ_PROGRAM='
def allowed_results($role):
  {
    "researcher": ["RESEARCH_COMPLETE", "BLOCKED"],
    "architect": ["PLANNING_COMPLETE", "BLOCKED"],
    "backend-developer": ["IMPLEMENTATION_COMPLETE", "BLOCKED"],
    "frontend-developer": ["IMPLEMENTATION_COMPLETE", "BLOCKED"],
    "reviewer": ["APPROVED", "CHANGES_REQUIRED", "BLOCKED"],
    "conflict-resolver": ["CONFLICTS_RESOLVED", "BLOCKED"]
  }[$role];

def req_str(f; $field):
  if (f == null) or ((f | type) != "string") or (f | gsub("\\s"; "") | length) == 0 then
    error("\"" + $field + "\" is required and must be a non-empty string")
  else f end;

def opt_arr(f; $field):
  if f == null then null
  elif (f | type) != "array" then error("\"" + $field + "\" must be an array when provided")
  else f end;

def req_arr(f; $field):
  if (f == null) or ((f | type) != "array") or ((f | length) == 0) then
    error("\"" + $field + "\" is required and must be a non-empty array")
  else f end;

. as $input
| (if (($input | type) != "object") then error("result must be a JSON object") else $input end)
| req_str($input.result; "result") as $result
| (allowed_results($role)) as $allowed
| (if ($allowed | index($result)) == null then
     error("\"result\" must be one of " + ($allowed | tostring) + " for role \"" + $role + "\", got \"" + $result + "\"")
   else $result end)
| req_str($input.summary; "summary")
| (if $result == "BLOCKED" then req_str($input.blockingReason; "blockingReason") else null end)
| (if ($role == "backend-developer" or $role == "frontend-developer") and $result == "IMPLEMENTATION_COMPLETE"
   then req_str($input.prUrl; "prUrl") else null end)
| (if $role == "reviewer" and $result == "CHANGES_REQUIRED"
   then req_arr($input.issues; "issues") else null end)
| opt_arr($input.changedFiles; "changedFiles")
| opt_arr($input.issues; "issues")
| $input
'

if ! output="$(printf '%s' "$raw" | jq -e --arg role "$role" "$JQ_PROGRAM" 2>&1)"; then
  message="$(printf '%s' "$output" | sed -n 's/^jq: error[^:]*: //p' | tail -1)"
  echo "Rejected result for role '$role': ${message:-$output}" >&2
  exit 1
fi

printf '%s\n' "$output"
