
# Task description

The form of every task description, so that a person can read the purpose and any decision needed from the top, and agents find their detail at the end. Load `task-mechanics` for the tracker and its fields.

Every command that writes or restructures an issue description uses this form, in every tracker and in local task files. People read the top of the description. Agents and implementers read the Agent notes block at the end. The form fixes the headings, so the `contribution-voice` rule against scaffolding does not apply to them. Read `contribution-voice` first unless its complete, current instructions are in this context, and apply it to the prose inside every section.

Standalone or child issue:

```markdown
## Decision needed

**Question:** <One question that a human must decide or sign off.>

- **Recommended:** <option> - <one-line consequence>
- <option> - <one-line consequence>

**To answer:** <Exactly how to answer, for example the comment to post.> <What the agent does next.>

## Executive Summary

- **Problem:** <What is wrong or missing now.>
- **Why:** <Who it affects and why it matters.>
- **What:** <The result when the issue is done.>
- **How:** <The approach.>

## Scope

### In scope

* <Bounded statement of what changes, traced to What or Why.>
* <One bullet per boundary or subsystem touched.>

### Out of scope

* Do not <thing a reasonable implementer would otherwise do>.
* <Rejected part of a bundled request> - <one line on why it is not filed.>

## Requirements

<Numbered, testable rules, each tracing to What, Why, or a reported defect. Use only when Scope needs more than six bullets or splits into named groups. Otherwise omit and let Scope carry it.>

## Success Criteria

* <Observable end state, not a task.>
* <Each bullet is independently checkable.>

## Dependencies

<Only for issues in a cohort. State what it depends on and what it blocks, with one sentence on why.>

<Agent notes opening line>

### Context

<Existing behaviour and constraints that the implementer must not break or must build on: current behaviour, file paths, measured numbers, standing decisions. For a bug, also the observed failure, where it was confirmed, and the mechanism.>

### Validation

<fenced sh block with the exact commands to run. Include only when commands or measurements are required. State what to record before and after for performance work.>

### Tests

* `<critical path>` - <the defect that the new test catches.>
* <One bullet per critical path that needs a new test. Otherwise write "No new tests" and the reason.>

### Evidence

* <Permalink pinned to a commit SHA, or a spec URL.>
* `path/to/file` - <what the implementer will find there.>

<Agent notes closing line>
```

Parent tracking issue:

```markdown
## Decision needed

<Same form as above, for a decision about the whole cohort.>

## Executive Summary

- **Problem:** <The shared problem that all children solve.>
- **Why:** <Who the cohort affects and why it matters.>
- **What:** <The state of the whole cohort when every child is closed.>
- **How:** <The approach across the children.>

## Scope

### In scope

* <area>

### Out of scope

* <area that the cohort will not change>

## Shared decisions

* <Standing decision every child must honour, with its reason.>

## Child issues

Implement in this order:

1. **<Child title>** - <one line of what it does>. Depends on: none.
2. **<Child title>** - <one line>. Depends on 1.
3. **<Child title>** - <one line>. Depends on 1, 2. Flips the behaviour on.
4. **<Child title>** - <one line>. Depends on 2. Can run in parallel with 3.

<Mark which steps ship inert and which change user-visible behaviour.>

## Success Criteria

* Every child issue has a ship, reject, or defer decision.
* <Cross-cutting gate that no single child owns.>
* <Documentation that must exist at the end.>

<Agent notes opening line>

### Context

<Existing behaviour and constraints that every child must honour, including file paths, measured numbers, and standing decisions.>

### Evidence

* <Link to the durable record holding the full research, if one was created.>
* <Permalinks and file paths shared by the cohort.>

<Agent notes closing line>
```

Write the Agent notes block in the form of the tracker:

| Tracker | Opening line | Closing line |
| --- | --- | --- |
| Linear | `+++ Agent notes` on its own line | `+++` on its own line |
| GitHub | `<details><summary>Agent notes</summary>`, then a blank line | `</details>` on its own line, after a blank line |
| Local file | `## Agent notes` | None. The block runs to the end of the file |

Rules:

- `Executive Summary`, `Scope` with both `In scope` and `Out of scope`, and `Success Criteria` are mandatory. A standalone or child issue also requires `Tests`. Every other section appears only when there is real content. Omit Agent notes when it has no section.
- Write the Executive Summary as four bullets in the order shown, one sentence each, for a reader who does not know the code. Put file paths and code identifiers in Agent notes.
- Add `Decision needed` only when the issue asks a human to decide or sign off. It is always the first section and holds one question. When the answer arrives, remove the block, record the decision where it applies, and cite the answer under `Evidence`.
- Never stub a section with "N/A" or "None". Omit it. "No new tests" with its reason is a decision, not a stub.
- Use exactly these heading names, in this order. No synonyms.
- Never put tool, agent, or workflow instructions into a description.

When a command reads an issue, it takes `Context`, `Validation`, `Tests`, and `Evidence` from the Agent notes block. An issue in the earlier form has top-level `## Outcome`, `## Why`, and `## Problem` sections in place of the Executive Summary, and its other sections are all top-level. Read `Outcome` as What.

Existing issues are not rewritten for the form alone. When a command next writes the description of an issue in the earlier form, convert the whole description in that write. Summarise `Outcome`, `Why`, and `Problem` into the Executive Summary, move any detail that the summary does not hold into `Context`, and move `Context`, `Validation`, `Tests`, and `Evidence` into Agent notes. Keep every fact, link, and decision. A command whose own rules forbid edits to the original text, such as `prune-tasks`, keeps to those rules.
