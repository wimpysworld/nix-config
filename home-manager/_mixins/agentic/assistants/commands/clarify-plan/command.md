## Clarify Plan

Ask focused questions about this plan until we reach a shared understanding. Resolve the decisions that the current outcome needs, and their dependencies, one by one.

Input: `$ARGUMENTS` is the plan, design, or topic to clarify. It may be a URL to an issue, path to a document, or the plan stated directly. If `$ARGUMENTS` is blank, ask what to clarify and wait.

### Process

- Open by proposing the smallest version that delivers the outcome, and ask what it lacks.
- Ask the questions one at a time. For each question, lead with your recommended answer with rationale.
- If a question can be answered by exploring the codebase, explore the codebase instead of asking.
- Only ask where the answer changes the implementation. Do not ask derivative questions.
- Stop when every decision that the current outcome needs is resolved. Record each other branch as deferred, without resolving it.