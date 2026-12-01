Build and test only what a stated requirement needs now. Every line and every test needs a maintainer forever.

Project rules come first. When a repository `AGENTS.md` `## Tests` section, a contributing guide, or a domain skill sets its own rules, follow them, and apply this skill where they are silent.

## Scope

- Build only what a stated requirement needs now.
- Do not add options, extension points, or an abstraction with one implementation.
- Do not handle cases that no requirement names.
- Report other ideas as follow-ups. Do not build them.
- When a request bundles several changes, split it. File only the parts that serve a stated need. Record each rejected part in one line under `Out of scope`.

| Change | What is needed | What to skip |
| --- | --- | --- |
| Feature | The smallest version that meets the requirement | Options, extension points, cases that no requirement names |
| Fix | The change that removes the cause, plus one regression test that fails before the fix | Refactoring nearby code, fixing other bugs that the task does not name |
| Refactor | The same behaviour, with existing tests as the safety net | New features, new tests other than for a gap that the refactor exposes |
| Performance | A measurement before and after, and a change to the measured hotspot only | Speculative optimisation, permanent benchmarks where the project runs none |
| Documentation | Text that the change makes necessary or makes wrong | Rewriting unrelated sections |

## Tests

The default is no new test.

Write no test when a compiler, type checker, linter, schema, build, or existing test already catches the defect. Write none for configuration, data, or wiring with no logic. Write none when the only possible test repeats the implementation. When the project has no test harness, report the gap and do not add one.

Before you write a test, name the defect that it catches on a critical path. If you cannot name one, do not write the test. Critical paths are, in order:

1. A known regression. Reproduce it before the fix.
2. Data loss or corruption.
3. Security and trust boundaries, including money paths.
4. Public contracts: CLI arguments, API responses, file formats, and parsers.

Write one test per failure mode, not one test per branch or method. Test through the public interface.

Avoid:

- Tests of private helpers.
- Over-mocking. Mock only at process boundaries, and assert on results, not on calls.
- Change-detector tests that restate the code's call sequence.
- Constant pins: versions, message strings, formatted numbers, and default values.
- Snapshot sprawl. Use a snapshot only when its exact form is the contract.
- Duplicated cases that exercise the same failure.
- Tests that no gate runs.

## Traceability check

- Every changed file or hunk traces to a stated requirement. Remove or report untraced code.
- Every new test names the defect that it catches on a critical path. Remove a test that names no defect.
- Every plan phase traces to a requirement. Each phase after the first states why it cannot merge into another.
- In review, untraced code and untraced tests are findings, the same as missing work.

## Size facts

Report lines added and removed, split into code and tests, for example from `git diff --numstat`. Set no limit on these numbers. Nothing passes or fails on them. They show a human an imbalance.
