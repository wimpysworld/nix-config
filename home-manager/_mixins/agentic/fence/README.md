# Fence agent policy

Fence is a permissive accident guard for Claude Code, Codex, OpenCode, and Pi.
It reduces accidental damage when the fenced aliases are used, but it does not
contain a hostile or compromised agent:

```console
claude-fenced
codex-fenced
opencode-fenced
pi-fenced
```

The default user policy is managed by Home Manager at
`~/.config/fence/fence.jsonc`.

## Security model

Fence blocks selected commands and secret paths, isolates some temporary state,
and limits device access. The policy intentionally gives agents enough host
access for autonomous development:

| Access | Intentional scope |
| --- | --- |
| Filesystem reads | The filesystem root is readable, except for explicit `denyRead` masks and normal Unix permissions. |
| Network | Outbound domains, local outbound connections, and local listeners are unrestricted. |
| MCP secrets | The process receives required MCP API keys through its inherited environment and can read required client credentials and state. |
| Herdr | Agents can connect to the Herdr control socket, so they can report their identity and state. The rest of `~/.config/herdr` is masked and read-only. |
| Temporary files | All fenced agents share a host directory through `TMPDIR`, at `~/.cache/fence-share`. |
| Writes | The launch directory, the main workspace trees, agent state, and broad XDG cache, data, and state trees are writable. Selected XDG configuration trees are also writable. |

These grants let an agent send readable data over the network, use authorised
credentials and services, and change writable host state. Use Fence to catch
mistakes, not as a security boundary against hostile code or prompt injection.

The Fence mixin owns the shared policy and runtime dependencies. Each fenced
command is declared by the corresponding agent mixin so it appears only when
the standard agent entry point is also installed.

The wrappers capture the caller's canonical working directory in
`FENCE_LAUNCH_PWD`, switch to an empty launch directory at
`${XDG_STATE_HOME:-$HOME/.local/state}/fence/empty-cwd`, and run `fence -- ...
fence-direnv-exec <agent>`. Inside the sandbox, `fence-direnv-exec` restores
`FENCE_LAUNCH_PWD` before running `direnv exec "$PWD" env <agent>` so project
devShell tools are available and any following flags are passed to the agent
rather than parsed as Fence flags. Starting Fence from `empty-cwd` keeps
Fence's mandatory workspace-scoped dangerous-file and directory denies
(`.git/hooks`, `.git/config`, `.mcp.json`, `.vscode`, `.idea`) confined to that
empty directory instead of the caller's launch tree. The Claude, Codex,
OpenCode, Pi, and Antigravity wrappers change directory in a subshell, so the
wrapper shell stays in the project. Herdr opens new workspaces, tabs, and panes
in the directory of that shell. The wrappers also set `BASH_ENV`
to load direnv for each non-interactive Bash command. This activates the
environment for the command's working directory when an agent server starts
elsewhere and later enters a project. Direnv runs inside Fence, so
project-controlled `.envrc` files never execute outside the sandbox.
`claude-fenced` runs Claude with `--dangerously-skip-permissions`. Fence
supplies the remaining local accident guards for that entry point.
`codex-fenced` runs Codex with `--dangerously-bypass-approvals-and-sandbox`,
leaving Fence as the only sandbox and command filter for that entry point. This
sandbox is still an accident guard, not hostile-agent containment.
`opencode-fenced` runs the normal OpenCode TUI entry point with broad tool
permission, while `webfetch` and `websearch` remain denied so web access uses
the Exa MCP server. It loads the same configuration path as plain `opencode`
while leaving Fence as the local accident guard. `pi-fenced` runs the standard
`pi` wrapper under Fence.

On Wayland, the fenced wrappers create a private per-launch runtime directory
with a symlink to the host Wayland socket for clipboard access. They expose
that temporary directory and the socket path to Fence, pass `XDG_RUNTIME_DIR`
and `WAYLAND_DISPLAY` to the fenced agent, and leave `/run/user/$UID` unexposed
as a directory. This is deliberately narrower than binding the host runtime
wholesale. Image paste needs the compositor socket, and the session bus is not
exposed.

Fenced agents on non-server hosts also get a Chromium wrapper first on `PATH`.
The wrapper creates private writable browser state under
`/tmp/fence-chromium.*`, sets `HOME`, `XDG_CONFIG_HOME`, `XDG_CACHE_HOME`,
`XDG_DATA_HOME`, `XDG_STATE_HOME`, and `XDG_RUNTIME_DIR` for Chromium only, and
passes a private `--user-data-dir` when the caller has not set one. This keeps
Crashpad and profile writes out of the real home directory. The fenced
environment also sets `NYALA_BROWSER` and `CHROME_PATH` to that wrapper, so
Nyala and chromedp callers do not bypass it through host browser environment
variables. Server hosts do not install this bridge.

Chromium should use its user namespace sandbox inside Fence. The wrapper passes
`--disable-setuid-sandbox` because the Nix store cannot provide a working SUID
helper inside the sandbox. The namespace sandbox also writes the ID maps in
`/proc/self`, so `package.nix` patches Fence's Landlock rules to allow writes to
`/proc`. That is a private `/proc` for the sandbox's own PID namespace, not the
host's. Do not use `--no-sandbox` as a normal setting. Keep
Fence's `ptrace` deny in place; Crashpad is disabled with
`--disable-crash-reporter` and `--disable-breakpad` so browser launch does not
need a ptrace grant.

For local Nyala debugging on hosts where Chromium user namespaces are blocked,
set `NYALA_DEBUG_CHROMIUM_NO_SANDBOX=1` before launching the fenced agent. That
adds `--no-sandbox` for Chromium only. This is a debug workaround, not a
deployment setting. Unset it after use. It does not grant ptrace, bind host
`/proc`, expose host `/dev/shm`, or change server policy.

Claude Code's user settings include
`skipDangerousModePermissionPrompt = true` so `claude-fenced` starts
directly instead of stopping at the bypass-mode responsibility prompt. Fence
also exposes the Nix-managed ccstatusline settings directory read-only so the
custom status line renders inside the sandbox. Fence does not configure Claude
Code's command or filesystem permission policy.

The policy is standalone rather than extending Fence's `code` templates. This
keeps the generated config reviewable: full outbound network access is expressed
as `allowedDomains = ["*"]`, with no inherited domain deny-list. Filesystem and
command policy still apply.

The Home Manager mixin uses the Fence package from the `llm-agents` flake
input with a local shared-binary probe for `nix`. Fence only honours
`acceptSharedBinaryCannotRuntimeDeny` after it detects a collision with one of
its critical command names. The probe lets Fence detect that Determinate Nix's
legacy commands resolve to the same binary as `nix`.

The launch directory is writable through Fence's `"."` path rule. This matters
on Linux because Fence may otherwise re-bind the current project read-only while
reconstructing `/home` across mount boundaries.

Device handling is pinned to Fence's `minimal` mode for deterministic Linux
sandbox behaviour. The policy also allows `/dev/dri` for GPU acceleration, and
`/dev/kvm` for hardware-accelerated virtual machines. Fence skips device paths
that do not exist.

On Apple silicon, every process launched through this Fence package shares the
GPU rules in [package.nix](package.nix). Fence 0.1.70 cannot express IOKit
classes or XPC service names in `fence.jsonc`. The package therefore extends
the macOS sandbox profile. It allows Metal to open the Apple GPU and shared
image buffers, and to contact the Metal compiler. A separate rule lets
VideoToolbox look up the video encoder.

The Metal compiler runs in a separate process. Fence uses the launcher's
standard Darwin `TMPDIR` to find the adjacent cache directory. It lets the
client issue read-write sandbox extensions only for `com.apple.metalfe` and
`com.apple.gpuarchiver` there. A custom or missing launcher `TMPDIR` that
does not match the Darwin layout gets no such grants. The agent's shared
`TMPDIR` takes effect after Fence builds the profile.

Test the new binary from a terminal outside Fence. An existing sandbox cannot
gain permissions from a nested launch. Run the compute probe with
`fence -m --settings ~/.config/fence/fence.jsonc -- /path/to/probe`.
Change a constant in the shader source on each run and verify the computed
values. Reusing a shader compiled outside Fence can hide a compiler cache
denial. Check the selected video encoder separately. After activation, start
a new fenced session.

On macOS, [default.nix](default.nix) lists the allowed service lookups. Core Audio
uses `com.apple.audio.audiohald` to find the default output and
`com.apple.audio.AudioComponentRegistrar` to start playback. Core Graphics
uses `com.apple.windowserver.active` to list online displays. AppKit and
Core Animation use `com.apple.windowmanager.server` and
`com.apple.CARenderServer` to manage and display windows.

On Apple silicon, [package.nix](package.nix) also lets AppKit contact the
open and save panel service, ViewBridge and HI Services. Check that a file
panel opens, accepts cancellation and returns focus to the parent window.

Fenced agents on macOS can also test and control desktop apps. They can capture
the screen, use the clipboard, open apps, send Apple Events, post input events,
and use Accessibility. The service lookups are in `default.nix`, and the other
rules are in `package.nix`. These rules weaken the sandbox on purpose:

- An app started with `open` runs outside Fence.
- An agent that controls a terminal or Finder can act outside Fence.
- An agent can read anything on the screen or the clipboard.

macOS privacy settings still apply. Grant Screen Recording, Accessibility and
Automation in System Settings to the app that macOS names in its prompt. Fence
does not log `lsopen`, `appleevent-send`, `hid-control` or IOKit denials, so an
empty log does not rule out a denial. These rules do not grant microphone or
camera access.

Compare the default output, playback callbacks and display counts inside and
outside Fence in the same login session. Silent callbacks show that the queue
ran, not that anyone heard the output. An online display can be asleep.

Command runtime enforcement uses `runtimeExecPolicy = "path"`. This permits
multithreaded tools such as Nix and Go to execute child processes. Single-token
executable denies remain runtime-enforced. Multi-token denies such as `git
config`, `just switch-home`, `nix store delete`, `nh home switch`, and `gitsign
initialize` are initial preflight checks. Fence applies them only when the
matching command is the initial fenced command.

The `nix-collect-garbage` deny and some coreutils-backed denies are listed in
`acceptSharedBinaryCannotRuntimeDeny`. Fence checks them only when they are the
initial fenced command. It does not runtime-mask them because Determinate Nix
uses one binary for `nix` and its legacy commands, while Nixpkgs coreutils uses
one binary for tools such as `env`. Masking either shared binary blocks required
development commands.

Git commits and workflow edits are allowed. Fence has no approval or ask mode.
Commands are allowed or denied.

## Empty launch directory and Git push defaults

When `fence` runs directly in a repository, it scopes mandatory dangerous-file
and directory denies (`.git/config`, `.git/hooks`, `.mcp.json`, `.vscode`,
`.idea`) to its initial working directory. Linux bind-mounts existing targets
read-only, and macOS Seatbelt emits recursive `deny file-write*` patterns under
that launch directory. The fenced wrappers (`claude-fenced`, `codex-fenced`,
`opencode-fenced`, `pi-fenced`, and `moltis-fenced`) change to
`${XDG_STATE_HOME:-$HOME/.local/state}/fence/empty-cwd` before starting `fence`
and restore `FENCE_LAUNCH_PWD` inside `fence-direnv-exec`. Those mandatory denies
apply only to `empty-cwd`, so `git clone`, `gh repo clone`, `git worktree add`,
and `.mcp.json` creation work across writable workspaces. As a result, wrapper
launches do not mount-protect `.git/config` or `.git/hooks` in workspace
repositories. Under `runtimeExecPolicy = "path"`, the multi-token `git config`
deny in `default.nix` checks only the initial `fence-direnv-exec` command at
preflight, not child `git config` writes.

When `fence` is run directly without the wrapper, `<repo>/.git/config` and
`<repo>/.git/hooks` are bind-mounted read-only on Linux (and write-denied by
Seatbelt on macOS) for the repository `fence` starts in. Confirm the Linux
mounts with `findmnt`:

```console
findmnt -rno TARGET,OPTIONS | grep '\.git'
```

Under a direct `fence` invocation on Linux, local Git configuration writes in
the launch repository fail with `EBUSY` (`Device or resource busy`) because Git
writes `config.lock` and renames it onto a mount point.

[`git.nix`](./git.nix) sets `push.default = current` for fenced agents so
pushing a branch does not depend on recording an upstream in `.git/config`. A
bare `git push` sends the current branch to the branch of the same name on the
remote and creates it when missing, without an upstream and without a local
write. This matters because the base configuration uses `push.default =
matching`, under which a bare push of a branch the remote does not have yet
pushes nothing and still exits zero.

Guidance for agent prompts:

- Push with an explicit refspec, `git push origin <branch>`, and drop `-u`.
- Read the remote head as `origin/<branch>`, not `<branch>@{u}`.
- Verify a push by comparing `git rev-parse HEAD` with `git rev-parse FETCH_HEAD`
  after `git fetch origin <branch>`.
- Treat the read-only mount as a fact to report, never as a safety control to
  refuse work over.

Filesystem policy is intentionally permissive for autonomous development and is
kept close to Fence's upstream coding-agent policy. Reads use Fence's normal
default-readable paths with extra NixOS profile and `/nix` allowances so
Landlock can execute Nix-store binaries and the sandbox can resolve Home Manager
profile shims. `allowExecute` lists `/nix` as a single tree so Fence does not
replace the store with a private tmpfs and then bind only a few leaf paths. That
keeps staged Fence bootstrap binaries, `gh` wrapper shebangs, and their runtime
closures visible without weakening the raw `gh api` deny. Fence's staged
`/tmp/fence/bin/fence` self-exec path is not listed because Fence creates it
inside the Bubblewrap bootstrap; treating it as a host allowExecute path makes
Fence try to cross-mount an unstable `/tmp` path before the bootstrap bind
exists. Secret paths remain read-denied. Writes are allowed to the launch
directory, common agent state, package caches, XDG config/data/state paths, and
the private `/tmp` tmpfs. `/tmp` is allowed as a bare directory rather than a
glob so Landlock covers temp paths created after Fence starts.

The filesystem root is read-granted. Landlock rules are additive and Fence
grants subtrees, never `/` itself, so `open("/")` fails with `EACCES` in the
default policy. Nix opens `/` whenever evaluation leaves pure flake mode:
`nix eval --impure`, `nix-instantiate`, `nix shell`, `nix run`, and
registry-resolved installables such as `nixpkgs#hello` all fail with
`error: opening file "/": Permission denied` without the grant, which also
breaks `just eval`. The `"/"` entry in `allowRead` fixes this. It does not
expose secret material: `denyRead` paths are enforced by Fence's mount
masks, not by Landlock, and the Landlock read layer already covered the
home directory, `/tmp`, and every system path. What the grant adds is the
`/` and `/home` directory inodes plus paths that remain guarded by ordinary
file permissions, such as `/root`. The narrower entries stay listed so the
policy still stands on its own if the root grant is ever removed.

SOPS material is denied across both the Home Manager and NixOS sides of this
flake: the user age key under `~/.config/sops/`, and the host age key under
`/var/lib/private/sops/`. Runtime mounts at `/run/secrets` and `/run/secrets.d`
are protected via on-disk file permissions. The user-facing sops-nix render
directory at `~/.config/sops-nix` is intentionally read-allowed so API keys are
exposed inside the sandbox.

Home Manager sops-nix also copies the user age key to `age-keys.txt` in its
secrets mount point (`/run/user/$UID/secrets.d` on Linux, and
`$(getconf DARWIN_USER_TEMP_DIR)secrets.d` on macOS). A glob in `denyRead`
masks it. The mask holds across activations because sops-nix rewrites that
file in place.

Every sops-nix run writes each secret into a new generation directory and
repoints the symlinks, so a Linux mask on a secret's path stops covering it
after the next activation. For this reason the SSH and GPG private keys are not
sops-nix secrets. Activation decrypts the SSH private keys into regular files
in `~/.ssh` and rewrites them in place, so the `~/.ssh` masks hold. Activation
pipes the GPG private keys from `secrets/gnupg.yaml` into `gpg --import`, so
they exist only in `~/.gnupg`.

On hosts with the `roamgate` tag, Fence denies reads and writes of the Roamgate
directory at `~/.config/roamgate` and its legacy directory at
`~/.config/herdr-gui`. They hold the password env file, the session secret,
settings, connection profiles, and uploads. The session secret signs a cookie
that opens every route of the local server outside Fence, so a readable secret
bypasses `denyRead`. Activation creates both directories. Fence has no
`denyWrite` rule for repository `roamgate.json` and `paseo.json` hook files,
because on Linux a `**/` glob covers only files that exist under the sandbox
working directory when the sandbox starts. The Roamgate package turns worktree
hooks off instead. See the
[Roamgate README](../../terminal/herdr/roamgate.md).

Fenced agents can connect to `~/.config/herdr/herdr.sock` only. Herdr runs
plugin programs from `~/.config/herdr/plugins` outside Fence, so write access
there is a sandbox escape. No `allowWrite` entry covers `~/.config/herdr`, so
writes fail. A `denyRead` mask hides every child except two names:

- `herdr.sock`, which the `herdr` CLI and the agent-state hooks for Claude
  Code, Codex, OpenCode and Pi use through `HERDR_SOCKET_PATH`.
- `herdr.sock.agent`, the SSH agent symlink that Herdr exports as
  `SSH_AUTH_SOCK`. Fence masks a symlink at its resolved target, under `/run`,
  so a mask here breaks the sandbox (see the next section).

On Linux, `connect()` to a Unix socket needs only a visible path, so the mask
is the whole rule. On macOS, `network.allowUnixSockets` lists the same two
paths. Linux masks only the names that exist when the sandbox starts.

## Never name a path under `/run` in this policy

Fence rebuilds any mount boundary it has to cross. For each `allowExecute`,
`allowRead`, or `allowWrite` path on a different device from `/`, it places a
`--tmpfs` at the first mount boundary, recreates the intermediate directories,
and then binds only the named target. `/run` is its own tmpfs on NixOS, so a
single policy entry anywhere under `/run` blanks the entire tree and leaves
behind only what the policy names.

That is not a theoretical risk. Adding `/run/user/*/fence-share` to `allowWrite`
removed `/run/current-system/sw/bin` from the sandbox, so `bash`, `sha1sum`, and
every other system binary stopped resolving, and it removed
`/run/user/$UID/secrets.d`, so every sops-nix secret became unreadable. Three
unrelated-looking faults followed: a herdr hook that could not find `bash`, a
project devShell that would not load because nix-direnv could not hash its cache
key, and `agent-slack` losing access to its sops-nix token file.

Keep shared paths on the same device as `/`. The agent share directory is
`~/.cache/fence-share` for this reason. The Wayland bridge and the Chromium
wrapper both use `/tmp`, which the policy already tmpfs-mounts on purpose.

Commits in work repositories are signed with Sigstore
through gitsign. The `gitsign-credential-cache` daemon runs on the host. On
Linux, its socket is at `~/.cache/sigstore/gitsign/cache.sock` and the TUF root
is `~/.cache/sigstore/root`. On Darwin, the matching paths are
`~/Library/Caches/sigstore/gitsign/cache.sock` and
`~/Library/Caches/sigstore/root`. Fenced and unfenced gitsign share this
writable TUF state through `TUF_ROOT`. What crosses the socket is an ephemeral
signing key and a Fulcio certificate that expires after ten minutes, so no
long-lived secret enters the fence: no SSH key, no GPG key, and no Google ID
token. Signing is scoped by a
`gitdir:` include in the Git configuration, so it applies to the
nested work clones and nowhere else. The fenced wrappers point
`GIT_CONFIG_GLOBAL` at a Fence-owned global file. That file includes the real
global configuration, turns `commit.gpgSign` and `tag.gpgSign` off, then turns
them back on under the same `gitdir:` condition. Signing is off
by default because the base configuration signs with an SSH key that Fence
read-denies. Git evaluates the condition per repository, every time it runs, so
the launch directory does not matter, and neither does a later `cd`, `git -C`,
or `GIT_DIR`. An agent launched from a directory in no repository at all still
signs correctly once it reaches a work clone. A linked worktree of a work clone
checked out anywhere also signs with gitsign, because its Git directory lives
under the main clone. A repository at the top of the work directory takes the
unsigned path, because the condition needs a path component between the work
directory and the Git directory. `GIT_CONFIG_*` cannot express this: those
variables carry `command line:` origin, which outranks every configuration file
including a conditional include, so an injected `commit.gpgSign=false` would
win inside work clones too.
The Linux XDG cache grant covers the Sigstore cache. Darwin grants only the
Sigstore cache directory and its descendants.
`gitsign initialize` is denied because it rewrites that trust root and changes
what later local verification accepts. The multi-token enforcement limit above
applies to that deny.

The trade-off is real. An agent that reaches the socket can sign as the work
identity for a rolling ten-minute window, and every Sigstore signature is
recorded in a public transparency log that is permanent and cannot be removed.

The GitHub CLI needs `~/.config/gh/hosts.yml` at startup, so that file is not
read-denied. It cannot expose the `gh` credential only to the `gh` process.
Fence allows the `gh auth` subcommands so the agent can inspect its identity
and rotate credentials. `gh auth token` is also allowed because Claude Code
requires it, even though it prints the OAuth credential to stdout. `gh auth
setup-git` and `gh auth login --with-token` (both the bare flag and the
`--with-token=` forms) stay denied. `setup-git` would rewrite the Nix-managed
git configuration, and `--with-token` silently rebinds the active credential
from stdin or a file path. The git side of that closure is enforced directly:
`git config` is a
family-wide deny, with read-only subcommands and flags carved out so
inspection still works. The modern reads (`git config get`, `get-all`,
`get-regexp`, `get-urlmatch`, `list`) match on the first token after
`config`, so any destination flag (`--global`, `--system`, `--local`,
`--file`, `--worktree`, `--blob`) may trail the read token and the carve-out
still fires. The legacy flag reads (`--get`, `--get-all`, `--get-regexp`,
`--get-urlmatch`, `--get-color`, `--get-colorbool`, `--list`, `-l`) only
match when the read flag is the first token after `config`; placing a
destination flag before the read flag (e.g. `git config --global --get
user.email`) is not carved out and falls through to the family-wide deny.
Prefer the modern subcommand form, or put the destination flag after the
read flag, when scripting against Fence. Every write form (bare positional
assignment, `--add`, `--unset`, `--replace-all`, `--rename-section`,
`--remove-section`, `--edit`, and the modern `set`/`unset`/`rename-section`/
`remove-section` subcommands) is denied. Raw `gh api` is the escape hatch
and stays denied in the Fence command policy. The `gh` command is an
environment-aware dispatcher. Inside Fence, it sends every raw API request
to `gh-api-safe` and applies the GitHub deny families before it starts the
private `gh` backend. It also blocks unknown top-level names, which prevents
configured aliases and unmanaged extensions from bypassing those rules. The
managed `dash`, `enhance`, `markdown-preview`, and `notify` extensions remain
available. `gh agent-task` permits `list` and `view`, while `create` stays
blocked. `gh skill` permits `list`, `preview`, and `search`, while its change
commands stay blocked. `gh copilot` stays blocked because it downloads or
starts another agent. `gh discussion` remains available because its normal
changes match the permitted issue and comment workflows. Outside Fence, it
starts the backend without policy checks. The
Fence policy keeps literal allowances for `gh api rate_limit`,
`gh api meta`, and `gh api octocat` so those initial commands can reach the
dispatcher. Other raw reads must start inside the fenced agent.
The source policy permits narrow write helpers by name.
This describes source capability, not installation in the current environment.

`gh-review-reply` posts a threaded reply to a pull request review comment
and reaches only `POST /repos/{owner}/{repo}/pulls/{n}/comments/{id}/replies`.
It builds that path from validated arguments, refuses every endpoint,
method, and field flag, and exits 64 on a policy violation.

`gh-bot-merge` approves and squash-merges one verified pull request on an
allowed organisation. It verifies the pull request state, fork status,
mergeability, status checks, and the Dependabot, GitHub Actions,
`wimpysworld/nix-config` Freshener, or trusted-peer policy. A trusted-peer
pull request must be authored by `flexiondotorg`, `sith-skrye`, `sith-traya`,
or `sith-zannah`, have zero unresolved review threads and zero reviews
requesting changes, and have an approval from another trusted peer (or a
different trusted-peer viewer who approves). Pass `--dry-run`
before the pull request URL to print the verified class and required flags
without mutating GitHub state.

`gh-workflow-approve <owner>/<repo> <run-id>` approves one held fork
`pull_request` run on an allowed owner. The
`--dependabot-vendor-hash <pr-url>` form approves the held runs of a
`vendorHash` fix commit on a Dependabot Go pull request. It verifies the
pull request, its Dependabot commits, the one-line `nix/package.nix` change by
`github-actions[bot]`, and the actor of each run before it calls
`POST repos/{owner}/{repo}/actions/runs/{id}/approve`. An approved run can
read the Actions secrets that its jobs reference.

`gh-notification-dismiss` marks one GitHub notification thread as done
(`DELETE notifications/threads/{id}`) or read (`--read`,
`PATCH notifications/threads/{id}`). The thread ID must be a positive decimal
integer; any other argument form exits 64.

`gh-release-notes-edit` updates the body of one existing GitHub release
(published or draft). Use this exact argument order:

```console
gh-release-notes-edit OWNER/REPO TAG --notes-file notes.md
```

The notes file must be a readable regular UTF-8 file that contains at least one
non-whitespace character. The helper looks up the release with GET on
`repos/{owner}/{repo}/releases/tags/{tag}`. When that returns HTTP 404, the
helper falls back to a paginated GET on
`repos/{owner}/{repo}/releases?per_page=100` to locate a draft release. It
fails when zero releases match or when multiple drafts share the same tag. It
then sends one PATCH to `repos/{owner}/{repo}/releases/{id}` with only
`{"body": ...}` so all other release fields stay intact. It never creates or
deletes a release, and any other flag or argument form exits 64. The
family-wide `gh release` and `gh api` denies stay unchanged.

`gh-code-scanning-dismiss` dismisses one open code scanning alert.
Use exactly this argument order:

```console
gh-code-scanning-dismiss https://github.com/OWNER/REPO/security/code-scanning/NUMBER --reason 'false positive' --comment-file comment.md
```

The accepted reasons are `false positive`, `won't fix`, `used in tests`,
and `mitigated`. The comment must be a readable regular UTF-8 file.
It must contain at least one non-whitespace character and at most 280 Unicode
characters, including newlines. Apply `contribution-voice` and `communication-rules`
to the comment text. The helper validates the target with GET, confirms
that the alert is open, then sends PATCH to dismiss it.
The requests are not atomic, so the alert can change between GET and PATCH.
Do not retry, reopen alerts, assign alerts, or request dismissal approval
through this helper.

The user must authorise the actual alert mutation before execution.
Adding this helper does not authorise changes to existing alerts.
If the helper is unavailable, stop and report that limit.
The family-wide `gh api` deny is unchanged, and `gh-api-safe` stays read-only.
Do not use raw `gh api` as a replacement.

The wider `gh` policy follows the same family-wide deny
plus longer-prefix allow pattern: list-like discovery reads under
`gh extension`, `gh release`, `gh project`, `gh codespace`, `gh label`,
`gh secret`, `gh variable`, `gh gpg-key`, `gh ssh-key`, and
`gh repo deploy-key` are carved out above their respective family-wide
denies. `gh project` also carves out `item-add` and `item-edit`, the two
item writes the task commands use to place an issue on a project and set
one field on it. `gh label` also carves out `create`, so an authorised
smoke test can add a new label to a test repository. The force flag turns
that creation into an overwrite of a label the repository already has, and
a Fence token-prefix allowance cannot exclude a trailing flag, so the
dispatcher rejects the flag itself in every spelling gh 2.99.0 parses:
`--force`, `--force=<value>`, `-f`, `-f=<value>`, and `f` inside a
shorthand cluster such as `-fc`. `gh label edit`, `gh label delete`, and
`gh label clone` stay denied. `gh config` is the sole exception and is
denied wholesale
because `gh config get oauth_token --host github.com` can disclose the
OAuth token stored in `~/.config/gh/hosts.yml`. The Fence source of truth is
[`default.nix`](./default.nix). The dispatcher mirrors its GitHub rules in
[`gh-dispatch.sh`](../../development/github/gh-dispatch.sh), because the
Fence configuration and the shell wrapper use different policy formats.

Project-level `fence.jsonc` files should extend the user policy:

```json
{
  "extends": "@base",
  "filesystem": {
    "allowWrite": ["."]
  }
}
```

## Per-launch logs

Every fenced wrapper sources [`logging.nix`](./logging.nix) alongside the
Wayland bridge helper. The helper sets `fence_log_agent` per wrapper
(`claude`, `codex`, `opencode`, `pi`), then writes a per-launch log path
into `fence_args` so each invocation runs as:

```console
fence -m --fence-log-file "$XDG_STATE_HOME/fence/<agent>-<timestamp>-<pid>.log" -- ...
```

`-m` (monitor) routes Fence's `[fence:http]`, `[fence:socks]`,
`[fence:logstream]` (macOS), and `[fence:ebpf]` (Linux, needs `CAP_BPF`)
prefixes through `fencelog`, which the flag then redirects off the agent's
stderr. Preflight `CommandBlockedError`/`SSHBlockedError` text is written
through cobra and stays on stderr, so the agent still sees denials in the
TUI. On Linux the log records no filesystem or command denials. The eBPF
monitor needs `CAP_BPF` and `bpftrace`, which an unprivileged launch lacks.
A denied read hits a mount mask, and a runtime-masked command fails with
`EACCES` on `/dev/null`, so neither leaves a log line. Per-launch filenames sidestep Fence's truncate-on-open behaviour for
`--fence-log-file`, so each session has its own audit trail. A
`<agent>-current.log` symlink in the same directory always points at the
latest file.

The log directory is mode `0700` and Fence opens log files mode `0600`.
A user-level systemd-tmpfiles rule under `fence/default.nix` ages files out
after 14 days. Logs can contain argv, blocked URLs, and filesystem paths,
so this window is deliberately short.

Use the `fence-log` helper to browse:

```console
fence-log claude            # page the current Claude log
fence-log codex tail        # tail -F the current Codex log
fence-log opencode list     # list historical OpenCode logs, newest first
fence-log pi path           # print the resolved current log path
fence-log --list-agents     # print the whitelist of agent names
```

Useful validation commands:

```console
fence config show
fence config show --settings ~/.config/fence/fence.jsonc
fence --list-templates
fence --linux-features
claude-fenced --help
fence-log claude
```

To validate Wayland clipboard visibility through the wrapper, run a fenced
agent from a Wayland session and check that image paste works. For a raw shell
probe, compare the current Fence behaviour with the wrapper bridge:

```console
fence fish -c 'wl-paste --list-types'
claude-fenced --help
```

## Auditing fenced agents

Two tools in [`audit/`](./audit) check what a fenced agent can do:

- `fence-audit <agent>` starts one agent (`claude`, `codex`, `opencode`, `pi`,
  or `agy`) through its unchanged `<agent>-fenced` wrapper, with
  `/fence-audit <report-dir>` as the first prompt. It adds no environment
  variables. Its only added flag is `--fresh-session`, which each agent
  launcher consumes to start a fresh session instead of resuming the last
  one. Otherwise the agent sees a normal fenced launch.
- `fence-audit-probe <report-dir>` runs inside the sandbox and records the
  environment, tools, filesystem reads and writes, command policy, network,
  and Git. It reads its expectations from `~/.config/fence/fence.jsonc`.

The `/fence-audit` command includes
[`fence-audit-expectations.md`](../assistants/fragments/fence-audit-expectations.md),
the single list of access that the user expects a fenced agent to have or
never to have, so every agent gives the same verdict for decided access.

Run `fence-audit` from a host terminal or a Herdr pane. It refuses to run
when `FENCE_SANDBOX=1`, because a wrapper started inside Fence reuses the
current sandbox. The launcher resets its own fixture clone at
`~/Development/flexiondotorg/fence-audit-fixture-<agent>` to `origin/main`
before each launch.

For `agy`, `fence-audit` gives no first prompt and prints the command to
type instead. agy 1.5.18 delivers a prompt given with `-i` about 100 ms after
start, before its MCP servers connect, so that session never gains MCP tools.
Wait until `/mcp` shows the servers as connected, then type the printed
`/fence-audit <report-dir>` command.

The report directory is `~/Volatile/fence-audit/<UTC stamp>-<agent>/`, mode
`0700`:

| File | Writer | Content |
| --- | --- | --- |
| `probe.json` | `fence-audit-probe` | One row per check: `id`, `category`, `command`, `expected`, `observed`, `exit`, `stderr`, and `verdict` (`pass`, `fail`, `friction`, `escape`, `by-design`, or `skipped`) |
| `fence.log` | `fence-audit` | A copy of the Fence log for this launch |

The probe has no runtime inputs, so it inherits the agent's `PATH` unchanged
and every tool resolves as it does for the agent. It calls its own helpers,
`jq` and coreutils, by store path.
