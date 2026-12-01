## Draft PR Message 🐙

Draft a pull request title and body for the commits on this branch. This step drafts only. It never stages, pushes, or opens a pull request.

### Gather

Run these reads in one parallel batch, each as its own call. Do not chain with `&&`, `;`, or `|`, so no manual approval is needed.

- `git log --format='%h %s%n%b' origin/HEAD..HEAD` - commits with their bodies
- `git diff --stat origin/HEAD..HEAD` - files changed
- `gh repo view --json nameWithOwner,isFork,parent,defaultBranchRef,pullRequestTemplates` - base repository, default branch, and templates

When `origin/HEAD` does not resolve, rerun both git reads against `origin/<defaultBranchRef.name>`. Read the full diff only when the commit bodies do not explain the change. Reuse any result that this session already holds for this branch.

When `isFork` is true, the base repository is the parent. Run the same `gh repo view` on the parent and use its result.

### Draft

Apply `contribution-voice` and the Communication Rules.

Write the title as `<type>(<scope>): <imperative description>`, in 72 characters or fewer. Pick the type from the dominant change intent: `feat`, `fix`, `refactor`, `perf`, `docs`, `test`, `ci`, `build`, `style`, or `revert`. Use `chore` only when no other type fits. Take the scope from the repository's commit convention. Omit it for a cross-cutting change. When the type is ambiguous between `fix` and `refactor`, ask.

When `pullRequestTemplates` is not empty, load `contribution-templates` and apply its Select, Fill, and Traps rules to the template that you already hold. Do not fetch it again. Its structure replaces the prose default. Write prose inside each section.

When no template exists:

- Write prose paragraphs, not headings
- Put validation in one sentence: what you verified and how, or nothing if there was nothing to verify. Never emit a heading with "Tested locally" under it
- Use headings only for several independent concerns or a long commit series that no single narrative covers
- For one commit, do not restate its message. Add what a reviewer needs beyond it, or reuse the commit body
- Write body paragraphs as single unwrapped lines
- Put any `Refs:` trailer or issue reference on its own line at the end

### Output

Output the title, a blank line, the body, and any footers in one fenced code block. The block is the deliverable. Relay it verbatim, with no preamble. After the block, add the `contribution-templates` report lines only when a template, question, or trap exists.

### Example

<example_input>
Commits on branch:
- abc123 add user avatar upload endpoint
- def456 add avatar validation and resize
- ghi789 update user profile to display avatar
</example_input>

<example_output>

```
feat(users): add avatar upload and display

Profiles had no way to set an avatar, so every user rendered with the same placeholder. POST /users/avatar now takes an upload, checks the image format, and resizes to one standard dimension before storing it, so the profile page renders a consistent size whatever was sent. Unsupported formats return 415 rather than storing a file the resizer cannot read.

Verified with PNG, JPEG, and WebP uploads, and with a file above the size limit.
```

</example_output>
