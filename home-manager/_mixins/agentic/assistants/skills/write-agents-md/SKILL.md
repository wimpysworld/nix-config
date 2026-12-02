
# Write AGENTS.md

Author and maintain project instruction files (AGENTS.md and its vendor variants) that agents read every session. One artefact, three flows: create from scratch, targeted update, or consolidate scattered files.

## Decide first

- **Create** vs **update** vs **consolidate**. Create when no instruction file exists in scope. Update when changes are narrow. Consolidate when more than one instruction file covers the same scope. The discovery list is in `references/platforms.md`.
- **Root** vs **nested**. Put every rule that applies repository-wide in the root file. Antigravity, Pi and Moltis never load a nested file, and Codex loads one only when the session starts inside that directory. Use a nested file only to add rules for one area. Never let one level contradict another, because Claude Code, OpenCode, Pi, Antigravity and Moltis combine the levels without resolving conflicts.
- **Edit** vs **delete**. Never delete an existing instruction file without explicit user confirmation. Propose deletions in the changelog.

## Mechanics

- Filename: `AGENTS.md` at the repo root by default. See `references/platforms.md` for vendor variants, discovery order, and override files.
- Format: plain Markdown. No required headings.
- Loading: the root file loads in every session on every client. Nested and path-scoped files load only on some clients, as `references/platforms.md` lists. Every line costs context in every session.
- Size: keep the root file under 200 lines, the Claude Code target, and nested files shorter. Keep all project files that one Codex session loads under 32,768 bytes in total, because Codex cuts the file that crosses the limit and skips the rest. A project-bound Moltis session loads at most 8,000 characters from all project files together, outermost first, so put the rules that matter most at the top of the root file.
- Byte limit: keep each `AGENTS.md`, `CLAUDE.md`, and `GEMINI.md` under 24,000 bytes, measured with `wc -c`. Antigravity truncates every rule file beyond 24,000 bytes, on line boundaries, after it expands includes.
- Precedence: user instructions override every instruction file. Only Codex lets a closer file override the root. Treat every level as additive.

## Moltis workspace files

`home-manager/_mixins/agentic/moltis/AGENTS.md`, `TOOLS.md` and `GUIDELINES.md` are the workspace files of the main Moltis agent, not project files. The project-file rules above, such as the persona rule, do not apply to them. Edit the repository source, never the installed copy, and no restart is needed. Moltis cuts `AGENTS.md` and `TOOLS.md` at 32,000 characters each. The composer appends the house style to `AGENTS.md`, so do not restate it. Keep the single `@ENVIRONMENT@` marker in `TOOLS.md`, because Nix replaces it with host facts. A non-empty `GUIDELINES.md` replaces the whole compiled Guidelines section.

## Sections

Use the canonical set in `references/sections.md`. Skip any section with no project-specific content. Typical headings:

- Project overview (one sentence)
- Setup
- Build and test
- Code style
- Testing
- PR and commit conventions
- Architecture notes
- Security and secrets
- Gotchas

## Content rules

- Imperatives, not descriptions. "Use TypeScript strict mode for new files" beats "the project uses TypeScript".
- Give the reason for each non-obvious rule in the same sentence.
- Use "never" and "always" only for true invariants, and give the reason. Enforce a rule that must always hold with a hook, a deny rule, or a tool restriction, not with stronger wording.
- Grant permission for safe routine work, for example "Run the unit tests and rerun them after a fix without asking." List the actions that need approval once, in one place.
- Write pointers, not mandatory reading: "Read `docs/schema.md` before a schema change", not "Read every document before each edit".
- Do not tell agents to run tests or check their work. State which check proves each type of change, and which checks to skip.
- Write only what an agent cannot learn from the repository, or would otherwise rediscover every session: pitfalls, the reasons behind decisions, conventions that differ from tool defaults, and the exact commands that prove a change. Leave out directory layouts, dependency lists and architecture overviews.
- Leave out rules that a linter, formatter or CI already enforces, and procedures that belong in a skill. Name the skill and say when it applies.
- Test each remaining rule: would removing it change what the agent does? If not, cut it.
- Add one line that ranks the code above the file: "When this file and the code disagree, follow the code and report the difference."
- No persona, role, or tone instructions. Those belong in agent system prompts.
- No generic LLM boilerplate ("be helpful", "ask clarifying questions").
- Do not quote instruction-override, secret-exfiltration or sandbox-bypass phrases, such as "ignore previous instructions". Moltis adds a safety warning to the prompt when a project file contains one.
- No time-sensitive content (dates, version numbers that drift).
- No frontmatter in `AGENTS.md`, `CLAUDE.md` or `GEMINI.md`. Path-scoped rule files take frontmatter: Claude Code `.claude/rules/*.md` accepts only `paths`, Antigravity `.agents/rules/*.md` requires `trigger`, and Cursor `.mdc` files take globs. See `references/platforms.md`.
- Use only commands that exist. Confirm each one by reading its definition: a `justfile` recipe, a `package.json` script, a `Makefile` target, or a CI workflow step. Run a command to confirm it only when the project instructions allow it for verification and it changes nothing outside the working tree.
- Flag and resolve self-contradictions before you edit, because an agent that meets a contradiction picks one side at random.

## Create flow

1. Search for instruction files with the discovery list in `references/platforms.md`. When one exists in scope, run the update or consolidate flow instead.
2. Read the build, test, lint and CI definitions and the contributing guide. Copy commands from them exactly.
3. Write only content that passes the content rules. Skip a section with no project-specific content.
4. Measure the file with `wc -l` and `wc -c` against the limits in Mechanics.

## Update flow

1. Read the file and every other instruction file that loads in the same scope.
2. Check each command, path and named file against the repository. Treat a rule that the code no longer matches as stale.
3. Flag contradictions inside the file and between levels before you edit.
4. Apply the content rules, remove stale rules, and keep working commands exactly as they are.

## Consolidation flow

1. Discover instruction files using the list in `references/platforms.md`.
2. Extract project-specific rules from each. Drop duplicates and generic advice.
3. Flag conflicts for user resolution. Do not silently pick a winner.
4. Preserve runnable commands verbatim.
5. Propose the canonical target (`AGENTS.md` at root) and the legacy files to delete, import-shim, or symlink. For Claude Code, keep a `CLAUDE.md` that holds only `@AGENTS.md`. Symlink only where no import syntax exists. See `references/migration.md`.
6. Require explicit confirmation before deleting any file.

## Review

Assessment scale:

| Rating         | Meaning                                                      |
| -------------- | ------------------------------------------------------------ |
| ✅ Strong      | Follows best practices, no significant issues                |
| ⚠️ Adequate    | Functional but has improvement opportunities                 |
| 🔧 Needs Work  | Missing high-value patterns or contains ineffective patterns |
| ❌ Restructure | Fundamental issues requiring significant revision            |

Review criteria specific to AGENTS.md (agent-prompt criteria belong in `write-assistant`):

| Criterion    | High value                            | Low or no value                       |
| ------------ | ------------------------------------- | ------------------------------------- |
| Voice        | Imperative, specific                  | Descriptive, generic                  |
| Commands     | Exact, and defined in the repository  | Placeholder, or found in no recipe, script or workflow |
| Scope        | Project-specific                      | Restates language defaults            |
| Size         | Under 200 lines                       | Long sections an agent will skim past |
| Bytes        | Under 24,000 bytes (`wc -c`)          | Over 24,000 bytes, so Antigravity truncates the end |
| Structure    | Canonical sections, no empty headings | Custom taxonomy, persona text         |
| Removal test | Each rule changes behaviour           | Could be cut without loss             |

## Output

When invoked to **create**, produce the new file at the requested path. Pure Markdown. No frontmatter.

When invoked to **update** or **consolidate**, produce the edited file plus a short changelog:

```markdown
## <path>

**Rating:** ✅|⚠️|🔧|❌
**Conflicts:** <list contradictions surfaced before edit, or "None">
**Issues:** <table: issue / criterion / recommendation>
**Changes made:** <bullet list>
**Files to delete (require confirmation):** <list, or omit>
```

If invoked as a worker for routing reasons, follow the packet's `Output:` field and return the result in your final message.

## Anti-patterns

- Frontmatter on AGENTS.md (the spec is plain Markdown).
- Persona or tone text (belongs in agent system prompts, see `write-assistant`).
- File-by-file codebase tours and long API documentation (link instead).
- Generic LLM instructions.
- Blanket ask-first rules, mandatory reading lists, and run-the-tests reminders.
- Time-sensitive content (dates, drifting version numbers).
- Empty sections kept "for completeness".
- Restating standard language conventions.

## References

- `references/platforms.md` - per-client discovery, combination, size limits, override files, and the full discovery list.
- `references/sections.md` - canonical section template with one minimal example each.
- `references/migration.md` - rename, import-shim, and symlink recipes for legacy filenames.

Related skills: `write-skill` (for `SKILL.md` files), `write-assistant` (for agent system prompts).
