## Project Quality Review

Judge whether an expert in this project's ecosystem would be proud of it. Give one verdict, **impressed**, **ambivalent** or **disgusted**, and make the case from project evidence. Load the `yagni` skill for the test strategy dimension. The review edits nothing.

Runs a full-project review. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `quality-review.md` in the derived run directory. Each worker writes its fallback findings to `<run-dir>/findings-<area>-<worker-id>.md`, so no two files collide.

### Scope

<!-- include: tailor-scope -->

Profile the project first: its type (library, application or command-line tool, service, or configuration repository), its OSPS Baseline maturity level (pick the lower level when unsure), whether it publishes artefacts, and whether it is public or private.

| # | Dimension | Agent | What it checks |
| --- | --- | --- | --- |
| 1 | Ecosystem idiom and structure | `penfold` | Layout, formatter and linter follow the ecosystem's official guidance and are enforced. Module boundaries are deliberate |
| 2 | Dependencies and pinning | `batfink` | Committed lockfile, pinned toolchain, an update tool, no vendored binaries |
| 3 | CI/CD | `batfink` | Pinned actions, least-privilege tokens, no dangerous triggers, tests gate merges, CI runs the local commands |
| 4 | Test strategy | `penfold` | Tests at the levels that the risk needs, run in CI, testing behaviour at boundaries |
| 5 | Release and versioning | `penfold` | Unique SemVer or CalVer versions, matching tags, release notes for people, releases built in CI |
| 6 | Documentation | `velma` | The README says what the project is and how to install and use it. The external interface has a reference |
| 7 | Licence and contribution | `velma` | A standard licence, declared in the manifest. A stated contribution process |
| 8 | Security posture | `batfink` | No secrets in the tree or history, a security contact, static analysis and vulnerability scanning in CI |
| 9 | Boundary and correctness red flags | `batfink` | Secrets, unvalidated input, shell or SQL built from input, unsafe deserialisation, root without need, unverified downloads, CI that cannot fail, tests or checks disabled in bulk |

Calibration:

- Dimensions 1 to 4 are the core dimensions and apply at every maturity level. Governance, release and supply-chain controls scale with the level. A control from a higher level is a note.
- A project that publishes nothing is not rated on signing or provenance. A private project without Tailor is not rated on licence and contribution.
- A dimension or check that `.tailor.yml` manages reads "Managed by Tailor" and does not affect the verdict.
- Run forge checks (branch protection, required reviews, release signing) read-only, with `gh` subcommands or `gh-api-safe`, when the remote is GitHub and `gh` is authenticated. Check only settings that `.tailor.yml` does not manage. Otherwise mark them "Not assessed".

Cite project evidence: files, workflows, manifests and tags. Name code only for a red flag, with one or two `path:line` examples per class. A red flag counts only when the code is on a production path, the input comes from outside the trust boundary, and no control is nearby. When one condition is unknown, list it as a question for `project-security-review`. Point detailed supply-chain and infrastructure findings to `project-security-review`. A vulnerable or end-of-life dependency is a question for `project-security-review`, never a note. When another review owns a weakness, such as tests that no gate runs, give the count and name that review instead of listing the items.

### Fan-out

<!-- include: project-fan-out -->

Group the work by agent, not by directory. Each packet names its agent and its dimensions from the table, and its worker returns a rating and evidence for each dimension.

### Verdict

Class each finding as a red flag, a weakness (a missed expectation at this level, with a named cost), or a note. One root cause is one finding. Rate each dimension Strong, Sound, Weak, Not applicable or Not assessed. Notes never move the verdict.

| Verdict | Rule |
| --- | --- |
| Impressed | No red flag. No Weak core dimension. At most one Weak dimension elsewhere. At least three Strong dimensions, and dimension 1 is one of them |
| Ambivalent | Every other case. One isolated red flag caps the verdict here |
| Disgusted | A pattern of red flags: two or more red-flag classes, or one class repeated across the project |

"Not assessed", "Not applicable" and "Managed by Tailor" count for no verdict. When more than three dimensions are "Not assessed", state that the verdict covers the checkout only.

### Output

1. The verdict, with a one-paragraph case.
2. The profile, and whether forge data was read.
3. One line per dimension: its rating and the decisive evidence.
4. The red flags, with `path:line`.
5. The weaknesses, one per root cause, each with its cost.
6. The notes, as a short list.
7. What was not assessed, and the command that covers it.

Aggregate from the worker replies. Read a findings file only when a completed worker's reply omits its findings. Write the report to the derived path, then report that path.

### Restraint

- **Impressed** with no weaknesses is a valid result. Do not search for a fault to balance the report.
- A missing file is weak evidence. Check whether the project meets the purpose another way.
- A departure from ecosystem guidance with a written reason, or a choice that the guidance leaves open, is not a finding.
- Judge the project as it stands, not at a size that it has not reached.
