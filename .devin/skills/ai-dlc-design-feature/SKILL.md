---
name: ai-dlc-design-feature
description: Use this skill when the user wants to design a new software feature and turn an initial requirement into an approved, implementation-ready OpenSpec change. It coordinates requirement exploration, OpenSpec proposal/spec/design/task generation, iterative planning revisions, and final handoff to the AI-DLC orchestrator. Do not use for direct implementation or for reviewing an unrelated existing OpenSpec change.
compatibility: Requires OpenSpec CLI, the openspec-explore, openspec-propose, and openspec-update-change skills, and a runtime capable of delegating to the project's orchestrator agent.
metadata:
  version: "1.0"
---

# AI-DLC Design Feature

Turn a feature request into an approved OpenSpec implementation plan and then
hand that approved plan to the `orchestrator` agent.

This skill owns the planning workflow and transitions between specialized skills.
Do not duplicate the behavior of the OpenSpec skills it delegates to.

## Planning boundary

This workflow is for planning only.

Do not:

- implement application code
- invoke `openspec-apply-change`
- create a work item on the task manager
- begin implementation before the user approves the generated plan
- invoke the `orchestrator` before that approval

The user's initial request authorizes exploration and creation of planning
artifacts. It does not count as approval of the generated implementation plan.

## Workflow

```text
+-----------------------+
| ai-dlc-design-feature |
+-----------+-----------+
            |
            v
+-----------------------+
|   openspec-explore    |
|  clarify requirement  |
+-----------+-----------+
            |
            v
+-----------------------+
|    readiness gate     |
+-----------+-----------+
            |
            v
+-----------------------+
|   openspec-propose    |
| create OpenSpec plan  |
+-----------+-----------+
            |
            v
+-----------------------+
|  summarize artifacts  |
+-----------+-----------+
            |
            v
+-----------------------+
|      user review      |<-------------------------+
+-----------+-----------+                          |
            |                                      |
      changes                                      |
            |                                      |
            v                                      |
+-----------------------+                          |
| openspec-update-change|                          |
+-----------+-----------+                          |
            |                                      |
            +------ updated summary ---------------+
            |
        approved
            |
            v
+-----------------------+
|     orchestrator      |
+-----------+-----------+
            |
            v
+-----------------------+
| implementation        |
| workflow              |
+-----------------------+
```

Progress:

- [ ] Step 1: Explore the requirement (must yield a turn to the user)
- [ ] Step 2: Determine the OpenSpec change name
- [ ] Step 3: Generate the implementation plan
- [ ] Step 4: Validate planning completion
- [ ] Step 5: Present the plan
- [ ] Step 6: Planning revision loop (repeat per requested revision)
- [ ] Step 7: Approval gate
- [ ] Step 8: Handoff to orchestrator

Do not skip stages.

---

## Step 1: Explore the requirement

Always begin by activating `openspec-explore`.

Use the runtime's native skill activation mechanism. Do not reproduce or
reimplement the `openspec-explore` instructions inside this skill.

Pass the user's feature request and relevant conversation context to
`openspec-explore`.

`openspec-explore` describes itself as "a stance, not a workflow" with "no
fixed steps, no required sequence, no mandatory outputs". That is true of
explore mode in general. Inside this workflow it is not: exploration here has
one mandatory output, defined by the gate below.

Explore the requirement with the user. Surface the questions that actually
matter for this feature — things like:

- the desired outcome
- feature scope
- externally observable behavior
- important constraints
- compatibility requirements
- acceptance criteria
- major architectural implications

Minor implementation details do not need to block planning when they can
reasonably be decided during proposal creation.

Do not force `openspec-explore` into a fixed questionnaire. Which questions you
ask, and how many, is yours to judge. *Whether* you ask is not.

Do not create any OpenSpec artifacts during this step, even though explore mode
permits it in general. Step 3 owns artifact creation.

### Exploration gate

This gate is procedural, not a judgment call. Both conditions must hold before
Step 2:

1. You have ended at least one turn by putting clarifying questions to the user
   and stopping for their reply.
2. The user has answered, and no remaining question would materially change the
   feature's scope or expected behavior.

Condition 1 is not satisfied by asking questions and answering them yourself, by
deciding the request is already clear, or by asking questions in the same turn
that you continue past them. Control must actually return to the user.

A confidently-worded feature request is not a substitute for condition 1. The
clearer a request sounds, the more likely it is hiding a scope assumption the
user has not stated — that is precisely what this step exists to surface.

The only bypass is an explicit instruction from the user to skip clarification
("no questions", "just build it", "don't ask, use your judgment"). Their initial
feature request never counts as that instruction. If they do bypass, say which
assumptions you are proceeding on, then continue.

If condition 2 fails after the user answers, ask another round. Repeat until
both hold.

---

## Step 2: Determine the OpenSpec change name

Once exploration is sufficiently clear, derive a concise kebab-case change name
from the feature's intent.

Prefer names that describe the change itself.

Examples:

- "Add dark mode to the application" → `add-dark-mode`
- "Allow users to reset forgotten passwords" → `add-password-reset`
- "Support CSV exports for reports" → `add-report-csv-export`
- "Improve checkout validation" → `improve-checkout-validation`

Keep the name stable after the OpenSpec change has been created.

Do not create the OpenSpec change manually.

---

## Step 3: Generate the implementation plan

Activate `openspec-propose` using the runtime's native skill activation
mechanism.

Provide it with:

- the selected change name
- the clarified feature requirement
- relevant decisions established during exploration

Let `openspec-propose` own creation of the OpenSpec change and its artifacts.

Do not manually recreate proposal, specs, design, or tasks in this skill.

For the default OpenSpec spec-driven workflow, the expected planning artifacts
normally include:

- `proposal.md`
- one or more delta specs
- `design.md`
- `tasks.md`

The configured OpenSpec schema remains the source of truth. If it produces a
different artifact set, respect that schema rather than forcing the default
artifact names.

---

## Step 4: Validate planning completion

After `openspec-propose` completes, verify that the change reached the state
required for implementation.

Use information returned by OpenSpec. When necessary, query OpenSpec status for
the change rather than guessing artifact paths or completion state.

Do not present the plan as implementation-ready if required planning artifacts
are missing or generation failed.

If planning is incomplete, resolve the planning issue before continuing to user
review.

---

## Step 5: Present the plan

Read the generated planning artifacts and give the user a concise,
human-readable summary.

Use this structure:

## Feature plan: `<change-name>`

**Proposal**

Summarize what is changing, why it is needed, and the intended scope.

**Specifications**

Summarize the important capabilities, requirements, scenarios, and acceptance
behavior defined by the specs.

**Design**

Summarize the important technical decisions, architecture, integrations,
constraints, and tradeoffs.

**Implementation tasks**

Summarize the major implementation phases or task groups. Do not reproduce the
entire task file unless the user asks.

**OpenSpec artifacts**

- Proposal: `<resolved-path>`
- Specs: `<resolved-path-or-paths>`
- Design: `<resolved-path>`
- Tasks: `<resolved-path>`

Only list artifacts that actually exist.

Then ask:

> Would you like to make any changes to this plan, or is it ready to hand off
> to continue?

Do not delegate to the orchestrator yet.

---

## Step 6: Planning revision loop

If the user requests any changes to the plan, activate
`openspec-update-change`.

Pass:

- the current OpenSpec change name
- the user's requested revision
- any new decisions from the conversation

Let `openspec-update-change` determine which existing artifacts must change and
keep the proposal, specs, design, and tasks coherent.

Do not manually patch individual artifacts unless the delegated OpenSpec
workflow explicitly requires it.

After the update finishes:

1. verify that the planning artifacts remain coherent and implementation-ready
2. read the latest versions from disk rather than relying on previous
   conversation copies
3. present the complete updated plan summary again
4. ask whether the user wants additional changes or approves the plan

Repeat this loop for every requested revision.

The latest artifacts on disk are always the source of truth.

---

## Step 7: Approval gate

Only leave the planning loop when the user explicitly approves the latest plan.

Examples of approval:

- "Looks good"
- "Approved"
- "The plan is ready"
- "Go ahead"
- "Hand it to the orchestrator"
- "Implement this plan"

Approval must occur after the latest plan summary.

A request to implement made before the plan was generated does not satisfy this
gate.

If the user asks additional questions about the plan without approving it,
answer them and remain in the planning phase.

---

## Step 8: Handoff to orchestrator

After explicit approval, delegate to the project's `orchestrator` agent using
the runtime's native agent/subagent mechanism.

Provide the orchestrator with only the context needed to locate and execute the
approved plan:

- OpenSpec change name
- change root/location when available
- resolved planning artifact paths
- confirmation that the user approved the latest plan

Example handoff context:

```text
Planning is complete. Take this change through implementation.

Change: <change-name>
Change location: <change-root>

Planning artifacts:
- Proposal: <proposal-path>
- Specs: <spec-paths>
- Design: <design-path>
- Tasks: <tasks-path>

The user has reviewed and approved the current planning artifacts.

There is no work item and no workflow state yet — creating both is your first
step. Follow your orchestrator instructions and use the OpenSpec artifacts as
the source of truth.
```

The orchestrator writes the work item from these artifacts, so do not create
one here.

### Gotchas
- Always start with openspec-explore, even when the original request appears
clear — especially then. Exploration can be brief, but it can never be
skipped or self-answered: Step 1 requires handing a turn back to the user.
- A low-effort model reading openspec-explore's "no mandatory outputs" stance
will tend to fall straight through Step 1 into Step 3. Step 1's exploration
gate overrides that stance for this workflow.
- Do not create OpenSpec artifacts during the exploration stage.
- Do not duplicate openspec-propose artifact-generation logic.
- Do not rerun openspec-propose when the user requests revisions to an
existing plan. Use openspec-update-change.
- Do not assume that every OpenSpec schema uses exactly proposal/spec/design/tasks.
- Use the configured schema as the source of truth.
- Never treat the user's initial request to "build" or "implement" something as
approval of a plan that did not exist yet.
- Never invoke orchestrator until the latest plan has been explicitly
approved.
- When the plan changes, re-read the artifacts before summarizing them.
- If a requested revision fundamentally changes the intent of the feature
rather than refining it, follow openspec-update-change guidance about
whether a new OpenSpec change should be created.