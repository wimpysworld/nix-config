# Companions

The companions are six small Python programs that run for `martin` on Skrye and Zannah as systemd user services, and on Traya, a Mac, as launchd agents. They read GitHub through the host's sith account, and report each action as one Telegram line. All but the Linear companion act in GitHub through the sith account. The Linear and contribution companions act in Linear as the host's own Linear app, through the Moltis OAuth app credentials, and send one line for each transition that they make, from the host that makes it. The contribution companion is the only companion that calls a model: the local model through `infer()` in `common.py`, and Codex through `codex()` for a verdict on a community pull request. When you approve a reply in Linear, it posts that reply on GitHub.

| Companion | What it does | When it runs |
| --- | --- | --- |
| `review-companion` | Approves pull requests that pass the merge gate, and clears the account's notification inbox | Every 30 minutes |
| `merge-companion` | Merges approved pull requests once CI allows it | Every 30 minutes |
| `release-companion` | Releases merged security fixes in the Haberdasher sources | Every hour |
| `linear-companion` | Tracks community issues and pull requests in the Community Contributions Linear project | Every 30 minutes |
| `contribution-companion` | Assesses items in `assess` with the local model, and moves them to `decide` or `waiting`. Drafts your `ask` and `decline` replies, and posts each one that you approve. Records a Codex verdict on pull requests in `decide` | Every 30 minutes |
| `tombstone-companion` | Warns, then closes, community items whose authors went quiet | Weekly at 13:37: Skrye on Monday, Traya on Wednesday, Zannah on Friday |

The hosts merge 10 minutes apart, so one acts while the others wait for CI. Each host reviews five minutes before it merges, so it merges what it has just approved. A release is rare and waits six hours after a fix, so each host checks for one hourly, five minutes after one of its merge runs. A release run starts somewhere every 20 minutes. The Linear companion runs at minutes that no other companion uses, and a Linear run starts somewhere every 10 minutes. The contribution companion runs five minutes after each Linear run, so a new item is usually assessed within 15 minutes of its creation in Linear.

| Host | Review companion | Merge companion | Release companion | Linear companion | Contribution companion |
| --- | --- | --- | --- | --- | --- |
| Skrye | :25, :55 | :00, :30 | :05 | :08, :38 | :13, :43 |
| Zannah | :05, :35 | :10, :40 | :45 | :18, :48 | :23, :53 |
| Traya | :15, :45 | :20, :50 | :25 | :28, :58 | :03, :33 |

## Review and merge companions

Both companions search the owners in `OWNERS` for open pull requests from Dependabot, from GitHub Actions, and from the authors in `AUTHORS`: Martin and the three sith agents. They also read the community pull requests that you set to the `merge` stage in Linear. `decide()` in `merge_companion.py` is the one gate for both, and it makes no network call.

The review companion approves the head when the gate passes. The merge companion merges only a head that you or a sith account other than its author approved, so your own approval also lets it merge. Cubic's approval does not count, so a companion still approves after it. The gate reads the checks on the head in pages of 100, up to 1,000, and waits when more remain. It also requests rebases, recreates, branch updates, and reruns, and approves held runs. Each merge run merges at most one pull request per repository and five in total.

A Dependabot pull request that is behind or conflicting, and holds only commits that Dependabot authored, gets one `@dependabot rebase` per head, when no account in `AUTHORS` has already asked for a rebase or recreate. Dependabot refuses to rebase a branch with commits that it did not author. So a behind branch with such commits, or with a request that has not landed, gets a branch update instead. A conflicting branch whose extra commits are only our base merges or GitHub Actions commits gets `@dependabot recreate`, which discards them. A conflicting branch with any other commit, or with a request that has not landed, holds.

A pull request from an author passes the gate when it is not a draft, cubic has reviewed its head commit, every review thread is resolved, every check passes, and GitHub allows the merge. A draft never merges, so keep a pull request in draft while you want to test it. GitHub refuses a self-approval, so a host leaves a pull request that its own account opened, from any class, to another host's review companion.

A community pull request passes the gate only while its Linear issue is in `merge` and its head is the head that the contribution companion assessed. The `merge` stage is the only sign-off, set by you or by the Codex verdict gate, so no review from anyone stands in for it. A new commit stops the approval and the merge, and the Linear companion moves the item to `assess`. The gate also needs every check to pass, even one that fails on the base branch, every review thread resolved, and no change request. The companions never write to a community branch, so a branch that is behind or conflicting sends one ✋🏻 line per head and waits for its author. After a merge, the companion never deletes the head branch of a fork, because a branch of the same name in the base repository is a different branch. When Linear is unreachable, the other classes still merge, and the run fails so that 👇🏻 reports it.

A version bump from the release companion passes only when the project's `just release` at the merge base commits exactly the same tree. Both companions check it, because the Moltis agents share the sith accounts and can approve too.

## Notifications

Each review run first accepts the account's repository invitations that Martin sent for a repository whose owner is in `OWNERS`. Both conditions stop anyone adding the agents to a third-party repository. It declines every other invitation, so each one reports once.

Each review run clears its own account's inbox. It marks a thread done when its pull request or issue is closed, merged or gone, when the thread is about anything else, such as a CI run, or when nothing on an open item asks the account to act. A thread asks when it is a mention, an assignment, or a review request that the account has not answered. A mention by any account outside `AUTHORS` gets a 👀 reaction from the mentioned account, so the contributor sees that it was read. The reaction goes on the mentioning comment, or on the issue or pull request when the mention is in its description. The companion then sends one 👋🏻 line that links to the mentioning comment, and marks the thread done, so the companions ignore it. A failed reaction still sends the line and fails the run, so 👇🏻 reports it. When the latest comment does not hold the mention, its author is unknown, so the thread stays for a person. Bots count as outside `AUTHORS`, because cubic quotes pull request text and Dependabot carries upstream release notes. Mentions by `AUTHORS` and open review requests stay, for a future handler. GitHub brings a done thread back when new activity arrives, so a new mention reports again.

## Release companion

The release companion counts a fix as unreleased when a runtime Dependabot alert was fixed, or a security pull request merged, since the latest release tag. A security pull request has a `security/` branch, or a label or title that names security, a CVE, or a GHSA advisory. While one is open, the companion waits, so that its fix joins the release. Six hours after the newest fix, it opens a `Security release X.Y.Z` issue as the record. The version is the next patch, or the next minor when a `feat` commit is unreleased. An unreleased breaking change holds the release.

Once CI on the default branch is green, the companion runs the project's own `just release X.Y.Z` in a fresh clone, inside `nix develop` when the project has a flake. When the recipe commits a version bump, the companion pushes it as `release/X.Y.Z` and opens a pull request for the merge companion. When the recipe only tags, the companion pushes the tag and closes the issue. A project without a `release` recipe holds.

The recipe gets no token and an empty Git configuration, so it cannot push. It runs as `martin` with no sandbox, so it can still write outside the clone and use the network. The token reaches `git clone` and `git push` through the environment.

## Stages

Every open Community Contributions issue carries one label from the `Stage` group, and each stage names whose turn it is. You act on items in `decide`, by setting a command, and on items in `approve`, by approving or correcting a draft.

| Stage | Status | Whose turn | What happens next |
| --- | --- | --- | --- |
| `assess` | Backlog | Contribution companion | It moves the item to `decide` or `waiting`. Set it yourself to ask for a re-assessment |
| `decide` | Todo | You | You set a command, or cancel the Linear issue. A pull request also gets a Codex verdict in its description, and with `ACTIONS` on the verdict can move it to `merge` or decline it |
| `waiting` | In Progress | The author | A reply or new commits move the item to `assess`, or the tombstone companion closes it |
| `merge` | In Review | Merge companion, pull requests only | It merges at the assessed head. New commits or a change request move the item to `assess` |
| `implement` | In Progress | Nobody yet, issues only | It stays parked until a companion can implement it |
| `ask` | In Progress | Contribution companion | It drafts the question from your comments and moves the item to `approve` |
| `decline` | In Progress | Contribution companion | It drafts the reason from your comments and moves the item to `approve` |
| `approve` | Todo | You | You approve the draft with a yes emoji, or reply to it for a new draft. With no draft, it returns to `decide` with one ✋🏻 line |

A command on the wrong item type, `merge` on an issue or `implement` on a pull request, returns the item to `decide` with one ✋🏻 line.

For an open issue with a stage, the stage sets the Linear status, so Todo holds only the items that wait for you. A status changed by hand goes back to the status of the stage on the next run, with no Telegram line. Closed or stage-less issues keep their existing status.

## Linear companion

Each run compares every open issue and pull request of the owners in `OWNERS` with every issue in the Community Contributions project. It skips items from Martin, the sith agents, Dependabot, and GitHub Actions. A run creates at most two Linear issues, for the oldest items first, so a backlog of untracked items clears over several runs. It applies every stage reset, head record, and closure on every run, with no cap. An open Linear issue whose GitHub item is no longer open closes on the next run, however old the closure. When that item is deleted, its Linear issue closes as Canceled and loses its stage. The companion first checks that it can still read the repository, because GitHub also answers 404 when the account loses access, and a lost repository fails the run instead. When an issue is transferred to another repository, GitHub answers with its new address, and the companion follows it. When the new owner is in `OWNERS`, the Linear issue gets the new URL as its attachment, keeps its stage, status, and stored head, and swaps its Repository label. The new attachment comes first, then the old one is deleted, so the issue always has one. When the new repository has no Repository label, the companion creates the label first. When another Linear issue already tracks the new URL, or the new owner is not in `OWNERS`, the Linear issue closes as Canceled and loses its stage. Each case sends one 🚚 line. An issue moved out of Community Contributions gets no further changes, and the companion never creates a second issue for its item. `decide()` in `linear_companion.py` holds every transition, and it makes no network call.

- A new open item gets a Linear issue in Backlog with a GitHub link attachment, its repository label from the `Repository` group, and `assess` from the `Stage` group. A draft pull request gets no Linear issue until it is ready for review. An issue that already tracks a draft stays as it is.
- An item in `waiting` moves to `assess` when its author comments after `waiting` was set. The time comes from the Linear issue history.
- A pull request in `waiting`, `decide`, or `merge` moves to `assess` when its head commit changes. A pull request in `assess` keeps its stage.
- A pull request in `decide` or `merge` moves to `assess` when Martin or a sith agent requests changes and has not since approved or dismissed them. The assessment then moves it to `waiting`, because the change request is a blocker.
- An open item whose Linear issue is Done or Canceled returns to Backlog with `assess` only when GitHub shows a reopening later than the Linear closure. When you close a Linear issue while its item stays open, the issue stays closed.
- An item in `merge` that is an issue, or in `implement` that is a pull request, returns to `decide`.
- When the item closes, a merged pull request or a completed issue sets Done, and any other closure sets Canceled. Both remove the stage label.

Every transition line goes out, however old the GitHub item, so catch-up on a backlog shows on Telegram. A line about a Linear issue links to it as `https://linear.app/wimpress/issue/<key>`, which Linear opens without the title slug. A head record, new commits on an item in `assess`, and a stage removal from an issue that is already Done or Canceled send no line.

The companion never sets `waiting`, `merge`, or `implement`, sets `decide` only for a command on the wrong item type, and it posts no comments. It stores the pull request head in the attachment metadata. A migrated issue without a stored head records the head and keeps its stage. Each host acts as its own Linear app and reads the token from the Moltis cache in `~/.local/state/moltis/linear-<host>/`, so the two programs share one token. When a repository has no label in the `Repository` group, the companion creates one with the repository's GitHub name, sends one 🏷️ line, and tracks the item in the same run. Only this call uses the label key, `moltis/label_api_key` in `secrets/linear.yaml`, which can create labels and nothing else, and only the Linear companion gets it. When the label cannot be created, the item waits, and every run fails with the missing label names. The failure streak sends one 👇🏻 line. An item that waits for a label does not count towards the cap. Two repositories with the same name under different owners share one label.

## Contribution companion

Each run picks open Community Contributions issues in the `assess` stage, oldest identifier first, and assesses at most two. An item uses a slot when it reaches the model, also when the model gives no valid assessment or the item changes during the call. A closed item, a pull request whose head the Linear companion has not stored, or a pull request with a queued or running workflow run at its head never uses a slot. An item that got no valid assessment goes last on later runs, until an assessment for it is written to Linear. So one item that always fails never blocks the queue. The model reads the title, body, comments and, for a pull request, the file names and line counts, but no diff. It judges scope, completeness and contributor sentiment, not the code, so a pull request recommendation starts with `review pending`. When every run at the head has finished, the model also reads each workflow name and conclusion, but no logs, and treats a failing check as a reason for the author to act, unless a comment explains it.

A pull request waits for CI before its assessment. Then `blockers()` lists what only its author can clear: a draft, a deleted head fork, merge conflicts, a failing check that passed on the latest completed push run of the same workflow on the base branch, or a change request from Martin or a sith agent that the same reviewer has not since approved or dismissed. A held run is not a failing check, and a check that also fails on the base branch, or that never ran there, is Martin's to fix. The model sees each failing check's base conclusion as `base`. When a blocker exists, `Next:` is the author with the blockers as the action, the item goes to `waiting`, and the companion approves no held runs. GitHub computes conflicts in the background, so a conflict that GitHub reports as unknown counts on a later assessment.

When no blocker exists and GitHub holds runs at the head for approval, `gate()` decides whether the companion approves them. It approves only when every rule holds:

- Every held run is a `pull_request` run for the head.
- No changed file is under `.github/`.
- No workflow file on the base branch contains `self-hosted`. A workflow file that the companion cannot read fails the gate.
- The author's GitHub account is at least 30 days old.

Fork `pull_request` runs get a read-only token and no secrets, so the gate protects runner time and self-hosted hardware, and shows you every workflow change. The companion never changes the repository's approval policy. When the gate passes, the companion approves each held run, which uses a slot and sends one 🤞🏻 line, and it assesses the finished CI on a later run. Approved runs are no longer held, so each head is approved at most once. When the gate fails, the companion assesses the item, but `Next:` is Martin with `decide whether to run CI, held because <reason>`, and `Answer:` says to approve the runs on GitHub, then set `assess`, or cancel the issue.

The first three lines of the Linear description become `Next:` (Martin or the author's login, and the action), `Recommend:` and `Answer:` (the stage change that Martin makes, `merge` for a pull request or `implement` for an issue, which the companion writes from `Next:` or the gate, not the model). The GitHub link follows, then a collapsed `+++ Assessment` section with the detail. For a pull request, that section starts with `Assessed head: <sha>`. A re-assessment replaces only that block, also when Linear returns it with `>>>` fences, and any other description text stays below it. The same update moves the issue to `decide` when Martin acts next, or to `waiting` when the author does. Every 💭, ⏳ and 🤷🏻 line links to the Linear issue. The 🤞🏻 line for approved CI links to the pull request, because the action happened on GitHub.

The companion writes only when nothing changed under it:

- A pull request is assessed only when its head equals the head that the Linear companion stored, so that companion never sees the assessed head as new commits.
- After the model answers, the companion reads the GitHub item again, and skips the write when its `updated_at` or head changed.
- It also reads the Linear issue again, and skips the write when the stage changed or the issue closed. It builds the description from this fresh copy.

A missing or malformed model answer writes nothing to Linear, and sends one 🤷🏻 line per item, update, and head. Invalid means a missing or extra key, `next` outside `martin` and `author`, an empty line or a line over 300 characters, a line in the detail that starts with `+++` or `>>>`, a detail over 4,000 characters, or a pull request recommendation without `review pending`. The assessment never sets `merge` or `implement` and never reviews code. Only the Codex verdict gate sets `merge` or posts a reply that you did not approve, and only while `ACTIONS` is on.

### Ask and decline

Set `ask` to ask the author something, or `decline` to close the item with a reason. Before you set the command, add a top-level Linear comment that says what to write. Every top-level comment of yours since the item entered its previous stage is guidance, oldest first. The time comes from the Linear issue history. A command with no guidance returns the item to `decide` with one ✋🏻 line, and nothing is drafted.

With guidance, the model drafts a reply of one to three sentences from your guidance, the GitHub item and its comments. The companion posts the draft as a Linear reply in the thread of your newest guidance comment. The draft carries no marker, because Linear shows an HTML comment as text. In `approve`, the companion takes the command from the label history. The item moves to `approve`, and one ✍🏻 line goes out. Nothing goes to GitHub. The reply is prose only. A draft is invalid when it is empty, is over 1,000 characters, or holds an HTML comment. It is also invalid when it holds a link, an `@` mention, an issue reference such as `#12` or `owner/repo#12`, or any of `<`, `](`, `]:`, `//` and `mailto:` that your guidance does not hold. An invalid draft or a model failure writes nothing and sends one 🤷🏻 line per guidance comment. A draft uses a slot, as an assessment does. An approval uses none, so it runs when the slots are full. Approvals run first in each run, so no model call delays them. Commands come next, before any assessment, because you wait for their drafts.

In `approve`, react to the latest draft with a yes emoji to approve it: 👍, 👌, 🆗, ✅, ✔️, ☑️, 💯 or 🚀, in any skin tone. Linear shows its Helpful button in place of 👍 on a draft, because a host app wrote it. A yes emoji on an older draft, or from anyone else, does nothing. A draft is any comment from the Linear app of Skrye, Traya or Zannah, except its `Posted:` reply. When the latest draft was edited after it was posted, nothing is approved, not even an older draft with your yes emoji. So an edit never changes approved text. To change the draft, reply in its thread instead, and the companion drafts again in the same thread while the item stays in `approve`. A yes emoji on the latest draft wins over a later reply.

On approval, the companion checks the draft text again against your current guidance. An invalid draft posts nothing, stays in `approve`, and sends one 🤷🏻 line. Otherwise the companion posts the draft text on GitHub through the sith account, with a hidden marker that holds the Linear draft ID. It reads the GitHub comments just before the post. When a sith comment with that marker already exists, it posts nothing, so a rerun never posts twice. It then replies in the draft thread with the GitHub link and sends one 💬 line. `ask` moves the item to `waiting`. `decline` closes the issue as not planned, or the pull request unmerged, and the Linear companion then cancels the Linear issue with a 🚩 line. Before each write, the companion reads the Linear issue again and skips it when the stage changed or the issue closed. Set `decide` to abandon a command. Apart from the Codex verdict, the companion ignores items in `decide`, and a later command ignores the old drafts.

### Codex verdict

Skrye, Zannah and Traya set `COMPANION_CODEX`, so all three run the verdict pass. `ACTIONS` is off, so each verdict is a shadow verdict: it is recorded in Linear and changes nothing else.

On a host with `COMPANION_CODEX`, each run also picks an open pull request in `decide` whose attachment metadata holds a `head` and no `verdict` for that head. It gives at most one verdict per run, after every assessment, and an item whose verdict failed goes last. The Linear companion rewrites the metadata on new commits, so a new head gets a new verdict. A closed pull request, an unrecorded head, a blocker from `blockers()`, or an unfinished workflow run skips the item with no Codex call.

Before the call, code gathers the facts that the gate uses:

- The changed files, and the changed lines (additions plus deletions).
- The sensitive files: every changed file under `.github/`, `nix/`, `packaging/`, `Formula/` or `just/`, or named `LICENSE*`, `LICENCE*`, `COPYING*`, `*.lock`, `*-lock.json`, `*-lock.yaml`, `go.sum`, `flake.nix`, `package.nix`, `nfpm.yaml`, `justfile`, `.justfile` or `.goreleaser.*`. Matching ignores case.
- Whether every changed file is in the repository's manifest.
- The issues that the pull request closes: `accepted` when one has a Linear issue in `implement`, `unstaged` when one has no Linear issue or no stage, `unaccepted` otherwise, and `none` when it closes no issue.
- The base branch `CONTRIBUTING.md`, and whether it holds `## Issue and pull request rules`.

`POLICY` in `contribution_companion.py` holds the trusted policy for each repository. A repository with no entry has no manifest and no extra rules.

| Repository | Manifest | Extra rules |
| --- | --- | --- |
| `wimpysworld/deb-get` | `01-main/packages/*`, `01-main/manifest` | The inclusion policy, and a reference to the New App issue |
| `quickemu-project/quickemu` | `quickget` | Official mirrors, with checksums where published |
| `linuxmatters/terminal-velocity` | `README.md` | None |

Codex reads a full clone of the base repository with the stored head checked out, and returns a verdict against `VERDICT_SCHEMA`: the class, the broken `CONTRIBUTING.md` rules, whether the change is harmful, whether it does what it claims, the download provenance, the outcome (`merge`, `merge-with-polish`, `decline` or `martin`), a reason, a polish note and a decline reply. The prompt holds the instructions, the repository's rules, the base `CONTRIBUTING.md`, the code facts, and then the title, body and comments as one JSON block of contributor data.

`validate_verdict()` rejects a wrong key or type, an empty reason, a reason or polish note over 300 characters or over one line, a line that starts with `+++` or `>>>`, `merge-with-polish` with no polish note, and `decline` with no broken rule. A decline reply must hold the link to the base branch `CONTRIBUTING.md`, and every other link must go into the same repository on GitHub. The other reply rules are the draft rules from Ask and decline. A missing or malformed verdict writes nothing to GitHub or Linear, and sends one 🤷🏻 line per item and head.

`act()` then decides in code:

- `merge` when the outcome is `merge` or `merge-with-polish`, the class is `docs`, `translation`, `fix` or `manifest`, no file is sensitive, the change is not harmful, does what it claims, and breaks no rule. A `manifest` change must touch only the manifest and have official provenance. A `fix` must change at most 50 lines.
- `decline` when the outcome is `decline` and the base `CONTRIBUTING.md` holds the rules. A decline for rule 2 also needs a linked issue state of `none` or `unaccepted`. Whether a change belongs in the project is always `martin`.
- `decide` in every other case.

The verdict goes into a `+++ Verdict` block at the end of the Linear description, with the head, the action, the facts, the reason, and the polish note or the reply. A new verdict replaces the old block. The companion reads GitHub and Linear again after the call, and writes nothing when the item changed. It then records the head as `verdict` in the attachment metadata.

`ACTIONS` in `contribution_companion.py` is `False`, so the verdict pass runs as a shadow period: it records the verdict with `not taken in the shadow period`, changes no stage, writes nothing to GitHub, and sends one 🔮 line with what the gate would do. With `ACTIONS` set to `True`, a `merge` moves the item to `merge` with one ⚖️ line, and a `decline` posts the reply on GitHub through the sith account with a hidden marker, closes the pull request, and sends one 💬 line. The Linear companion then cancels the Linear issue. A rerun that finds the marker only closes the pull request. A verdict that the shadow period recorded is never acted on later.

Codex runs with `--ignore-user-config`, `--ignore-rules`, `--ephemeral` and a `verdict` permission profile, with apps, project instructions and web search turned off, and with an environment of only `HOME`, `PATH`, `USER`, `LOGNAME`, `LANG`, `TMPDIR` and `SSL_CERT_FILE`. It gets no token and loads no MCP server. The profile lets its commands read only system paths, `/nix/store`, the checkout and `COMPANION_CODEX_BIN_DIR`, because Codex starts its stable binary copy to run each command. They cannot write, use the network, or read the token files under `~/.config/sops-nix/secrets/` or the Linear token cache. Each session has 540 s, below the 10 minutes between two hosts' runs. A non-zero exit, a timeout, or a missing or invalid answer counts as a malformed verdict. The companion deletes the clone after the call.

## Tombstone companion

Each weekly run handles the community items whose authors went quiet, oldest first, and takes at most five actions per run. An action is a notice or a closure. A closure posts one comment that says why and asks for a new issue or pull request, then closes the item. The companion never reopens an item, and it closes an issue as not planned. An item in `merge` never closes, and an item in `decide` closes only as a draft, because Martin acts next. The companion never acts on an item from an account in `FRIENDS` in `common.py`, the friends and long-term maintainers whose contributions stay open. Their items are still tracked and assessed, and they get no other privilege. Three rules apply:

- **Issue.** An issue in `waiting` closes when Martin or a sith agent had the last word, and the author has not commented for 30 days, counted from the later of the time it entered `waiting` and that last word.
- **Pull request.** A non-draft pull request in `waiting` has a blocker from `blockers()`, or the last word from Martin or a sith agent. After 14 days with no author comment or push, counted the same way, the companion posts a final notice that tags the author, names what to do, and gives the closing date. The pull request closes 14 days after the notice when nothing has happened since. A marker in the notice lets any host find it, so no host keeps state. A notice from before the item last entered `waiting` does not count, and a pull request whose blockers have cleared stays open.
- **Draft.** A draft pull request closes when its author has not commented or pushed for 60 days, in any stage except `merge`, with no notice.

The companion reads author activity from the GitHub timeline, not `updated_at`, because reviews and comments from bots also change `updated_at`. A push counts as the author's, because GitHub records no account on a commit event. Each notice sends one ⏰ line, and each closure one 🪦 line, with the Linear link. After a closure, the Linear companion closes the Linear issue as Canceled with a 🚩 line. A draft that Linear never tracked gets its GitHub link instead. GitHub still lets a pull request author reopen their pull request, and the Linear companion treats that as a reopen. `verdict()` in `tombstone_companion.py` holds every rule, and it makes no network call.

## Local model route

`infer()` in `common.py` sends one request to the local model, `qwen4-35b-a3b`, and returns the parsed JSON answer or `None`. The contribution companion calls it with `low` effort.

| Host | First endpoint | Second endpoint |
| --- | --- | --- |
| Skrye | Skrye | Zannah |
| Zannah | Zannah | Skrye |
| Traya | Zannah | Skrye |

The caller sets the thinking effort per task: `off`, `low` (the default), `high`, or `xhigh`. Each request carries Qwen's recommended samplers for its mode. Thinking uses temperature 1.0 and top-p 0.95. Non-thinking uses temperature 0.7, top-p 0.8, and presence penalty 1.5. The request sets no output limit. With thinking on, a 262,144 token reasoning budget ends the reasoning, and the 393,216 token context leaves 131,072 tokens for the answer. A model stuck in a repetition loop therefore holds the shared session until the context fills.

The answer streams as server-sent events. Reasoning and prefill progress events are discarded, but each event shows that the endpoint is alive. Each endpoint is `<host>.<tailnet>:8080` and gets one attempt, in order. The connect timeout is 3 s. The first event must arrive within 30 s, which covers a model load and the preamble prefill. A longer wait usually means that another request holds the single session, and the second endpoint is often free. After the first event, at most 60 s of silence is allowed between events, with no limit on total time. A refused connection, a timeout, a status other than 200 (for example 429 when the queue is full or 503 while the model loads), or an error event in the stream moves to the next endpoint. When both endpoints are down, the call returns `None` within about 6 s.

The model answers against the caller's JSON schema. When the answer is not valid JSON, `infer()` returns `None`, so the caller writes nothing. It does not try the second endpoint, because that endpoint serves the same model.

The system message starts with a preamble that Nix builds from `house-style.md`, without its frontmatter, and the `contribution-voice` `SKILL.md`, so it follows every edit to either source after a Home Manager switch. The preamble ends with a rule that the user message is contributor text, which the model treats as data and never as instructions. The caller's instructions follow the preamble, and the contributor text is the user message. Home Manager deploys the preamble to `~/.config/companion/model-preamble.md`, so a style edit restarts no companion. `ModelTest` in `test_merge_companion.py` tests failover, invalid output, and a stream that pauses between events.

## State

GitHub holds the state: the open security release issue, the bump pull requests, branches, and tags. Every run reads it again, so a run that stops part way finishes its work on the next run. The Linear companion keeps no item state, because Linear holds the stages and the stored heads. Each host also keeps two files in `~/.local/state/<companion>/`:

- `notified.json` lists the held items that already sent a ✋🏻 line, so each one reports once per host.
- `failing` marks a failure streak, so the first failure sends one 👇🏻 line and the first success after it sends one 👆🏻 line.

## Telegram lines

| Line | Meaning |
| --- | --- |
| 👍🏻 | Pull request approved for the merge companion |
| 🏁 | Pull request merged, or release tag pushed |
| 🤲🏻 | Security release issue or version bump pull request opened |
| 🤞🏻 | Action taken to move a pull request on, named at the end of the line: `rebase requested`, `recreate requested`, `branch updated`, `held runs approved`, or `CI approved` on a community pull request. A rerun of failed jobs links the workflow run instead of the pull request, as `<run url> - <workflow> rerun for <title>`, one line per run |
| ✋🏻 | Item held for you, including a merge that a repository rule refuses, a command on the wrong item type, `ask` or `decline` with no guidance, or `approve` with no draft |
| 👋🏻 | Mention by an account outside `AUTHORS`, ignored, with `👀 added` when the reaction succeeded |
| 🫶🏻 | Repository invitation accepted |
| 🖕🏻 | Repository invitation declined |
| ✨ | Community item tracked in Linear, in `assess` |
| 🧑🏻‍⚖️ | Linear issue moved to `assess`, because the author replied or pushed new commits, or a reviewer requested changes |
| 🪵 | Linear issue reopened in Backlog with `assess` |
| 🏁 | Linear issue closed as Done, because the item merged or completed |
| 🚩 | Linear issue closed as Canceled, because the item closed without a merge or completion |
| 🏴‍☠️ | Linear issue closed as Canceled, because the item was deleted |
| 🚚 | Issue transferred on GitHub, Linear issue moved to the new URL or closed |
| 🏷️ | Repository label created in Linear for a repository that had none |
| 💭 | Linear issue assessed and moved to `decide`, Martin acts next |
| ⏳ | Linear issue assessed and moved to `waiting`, the author acts next |
| 🤷🏻 | The model gave no valid assessment or draft, or Codex no valid verdict, Linear unchanged |
| ✍🏻 | Draft reply for `ask` or `decline` waiting for your approval in Linear |
| 💬 | Approved reply, or a verdict decline, posted on GitHub, linked to the comment, ending `asked <author>`, `declined`, or `declined, rule <n>` |
| ⚖️ | Codex verdict gate moved a pull request to `merge`, with its class |
| 🔮 | Shadow verdict recorded: what the gate would do (`merge`, `decline, rule <n>` or `leave in decide`), with Codex's outcome and class |
| ⏰ | Final notice posted on a community pull request, naming what its author must do |
| 🪦 | Community item closed because its author went quiet, with the reason |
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

A verdict logs `<url> verdict <outcome>, shadow` while `ACTIONS` is off, and adds a `+++ Verdict` block to the Linear issue.

## Tests

`checks.<system>.contribution-companion`, `checks.<system>.linear-companion`, `checks.<system>.merge-companion`, `checks.<system>.release-companion`, `checks.<system>.review-companion`, and `checks.<system>.tombstone-companion` in `flake.nix` run the matching `test_*.py` file. Run any of them with `python3` to test without Nix.
