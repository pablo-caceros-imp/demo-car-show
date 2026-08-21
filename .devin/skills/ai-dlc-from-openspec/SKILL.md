---
name: ai-dlc-from-openspec
description: Start planning a plain-language requirement with OpenSpec directly, before any ticket exists, then automatically create the ticket and hand off into the normal ai-dlc-start/Orchestrator lifecycle once the change is complete. Use when the user wants to spec something out first ("let's spec out dark mode before we file anything") rather than starting from an existing or freshly-authored ticket.
---

# AI-DLC From OpenSpec

## Goal

Let a requirement be planned with OpenSpec *before* a task-manager ticket
exists, then seamlessly continue into the same lifecycle `ai-dlc-start`
drives — without duplicating any of `ai-dlc-start`'s or the
Orchestrator's logic. This skill only owns the "plan first, ticket
later" part; everything from ticket creation onward is `ai-dlc-start`'s
job, invoked internally at the end.

## Entry source

Plain-language requirements only, with **no ticket yet**. If the user
already has a ticket (or wants one created upfront), send them to
`ai-dlc-start` directly instead — this skill exists specifically for the
"spec it out before filing anything" ordering.

## Steps

1. **Derive a kebab-case slug** from the requirement, the same way
   `ai-dlc-start` step 5 would (e.g. "Add dark mode to settings" →
   `add-dark-mode`). This fixes the OpenSpec change path,
   `openspec/changes/<slug>`, for the rest of this flow.

2. **Enter the `openspec-explore` skill/stance** against that path. This
   is a conversational loop, not a one-shot call — let the user think
   out loud, question assumptions, and iterate on the requirement itself
   before anything is formalized. No change directory or artifacts need
   to exist yet.

   As the requirement solidifies, follow `openspec-explore`'s own
   capture logic to turn insights into OpenSpec artifacts incrementally
   (scaffolding the change on first capture, then writing/updating
   `proposal.md`, `specs/<capability-path>/spec.md`, `design.md`,
   `tasks.md` as decisions crystallize) — do not separately invoke
   `openspec-propose`. Keep exploring and capturing for as long as the
   user wants; do not rush to step 3 just because a first draft exists.

3. **Gate on completeness only** — once the user is done iterating (or
   says so), run `openspec status --change "<slug>" --json` and confirm
   every artifact in the required set (`applyRequires`, transitively
   closed over `requires`) is `done` or legitimately `skipped`. This
   check alone is sufficient to proceed — no separate human
   "yes, create the ticket" confirmation gate. If anything required is
   missing, go back to step 2; don't create a ticket for an incomplete
   change.

4. **Create the ticket** via the `task-manager-authoring` skill (which
   delegates to `jira-work-item-authoring` etc. per
   `providers.taskManager.type`), seeding the standard template from the
   completed change:
   - Title: derived from the change's proposal title/summary.
   - Goal / Context / Requirements: drawn from `proposal.md` and
     `design.md`, with Context explicitly citing
     `openspec/changes/<slug>` as the source of truth so nothing gets
     re-derived downstream.
   - Acceptance criteria: drawn from the change's spec delta / tasks.
   Default to a single Task unless the change's scope clearly warrants a
   Story (confirm the level with the user only if genuinely ambiguous —
   same default as `ai-dlc-start` step 3).

5. **Hand off to `ai-dlc-start`**, invoked internally in the same
   session, passing:
   - the newly created ticket id
   - the OpenSpec change path from step 1 (`openspec/changes/<slug>`),
     already known to be complete
   Do not ask the user to separately invoke `ai-dlc-start` themselves —
   this skill's job is to make the transition automatic. From here,
   `ai-dlc-start` step 5 will detect the change already exists and is
   complete (see that skill's updated step 5) and the Orchestrator's
   `PLANNING` phase will skip Researcher/Architect entirely, verify via
   `openspec status`, and transition straight to
   `READY_FOR_IMPLEMENTATION`.

## Output

- A complete OpenSpec change at `openspec/changes/<slug>`, authored
  before any ticket existed.
- A newly created ticket, seeded from that change.
- Control hands to `ai-dlc-start`, which continues the same lifecycle as
  if the ticket had started there — no separate invocation needed from
  the user.

## Guardrails

- Never create the ticket before `openspec status` reports the required
  artifacts complete — an in-progress change is not ready to be filed.
- Never hand-author OpenSpec artifacts outside the `openspec-explore`
  capture workflow, and never start `openspec-apply-change` from here —
  implementation is still the Orchestrator/developer's job, entered only
  through the `ai-dlc-start` handoff in step 5.
- Never skip the internal `ai-dlc-start` handoff and try to drive
  `orchestration-state.sh`/the Orchestrator directly from this skill —
  ticket resolution, task-manager verification, and state
  initialization all stay owned by `ai-dlc-start`.
- If the user already has a ticket in hand, don't use this skill —
  they want `ai-dlc-start` directly (its own PLANNING phase already
  runs the Architect through the same `openspec-propose` workflow, just
  after ticket creation instead of before).
