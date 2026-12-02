## Create Task

File the outcome of this session as a durable task: one tracked issue, several issues wrapped in a parent tracking issue, or a local markdown file. The tracker is Linear or a GitHub Project. In the task body, record what the implementer needs to reach the stated outcome, and nothing more. Anything that the body does not require is out of scope. This is the write counterpart to `research-task`, which reads.

Input: $ARGUMENTS is a Linear project name, a GitHub project URL, or a filesystem path for a local task file, optionally followed by a status. If $ARGUMENTS is blank, infer the project from this session: the repository, the task's subject, and any project named in the conversation.

The coordinator preserves session context, decisions, and task structure. As the coordinator, delegate missing discovery, research, and substantive validation through `delegate-task` with bounded scope and existing authority. Integrate the returned evidence before writing. If a worker receives this source body, perform only the assigned scope directly, without generated wrappers or further delegation. Return any additional specialist requirement as a bounded dispatch request to the parent. The coordinator continues the task.

### Process

**1. Resolve the target**

Load the `task-mechanics` and `task-description` skills, resolve the tracker from $ARGUMENTS, and read that tracker's reference. Its `Identity and lookup` section says how to resolve the project and, for GitHub, the repository the issue is created in.

When $ARGUMENTS names a project and exactly one project matches it, use that project without asking. State the match in one line and carry on. Ask only when the name matches several projects plausibly, or none: list the candidates and ask which one.

When $ARGUMENTS is blank, find the best match from the session and ask the user to confirm it before writing anything. Offer the runner-up where one is close. If no project fits, fall back to a local file and ask for the target directory.

For a local target, show the resolved directory and ask the user to confirm it before writing.

That question, where one is asked, is the only approval gate. Once the target is resolved, create immediately. There is no draft-and-approve step.

**2. Choose the structure**

Decide single task versus cohort:

- One task when the work is a single deliverable.
- One task per unit of work plus a parent tracking task when the work is a group of related tasks to be iterated on.
- When a request bundles several changes, such as a large pull request, an issue with several asks, or a "while you are there" request, split it. File only the parts that serve a stated need. Record each rejected part in one line under `Out of scope`.

State the decision and the reason in one line before creating anything.

**3. Query the taxonomy**

Never assume type, label, status, or estimate names. Each project has its own taxonomy. Query it at run time as the tracker reference describes:

- Which types and labels exist.
- Which statuses exist.
- Whether estimates are enabled, and on what scale.

Pick from what exists. Never invent or create a type, a label, or an option. For a local target, query the workspace's taxonomy when one exists; otherwise reuse the vocabulary already present in sibling task files.

**4. Classify**

Status:

- Default to the tracker's `new` role when the caller names none. The reference says how the role is recognised, and it gates on the role, never on a status name.
- A caller may name a different status. Resolve it against the tracker's statuses from step 3. This is how a caller with an already-researched task files straight to the `ready` role.
- If the tracker has no status for the role, or none by the name the caller gave, use the reference's fallback and say so in the report. An unattended caller cannot answer a question.
- Local task files carry no status.

Type and area:

- Apply exactly one type: bug when shipped behaviour is wrong, feature when a user-visible capability is new, otherwise the improvement equivalent. The reference says whether type is a label or a tracker field.
- Apply every area or component label the work touches. Multiple is normal.
- If no area label fits, the type alone is enough.
- If the taxonomy has no type, apply the best-fitting labels available.

Priority, mapped onto the tracker's scale by the reference:

- 1 Urgent - shipped behaviour blocks work already in flight, or the cohort cannot proceed.
- 2 High - a correctness bug, or the critical path of an active cohort.
- 3 Medium - the default for planned work.
- 4 Low - deferred or optional work, gated behind evidence that does not yet exist.
- Never set 0 No priority deliberately.
- A parent takes the highest priority among its children.

Estimate. Load the `sizing` skill and follow it; it holds the scale and what the work at each size looks like. Map to the scale in use, do not assume one.

Leave parent tracking tasks unestimated; the children carry the size. A single task that estimates at the largest size with unresolved design is the signal to split it into a parent plus children.

**5. Order the cohort**

- Express the order in the parent's `Child issues` numbered list, with `Depends on <n>` on each entry.
- Restate each edge in the child's `Dependencies` section: what it depends on, what it blocks, and one sentence on why.
- Say which steps ship inert and which flip behaviour on.
- Do not create tracker blocking or dependency relations. The parent body is the single source of order.

**6. Ground the body**

Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it for the prose. A task body publishes under the user's name. The issue description form fixes the headings, so the skill's rule against scaffolding does not apply to them; it governs everything written inside them. Run its cut pass on every section before creating the task.

Before writing any body:

- Load the `yagni` skill and apply it to `Scope`, `Requirements`, and `Tests`.
- Trace every `Scope` bullet and `Requirements` rule to the Executive Summary's What or Why, or to a reported defect. Cut one that traces to nothing. A possible future need is not a requirement.
- In `Tests`, name each critical path that needs a new test and the defect that the test catches. When no new test is needed, write "No new tests" and the reason.
- Use existing session evidence where sufficient. Otherwise, assign codebase discovery to a bounded read-only worker. Require existing utilities, helpers, and patterns with exact paths and function names for `Context`. In worker mode, perform that assigned discovery directly.
- For each bullet in `Scope`, say whether existing code is reused, extended, or written new. Justify every new.
- Give every material claim its source: a permalink pinned to a commit SHA, a spec URL, or a repo path with what the implementer will find there. Cut a claim that carries none.
- Record findings, not the search log. Where the session weighed options, state the chosen approach and the rejected alternatives in one line each.
- Record a blocker only when the session's research and the existing code do not resolve it. Speculation is not a blocker.
- Write success criteria that a reader can check by observation or by running a command. Subjective criteria do not ship.

**7. Create**

Where the research exceeds roughly 6,000 characters, or will outlive the work, store it where the reference's `long research` section says, link it from the parent, and say so in one line in the parent body. For a local target, write the durable record as a sibling file and link it by relative path.

To a tracker: create children as sub-issues of the parent, in dependency order, so identifiers ascend with the sequence. Apply the tracker's `assignee` creation policy to every issue, including explicit user overrides and creation-result checks.

To a local file: write one file per task in the confirmed directory. For a cohort, write the parent as `00-<slug>.md` and each child as `NN-<slug>.md`, numbered in dependency order, so the filenames carry the sequence. Start every local task file with the frontmatter block below, then the matching issue description form, with the local file's Agent notes heading:

```yaml
---
title: <task title>
labels: [<label>, <label>]
priority: <1-4>
estimate: <points on the scale in use>
---
```

### Output Format

Write every description in the issue description form from the `task-description` skill: the standalone or child form for a single task and for each child, and the parent form for a tracking issue. Add `Decision needed` only when the task cannot proceed until a human decides or signs off.

### Constraints

- The issue description form in `task-description` sets the mandatory sections and the heading names.
- `Context` can use one or two short paragraphs. Use bullets elsewhere.
- The parent holds cohort scope, shared decisions, dependency order, and cohort success. Children hold delivery scope, success criteria, priority, estimate, and labels.
- Every issue gets a type, labels, priority, and an estimate, drawn from the live taxonomy. Local files carry the same values in frontmatter.
- Follow the tracker reference's creation-assignee policy. Local task files carry no assignee.
- The description form is the same for every tracker and for local files. Only the frontmatter and the Agent notes form differ.
- Tracker mechanics live in `task-mechanics`. Never name a status, type, or field here.
- British spelling. No hedging language.
- Ask nothing after the target is resolved. Create the task.
