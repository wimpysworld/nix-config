## Project Performance Review

Analyse codebase for optimisation opportunities.

Runs a full-project performance analysis. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `performance-review.md` in the derived run directory, and use that directory for any fallback findings.

### Fan-out

<!-- include: project-fan-out -->

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Fan out to `gonzales` workers, per **Fan-out**
3. Identify performance-critical paths
4. Analyse for bottlenecks (algorithmic, memory, I/O, CPU)
5. Reject any suggestion that requires restructuring or contradicts the project's existing architecture, design patterns, or intent - regardless of the performance gain
6. Rate each improvement by its user-perceivable effect, from 1 to 10: 9-10 transforms the experience (seconds to milliseconds), 7-8 is clearly noticeable, 5-6 is measurable and can be noticed under load, 3-4 is measurable but unlikely to be noticed, and 1-2 is theoretical only
7. Only include improvements that produce human-perceptible results: immediate UI responsiveness, or processing/response time savings a user would notice. Micro-optimisations are justified only when they compound across the primary execution path to produce a measurable aggregate improvement. Discard any suggestion with no demonstrable, observable effect.
8. Skip optimisations rated below 5
9. Use the report path derived before fan-out
10. Write the aggregated report to the derived path, then report that path
