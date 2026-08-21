# Stage 2: Connect

Part of the `ai-dlc-setup` skill — see `../SKILL.md` for when to run this
stage versus Recon or Orientation.

## Goal

Give the agent a working MCP connection to the task manager configured for
this project, installing and authenticating the right MCP server if it is
missing.

## Prerequisites

1. `providers.taskManager.type` must already be set in `.ai-dlc/ai-dlc-config.yaml`.
   - If it is not set, go back to `../SKILL.md` and run `recon.md` first,
     then stop and let the user re-invoke this skill.

## Steps

1. Read `.ai-dlc/ai-dlc-config.yaml` and note `providers.taskManager.type` and, if
   present, `providers.taskManager.mcpServer`.

2. Check what's already configured:
   - List configured MCP servers (`mcp_list_servers`, or `devin mcp list`).
   - If a server for this provider is already present and connected, report
     it to the user and ask whether they want to update/reconfigure it.
     - If the user declines, stop.
     - If the user confirms, remove the existing server
       (`devin mcp remove <name>`) and restart this setup process from
       step 3.
   - If a server is present but not connecting (e.g. `auth-required`),
     jump to step 5 (authentication) for that existing server instead of
     adding a new one.

3. Resolve which MCP server to install for the configured provider type.
   Known providers and their well-known MCP servers:

   | Provider type      | Transport | Server                                   | Auth                          |
   |---------------------|-----------|-------------------------------------------|-------------------------------|
   | `jira` / `atlassian` | HTTP      | `https://mcp.atlassian.com/v1/mcp`        | OAuth (`devin mcp login`)     |
   | `linear`             | HTTP      | `https://mcp.linear.app/mcp`              | OAuth (`devin mcp login`)     |
   | `github`             | stdio     | `npx -y @modelcontextprotocol/server-github` | `GITHUB_TOKEN` env var     |
   | `trello`             | —         | No first-party server confirmed           | Search before installing     |

   If the provider type is not in this table (including `trello`), use
   `web_search` for `"<provider> MCP server"`, confirm what you found with
   the user, and get their explicit go-ahead before installing anything.
   Never guess a package name or URL.

4. Decide config scope before adding:
   - Default to **project scope** (`.devin/mcp_config.json`, committed) so
     the whole team shares the same server definition.
   - If the server needs a personal secret (API token, personal access
     token), keep the secret out of the shared file: either add the server
     directly to `.devin/mcp_config.local.json` (gitignored), or add it at
     project scope with an `${env:VAR}` placeholder and ask the user to put
     the real value in their local env or `.devin/mcp_config.local.json`.
   - Never write a raw secret into a project-scoped, committed file.

5. Add and authenticate the server:
   - Prefer the CLI over hand-editing JSON:
     `devin mcp add <name> --url <URL>` (HTTP) or
     `devin mcp add <name> -- <command> [args...]` (stdio).
   - For OAuth-based servers (Jira/Atlassian, Linear, etc.), after adding,
     run `devin mcp login <name>`. If the session is interactive, ask the
     user to complete the browser flow; if not, tell them the exact command
     to run themselves.
   - For stdio servers that need a token (e.g. `GITHUB_TOKEN`), ask the user
     for the value — never fabricate or guess a credential — and store it
     per step 4.

6. Verify the connection:
   - Use `mcp_list_tools` (or `devin mcp get <name>`) for the new server and
     confirm tools relevant to authoring are exposed (e.g. create issue,
     search issues, get project/board).
   - If the server reports `auth-required` or fails to start, report the
     exact error and stop — do not silently retry with guessed credentials.

7. Persist the result in `.ai-dlc/ai-dlc-config.yaml`:

   ```yaml
   providers:
     taskManager:
       type: <provider-name>
       mcpServer: <mcp-server-name>
   ```

   This lets other skills (e.g. `task-manager-authoring`) know which MCP
   server to call without re-discovering it.

8. Once `mcpServer` is persisted and connected, go back to `../SKILL.md`'s
   stage table — the next unmet condition (usually Orientation) is what to
   run next.

## Output

- MCP server for the configured task manager is added and connected.
- `providers.taskManager.mcpServer` is set in `.ai-dlc/ai-dlc-config.yaml`.
- A short summary of the tools now available for authoring work items.

## Guardrails

- Never fabricate, guess, or reuse unrelated API tokens/secrets — always ask
  the user.
- Never commit secrets to a shared/project-scoped config file; use
  `.devin/mcp_config.local.json` or environment variable references.
- For providers not in the known-providers table, search first and get
  explicit user confirmation before installing anything.
- Do not remove or overwrite an existing, working MCP server configured for
  the same provider without explicit user confirmation.
