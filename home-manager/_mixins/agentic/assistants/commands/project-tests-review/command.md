## Project Tests Review

Find the critical paths that lack a test.

Runs a full-project test-gap analysis. No arguments.

<!-- include: tailor-scope -->

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `test-review.md` in the derived run directory, and use that directory for any fallback findings.

### Fan-out

<!-- include: project-fan-out -->

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Load the `yagni` skill, and name it in every worker packet. Its test rules decide what counts as a gap
3. Fan out to `penry` workers, per **Fan-out**
4. Analyse existing test patterns, gates, and bug history
5. Report a gap only on a critical path, in the `yagni` order: a known regression, data loss or corruption, a security or trust boundary, then a public contract
6. Report a gap only when it names the defect that the test catches, and no compiler, type checker, linter, schema, build, or existing test catches that defect
7. Recommend no deletions or merges of existing tests. `project-yagni-review` owns those findings
8. Write the aggregated report to the derived path, then report that path

### Output

Order the gaps by critical path, in the `yagni` order, then by risk. For each gap, give:

- Location: the untested code, as `path:line`
- Critical path: the `yagni` class
- Defect: the failure that the test catches
- Why uncaught: the checks that miss the defect
- Test: the smallest test through the public interface, and the gate that runs it
- Effort: a T-shirt size from the `sizing` skill

### Restraint

- An empty report is valid. When no gap meets the rules, say so and why
- Recommend one test per failure mode, not one test per branch or method
