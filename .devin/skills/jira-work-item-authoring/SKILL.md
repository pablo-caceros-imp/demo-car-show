---
name: jira-work-item-authoring
description: Create Jira epics/stories/tasks with correctly formatted descriptions, using the .ai-dlc/scripts/task-manager/jira/create-work-item.sh script. Use when providers.taskManager.type is jira and a work item (epic/story/task) needs to be created or drafted — directly, or as the Jira-specific implementation invoked by task-manager-authoring.
---

# Jira Work Item Authoring

## Goal

Create Jira issues whose descriptions render correctly in Jira's editor
(headings, lists, checklists, code blocks, etc.), by using a small,
reusable builder instead of hand-writing Markdown or ADF ad hoc every
time.

## Prerequisites

1. `providers.taskManager.type` is `jira` in `.ai-dlc/ai-dlc-config.yaml`.
2. `providers.taskManager.mcpServer` is set and connects (`ai-dlc-setup`
   if not).
3. `providers.taskManager.cloudId`, `project.key`, `issueTypes`, `workflow`,
   and `fields` are known (`ai-dlc-setup` if not).

## Files

- `.ai-dlc/scripts/task-manager/jira/create-work-item.sh` — self-contained bash +
  `jq` CLI that takes a JSON `WorkItemInput` (`level`, `title`, `sections`
  — Goal, Context, Requirements, Scope & Constraints, Acceptance criteria,
  Test notes, Depends on — plus Jira fields like `projectKey`,
  `issueTypeName`, `parentKey`, `labels`, `priority`,
  `assigneeAccountId`, `additionalFields`), validates it against the
  standard template from `task-manager-authoring`, renders the Markdown
  description, and prints the exact `createJiraIssue` MCP tool call
  (`{ tool, arguments, meta }`). It does not call Jira itself — it has no
  MCP/OAuth session; the agent takes its output and calls `mcp_call_tool`.

Run it via `.ai-dlc/scripts/task-manager/jira/create-work-item.sh --input <file>`
(reads JSON from stdin if `--input` is omitted). It only requires `bash`
and `jq` — no Node/npm install — so it can be copied into any project as
a standalone file.

## Jira description formatting (ADF) — how it works

Jira stores issue descriptions as **ADF** (Atlassian Document Format): a
JSON tree of block nodes (`paragraph`, `heading`, `bulletList`,
`orderedList`, `listItem`, `codeBlock`, `blockquote`, `table`, `panel`,
`rule`, `taskList`, ...) with inline marks (`strong`, `em`, `strike`,
`code`, `link`, ...) on `text` nodes.

`createJiraIssue` / `editJiraIssue` accept a `description` in two forms,
selected via `contentFormat`:

- **`"markdown"` (default)** — pass a plain Markdown string; the
  Atlassian MCP server converts it to ADF server-side. This is what
  `create-work-item.sh` produces and should be your default.
- **`"adf"`** — pass an ADF JSON string/object directly (`{"type": "doc",
  "version": 1, "content": [...]}`). Only needed for constructs Markdown
  can't express (below).

### Markdown constructs that map cleanly to ADF (safe to use)

| Markdown | ADF node/mark |
|---|---|
| `# ` … `###### ` | `heading` (levels 1–6) |
| blank-line-separated text | `paragraph` |
| `**bold**`, `*italic*`, `~~strike~~`, `` `code` `` | `strong`, `em`, `strike`, `code` marks |
| `[text](url)` | `link` mark |
| `![alt](url)` | `media`/image (external URL as smart link/image) |
| `` ```lang `` fenced blocks | `codeBlock` with language attribute |
| `- item` / `* item` (nested via indent) | `bulletList` > `listItem` |
| `1. item` | `orderedList` > `listItem` |
| `> quote` | `blockquote` |
| `---` | `rule` |
| GFM pipe tables | `table` / `tableRow` / `tableHeader` / `tableCell` |

This is the subset the Markdown rendering in `create-work-item.sh` is
built from — headings for section titles, bullets for
Requirements/Scope/Test notes, and a numbered list for Acceptance
criteria.

### Constructs that require raw ADF (`contentFormat: "adf"`)

Markdown has no reliable source syntax for these ADF nodes — don't assume
a Markdown workaround will render as the native Jira element:

- `panel` — info/note/warning/success/error callout boxes.
- `expand` — collapsible section.
- `status` — colored status lozenge.
- `mention` — `@user` resolved by `accountId` (not `@name` text).
- `date` — date node.
- `layoutSection`/`layoutColumn` — multi-column layout.
- `taskList`/`taskItem` — Jira's native, trackable checklist ("action
  items"). **GFM checkboxes (`- [ ] foo`) do NOT convert to this** — they
  either render as a plain bullet or are dropped, depending on the
  converter. If a real tracked checklist is required, build the ADF
  `taskList` node directly and pass it with `contentFormat: "adf"`.
  Otherwise, render checklist-like content (e.g. acceptance criteria) as
  a numbered/bulleted list, which is what the templates do.
- `decisionList`/`decisionItem` — decision list.
- `emoji` — ADF emoji shortname node (an inline `:emoji:` in Markdown
  text is usually left as literal text, not converted).

If you need one of these, build the minimal ADF document by hand (a
`doc` node with a mix of the plain nodes above plus the special one) and
pass it as `description` with `contentFormat: "adf"` — don't route it
through `create-work-item.sh`, which only emits Markdown.

## Steps

1. Confirm prerequisites; resolve any missing piece (`ai-dlc-setup`)
   before creating anything.
2. Shape the content into a `WorkItemInput` JSON object per the shape
   documented at the top of `create-work-item.sh`: `level`, `title`,
   `sections` (`goal`, `context`, `requirements`, `scopeIn`/`scopeOut`, `constraints`,
   `acceptanceCriteria`, `testNotes`, `dependsOn`), plus `projectKey`
   (falls back to `.ai-dlc/ai-dlc-config.yaml`), `issueTypeName` (defaults to
   Epic/Story/Task), `parentKey`, `labels`, `priority`,
   `assigneeAccountId`, `additionalFields`. Follow the granularity
   guidance from `task-manager-authoring` for the item's level.
3. Run `create-work-item.sh` with that JSON (`--input <file>` or via
   stdin). It validates the input (failing fast with a specific error if
   a required section is missing) and prints
   `{ tool: "createJiraIssue", arguments: {...}, meta: { dependsOn } }`.
4. Check `arguments.cloudId` and `arguments.projectKey` are populated (the
   script defaults them from `.ai-dlc/ai-dlc-config.yaml`); fill in or ask the
   user if either is missing.
5. Call `mcp_call_tool` with `server_name: providers.taskManager.mcpServer`,
   `tool_name: "createJiraIssue"`, `arguments: <payload.arguments>`.
6. For a parent/child chain (epic → story → task), create parents first,
   then set `parentKey` to the real returned issue key before building
   and creating each child's payload.
7. Once every issue referenced in `meta.dependsOn` exists, wire real
   dependency edges with `getIssueLinkTypes` (to confirm the "Blocks"
   link type name) followed by `createIssueLink` for each dependency —
   don't leave "Depends on" as description-only prose.
8. Report the created issue key(s) and URL(s).

## Output

- Jira issue(s) created via `createJiraIssue`, with a Markdown-authored
  description that renders with correct headings/lists/formatting in
  Jira's editor.
- Parent links set natively (`parent` argument) where applicable.
- Dependency edges created via `createIssueLink` where applicable.
- A summary listing each created issue's key and URL.

## Guardrails

- Don't hand-write Markdown/ADF descriptions ad hoc when
  `create-work-item.sh` can build them — keeps formatting and section
  structure consistent across issues.
- Don't use GFM checkbox syntax expecting it to become a tracked Jira
  checklist; it won't. Use raw ADF `taskList` if that's genuinely needed.
- Don't call `createJiraIssue` with an unvalidated payload — let the
  script's built-in validation fail fast on missing required sections
  rather than creating a half-empty issue.
- Never guess `cloudId`/`projectKey` — source them from
  `.ai-dlc/ai-dlc-config.yaml` or ask the user.
