## Project YAGNI Review

Find code and tests that the project can delete or simplify with no change to observable behaviour. Load the `yagni` skill and name it in every worker packet. The review deletes nothing.

Runs a full-project review. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `yagni-review.md` in the derived run directory. Each worker writes its fallback findings to `<run-dir>/findings-<area>-<worker-id>.md`, so no two files collide.

### Scope

<!-- include: tailor-scope -->

In scope:

- Dead code: unreachable blocks, unused exports and functions, commented-out code, obsolete feature flags, dead configuration.
- Unused flexibility: abstractions with one implementation, factories with one product, wrappers that only delegate, options that nothing sets.
- Replaceable code: hand-rolled standard library or platform features, and packages with a standard library equivalent. Read the target version from the manifests and toolchain files (`go.mod`, `pyproject.toml`, `Cargo.toml`, `.tool-versions`, `package.json`). Verify each replacement at that version with official documentation or a language MCP tool first, then Context7, then Exa.
- Shrinkable code: over-wide APIs, repeated conditionals, configuration sprawl, dependencies that can go.
- Test bloat, as `yagni` defines it: tests that name no defect, coverage-chasing tests, change-detector tests, constant pins, snapshot sprawl, over-mocking, duplicated cases for one failure, tests of private helpers, tests that no gate runs.
- Test structure: setup and teardown copied across files, fixtures rebuilt in every test, cases that belong in one table-driven test.

Never flag regression tests for a known bug, tests that guard security or data-loss paths, wrappers that enforce policy or keep a public API stable, or support for runtimes that the project still targets.

Out of scope: copies of one block in code, naming and patterns that spread (`project-smells-review`), the project verdict (`project-quality-review`), missing tests (`project-tests-review`).

Every recommendation leaves observable behaviour unchanged: the public API, outputs, side effects, defaults and error handling. Drop any finding that would change behaviour. Every finding states its evidence, for example no callers, unreachable, or an equivalent standard library feature at the target version.

### Fan-out

<!-- include: project-fan-out -->

Run two lanes, both with `penry`: a code lane for each area, and a tests lane for the test files. Name the lane in each packet.

### Output

Rank the findings by what they remove, largest first. Each finding gives:

- The evidence, with `path:line`.
- The action: delete, merge, replace, or consolidate. A replacement also names the replacement and its minimum version.
- The risk, Low, Medium, or High, with a reason.
- The size, from the `sizing` skill.

End the report with the removable lines, split into code and tests, and the files and dependencies that can go.

Aggregate from the worker replies. Read a findings file only when a completed worker's reply omits its findings. Write the report to the derived path, then report that path.

### Restraint

- An empty report is a valid result. When nothing can go, say so and stop.
- Report only what the code holds now, not what a future change might need.
- Recommend one action per finding.
