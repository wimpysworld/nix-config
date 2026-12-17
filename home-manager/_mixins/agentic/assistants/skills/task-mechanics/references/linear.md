# Linear

Tracker mechanics for tasks held in Linear. Use the Linear MCP for every read and write.

## Contents

1. Identity and lookup
2. Status roles
3. type and area
4. priority
5. estimate
6. parent and order
7. assignee
8. durable record
9. long research
10. branch link
11. Limits

## Identity and lookup

A task is an issue key such as `WW-123` or a `linear.app` issue URL. Read the issue and its sub-issues with the Linear MCP. For `create-task`, the target is a project name: list Linear projects and fuzzy match. `create-task` decides whether the match needs confirming.

Workspace guard, for commands that also read Git: classify `git config user.email`. An address on the email domain in the work profile, `~/Chainguard/.agents/work-profile.md`, means work, anything else means personal. The connected Linear instance is personal when the `WW` team, Wimpy's World, is visible, and work when the work profile's Linear team is visible. When the work profile is absent, nothing is work. If the classification and the visible instance disagree, skip the Linear write and report one line saying the profile does not match the repository. Never touch a work issue from the personal workspace or the reverse.

## Status roles

Gate on the workflow status type, never on the status name. Linear's types are `triage`, `backlog`, `unstarted`, `started`, `completed`, and `cancelled`. Query the team's live workflow statuses at run time and never create a status.

| Role | Linear |
| ---- | ------ |
| new | The team's `triage`-type status. If the team has no `triage`-type status, use the team's default entry status and say so in the report. Linear's Triage is a per-team feature that can be switched off |
| ready | The team's `backlog`-type status. `update-task` promotes a `triage`-type issue here as part of its update |
| started | The `started`-type status. Both In Progress and In Review are `started`, so pick the one whose position is first, or the one named In Progress |
| in review | The `started`-type status named In Review. If the team has no `started`-type status named In Review, skip the move and say so. Move forward only: leave the issue where it is when it is already In Review, when its type is `completed` or `cancelled`, or when its `started`-type status sits after In Review in the team's own order. Write only from `triage`, `backlog`, `unstarted`, or an earlier `started` status |
| done | The `completed`-type status named Done. Use `save_issue` with only `id` and `state`. If the status type is already `completed`, `canceled`, or `duplicate`, preserve it |
| inactive | Type `completed` (Done) or `cancelled` (Cancelled, Duplicate). `update-task` reports the status and stops, changing nothing at all |

A caller of `create-task` may name a different status. Resolve it against the team's workflow statuses. This is how a caller with an already-researched task files straight to Backlog.

## type and area

Query the team's labels at run time. Never invent or create a label.

- If the taxonomy has type-like labels, apply exactly one: bug when shipped behaviour is wrong, feature when a user-visible capability is new, otherwise the improvement equivalent.
- Apply every area or component label the work touches. Multiple is normal.
- If no area label fits, the type label alone is enough.
- If the taxonomy has no type-like labels, apply the best-fitting labels available.

## priority

Linear priority maps one to one: 1 Urgent, 2 High, 3 Medium, 4 Low. Never set 0 No priority deliberately. A parent takes the highest priority among its children.

## estimate

Query whether estimates are enabled for the team and on what scale. Load the `sizing` skill and map its size to the scale in use. Leave parent tracking tasks unestimated.

## parent and order

Create children as sub-issues of the parent, in dependency order, so identifiers ascend with the sequence. Express the order in the parent's `Child issues` numbered list, with `Depends on <n>` on each entry, and restate each edge in the child's `Dependencies` section. Do not create Linear blocking relations. This workspace does not use them.

## assignee

### Creation

Apply this policy to standalone issues, parents, children, spikes, and follow-ups.
An explicit user assignee or explicit no-assignee instruction takes precedence over every default below.
Resolve named assignees and the authenticated user at run time. Never hard-code a user identifier.

Resolve the destination workspace and team before creation. If the destination is ambiguous, resolve it before writing.
Classify the resolved destination from visible Linear teams: the work profile's Linear team is work and `WW` is personal.
Repository email alone never determines assignment. Keep the `Identity and lookup` workspace mismatch guard.

| Destination | Default at creation |
| ----------- | ------------------- |
| Work (the work profile's team) | Unassigned. Omit the `assignee` field |
| Personal (`WW`) | Set `assignee` to the authenticated Linear user |
| Resolved but unclassified | Unassigned. Omit `assignee` and report the fallback |

For an explicit no-assignee instruction, omit `assignee` at creation too.
Inspect the created issue's assignee, reading it back if the creation response omits that field.
Templates or server automation can assign an issue despite omission. Report any mismatch with the requested or default assignment.
Do not silently clear or replace ownership after creation.

### Claiming existing work

Creation defaults do not apply to existing issues. Never clear an existing assignee to enforce a creation default.
When `implement-task` claims an issue, assign it to the authenticated user as that workflow directs.

## durable record

Post the record as a Linear comment on the issue with `save_comment`. Send real newlines in the body, never literal backslash-n. `finish-pr` ends its comment with the line `Merged at <full-head-sha>.` It skips the post when a comment already holds that exact line or the legacy marker `<!-- pr-done-workflow:<full-head-sha> -->` for the same SHA.

## long research

Where the research exceeds roughly 6,000 characters, or will outlive the work, create a Linear document holding the durable record, link it from the parent, and say so in one line in the parent body.

## branch link

Two things link an issue, and nothing else does: the branch name, when it contains the issue key (a branch named `ww-123` links WW-123), and a `Refs: <ISSUE-KEY>` trailer on any commit in `main..HEAD`. Never take a key from the pull request body or a commit subject. A key mentioned in prose is not a link.

`implement-task` names the branch with the bare lowercased issue key, such as `ful-123`, or the parent's key for a cohort. Linear links and auto-closes the issue when the branch name contains its key, so add nothing to the key. Each commit carries a `Refs: <ISSUE-KEY>` footer.

`make-pr` and `finish-pr` collect keys only from complete issue-key tokens in the head branch, at non-alphanumeric boundaries, and exact `Refs:` trailers parsed from the commits in `main..HEAD` or the resolved PR. A branch token counts only when its prefix matches a team key visible in the connected workspace, so a GitHub branch such as `42-fix-the-thing` or `development-42` never becomes a Linear lookup. Deduplicate case-insensitively. Do not scan other prose or metadata for keys.

In a pull request body, write `[WW-1](https://linear.app/<workspace>/issue/WW-1)`: that URL resolves, while the slugged URL Linear hands you ends in the issue title and publishes it on a repository that may be public. Never paste a slugged Linear URL.

## Limits

Never run an unfiltered workspace-wide issue query. In a large workspace it exceeds the tool's output limit. Narrow `fields` to what the report needs. `list_issues` has no created-by filter, so filter the returned issues on `createdById`.
