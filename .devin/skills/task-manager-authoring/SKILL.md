---
name: task-manager-authoring
description: Create epics, stories, and tasks in the project's configured task manager using a standard, agent-friendly template. Use when the user wants to file, draft, or break down work items (epics/stories/tasks) from specs, changes, or requirements.
---

# Task Manager Authoring

## Goal

Create work items (epics, stories, tasks) in the task manager configured for
this project, using a consistent structure that gives both humans and AI
agents enough context to pick up the work without re-deriving it.

## Prerequisites

1. `providers.taskManager.type` is set in `.ai-dlc/ai-dlc-config.yaml`.
   - If not, run `ai-dlc-setup` first.
2. `providers.taskManager.mcpServer` is set and the server connects.
   - If not, run `ai-dlc-setup` first.
3. The target project/board, issue types, and workflow are known via
   `providers.taskManager.project` / `issueTypes` / `workflow` / `fields`
   in `.ai-dlc/ai-dlc-config.yaml`. If any of this is missing, run `ai-dlc-setup`
   first rather than guessing it here.

## Provider-specific authoring

If `providers.taskManager.type` is `jira`, use the **`jira-work-item-authoring`**
skill to do the actual creation instead of hand-authoring the description
and calling `createJiraIssue` directly from here: gather the content per
the standard template below, then hand it to that skill (which validates
it and renders it to Markdown, then builds the MCP call, via
`.ai-dlc/scripts/task-manager/jira/create-work-item.sh`). It also documents which
Markdown constructs map cleanly to Jira's ADF and which need raw ADF —
don't re-derive that here. For other providers, continue with the steps
below.

## Item types

Pick the right granularity — don't skip levels:

- **Epic**: multi-week body of work, groups several stories.
- **Story**: a slice of user-visible value, deliverable in days.
- **Task**: a single actionable, technical unit of work, typically < 1 day,
  usually a child of a story (or of an epic for pure tech work).

## Standard template

Use this same structure for **every** item type (Epic, Story, Task) — only
the granularity and level of detail scale with the item type. Map sections
onto the provider's native fields (title, description, labels, priority,
parent link, issue links, etc.) where a native field exists; don't just dump
everything into a single free-text description if the provider has
structured fields for it.

```
Title: <concise outcome-oriented name>

## Goal
<One sentence: the outcome + who it's for. Framed as a capability, not a
task. E.g. "So the owner can see live project status, the home screen
must …">

## Context
<Where this fits, the ground truth to build on: relevant spec/design IDs,
the existing components/APIs it reuses, the parent epic/story. Prevents
re-discovery.>

## Requirements
<What to build — the concrete behaviors/changes, referencing the source of
truth.>

## Scope & Constraints
<Boundaries: what's explicitly IN, what's OUT (non-goals), and hard rules
(tokens only, no new deps, match existing patterns, one behavior per task).>

## Acceptance criteria
<A numbered checklist (ac1, ac2, …) — each an independently verifiable
condition, the bar the reviewer gates on. Always includes:
  - the functional criteria (built + wired to real data, matches the
    mockup/spec)
  - a FAST-VERIFY criterion (analyzer 0 errors + targeted tests, coverage
    floor)
  - a DELIVERY-REPORT criterion (cite the spec/mockup IDs + commands +
    duration)>

## Test notes
<How to verify — specific commands, the device/viewport, what "done" looks
like.>

## Depends on
<Prerequisite tickets — wire these as real dependency EDGES via the
provider's native issue-link feature (not just prose), so ordering is
enforced automatically.>
```

Granularity guidance per item type:

- **Epic**: Goal is the multi-week outcome; Requirements/Scope stay at
  capability level; Acceptance criteria are epic-level success criteria;
  Depends on links other epics if any.
- **Story**: Goal is the user-visible capability; Context includes the
  parent epic; Acceptance criteria are testable, user-facing conditions;
  Depends on links prerequisite stories/tasks.
- **Task**: Goal is the single concrete deliverable; Requirements are
  technical steps; Test notes list exact commands; Depends on links
  prerequisite tasks and the parent story is set via the native parent
  link, not in this section.

## Steps

1. Confirm prerequisites above; resolve any missing piece before creating
   anything.
2. Gather the content for the item(s) from the user's request, the
   conversation, specs, or OpenSpec changes already in the repo. Fill in the
   standard template above. Never leave "Context" or "Requirements" empty —
   even for items a human will pick up, a future agent may need it.
3. Use the persisted `issueTypes`, `workflow`, and `fields` from
   `providers.taskManager` (from `ai-dlc-setup`'s orientation stage) plus
   the MCP server's create-item tool schema (`mcp_list_tools`) to map the template
   sections onto native fields (issue type, epic/parent link, labels,
   priority). Put anything without a native field into the description in
   the same structure as the template (headers, bullets, checklists). If
   the provider is `jira`, delegate this and the remaining creation steps
   to `jira-work-item-authoring` instead of doing it inline.
4. For more than one item, show the user a short preview (titles + one-line
   summaries) and get confirmation before creating them, especially for
   bulk creation.
5. Create the item(s) via `mcp_call_tool` on `providers.taskManager.mcpServer`.
   Create parents before children so you can link them (e.g. create the
   epic, then create stories with the epic as parent).
6. If the provider supports native linking (epic link, parent issue), use
   it instead of only mentioning the relationship in text.
7. Wire the "Depends on" section as real dependency edges, not just prose:
   use the provider's native issue-link tool (e.g. Jira's `createIssueLink`
   with a "Blocks"/"is blocked by" link type — check `getIssueLinkTypes`
   for the exact name) to link each prerequisite ticket after all items in
   the chain exist. This makes ordering enforceable, not just documented.
8. Report back the created item ids/keys and URLs, grouped by
   epic → story → task, and note which dependency edges were created.

## Output

- Created work item(s) in the configured task manager, each following the
  standard template structure with populated Goal/Context/Requirements
  sections.
- Parent/child links and "Depends on" links set natively where supported.
- A summary to the user listing each created item's id/key and URL.

## Guardrails

- Don't guess the target project/board id — ask if it isn't already known.
- Every item must include enough context for an agent to start work without
  re-reading the whole conversation history.
- Keep granularity honest: split oversized stories/tasks rather than
  cramming multiple deliverables into one item.
- Preview before bulk-creating; don't silently create many items at once.
- Prefer the provider's native structured fields over free-text when both
  are available.
- Never leave "Depends on" as text-only prose if the provider supports
  native issue links — wire the real edge.
