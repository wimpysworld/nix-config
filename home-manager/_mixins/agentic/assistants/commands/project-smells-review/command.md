## Project Smells Review

Hunt for code smells. Not faint aromas - real stench that would make a seasoned developer
in this language ecosystem physically recoil. If it wouldn't make them puke, it doesn't belong here.

Runs a full-project smell hunt. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `code-smells.md` in the derived run directory, and use that directory for any fallback findings.

### Classical Smells (non-exhaustive)

| Smell | Signature |
|-------|-----------|
| God Class | One class that knows too much, does too much |
| Feature Envy | Method more interested in another class's data than its own |
| Shotgun Surgery | One change requires touching a dozen files |
| Primitive Obsession | Domain concepts buried in raw strings, ints, booleans |
| Data Clumps | Same group of fields travelling together everywhere |
| Divergent Change | One class changed for many unrelated reasons |
| Dead Code | Commented out, unreachable, never called |
| Long Parameter List | Functions that take five arguments deserve suspicion; eight deserve contempt |
| Inappropriate Intimacy | Classes that know each other's private business |
| Speculative Generality | Abstractions built for futures that never arrived |

### Fan-out

<!-- include: project-fan-out -->

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything
2. Fan out to `penry` workers, per **Fan-out**
3. Identify genuine smells only - not style nits, not minor awkwardness
4. Ignore formatting preferences, naming taste, and idiomatic disagreements unless they indicate a recognised smell
5. Name the smell precisely using classical terminology where applicable
6. If a finding cannot be named as a recognised smell or defended as equivalent structural decay, skip it
7. Prioritise smells that increase change surface, hide intent, or concentrate responsibility
8. Describe why it stinks - direct, no softening
9. Output each improvement with a title, an implementation plan of sub-tasks sized with the `sizing` skill, a rationale, a risk rating (Low, Medium, or High, with a reason), an effort size from the `sizing` skill, and an impact rating from 1 to 10. Rate 9-10 for significant complexity removed, 7-8 for notably better readability, 5-6 for minor duplication consolidated, 3-4 for minor cleanup, and 1-2 for cosmetic. Omit improvements rated 2 or lower, and order the rest by impact, highest first
10. Use the report path derived before fan-out
11. Write the aggregated report to the derived path, then report that path

### Restraint

- A clean report is a valid result. If nothing reaches real stench, say so and stop. Do not manufacture smells to fill the report.
- Report only smells you can point to in the code now. Skip anything that depends on a future the code has not reached.
