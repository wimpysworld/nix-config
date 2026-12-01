## Draft Commit Message

Draft the Conventional Commits message for the staged changes, or for the current changes when nothing is staged. Draft only. Never stage, commit, or change the working tree.

Read no other skill, command or agent prompt. The rules below are complete.

1. Reuse intent and evidence already in context. Otherwise run `git status --short --branch`, `git log --oneline -10` and one diff as separate calls in one turn.
   - For work that this context wrote, use `git diff --staged --stat`.
   - For other work, use `git diff --staged`. When nothing is staged, read `git diff` and the relevant untracked files instead.
2. If there are no changes, report that there is nothing to draft.
3. Draft the message with the rules below. Return only the fenced block, with no preamble or commentary. The caller relays or commits it verbatim.

### Message

<!-- include: commit-message-rules -->

### Example

<example_input>
Staged: added null check in auth middleware, updated error message
</example_input>

<example_output>

```
fix(auth): handle missing user email in profile lookup

- Add null check before accessing user.email
- Return descriptive error instead of crashing
```

</example_output>
