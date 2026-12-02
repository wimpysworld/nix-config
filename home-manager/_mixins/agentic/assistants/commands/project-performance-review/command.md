## Project Performance Review

Find where the project spends time or memory that a user can perceive.

Runs a full-project performance analysis. No arguments.

<!-- include: tailor-scope -->

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `performance-review.md` in the derived run directory, and use that directory for any fallback findings.

### Fan-out

<!-- include: project-fan-out -->

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Load the `yagni` skill, and name it in every worker packet. Its performance rule limits each change to the measured hotspot
3. Fan out to `gonzales` workers, per **Fan-out**
4. Identify performance-critical paths
5. Analyse for bottlenecks (algorithmic, memory, I/O, CPU)
6. This review is static, so report each finding as a hypothesis with the measurement that confirms it before and after the change
7. When a finding needs restructuring, or contradicts the project's existing architecture, design patterns, or intent, list it under Follow-ups and do not rate it. A design change needs its own decision, not a performance finding
8. Only include improvements that produce human-perceptible results: immediate UI responsiveness, or processing/response time savings a user would notice. Micro-optimisations are justified only when they compound across the primary execution path to produce a measurable aggregate improvement. Discard any suggestion with no demonstrable, observable effect.
9. Rate each finding on the `gonzales` impact scale, and report only the ratings that the scale recommends
10. Write the aggregated report to the derived path, then report that path

### Output

Order the findings by impact rating, highest first. For each finding, give:

- Location: the hotspot, as `path:line`
- Bottleneck: the class, and the evidence in the code
- Effect: what the user perceives now, and the expected change
- Rating: the `gonzales` impact rating
- Change: the smallest change to the hotspot
- Measurement: the command or method that measures the effect before and after
- Effort: a T-shirt size from the `sizing` skill

End with Follow-ups: one line per restructuring finding, with its `path:line` and the expected effect.

### Restraint

- An empty report is valid. When no finding meets the cut-off, say so
- Report only bottlenecks present in the code now
