## Project Polish Comments

Comment-quality pass. Arguments: $ARGUMENTS

The optional first argument is the paths to polish; the optional second is the scope. Polish ensures comments are accurate and good enough to orient humans and agents new to the codebase. Improve weak comments where you can; remove only when a comment merely restates the code. This is an improver, not a cleanser. Comments only - any edit that touches logic is out of scope: flag it, never make it.

Default the paths to the working tree's changed files; if there are none, the whole tree. The scope narrows the paths (a subtree, a symbol, or "all").

### Fan-out

<!-- include: project-fan-out -->

### Workflow

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it. Comments ship in the repository under the user's name, and its cut pass is what the Improve rules below ask for. Name the skill in every worker packet. Require its complete, current instructions in each worker's own context before dependent work
3. Resolve the paths to a file set; apply the scope as a filter
4. If the set spans multiple directories, fan out to `donatello` workers, per **Fan-out**. Each worker returns its per-file counts
5. Read each file and classify every comment: correct, improve, preserve, or remove
6. Edit comments only; leave code untouched
7. Run the project's formatter and tests once, after every edit, to prove behaviour is unchanged. A worker that another agent launched skips this step and reports its edited files. The coordinator runs this step once, after every worker completes
8. Report per-file counts plus any behavioural concern you refused to touch

### Correct - fix inaccuracy first

A comment that no longer matches the code is worse than none. This is the priority.

- Rewrite drifted, misleading, or outdated comments to describe current behaviour
- Replace hardcoded line-number references (`parser.go:619`) with a semantic anchor - name the function, symbol, or purpose so the comment survives code movement
- Rewrite past-tense regression-guard or process prose into present-tense design language describing what the code is and why
- Replace em dashes (—) and en dashes (–) in comment prose with a full stop between independent clauses, a comma otherwise. Leave dashes inside code, string literals, URLs, and structured markers untouched

### Improve - strengthen and orient

- Expand a comment that states what but omits a non-obvious why
- Shorten a wordy comment: keep the fact and the why, cut the narration the code already shows. Collapse a multi-line block to one line where the point survives; prefer terse notation (`e.g.`, `GL/Vulkan libs`) over long prose. Trim docstrings to a one-line summary when the body or signature shows the rest
- Add doc comments to exported or public symbols that lack them
- Add module, file, or function-level orientation where a newcomer (human or agent) would struggle to grasp purpose or non-obvious context

### Preserve - never delete

- The why: technical rationale, design decisions, invariants, concurrency and unsafe contracts, security notes
- Compiler and tooling directives and structured markers: `//nolint`, `//go:*`, build tags, substantive `TODO`/`FIXME`, IDE and doc pragmas. These are not prose
- Doc comments on exported or public symbols

### Remove - the narrow exception

Delete only when the comment adds nothing a reader cannot see in the code:

- Self-evident narration that restates the next line (`Sort by name` above a sort, `Iterate through configs`, `Add to list`)
- Dev-process metadata: task, phase, and ticket numbers, and changelog history baked into comments. Keep the durable technical rationale; drop the project-history narration
- Filler: "for now", "we document the behavior", past-tense narration of what the author did

### Per-File Output

```markdown
**Comment Pass:**
| File | Corrected | Improved | Removed |
|------|-----------|----------|---------|
| `path/to/file` | 2 | 2 | 1 |

**Verification:**
| Check | Result |
|-------|--------|
| Formatter | ✅ Pass |
| Tests | ✅ 47 passed, 0 failed |

**Flagged (not touched):** [behavioural concerns spotted, with file and reason - omit if none]
```

### Constraints

- Touch comments only; if a fix needs a code change, flag it and move on
- Preserve existing comment style and language conventions
- Behaviour must be identical before and after; the test run proves it
