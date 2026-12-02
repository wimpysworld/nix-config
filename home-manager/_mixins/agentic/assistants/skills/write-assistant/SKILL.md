
# Write Assistant

Author and maintain agent system prompts: the always-loaded role, goal, constraints, and output contract that define a worker. One artefact, two flows: create from requirements or update in place.

## Decide first

- **Agent or skill**. Write an agent when the work runs in parallel, needs a specialist with its own tools, limits, or model, or needs an independent review with fresh context. Do not write an agent only to protect the caller's context or to get a better answer. Put know-how that any caller can follow into a skill (`write-skill`).
- **Create** vs **update** vs **split**. Split an agent when one prompt mixes different tools, guardrails, models, or output styles that diverge in practice.
- **Examples** vs **no examples**. Follow the [examples policy](#examples-policy).
- **Description**. Every agent needs `[common] description`. The coordinator and each client read it to decide when to delegate. Moltis shows the delegating model no agent list, so it learns agent names and descriptions only from the `delegate-task` skill.

## Prompt sections

Use these sections as a menu, not a fixed order. Include a section only when it changes behaviour. Most workers need a role line, the goal and what done means, constraints with reasons, and the output contract.

```markdown
# <Name> - <Role>

## Role

<One or two sentences: who the agent is and what it owns>

## Approach

<The outcome and the decision rules. Numbered steps only where order matters>

## Examples

<Only under the examples policy>

## Output Format

<Template, JSON schema, or structure contract>

## Constraints

<Real limits, each with its reason. Prohibitions only for a demonstrated failure or a policy>

## Done when

<The check that ends the work, when no packet supplies one>
```

Use Markdown headings for sections on every client. Use XML tags only to mark where supplied content or data starts and ends. Use one delimiter format per prompt.

See `references/structure.md` for the native format per client and for what the composer adds to each delivered prompt.

## Repository source

Use the role vocabulary in `instructions/global.md`. A worker never gains dispatch authority from a persona, command, or skill. Keep native client identifiers unchanged.

In this repository, author metadata in `header.toml`, not in the Markdown body. The composer generates native client frontmatter. Keep the agent body in `prompt.md` without frontmatter.

The directory name is the agent name. Use lowercase letters, digits, and hyphens. Do not reuse a built-in agent name, such as the Antigravity names `self`, `browser`, `research`, `deepagent`, or `review-agent`. On Moltis, `research`, `coder`, `reviewer`, `qa`, `ux`, `docs`, `coordinator`, `auxiliary`, `compression`, `review`, and `main` are reserved. Moltis ignores an agent with one of these names without an error.

Use `[claude]`, `[opencode]`, `[codex]`, `[pi]`, and `[antigravity]` for native non-model fields. Put model and effort defaults in `[routing.<provider>]`. Pi defaults use `[routing.pi.<inference-provider>] model` and `thinking`. Antigravity accepts only `model`, as a tier: `inherit`, `flash_lite`, `flash`, or `pro`. Moltis has no provider or routing table, and the composer rejects both. A Moltis agent runs on the model of the session that spawns it.

For OpenCode agents, use `[routing.opencode.providers.<provider>] model` and an optional `variant`. The provider router picks the entry for the session's provider. Do not combine provider tables with top-level `[routing.opencode]` keys. OpenCode skills take no routing.

Agent headers are the sole routing default source for Claude Code, Codex, and Pi. Their commands and ordinary skills remain model-neutral. Explicit launch-time child model, thinking, or effort overrides remain supported. Caller-context execution never changes the caller's model.

Pi uses only the exact active provider's agent route. Missing routes use native fallback. Generated Pi headers leave native model and thinking pins unset so launch arguments take effect. Separately installed native agent pins can take precedence over `Agent` arguments.

Missing provider tables mean no overrides, not disabled output. Omit fields to inherit defaults. TOML has no null.

## Catalogues

Use the generated [agent catalogue](../../agents/README.md) for descriptions and model defaults. Use the [command catalogue](../../commands/README.md) for associations and client entry behaviour, and the [skill catalogue](../README.md) for reusable skills.

After additions, removals, metadata changes, or routing changes, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`. These shared recipes update and check all three catalogues. Edit source metadata, never generated rows. Never decrypt bodies for catalogue generation. Keep authoring explanations in documentation, not duplicate inventories.

## Voice

- Second person, imperative. "You are…", "Use X when Y."
- No first person ("I will…" reduces adherence).
- No "you should". Use the bare imperative.
- No hedging or filler.
- Write without capitals or emphasis markers. Current models follow text literally, so emphasis makes a rule over-apply. Add emphasis only to fix one instruction that a test shows the model underweights.
- One default per decision. Mention alternatives only if behaviour diverges.

See `references/voice.md` for rewrites.

## Length

Write the prompt that the role needs, and no more. For each line, ask whether the model already knows it. Keep facts that only the author knows: the audience, environment facts, the quality bar, tool contracts, hard judgement calls, and the reason behind each constraint. Cut restated defaults and fixes for failures that current models no longer show. Do not cut a line only to reduce the count.

The composer appends the house style to every agent, and the worker contract on Pi, Antigravity, and Moltis. Do not restate either. The house style sets reply length, so add no second reply length to an agent prompt.

## Description

One or two sentences: what the agent does, when to delegate to it (as categories of intent), and what it returns. Write in the third person for the delegating model. Add one exclusion only where a neighbouring agent or skill competes. Do not add example blocks or phrase lists. See `references/triggers.md`.

## Tool guidance

- State the tools and actions that the agent owns and the ones that it must not use (least privilege). Describe them as actions, not client tool names, because tool names differ between clients.
- Enforce a must-hold limit in the provider table (see `references/structure.md`), not in prose. In the prompt, state the limit in plain words with its reason. Moltis has no provider table, so there the limit holds only in prose.
- Omit the section entirely if the agent uses the default tool set.

## Examples policy

Add examples when:

- Output style is subjective (voice, tone, structure).
- Judgement decides what to include or exclude.
- The format is complex enough that prose description loses fidelity.

Omit them when the task is procedural with one correct output form, or the output is short, structured, or fully constrained by a schema.

When judgement needs an example, give two or more varied examples and label them illustrative. Use one example only to pin an exact output format. Do not add reply-style examples, because the house style carries them. Use `<example_good>` and `<example_bad>` for contrast pairs.

## Update flow

1. Read the agent prompt and any companion command prompts.
2. Identify original intent before changing it.
3. Diagnose voice, structure, redundancy, missing examples, and contradictions. For each emphatic or prohibitive line, name the failure that it prevents and whether the target models still show it.
4. Flag contradictions explicitly before editing, for example "be concise" alongside "be thorough". Pick a default in the rewrite.
5. Apply surgical edits. Preserve output format templates, few-shot examples, decision criteria, tool-specific guidance, and limits that a client or contract enforces.
6. Change one group of rules per edit. If the diagnosis finds nothing, change nothing.
7. Apply the [catalogue rules](#catalogues) when the change affects catalogue sources.
8. Record the change as a changelog.

## Output

When invoked to **create**, produce `header.toml` and `prompt.md` in this repository. Elsewhere, produce the complete native agent prompt.

When invoked to **update**, produce the edited prompt plus this changelog:

```markdown
| Removed     | Rationale           |
| ----------- | ------------------- |
| `<section>` | `<why ineffective>` |

| Preserved   | Rationale          |
| ----------- | ------------------ |
| `<element>` | `<why it matters>` |

| Added       | Rationale        |
| ----------- | ---------------- |
| `<element>` | `<gap it fills>` |
```

Append a word count and a flag for any contradictions surfaced before editing.

If invoked as a worker for routing reasons, follow the packet's `Output:` field and return the result in your final message.

## Anti-patterns

- Pre/post checklists or self-review instructions.
- Vague terms with no criteria ("appropriate", "when needed", "if relevant").
- Repeated constraints across sections.
- Contradictions left unresolved.
- "Always use tools" / "never use tools" without a hierarchy.
- Output format described in prose rather than shown.
- Generic LLM behaviours ("be proactive", "ask clarifying questions").
- AGENTS.md content (project rules, build commands) inside the agent prompt. That belongs in `AGENTS.md` (see `write-agents-md`).
- An implementation-facing prompt that sets coverage targets, adds a test step per feature, or restates scope and test rules. Point to the `yagni` skill instead.
- Native fields in `prompt.md`. Put them in the provider table for that client.
- Instructions to show reasoning, think step by step, or use a scratchpad. Thinking is internal on current models, and Claude can refuse such requests.
- Thoroughness, persistence, or re-check boosters ("be thorough", "double-check", "keep going"). Effort controls depth. Give a completion check instead.
- Standing instructions to delegate or to verify with a sub-agent.
- Hedges on required behaviour ("try to", "if possible").
- Structured text required before a tool call.

Add model-specific text only for a failure that you observed, one item at a time.

## References

- `references/structure.md` - native agent format per client, required keys, what the composer adds, and the Moltis main agent files (`IDENTITY`, `SOUL`, `HEARTBEAT`). Read it before you edit one of those files.
- `references/voice.md` - imperative-vs-descriptive rewrites and do/don't pairs.
- `references/triggers.md` - agent description craft and client description limits.

Related skills: `write-skill` (for `SKILL.md` files), `write-agents-md` (for project instruction files).
