This section is the shared policy for `make-pr` and `babysit-pr`. Classify the verified receiving repository, not the fork or local checkout. Match exact GitHub owner logins case-insensitively:

- `personal`: `wimpysworld`, `Oval-Tutu`, `noughtylinux`, `quickemu-project`, or `linuxmatters`.
- `work`: an organisation that the work profile, `~/Chainguard/.agents/work-profile.md`, lists. When that file is absent, no owner is `work`.
- `community`: the user or trusted project instructions explicitly identify this destination as a third-party contribution.
- `unknown`: none of the above, or the evidence conflicts.

An explicit user classification for this destination takes precedence. A confirmed owned or managed project is `personal`, and confirmed work is `work`. Record the evidence and its scope. Do not extend one repository's answer to its whole organisation or change this allowlist during execution.

Email, checkout location, fork ownership, write access, organisation membership, and a similar owner name do not establish ownership. An unlisted owner is unknown, not automatically third-party.
