## Finish PR

Complete one merged pull request, update every associated tracked issue in Linear or a GitHub Project, and remove only its verified branch refs.

On slash-command clients, use `$ARGUMENTS` as the optional head branch. On Codex, use the branch argument from the user's `$finish-pr` invocation. When blank, use `git branch --show-current`. Require one valid branch name, not a full ref, and reject a detached HEAD or the base repository's current default branch. Record the original branch before clean-up.

### Authority and invariants

Invocation authorises stopping this session's `babysit-pr` watches for the same PR, one marked tracker comment per associated issue, forward-only moves to the `done` role, exact-ref fetches, current-worktree switch or detach, a default-branch fast-forward, and verified local and remote head-branch deletion.

Do not merge or edit the PR, change other tracker fields, add or rewrite remotes, prune broadly, reset, clean, force the default branch, remove a worktree, or delete any unverified ref. Use bounded calls without retry loops. Keep tracker issues and Git phases independent.

Batch independent reads in one turn. Order only the writes that depend on each other.

### Resolve and prove

Proof takes two parallel turns. Make no write until both pass.

1. In one turn, read `git remote -v`, `gh repo view --json nameWithOwner,defaultBranchRef,url,isFork,parent`, and `gh pr list --state merged --head <branch> --json number,url,state,createdAt,mergedAt,headRefName,headRefOid,headRepository,headRepositoryOwner,baseRefName`.
   - When `isFork` is true, the base repository is `parent`. Run the `gh pr list` read again with `--repo <parent>`, and use the parent's default branch and URL in later steps.
   - Keep only candidates whose `headRefName` exactly matches the branch. Filter by head owner when a verified local remote supplies it. Never select by prose, recency alone, or an unmerged state.
   - Use a local branch tip only to choose among candidates whose `headRefOid` equals it. Continue only with one candidate that has `state = MERGED`, `mergedAt`, `createdAt`, a full `headRefOid`, and resolved base repository, head repository, and base ref. Stop before all writes when proof is incomplete.
   - Record the PR number for reads, the full head SHA for every later check, and the base repository's current default branch.
   - Canonicalise only SSH or HTTPS syntax and terminal `.git` in the fetch and push URLs of every local remote. Then require one unambiguous fetch remote for the exact base repository.
2. In the next turn, run these reads together:
   - `gh pr view <number> --json commits,closingIssuesReferences,reviews,comments`. This is the proven PR read. Later steps use it and do not read the PR again.
   - Fetch only the exact base default branch from the verified base remote into its remote-tracking ref, and record its commit.
   - `git ls-remote --heads <head-https-url> refs/heads/<branch>`. When the head repository is the base repository, use the base `url` from turn 1. Otherwise resolve it first with `gh repo view <head-owner/repository> --json url`. Use that HTTPS URL for all head-ref checks and deletion, including private forks, so that Git authenticates through the `gh` credential helper and needs no SSH key. Do not require a matching local remote.
   - The Git state batch under **Clean local Git state**.
3. Absence of the head ref means automatic remote deletion succeeded. One result must equal the PR head SHA. Multiple results, a different SHA, or uncertainty blocks destructive clean-up.
4. A missing or ambiguous base remote blocks dependent local work. A missing verified head HTTPS URL blocks remote deletion. Neither condition blocks tracker work.

After proof, run **Update the tracker** and the Git phases in parallel. Do the tracker phase in this context. Do not delegate it to an agent.

### Update the tracker

1. Load the `task-mechanics` skill. Collect issue references only from exact `Refs:` trailers parsed from the proven PR read's commits, from issue-key tokens in the head branch, and from its `closingIssuesReferences`, applying the shape rules in the skill and the `branch link` section of each tracker's reference. Deduplicate case-insensitively. Do not scan other prose or metadata for references.
2. Read the reference for each tracker found. Resolve every reference to the same canonical identifier. Treat matching issue branch or PR metadata as stronger evidence, but do not require that metadata or derive new references from it.
3. For a Linear issue, apply the workspace guard in the Linear reference's `Identity and lookup` section. Skip all Linear writes on a mismatch or uncertainty.
4. Draft from the reviews, review comments, PR comments, and commits in the proven PR read. Material follow-up is a reviewer finding and the change that answered it, or a scope change that a PR comment states. A commit is follow-up only when it comes after the `commit.oid` of the first review in the PR's commit list. If that commit is absent from the list, the review content alone decides. Do not read the timeline or checks, and never use author or committer dates.
5. Exclude the initial code and description, routine bots, labels, assignments, review requests, approvals without findings, check churn, merge mechanics, and clean-up. Do not infer missing events.
6. Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it. Draft one to three visible sentences that summarise material follow-up and the final result. When none occurred, say that the change merged without a material follow-up. Show no PR URL or number. End the source body with a blank line and then one plain line, `Merged at <full-head-sha>.`, with the full 40-character SHA and no backticks or HTML.
7. For each issue, read its comments and its current role. The record is already present when any comment holds the exact line `Merged at <full-head-sha>.` or the legacy marker `<!-- pr-done-workflow:<full-head-sha> -->` for the same SHA. If neither is present, post the comment as the reference's `durable record` section describes, including for terminal issues. If posting fails, skip that issue's status write and continue.
8. If the issue is already in the `done` or `inactive` role, preserve it. Otherwise move it to the `done` role as the reference describes. Never create a status.
9. Record `Comment: posted`, `already present`, or `skipped: <reason>` separately from `Status: moved to Done` or `skipped: <reason>`. Tracker failures do not block safe Git work.

### Stop the babysitters

If this session ran `babysit-pr` for this PR, stop its watches after the PR is proven merged and before any Git clean-up. Its watches are background shell jobs that run `gh pr checks <url>` or `gh-pr-watch <url>`, or fallback workers named `babysit-pr-<owner>-<repo>-<number>-<role>`. Stop the matching jobs through the client's own job control, and the workers through the platform's management action, as `delegate-task` describes. Stop only those for this PR, never another PR's watches or an unrelated job or agent. Record each one stopped in the report. If this session never ran `babysit-pr`, record `none running` without a lookup. When the platform offers no way to stop them, say so in one line and carry on. The watches also end on their own once the PR `state` leaves `OPEN` or their deadline passes.

### Clean local Git state

1. Read the Git state in one batch during proof: `git worktree list --porcelain`, `git status --porcelain --untracked-files=normal` in the current worktree, `git stash list`, and `git rev-parse refs/heads/<branch>`. Read the status of another worktree only when the list shows that it owns the head or default branch. Identify the current worktree, and map ownership of the head and default branches. Ambiguity blocks destructive clean-up. Never change or remove another worktree.
2. If another worktree owns the head branch, report its path and skip local deletion. Remote deletion can continue only when that worktree is clean and its tip equals the PR head SHA.
3. Before destructive clean-up, require empty `git status --porcelain --untracked-files=normal` output in the current worktree, any worktree that owns the head branch, and the worktree that owns the default branch. A stash entry that names the head branch also blocks clean-up. A worktree on an unrelated branch never blocks clean-up. Do not read its status or change it.
4. If the local head branch exists, require its tip to equal the PR head SHA, with no local commit outside that pushed boundary. If absent, record local clean-up as already complete and do not recreate it.
5. Only change the current worktree when it owns the head branch. If no other worktree owns the default branch, switch to it and pull from the verified base remote with `--ff-only`. If it does not exist, create it with normal tracking at the recorded remote default commit. Stop deletion on failure.
6. If another worktree owns the default branch, fetch its exact remote ref again, detach the current worktree at the recorded remote default commit, and confirm `HEAD` equals that commit.
7. After the current worktree leaves the verified head branch, delete only that local branch. `git branch -D` is permitted because its tip proof already passed. If no worktree owns it, leave the current worktree unchanged and delete it directly.

### Delete the remote branch last

Run remote deletion only after all applicable local checks and clean-up finish. Re-read the exact head ref through the recorded head HTTPS URL. Treat absence as success; otherwise require the PR head SHA and run:

```sh
git push --force-with-lease=refs/heads/<branch>:<full-head-sha> <exact-head-repository-https-url> :refs/heads/<branch>
```

Do not use an unleased delete, wildcard, API deletion, SSH URL, named local remote, or base URL for a fork. Do not retry a lease failure. Confirm absence with one final `git ls-remote --heads` against the same URL.

### Retry and output

Missing local or remote branches are successful prior clean-up. A current worktree already on the default branch, or detached at its verified remote commit, needs no repeat change. After partial clean-up, retry as `/finish-pr <original-branch>` on slash-command clients or `$finish-pr <original-branch>` on Codex; never infer the branch from the new HEAD.

```markdown
PR: <base repository and number, or unresolved reason>
Babysitters: <jobs or workers stopped, none running, or not supported here>
Original branch: <branch>
Current worktree: <state>
Tracker:
- <issue key or reference>
  Comment: <outcome>
  Status: <outcome>
Local branch: <outcome, including another owner path>
Remote branch: <outcome>
Retry: <exact command or none>
```

Use `Tracker: none` when no issue exists. Name every skipped action and exact failed check. Claim only tool-confirmed actions.
