## Post Code Review

Post one GitHub review to the target pull request. The comment body is the user's own text when the input carries some, and a `draft-code-review` draft when it does not.

This command mutates GitHub state and speaks as the user. Treat explicit human invocation of this command as consent for those actions. Never use raw `gh api`.

Resolve `draft-code-review` through the available skill catalogue, configured skill roots, or repository command source. Read its workflow body and follow it in this context without its generated launch wrapper. Supply the exact selected report path as its argument. Apply its read-only restrictions to the draft phase only. Preserve its fenced comment, then resume this command's authorised posting phase and confirmation step.

### Verdict and body

`$ARGUMENTS` is an optional verdict followed by optional comment text. When the first word is `approve` or `comment`, that word is the verdict and the rest is the comment text. Otherwise the verdict is `comment` and the whole of `$ARGUMENTS` is the comment text.

When `$ARGUMENTS` carries comment text, that text is the comment body, verbatim. Never rewrite, trim, or extend it. When it carries none, draft the body with `draft-code-review`.

There is no `changes` verdict: a `--request-changes` review blocks the pull request until the user dismisses it, so that call is the user's alone, made outside this command. There is no reject verdict: GitHub has no reject state, and closing a contribution is `gh pr close` and out of scope for this command.

`gh pr review --approve` is permitted under Fence. GitHub itself refuses approval of your own pull request, so an approve attempt on your own PR fails by design, not by a Fence rule.

### Process

Run each command separately. Do not chain commands with `&&`, `;`, or `|`.

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before starting. The rules never apply to user-supplied comment text, which stays verbatim
2. Resolve the target pull request. If the review targeted a local branch, worktree, or commit rather than a pull request, stop and say there is nothing to post to
3. When `$ARGUMENTS` carries comment text, take that text verbatim as the comment source and skip to step 7. Do not select a report or validate a review SHA
4. Load and follow the `review-report-path` skill for its path and safety rules. For this command only, replace its multi-report selection rule with these rules. Derive the project and pull request target, then search every `run-*` directory for that target. Consider only complete, non-empty regular files named `code-review-mine.md`, `code-review-colleague.md`, `code-review-community.md`, or `code-review-again.md`. Ignore run directories that contain no candidate report, including empty and fallback-only runs, and ignore `findings-*.md`, `*-findings*.md`, and all unrelated files. Stop with a clear error if one run contains more than one candidate report. For each candidate run, extract the UTC timestamp in the exact `YYYYMMDDTHHMMSSZ` form from its `run-<timestamp>-*` directory name and validate it as a real UTC date and time. Stop with a clear error if a candidate run has a malformed timestamp. Select the sole candidate report with the greatest timestamp. Stop with a clear error if multiple candidate runs tie for the greatest timestamp. Never ask the user to choose a historical report. If no candidate report remains, list the available target directories and stop, saying that a review must run first. Never delete or overwrite a run directory or report
5. Follow the loaded `draft-code-review` body with the exact selected report path as its argument. Preserve its fenced comment verbatim as the comment source
6. Compare the pull request's current head SHA against the SHA recorded when the selected review ran. If it has moved, stop and report that the contributor pushed during the review, so the findings may no longer apply. Do not post. This guard is internal; never write a SHA into the comment body
7. Show the exact comment body and the verdict, and confirm before posting
8. If the comment source came from `draft-code-review`, strip the outer Markdown fence lines and split the entries by their placement prefix (`Inline: <repo-path>:<line>`, `Reply: <review-comment-url>`, `Refute: <review-comment-url>`, `Refute-Resolve: <review-comment-url>`, `Resolve: <review-comment-url>`, or `General`). Treat an unprefixed approval body as a `General` body. Write each `Inline:`, `Reply:`, `Refute:`, and `Refute-Resolve:` body (without the placement prefix line) unchanged to its own temporary file, and concatenate all `General` bodies in order into one general temporary file when any `General` body exists
9. Post each entry with its dedicated helper, never raw `gh api`:
   - For each `Resolve:` entry, run `gh-review-resolve <review-comment-url>`
   - For each `Reply:` entry, run `gh-review-reply <review-comment-url> --body-file <temp-file>` and then `gh-review-unresolve <review-comment-url>`, so that posting a finding reopens any thread that another reviewer resolved prematurely
   - For each `Refute:` or `Refute-Resolve:` entry, run `gh-review-reply <review-comment-url> --body-file <temp-file>`. Keep `Refute:` threads as-is. For `Refute-Resolve:`, also run `gh-review-resolve <review-comment-url>`
   - When one or more `Inline:` entries exist, submit them in one call with `gh-review-inline <pr-url> --commit <head-sha> --event <COMMENT|APPROVE> [--body-file <general-temp-file>] --comment <spec> --comment-file <temp-file> ...`
   - When the review posts any `Inline:`, `Reply:`, or substantive `General` finding (that is, a `comment`-verdict `General` comment that reports a defect, as opposed to an `approve` verdict or comments that report no defect such as pure `Refute:`, `Refute-Resolve:`, `Resolve:`, or no-defect notes), run `gh-review-withdraw-approval <pr-url>` once so that any prior approval by the caller on that pull request is withdrawn
   - When no `Inline:` entries exist, run `gh pr review <pr-url> --approve` for an `approve` verdict (adding `--body-file <general-temp-file>` when a general temporary file exists), or run `gh pr review <pr-url> --comment --body-file <general-temp-file>` when a general temporary file remains for a `comment` verdict
10. Report the pull request URL, the verdict posted, and each inline comment or thread reply posted

### Output

```markdown
Posted: <pr-url>
Verdict: <approve|comment>
Comment:
<verbatim comment body>
```
