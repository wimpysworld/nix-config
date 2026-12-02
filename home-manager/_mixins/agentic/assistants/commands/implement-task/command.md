## Implement Task

Take an agreed task through to implemented, validated, committed work. This command orchestrates; it never implements.

Input: `$ARGUMENTS` is a Linear issue key or URL, a GitHub issue URL or `owner/repo#N`, or a path to a local task file. If blank, stop and ask for one, then wait. Once the task is resolved, ask nothing further and run to completion.

The coordinator owns this command's dispatch. Every planner, phase worker, and specialist it launches must do its own assigned work, return directly here, and never launch another agent or invoke a command that does. Use `delegate-task` for routing, fresh context, packets, waiting, and teardown. Wait for every required return before continuing. Queue launches when the global worker cap is reached.

If a worker loads this body, return a bounded dispatch request with the task, scope, authority, and required output. Do not run this orchestration inside a worker. The coordinator continues the task through direct worker dispatch.

Side effects: this command creates and checks out one Git branch; writes implementation and documentation files; writes and removes its task plan directories beneath `${TMPDIR:-/tmp}/agent-plans/`; updates tracker assignment, status, and comments or appends to a local task file; and stages and commits selected paths. It never pushes or opens a pull request.

Resolve named workflows from the available skill catalogue, configured skill roots, or repository command source. Read their instructions before use. Apply workflow bodies with explicit arguments, this command's authority, and the required return contract. Ignore generated launch wrappers. The coordinator owns every specialist dispatch, and each specialist returns directly without delegation.

### Process

**1. Resolve the task.** Load the `task-mechanics` and `task-description` skills, resolve the tracker from `$ARGUMENTS`, and read its reference. For a tracked task, read the issue and its sub-issues as the reference describes. For a path, read the file. Decide whether it is a single task or a parent wrapping children.

**2. Order the work.** For a parent, take the run order from its `Child issues` list. Run children in parallel only where that list says they are independent and their plans declare disjoint file sets. When two plans share a file, run those children in list order. Dependent children commit in that list order. Independent children that run in parallel commit in completion order, each as soon as it passes validation. A single task is its own order of one.

**3. Open one branch for the whole piece of work.** When a branch other than `main` is already checked out, use it, and attach it to the task as the reference's `branch link` section describes. Otherwise create one named and linked as that section describes, for the task or for the parent of a cohort. A local task needs an existing branch, so stop and ask when the checkout is `main`.

For a tracked task, once the branch exists, assign the issue to the user and move it to the `started` role. For a cohort, do this to the parent here; each child is claimed as its turn starts. Resolve both values at run time as the reference describes. Never hard-code an identifier or a status name.

**4. Claim and plan one task.** Steps 4 to 7 are one loop that runs once per task, in the order from step 2. Finish step 7 for a task, so that its commit lands, before the next dependent task starts step 4. Independent children run the loop in parallel, and each one commits the moment it passes validation. Never hold a validated child's commit for a sibling.

Claim the task first: for a tracked issue, assign it to the user and move it to the `started` role resolved in step 3. Claim each task at its own start, not the whole cohort up front, so the board shows what is running now.

Dispatch one fresh planning worker for one task body. Give it read-only repository authority plus permission to write only `${TMPDIR:-/tmp}/agent-plans/<key>/plan.md`, where `<key>` is the lowercased issue key, the issue reference with `/` and `#` flattened to `-`, or the branch name with `/` flattened to `-` for a local task. Read the `create-plan` body here and apply it to the planning worker without its launch wrapper. The worker follows that body for one task, with the `yagni` skill loaded. The worker writes the disposable plan, returns its path and complete contents directly to this command, and stops. It never implements, changes issue state, or launches an agent.

**5. Dispatch that task's phases directly.** Read the returned plan here. Route every phase against the current agent list, re-routing the plan's assignment where current evidence calls for it. Dispatch one fresh worker per phase, in dependency order. Run independent, non-overlapping phases in parallel. Never give one worker two phases, a task, or the whole plan.

Give each worker the task's `Scope`, `Success Criteria`, and the `Tests` from its Agent notes block, plus its phase's dependencies, scope, reuse candidates, flags, and success criteria. Each worker loads the `yagni` skill. It verifies dependencies and reuse, implements only that phase, and writes only the tests that the plan assigns to it. It returns changed files, tests, deviations, blockers, and lines added and removed, split into code and tests, directly here. It may edit only its declared scope. It never changes issue state, stages or commits, invokes `implement-plan`, or launches an agent. Stop it after receiving its report.

**6. Coordinate validation and alignment here.** Dispatch a bounded validation worker to check this task's changes against the task's `Success Criteria`, `Scope`, and the `Tests` from its Agent notes block. Limit the check to the paths that this task's phase reports name, so that a sibling's edits never fail this task. Require evidence for each criterion. The worker loads the `yagni` skill and runs its traceability check. Any file, hunk, test, or documentation change that traces to no requirement fails validation. Delegate missing discovery and research for open decisions to bounded workers. Keep session decisions and result integration in this context. If evidence still conflicts, take the conservative path that fits existing patterns and record why. Dispatch one fresh corrective phase that fills each gap and removes each untraced change, then delegate validation of that correction. Allow one corrective round. If validation still fails, commit nothing for that task, stop the run, and report a blocker.

After validation passes, dispatch the `align-documentation` workflow body with the changed paths only where the change makes existing documentation wrong. For changed prompts, commands, skills, assistants, or project instructions, dispatch the matching `update-command`, `update-skill`, `update-assistant`, or `update-agents-md` body. Give each specialist the exact paths, authorised scope, and return contract. These are direct specialist dispatches from this command, without generated launch wrappers. Wait for each return and delegate validation of its changes.

Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it to the durable record. Write the durable record from this context: 2 to 4 prose sentences saying what now exists and anything a reader must act on. Use no headings, bullets, or file list. Include only a non-obvious decision or carried risk, say the success criteria pass in one clause, and name a criterion only when it does not. Post it as the reference's `durable record` describes, or append it to the local task file.

**7. Commit that task here, then loop.** One commit per task, as soon as its validation and durable record are done, in the commit order from step 2. Stage explicitly with path-limited `git add -- <path>` from that task's reports, so that parallel children's changes never mix in one commit. Never use `git add .`, `-A`, or `-u`. Follow the `make-commit` flow in this context, without its launch wrapper. Supply the task intent. Add the `Refs:` footer the reference's `branch link` section names for a tracked task. Commit from this context so workers never contend for the index. Delete that task's plan directory after its commit lands, then start the next task at step 4.

**8. Stop after the final commit.** Do not push. Do not open a pull request or draft its body; the user runs `make-pr` manually.

### Constraints

- No per-task or nested coordinator exists. Every launched agent reports directly to this command and launches no agent of its own.
- The plan never enters the repo and is never committed.
- Leave every issue in the `started` role after its commit lands. This command stops before the pull request, so nothing is reviewable or done yet. `make-pr` and the merge carry the status forward.
- Claiming an issue, writing its durable record, staging, and committing happen in this context only.
- The durable record is the permanent artefact; the plan is not.
- Keep worker reports short and retain only details needed for validation, the task report, and the commit.
- Tracker mechanics live in `task-mechanics`. Never name a status, type, or field here.

### Output

Per task:

```markdown
Task: <issue key, issue reference, or path> - <pass/fail in one sentence>
Changes:
- `<path>` - <concise detail>
Tests:
- Pass/Fail/Not run - <command or reason>
Size: code +<added> -<removed>, tests +<added> -<removed>
Commit: <sha>
```

Take `Size` from the staged diff, for example `git diff --cached --numstat`. It is a fact for the user, with no limit, and it decides no pass or fail.

Then once overall:

```markdown
Answer: <pass/fail/blocker in one sentence>
Branch: `<branch name>` - run `make-pr` to open the pull request
Blockers:
- <only if blocked>
```
