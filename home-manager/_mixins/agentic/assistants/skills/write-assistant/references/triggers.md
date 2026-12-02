# Agent description

The `description` field is the routing surface. The reader is a delegating model: the coordinator, the Claude Code router, the Codex `spawn_agent` tool, the OpenCode subagent picker, or the Antigravity planner. See `structure.md` for the agent fields per client.

## Rule

One or two sentences: what the agent does, when to delegate to it (as categories of intent), and what it returns. Write in the third person. Add one exclusion only where a neighbouring agent or skill competes. Do not add example blocks or phrase lists.

| Don't | Do |
| --- | --- |
| "Use when the user mentions 'review', 'type check', 'narrowing', or asks about `as const`." | "Reviews TypeScript diffs for type safety. Use for a review of union types or exhaustive switches. Returns a findings table." |
| "This agent helps with prompts with ruthless efficiency." | "Writes and revises agent prompts in this repository. Use for a create, update, or review. Returns the edited files and a changelog." |

## Client limits

Claude Code warns when custom sub-agent descriptions exceed 15,000 tokens in total. Antigravity shares a 20,000-token budget across agent and skill descriptions, workflows, and MCP tools.

## Anti-patterns

- Self-referential descriptions ("This agent reviews PRs"). Drop "This agent".
- First-person descriptions ("I review PRs").
- Triggers hidden in the body instead of the description.
