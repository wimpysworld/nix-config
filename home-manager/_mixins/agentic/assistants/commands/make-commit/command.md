## Make Commit

Create one Git commit from the intended durable work, with a Conventional Commits message. This command stages selected paths and runs `git commit`. It never pushes.

Run in the current context, because it holds the change intent. Do not launch a sub-agent or a Task, and do not read another command or skill. The rules below are complete. One exception: when the staged diff is large and this session did not write it, the coordinator delegates the whole command to `garfield`. A worker never delegates this exception.

### What to commit

- Keep all already-staged content. Do not reset, unstage, restore, or edit it.
- Add an unstaged change only when it clearly belongs to this commit. If a path is ambiguous, ask before staging it.
- Never stage a non-durable working document: an overview, proposal, plan, alignment, validation, research, decision, handover, or phase or task note, or a file marked `working document, not for commit`. A durable document is intended project documentation, for example a README, docs page, ADR, changelog entry, or a user-named durable record.
- Stage with one path-limited `git add -- <path> ...`. A directory path is allowed only when `git status` shows that every changed file under it belongs to this commit. Never use `git add .`, `-A`, `-u`, or broad globs.
- For a partly staged file, read its unstaged diff with `git diff -- <path>`. Add it only when every remaining change belongs to this commit.

### Steps

1. Run `git status --short --branch`, `git diff --staged --stat` and `git log --oneline -10` as separate calls in one turn.
   - When this session did not write a change, read its full diff in the same turn: `git diff --staged` for staged work, `git diff -- <path>` for unstaged work.
   - For work that this session wrote, the statistics are enough. Do not read its full diff.
2. Stop if status shows a staged non-durable working document.
3. Draft the message from the known intent and the rules below.
4. Stage, check and commit in one call, in this order. Omit `git add` when nothing extra needs staging:

   ```sh
   git add -- <path> ... && git diff --staged --check && git commit -F - <<'MSG'
   <message>
   MSG
   ```

   The quoted delimiter keeps the message unchanged. If a step fails, stop and report the failure. Do not retry with broader staging.

### Message

<!-- include: commit-message-rules -->

### Output

Take the short SHA from the `git commit` output. Run no extra `git log`, statistics or status call unless the result is unexpected.

````markdown
Committed: <short-sha>
Message:
```
<verbatim commit message>
```
Excluded:
- <unstaged non-durable working document left out, or none>
````
