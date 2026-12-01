## Project Code Review

Review code for maintainability defects that can be fixed by removing, simplifying, replacing, or clarifying code.

Runs a full-project review. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `code-review.md` in the derived run directory, and use that directory for all fallback findings.

### Process

1. Read `communication-rules` first unless its complete, current instructions are in this context. Apply it before writing anything.
2. Delegate to a wide fan-out of workers, in parallel where possible. Split by directory, concern, or language so each worker has a small review surface. Recurse into nested directories when useful. First-party code only; exclude git submodules. Each worker runs this review over its own area, writes its findings to the file its packet names, and returns them. Name each file `<run-dir>/findings-<area>.md`, so no two collide.

   The coordinator alone plans and dispatches this command's work. Workers complete their assigned area and return directly. They never launch agents or invoke orchestrating commands.

3. Detect languages and target versions from project manifests and toolchain files, preferring explicit runtime declarations over inference (`go.mod`, `pyproject.toml`, `Cargo.toml`, `.tool-versions`, `.python-version`, `package.json`, etc.).
4. Hunt first for code that can disappear, per the `yagni` skill:
   dead code, unreachable blocks, unused exports/functions, commented-out code, obsolete feature flags, dead config, unused flexibility, one-implementation interfaces, factories with one product, wrappers that only delegate, uncalled code paths, features with no caller or user, redundant tests, tests that name no defect, and tests that no gate runs. Recommend removing tests, never adding them.
5. Hunt next for code that can be replaced:
   hand-rolled standard library behaviour, third-party packages with standard library equivalents, custom platform wrappers where the language or framework already provides the feature, and helper files that export one thin thing.
6. Hunt last for code that can shrink:
   duplicated logic, needless abstraction, over-wide APIs, repeated conditionals, and verbose code that can become the same logic in fewer lines.
7. For standard-library and native replacements, verify the replacement against the project's target version. Use official docs or language-specific MCP tools first, then Context7, then Exa.
8. Skip wrappers that enforce policy, preserve public API stability, or support older runtimes the project still targets.
9. Ignore formatting preferences, naming taste, and stylistic nits unless they materially harm comprehension.
10. Rate each finding by impact (1-10): 4-5 local friction, 6-7 recurring maintenance cost, 8-10 structural drag.
11. Include dead code with clear evidence even when small. Skip other findings rated below 4.
12. Output each improvement with a title, an implementation plan of sub-tasks sized with the `sizing` skill, a rationale, a risk rating (Low, Medium, or High, with a reason), an effort size from the `sizing` skill, and an impact rating from 1 to 10. Omit improvements rated 2 or lower, and order the rest by impact, highest first. For standard-library and native findings, add what was reimplemented, the replacement, the minimum version, and whether the project target permits it.
13. End the report with an estimated removal summary: lines, files, and dependencies that could be deleted. Count test lines separately.
14. Use the report path derived before fan-out.
15. Aggregate from the findings files, each one the source of record when its worker's reply did not arrive. Write the aggregated report to the derived path, then report that path.

### Restraint

- An empty or short report is a valid result. If the code holds up, say so and stop. Do not pad the report with borderline findings to look thorough.
- Report defects present in the code now. Do not raise speculative problems that depend on a future the code has not reached.
- Each finding must leave the code smaller or clearer. If a fix trades one form for another of equal weight, drop it. Do not propose change for its own sake.
- Recommend one fix per finding. Do not list rival approaches or reopen a call you have already made.
