#!/usr/bin/env bash
#
# Validates that the current working directory is a healthy, expected
# worktree for a given ticket, before an implementation agent is allowed to
# touch code in it. Read-only: it never repairs anything, it only reports
# pass/fail (see item 20 in the design — recovery is a separate script's
# job, e.g. clean-worktree.sh).
#
# Reads defaults from .ai-dlc/ai-dlc-config.yaml (falling back to
# <repo root>/ai-dlc-config.yaml if that's absent):
#   workspace.directory        (default: .worktrees)
#   workspace.branchPrefix     (default: ai/)
#   workspace.protectedBranches (inline list, default: [main, master])
#   workspace.locking          (default: false)
#   providers.taskManager.workflow.statuses (used to sanity-check --lifecycle-state)
#
# This script has no MCP/task-manager access of its own, so anything only
# the calling agent knows (its role, its agent id, the ticket's live
# workflow status, the workspace's lifecycle status, the matching OpenSpec
# change slug) must be passed in as flags.
#
# Requires: bash, git (>= 2.5, for `git worktree`).
#
# Usage:
#   scripts/workspace/validate-worktree.sh [<TICKET_ID>] [options]
#
# If <TICKET_ID> is omitted, it's inferred from the current branch name
# (stripping workspace.branchPrefix) or, failing that, from the current
# worktree's directory name.
#
# Flags:
#   --config <file>          Path to ai-dlc-config.yaml (default:
#                            .ai-dlc/ai-dlc-config.yaml, falling back to
#                            <repo root>/ai-dlc-config.yaml if absent).
#   --role <role>            Calling agent's role (e.g. backend-developer).
#                            Only backend-developer/frontend-developer may
#                            modify code; other roles fail validation.
#   --agent-id <id>          Calling agent's identity, used for the
#                            workspace-lock check (item 17) when
#                            workspace.locking is enabled in config.
#   --status <state>         Known lifecycle status of the workspace itself:
#                            active|completed|merged|cleaned|quarantined
#                            (default: active). Non-"active" fails.
#   --lifecycle-state <s>    Known workflow status of the ticket (e.g. "To
#                            Do", "In Progress", "Done"), used to judge
#                            whether uncommitted changes are expected.
#   --openspec-change <slug> Name of the OpenSpec change (under
#                            openspec/changes/<slug>) backing this ticket.
#                            Required if openspec/changes has any changes.
#   --json                   Print the result as JSON instead of plain text.
#
# Examples:
#   scripts/workspace/validate-worktree.sh AIDLC-123 --role backend-developer
#   scripts/workspace/validate-worktree.sh --role frontend-developer \
#     --lifecycle-state "In Progress" --openspec-change add-user-auth

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  sed -n '2,55p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

if ! command -v git >/dev/null 2>&1; then
  die "This script requires git. Please install it and retry."
fi

ticket_id=""
config_file=""
role=""
agent_id=""
workspace_status="active"
lifecycle_state=""
openspec_change=""
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config)
      config_file="${2:-}"; shift 2 ;;
    --role)
      role="${2:-}"; shift 2 ;;
    --agent-id)
      agent_id="${2:-}"; shift 2 ;;
    --status)
      workspace_status="${2:-}"; shift 2 ;;
    --lifecycle-state)
      lifecycle_state="${2:-}"; shift 2 ;;
    --openspec-change)
      openspec_change="${2:-}"; shift 2 ;;
    --json)
      json_output=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    -*)
      die "Unknown argument: $1" ;;
    *)
      if [[ -n "$ticket_id" ]]; then
        die "Unexpected extra argument: $1"
      fi
      ticket_id="$1"
      shift ;;
  esac
done

# --- 1. Verify the current directory is inside a Git repository ------------

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  die "Not inside a git repository."
fi

current_worktree_abs="$(git rev-parse --show-toplevel)"
main_repo_root="$(git rev-parse --git-common-dir)"
main_repo_root="$(cd "$main_repo_root/.." && pwd)"

if [[ -n "$config_file" ]]; then
  config_path="$config_file"
elif [[ -f "$main_repo_root/.ai-dlc/ai-dlc-config.yaml" ]]; then
  config_path="$main_repo_root/.ai-dlc/ai-dlc-config.yaml"
else
  config_path="$main_repo_root/ai-dlc-config.yaml"
fi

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

read_flow_list() {
  # Parses an inline YAML flow list like "[main, master]" into newline-
  # separated, trimmed entries.
  local raw="$1"
  raw="${raw#\[}"
  raw="${raw%\]}"
  [[ -z "${raw//[[:space:]]/}" ]] && return 0
  IFS=',' read -ra items <<<"$raw"
  for item in "${items[@]}"; do
    printf '%s\n' "$item" | trim_yaml_value
  done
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

default_directory="$(read_workspace_field "$config_path" "directory" || true)"
default_branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
default_protected_raw="$(read_workspace_field "$config_path" "protectedBranches" || true)"
default_locking="$(read_workspace_field "$config_path" "locking" || true)"

workspace_directory="${default_directory:-.worktrees}"
branch_prefix="${default_branch_prefix:-ai/}"
locking_enabled=0
[[ "${default_locking,,}" == "true" ]] && locking_enabled=1

mapfile -t protected_branches < <(
  if [[ -n "$default_protected_raw" ]]; then
    read_flow_list "$default_protected_raw"
  else
    printf 'main\nmaster\n'
  fi
)

# --- 2. Identify the expected work item ID ----------------------------------

current_branch="$(git branch --show-current 2>/dev/null || true)"

if [[ -z "$ticket_id" && -n "$current_branch" && "$current_branch" == "$branch_prefix"* ]]; then
  ticket_id="${current_branch#"$branch_prefix"}"
fi
if [[ -z "$ticket_id" ]]; then
  candidate="$(basename "$current_worktree_abs")"
  if [[ "$candidate" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
    ticket_id="$candidate"
  fi
fi
if [[ -z "$ticket_id" ]]; then
  die "Could not determine the work item ID. Pass it explicitly: validate-worktree.sh <TICKET_ID>."
fi
if ! [[ "$ticket_id" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  die "\"$ticket_id\" doesn't look like a work item id (expected e.g. AIDLC-123)."
fi

# --- 3/4. Determine expected branch name and worktree path ------------------

expected_branch="${branch_prefix}${ticket_id}"
expected_rel_path="${workspace_directory%/}/${ticket_id}"
expected_abs_path="${main_repo_root}/${expected_rel_path}"

# --- 5. Verify the expected worktree directory exists -----------------------

[[ -d "$expected_abs_path" ]] || die "Expected worktree directory doesn't exist: $expected_rel_path"

# --- 6. Verify Git recognizes the directory as an active worktree -----------

registered=0
while IFS= read -r wt_path; do
  [[ -z "$wt_path" ]] && continue
  if [[ "$(cd "$wt_path" 2>/dev/null && pwd)" == "$expected_abs_path" ]]; then
    registered=1
    break
  fi
done < <(git -C "$main_repo_root" worktree list --porcelain | awk '/^worktree /{print $2}')
[[ "$registered" -eq 1 ]] || die "Git does not recognize $expected_rel_path as an active worktree (stale directory?)."

# --- 7. Verify the current session is running inside the expected worktree --

[[ "$current_worktree_abs" == "$expected_abs_path" ]] \
  || die "Current directory ($current_worktree_abs) is not the expected worktree ($expected_abs_path)."

# --- 8. Verify the checked-out branch matches the expected branch -----------

[[ -n "$current_branch" ]] || die "HEAD is detached; expected branch '$expected_branch' to be checked out."
[[ "$current_branch" == "$expected_branch" ]] \
  || die "Checked-out branch '$current_branch' does not match expected branch '$expected_branch'."

# --- 9. Reject execution on a protected branch -------------------------------

for protected in "${protected_branches[@]}"; do
  [[ -z "$protected" ]] && continue
  if [[ "$current_branch" == "$protected" ]]; then
    die "Refusing to operate on protected branch '$current_branch'."
  fi
done

# --- 10. Check for an incomplete merge/rebase/cherry-pick/revert -----------

for state_path in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply; do
  resolved="$(git -C "$current_worktree_abs" rev-parse --git-path "$state_path" 2>/dev/null || true)"
  if [[ -n "$resolved" && -e "$resolved" ]]; then
    die "Repository has an unfinished operation in progress ($state_path). Resolve or abort it first."
  fi
done

# --- 11. Check the worktree for uncommitted changes -------------------------

dirty_status="$(git -C "$current_worktree_abs" status --porcelain)"
is_dirty=0
[[ -n "$dirty_status" ]] && is_dirty=1

# --- 12. Determine whether uncommitted changes are valid for the lifecycle --

if [[ -n "$lifecycle_state" ]]; then
  mapfile -t known_statuses < <(read_workflow_statuses "$config_path")
  if [[ "${#known_statuses[@]}" -gt 0 ]]; then
    match=0
    for s in "${known_statuses[@]}"; do
      [[ "${s,,}" == "${lifecycle_state,,}" ]] && match=1
    done
    [[ "$match" -eq 1 ]] || die "\"$lifecycle_state\" is not one of the configured workflow statuses (${known_statuses[*]})."
  fi
  case "${lifecycle_state,,}" in
    "to do"|todo|backlog|done|closed)
      if [[ "$is_dirty" -eq 1 ]]; then
        die "Uncommitted changes are not expected while the ticket is in '$lifecycle_state'."
      fi
      ;;
    *)
      : # e.g. "In Progress" / "In Review" — dirty is expected/fine
      ;;
  esac
fi

# --- 13. Verify the worktree belongs to the expected work-item context -----
# (Already enforced by the branch/path/ticket-id agreement in steps 3, 4, 7
# and 8 above — nothing further to check without persisted metadata.)

# --- 14. Verify the corresponding OpenSpec change exists when required -----

openspec_changes_dir="$main_repo_root/openspec/changes"
if [[ -d "$openspec_changes_dir" ]]; then
  has_changes=0
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    [[ "$(basename "$entry")" == "archive" ]] && continue
    has_changes=1
    break
  done < <(find "$openspec_changes_dir" -mindepth 1 -maxdepth 1 -type d)

  if [[ "$has_changes" -eq 1 ]]; then
    [[ -n "$openspec_change" ]] || die "This project has OpenSpec changes; pass --openspec-change <slug> for the change backing $ticket_id."
    [[ -d "$openspec_changes_dir/$openspec_change" ]] \
      || die "OpenSpec change '$openspec_change' not found under openspec/changes/."
  fi
fi

# --- 15. Verify the current agent role is allowed to modify code -----------

allowed_roles=(backend-developer frontend-developer)
if [[ -n "$role" ]]; then
  role_allowed=0
  for r in "${allowed_roles[@]}"; do
    [[ "$role" == "$r" ]] && role_allowed=1
  done
  [[ "$role_allowed" -eq 1 ]] || die "Role '$role' is not allowed to modify code (allowed: ${allowed_roles[*]})."
else
  log "Warning: --role not provided; skipping agent-role check."
fi

# --- 16. Verify the workspace is not completed/merged/cleaned/quarantined --

case "${workspace_status,,}" in
  active) : ;;
  *) die "Workspace status is '$workspace_status', not 'active'." ;;
esac

# --- 17. Verify no other implementation agent owns the workspace -----------
# This script never writes the lock file itself (validation is read-only,
# see item 20) — it only respects one if some other process created it.
# Expected format: a single line containing the owning agent's id.

lock_file="$expected_abs_path/.ai-dlc-lock"
if [[ "$locking_enabled" -eq 1 && -f "$lock_file" ]]; then
  lock_owner="$(cat "$lock_file" 2>/dev/null | trim_yaml_value)"
  if [[ -n "$lock_owner" ]]; then
    [[ -n "$agent_id" ]] || die "Workspace is locked by '$lock_owner'; pass --agent-id to verify ownership."
    [[ "$agent_id" == "$lock_owner" ]] || die "Workspace is locked by another agent ('$lock_owner')."
  fi
fi

# --- 18. Return useful information ------------------------------------------

commit_sha="$(git -C "$current_worktree_abs" rev-parse HEAD)"
dirty_label="clean"
[[ "$is_dirty" -eq 1 ]] && dirty_label="dirty"

if [[ "$json_output" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n \
      --arg ticketId "$ticket_id" \
      --arg branch "$current_branch" \
      --arg worktreePath "$expected_rel_path" \
      --arg worktreeAbsPath "$current_worktree_abs" \
      --arg commit "$commit_sha" \
      --arg status "$dirty_label" \
      '{ticketId:$ticketId, branch:$branch, worktreePath:$worktreePath, worktreeAbsPath:$worktreeAbsPath, commit:$commit, status:$status, valid:true}'
  else
    printf '{"ticketId":"%s","branch":"%s","worktreePath":"%s","worktreeAbsPath":"%s","commit":"%s","status":"%s","valid":true}\n' \
      "$ticket_id" "$current_branch" "$expected_rel_path" "$current_worktree_abs" "$commit_sha" "$dirty_label"
  fi
else
  echo "Worktree valid:"
  echo "  ticket:    $ticket_id"
  echo "  branch:    $current_branch"
  echo "  path:      $expected_rel_path"
  echo "  commit:    $commit_sha"
  echo "  status:    $dirty_label"
fi
