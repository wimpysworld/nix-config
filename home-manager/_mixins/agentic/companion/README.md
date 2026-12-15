# Companions

The companions are two small Python programs that run as systemd user services for `martin` on Skrye and Zannah. They read GitHub, act through the host's sith account, and report each action as one Telegram line. Neither uses a model.

| Companion | What it does | When it runs |
| --- | --- | --- |
| `merge-companion` | Merges automated update pull requests and the release companion's version bumps once CI allows it | Every 30 minutes from 00:00 to 08:00 Europe/London |
| `release-companion` | Releases merged security fixes in the Haberdasher sources | Every hour |

The hosts take turns: Skrye runs at :00 and :30 for merges and at :05 for releases, Zannah at :15 and :45 for merges and at :35 for releases. One host acts while the other waits for CI.

## Merge companion

The merge companion searches the owners in `OWNERS` for open pull requests from Dependabot, from GitHub Actions, from the nix-config package freshener, and from the release companion. `decide()` in `merge_companion.py` holds every rule, and it makes no network call. Each run merges at most one pull request per repository and five in total. A bump pull request from the release companion merges only when the project's `just release` at the merge base commits exactly the same tree, because the Moltis agents share the sith accounts.

## Release companion

The release companion counts a fix as unreleased when a runtime Dependabot alert was fixed, or a pull request on a `security/` branch merged, since the latest release tag. Two hours after the newest fix, it opens a `Security release X.Y.Z` issue as the record. The version is the next patch, or the next minor when a `feat` commit is unreleased. An unreleased breaking change holds the release.

Once CI on the default branch is green, the companion runs the project's own `just release X.Y.Z` in a fresh clone, inside `nix develop` when the project has a flake. When the recipe commits a version bump, the companion pushes it as `release/X.Y.Z` and opens a pull request for the merge companion. When the recipe only tags, the companion pushes the tag and closes the issue. A project without a `release` recipe holds.

The recipe gets no token and an empty Git configuration, so it can only change the clone. The token reaches `git clone` and `git push` through the environment.

## State

GitHub holds the state: the open security release issue, the bump pull requests, branches, and tags. Every run reads it again, so a run that stops part way finishes its work on the next run. Each host also keeps two files in `~/.local/state/<companion>/`:

- `notified.json` lists the held items that already sent a ⚠️ line, so each one reports once per host.
- `failing` marks a failure streak, so the first failure sends one 🚨 line and the first success after it sends one ✅ line.

## Telegram lines

| Line | Meaning |
| --- | --- |
| 🏁 | Pull request merged |
| 👍 | Pull request approved before the merge |
| 🤞🏻 | Rebase or branch update requested |
| 🔁 | Failed jobs rerun |
| ▶️ | Held workflow runs approved after the `vendorHash` check |
| 🛡️ | Security release issue opened |
| 🤲🏻 | Version bump pull request opened |
| 🏷️ | Release tag pushed |
| ⚠️ | Item held for a person |
| 🚨 and ✅ | Companion run failing, and recovered |

## Run by hand

The units use `Type=exec`, so `systemctl start` returns as soon as the run begins.

```sh
systemctl --user start release-companion
journalctl --user -u release-companion -f
```

## Tests

`checks.<system>.merge-companion` and `checks.<system>.release-companion` in `flake.nix` run `test_merge_companion.py` and `test_release_companion.py`. Run either file with `python3` to test without Nix.
