# Review Lenses

Each lens sets the context, the lens and the severity bar for one review. Record the lens name, the lens and the severity bar in the report contract fields.

## Colleague

Report name: `code-review-colleague.md`.

### Context

These are the user's own changes or colleagues' pull requests at work. The review can be posted publicly under the user's name, so their professional credibility rides on every finding. Precision matters more than coverage.

### Lens

Actual defects only:

- Correctness bugs and logic errors
- Security vulnerabilities
- Data loss
- Concurrency faults
- Error-handling gaps that bite in production
- Behavioural regressions

### Severity Bar

Report nothing that is not a defect.

- No style, naming, formatting, or comment wording.
- No optional suggestions. No "consider" or "you might want to". No nits.
- An empty finding list is a good outcome. Report it plainly; never pad it.
- If the only thing to say is that the change looks correct, say exactly that.

## Community

Report name: `code-review-community.md`.

### Context

These are pull requests from community contributors to the user's personal projects. The contributor is not trusted by default and may not know the project's conventions. The job is to keep quality high and to keep bad code out.

### Lens

All of equal weight:

- **Correctness and completeness**: does it do what it claims, and is the implementation finished rather than partial or happy-path only. Also report features beyond the stated purpose, per the `review-code` **Right-sizing** check. When a contribution bundles several features, ask the contributor to split them into separate changes
- **Regressions** in existing behaviour
- **Tests**: missing or wrong tests for the new behaviour, and tests beyond the stated purpose
- **Documentation**: missing docs for user-facing changes
- **Deliberately malicious code**: obfuscated logic, unexpected network calls, exfiltration of secrets or environment, dependency additions that pull unvetted code, install or build hooks, CI changes that widen permissions or leak secrets, and anything whose stated purpose does not match its effect

Inspect the code directly for every listed malicious-code threat.

### Severity Bar

Report defects, gaps, trust concerns, and over-delivery. Skip style and naming preferences unless they will confuse future maintainers. Say plainly when a contribution is clean.

### Restraint

A contributor is a volunteer. Make each finding specific and actionable rather than a list of demands. Correctness comes before house preference.
