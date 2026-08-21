#!/usr/bin/env bash
#
# Creates an isolated git worktree + branch for a task manager ticket, so an
# agent (or a human) can work on it without disturbing the main checkout.
#
# Reads defaults from .ai-dlc/ai-dlc-config.yaml (falling back to
# <repo root>/ai-dlc-config.yaml if that's absent):
#   workspace.directory      (default: .worktrees)
#   workspace.branchPrefix   (default: ai/)
#
# Given a ticket id (e.g. AIDLC-123) it creates:
#   branch:   <branchPrefix><TICKET_ID>   e.g. ai/AIDLC-123
#   worktree: <directory>/<TICKET_ID>     e.g. .worktrees/AIDLC-123
#
# Requires: bash, git (>= 2.5, for `git worktree`).
#
# Usage:
#   scripts/workspace/create-worktree.sh <TICKET_ID> [options]
#
# Flags:
#   --base <ref>        Base branch/commit to branch from when the branch
#                        doesn't exist yet (default: origin's default branch,
#                        e.g. main).
#   --branch-prefix <p> Override workspace.branchPrefix from config.
#   --dir <path>        Override workspace.directory from config.
#   --config <file>     Path to ai-dlc-config.yaml (default:
#                        .ai-dlc/ai-dlc-config.yaml, falling back to
#                        <repo root>/ai-dlc-config.yaml if that's absent).
#   --no-fetch          Skip `git fetch origin` (useful when offline).
#   --force             Reuse an already-existing local branch instead of
#                        failing (still fails if it's checked out elsewhere).
#   --json               Print the result as JSON instead of plain text.
#
# Examples:
#   scripts/workspace/create-worktree.sh AIDLC-123
#   scripts/workspace/create-worktree.sh AIDLC-123 --base develop
#   scripts/workspace/create-worktree.sh AIDLC-123 --json

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  sed -n '2,37p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

log() { echo "$*" >&2; }
die() { log "Error: $*"; exit 1; }

if ! command -v git >/dev/null 2>&1; then
  die "This script requires git. Please install it and retry."
fi

ticket_id=""
base_ref=""
branch_prefix_override=""
dir_override=""
config_file=""
do_fetch=1
force=0
json_output=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --base)
      base_ref="${2:-}"; shift 2 ;;
    --branch-prefix)
      branch_prefix_override="${2:-}"; shift 2 ;;
    --dir)
      dir_override="${2:-}"; shift 2 ;;
    --config)
      config_file="${2:-}"; shift 2 ;;
    --no-fetch)
      do_fetch=0; shift ;;
    --force)
      force=1; shift ;;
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

if [[ -z "$ticket_id" ]]; then
  usage >&2
  die "Missing required <TICKET_ID> argument."
fi

if ! [[ "$ticket_id" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]]; then
  die "\"$ticket_id\" doesn't look like a ticket id (expected e.g. AIDLC-123)."
fi

# --- 1. Verify repository is git -------------------------------------------

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  die "Not inside a git repository."
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
if [[ -n "$config_file" ]]; then
  config_path="$config_file"
elif [[ -f "$REPO_ROOT/.ai-dlc/ai-dlc-config.yaml" ]]; then
  config_path="$REPO_ROOT/.ai-dlc/ai-dlc-config.yaml"
else
  config_path="$REPO_ROOT/ai-dlc-config.yaml"
fi

# Minimal, targeted extraction of workspace.directory and
# workspace.branchPrefix from ai-dlc-config.yaml, without pulling in a YAML
# dependency. Only used to supply defaults; explicit flags always win.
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

default_directory="$(read_workspace_field "$config_path" "directory" || true)"
default_branch_prefix="$(read_workspace_field "$config_path" "branchPrefix" || true)"

workspace_directory="${dir_override:-${default_directory:-.worktrees}}"
branch_prefix="${branch_prefix_override:-${default_branch_prefix:-ai/}}"

branch="${branch_prefix}${ticket_id}"
worktree_rel_path="${workspace_directory%/}/${ticket_id}"
worktree_abs_path="${REPO_ROOT}/${worktree_rel_path}"

# --- 2. git fetch origin -----------------------------------------------------

if [[ "$do_fetch" -eq 1 ]]; then
  if git remote get-url origin >/dev/null 2>&1; then
    log "Fetching origin..."
    if ! git -C "$REPO_ROOT" fetch origin --prune; then
      die "git fetch origin failed. Re-run with --no-fetch to skip if you're offline."
    fi
  else
    log "No 'origin' remote configured; skipping fetch."
  fi
else
  log "Skipping git fetch origin (--no-fetch)."
fi

# --- 3. Check worktree doesn't already exist --------------------------------

if [[ -e "$worktree_abs_path" ]]; then
  die "Worktree path already exists: $worktree_rel_path"
fi

existing_worktree_paths="$(git -C "$REPO_ROOT" worktree list --porcelain | awk '/^worktree /{print $2}')"
while IFS= read -r existing_path; do
  [[ -z "$existing_path" ]] && continue
  if [[ "$(cd "$existing_path" 2>/dev/null && pwd)" == "$worktree_abs_path" ]]; then
    die "Worktree path is already registered with git: $worktree_rel_path"
  fi
done <<<"$existing_worktree_paths"

# --- 4. Check branch doesn't already exist unexpectedly ---------------------

branch_exists_locally=0
if git -C "$REPO_ROOT" show-ref --verify --quiet "refs/heads/$branch"; then
  branch_exists_locally=1
fi

branch_in_use_by="$(git -C "$REPO_ROOT" worktree list --porcelain \
  | awk -v b="refs/heads/$branch" '/^worktree /{p=$2} /^branch /{if ($2==b) print p}')"
if [[ -n "$branch_in_use_by" ]]; then
  die "Branch '$branch' is already checked out in another worktree: $branch_in_use_by"
fi

if [[ "$branch_exists_locally" -eq 1 && "$force" -ne 1 ]]; then
  die "Branch '$branch' already exists. Use --force to reuse it, or pick a different ticket id."
fi

branch_exists_remotely=0
if git -C "$REPO_ROOT" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
  branch_exists_remotely=1
fi

# --- 5. Determine base ref (only needed for a brand-new branch) ------------

if [[ -z "$base_ref" && "$branch_exists_locally" -ne 1 ]]; then
  base_ref="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's@^origin/@@' || true)"
  if [[ -z "$base_ref" ]]; then
    for candidate in main master; do
      if git -C "$REPO_ROOT" show-ref --verify --quiet "refs/remotes/origin/$candidate" \
        || git -C "$REPO_ROOT" show-ref --verify --quiet "refs/heads/$candidate"; then
        base_ref="$candidate"
        break
      fi
    done
  fi
  [[ -z "$base_ref" ]] && die "Couldn't determine a base branch. Pass --base <ref> explicitly."
fi

# --- 6. Create branch + worktree --------------------------------------------

mkdir -p "$REPO_ROOT/${workspace_directory%/}"

branch_mode=""
if [[ "$branch_exists_locally" -eq 1 ]]; then
  branch_mode="reused-local"
  git -C "$REPO_ROOT" worktree add "$worktree_rel_path" "$branch"
elif [[ "$branch_exists_remotely" -eq 1 ]]; then
  branch_mode="tracked-remote"
  git -C "$REPO_ROOT" worktree add --track -b "$branch" "$worktree_rel_path" "origin/$branch"
else
  branch_mode="new"
  git -C "$REPO_ROOT" worktree add -b "$branch" "$worktree_rel_path" "$base_ref"
fi

commit_sha="$(git -C "$worktree_abs_path" rev-parse HEAD)"

# --- 7. Return useful information -------------------------------------------

if [[ "$json_output" -eq 1 ]]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n \
      --arg ticketId "$ticket_id" \
      --arg branch "$branch" \
      --arg branchMode "$branch_mode" \
      --arg baseRef "${base_ref:-}" \
      --arg worktreePath "$worktree_rel_path" \
      --arg worktreeAbsPath "$worktree_abs_path" \
      --arg commit "$commit_sha" \
      '{ticketId:$ticketId, branch:$branch, branchMode:$branchMode, baseRef:($baseRef | select(length>0)), worktreePath:$worktreePath, worktreeAbsPath:$worktreeAbsPath, commit:$commit}'
  else
    printf '{"ticketId":"%s","branch":"%s","branchMode":"%s","baseRef":"%s","worktreePath":"%s","worktreeAbsPath":"%s","commit":"%s"}\n' \
      "$ticket_id" "$branch" "$branch_mode" "${base_ref:-}" "$worktree_rel_path" "$worktree_abs_path" "$commit_sha"
  fi
else
  echo "Worktree created:"
  echo "  ticket:    $ticket_id"
  echo "  branch:    $branch ($branch_mode)"
  [[ -n "${base_ref:-}" ]] && echo "  based on:  $base_ref"
  echo "  path:      $worktree_rel_path"
  echo "  commit:    $commit_sha"
  echo
  echo "cd $worktree_rel_path"
fi
