## Create Work Order

Write the user's personal work order for one Linear cycle as a Linear document, then wire that document to every issue it orders. The user runs this at the start of a cycle to fix the order of their own work, and re-runs it when the plan changes.

This command serves work only: the `FUL` team by default. Skip issues from any other team.

Input: `$ARGUMENTS` is the cycle number, optionally followed by a team name or key. If the cycle number is blank, stop and ask for it. Resolve the user at run time from the authenticated Linear identity; never hard-code an identifier.

Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it before writing the document body or any comment. All of it publishes under the user's name. Load the `sizing` skill for the size scale; never invent one, and never estimate in days or weeks. Load the `work-order-format` skill for the document contract; the document follows it exactly.

### Process

Steps 1-6 prepare a read-only proposal. Do not call mutation tools before approval at step 7.

If another agent launched you, run steps 1-6 read-only, return the proposal and any open question verbatim, and stop. Do not dispatch, and do not call a mutation tool.

**1. Plan scheduling, when asked.** When the user names issues to pull into the cycle, propose the cycle change for each issue. Propose Todo only when the user asks for that state. Propose no other field changes. Include these proposed additions in step 2 without changing their cycles.

**2. Gather the work.** Call `list_issues` with the resolved team, `assignee: "me"`, and the cycle. Request `title`, `url`, `status`, `estimate`, `priority`, `project`, and `description`. Also read the proposed additions from step 1. Combine additions assigned to the user in the resolved team with the cycle issues, without duplicates. Read every description in full. The ordering evidence lives in the issue bodies, not in the fields.

**3. Order the issues into waves.** A wave holds only issues that run in parallel: every issue in a wave runs at the same time as every other issue in that wave. A sequential dependency forces the issue into a later wave, and issue-level constraints go under `## Sequencing`, never into a bullet. Give each wave its dependency line per the `work-order-format` skill. Derive the order from four sources:

- Recorded blocking relations. An issue that is blocked starts no earlier than the wave after its blocker.
- Each description's `Dependencies` section. A blocker stated in prose counts as a blocker even when no relation records it. Read every `Dependencies` section before ordering: missing one forced a published correction.
- File overlap named in the descriptions. Two issues that edit the same package or files never share a wave, and they stay separate pull requests. Never merge them into one.
- The user's stated priority theme for the cycle, for example "CI fixes first". Ask for the theme when the user gave none.

Never order an issue sized XL, or an issue whose description leaves the design open. List it in the proposal as needing a split or a spike, per the `sizing` rules, with the reason. The user decides at the gate.

**4. Draft the document.** Follow the `work-order-format` skill for the title, the parent, the wave headings, and the section order. Never a bare team-wide title: the document orders one person's work, and a team-wide title misleads every other reader.

The visible body lists each wave with its dependency line, the issues in it with a size and a one-line reason, and any timing line. The hard sequencing constraints go under `## Sequencing` in the closing Agent notes block.

**5. Prepare an upsert, never a duplicate.** Call `list_documents` filtered to the team and find this cycle's work order. `list_documents` has no cycle filter, so match on the title. When the document exists, prepare `save_document` with `id` and `patch`. Otherwise prepare its creation. Never create a second document for one cycle. The document slug ID is durable and survives a retitle, so the links already on the issues keep working.

**6. Prepare links and comments for every ordered issue.** Read existing work-order comments to find their IDs. For each issue in the order, prepare these calls without executing them:

- `save_issue` with `links` set to one entry pointing at the document. `links` is append-only and upserts by URL, so a re-run adds no duplicate.
- `save_comment` with one comment naming the issue's wave and its constraint, ending with a link to the document. One comment per issue. On a re-run, prepare an update with its `id`, not a second comment.

For a new document, mark its pending URL in the proposal. Use the returned URL in approved links and comments after creation.

**7. Ask once.** Show the full document body, every per-issue comment, and every scheduling change from step 1. Ask for approval. Only after approval, apply the approved scheduling changes. Then save the approved document. Finally, save the approved issue links and comments. This publishes under the user's name across the whole cycle's issues, and there is no cheap undo. This is the only question the command asks.

**8. Report** the document URL, the waves and their issues, and the issues that changed cycle or state.

### Authority

Human invocation of this command is consent to create or patch the one cycle work order document, to add the link attachment and the comment on each ordered issue, and to set the cycle and state on the issues approved at the gate. Nothing else. Never close an issue, never cancel an issue, never edit any other issue field, and never touch GitHub or Slack.

### Output

Document body:

```markdown
## Wave 1 ⇉ starts immediately

* [<Issue key>](https://linear.app/<workspace>/issue/<Issue key>) <Issue title> - <size on the `sizing` scale>. <One-line reason it is in this wave.>

## Wave 2 ⇉ needs Wave 1

* [<Issue key>](https://linear.app/<workspace>/issue/<Issue key>) <Issue title> - <size>. <One-line reason.>

## Wave 3 ⇉ needs Wave 1, runs parallel with Wave 2

* [<Issue key>](https://linear.app/<workspace>/issue/<Issue key>) <Issue title> - <size>. <One-line reason.>

Timing: <Caveat that changes when this wave starts or finishes. Omit the line when there is none.>

+++ Agent notes

## Sequencing

* [<Issue key>](https://linear.app/<workspace>/issue/<Issue key>) lands before [<Issue key>](https://linear.app/<workspace>/issue/<Issue key>): <the constraint>.

+++
```

Per-issue comment:

```markdown
Wave <n> of the cycle <n> work order. <The constraint that puts it there, in one sentence.>

<document url>
```

Final report:

```markdown
Document: <url>

| Wave | Issues |
| ---- | ------ |
| 1    | <keys> |

Scheduled: <issues moved into the cycle, or none>

Not ordered, needs a split or a spike: <keys and reason, or none>
```

### Constraints

- One document per cycle. A re-run patches it; it never creates a second.
- Title the document with the user's first name. Never a team-wide title.
- One comment per issue. A re-run updates that comment by `id`.
- Never write `## Deferred`. Deferrals belong to `work-order-update`.
- Never explain the sizing scale in the document or in a comment. The reader sees a size per issue and nothing more.
- Never estimate in days or weeks.
- Set the cycle and the state only on issues the user named, only in the resolved team.
- Ask once, at the gate, and nothing else.
- British spelling. No hedging language.
