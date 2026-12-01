## Implement Plan

Implement the plan at $1. Scope: $2 - an optional phase. When $2 is given, implement only that phase; when omitted, implement every phase in the plan.

On Codex, map the user's accompanying text explicitly: $1 is the plan path and $2 is the optional phase. These placeholders are not substituted in a command-derived skill.

The user invokes this command manually. An authorised coordinator can read and apply this workflow body with explicit plan and phase arguments. It retains all dispatch ownership and ignores any generated launch wrapper. A worker reports the implementation needed and returns, without applying this orchestrating workflow or launching agents.

When $1 is omitted, derive the plan path from the task: `${TMPDIR:-/tmp}/agent-plans/<key>/plan.md`, where`<key>` is the lowercased Linear issue key, or the current branch name with `/` flattened to `-` when the task has no key. The plan is disposable: never copy it into the repo and never commit it.

### Workflow

1. Read `contribution-voice` first unless its complete, current instructions are in this context. Apply it for every phase report and every worker packet. The output tables below fix the layout; the skill governs the prose in each cell. Name the skill in each packet. Require its complete, current instructions in each worker's own context before dependent work
2. Read the plan and resolve the phase set from $2 (one phase, or every phase when $2 is omitted)
3. Dispatch one fresh worker per phase, in dependency order. Never give one worker two phases, a whole plan, or a multi-phase sequence. Run independent phases in parallel once their dependencies are satisfied, each in its own fresh worker. Fresh context per phase keeps attention high and implementations small
4. Each worker loads the `yagni` skill and reads its phase's Requirements, Dependencies, Scope, Tests, Reuse candidates, Flags, and Success Criteria, then:
   - Verifies dependencies are satisfied before starting
   - Checks Reuse candidates exist and are usable before writing new code
   - Implements changes, honouring Success Criteria from the plan
   - Writes only the tests that the plan assigns to the phase
   - Runs the narrowest existing check that covers the change
   - Reports any other test as a deviation, not as added work
   - Reports lines added and removed, split into code and tests, for example from `git diff --numstat`
5. Aggregate the per-phase results and report them

### Per-Phase Output

```markdown
## Phase [ID] - [Name]

**Reuse:** [What was reused from plan's Reuse field, or "None specified"]

**Tests:** [Tests written from the plan's Tests field, or "None"]

**Size:** Code +[added] -[removed]; tests +[added] -[removed]

**Changes:**
| File | Change |
|------|--------|
| `path/to/file` | Description |

**Verification:**
| Success Criterion | Result |
|--------------------|--------|
| [From plan] | ✅ Pass / ❌ Fail |

**Deviations:** [From plan, if any - omit if none]
**Flags addressed:** [⚠️/🔍/🧠 from plan, if any - omit if none]
```

### Example

<example>
## Phase 1 - Token verification middleware

**Reuse:** `src/middleware/validate.ts` - followed its error handling

**Tests:** The Test plan entry for missing, tampered, and expired tokens

**Size:** Code +84 -3; tests +41 -0

**Changes:**

| File | Change |
|------|--------|
| `src/middleware/auth.ts` | Rejects requests without a valid, unexpired token with 401 |
| `src/middleware/auth.test.ts` | Boundary cases from the Test plan |
| `src/routes/index.ts` | Applies the middleware to protected routes |

**Verification:**

| Success Criterion | Result |
|--------------------|--------|
| A request without a valid token returns 401 | ✅ Pass |
| Existing route tests pass | ✅ Pass |

**Flags addressed:** ⚠️ Checked every route in `src/routes/index.ts`; public routes stay unprotected
</example>

### Constraints

- Process phases in dependency order; skip blocked phases and report why
- Give every phase its own fresh worker; never batch phases into one worker
- Dispatch independent phases in parallel, but never start a phase before its dependencies complete
- Always check Reuse candidates before writing new code
- Report deviations from the plan explicitly; never silently diverge
