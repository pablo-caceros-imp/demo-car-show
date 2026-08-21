---
name: ai-dlc-start
description: Start the AI-DLC lifecycle for a requirement, from either an existing Jira/task-manager work item or a plain-language requirement. Use when the user wants to kick off a new feature/fix from scratch, e.g. "start work on AIDLC-123" or "implement dark mode for the settings page".
---

# AI-DLC Start

## Goal

Bootstrap a single work item into the Orchestrator's lifecycle state
machine (`agents/orchestrator.md`, `scripts/workspace/orchestration-state.sh`)
and hand off to the Orchestrator, starting at `PLANNING`. This skill only
sets things up — it never implements, designs, or reviews anything itself.

## Entry sources

Exactly one of:
- **A work-item ID** (e.g. `AIDLC-123`) — an existing ticket to pick up.
- **Direct user requirements** (plain language, no ticket yet).

If the user's request is ambiguous about which one they mean, ask before
proceeding — don't guess whether a bare string like "AIDLC-123" is meant
literally as a ticket id or is just part of a description.

This skill can also be invoked internally, at the end of
`ai-dlc-from-openspec`, with a freshly created ticket id *and* an
already-complete OpenSpec change path — that's just the work-item-ID
entry source with the change path pre-resolved (see step 5).

## Steps

1. **Read `.ai-dlc/ai-dlc-config.yaml`.**

2. **Verify task-manager setup is complete** before doing anything else —
   the rest of this flow depends on it (loading ticket context, moving
   statuses, publishing reports/reviews all go through it):
   - `providers.taskManager.type` set → if not, stop and tell the user to
     run `ai-dlc-setup` first.
   - `providers.taskManager.mcpServer` set and connecting → if not, stop
     and tell the user to run `ai-dlc-setup` first.
   - Orientation data present (`providers.taskManager.project` /
     `issueTypes` / `workflow` / `fields`) → if not, stop and tell the
     user to run `ai-dlc-setup` first.
   - Don't attempt to run `ai-dlc-setup`'s work for it inline — direct
     the user to run that skill, then re-invoke `ai-dlc-start`.

3. **Resolve the work item and load its context:**
   - **If a ticket ID was given:** load it via `mcp_call_tool` on
     `providers.taskManager.mcpServer` (title, description, acceptance
     criteria, existing comments, current workflow status, parent/epic).
     This is "the Jira requirement" referenced later.
   - **If direct requirements were given:** use the
     `task-manager-authoring` skill to create the initial work item first
     (confirm the level — Task/Story/Epic — with the user; default to
     Task for a single, well-scoped ask). Do not proceed with an
     un-ticketed requirement — every downstream piece (branch, worktree,
     orchestration state, PR, comments) is keyed on a real ticket id.

4. **Fix the run id.** It is the ticket id, verbatim (e.g. `AIDLC-123`) —
   deterministic, and used as-is by `orchestration-state.sh`,
   `create-worktree.sh`, and every other script from here on. Never
   invent a different id.

5. **Identify or create the corresponding OpenSpec change:**
   - Check `scripts/workspace/orchestration-state.sh get --ticket <id> --json`
     first — if state already exists, this is a **resume**, not a fresh
     start: read its `openSpec.change` and `lifecycle.status`. If
     `lifecycle.status` isn't `PLANNING`, tell the user this ticket is
     already further along (show the state) and ask whether they want to
     resume there instead of restarting planning. Don't silently re-run
     planning over existing progress.
   - If there's no existing state, determine the change path: if the
     caller (e.g. the `ai-dlc-from-openspec` skill) already handed you a
     specific `openspec/changes/<slug>` path, use it as-is — don't
     re-derive a different slug from the ticket title. Otherwise, derive
     a kebab-case slug from the ticket's title, the same way
     `openspec-propose` would (e.g. "Add user authentication" →
     `add-user-auth`).
   - Either way, check whether that path already exists and is already
     complete: run `openspec status --change "<slug>" --json` and see if
     every artifact in the required set (`applyRequires`, transitively
     closed over `requires`) is `done` or legitimately `skipped`. This
     covers both a change handed off already-complete from
     `ai-dlc-from-openspec`, and someone who ran `openspec propose` by
     hand before ever touching ai-dlc.
     - **Already complete**: this is the *known-complete* path — note
       this explicitly for the Orchestrator (it skips
       Researcher/Architect during `PLANNING`; see
       `agents/orchestrator.md`'s `PLANNING phase`).
     - **Missing or incomplete**: this is the *proposed* path — the
       Architect creates or continues the change on disk during
       `PLANNING` (step 7 below); this skill does not create or
       hand-author OpenSpec artifacts itself either way.

6. **Initialize orchestration state and hand off to the Orchestrator:**
   ```
   scripts/workspace/orchestration-state.sh init --ticket <id> --openspec-change openspec/changes/<slug>
   ```
   This sets state to `PLANNING` (a no-op if already initialized — see
   step 5's resume handling). From this point on, continue the session
   as the Orchestrator (`agents/orchestrator.md`), with:
   - the run id
   - the loaded requirement content (from the ticket or the user's direct ask)
   - the OpenSpec change path, and whether step 5 found it *already
     complete* or only *proposed*
   as its starting context for the `PLANNING` phase described there —
   the Orchestrator uses the already-complete/proposed distinction to
   decide whether to spawn the Researcher/Architect at all (see
   `agents/orchestrator.md`'s `PLANNING phase`).

## Output

- Orchestration state initialized (or confirmed) for the ticket, at `PLANNING`.
- The requirement content loaded and ready to hand to the Researcher/Architect
  (or, if the change was already complete, straight to the Orchestrator's
  completeness verification, skipping both).
- An OpenSpec change path identified for the ticket, flagged as
  already-complete or still-proposed.
- Control handed to the Orchestrator to drive `PLANNING` onward.

## Guardrails

- Never fabricate a ticket id, or proceed with an un-ticketed requirement
  past step 3.
- Never skip the task-manager verification in step 2, even if it seems
  already configured from memory — check `.ai-dlc/ai-dlc-config.yaml` fresh.
- Never create OpenSpec artifacts or start implementation from this
  skill — it only bootstraps state and hands off; see
  `agents/orchestrator.md`'s `PLANNING` phase for what happens next.
  Step 5's `openspec status` check is detection, not authoring — it
  only reads what's already on disk.
- On resume (existing, non-`PLANNING` state), never restart planning
  without the user's explicit go-ahead.
