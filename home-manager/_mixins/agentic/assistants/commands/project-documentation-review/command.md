## Project Documentation Review

Review documentation and information architecture for the project.

Runs a full-project documentation audit. No arguments.

This review owns the project documentation, including stale content in `AGENTS.md` and other project instruction files. Inline code comments belong to `project-polish-comments`. Updates scoped to one change belong to `align-documentation`. Candidate new `AGENTS.md` rules belong to `project-smells-review`.

<!-- include: tailor-scope -->

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `documentation-review.md` in the derived run directory, and use that directory for any fallback findings.

### Priority Criteria

| Priority | User Impact |
|----------|-------------|
| Critical | Users cannot complete core tasks |
| High | Users waste significant time or make mistakes |
| Medium | Users experience friction but can work around |

### Fan-out

<!-- include: project-fan-out -->

### Process

1. Load the `yagni` skill, and name it in every worker packet. Its documentation rule limits a gap to text that the code makes necessary or makes wrong
2. Fan out to `velma` workers, per **Fan-out**. Tell each worker that the `velma` README template is a writing guide, not an audit checklist, and that workers run no installs or code examples
3. Inventory the documentation that exists, where it lives, and which paths it covers
4. Compare each document against the code it describes to find missing and stale content
5. Rank every gap against the priority criteria above
6. Write the aggregated report to the derived path, then report that path

### Output

**1. Current State**

- What exists and where
- Missing docs (critical paths undocumented)
- Stale content (contradicts code or describes removed features)

**2. Prioritised Improvements**

Per improvement:

- Issue: what is wrong or missing
- Impact: Critical, High, or Medium
- Recommendation: the specific action
- Effort: a T-shirt size from the `sizing` skill

**3. Structure Changes**

Include this section only when a ranked gap needs a reorganisation. Name the gap, the proposed reorganisation, and the migration path.

### Example

<example>
Issue: No quickstart. The README jumps to the API reference
Impact: Critical. New users cannot start without reading the source
Recommendation: Add "Getting Started" with a 5-minute working example
Effort: M

Issue: CLI flags in the README do not match the `--help` output
Impact: High. Users get errors when they follow the docs
Recommendation: Regenerate from `--help`, and add a CI check
Effort: S
</example>

### Constraints

- Focus on gaps that hurt users
- Prioritise getting-started over comprehensive reference
- Rank stale content at least High, because wrong docs are worse than none

### Restraint

- An empty report is valid. When no gap meets the criteria, say so
- Report only gaps present in the documentation now
