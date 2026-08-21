#!/usr/bin/env bash
#
# PreToolUse safety policy: deterministically blocks a fixed set of
# dangerous git operations before they run. No LLM calls, no heuristics
# beyond plain string/token matching — this must stay fast and predictable.
#
# Reads the hook event JSON from stdin (Claude Code / Devin CLI PreToolUse
# format):
#   { "tool_name": "exec", "tool_input": { "command": "...", "workdir": "..." } }
#
# Blocked (exit 2, decision: block):
#   - git push --force / -f            (--force-with-lease is allowed)
#   - git reset --hard
#   - git clean with a force flag (-f/--force, incl. combined like -fd)
#   - git worktree remove              (use scripts/workspace/clean-worktree.sh)
#   - git commit while on a protected branch (main/master by default)
#   - deleting a protected branch (git branch -d/-D, git push --delete /
#     ":<branch>" refspec)
#
# Everything else (git status/diff/log, normal commits on feature
# branches, normal pushes, tests, builds, etc.) is allowed.
#
# Limitations (documented, not fixed): commands are split on &&, ||, ;
# using plain string matching, not a real shell parser, so these tokens
# inside quoted strings could mis-split a compound command. This errs
# towards over-inspection, not under-inspection: a mis-split subcommand
# missing its args is simply not recognized as a dangerous git call and
# falls through to "allowed" for that particular fragment, but the
# original dangerous fragment (e.g. `git reset --hard`) still standing on
# its own is still caught.
#
# Requires: bash, git, and one JSON tool: jq (preferred) or python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

json_escape() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$1" | jq -Rs .
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json, sys; sys.stdout.write(json.dumps(sys.argv[1]))' "$1"
  else
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e ':a;N;$!ba;s/\n/\\n/g' | sed -e 's/^/"/' -e 's/$/"/'
  fi
}

# Extracts a top-level string field from tool_input in the hook JSON,
# trying jq first, then python3, then failing (empty) if neither is
# available.
json_field() {
  local field="$1" payload="$2"
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$payload" | jq -r --arg f "$field" '.tool_input[$f] // empty'
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
field = sys.argv[1]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
value = (data.get("tool_input") or {}).get(field)
if isinstance(value, str):
    sys.stdout.write(value)
' "$field" <<<"$payload"
  fi
}

emit_block() {
  # Dual-signal so this works across hook runtimes: Devin CLI reads the
  # top-level "decision"/"reason" JSON on stdout; Claude Code's PreToolUse
  # decision schema is different (hookSpecificOutput.permissionDecision),
  # so our stdout JSON won't validate there and it falls back to stderr
  # text as the blocking reason (see Claude Code hooks reference, "Exit
  # code 2"). Printing the reason to both covers both runtimes.
  local reason="$1"
  printf '%s\n' "$reason" >&2
  printf '{"decision":"block","reason":%s}\n' "$(json_escape "$reason")"
}

payload="$(cat)"

if ! command -v jq >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
  # Fail open: with neither jq nor python3 we can't safely parse the
  # event, and we'd rather not block all tool use over a missing
  # dependency. This is logged to stderr so it's visible in debug logs.
  echo "validate-tool-use.sh: neither jq nor python3 found; skipping safety check." >&2
  exit 0
fi

command_str="$(json_field "command" "$payload")"
workdir="$(json_field "workdir" "$payload")"

# Nothing to inspect (not a shell command, or empty command) — allow.
[[ -z "$command_str" ]] && exit 0

repo_dir="${workdir:-$PWD}"

# --- Load protected branches from .ai-dlc/ai-dlc-config.yaml (same
# convention as scripts/workspace/validate-worktree.sh) ------------------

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
  local raw="$1"
  raw="${raw#\[}"
  raw="${raw%\]}"
  [[ -z "${raw//[[:space:]]/}" ]] && return 0
  IFS=',' read -ra items <<<"$raw"
  for item in "${items[@]}"; do
    printf '%s\n' "$item" | trim_yaml_value
  done
}

# Resolve the *main* repo root (not just this worktree's own top-level
# directory — .ai-dlc/ only exists in the main checkout, not per-worktree)
# via git-common-dir, same convention as clean-worktree.sh/validate-worktree.sh.
main_repo_root="$(git -C "$repo_dir" rev-parse --git-common-dir 2>/dev/null)"
if [[ -n "$main_repo_root" ]]; then
  main_repo_root="$(cd "$main_repo_root/.." && pwd)"
else
  main_repo_root="$repo_dir"
fi
if [[ -f "$main_repo_root/.ai-dlc/ai-dlc-config.yaml" ]]; then
  config_path="$main_repo_root/.ai-dlc/ai-dlc-config.yaml"
else
  config_path="$main_repo_root/ai-dlc-config.yaml"
fi
protected_raw="$(read_workspace_field "$config_path" "protectedBranches" || true)"
mapfile -t protected_branches < <(
  if [[ -n "$protected_raw" ]]; then
    read_flow_list "$protected_raw"
  else
    printf 'main\nmaster\n'
  fi
)

is_protected_branch() {
  local branch="$1"
  local p
  for p in "${protected_branches[@]}"; do
    [[ -n "$p" && "$branch" == "$p" ]] && return 0
  done
  return 1
}

current_branch() {
  git -C "$repo_dir" branch --show-current 2>/dev/null || true
}

# --- Split the command into subcommands on &&, ||, ; --------------------

mapfile -t statements < <(printf '%s' "$command_str" | sed -E 's/(&&|\|\||;)/\n/g')

# --- Inspect each subcommand for a git invocation ------------------------

for stmt in "${statements[@]}"; do
  read -ra tokens <<<"$stmt"
  [[ "${#tokens[@]}" -eq 0 ]] && continue

  # Skip a leading `sudo` and simple VAR=value env assignments.
  idx=0
  while [[ $idx -lt ${#tokens[@]} ]]; do
    tok="${tokens[$idx]}"
    if [[ "$tok" == "sudo" || "$tok" =~ ^[A-Za-z_][A-Za-z0-9_]*=.*$ ]]; then
      idx=$((idx + 1))
      continue
    fi
    break
  done

  [[ "${tokens[$idx]:-}" == "git" ]] || continue
  subcommand="${tokens[$((idx + 1))]:-}"
  args=("${tokens[@]:$((idx + 2))}")

  case "$subcommand" in
    push)
      has_force=0
      has_force_with_lease=0
      delete_target=""
      prev=""
      for t in "${args[@]}"; do
        case "$t" in
          --force) has_force=1 ;;
          --force-with-lease*) has_force_with_lease=1 ;;
          -f) has_force=1 ;;
          --delete) : ;; # branch name follows in a later token
          :*) delete_target="${t#:}" ;;
        esac
        if [[ "$prev" == "--delete" ]]; then
          delete_target="$t"
        fi
        prev="$t"
      done

      if [[ "$has_force" -eq 1 && "$has_force_with_lease" -eq 0 ]]; then
        emit_block "Blocked: 'git push --force' (or -f) is not allowed. Use a normal push, or --force-with-lease if a force push is truly needed."
        exit 2
      fi
      if [[ -n "$delete_target" ]] && is_protected_branch "$delete_target"; then
        emit_block "Blocked: deleting protected branch '$delete_target' via 'git push' is not allowed."
        exit 2
      fi
      ;;

    reset)
      for t in "${args[@]}"; do
        if [[ "$t" == "--hard" ]]; then
          emit_block "Blocked: 'git reset --hard' discards uncommitted work and is not allowed."
          exit 2
        fi
      done
      ;;

    clean)
      force=0
      for t in "${args[@]}"; do
        case "$t" in
          --force) force=1 ;;
          -[a-zA-Z]*)
            [[ "$t" == -*f* ]] && force=1
            ;;
        esac
      done
      if [[ "$force" -eq 1 ]]; then
        emit_block "Blocked: 'git clean' with a force flag permanently deletes untracked files/directories and is not allowed."
        exit 2
      fi
      ;;

    worktree)
      if [[ "${args[0]:-}" == "remove" ]]; then
        emit_block "Blocked: manual 'git worktree remove' is not allowed. Use scripts/workspace/clean-worktree.sh instead."
        exit 2
      fi
      ;;

    branch)
      delete_flag=0
      branch_name=""
      for t in "${args[@]}"; do
        case "$t" in
          -d|-D|--delete) delete_flag=1 ;;
          -*) : ;;
          *) [[ -z "$branch_name" ]] && branch_name="$t" ;;
        esac
      done
      if [[ "$delete_flag" -eq 1 && -n "$branch_name" ]] && is_protected_branch "$branch_name"; then
        emit_block "Blocked: deleting protected branch '$branch_name' is not allowed."
        exit 2
      fi
      ;;

    commit)
      branch="$(current_branch)"
      if [[ -n "$branch" ]] && is_protected_branch "$branch"; then
        emit_block "Blocked: direct commits to protected branch '$branch' are not allowed. Work in a ticket worktree/branch instead."
        exit 2
      fi
      ;;

    *)
      : # any other git subcommand is allowed
      ;;
  esac
done

exit 0
