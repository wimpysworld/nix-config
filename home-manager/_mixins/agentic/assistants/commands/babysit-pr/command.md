## Babysit PR

Watch GitHub PR `$ARGUMENTS` until a live read verifies merge or the run exhausts 16 shifts or eight hours, whichever comes first. Fix the CI failures the PR caused, triage flakes, answer reviews, then keep watching for merge. Readiness is not completion. Ask for the PR URL only if `$ARGUMENTS` is blank.

Resolve named workflows through the available skill catalogue, configured skill roots, or repository command source. Read their bodies before use. Supply exact arguments, this command's authority, and the return contract. For every commit, follow the `make-commit` flow in this context, with its commit message rules, and without generated launch wrappers. The coordinator owns every specialist dispatch for this command. Workers return directly and launch no agents.

If another agent launched you, take the live read under **Readiness and completion** once, report the PR state, and return. Start no watches, do not dispatch, and change nothing.

### Authority

The user's invocation of this command supplies consent for: commit, push, `gh-review-reply`, `gh-review-resolve`, `gh-review-unresolve`, `gh run rerun --failed`, `gh pr update-branch` in the one case named under **Triage failures**, `gh pr edit --add-reviewer` to re-request a review, and tracker issue creation and comment. A printed `/babysit-pr` or `$babysit-pr` suggestion, a command name, or a maintenance read supplies no authority. Honour user opt-outs and later stops.

Forbidden throughout: merge, close, approve, release, force-push, `gh workflow run`, and any change to a PR the user does not own. Never use raw `gh api`; use dedicated subcommands, and `gh-api-safe` for raw reads.

Restate this authority in every worker packet, as `delegate-task` requires.

### Preconditions

Check these before any mutation, in one turn. If one fails, report `blocked`, not successful completion, and state the reason.

- The working tree is clean: `git status --porcelain`.
- The local branch has not diverged from its remote: compare `git ls-remote origin refs/heads/<branch>` with `git rev-parse HEAD`.
- The PR is open and is not a draft.
- The authenticated user owns the PR. Use the live read below for the author, head repository and owner, head branch and SHA, base branch, URL, state, and draft status. Match these against the intended PR, local branch, origin, and checked-out commit. Use `gh-api-safe user --jq .login` for the authenticated login. Stop on a mismatch before any mutation. Never mark a draft ready to pass this check.

### Repository classification

Classify only before the first commit or Linear write. Use the verified PR's base repository and any explicit user classification.

<!-- include: repository-classification -->

Keep signing checks separate from ownership. When classification is `work`, require `$PWD` under `~/Chainguard/*/` before the first commit so gitsign applies. Stop otherwise. For an unknown classification, skip Linear writes.

### Link the task

Resolve the linked tracker only when a flake needs filing. Then load the `task-mechanics` skill and the reference for that tracker. Resolve the linked issues from the Git evidence by its shape rules: `Refs:` trailers on the PR commits, issue-key tokens in the branch name for Linear, and the PR's `closingIssuesReferences` for GitHub. The branch name already links a Linear issue, and the `Closes` line in the PR body links a GitHub issue, so no attach step is needed. Use the tracker of the first linked issue.

### Readiness and completion

Read live state once per transition: at run start, after a watch returns, and after a push. That read serves the preconditions, the shift entry, and **Next shift**. Do not repeat it until state can have changed.

```sh
gh pr view <url> --json author,headRepository,headRepositoryOwner,headRefName,baseRefName,url,isDraft,state,reviewDecision,mergeStateStatus,reviewRequests,latestReviews,reviews,headRefOid
gh pr checks <url> --required --json name,state,bucket
```

The PR is ready when all of these hold on the current head:

- Every required check has bucket `pass` or `skipping`. A failing check outside the required set is reported, not fixed.
- No review thread remains after the filter under **Answer reviews**. Check unresolved threads and newer substantive reviewer findings in resolved threads before reporting readiness.
- `reviewDecision` is `APPROVED`, or `null` because the branch protection requires no review.

Being behind the base is not a fault. `mergeStateStatus` `BEHIND` with green checks does not end the run. Never run `gh pr update-branch` to chase the base. `DIRTY` is a merge conflict for the user: report `blocked` and stop.

The merge is the user's. When ready, report `ready-awaiting-merge` and keep watching. Only a live `state: MERGED` read verifies merge. A closed, unmerged PR is `cancelled`, not successful completion. Do not infer merge from checks, approvals, watch exit status, or readiness.

### The loop

Create one run record before preconditions: start time, absolute eight-hour deadline, and zero shifts started. Preserve per-check fix attempts, per-head reruns and branch updates, and review re-requests throughout the run. Never recursively invoke this command or renew its budget after a fix.

At shift entry, check the deadline and shift limit, then increment shifts started exactly once. Idle shifts count. Each shift uses the latest live read above. Scan review threads through `gh-api-safe` at run start, and later only when a review, a review comment, or the head changed since the last scan. Apply **Answer reviews** and complete its single-pass phase if findings remain. That phase returns to **Next shift**, not to a final response. Count the phase as part of this shift, not each inner fix, commit, push, or reply.

Set every watch and review phase deadline to the earlier of 30 minutes from phase start and the run deadline. Bound other phases, worker packets, and tool waits by the remaining run time too. Check time before each dispatch or mutation and after every return. At the deadline, start no further work. Collect completed results and checkpoint unfinished work without discarding edits.

If required checks have failed, complete the applicable triage and correction phase, then return through **Next shift**. Otherwise, start the watches as background shell jobs that report through native completion notification. Bound each one with `timeout` at the phase deadline. Never reset the cumulative 30 second sleep-polling budget. Which watches run depends on what is outstanding:

| Outstanding | Watches for this shift |
| ----------- | ---------------------- |
| Checks pending | CI watch and review/state watch |
| Checks green, threads or approvals outstanding | Review/state watch only |
| Ready, awaiting merge | Review/state watch only |

- **CI watch**: `timeout <seconds> gh pr checks <url> --required --watch --fail-fast`. It returns as soon as the required checks conclude or one fails.
- **Review/state watch**: `gh-pr-watch <url> --state-dir <new-private-directory> --timeout <seconds>`, where the client provides a PTY. It watches reviews, approvals, state, head, and aggregate check changes through native `watch`. Read its final JSON or `result.json`: exit 0 means changed, 124 means deadline, 1 means error, and 130 means interrupted. None proves merge. Treat errors as blocked, not unchanged.

When the client has no background job with completion notification, dispatch one fresh, read-only worker per watch through `delegate-task`, with the same commands and absolute phase and run deadlines. A worker stops at its deadline and reports. When no PTY is available for `gh-pr-watch`, use another verified native notification or blocking facility with the same coverage, or return `capability-blocked`. A one-shot read is not a watch. Never invent a helper or move a sleep-polling loop into one. Source configuration alone does not prove that the helper is installed.

Bind each watch to the verified head SHA. On every return, take the live read before using its result. Stop obsolete watches and discard results for an older head. A CI watch alone does not establish continuous review or merge coverage. Record each background job identifier. Name every follow-up worker, and any watch worker, `babysit-pr-<owner>-<repo>-<number>-<role>`, for example `babysit-pr-noughtylinux-development-42-ci`. `finish-pr` stops these jobs and workers before deleting the branch.

The coordinator never sleeps and never polls. It acts on watch returns, phase completion, or deadlines. Watches never edit files. Dispatch follow-up fixes to fresh workers and serialise working-tree changes. If monitoring is unavailable, finish bounded actionable work, then checkpoint `capability-blocked`. Do not repeatedly dispatch one-shot readers or consume idle shifts to simulate waiting. State that no background monitoring continues.

### Next shift

Every corrective phase returns here: CI fixes, review fixes and replies, flake reruns, permitted branch updates, and review re-requests. A watch event or an idle watch deadline returns here too. Verify every push. Use the live read taken for that transition. Discard stale watches before continuing. Preserve all attempt counters.

Close the current shift with its status line. If merged, report `merged`. Otherwise, if 16 shifts have started or the run deadline arrives, report `budget-exhausted` unless a final live read verifies merge. Bound that read by the remaining run time and reserve time before the eight-hour deadline. If no time remains, use the last verified snapshot and state its time. A correction during shift 16 never starts shift 17. When budget remains, start the next shift automatically without another permission question or command invocation.

User stop and closed-unmerged state are `cancelled`. Safety, authority, identity, signing, push verification, conflicts, repair limits, and unavailable monitoring are `blocked` exceptions. Report their reason, not readiness as success. Stop owned watches on terminal exit. On interruption, record PR identity, start/deadline/elapsed time, shifts started, current phase and head, all counters, and watch identifiers with their actual status. Resume from that checkpoint and live state without resetting the budget or counting the interrupted shift twice. Exhaustion requires an explicitly requested new run, not automatic renewal.

### Triage failures

When a required check fails and `mergeStateStatus` is `BEHIND`, first read the failed log. If the log names a file that the PR changed, treat the failure as caused by this PR and skip `gh pr update-branch`. Otherwise run `gh pr update-branch` once for that head. Return through **Next shift** and watch the refreshed head before blaming the PR. A stale base produces false attributions. This is the only use of `gh pr update-branch`.

Then sort each failure:

- **Caused by this PR**: the failure traces to code the PR changed.
- **Flaky and unrelated**: infrastructure, a failure that also fails on base, or a check untouched by the diff.

State the evidence for each call.

### Fix what the PR caused

Dispatch one fresh fix worker per distinct failure, one error each. Run fix workers serially, even when their fixes do not overlap. Read-only watches can run in parallel. Each worker makes the smallest fix, verifies locally where practical, and returns the files changed and why. The coordinator then follows the loaded `make-commit` body and pushes with an explicit refspec: `git push origin <branch>`. A bare `git push` depends on tracking configuration that may be absent, and pushes nothing when it is. Never pass `-u`: a sandbox mounts `.git/config` read-only, so the upstream write fails after the push has already landed.

Verify the push landed before you watch, reply, or report the fix. Run `git fetch origin <branch>`, then compare `git rev-parse HEAD` against `git rev-parse FETCH_HEAD`. Report a mismatch and stop. Never trust the exit status alone: a push that matches nothing reports success while doing nothing, so CI never runs and the pull request sits on stale code.

Two fix attempts per distinct check is the limit. Report a third failure; do not fix it again.

### Handle flakes

Run `gh run rerun --failed` once per head SHA. A second flake on the same SHA is not a flake; treat it as caused by the PR.

Then record it in the tracker that **Link the task** resolved. Search first for an open issue naming the same check and comment on it rather than filing a duplicate.

- **Linear, or no linked issue**: find the existing flake bucket project, then follow `create-task` with the `new` role to file into it. Do not create a project. If none exists, report the missing project and continue without filing. Apply the Linear reference's creation-assignee policy. One project name, used in both workspaces: `Triage and reduce encountered CI flakiness by 50%`. No cycle in the name, and no cycle on the issue. The project is perpetual and reused. The user closes it and creates its replacement on their own schedule, so this command neither knows nor cares about that rollover. Workspace guard: the connected Linear instance is personal when the `WW` team, Wimpy's World, is visible, and work when the Linear team in the work profile, `~/Chainguard/.agents/work-profile.md`, is visible. The guard picks the destination, never the project name. File work into the work profile's team and personal into the `WW` team. If the repository classification is unknown or the visible instance disagrees, skip the Linear step, report the missing or mismatched classification, and carry on with the rest of the loop.
- **GitHub Project**: run `create-task` against the project the linked issue sits on, so the flake lands as a `Bug` issue in the PR's repository on the same board.

Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it before writing that comment, and name it in the worker packet if a worker writes it. The comment publishes under the user's name. State the check, the evidence that it is flaky, and the head SHA. Nothing else.

### Answer reviews

Thread filter, used by the shift scan and the review/state watch alike: skip resolved threads (`isResolved: true`) unless the most recent comment is a substantive finding from a reviewer after the comment that resolved or refuted the thread, skip threads whose most recent reply came from the user, and skip outdated threads. When a resolved thread carries a newer substantive reviewer finding, run `gh-review-unresolve <review-comment-url>` on it, judge it, and address it like any other open thread. This is the same filter `address-code-review` applies.

When a review or review comment lands, follow the `address-code-review` body here with the exact PR URL. Ignore its generated launch wrapper. Keep orchestration, staging, commits, push, and replies in this context. Apply the earlier of its 30 minute phase deadline and the run deadline. Only this coordinator dispatches finding workers, with that deadline and no delegation. Report progress when judging ends and fixing starts. On completion or deadline, collect completed work and report the threads answered. Re-request reviews as allowed below, then return through **Next shift**. Resume outstanding threads from live state while budget remains.

That workflow owns the review cycle within this command. It skips handled threads, judges each finding, dispatches fixes, commits, pushes, replies, and resolves threads as its rules allow. Report its result and do nothing further with those threads.

When `reviewDecision` is `CHANGES_REQUESTED` and the fix for that review has been pushed, re-request the review once from that reviewer with `gh pr edit <url> --add-reviewer <login>`. Approvals are given by people. Never approve, never nudge anyone outside GitHub, and never treat a wait for approval as a fault.

### Output

Print a short status line at the end of each shift: head SHA, checks, threads outstanding, `reviewDecision`, shift number. End with a summary:

- `merged`, `budget-exhausted`, `blocked`, or `cancelled`, with the verified reason and latest readiness state.
- Every failed check, its group, and the evidence.
- The fixes and the files touched.
- Tracker issues created or commented on.
- Review findings addressed, with threads replied to and resolved.
- Approvals still outstanding, and from whom.
- Anything skipped, with the reason.
- For blocked or interrupted runs, include the checkpoint and `Resume: /babysit-pr <url>` or `Resume: $babysit-pr <url>` on Codex. Require that checkpoint on resume. For exhausted runs, label any follow-up as a new run requiring an explicit request. Do not print a resume action after merge or user cancellation.

### Constraints

- British English throughout. Short sentences, active voice, no filler.
- Unsigned commits on personal repositories are expected under Fence. They are not an error.
- Never merge, close, approve, force-push, publish a release, or dispatch a workflow.
- Never run `gh pr update-branch` except once per head for a failing check on a behind branch.
- Never use raw `gh api`.
