
# Write Skill

Author and maintain Agent Skills (`SKILL.md`) that load via description-triggered progressive disclosure. One artefact, two flows: create from scratch or update in place.

## Decide first

- **Create** vs **update** vs **split**. Split when a single skill mixes unrelated triggers, the body exceeds ~500 lines, or two distinct workflows compete for the description.
- **Skill** vs **command**. A skill is selected by its description. A command has a fixed name and an argument. When a workflow needs a fixed name and an argument, write a command that loads the skill.
- **Add a reference** vs **enlarge the body**. Add a `references/<topic>.md` when material is needed only some of the time, exceeds ~100 lines, or contains variants that differ per task.

## Native output frontmatter (portable, required)

Native skills require the frontmatter below. In this repository, the composer generates it from `header.toml`. Keep source `SKILL.md` files body-only.

```yaml
---
name: <skill-name>
description: <third-person trigger sentence(s); what + when>
---
```

Rules:

- `name` matches the parent directory exactly. Lowercase a-z, 0-9, hyphens. ≤64 chars. No leading, trailing, or consecutive hyphens. No reserved words (`anthropic`, `claude`).
- `description` ≤1024 chars. Follow [Description craft](#description-craft).
- Add platform-specific fields (`user-invocable`, `when_to_use`, `argument-hint`, `disable-model-invocation`, `allowed-tools`, …) **only if required** for behaviour on that platform. See `references/portability.md`.

## Repository source

In this repository, author metadata in `header.toml`, not in the Markdown body. The composer generates native client frontmatter.

Use `[common] description` for the shared description. Skills require an explicit `[common] name` that matches the directory. Portable `license`, `compatibility`, and `metadata` also belong in `[common]`. Keep `SKILL.md` body-only, including nested API skills.

Use `[claude]`, `[opencode]`, `[codex]`, `[pi]`, and `[antigravity]` for native non-model fields. Antigravity receives only `name`, `description`, `license`, `compatibility`, and `disable-model-invocation`. Moltis has no provider table and receives only `[common]` keys. Ordinary skills remain model-neutral. The composer rejects non-empty skill routing for Claude Code, Codex, and Pi. OpenCode skill routing remains rejected.

Agent headers are the sole routing default source for Claude Code, Codex, and Pi. Use an agent-backed command when a workflow needs an agent's defaults. Skill invocation and supporting reads never change the caller's model. Explicit launch-time child model, thinking, or effort overrides remain supported.

Missing provider tables mean no overrides, not disabled output. Omit fields to inherit defaults. TOML has no null.

For ordinary Codex skills, put companion policy under `[codex.policy]`. Command-derived skills take their policy from the composer. Keep encrypted `SKILL.sops` files unchanged as complete native skills.

## Catalogues

Use the generated [skill catalogue](../README.md) for descriptions and source details. Conditional entries describe available sources, not installation on every host. Use the [agent catalogue](../../agents/README.md) for model defaults and the [command catalogue](../../commands/README.md) for client entry behaviour.

After additions, removals, metadata changes, or routing changes, run `just update-assistant-catalogue`, then `just check-assistant-catalogue`. These shared recipes update and check all three catalogues. Edit source metadata, never generated rows. Never decrypt bodies for catalogue generation. Keep workflow explanations in authoring documentation, not duplicate inventories.

Keep the Codex skill catalogue, which holds every skill and command, at or under 10,000 tokens. Above that limit, Codex shortens descriptions without a warning, and this repository already sets the highest budget that Codex accepts. Keep the Moltis catalogue at or under 30,000 bytes. Above that limit, Moltis drops every description at once and the model routes by name alone. Bundled Moltis skills are off in this repository. After adding a skill or command, run the catalogue check in `references/evaluations.md`.

## Body

Include only what changes the agent's decisions. Keep the body under 500 lines and 20,000 bytes (`wc -c`), because Claude Code keeps only the first 5,000 tokens after compaction and Antigravity truncates a preloaded body at 24,000 bytes. Put the rules that matter most near the top. The body loads only after the description triggers, so put all when-to-use phrasing in the description, not in a "When to use" heading.

- State outcomes and decision rules. Use exact steps only for fragile or unsafe operations.
- Write standing instructions that apply for the whole task, not one-time steps.
- Give each reference link a load condition: "Read `references/x.md` when...".
- Give each constraint its reason. Do not add approval gates that the user's request already covers.

In a skill that drives implementation or tests, point to the `yagni` skill. Set no coverage targets or per-feature test steps, and do not restate its rules.

Structure:

1. One-line restatement of purpose.
2. Decision rules (when to do what).
3. Required mechanics (frontmatter, layout, output format).
4. Anti-patterns.
5. Links to `references/` for material that is large, variant-heavy, or rarely needed.

## Layout

```text
<skill-name>/
├── header.toml       metadata in this repository
├── SKILL.md          body in this repository, complete skill elsewhere
├── references/       loaded on demand from SKILL.md links
├── scripts/          executable helpers (no library code)
└── assets/           templates, static files
```

- Reference files link **one level deep** from `SKILL.md`. No nested reference chains.
- Name each supporting file by its path relative to the skill directory. Moltis lists only eight first-level files per directory and reads the others only by exact path.
- Reference files >100 lines need a table of contents at the top.
- Use forward-slash paths.
- Do not bundle `README.md`, `CHANGELOG.md`, or installation guides inside a skill - skills are for agents, not humans.
- Keep the generated `skills/README.md` catalogue outside individual skill directories.

## Description craft

The description is routing text. Every client lists it in a shared catalogue with a size limit, and the model selects the skill from that list.

- Write one capability clause in the third person, then "Use when" and the user intents as categories: "Drafts release notes from merged pull requests. Use when the user asks for release notes, a changelog entry, or release highlights."
- Put the key use case in the first sentence. Clients shorten or drop descriptions when the catalogue is full.
- Keep the description to 250 characters or fewer. Go longer only when the trigger check shows a miss that the extra text fixes, and record that reason.
- When a neighbouring skill serves a similar intent, add one sentence that names it: "For slash commands, use `write-command`."
- Do not list near-synonym phrases or add catch-all clauses ("or any task involving X"). Add "even when the user does not name X" only when the trigger check shows under-triggering.
- Use no first or second person and no angle brackets.
- After any description edit, run the trigger check in `references/evaluations.md`.

<example_good>
Creates and validates Postgres schema migrations. Use when adding or changing a migration, or reviewing its rollout.
</example_good>

<example_bad>
Create and validate Postgres schema migrations. Use when working with databases, queries, models, or persistence.
</example_bad>

## Token efficiency and cache stability

A loaded skill stays in context for the rest of the session. Keep the body stable, and move volatile or dated content into `references/`.

- Avoid persona, filler, hedging, duplicate style rules, and time-sensitive phrasing.
- No timestamps, session IDs, or rolling metrics in the body.
- Consistent terminology throughout; one term per concept.

## Update flow

1. Read `header.toml` when present, `SKILL.md`, and every file under `references/`, `scripts/`, `assets/`.
2. Identify original intent before changing it.
3. Diagnose: description triggers, instruction quality, structure, bundled resources, drift.
4. Preserve the `name` field and the directory name exactly. Never rename a live skill in place.
5. Edit narrowly. Move bulk to references rather than rewriting the body.
6. Apply the [catalogue rules](#catalogues) when the change affects catalogue sources.
7. Record the change in the response as a short changelog (what changed, why).

## Versioning policy

Skills are not semver. Treat changes as:

- **Compatible**: description-trigger tweaks, body clarity, reference additions, anti-pattern updates. Edit in place.
- **Breaking**: renaming, removing triggers users rely on, changing required arguments. Create a new skill with a new name and leave the old one until callers migrate.

## Anti-patterns

- Triggers hidden in the body instead of the description.
- First- or second-person description ("You should …", "I will …").
- XML tags inside `name` or `description`.
- Reference TOC missing on files >100 lines.
- Library code in `scripts/`.
- Information duplicated between `SKILL.md` and a reference.
- Many options without a clear default - pick one default and mention alternatives only if behaviour diverges.
- Claude-Code-only frontmatter on skills intended to be portable.

## Output

When invoked to **create**, produce `header.toml` and body-only `SKILL.md` in this repository, or a complete native `SKILL.md` elsewhere (and any references) in fenced blocks ready to save, at the correct path.

When invoked to **update**, produce the changed metadata, `SKILL.md`, and references in fenced blocks plus a brief changelog: `Changed`, `Rationale`. Preserve unchanged sections verbatim.

If invoked as a worker for routing reasons, follow the packet's `Output:` field. Return a raw artefact only when the artefact is the deliverable.

## References

- `references/portability.md` - frontmatter fields, catalogue limits, and client specifics for Claude Code, Codex, OpenCode, Pi, Antigravity, and Moltis. Read it when setting a native field or targeting one client.
- `references/evaluations.md` - trigger, body, and catalogue checks.
