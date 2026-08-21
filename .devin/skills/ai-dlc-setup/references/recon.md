# Stage 1: Recon

Part of the `ai-dlc-setup` skill — see `../SKILL.md` for when to run this
stage versus Connect or Orientation.

## Goal

Determine which task manager this project uses.

Supported examples:

- Jira
- Linear
- Trello
- GitHub Issues

## Steps

1. Read `.ai-dlc/ai-dlc-config.yaml`.

2. Check whether `providers.taskManager.type` is already configured.

3. If configured:
   - Do not overwrite it.
   - Report the configured provider.
   - Stop.

4. If not configured:
   - Inspect the repository for evidence of a task manager.
   - Look for references such as:
     - Jira project keys or URLs
     - Linear configuration
     - Trello configuration
     - GitHub Issues usage
     - Existing MCP configuration

5. If exactly one provider can be identified confidently:
   - Persist it in `.ai-dlc/ai-dlc-config.yaml`.

6. If the provider cannot be determined confidently:
   - Ask the user which task manager the project uses.
   - Do not guess.

7. Once `type` is persisted, go back to `../SKILL.md`'s stage table — the
   next unmet condition (usually Connect) is what to run next.

## Output

Update:

```yaml
providers:
  taskManager:
    type: <provider-name>
```

## Guardrails

- Never guess the provider without either strong repo evidence or explicit
  user confirmation.
- Never overwrite an already-configured `type` without the user's
  confirmation.
