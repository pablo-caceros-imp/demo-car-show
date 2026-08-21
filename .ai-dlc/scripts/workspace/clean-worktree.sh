#!/usr/bin/env bash
#
# Tears down a ticket's worktree: removes the git worktree and deletes the
# local implementation branch. This is the ONLY sanctioned way to do
# that — scripts/hooks/validate-tool-use.sh blocks a manual
# `git worktree remove` and points here instead.
#
# Refuses to run unless the PR for the branch is actually merged, so a
# ticket can't be torn down out from under an in-progress or rejected
# review. Use --force to bypass this for genuinely abandoned/cancelled
# tickets (no PR, or intentionally discarding the branch) — this does NOT
# check anything else for you, so only use it when you're sure.
#
# Requires: bash, git, and the GitHub CLI (`gh`) unless --force is given.
#
# Usage:
#   scripts/workspace/clean-worktree.sh AIDLC-123
#   scripts/workspace/clean-worktree.sh AIDLC-123 --force   # abandoned ticket, no merge check
#
# Flags:
#   --config <file>  Path to ai-dlc-config.yaml (default:
#                     .ai-dlc/ai-dlc-config.yaml, falling back to
#                     <repo root>/ai-dlc-config.yaml if that's absent).
#   --force          Skip the "PR must be merged" check.
#   --json           Print the result as JSON instead of plain text.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

usage() {
  sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

ticket_id=""
config_file=""
force=0
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config) config_file="${2:-}"; shift 2 ;;
    --force) force=1; shift ;;
    --json) json_output=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "Unknown argument: $1" ;;
    *)
      [[ -n "$ticket_id" ]] && die "Unexpected extra argument: $1"
      ticket_id="$1"; shift ;;
  esac
done

[[ -z "$ticket_id" ]] && { usage >&2; die "Missing required <TICKET_ID> argument."; }
if ! [[ "$ticket_id" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  die "\"$ticket_id\" doesn't look like a ticket id (expected e.g. AIDLC-123)."
fi

command -v git >/dev/null 2>&1 || die "This script requires git."
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not inside a git repository."
REPO_ROOT="$(git rev-parse --show-toplevel)"
# clean-worktree.sh can be run from the main checkout or from inside the
# worktree being cleaned; resolve to the main repo root either way.
MAIN_REPO_ROOT="$(git rev-parse --git-common-dir)"
MAIN_REPO_ROOT="$(cd "$MAIN_REPO_ROOT/.." && pwd)"

if [[ -n "$config_file" ]]; then
  config_path="$config_file"
elif [[ -f "$MAIN_REPO_ROOT/.ai-dlc/ai-dlc-config.yaml" ]]; then
  config_path="$MAIN_REPO_ROOT/.ai-dlc/ai-dlc-config.yaml"
else
  config_path="$MAIN_REPO_ROOT/ai-dlc-config.yaml"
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
        line = $0; sub("^[[:space:]]*" field ":[[:space:]]*", "", line); print line; exit
      }
      if ($0 ~ /^[^[:space:]]/) { found = 0 }
    }
  ' "$file" | trim_yaml_value
}

workspace_directory="$(read_workspace_field "$config_path" "directory" || true)"
workspace_directory="${workspace_directory:-.worktrees}"
branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"
branch_prefix="${branch_prefix:-ai/}"

branch="${branch_prefix}${ticket_id}"
worktree_rel_path="${workspace_directory%/}/${ticket_id}"
worktree_abs_path="${MAIN_REPO_ROOT}/${worktree_rel_path}"

# --- Refuse cleanup unless the PR is merged (or --force) -------------------

if [[ "$force" -ne 1 ]]; then
  command -v gh >/dev/null 2>&1 || die "This script requires the GitHub CLI (gh) to verify the PR is merged. See https://cli.github.com/. (or pass --force to skip this check for an abandoned ticket)"
  gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."

  pr_state="$(gh pr view "$branch" --json state -q .state 2>/dev/null || true)"
  if [[ -z "$pr_state" ]]; then
    die "No PR found for branch '$branch'; refusing to clean up. Pass --force if this ticket is genuinely abandoned."
  fi
  if [[ "$pr_state" != "MERGED" ]]; then
    die "PR for branch '$branch' is '$pr_state', not MERGED; refusing to clean up. Merge it first (scripts/source-control/github/merge-pr.sh), or pass --force to override."
  fi
fi

# --- Remove the worktree -----------------------------------------------

removed_worktree=0
if [[ -d "$worktree_abs_path" ]]; then
  if git -C "$MAIN_REPO_ROOT" worktree remove "$worktree_rel_path" --force; then
    removed_worktree=1
  else
    die "Failed to remove worktree at $worktree_rel_path."
  fi
else
  log "Worktree directory $worktree_rel_path doesn't exist; nothing to remove there."
fi

# Some git versions leave the administrative entry behind if the directory
# was already gone; make sure it's pruned either way.
git -C "$MAIN_REPO_ROOT" worktree prune >/dev/null 2>&1 || true

# --- Delete the local branch ---------------------------------------------

deleted_branch=0
if git -C "$MAIN_REPO_ROOT" show-ref --verify --quiet "refs/heads/$branch"; then
  if git -C "$MAIN_REPO_ROOT" branch -D "$branch" >/dev/null; then
    deleted_branch=1
  else
    die "Failed to delete local branch '$branch'."
  fi
else
  log "Local branch '$branch' doesn't exist; nothing to delete there."
fi

if [[ "$json_output" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n --arg t "$ticket_id" --arg b "$branch" --arg p "$worktree_rel_path" \
      --argjson rw "$removed_worktree" --argjson db "$deleted_branch" \
      '{ticketId: $t, branch: $b, worktreePath: $p, worktreeRemoved: ($rw == 1), branchDeleted: ($db == 1)}'
  else
    python3 -c 'import json,sys; print(json.dumps({"ticketId":sys.argv[1],"branch":sys.argv[2],"worktreePath":sys.argv[3],"worktreeRemoved":sys.argv[4]=="1","branchDeleted":sys.argv[5]=="1"}))' \
      "$ticket_id" "$branch" "$worktree_rel_path" "$removed_worktree" "$deleted_branch"
  fi
else
  echo "Cleaned up $ticket_id: worktree $worktree_rel_path removed=$([[ $removed_worktree -eq 1 ]] && echo yes || echo no), branch $branch deleted=$([[ $deleted_branch -eq 1 ]] && echo yes || echo no)."
fi
