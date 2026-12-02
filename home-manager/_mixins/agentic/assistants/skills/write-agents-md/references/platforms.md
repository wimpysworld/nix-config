# Platform discovery and overrides

Per-client rules for AGENTS.md and its legacy variants. Use this to know which files to read on discovery and which to write.

## Delivered clients

| Client | Files | Walk | Combination | Size | Off switch and trust |
| --- | --- | --- | --- | --- | --- |
| Claude Code | `CLAUDE.md`, `.claude/CLAUDE.md`, `CLAUDE.local.md`, `.claude/rules/*.md`. `AGENTS.md` only when none of the first three exists | Ancestors at start. Subdirectory files and path-scoped rules on demand | Concatenated. On a conflict Claude may follow either file | Target under 200 lines per file, with a startup warning above the recommended length. On-demand files cut at 40,000 characters on a 200K window. Files over 4 MiB skipped | `claudeMdExcludes` |
| Codex | Per directory: `AGENTS.override.md`, else `AGENTS.md`, else `project_doc_fallback_filenames`. Global: `~/.codex/AGENTS.override.md`, else `~/.codex/AGENTS.md` | Project root (`project_root_markers`, default `.git`) down to the working directory | Root first. A closer file overrides because it comes later | `project_doc_max_bytes`, 32,768 bytes for all project files together. Codex cuts the file that crosses the limit, skips later files, and warns | `project_doc_max_bytes = 0`. An untrusted project loads no project files |
| OpenCode | The global file, then every `AGENTS.md` from the workspace up to the home directory. `CLAUDE.md` only in a directory with no `AGENTS.md` | Upwards at start. Files below the workspace when the agent reads that area | Combined, with no conflict resolution | None documented | None documented |
| Pi | `AGENTS.override.md`, `AGENTS.md`, `CLAUDE.md` (and upper-case `.MD` forms) | Agent directory, working directory and its parents. Never child directories | `AGENTS.override.md` replaces the same-directory file | None documented | Loads regardless of project trust |
| Antigravity | Workspace `AGENTS.md` and `GEMINI.md`, always on. `.agents/rules/*.md` with a `trigger`. Global `~/.gemini/AGENTS.md`, `~/.gemini/GEMINI.md`, `~/.gemini/config/AGENTS.md`, `~/.gemini/config/GEMINI.md`, `~/.gemini/config/rules/*.md` | Workspace folder only. Never subfolders | Cumulative. The rules section has precedence over other instructions | 24,000 bytes per file after `@[label](path)` expansion, cut on line boundaries. Always-on and global rules share 20,000 tokens, and the largest are demoted to file pointers | A missing or invalid `trigger` discards a rule silently |
| Moltis | Per directory: `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md`, `.cursorrules`. In the project directory only: `.claude/rules/*.md`, `.cursor/rules/*.md` and `*.mdc`. Only in a session that is bound to a project | Project directory up to the filesystem root. Never below the project directory | Outermost first. No `@AGENTS.md` expansion, so a shim and its target load as two files | 8,000 characters for all files together. Moltis keeps the start and cuts the end, with a notice | Loads only in a private context. A shared room gets no project files |

Client notes:

- Claude Code does not read `AGENTS.override.md` or `AGENTS.local.md`. A `CLAUDE.local.md` alone stops it from reading `AGENTS.md`.
- A `pi-subagents` worker receives no project instruction file unless its agent sets `inheritProjectContext`.
- Antigravity inlines only `@[label](path)` includes. A bare `@filename` does not inline.
- A spawned Moltis worker receives no project instruction file. It reads one with a tool only when its prompt says so.

## Legacy and migration sources

Cursor, GitHub Copilot, Aider and Gemini CLI. Gemini CLI is enterprise-only and not tuned for Gemini 4, so treat `GEMINI.md` and `.gemini/settings.json` as migration sources.

| Tool | Primary | Path-scoped rules |
| --- | --- | --- |
| Cursor | `.cursorrules` | `.cursor/rules/*.mdc`, with YAML frontmatter for path globs |
| GitHub Copilot | `AGENTS.md` | `.github/instructions/*.instructions.md` |
| Aider | Configured in `.aider.conf.yml` (`read: AGENTS.md`) | None |
| Gemini CLI | Configured in `.gemini/settings.json` (`context.fileName`) | None |

## Discovery list

Search the repo for all of these when creating, updating or consolidating:

```
AGENTS.md
AGENTS.override.md
CLAUDE.md
.claude/CLAUDE.md
CLAUDE.local.md
GEMINI.md
.claude/rules/*.md
.agents/rules/*.md
.cursorrules
.cursor/rules/*.mdc
.github/instructions/*.instructions.md
```

Plus any file referenced by:

- `.aider.conf.yml` (`read:`)
- `.gemini/settings.json` (`context.fileName`)
- Codex `project_doc_fallback_filenames` config

## Conflict and precedence rules

- User instructions override every instruction file on every client.
- Only Codex lets a closer file override the root. Claude Code, OpenCode, Pi, Antigravity and Moltis combine the levels without resolving conflicts, so treat every level as additive.
- Codex and Pi `AGENTS.override.md` replaces the `AGENTS.md` at the same level.
- Claude Code `CLAUDE.local.md` is gitignored by convention. Use it for per-developer additions, not shared rules.
