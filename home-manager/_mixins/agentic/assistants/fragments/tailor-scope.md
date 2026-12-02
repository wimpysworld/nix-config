Skip what Tailor manages. When `.tailor.yml` exists, read it before the review:

- Files under `swatches:` with `alteration: always` are out of scope, because Tailor rewrites them.
- Files under `swatches:` with `alteration: first-fit` belong to the project and stay in scope.
- A file whose first line is `# Managed by Tailor: <path>` is out of scope, as if it were an `alteration: always` swatch.
- Forge settings under `repository:`, `ruleset:`, `code_scanning:`, `code_quality:`, `actions:`, `labels:` and `license:` are out of scope.

Never recommend a change to anything out of scope.
