---
name: ai-dlc
description: Use this skill when the user wants to start, continue, resume, or return to AI-DLC feature work. Check for unfinished AI-DLC work, show what is pending when relevant, and route the user's choice to the orchestrator or to the interactive or autonomous feature-design workflow. Use this as the default entry point for AI-DLC work even when the user does not name a specific sub-skill.
---

# AI-DLC

Act as the entry point for AI-DLC workflows.

## Workflow

```text
+------------------+
|      ai-dlc      |
+--------+---------+
         |
         v
+--------------------------------------------+
|            discover pending work           |
|  workflow state | openspec | task manager  |
+--+--------------+----------+---------------+
   |              |          |
   v              v          v
in flight    planned,    external
(has work    never       ticket, no
 item)       handed off  AI-DLC work
   |              |          |
   v              v          v
+--------+   +---------+  +---------------+
| Orches-|   | design  |  | design skill  |
| trator |   | skill   |  | (ticket is    |
|        |   | resumes |  |  the input)   |
+--------+   +---------+  +---------------+

                new feature
                     |
          +----------+----------+
          |                     |
          v                     v
+----------------------+  +---------------------------+
| ai-dlc-design-feature|  | ai-dlc-design-feature-    |
|     Interactive      |  | autonomous                |
+----------------------+  +---------------------------+
```

Progress:

- [ ] Step 1: Discover pending work from all three sources
- [ ] Step 2: Present what is pending
- [ ] Step 3: Determine what the user wants to do
- [ ] Step 4: Delegate to the appropriate agent or skill

Do not perform planning, architecture, implementation, or review work yourself.

---

## Step 1: Discover pending work

Work can be pending in three different places, because a feature acquires a
work item only once planning is finished and the orchestrator takes over.
Check all three before reporting anything.

**In flight** — has a work item and workflow state:

```
.ai-dlc/scripts/workflow/workflow-list.sh
```

Completed work is already excluded. For each row, the lifecycle status and the
work item id come straight from the listing; resolve the work item's title and
task-manager status through the configured task manager when you need them.

**Planned but never handed off** — an OpenSpec change exists, but no work item
does. This is what a design session that was interrupted leaves behind. Compare
the OpenSpec changes on disk against the `openSpecChange` values in the listing
above; anything unmatched belongs here.

**External** — a work item on the task manager that AI-DLC never created. These
have no OpenSpec change and no workflow state. Only look for these when the
user asks about them or names one; do not enumerate the whole backlog
unprompted.

Use the project's existing persistence and task-manager mechanisms. Do not
create a new state representation in this skill, and never invent a work item
id, a status, or an OpenSpec change name.

## Step 2: Present what is pending

When nothing is pending anywhere:

```text
Welcome! There doesn't seem to be any pending AI-DLC work.

Would you like to start working on a new feature?
```

Otherwise show only the sections that have entries:

```text
Welcome back! Here's what's pending.

In progress
[TICKET-ID] — [Ticket title]
[Task manager name] status: [Task manager status]
AI-DLC status: [AI-DLC status]

Planned, not started
[change-name] — [what it proposes, in a few words]
No work item yet. Planning artifacts: [complete | incomplete]

Would you like to continue one of these, or start something new?
```

Show only what can be reliably determined — if a title or status will not
resolve, leave the field out rather than guessing.

## Step 3: Route the user's choice

### Continue in-flight work

Delegate to the `orchestrator` agent with the work item id. It reads the
persisted state itself and decides how to resume — do not interpret the
lifecycle state or plan the next step yourself.

### Resume planned work

The OpenSpec change exists but planning never finished or was never handed off.
Activate the design skill the user prefers, telling it the existing change name
and path so it continues that change rather than starting a second one.

If the artifacts are already complete, the change needs no further planning —
hand it to the `orchestrator` exactly as a design skill would, noting that no
work item exists yet.

### Start from an external ticket

The user names a work item that AI-DLC did not create. Load its content through
the task manager and pass it to a design skill as the requirement, along with
the existing work item id so the orchestrator adopts that ticket instead of
creating a new one.

### Start a new feature

Ask:

```text
How would you like to design the feature?

1. Interactive — `ai-dlc-design-feature`
   We explore the requirement with you, create the OpenSpec plan, and let you review and refine it before implementation.

2. Autonomous — `ai-dlc-design-feature-autonomous`
   The architect investigates the codebase and independently creates the OpenSpec plan from your requirement.

Which approach would you like to use?
```

Interactive → activate `ai-dlc-design-feature`.
Autonomous → activate `ai-dlc-design-feature-autonomous`.

Pass the user's feature requirement and relevant conversation context to the
selected skill. Do not ask for confirmation again after they have chosen.

### Explicit user intent

Avoid asking questions the user already answered. If they clearly state they
want to continue a particular item, start a new interactive feature, or start a
new autonomous one, route there directly. Still inspect state when needed to
resolve which item they mean, but do not force them through routing questions.

---

## Gotchas

- This skill routes work; it does not perform the work.
- A feature with no work item is not necessarily new work. Check OpenSpec before
  offering to start something the user already planned.
- Do not call OpenSpec skills directly from here. The design skills own that.
- Do not call the architect directly. `ai-dlc-design-feature-autonomous` owns it.
- Do not create a work item. The orchestrator does that, after planning.
- Do not decide how to resume a lifecycle state — the orchestrator owns that.
- Do not assume a specific task-manager provider such as Jira.
- Never invent work item metadata, AI-DLC state, or an OpenSpec change name.
