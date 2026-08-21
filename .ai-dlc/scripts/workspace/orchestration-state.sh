#!/usr/bin/env bash
#
# Persists and enforces the Orchestrator's lifecycle state machine for a
# work item, so the workflow can resume after any agent/session stops
# and so the Orchestrator is the only component that can actually move a
# ticket to a new lifecycle state — this script is the enforcement
# mechanism: `set-lifecycle` rejects any (from, to, actor) triple that
# isn't in the transition table below, regardless of who calls it.
#
# State lives outside any worktree, at .ai-dlc/workflow/<TICKET>/ in the
# main repo (gitignored) — so it exists even before a worktree is
# created (PLANNING, READY_FOR_IMPLEMENTATION) and survives worktree
# cleanup after COMPLETED. That directory separates four concerns, each
# with a single writer path (this script) and a single responsibility:
#
#   state.json      Where is the workflow right now? (mutable snapshot:
#                    lifecycle status, ticket status, PR, branch/worktree,
#                    active agent, latest review verdict.)
#   events.jsonl     Which lifecycle transitions occurred, and when?
#                    Append-only. Contains ONLY LIFECYCLE_CHANGED entries
#                    — this is not a second, parallel event-state-machine,
#                    it is the audit trail of the one state machine above.
#   messages.jsonl   What did agents (and later, humans) communicate
#                    about the ticket? Append-only. Human-readable
#                    audit/handoff context; never used to infer or drive
#                    a lifecycle transition (see agents/orchestrator.md).
#   runs/run-NNN.json One file per agent execution: exactly what it was
#                    given (input) and what it returned (result), plus
#                    RUNNING/COMPLETED/FAILED/INTERRUPTED status.
#
# All JSON reads/writes for these files live in one place —
# scripts/workspace/lib/workflow_state.py — so agents/consumers never
# hand-edit these files themselves; this script (and that module) is the
# only writer.
#
# States: PLANNING, READY_FOR_IMPLEMENTATION, IMPLEMENTING,
#         READY_FOR_REVIEW, REVIEWING, CHANGES_REQUIRED, READY_TO_MERGE,
#         RESOLVING_CONFLICTS, COMPLETED, BLOCKED
#
# Transition table (from -> to : allowed actor(s)):
#   PLANNING                 -> READY_FOR_IMPLEMENTATION : orchestrator
#   READY_FOR_IMPLEMENTATION -> IMPLEMENTING              : orchestrator
#   IMPLEMENTING             -> READY_FOR_REVIEW          : developer
#   READY_FOR_REVIEW         -> REVIEWING                 : orchestrator
#   REVIEWING                -> READY_TO_MERGE            : reviewer
#   REVIEWING                -> CHANGES_REQUIRED          : reviewer
#   CHANGES_REQUIRED         -> IMPLEMENTING              : orchestrator
#   READY_TO_MERGE           -> COMPLETED                 : orchestrator
#   READY_TO_MERGE           -> RESOLVING_CONFLICTS       : orchestrator
#   RESOLVING_CONFLICTS      -> READY_FOR_REVIEW          : conflict-resolver
#   <any non-terminal state> -> BLOCKED                   : orchestrator, human
#   BLOCKED                  -> <the state it was blocked from> : human
#
# See agents/orchestrator.md for the full narrative (which agent is
# spawned per state, what each actor is allowed to do, and the minimum
# context bundle every spawned agent receives).
#
# Requires: bash, git, python3.
#
# Usage:
#   scripts/workspace/orchestration-state.sh init --ticket AIDLC-123 \
#     [--openspec-change <path>] [--ticket-provider jira] [--ticket-status "To Do"]
#   scripts/workspace/orchestration-state.sh get --ticket AIDLC-123 [--json]
#   scripts/workspace/orchestration-state.sh context --ticket AIDLC-123 --role reviewer [--json]
#   scripts/workspace/orchestration-state.sh set-lifecycle --ticket AIDLC-123 \
#     --state IMPLEMENTING --actor orchestrator [--note "..."] \
#     [--branch <name>] [--worktree <path>]
#   scripts/workspace/orchestration-state.sh set-ticket-status --ticket AIDLC-123 --status "In Progress"
#   scripts/workspace/orchestration-state.sh set-pr --ticket AIDLC-123 \
#     --pr-url <url> [--pr-number 42] [--pr-status OPEN]
#   scripts/workspace/orchestration-state.sh start-run --ticket AIDLC-123 \
#     --role backend-developer --input input.json   (or --input -  for stdin)
#   scripts/workspace/orchestration-state.sh complete-run --ticket AIDLC-123 \
#     --run-id run-003 --output result.json          (or --output - for stdin)
#   scripts/workspace/orchestration-state.sh fail-run --ticket AIDLC-123 \
#     --run-id run-003 [--reason "..."]
#   scripts/workspace/orchestration-state.sh interrupt-run --ticket AIDLC-123 \
#     --run-id run-003 [--reason "..."]
#   scripts/workspace/orchestration-state.sh record-message --ticket AIDLC-123 \
#     --role backend-developer --run-id run-003 --type IMPLEMENTATION_PROGRESS \
#     --message "Implementation ready for review." [--pr-url <url>] [--cycle 1] \
#     [--verdict APPROVED] [--published-provider jira --published-external-id comment-891] \
#     [--pr-review-external-id review-431]
#   scripts/workspace/orchestration-state.sh latest-message --ticket AIDLC-123 \
#     [--type REVIEW_FEEDBACK] [--role reviewer]
#   scripts/workspace/orchestration-state.sh latest-review --ticket AIDLC-123
#   scripts/workspace/orchestration-state.sh map-result --role reviewer --result APPROVED
#
# Flags:
#   --ticket <id>             Work item id, e.g. AIDLC-123. Required for
#                              every command except map-result.
#   --config <file>           Path to ai-dlc-config.yaml (default: repo root).
#   --state <s>               Target lifecycle state (for set-lifecycle).
#   --actor <a>                Who is causing the transition: orchestrator |
#                              developer | reviewer | conflict-resolver | human.
#   --role <r>                Agent role: researcher | architect |
#                              backend-developer | frontend-developer |
#                              reviewer | conflict-resolver.
#   --result <token>          A result token (for map-result), e.g. APPROVED.
#   --run-id <id>             A run id, e.g. run-003 (for *-run and
#                              record-message).
#   --input / --output <f>    Path to a JSON file, or "-" for stdin.
#   --note <text>             Free-text note recorded in events.jsonl.
#   --openspec-change <p>     OpenSpec change path backing the ticket.
#   --ticket-provider <p>     Task-manager provider, e.g. jira (for init).
#   --ticket-status <s>       Initial/explicit task-manager-visible status.
#   --status <s>              New ticket.status value (for set-ticket-status).
#   --branch / --worktree <>  Implementation branch/worktree path.
#   --pr-url / --pr-number / --pr-status <>  PR fields (for set-pr).
#   --type <t>                Message type: IMPLEMENTATION_PROGRESS |
#                              REVIEW_FEEDBACK | CONFLICT_RESOLUTION | NOTE | BLOCKER.
#   --message <text>          Message body (for record-message).
#   --cycle <n>                Explicit cycle override (default: derived).
#   --verdict <v>              APPROVED or CHANGES_REQUIRED (for a REVIEW_FEEDBACK message).
#   --published-provider / --published-external-id <>  Task-manager comment
#                              this message mirrors, recorded ONLY after that
#                              publish actually succeeded.
#   --pr-review-external-id <>  PR review this message mirrors.
#   --reason <text>            Why a run failed/was interrupted.
#   --json                     Print as JSON (default for most commands;
#                              get/context/set-lifecycle also support a
#                              plain-text rendering without it).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENGINE="$SCRIPT_DIR/lib/workflow_state.py"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,122p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

command -v python3 >/dev/null 2>&1 || die "This script requires python3."
[[ -f "$ENGINE" ]] || die "Missing persistence engine at $ENGINE."

command="${1:-}"
[[ -n "$command" ]] && shift || true
case "$command" in
  init|get|context|set-lifecycle|set-ticket-status|set-pr|start-run|complete-run|fail-run|interrupt-run|record-message|latest-message|latest-review|map-result) ;;
  -h|--help) usage; exit 0 ;;
  "") usage >&2; die "Missing command." ;;
  *) die "Unknown command: $command" ;;
esac

ticket=""
state=""
actor=""
role=""
result_token=""
run_id=""
note=""
openspec_change=""
ticket_provider=""
ticket_status=""
new_status=""
branch=""
worktree=""
pr_url=""
pr_number=""
pr_status=""
msg_type=""
message=""
cycle=""
verdict=""
published_provider=""
published_external_id=""
pr_review_external_id=""
reason=""
input_file=""
output_file=""
config_file=""
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ticket) ticket="${2:-}"; shift 2 ;;
    --state) state="${2:-}"; shift 2 ;;
    --actor) actor="${2:-}"; shift 2 ;;
    --role) role="${2:-}"; shift 2 ;;
    --result) result_token="${2:-}"; shift 2 ;;
    --run-id) run_id="${2:-}"; shift 2 ;;
    --note) note="${2:-}"; shift 2 ;;
    --openspec-change) openspec_change="${2:-}"; shift 2 ;;
    --ticket-provider) ticket_provider="${2:-}"; shift 2 ;;
    --ticket-status) ticket_status="${2:-}"; shift 2 ;;
    --status) new_status="${2:-}"; shift 2 ;;
    --branch) branch="${2:-}"; shift 2 ;;
    --worktree) worktree="${2:-}"; shift 2 ;;
    --pr-url) pr_url="${2:-}"; shift 2 ;;
    --pr-number) pr_number="${2:-}"; shift 2 ;;
    --pr-status) pr_status="${2:-}"; shift 2 ;;
    --type) msg_type="${2:-}"; shift 2 ;;
    --message) message="${2:-}"; shift 2 ;;
    --cycle) cycle="${2:-}"; shift 2 ;;
    --verdict) verdict="${2:-}"; shift 2 ;;
    --published-provider) published_provider="${2:-}"; shift 2 ;;
    --published-external-id) published_external_id="${2:-}"; shift 2 ;;
    --pr-review-external-id) pr_review_external_id="${2:-}"; shift 2 ;;
    --reason) reason="${2:-}"; shift 2 ;;
    --input) input_file="${2:-}"; shift 2 ;;
    --output) output_file="${2:-}"; shift 2 ;;
    --config) config_file="${2:-}"; shift 2 ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

VALID_ROLES="researcher architect backend-developer frontend-developer reviewer conflict-resolver"

if [[ "$command" != "map-result" ]]; then
  [[ -z "$ticket" ]] && die "Missing required --ticket <id>."
  if ! [[ "$ticket" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
    die "\"$ticket\" doesn't look like a work item id (expected e.g. AIDLC-123)."
  fi

  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository."
  MAIN_REPO_ROOT="$(git rev-parse --git-common-dir)"
  MAIN_REPO_ROOT="$(cd "$MAIN_REPO_ROOT/.." && pwd)"

  workflow_dir="$MAIN_REPO_ROOT/.ai-dlc/workflow/$ticket"
fi

read_json_arg() {
  # Reads a JSON file argument, or stdin if "-".
  local file="$1" label="$2"
  [[ -z "$file" ]] && die "Missing required --$label <file|- >."
  if [[ "$file" == "-" ]]; then cat; else cat -- "$file"; fi
}

run_engine() {
  # $1 = engine command; params JSON built by the caller is fed on stdin.
  local engine_cmd="$1" params_json="$2"
  printf '%s' "$params_json" | python3 "$ENGINE" "$engine_cmd"
}

build_params() {
  # Builds a JSON object from NAME=VALUE pairs (values may be empty ->
  # become null; a name ending in "Json" is passed through as raw JSON
  # instead of being treated as a string).
  python3 -c '
import json, sys
out = {}
for arg in sys.argv[1:]:
    name, sep, value = arg.partition("=")
    if not sep:
        continue
    if name.endswith("Json"):
        name = name[:-4]
        out[name] = json.loads(value) if value != "" else None
    elif value == "\x00__NULL__\x00":
        out[name] = None
    else:
        out[name] = value
print(json.dumps(out))
' "$@"
}

case "$command" in

  init)
    params="$(build_params \
      "workflowDir=$workflow_dir" "ticketId=$ticket" \
      "openSpecChange=$openspec_change" "ticketProvider=$ticket_provider" \
      "ticketStatus=$ticket_status")"
    output="$(run_engine init "$params")" || exit 1
    log "Initialized $ticket (workflow dir: .ai-dlc/workflow/$ticket)."
    printf '%s\n' "$output"
    ;;

  get)
    params="$(build_params "workflowDir=$workflow_dir")"
    output="$(run_engine get "$params")" || exit 1
    if [[ "$json_output" -eq 1 ]]; then
      printf '%s\n' "$output"
    else
      printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
ticket = d["ticket"]
lifecycle = d["lifecycle"]
impl = d["implementation"]
pr = impl.get("pr") or {}
review = d["review"]
print("ticket:      " + str(ticket["id"]))
print("lifecycle:   " + str(lifecycle["status"]) + " (cycle " + str(lifecycle["cycle"]) + ")")
print("ticketStatus:" + str(ticket["status"] or "-"))
print("branch:      " + str(impl["branch"] or "-"))
print("worktree:    " + str(impl["worktree"] or "-"))
print("prUrl:       " + str(pr.get("url") or "-"))
print("openSpec:    " + str(d["openSpec"]["change"] or "-"))
print("review:      " + str(review["latestVerdict"] or "-") + " (cycle " + str(review["cycle"]) + ")")
print("activeAgent: " + str(d["activeAgent"] or "-"))
'
    fi
    ;;

  context)
    if [[ -n "$role" ]]; then
      [[ " $VALID_ROLES " == *" $role "* ]] || die "Unknown role '$role'. Must be one of: $VALID_ROLES."
    fi
    params="$(build_params "workflowDir=$workflow_dir" "role=$role")"
    output="$(run_engine context "$params")" || exit 1
    if [[ "$json_output" -eq 1 ]]; then
      printf '%s\n' "$output"
    else
      printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
for k in ["workItemId","role","lifecycleStatus","ticketStatus","openSpecChange","branch","worktree","prUrl","reviewCycle","previousReviewFeedback"]:
    v = d.get(k)
    print(k + ": " + str(v if v is not None else "-"))
'
    fi
    ;;

  set-lifecycle)
    [[ -z "$state" ]] && die "Missing required --state <STATE>."
    [[ -z "$actor" ]] && die "Missing required --actor <actor>."
    params="$(build_params \
      "workflowDir=$workflow_dir" "state=$state" "actor=$actor" \
      "note=$note" "branch=$branch" "worktree=$worktree")"
    output="$(run_engine set-lifecycle "$params")" || exit 1
    new_state="$(printf '%s' "$output" | python3 -c 'import json,sys;print(json.load(sys.stdin)["lifecycle"]["status"])')"
    log "$ticket: -> $new_state (actor: $actor)"
    if [[ "$json_output" -eq 1 ]]; then printf '%s\n' "$output"; fi
    ;;

  set-ticket-status)
    [[ -z "$new_status" ]] && die "Missing required --status <STATUS>."
    params="$(build_params "workflowDir=$workflow_dir" "status=$new_status")"
    output="$(run_engine set-ticket-status "$params")" || exit 1
    log "$ticket: ticket.status -> $new_status"
    printf '%s\n' "$output"
    ;;

  set-pr)
    [[ -z "$pr_url" && -z "$pr_number" && -z "$pr_status" ]] && die "Nothing to set: pass at least one of --pr-url/--pr-number/--pr-status."
    number_json=""
    [[ -n "$pr_number" ]] && number_json="$pr_number"
    params="$(build_params \
      "workflowDir=$workflow_dir" "url=$pr_url" "status=$pr_status" \
      "numberJson=$number_json")"
    output="$(run_engine set-pr "$params")" || exit 1
    printf '%s\n' "$output"
    ;;

  start-run)
    [[ -z "$role" ]] && die "Missing required --role <role>."
    input_json="$(read_json_arg "$input_file" "input")"
    params="$(build_params "workflowDir=$workflow_dir" "role=$role" "inputJson=$input_json")"
    output="$(run_engine start-run "$params")" || exit 1
    started_id="$(printf '%s' "$output" | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')"
    log "Started run $started_id ($role) for $ticket."
    printf '%s\n' "$output"
    ;;

  complete-run)
    [[ -z "$run_id" ]] && die "Missing required --run-id <id>."
    output_json="$(read_json_arg "$output_file" "output")"
    params="$(build_params "workflowDir=$workflow_dir" "runId=$run_id" "outputJson=$output_json")"
    output="$(run_engine complete-run "$params")" || exit 1
    log "Completed run $run_id for $ticket."
    printf '%s\n' "$output"
    ;;

  fail-run)
    [[ -z "$run_id" ]] && die "Missing required --run-id <id>."
    params="$(build_params "workflowDir=$workflow_dir" "runId=$run_id" "reason=$reason")"
    output="$(run_engine fail-run "$params")" || exit 1
    log "Marked run $run_id FAILED for $ticket."
    printf '%s\n' "$output"
    ;;

  interrupt-run)
    [[ -z "$run_id" ]] && die "Missing required --run-id <id>."
    params="$(build_params "workflowDir=$workflow_dir" "runId=$run_id" "reason=$reason")"
    output="$(run_engine interrupt-run "$params")" || exit 1
    log "Marked run $run_id INTERRUPTED for $ticket."
    printf '%s\n' "$output"
    ;;

  record-message)
    [[ -z "$role" ]] && die "Missing required --role <role>."
    [[ -z "$msg_type" ]] && die "Missing required --type <TYPE>."
    [[ -z "$message" ]] && die "Missing required --message <text>."
    cycle_json=""
    [[ -n "$cycle" ]] && cycle_json="$cycle"
    params="$(build_params \
      "workflowDir=$workflow_dir" "role=$role" "runId=$run_id" "type=$msg_type" \
      "message=$message" "cycleJson=$cycle_json" "verdict=$verdict" "prUrl=$pr_url" \
      "publishedProvider=$published_provider" "publishedExternalId=$published_external_id" \
      "prReviewExternalId=$pr_review_external_id")"
    output="$(run_engine record-message "$params")" || exit 1
    msg_id="$(printf '%s' "$output" | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')"
    log "Recorded message $msg_id ($msg_type from $role) for $ticket."
    printf '%s\n' "$output"
    ;;

  latest-message)
    params="$(build_params "workflowDir=$workflow_dir" "type=$msg_type" "role=$role")"
    output="$(run_engine latest-message "$params")" || exit 1
    printf '%s\n' "$output"
    ;;

  latest-review)
    params="$(build_params "workflowDir=$workflow_dir")"
    output="$(run_engine latest-review "$params")" || exit 1
    printf '%s\n' "$output"
    ;;

  map-result)
    # Pure lookup: (role, result) -> next lifecycle state, or NONE if that
    # combination doesn't cause a transition (e.g. a researcher's
    # RESEARCH_COMPLETE is informational; the Orchestrator stays in
    # PLANNING and moves on to the Architect itself). Agents never see or
    # choose a lifecycle state directly; they only report a result, and
    # this is the one place that result is translated into a state.
    #
    # BLOCKED always maps to BLOCKED, for any role — but the actual
    # `set-lifecycle --state BLOCKED` call must use --actor orchestrator
    # (or human), never the reporting role's own actor name, since the
    # transition table only allows orchestrator/human to cause that edge.
    # This command only tells you the target state; it doesn't call
    # set-lifecycle for you.
    [[ -z "$role" ]] && die "Missing required --role <role>."
    [[ -z "$result_token" ]] && die "Missing required --result <token>."
    [[ " $VALID_ROLES " == *" $role "* ]] || die "Unknown role '$role'. Must be one of: $VALID_ROLES."

    if [[ "$result_token" == "BLOCKED" ]]; then
      next_state="BLOCKED"
    else
      case "$role|$result_token" in
        "researcher|RESEARCH_COMPLETE") next_state="NONE" ;;
        "architect|PLANNING_COMPLETE") next_state="READY_FOR_IMPLEMENTATION" ;;
        "backend-developer|IMPLEMENTATION_COMPLETE") next_state="READY_FOR_REVIEW" ;;
        "frontend-developer|IMPLEMENTATION_COMPLETE") next_state="READY_FOR_REVIEW" ;;
        "reviewer|APPROVED") next_state="READY_TO_MERGE" ;;
        "reviewer|CHANGES_REQUIRED") next_state="CHANGES_REQUIRED" ;;
        "conflict-resolver|CONFLICTS_RESOLVED") next_state="READY_FOR_REVIEW" ;;
        *) die "No mapping for role '$role' with result '$result_token'. Run scripts/workspace/validate-agent-result.sh first to catch this earlier." ;;
      esac
    fi

    if [[ "$json_output" -eq 1 ]]; then
      python3 -c 'import json,sys; print(json.dumps({"nextState": sys.argv[1]}))' "$next_state"
    else
      echo "$next_state"
    fi
    ;;
esac
