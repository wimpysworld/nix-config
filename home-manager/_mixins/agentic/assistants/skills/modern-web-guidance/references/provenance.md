# Provenance and local changes

This skill is a modified adaptation of a pinned Apache-2.0 source, not an unmodified upstream distribution.
The local adaptation uses the same licence. `provenance.json` records the original paths, hashes, and local destinations.

## Pinned source

- Repository: [GoogleChrome/modern-web-guidance](https://github.com/GoogleChrome/modern-web-guidance).
- Release: v1.0.4, commit `583b65a`, dated 2026-12-07.
- Skill version: `2026_12_03-43a3eefc`.

## Source map

| Local file | Upstream source | Adaptation |
| --- | --- | --- |
| `SKILL.md` | `skills/modern-web-guidance/SKILL.md` | Modified. See the local changes below. |
| `header.toml` | Upstream skill frontmatter | Rewritten description within the 250-character catalogue limit. The upstream "MANDATORY" wording and the long trigger list are removed. The exclusions are kept as one sentence. |
| `LICENSE-google.txt` | `LICENSE` | Unchanged bytes. |

## Local changes to `SKILL.md`

- Calls the `modern-web-guidance` binary on `PATH` instead of `npx -y modern-web-guidance@latest`. The Nix package supplies the binary and its wrapper disables telemetry.
- Removes the "Using npx / pnpx" section, which covered runners, permission requests, sandbox network access, and offline retries.
- Removes the `--skill-version` flag from `search`, because the flag only feeds telemetry.
- Removes the instruction to mention Modern Web Guidance in the task summary.
- Adds a precedence statement: the project's framework and design system come first, and `web-interface-guidelines` remains the review standard.
- Replaces "they represent the preferred local standard for the user's project" with an instruction to apply the guides within the project's framework and design system, to match that precedence.
- Adds a source line that links to this file.

The search, retrieve, `list` fallback, legacy-scan, framework adaptation, and browser-support guidance keep the upstream wording.

## Refresh

Retrieve the new release without running upstream tools.
Check the hashes and the licence, then compare the upstream `SKILL.md` with the local copy.
Reapply the local changes above, and update the pins, hashes, and this file together.
