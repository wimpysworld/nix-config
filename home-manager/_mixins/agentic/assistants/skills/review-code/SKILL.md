
# Review Code

Run a substantive review of a change and write a findings report. The caller supplies the review target, the lens, the severity bar, and the report name. This skill supplies the method.

Keep GitHub access read-only. For PR metadata, diffs, comments, reviews, threads, and status, follow the global GitHub read rule: prefer dedicated `gh` reads, then `gh-api-safe`; otherwise use only documented, clearly read-only GitHub MCP operations. Never use a GitHub MCP mutation or a tool whose effect is unclear. Posting is a separate step.

### Execution mode

Direct worker mode applies when the caller selects it or this skill runs inside a worker. Complete all assigned concerns directly, including security. Do not launch agents or execute generated launch wrappers. A complete-review worker owns the full review and final report. A review-lane worker completes only its assigned lane and returns directly to its parent.

In direct worker mode, read surrounding source, verify evidence, deduplicate findings, and pressure-test blocking findings yourself. Where practical, build and run relevant tests, restore repository state afterwards, and distinguish environmental failures from change-caused failures. Keep the caller's lens, severity bar, and coverage.

Coordinator mode applies only to a coordinator that does not select direct worker mode. It retains the fan-out, delegation packets, fallback files, retries, resumed workers, and selective independent verification below. Loading this skill grants no coordinator authority.

For a complete review in either mode, add a topic sweep. Search Linear for related issues and Slack for recent conversations on the same domain, not only what the change links. Use that context to understand prior contributions and avoid undoing them. Keep the sweep read-only, with no comments or posts.

### Input Resolution

Resolve the target to a diff before anything else:

| Input | Reviewed diff |
| --- | --- |
| PR URL or number | GitHub read path: diff plus description, metadata, comments, reviews, and status |
| Branch name | merge-base with the default branch, to the branch tip |
| The default branch itself | `origin/main..main`, the unpushed commits; if there are none, stop and ask what to review |
| Worktree path | staged and unstaged changes against HEAD |
| Commit SHA | that commit alone |
| No argument | the current worktree's changes |

Record the full head commit SHA in the private report. It is a guard for `post-code-review` and never appears in a review comment.

### Report Location

Use `review-report-path` for report storage. The calling command supplies `<review-name>.md`.

### Process

For a complete review, follow every step below that applies to your mode. Review-lane workers perform only their assigned checks and return findings. The parent owns the final report for those lanes.

1. Apply `communication-rules` before writing anything. Read it first unless its complete, current instructions are already in this context.
2. Apply `contribution-voice` when wording findings. Read it first unless its complete, current instructions are already in this context. The report itself stays private, but `draft-code-review` lifts these findings into a comment posted under the user's name, so they must already read as the user wrote them.
3. Resolve the input to a diff and gather context, per **Input Resolution**.
4. Apply `review-report-path` to the resolved target before writing the report or, in coordinator mode, starting workers. Reuse supplied paths. A complete-review worker allocates one exclusive run only when none is supplied.
5. In direct worker mode, inspect all assigned concerns yourself. In coordinator mode only, fan out to workers, per **Fan-out**. Name each worker's fallback findings file in its packet, `<run-dir>/findings-<concern>-<worker-id>.md`, so no two collide. Never reuse a fallback path.
6. In coordinator mode only, re-request once from any worker whose native completion notification arrives without findings. The follow-up carries a one-line recap of its scope, the two or three questions that matter most named concretely, and an instruction to reply in text rather than write a file. A worker that fails twice is your own work to finish, to the same standard, not a gap in the report.
7. Deduplicate overlapping findings before verification. Pressure-test every qualifying blocking finding, per **Adversarial pressure-test**. When the target is a pull request, also inspect all inline threads in `reviewThreads` (both unresolved and resolved). Verify whether each unresolved thread is a valid defect or a false positive, and match overlapping findings to their existing thread URL (`https://github.com/<owner>/<repo>/pull/<n>#discussion_r<id>`) even when another reviewer already resolved that thread.
8. Synthesise one report at the derived path: resolved target, full reviewed head SHA, caller-supplied lens and severity bar, summary of the change, verification performed, deduplicated findings, and conclusion. Put `Target`, `Reviewed SHA`, `Lens`, and `Severity bar` fields before the Summary heading, so follow-up and posting commands can recover the review contract. Add a `Size` field after them: lines added and removed, split into code and tests, for example from `git diff --numstat`. The `Size` field reports facts only and sets no limit. In coordinator mode, worker replies and durable fallback files are the record. Read a findings file only as a convenience where one exists. In direct worker mode, use your own verified evidence. Drop duplicate findings in either mode. Every section except Findings is evidence for the user, never material for a comment, so mark none of it for reuse. Write each entry in Findings with one placement prefix line followed by the three-sentence body, because Findings is the only section `draft-code-review` reads:
   - `Inline: <repo-path>:<line>` or `Inline: <repo-path>:<start-line>-<end-line>` for a net-new finding anchored to the RIGHT side of the pull request diff.
   - `Reply: <review-comment-url>` when an existing inline thread (unresolved or resolved) already covers the finding. The body states the independent proof or reproduction that reinforces the thread instead of creating a duplicate comment, and posting reopens the thread if it was resolved.
   - `Refute: <review-comment-url>` (or `Refute-Resolve: <review-comment-url>` for an automated bot thread such as `cubic-dev-ai`) when an existing unresolved inline thread is a verified false positive. The body gives the concrete evidence that disproves the thread.
   - `General` only when a finding cannot anchor to any file in the pull request diff.
9. Deliver the conclusion and every finding the user must act on, in house style (the `communication-rules` skill). Report the path. The file keeps the full report.

### Fan-out

This section applies only in coordinator mode. Delegate to workers, in parallel where possible. Divide the review by concern, or by area or file group when the diff is large: for example correctness and logic, security, tests and behavioural regressions, and right-sizing.

Launch no more lanes than the free worker capacity under the global cap. Lane workers stay active until the pressure-test round closes, so a queued lane can never start. An active worker is one that you launched and have not stopped, including a worker that returned and waits for a pressure-test resume.

The coordinator alone plans and dispatches this review. Review-lane workers complete their assigned lane and return directly. They never launch agents or invoke orchestrating commands.

Keep each packet's attack list short, around three or four concrete targets. A long multi-target packet correlates with a worker stalling and returning nothing. Split the concern across two workers instead of lengthening one list.

Route the security concern to `dibble` workers. Donatello implements; Dibble is the security specialist.

Each worker's delegation packet must instruct it to:

- Never launch another agent or invoke an orchestrating command. Complete the assigned review lane and return its findings directly to the caller.
- Read the surrounding code in the working tree to understand the change in context, within its assigned concern or area.
- Where practical, verify conclusions by building and running the relevant tests on the reviewed code (for example in a temporary worktree), restoring repo state afterwards. Distinguish environmental test failures (also failing on the base branch) from failures the change caused.
- Apply the lens and severity bar the caller set. Do not widen them. Apply the **Right-sizing** check within the assigned lane.
- Apply `contribution-voice` to every finding. Read it first unless its complete, current instructions are already in the worker's context.
- Return its findings in its final reply. The reply is the deliverable: a reply that does not contain the findings is a failed task, whatever else it did. Each finding carries `file:line` references, severity, and why it matters.
- Reply "my area is clean" when it is. That is a complete, valid reply and still has to be sent.
- Copy the findings to the file its packet names as a fallback, never as the primary channel. Where the Write tool is refused, a shell heredoc writes the file instead. Never retry or fight a refused write, and never let a blocked write stop the reply.
- Keep GitHub access read-only. Never use GitHub MCP mutations.

### Adversarial pressure-test

Accept clean reports as complete. Do not launch verifiers for reports with no actionable findings.
In coordinator mode only, use an independent verifier for a concrete unresolved question or an explicit user request.

For each finding rated medium or higher that would justify blocking, adversarially verify its preconditions against deployment reality. In direct worker mode, perform this check yourself without delegation. In coordinator mode only, send one follow-up to the worker that raised it (resume its existing context). Does the threat or failure mode arise in the deployed configuration? Check the actual runtime context (what executes where, isolation, who can read what, what gets logged or persisted), not just the diff. Downgrade findings whose preconditions do not hold. Where the worker cannot be reached, pressure-test the finding yourself to the same standard, rather than letting it through or dropping it.

This step stops false positives reaching a human. Do not skip it and do not soften it.

### Right-sizing

Apply this check under every lens. Follow the `yagni` skill for the scope and test rules. Use the linked task, plan, or pull request description as the scope reference. When none exists, use the change's stated purpose and say so in the report.

Report over-delivery as findings, in the same way as missing work:

- Code that traces to no stated requirement.
- Abstractions with one implementation.
- Speculative options, flags, or extension points that no requirement names.
- Bundled changes that serve separate needs. The fix asks for separate changes.
- Tests that name no defect, and tests that no gate runs.

A missing-test finding must name the critical path and the defect that no existing check catches. Drop the finding when you cannot name both. The fix for an over-delivery finding names what to delete or split out.

### Constraints

- British English throughout. Lead with conclusions. No filler.
- Every worker and the final report must keep feedback succinct and actionable. In coordinator mode only, name `contribution-voice` in each delegation packet and require its complete, current instructions in that worker's context.
- A finding is three sentences at most: the defect, the proof, the fix. One `file:line` reference is the proof; a second instance of the same defect adds nothing. No headings inside a finding, no restating the diff back at the reader, and no paragraph explaining that the surrounding code is correct. A finding that runs to five paragraphs is over budget, whatever its severity.
- The report is the only deliverable. Do not draft a review comment and do not state a verdict; `draft-code-review` owns that.
