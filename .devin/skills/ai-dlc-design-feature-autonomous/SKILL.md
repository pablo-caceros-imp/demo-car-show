---
name: ai-dlc-design-feature-autonomous
description: Use this skill when the user wants a new software feature designed autonomously, without reviewing or approving the plan first. It delegates to the architect agent, which explores the codebase on its own, refines the requirement, generates the OpenSpec change (proposal, specs, design, tasks), and then hands the completed plan to the AI-DLC orchestrator. Do not use when the user wants to review or iterate on the plan before implementation — use ai-dlc-design-feature instead — or for direct implementation.
compatibility: Requires OpenSpec CLI, the openspec-explore and openspec-propose skills, and a runtime capable of spawning the project's architect and orchestrator agents.
metadata:
  version: "1.0"
---

# AI-DLC Design Feature (Autonomous)

Turn a single feature requirement into a complete OpenSpec change without a
human planning loop, then hand it to the `orchestrator` agent.

This skill owns delegation and verification. The `architect` agent owns the
design work; the OpenSpec skills own artifact creation. Do not reproduce either.

## When to use this instead of `ai-dlc-design-feature`

Use this skill when the user accepted the autonomous option, or asked for the
feature to be designed and implemented without a review step.

Use `ai-dlc-design-feature` instead whenever the user wants to see, refine, or
approve the plan before implementation.

## Autonomy boundary

The user's requirement is the only planning input. There is no plan approval
gate, and no clarifying-question loop with the user.

Interrupt the user only when the architect reports `BLOCKED`. Everything else —
scope calls, architecture, technology choices, task breakdown — is decided by
the architect from the requirement and the codebase.

Do not:

- implement application code
- invoke `openspec-apply-change`
- create worktrees, branches, or PRs
- create a work item on the task manager
- ask the user to review or approve the generated plan

## Workflow

```text
+-----------------------------------+
| ai-dlc-design-feature-autonomous  |
+-----------------+-----------------+
                  |
                  v
+-----------------------------------+
| derive OpenSpec change name/path  |
+-----------------+-----------------+
                  |
                  v
+-----------------------------------+
|          architect agent          |
|  explore codebase                 |
|  openspec-explore  (self-refine)  |
|  openspec-propose  (artifacts)    |
+-----------------+-----------------+
                  |
        PLANNING_COMPLETE / BLOCKED
                  |
                  v
+-----------------------------------+
| validate result + verify with     |
| openspec status                   |
+--------+---------------+----------+
         |               |
     BLOCKED         verified
         |               |
         v               v
+----------------+  +-----------------------+
| surface to     |  | report plan summary   |
| user, then     |  +-----------+-----------+
| re-spawn       |              |
+----------------+              v
                     +-----------------------+
                     |     orchestrator      |
                     +-----------------------+
```

Progress:

- [ ] Step 1: Derive the change name and path
- [ ] Step 2: Spawn the architect
- [ ] Step 3: Validate the architect's result
- [ ] Step 4: Verify the artifacts independently
- [ ] Step 5: Report the plan
- [ ] Step 6: Hand off to the orchestrator

---

## Step 1: Derive the change name and path

Derive a concise kebab-case change name from the requirement's intent, and
resolve it to the project's OpenSpec change path (normally
`openspec/changes/<change-name>`).

Examples:

- "Add dark mode to the application" → `add-dark-mode`
- "Allow users to reset forgotten passwords" → `add-password-reset`
- "Support CSV exports for reports" → `add-report-csv-export`
- "Improve checkout validation" → `improve-checkout-validation`

Check whether a change already exists at that path. If it does, keep the name
and tell the architect to continue it with `openspec-update-change` instead of
`openspec-propose`.

Keep the name stable for the rest of the workflow, including across re-spawns.

Do not create the change directory or any artifact yourself.

---

## Step 2: Spawn the architect

Spawn the project's `architect` agent using the runtime's native agent
mechanism. Do not perform the design inline, and do not spawn more than one
architect at a time for the same change.

Give it this briefing:

```text
Design an OpenSpec change autonomously. No human is available for planning
questions.

Requirement:
<the user's requirement, verbatim, plus any relevant conversation context>

OpenSpec change name: <change-name>
OpenSpec change path: <change-path>
Existing change at that path: <yes | no>

Work in this order:

1. Explore the codebase yourself and identify the files, modules, conventions,
   and integration points this requirement touches. Base the design on what the
   repository actually does, not on assumptions.
2. Use the `openspec-explore` skill to refine the requirement into a coherent,
   unambiguous feature definition. Answer its questions yourself from the
   requirement and your codebase findings — do not ask the user.
3. Use `openspec-propose` (or `openspec-update-change` if the change already
   exists) to create every artifact the configured OpenSpec schema requires.
   Do not hand-write artifacts outside that flow.

Constraints:
- Planning only. Do not implement code and do not start openspec-apply-change.
- Do not contact the orchestrator or decide any lifecycle state.
- Record scope decisions you made on the user's behalf in the proposal or
  design, so they are reviewable later.
- Report BLOCKED only for an ambiguity that cannot be resolved from the
  requirement or the codebase and that would materially change the feature.

End your response with exactly one fenced json block matching the architect
result contract defined by the `architect` agent, and nothing after it.
```

The architect may spawn the `researcher` itself for a specific unknown. Do not
spawn one yourself, and do not create a work item or any workflow state — the
orchestrator does both, after the handoff.

---

## Step 3: Validate the architect's result

The architect's final response must end with exactly one fenced `json` block
containing `result` of `PLANNING_COMPLETE` or `BLOCKED`.

Validate it with `.ai-dlc/scripts/workflow/agent-result.sh --role architect`. It prints
`NONE` for a valid architect result — planning drives no lifecycle transition,
because no work item exists yet.

If the result is missing, malformed, or rejected, ask the architect to re-state
it in the correct shape. Never interpret its prose to guess the outcome.

### On `BLOCKED`

Surface the `blockingReason` to the user in one short message and ask only the
question that unblocks the design:

```text
The architect needs one decision before it can finish the plan:

<blockingReason>

How would you like to proceed?
```

When the user answers, re-spawn the architect with the same change name, the
original requirement, the user's answer, and an instruction to continue the
existing change with `openspec-update-change`.

Do not expand this into a general plan review.

---

## Step 4: Verify the artifacts independently

Do not trust `PLANNING_COMPLETE` on its own.

Run `openspec status --change "<change-name>" --json` and confirm every artifact
in the required set is `done` or legitimately `skipped`.

If artifacts are missing or generation failed, re-spawn the architect with the
specific gap instead of continuing. Never present an incomplete plan as
implementation-ready, and never hand an incomplete change to the orchestrator.

The configured OpenSpec schema is the source of truth for which artifacts are
required. Do not assume it is exactly proposal/specs/design/tasks.

---

## Step 5: Report the plan

Read the generated artifacts and give the user a short summary. This is a
report, not a review gate — do not wait for a response before Step 6.

```text
## Feature plan: `<change-name>` (autonomous)

**What is being built**
<two or three sentences from the proposal>

**Key design decisions**
<the decisions the architect made on the user's behalf, including any scope
calls it resolved autonomously>

**Implementation tasks**
<the major task groups or phases>

**Artifacts**
- Proposal: <resolved-path>
- Specs: <resolved-path-or-paths>
- Design: <resolved-path>
- Tasks: <resolved-path>

Handing this to the orchestrator to implement.
```

List only artifacts that actually exist.

---

## Step 6: Hand off to the orchestrator

Delegate to the project's `orchestrator` agent using the runtime's native agent
mechanism, in the same turn as the report.

```text
Planning is complete. Take this change through implementation.

Change: <change-name>
Change location: <change-root>

Planning artifacts:
- Proposal: <proposal-path>
- Specs: <spec-paths>
- Design: <design-path>
- Tasks: <tasks-path>

This change was planned autonomously by the architect via
ai-dlc-design-feature-autonomous. The architect reported PLANNING_COMPLETE and
`openspec status` confirmed the required artifacts.

There is no work item and no workflow state yet — creating both is your first
step. Planning does not need to be redone. Follow your orchestrator
instructions and use the OpenSpec artifacts as the source of truth.
```

The orchestrator writes the work item from these artifacts, so do not create
one here.

The orchestrator owns everything after this point, including its own
verification and every lifecycle transition.

---

## Gotchas

- The user's requirement authorizes the whole autonomous flow. Do not add an
  approval gate — that is what `ai-dlc-design-feature` is for.
- `openspec-explore` is used by the architect to refine the requirement against
  the codebase, not to interview the user. A skill that starts asking the user
  questions has left the autonomous workflow.
- Do not activate `openspec-explore` or `openspec-propose` yourself. The
  architect activates them inside its own session, so the exploration context
  stays out of this conversation.
- The architect never calls the orchestrator and never sets a lifecycle state.
  This skill owns the handoff; the orchestrator owns the state machine.
- On a re-spawn after `BLOCKED` or a partial run, the change directory already
  exists — `openspec-update-change`, not `openspec-propose`.
- Keep the change name stable across re-spawns, or you will end up with two
  half-finished changes.
- `PLANNING_COMPLETE` is a claim, not evidence. `openspec status` decides.
- A `BLOCKED` result is not an invitation to design the feature yourself.
  Get the one decision from the user and send it back to the architect.
- If the requirement turns out to describe several independent features, let the
  architect scope one coherent change and say so in the summary rather than
  silently planning all of them.
