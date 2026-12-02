## Update Work Order

Apply the user's instructions to the existing cycle work order document and keep the document truthful. The user runs this mid-cycle when the plan changes, for example "add FUL-123 and FUL-321, and FUL-456 has been deprioritised".

This command serves work only: the `FUL` team by default. Skip issues from any other team.

Input: `$ARGUMENTS` is the instructions, optionally naming a cycle or team. If the instructions are blank, stop and ask for them. When no cycle is named, resolve the current cycle. Resolve the user at run time from the authenticated Linear identity; never hard-code an identifier.

Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it before writing any document patch or comment. All of it publishes under the user's name. Load the `sizing` skill for the size scale; never invent one, and never estimate in days or weeks. Load the `work-order-format` skill for the document contract; every patch preserves it.

### Process

Steps 1-6 prepare a read-only proposal. Do not call mutation tools before approval at step 7.

**1. Locate the document.** Call `list_documents` filtered to the team and match on the title from the `work-order-format` skill. When the document does not exist, stop and tell the user to run `work-order-create`.

**2. Read the state.** Read the document and the user's cycle issues. Read the full description of every issue the instructions add. A `Dependencies` section stated in prose counts as a blocker even when no relation records it.

**3. Plan the additions.** When an added issue is not in the cycle, propose its cycle change. In the draft, insert the issue into an active wave - one with at least one issue not Done - only when every blocker sits in an earlier wave and no wave-mate touches the same package or files. Otherwise append a new wave after the last wave, before the Agent notes block, with its dependency line. Give each added issue a size and a one-line reason. Prepare its link and comment as in `work-order-create`, without executing mutation calls. Prepare `save_issue` with `links` set to one entry pointing at the document. Draft one comment naming its wave and constraint. Read existing work-order comments to prepare an update by `id` on a re-run. When evidence exists for an added issue, draft its `## Impact` bullet inside the Agent notes block.

**4. Plan the deprioritisations.** In the draft, move the issue from its wave to `## Deferred` inside the Agent notes block, with the date and a one-line reason, and remove its `## Impact` bullet. Draft an update to that issue's existing work-order comment to state the deferral. Propose clearing the issue's cycle only when the instruction says to drop it from the cycle.

**4a. Plan the impact.** Only when the instructions include impact or evidence findings, draft the `## Impact` section inside the Agent notes block per `work-order-format`. A refresh replaces the opening line and the affected bullets. When the instructions ask for it, draft one evidence-summary comment on each reviewed issue, separate from its work-order comment. On a re-run, prepare an update to the existing evidence comment by `id`.

**5. Prepare patches, never resend.** Prepare document changes only as `save_document` calls with `id` and `patch`, without executing them. Never resend the full body. Never renumber an existing wave. When a wave empties, remove its section and never reuse its number. When the document has no Agent notes block, the first patch also moves `## Sequencing`, `## Impact` and `## Deferred` into a new block at the end, and turns each `## Timing` caveat into a timing line under its wave.

**6. Summarise on the document.** Draft one comment on the document that summarises this update: the additions, the deferrals, the cycle changes, and any Impact change, each with its one-line reason. Prepare `save_comment` with `documentId`, without executing it. Each approved run posts a new comment. Never edit an earlier run's summary. Skip the comment when the run changes nothing.

**7. Ask once.** Show every document patch, every comment, and every cycle change. Ask for approval. Only after approval, apply the approved cycle changes. Then save the approved document patches, issue links, issue comments, evidence comments, and document summary comment. This is the only question the command asks.

**8. Check drift, report only.** Compare both directions: issues assigned to the user in the current cycle that the document does not mention, and issues in the document that left the cycle or the user's assignment. List them in the final report under `Drift`. Propose nothing and change nothing: drift feeds the user's next instruction.

**9. Report** the document URL, the changes, and the drift lists.

### Authority

Human invocation of this command is consent to patch the one cycle work order document, to post one summary comment on that document, to add or update the link attachment and the comment on the issues the instructions name, and to set or clear the cycle on the issues the instructions add or drop. When the instructions include impact or evidence findings, it is also consent to add or refresh the `## Impact` section by patch and, when asked, to post or update one evidence-summary comment on each reviewed issue. Nothing else. Never close an issue, never cancel an issue, never edit any other issue field, and never touch GitHub or Slack.

### Output

Final report:

```markdown
Document: <url>

Changes:

* Added: <issue key> to Wave <n>, or none
* Deferred: <issue key>, or none
* Cycle: <issue key> set or cleared, or none
* Impact: <issue keys> added, refreshed or removed, or none
* Evidence comments: <issue keys>, or none
* Comment: posted on the document, or none

Drift:

* In the cycle, not in the document: <keys, or none>
* In the document, not in the cycle: <keys, or none>
```

### Constraints

- Edit the document only by patch. Never resend the full body.
- Never renumber an existing wave, and never reuse a removed wave's number.
- Every issue in a wave runs in parallel with every other. Sequencing prose never enters a bullet.
- One work-order comment per issue, and at most one evidence comment. An update edits each by `id`.
- One summary comment on the document per run. Never edit an earlier run's summary.
- Drift is report-only. It changes nothing without a new instruction.
- Never explain the sizing scale in the document or in a comment.
- Never estimate in days or weeks.
- Ask once, at the gate, and nothing else.
- British spelling. No hedging language.
