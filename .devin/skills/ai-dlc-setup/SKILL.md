---
name: ai-dlc-setup
description: Get this project's task manager identified, connected (MCP server installed and authenticated), and oriented (project/board, issue types, workflow states, fields) so other AI-DLC skills never have to rediscover it. Use whenever .ai-dlc/ai-dlc-config.yaml is missing providers.taskManager's type, connection, or orientation data — e.g. when initializing AI-DLC for a repository, before authoring work items, or when the user asks to connect/set up the task manager integration.
---

# AI-DLC Setup

## Goal

Take this project's task manager integration from nothing to fully usable,
in three sequential stages, each persisted to `providers.taskManager` in
`.ai-dlc/ai-dlc-config.yaml` so it's never rediscovered on a later run:

1. **Recon** — which task manager does this project use?
2. **Connect** — install and authenticate an MCP server for it.
3. **Orientation** — which project/board, issue types, workflow states, and
   fields does it use?

## Determine where to start

Read `.ai-dlc/ai-dlc-config.yaml` first and check `providers.taskManager`:

| Condition | Do this |
|---|---|
| `type` is not set | Read and follow `references/recon.md` |
| `type` is set, but `mcpServer` is missing or not connected (check with `mcp_list_servers`) | Read and follow `references/connect.md` |
| `type` and `mcpServer` are set and connected, but `project`/`issueTypes`/`workflow`/`fields` are missing | Read and follow `references/orientation.md` |
| All of the above are already set | Report the persisted configuration and stop — don't re-run a stage the user didn't ask you to redo |

Each stage builds on the previous one's output, so run them in order — never
jump to Connect without a resolved `type`, or to Orientation without a
connected `mcpServer`. Re-check the table after finishing a stage in case
more than one was missing (e.g. a brand-new project needs all three, back
to back, in a single pass).

## Guardrails

These apply across all three stages — each reference file also has
stage-specific guardrails:

- Never guess or fabricate a provider, project/board id, credential, or
  field mapping. If something can't be determined confidently from repo
  evidence or MCP tool output, ask the user.
- Never silently overwrite already-persisted `providers.taskManager` data
  (from any stage) — report what's there and ask before re-discovering it.
- Never skip straight to authoring work items or calling task-manager MCP
  tools while a stage is still incomplete; finish setup first.
