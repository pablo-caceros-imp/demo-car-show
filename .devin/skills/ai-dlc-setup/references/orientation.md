# Stage 3: Orientation

Part of the `ai-dlc-setup` skill — see `../SKILL.md` for when to run this
stage versus Recon or Connect.

## Goal

Identify the concrete board/project, issue types, workflow states, and
linking fields the task manager uses for this repository, and persist them
across `.ai-dlc/ai-dlc-config.yaml` (scalars) and
`.ai-dlc/ai-dlc-config.json` (collections) so other skills (e.g.
`task-manager-authoring`) don't have to re-discover them on every run.

## Prerequisites

1. `providers.taskManager.type` is set. If not, go back to `../SKILL.md`
   and run `recon.md` first.
2. `providers.taskManager.mcpServer` is set and connects. If not, run
   `connect.md` first.

## Steps

1. Read both `.ai-dlc/ai-dlc-config.yaml` and `.ai-dlc/ai-dlc-config.json`.
   Check whether orientation data already exists — `project`/`fields`
   under `providers.taskManager` in the YAML, and `issueTypes`/`statuses`/
   `statusByLifecycle` under `taskManager` in the JSON (see Output below).
   - If it already exists:
     - Do not overwrite it silently.
     - Report the persisted values.
     - Ask before re-running discovery (e.g. if the user suspects it's
       stale or wrong).
     - Otherwise stop here.

2. Discover available tools on `providers.taskManager.mcpServer`
   (`mcp_list_tools`) for listing projects/boards/workspaces, issue types,
   workflow statuses, and fields (names vary by provider, e.g. Jira
   "projects"/"issue types"/"statuses", Linear "teams"/"workflow states",
   Trello "boards"/"lists").

3. Identify the target project/board:
   - Look for evidence in the repo first: issue keys or board/project
     references in commit messages (`git log`), branch names, README,
     PR templates, or existing config — this can make the choice
     confident without asking.
   - Otherwise, call the list-projects/boards tool and show the options.
   - If exactly one project/board is confidently implicated by repo
     evidence, propose it to the user for confirmation rather than
     silently assuming — task manager instances commonly host many
     projects.
   - If ambiguous, ask the user to pick. Do not guess.

4. Once the project/board is selected, discover:
   - **Issue types** available in it (e.g. Epic, Story, Task, Bug).
   - **Workflow states** (e.g. To Do, In Progress, In Review, Done) —
     note if these differ per issue type.
   - **Linking/parent fields** needed to connect epics → stories → tasks
     (e.g. Jira's "Epic Link"/parent field, Linear's project/parent
     relation, Trello's checklist or linked-card convention).
   - Any other field required to create a valid issue (e.g. a mandatory
     custom field) — note it, don't try to guess a value for it.

5. Build the **`statusByLifecycle` mapping**: read `lifecycle.states` from
   `.ai-dlc/ai-dlc-config.json` (the ai-dlc states, e.g.
   `READY_FOR_IMPLEMENTATION`, `IMPLEMENTING`, `COMPLETED` — see
   the `orchestrator` agent definition for what each means) and map every one of them
   to exactly one of the literal workflow status names discovered in
   step 4 (e.g. `To Do`, `In Progress`, `Done`).
   - `BLOCKED` is the one exception: always map it to the literal string
     `INHERIT`, never to a real status name. It's reachable from any
     non-terminal state and always resumes back to that same state, so
     its visible task-manager status should be understood as inherited
     from whichever state it was blocked from, not fixed.
   - If it's not obvious how a state should map (e.g. an unusual
     workflow with more or fewer statuses than the default 3), ask the
     user rather than guessing.

6. Persist the results across the two config files, by shape (see
   Output). Keep it minimal — only fields actually needed by
   authoring/creation flows.
   - **Scalars** (`type`, `mcpServer`, `cloudId`, `project.key`/`name`,
     `fields.*`) go under `providers.taskManager` in
     `.ai-dlc/ai-dlc-config.yaml`.
   - **Collections** (`issueTypes`, `statuses`, `statusByLifecycle`) go
     under `taskManager` in `.ai-dlc/ai-dlc-config.json`, so scripts can
     read them with jq and no YAML parser.
   - Write the JSON with a jq subtree assignment onto the existing file
     (`jq \'.taskManager = $new\' ... > tmp && mv tmp ...`), never by
     rewriting the whole file — the `lifecycle` section next to it is the
     state machine and must survive untouched.

7. Report a short summary: project/board selected, issue types found,
   workflow states found, the persisted `statusByLifecycle` mapping, and
   any mandatory fields the user should be aware of.

8. This is the last stage — once persisted, `ai-dlc-setup` is complete for
   this project.

## Output

`.ai-dlc/ai-dlc-config.yaml` — scalars only:

```yaml
providers:
  taskManager:
    type: <provider-name>
    mcpServer: <mcp-server-name>
    project:
      key: <project/board key or id>
      name: <human-readable name>
    fields:
      epicLink: <field id/name used to link a story to its epic>
      parentLink: <field id/name used to link a task to its parent>
```

`.ai-dlc/ai-dlc-config.json` — the `taskManager` section only, leaving
`lifecycle` untouched:

```json
{
  "taskManager": {
    "issueTypes": ["Epic", "Story", "Task"],
    "statuses": ["To Do", "In Progress", "In Review", "Done"],
    "statusByLifecycle": {
      "READY_FOR_IMPLEMENTATION": "To Do",
      "IMPLEMENTING": "In Progress",
      "READY_FOR_REVIEW": "In Progress",
      "REVIEWING": "In Progress",
      "CHANGES_REQUIRED": "In Progress",
      "READY_TO_MERGE": "In Progress",
      "RESOLVING_CONFLICTS": "In Progress",
      "COMPLETED": "Done",
      "BLOCKED": "INHERIT"
    }
  }
}
```

Every ai-dlc lifecycle state (`lifecycle.states` in the same JSON file)
maps to exactly one literal status name, except `BLOCKED`, which always
maps to the literal string `INHERIT` (see step 5 above).

Exact keys depend on the provider; keep the shape but adapt field names
to what the MCP tools actually expose. `statusByLifecycle` itself is
provider-agnostic in structure (always one entry per `lifecycle.states`
key, valued with a literal status name or `INHERIT`) even though the
status names on the right-hand side vary per provider.

## Guardrails

- Never guess a project/board id without either strong repo evidence or
  explicit user confirmation — task manager instances often host many
  projects/boards.
- Never overwrite existing persisted orientation data without the user's
  confirmation.
- If issue types or workflow states can't be discovered via MCP tools
  (e.g. the tool doesn't expose them), ask the user rather than assuming
  provider defaults.
- Keep persisted data limited to what's needed for creating/linking work
  items — don't dump full API responses into the config file.
- **Before persisting `statusByLifecycle`, verify it's complete**: every
  key in `lifecycle.states` (from `.ai-dlc/ai-dlc-config.json`) must appear as a
  key here exactly once — no state missing, none invented that isn't in
  `lifecycle.states`. Every value must be either a literal name from
  `taskManager.statuses`, or (for `BLOCKED` only) the literal string
  `INHERIT`. If the check fails, fix the mapping (or ask the user)
  before writing the file — never persist a partial or inconsistent
  mapping.
