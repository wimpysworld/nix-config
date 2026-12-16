# Companions

The companions are two small Python programs that run for `martin` on Skrye and Zannah as systemd user services, and on Traya, a Mac, as launchd agents. They read GitHub, act through the host's sith account, and report each action as one Telegram line. Neither uses a model.

| Companion | What it does | When it runs |
| --- | --- | --- |
| `merge-companion` | Merges automated update pull requests and the release companion's version bumps once CI allows it | Every 30 minutes |
| `release-companion` | Releases merged security fixes in the Haberdasher sources | Every hour |

The hosts merge 10 minutes apart, so one acts while the others wait for CI. A release is rare and waits six hours after a fix, so each host checks for one hourly, five minutes after one of its merge runs. A release run starts somewhere every 20 minutes.

| Host | Merge companion | Release companion |
| --- | --- | --- |
| Skrye | :00, :30 | :05 |
| Zannah | :10, :40 | :45 |
| Traya | :20, :50 | :25 |

## Merge companion

The merge companion searches the owners in `OWNERS` for open pull requests from Dependabot, from GitHub Actions, and from the authors in `AUTHORS`: Martin and the three sith agents. `decide()` in `merge_companion.py` holds every rule, and it makes no network call. Each run merges at most one pull request per repository and five in total.

A pull request from an author merges when it is not a draft, cubic has reviewed its head commit, every review thread is resolved, every check passes, and GitHub allows the merge. A draft never merges, so keep a pull request in draft while you want to test it. The companion approves the head first. GitHub refuses a self-approval, so a host leaves a pull request that its own account opened, from any class, to another host.

A version bump from the release companion merges only when the project's `just release` at the merge base commits exactly the same tree, because the Moltis agents share the sith accounts.

## Release companion

The release companion counts a fix as unreleased when a runtime Dependabot alert was fixed, or a security pull request merged, since the latest release tag. A security pull request has a `security/` branch, or a label or title that names security, a CVE, or a GHSA advisory. While one is open, the companion waits, so that its fix joins the release. Six hours after the newest fix, it opens a `Security release X.Y.Z` issue as the record. The version is the next patch, or the next minor when a `feat` commit is unreleased. An unreleased breaking change holds the release.

Once CI on the default branch is green, the companion runs the project's own `just release X.Y.Z` in a fresh clone, inside `nix develop` when the project has a flake. When the recipe commits a version bump, the companion pushes it as `release/X.Y.Z` and opens a pull request for the merge companion. When the recipe only tags, the companion pushes the tag and closes the issue. A project without a `release` recipe holds.

The recipe gets no token and an empty Git configuration, so it cannot push. It runs as `martin` with no sandbox, so it can still write outside the clone and use the network. The token reaches `git clone` and `git push` through the environment.

## State

GitHub holds the state: the open security release issue, the bump pull requests, branches, and tags. Every run reads it again, so a run that stops part way finishes its work on the next run. Each host also keeps two files in `~/.local/state/<companion>/`:

- `notified.json` lists the held items that already sent a ✋🏻 line, so each one reports once per host.
- `failing` marks a failure streak, so the first failure sends one 👇🏻 line and the first success after it sends one 👆🏻 line.

## Telegram lines

| Line | Meaning |
| --- | --- |
| 👍🏻 | Pull request approved before the merge |
| 🏁 | Pull request merged, or release tag pushed |
| 🤲🏻 | Security release issue or version bump pull request opened |
| 🤞🏻 | Rebase, branch update, rerun, or approval of held runs requested |
| ✋🏻 | Item held for you |
| 👇🏻 | Companion run failing |
| 👆🏻 | Companion run recovered |

## Run by hand

On Skrye and Zannah, the units use `Type=exec`, so `systemctl start` returns as soon as the run begins.

```sh
systemctl --user start release-companion
journalctl --user -u release-companion -f
```

On Traya, each run writes to `~/Library/Logs/<companion>.log`.

```sh
launchctl kickstart gui/$(id -u)/org.nix-community.home.release-companion
tail -f ~/Library/Logs/release-companion.log
```

## Tests

`checks.<system>.merge-companion` and `checks.<system>.release-companion` in `flake.nix` run `test_merge_companion.py` and `test_release_companion.py`. Run either file with `python3` to test without Nix.
