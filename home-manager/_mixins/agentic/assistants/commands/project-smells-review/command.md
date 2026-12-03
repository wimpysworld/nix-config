## Project Smells Review

Find the bad patterns that an agent would copy into new code, and propose a cleanup and one guard for each. Load the `yagni` skill: a cleanup removes copies and adds no new machinery. The review edits nothing.

Runs a full-project review. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `smells-review.md` in the derived run directory. Each worker writes its fallback findings to `<run-dir>/<area>-findings-<worker-id>.md`, so no two files collide.

### Scope

<!-- include: tailor-scope -->

| Smell | Signature |
| --- | --- |
| Competing patterns | Sibling files do one job (error reporting, configuration reads, logging, module gating, script layout) in two or more ways, and no file states which way is current. Naming and convention drift count here |
| Insecure template | A credential, shell command, query, path, TLS or permission setting is written in an unsafe form where sibling code takes its model |
| Parallel implementation | Code re-implements an existing helper under another name or with different text |
| Copy drift | Near-identical blocks differ in one guard, default, flag or literal, and nothing states the reason |
| Swallowed error | A handler, a shell fallback to `true`, or an ignored return value discards a failure with no re-raise, error log or failure result |
| Silent fallback | A default replaces a missing or invalid input on a path where the caller must know that the input was absent |
| Accretion site | A function or file already does several jobs, and changes keep adding branches or parameters. Includes long functions, large files, long parameter lists and data clumps |
| Contradicted rule | `AGENTS.md`, a skill, a README or a template states a rule that existing code breaks |

Report a comment only when it misleads. Report an object-coupling smell only when it sits in code that other code copies.

Out of scope: dead code, speculative generality and test bloat (`project-yagni-review`), narrating comments (`project-polish-comments`). A Contradicted rule excludes a rule whose breach another review owns, such as tests that no gate runs (`project-yagni-review`).

### Fan-out

<!-- include: project-fan-out -->

Every packet names `penry`.

### Output

Rank the findings by spread risk, then by harm (security, hidden failure, change cost):

- High: three or more copies, an instance where code is copied from (a template directory, a scaffold, an example in `AGENTS.md` or a README, the most-imported module), or a copy added recently.
- Medium: two copies, or one copy in a file with many siblings of the same kind.
- Low: one instance in a leaf file. Omit a Low finding unless its harm is security or hidden failure.

Each finding gives:

1. The smell, from the table.
2. The copy count and every `path:line`, with the date of the newest copy from `git log`.
3. Why it is harmful here, in one or two sentences.
4. The canonical pattern: one `path:line` to follow. When no good instance exists, give a short snippet and say that the cleanup creates the first instance.
5. The cleanup: sub-tasks that remove every copy. Name any copy that stays, and the reason.
6. One guard. Choose a linter, formatter, eval-time assertion or CI check when one can detect the pattern. Otherwise propose one `AGENTS.md` line, worded per `write-agents-md`, that names the canonical pattern and its reason, never "follow existing code". Choose a skill or path-scoped rule when the guidance applies to one task or subtree. A one-off gets no guard.
7. The risk, Low, Medium, or High, with a reason, and the size from the `sizing` skill.

Aggregate from the worker replies, and merge copies of one smell across areas into one finding. Read a findings file only when a completed worker's reply omits its findings. Write the report to the derived path, then report that path.

### Restraint

- An empty report is a valid result. When no pattern would spread, say so and stop.
- Report only patterns in the code now.
- Recommend one cleanup and one guard per finding.
