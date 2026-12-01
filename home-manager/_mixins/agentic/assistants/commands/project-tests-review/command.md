## Project Tests Review

Find the missing tests on critical paths, and the existing tests to delete or merge.

Runs a full-project test-gap analysis. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `test-review.md` in the derived run directory, and use that directory for any fallback findings.

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Delegate to a wide fan-out of workers, in parallel where possible. Split by subdirectory, recursing into every nested subdirectory, not only top-level ones. First-party code only: exclude git submodules. Each worker runs this same test-gap analysis over its own directory; the parent aggregates the findings

   The coordinator alone plans and dispatches this command's work. Workers complete their assigned area and return directly. They never launch agents or invoke orchestrating commands.

3. Analyse existing test patterns, gates, and bug history
4. Load the `yagni` skill, and name it in every worker packet. Its test rules are the selection criteria
5. Recommend only tests that pass those rules, ranked by risk. Each names the defect that it catches
6. List the existing tests to delete or merge, each with the reason
7. Use the report path derived before fan-out
8. Write the aggregated report to the derived path, then report that path
