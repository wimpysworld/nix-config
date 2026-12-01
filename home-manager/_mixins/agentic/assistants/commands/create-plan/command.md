## Create Code Implementation Plan

**Usage:** `/create-plan [task]`

The argument is the task being planned: a Linear issue key and title, or a local task title. Ask if not provided before proceeding.

Create the smallest implementation plan that meets the task's requirements. Load the `yagni` skill and apply it to every requirement, phase, and test.

A coordinator can apply this body in a planning worker without its launch wrapper. That worker plans only. It writes the plan, returns, and launches no agents.

### Plan Location

Write the plan to the path that the caller supplies. Otherwise, write it to:

```
${TMPDIR:-/tmp}/agent-plans/<key>/plan.md
```

- `<key>` is the Linear issue key, lowercased (for example `ww-65`). When the task has no issue key, use the current branch name with `/` flattened to `-`.
- Create the directory if it does not exist.

The path is derived from the task so a fresh worker can find the plan without being handed it.

The plan is disposable. It lasts for one task's implementation only. Never commit it, never write it inside the repo, and never treat it as a durable record. The task is the durable record.

Report the plan path in your output so the caller can pass it on.

### Plan Structure

The plan opens with a header, then lists phases.

| Header field | Content |
|--------------|---------|
| Requirements | `R1`, `R2`, ... each traced to the task's `Success Criteria` |
| Out of scope | One line for each adjacent or bundled ask that no requirement needs |
| Test plan | Each critical path and defect from the task's `## Tests` section, or "None" |

| Phase field | Content |
|-------------|---------|
| ID | `<number>` - Descriptive name |
| Requirements | The `R` numbers this phase delivers |
| Assigned Agent | Planning-time agent chosen from the current available agent list using `delegate-task` routing |
| Assignment Reason | Why that agent owns the phase |
| Dependencies | Phases that must complete first, or "None" |
| Parallel | "Yes" when it can run with other unblocked phases; otherwise "No" |
| Blocked By | Decisions or external work blocking this phase; omit when none |
| Scope | Files/functions to modify |
| Tests | Test plan entries this phase writes, or "None" |
| Success Criteria | Observable behaviour or an existing check |
| Reuse | Existing functions, utilities, or patterns to build on |
| Flags | ⚠️ High-risk, 🔍 Needs review, 🧠 Context-intensive |

### Planning Principles

- **Single:** Prefer one phase. Each extra phase states why it cannot merge into another
- **Atomic:** Each phase completable in one session, verifiable by a named check, and safely revertible
- **Stateless:** Assume a fresh AI instance per phase. State shared context once in the header
- **DRY:** Search for existing utilities and patterns before planning new code; reuse over rewrite
- **Cohesive:** Each phase must not expand a module's responsibility beyond its existing concern; flag with 🔍 any phase that concentrates unrelated responsibilities in one module or creates tight coupling between modules
- **Allocated:** Assign every phase to an agent at planning time using `delegate-task` routing and the current dynamic agent list. Record the reason, avoid static defaults, and leave room for the executor to re-route if the available agents or implementation context differs.

### Example

<example>
# Plan: ww-65 - Protect API routes with JWT

- **Requirements**: R1: Protected routes return 401 without a valid token. R2: Tokens expire after `AUTH_TTL`
- **Out of scope**: Refresh tokens and roles; the task does not ask for them
- **Test plan**: Auth middleware rejects missing, tampered, and expired tokens (catches unauthenticated access)

## 1 - Token verification middleware

- **Requirements**: R1, R2
- **Assigned Agent**: Current agent selected by `delegate-task`
- **Assignment Reason**: Owns middleware integration in the current agent set
- **Dependencies**: None
- **Parallel**: No
- **Scope**: `src/services/auth/token.ts`, `src/middleware/auth.ts`, `src/middleware/auth.test.ts`, `src/routes/index.ts`
- **Tests**: The Test plan entry, in `src/middleware/auth.test.ts`
- **Success Criteria**: A request without a valid token returns 401; existing route tests pass
- **Reuse**: `src/utils/crypto.ts` - existing `generateSecret()`; `src/middleware/validate.ts` - middleware pattern
- **Flags**: ⚠️ Affects all protected endpoints
</example>

### Constraints

- Trace every phase to at least one requirement
- Plan nothing under Out of scope and nothing that no requirement needs
- A phase writes only the tests that it names from the Test plan
- Assign each phase to an agent chosen through `delegate-task`; do not embed a static agent list or fallback default
- Flag phases requiring decisions before implementation
- Note when scope may challenge context limits
- Write the completed plan to the plan path, then report that path
