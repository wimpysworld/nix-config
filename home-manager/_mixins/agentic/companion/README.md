# Companions

The companions are three small Python programs that run for `martin` on Skrye and Zannah as systemd user services, and on Traya, a Mac, as launchd agents. They read GitHub, act through the host's sith account, and report each action as one Telegram line. None uses a model.

| Companion | What it does | When it runs |
| --- | --- | --- |
| `review-companion` | Approves pull requests that pass the merge gate, and clears the account's notification inbox | Every 30 minutes |
| `merge-companion` | Merges approved pull requests once CI allows it | Every 30 minutes |
| `release-companion` | Releases merged security fixes in the Haberdasher sources | Every hour |

The hosts merge 10 minutes apart, so one acts while the others wait for CI. Each host reviews five minutes before it merges, so it merges what it has just approved. A release is rare and waits six hours after a fix, so each host checks for one hourly, five minutes after one of its merge runs. A release run starts somewhere every 20 minutes.

| Host | Review companion | Merge companion | Release companion |
| --- | --- | --- | --- |
| Skrye | :25, :55 | :00, :30 | :05 |
| Zannah | :05, :35 | :10, :40 | :45 |
| Traya | :15, :45 | :20, :50 | :25 |

## Review and merge companions

Both companions search the owners in `OWNERS` for open pull requests from Dependabot, from GitHub Actions, and from the authors in `AUTHORS`: Martin and the three sith agents. `decide()` in `merge_companion.py` is the one gate for both, and it makes no network call.

The review companion approves the head when the gate passes. The merge companion merges only a head that an account other than its author approved, so your own approval also lets it merge. It also requests rebases, branch updates, and reruns, and approves held runs. Each merge run merges at most one pull request per repository and five in total.

A pull request from an author passes the gate when it is not a draft, cubic has reviewed its head commit, every review thread is resolved, every check passes, and GitHub allows the merge. A draft never merges, so keep a pull request in draft while you want to test it. GitHub refuses a self-approval, so a host leaves a pull request that its own account opened, from any class, to another host's review companion.

A version bump from the release companion passes only when the project's `just release` at the merge base commits exactly the same tree. Both companions check it, because the Moltis agents share the sith accounts and can approve too.

## Notifications

Each review run first accepts the account's repository invitations that Martin sent for a repository whose owner is in `OWNERS`. Both conditions stop anyone adding the agents to a third-party repository. It declines every other invitation, so each one reports once.

Each review run clears its own account's inbox. It marks a thread done when its pull request or issue is closed, merged or gone, when the thread is about anything else, such as a CI run, or when nothing on an open item asks the account to act. A thread asks when it is a mention, an assignment, or a review request that the account has not answered. A mention by any account outside `AUTHORS` sends one 👋🏻 line that links to the mentioning comment, and the thread is then marked done, so the companions ignore it. When the latest comment does not hold the mention, the line links to the pull request or issue and names its author instead. Bots count as outside `AUTHORS`, because cubic quotes pull request text and Dependabot carries upstream release notes. Mentions by `AUTHORS` and open review requests stay, for a future handler. GitHub brings a done thread back when new activity arrives, so a new mention reports again.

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
| 👍🏻 | Pull request approved for the merge companion |
| 🏁 | Pull request merged, or release tag pushed |
| 🤲🏻 | Security release issue or version bump pull request opened |
| 🤞🏻 | Rebase, branch update, rerun, or approval of held runs requested |
| ✋🏻 | Item held for you, including a merge that a repository rule refuses |
| 👋🏻 | Mention by an account outside `AUTHORS`, ignored |
| 🫶🏻 | Repository invitation accepted |
| 🖕🏻 | Repository invitation declined |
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

`checks.<system>.merge-companion`, `checks.<system>.release-companion`, and `checks.<system>.review-companion` in `flake.nix` run the matching `test_*.py` file. Run any of them with `python3` to test without Nix.
