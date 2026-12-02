# Migration recipes

Rename legacy instruction files to `AGENTS.md` and keep older tools working via the smallest possible shim. Always require explicit user confirmation before deleting or overwriting.

## Prefer imports over symlinks

Keep a `CLAUDE.md` that contains only `@AGENTS.md`. It loads once, works on Claude Code versions that do not read `AGENTS.md`, and keeps `AGENTS.md` loading when a developer adds `CLAUDE.local.md`. Without it, a `CLAUDE.local.md` stops Claude Code from reading `AGENTS.md`. Imports do not reduce context cost, and Claude Code follows at most four import hops. Fall back to a symlink only for a tool that has no import syntax.

## Common shims

| From             | Recommended shim                  | Why                                                              |
| ---------------- | --------------------------------- | ---------------------------------------------------------------- |
| `CLAUDE.md`      | File containing only `@AGENTS.md` | Loads once and survives `CLAUDE.local.md`.                       |
| `GEMINI.md`      | Merge into `AGENTS.md`, then delete after confirmation | Antigravity reads `AGENTS.md`. Its `@filename` does not inline. Gemini CLI is enterprise-only. |
| `AGENT.md`       | `ln -s AGENTS.md AGENT.md`        | No import syntax. The symlink is safe because only one file is read. |
| `.cursorrules`   | `ln -s AGENTS.md .cursorrules`    | Plain text, no import syntax.                                    |
| `.windsurfrules` | `ln -s AGENTS.md .windsurfrules`  | Plain text, no import syntax.                                    |
| `.clinerules`    | `ln -s AGENTS.md .clinerules`     | Plain text, no import syntax.                                    |

For the import shims, the file must contain only the `@AGENTS.md` line and a short comment instructing maintainers not to add other content. Any extra prose duplicates doctrine and re-introduces drift.

Example `CLAUDE.md`:

```markdown
<!-- Vendor shim. Do not add content here; edit AGENTS.md instead. -->

@AGENTS.md
```

Run shim commands from the repo root.

## Codex override workflow

Codex supports `AGENTS.override.md` to replace `AGENTS.md` at the same directory level. Use it for:

- Per-developer experiments staged before sharing.
- Temporary rule changes during incident response.
- Repository forks that need different rules without diverging the canonical file.

`AGENTS.override.md` should be gitignored unless the team agrees to share it.

## Claude Code local file

`CLAUDE.local.md` is the per-developer counterpart on Claude Code. Gitignore it by convention. Use it for the same reasons as Codex overrides. When it exists, Claude Code reads `AGENTS.md` only through a `CLAUDE.md` import shim.

## Path-scoped rules

For rules that apply only inside a subdirectory, prefer:

- A nested `AGENTS.md` in that subdirectory (Claude Code and OpenCode when the agent reads that area, Codex when the session starts there).
- `.claude/rules/<topic>.md` with `paths` frontmatter (Claude Code only).
- `.agents/rules/<topic>.md` with `trigger: glob` and a quoted `globs` string (Antigravity only). Antigravity CLI does not support `manual` rules.
- `.cursor/rules/<topic>.mdc` with `globs:` frontmatter (Cursor only).

Avoid path-scoped rules in the root file, because they bloat the always-loaded surface and reduce adherence.

## Consolidation order of operations

1. Read all files in the discovery list.
2. Diff their content. Flag conflicts before merging.
3. Produce a single canonical `AGENTS.md`.
4. Propose deletions or symlinks per the table above.
5. Stop and confirm before any `rm` or `mv`.
