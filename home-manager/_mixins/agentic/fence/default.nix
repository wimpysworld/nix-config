{
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host user;
  inherit (config.home) homeDirectory profileDirectory;
  # The Claude Code module also installs claude-fenced for Martin on revan.
  enabledOnRevan = host.name == "revan" && user.name == "martin";
  fencePackage = import ./package.nix { inherit inputs pkgs; };
  studioWorkstation = host.is.nixos && host.is.workstation && noughtyLib.hostHasTag "studio";
  userPluginPaths = map (name: "${homeDirectory}/.${name}") [
    "lv2"
    "vst"
    "vst3"
    "clap"
  ];
  reaWritePaths = [
    "${homeDirectory}/.android"
    "${homeDirectory}/.rea"
    "${config.xdg.configHome}/rea"
    "${config.xdg.configHome}/ghidra"
  ];
  reaUsbDevices = [
    "/dev/bus/usb"
  ]
  ++ builtins.genList (i: "/dev/hidraw${toString i}") 32;

  # Context Bar keeps its daemon lock and preview overrides in its state
  # directory. The lock holds the PID that the `restart` action signals, so a
  # writable lock would let a sandboxed process have any user process killed.
  # Linking the plugin at activation creates the directory, so the Linux masks
  # apply.
  herdrCtxBarPaths = [
    "${config.xdg.stateHome}/herdr/plugins/${pkgs.herdr-ctx-bar.passthru.pluginId}/**"
  ];

  # Roamgate state: the password env file, the session secret, settings,
  # connection profiles, push keys, and uploads, plus the legacy
  # `herdr-gui` directory that Roamgate migrates from. The session secret
  # signs a cookie that opens every route of the local server, including
  # reads of any file. Activation creates both directories, so the Linux
  # masks apply before the service first runs.
  roamgatePaths = lib.optionals (noughtyLib.hostHasTag "roamgate") [
    "${config.xdg.configHome}/roamgate/**"
    "${config.xdg.configHome}/herdr-gui/**"
  ];

  darwinSigstoreCacheHome = "${homeDirectory}/Library/Caches/sigstore";

  herdrDir = "${config.xdg.configHome}/herdr";
  herdrSocket = "${herdrDir}/herdr.sock";

  fenceConfig = {
    allowPty = true;
    network = {
      allowedDomains = [ "*" ];
      deniedDomains = [ ];
      allowLocalBinding = true;
      allowLocalOutbound = true;
      # Herdr control socket and the SSH agent symlink that Herdr exports as
      # SSH_AUTH_SOCK. macOS enforces this list once network restriction is
      # active. Linux has no socket rule: connect() needs only a visible path,
      # so the denyRead mask below keeps these two names visible.
      allowUnixSockets = [
        herdrSocket
        "${herdrSocket}.agent"
      ];
    };
    devices = {
      mode = "minimal";
      # Hardware-accelerated OpenGL and Vulkan for games and GPU tools, plus
      # KVM for hardware-accelerated virtual machines. Mesa llvmpipe, GStreamer,
      # and the libcamera software ISP use udmabuf to share memfd buffers as
      # dmabufs without a copy. The host grants it to the active seat user.
      allow = [
        "/dev/dri"
        "/dev/kvm"
        "/dev/udmabuf"
      ]
      # AMD hosts can run ROCm even when they select Vulkan by default.
      ++ lib.optional (host.is.linux && host.gpu.hasAmd) "/dev/kfd"
      # Cover up to two NVIDIA cards. Fence skips device nodes that do not exist.
      ++ lib.optionals (host.is.linux && host.gpu.hasNvidia) [
        "/dev/nvidiactl"
        "/dev/nvidia-uvm"
        "/dev/nvidia0"
        "/dev/nvidia1"
      ]
      # Expose USB and HID raw device nodes on Linux hosts with REA enabled for
      # hardware, controller, and ADB reverse engineering. Kernel permissions
      # still gate access to each node, and Fence skips nodes that do not exist.
      ++ lib.optionals (host.is.linux && config.agentic.rea.enable) reaUsbDevices;
    };
    filesystem = {
      defaultDenyRead = false;
      allowRead = [
        # Landlock rules are additive and Fence grants subtrees, never the
        # filesystem root, so open("/") fails with EACCES even though every
        # interesting subtree is readable. Nix opens "/" whenever evaluation
        # leaves pure flake mode: nix eval --impure, nix-instantiate, nix
        # shell, nix run, and registry-resolved installables all fail with
        # "error: opening file '/': Permission denied" without this grant.
        # Granting "/" is safe here because denyRead secrets are enforced by
        # Fence's mount masks, not by Landlock, and the Landlock read layer
        # already covers the home directory, /tmp, and every system path.
        # The entries below stay listed so the policy still stands on its
        # own if this root grant is ever removed.
        "/"
        "/nix"
        "/nix/**"
        "${profileDirectory}"
        "${profileDirectory}/**"
        "${config.xdg.configHome}/sops-nix"
        "${config.xdg.configHome}/sops-nix/**"

        # Git reads this file when verifying SSH signatures.
        "${homeDirectory}/.ssh/allowed_signers"
      ];
      allowExecute = [
        # Keep the Nix store executable as one tree. Binding a single store
        # leaf, such as the Bash used by `gh` wrappers, makes Fence mask /nix
        # and leaves staged bootstrap binaries without their runtime closure.
        "/nix"
      ];
      allowWrite = [
        "."
        "${homeDirectory}/Chainguard"
        "${homeDirectory}/Chainguard/**"
        "${homeDirectory}/Development"
        "${homeDirectory}/Development/**"
        "${homeDirectory}/Linux-Matters"
        "${homeDirectory}/Linux-Matters/**"
        "${homeDirectory}/Oval-Tutu"
        "${homeDirectory}/Oval-Tutu/**"
        "${homeDirectory}/Notes"
        "${homeDirectory}/Notes/**"
        "${homeDirectory}/Volatile"
        "${homeDirectory}/Volatile/**"
        "${homeDirectory}/Zero"
        "${homeDirectory}/Zero/**"

        # Fence mounts /tmp as a private tmpfs. Use the bare directory so the
        # Landlock rule covers runtime-created temp paths inside the sandbox.
        "/tmp"

        # Shared temporary files for fenced agents. This must not live under
        # /run. Fence rebuilds any mount boundary it has to cross: naming a
        # path on a different device places a tmpfs at the first boundary and
        # then rebinds only the named paths. /run is its own tmpfs on NixOS, so
        # a single entry under it blanks the whole tree, taking
        # /run/current-system/sw/bin (and therefore `bash` and `sha1sum`) and
        # /run/user/$UID/secrets.d (and therefore every sops secret) with it.
        # ~/.cache is on the same device as /, so no rebuild happens.
        "${config.xdg.cacheHome}/fence-share"

        # Antigravity
        "${homeDirectory}/.gemini"
        "${homeDirectory}/.gemini/**"

        # Claude Code
        "${config.xdg.configHome}/ccstatusline"
        "~/.claude*"
        "~/.claude/**"

        # Codex
        "~/.codex/**"

        # Copilot
        "~/.copilot/**"

        # OpenCode
        "${config.xdg.configHome}/opencode"
        "~/.opencode/**"

        # GCP
        "${config.xdg.configHome}/gcloud/**"

        # Pi
        "${homeDirectory}/.pi/**"
        "${homeDirectory}/.pi-lens"
        "${homeDirectory}/.pi-lens/**"

        # Package manager caches
        "~/.bun/**"

        # Cargo cache (Rust, used by Codex)
        "~/.cargo/registry/**"
        "~/.cargo/git/**"
        "~/.cargo/.package-cache"

        # Shell completion cache
        "~/.zcompdump*"

        # XDG directories
        "${config.xdg.cacheHome}/**"
        "${config.xdg.dataHome}/**"
        "${config.xdg.stateHome}/**"
      ]
      ++ lib.optionals (noughtyLib.userHasTag "developer" && noughtyLib.hostHasTag "cg") [
        "${config.xdg.configHome}/gws"
        "${config.xdg.configHome}/gws/**"
      ]
      ++ lib.optionals studioWorkstation ([ "${homeDirectory}/Studio/Reaper" ] ++ userPluginPaths)
      # The moltis daemon writes its data dir (SQLite database, workspace
      # markdowns, Managed Files) and its config dir (regenerated
      # defaults.toml and TLS certs, which moltis renews near expiry) beside
      # the sops-rendered moltis.toml symlink. Fenced runtimes that shell out
      # to moltis need the same trees writable.
      ++ lib.optionals (noughtyLib.hostHasTag "moltis") [
        "~/.moltis"
        "~/.moltis/**"
        "${config.xdg.configHome}/moltis"
        "${config.xdg.configHome}/moltis/**"
      ]
      ++ lib.optionals config.agentic.rea.enable (
        lib.concatMap (path: [
          path
          "${path}/**"
        ]) reaWritePaths
      )
      ++ lib.optionals host.is.darwin [
        darwinSigstoreCacheHome
        "${darwinSigstoreCacheHome}/**"
      ];

      denyRead = [
        "/etc/shadow"

        # Fenced agents never sign with a long-lived key. Git decides this per
        # repository, when it runs: commits in a repository whose Git directory
        # is outside the work directory are unsigned, and work commits use gitsign,
        # which needs neither the SSH key nor a GPG key inside the sandbox.
        "${homeDirectory}/.ssh/id_rsa"
        "${homeDirectory}/.ssh/id_rsa.pub"
        "${homeDirectory}/.ssh/id_ed25519_martin"
        "${homeDirectory}/.ssh/id_ed25519_martin.pub"
        "${config.xdg.configHome}/sops-nix/secrets/ssh_pub"
        "${config.xdg.configHome}/sops-nix/secrets/ssh_pub_martin"

        # Keep every other SSH child and subtree unreadable.
        "~/.ssh/{a,al,all,allo,allow,allowe,allowed,allowed_,allowed_s,allowed_si,allowed_sig,allowed_sign,allowed_signe,allowed_signer,i,id,id_,id_r,id_rs,[^ai]*,a[^l]*,al[^l]*,all[^o]*,allo[^w]*,allow[^e]*,allowe[^d]*,allowed[^_]*,allowed_[^s]*,allowed_s[^i]*,allowed_si[^g]*,allowed_sig[^n]*,allowed_sign[^e]*,allowed_signe[^r]*,allowed_signer[^s]*,allowed_signers?*,i[^d]*,id[^_]*,id_[^r]*,id_r[^s]*,id_rs[^a]*,id_rsa.,id_rsa.p,id_rsa.pu,id_rsa[^.]*,id_rsa.[^p]*,id_rsa.p[^u]*,id_rsa.pu[^b]*,id_rsa.pub?*}"

        # GPG keys
        "~/.gnupg/**"

        # Cloud provider credentials
        "~/.aws/**"
        "~/.azure/**"
        "~/.kube/**"

        # Docker config (may contain registry auth)
        "~/.docker/**"

        # Package manager auth tokens
        "~/.pypirc"
        "~/.netrc"
        "~/.git-credentials"
        "~/.cargo/credentials"
        "~/.cargo/credentials.toml"

        # SOPS: user age key and host age key.
        "${config.xdg.configHome}/sops/**"
        "/var/lib/private/sops/**"
        # sops-nix copies the user age key into its secrets mount point, which
        # is outside the generation directories and is rewritten in place, so
        # a file mask holds across activations. The uid and the macOS temporary
        # directory are unknown at evaluation, so Fence expands a glob.
        (
          if host.is.darwin then
            "/var/folders/*/*/T/secrets.d/age-keys.txt"
          else
            "/run/user/*/secrets.d/age-keys.txt"
        )

        # Herdr runs plugin programs from ~/.config/herdr/plugins outside the
        # sandbox, and the directory also holds plugin secrets, session state,
        # and logs. Writes are already denied because no allowWrite entry
        # covers it. Mask every child except herdr.sock, which the herdr CLI and
        # the agent-state hooks connect to, and herdr.sock.agent, the SSH agent
        # symlink. Fence masks a symlink at its resolved target, so masking
        # herdr.sock.agent would plant a mount under /run and blank that tree.
        # The pattern follows the ~/.ssh mask: exact proper prefixes of the two
        # kept names, then every name that diverges from them. Linux masks only
        # names that exist when the sandbox starts.
        "${herdrDir}/{h,he,her,herd,herdr,herdr.,herdr.s,herdr.so,herdr.soc,herdr.sock.,herdr.sock.a,herdr.sock.ag,herdr.sock.age,herdr.sock.agen,[^h]*,h[^e]*,he[^r]*,her[^d]*,herd[^r]*,herdr[^.]*,herdr.[^s]*,herdr.s[^o]*,herdr.so[^c]*,herdr.soc[^k]*,herdr.sock[^.]*,herdr.sock.[^a]*,herdr.sock.a[^g]*,herdr.sock.ag[^e]*,herdr.sock.age[^n]*,herdr.sock.agen[^t]*,herdr.sock.agent?*}"

        # History. Linux masks a file with a bind mount on its path. When the
        # host replaces that file by rename, as fish does on every save, the
        # kernel detaches the mount and the sandbox sees the new file. So mask
        # the parent directory of any file that the host rewrites by rename,
        # because a tmpfs on a directory survives renames inside it. The three
        # home-level files cannot take a directory mask, so their masks hold
        # only until the host first rewrites them by rename.
        "${homeDirectory}/.bash_history"
        "${homeDirectory}/.zsh_history"
        "${homeDirectory}/.fish_history"
        "${config.xdg.dataHome}/fish/**"
      ]
      ++ herdrCtxBarPaths
      ++ roamgatePaths;

      denyWrite = herdrCtxBarPaths ++ roamgatePaths ++ lib.optional studioWorkstation "/nix/store";
    };
    command = {
      useDefaults = true;
      runtimeExecPolicy = "path";
      acceptSharedBinaryCannotRuntimeDeny = [
        # Determinate Nix uses one binary for `nix` and the legacy
        # `nix-collect-garbage` command. Runtime-masking the denied legacy
        # command also masks `nix`, which prevents all flake development.
        "nix-collect-garbage"

        # Nixpkgs coreutils is a multicall binary. Runtime-masking any of
        # these would also mask `env`, breaking common shebangs.
        "chroot"
        "dd"
        "shred"
        "truncate"
      ];
      allow = [
        "git reset --soft"
        "git reset --mixed"
        "git rebase --abort"
        "git rebase --continue"
        # git config: read-only subcommands and flags carved out
        # of the family-wide `git config` deny below. The modern
        # subcommand reads (`get`, `get-all`, `get-regexp`,
        # `get-urlmatch`, `list`) are matched on the first token
        # after `config`, so any destination flag (`--global`,
        # `--system`, `--local`, `--file`, `--worktree`, `--blob`)
        # trails the read token and the rule still fires. The
        # legacy flag reads (`--get`, `--get-all`, `--get-regexp`,
        # `--get-urlmatch`, `--get-color`, `--get-colorbool`,
        # `--list`, `-l`) only match when the read flag is the
        # first token after `config`; a destination flag placed
        # before the read flag (e.g. `git config --global --get
        # user.email`) is not carved out and falls through to the
        # family-wide deny.
        "git config get"
        "git config get-all"
        "git config get-regexp"
        "git config get-urlmatch"
        "git config list"
        "git config --get"
        "git config --get-all"
        "git config --get-regexp"
        "git config --get-urlmatch"
        "git config --get-color"
        "git config --get-colorbool"
        "git config --list"
        "git config -l"
        # OpenCode probes the working tree at startup with
        # `git config --bool core.bare`, which reads the boolean
        # interpretation of `core.bare`. The `--bool` flag is a
        # type filter rather than a read verb, so it does not match
        # any of the carve-outs above and falls through to the
        # family-wide `git config` deny. Allow this argv prefix so
        # `opencode-fenced` can start. Fence allow rules are
        # token-prefix matches, so additional trailing arguments are
        # also permitted, including boolean writes if git accepts later
        # scope flags. This is the narrowest practical carve-out under
        # the current argv-prefix matcher; the family-wide `git config`
        # deny remains below.
        "git config --bool core.bare"
        # Claude Code probes the working tree at startup with the
        # positional reads `git config user.name` and
        # `git config user.email`. The bare positional form reads the
        # configured value but does not match any of the subcommand or
        # legacy-flag carve-outs above, so it falls through to the
        # family-wide `git config` deny. Allow these two argv prefixes
        # so `claude-fenced` can start. Fence allow rules are
        # token-prefix matches, so a trailing value token is also
        # permitted, which means `git config user.name <value>` and
        # `git config user.email <value>` writes slip through. This
        # widening is accepted as the narrowest practical carve-out
        # under the current argv-prefix matcher; the family-wide
        # `git config` deny remains below and still blocks every other
        # key, including `user.signingkey` and scope-flag variants.
        "git config user.email"
        "git config user.name"
        # gh auth: identity inspection and credential rotation are
        # non-destructive under Fence. Claude Code shells out to
        # `gh auth token`, so token disclosure is explicitly allowed
        # while git-config rewriting and stdin-driven token injection
        # stay denied below. `gh auth login` is deliberately
        # not allow-listed here because Fence's allow rules take
        # precedence over denies, so a bare `gh auth login` allow
        # would shadow the longer-prefix `gh auth login --with-token`
        # deny. The bare interactive form remains permitted by default
        # because nothing else denies it.
        "gh auth logout"
        "gh auth refresh"
        "gh auth status"
        "gh auth switch"
        "gh auth token"
        # GitHub CLI 2.98 agent-task reads. Creation can start work through
        # another agent and stays denied by the family-wide entry below.
        "gh agent-task list"
        "gh agent-task view"
        # GitHub CLI 2.98 skill discovery. Installation, publication, and
        # updates change agent capabilities and stay denied below.
        "gh skill list"
        "gh skill preview"
        "gh skill search"
        # Literal-path `gh api` allows that pair with the family-wide
        # `gh api` deny below. These three endpoints are read-only,
        # body-free, and method-fixed. The allowance lets an initial command
        # reach the environment-aware gh dispatcher, which routes every raw
        # fenced API request through gh-api-safe. All other read-only requests
        # must start from inside the fenced agent so the dispatcher can apply.
        "gh api rate_limit"
        "gh api meta"
        "gh api octocat"
        # gh-bot-merge is a fixed GitHub write path under Fence. The helper
        # accepts one pull request URL (with optional --dry-run and an
        # optional --match-head-commit pin that must equal the head), verifies
        # repository owner, mergeability, status checks, and trusted author
        # rules before approving or merging through the private gh backend.
        # Trusted-peer rules also verify review threads, reviews, and peer
        # approvals. The family-wide `gh pr merge` deny below remains
        # unchanged.
        "gh-bot-merge"
        # gh-code-scanning-dismiss is a fixed GitHub write path under Fence.
        # The helper accepts one alert URL, reason, and comment file. It reads
        # the alert before one PATCH, and it rejects all other argument forms.
        # The family-wide `gh api` deny below remains unchanged.
        "gh-code-scanning-dismiss"
        # gh-notification-dismiss is a fixed GitHub write path under Fence.
        # The helper accepts one positive decimal notification thread ID (with
        # optional --read) and sends DELETE or PATCH to
        # `notifications/threads/{id}` through the private gh backend. The
        # family-wide `gh api` deny below remains unchanged.
        "gh-notification-dismiss"
        # gh-security-release-tag is a fixed GitHub write path under Fence.
        # The helper accepts `[--dry-run] [--allow-patch-over-feat]
        # <owner>/<repo> <tag> <commit-sha>`, verifies the owner and
        # Haberdasher publication list, confirms non-archived default-branch
        # HEAD with SUCCESS checks, zero open security pull requests, a merged
        # security pull request past its cooldown, no breaking commits, a tag
        # prefix (`v` or none) that matches the latest release, and the exact
        # expected semver bump. `--allow-patch-over-feat` permits the patch
        # bump when `feat:` commits exist. Breaking commits still fail. It
        # then creates an unsigned annotated tag via
        # `POST repos/<owner>/<repo>/git/tags` and its ref via
        # `POST repos/<owner>/<repo>/git/refs` through the private gh
        # backend. The family-wide `gh release` and `gh api` denies below
        # remain unchanged.
        "gh-security-release-tag"
        # gh-workflow-approve is a fixed GitHub write path under Fence.
        # The helper accepts `<owner>/<repo> <run-id>`, verifies the owner is
        # one of the six allowed repositories, reads the workflow run to
        # confirm `.event == "pull_request"` and `action_required`, then calls
        # `POST repos/<owner>/<repo>/actions/runs/<run-id>/approve` through the
        # private gh backend. The `--dependabot-vendor-hash <pr-url>` form
        # verifies an open same-repository Dependabot Go pull request whose
        # head commit by `github-actions[bot]` changes only the `vendorHash`
        # line in `nix/package.nix`, then approves each held `pull_request`
        # run of that commit triggered by `github-actions[bot]` through the
        # same endpoint. The family-wide `gh api` deny below remains
        # unchanged.
        "gh-workflow-approve"
        # gh-release-notes-edit is a fixed GitHub write path under Fence.
        # The helper accepts `<owner/repo> <tag> --notes-file <file>`, resolves
        # an existing published or draft release via GET, and sends one PATCH
        # to `repos/{owner}/{repo}/releases/{id}` with only `{body: ...}`
        # through the private gh backend. The family-wide `gh release` and
        # `gh api` denies below remain unchanged.
        "gh-release-notes-edit"
        # gh-review-inline is a fixed GitHub write path allowed under Fence.
        # It reaches `POST /repos/{owner}/{repo}/pulls/{n}/reviews` with
        # validated inline `comments[]`, commit SHA guard, and COMMENT/APPROVE
        # event only (rejecting REQUEST_CHANGES). The family-wide `gh api` deny
        # below remains unchanged.
        "gh-review-inline"
        # gh-review-reply is a fixed GitHub write path allowed under Fence.
        # It reaches exactly one endpoint,
        # `POST /repos/{owner}/{repo}/pulls/{n}/comments/{id}/replies`,
        # so an agent can answer a review comment inside its own thread
        # instead of posting a top-level comment. The helper builds that
        # path itself from validated arguments and never takes an
        # endpoint from argv. Fence allow rules are token-prefix
        # matches, so trailing arguments are permitted; that is safe
        # here because the helper rejects every endpoint, method, and
        # field flag itself and exits 64. The family-wide `gh api` deny
        # below is unaffected, and `gh-api-safe` stays read-only.
        "gh-review-reply"
        # gh-review-resolve is a fixed GitHub write path allowed under Fence.
        # It reaches exactly one GraphQL mutation,
        # `resolveReviewThread`, so an agent can close a review thread it has
        # answered instead of leaving it open. The helper builds the request
        # itself from a review comment URL and takes no query, mutation, or
        # endpoint from argv; every value travels as a typed GraphQL
        # variable. Fence allow rules are token-prefix matches, so trailing
        # arguments are permitted; that is safe here because the helper
        # accepts one URL and rejects every other token itself, exiting 64.
        # The family-wide `gh api` deny below is unaffected, and
        # `gh-api-safe` stays read-only.
        "gh-review-resolve"
        # gh-review-unresolve is a fixed GitHub write path allowed under Fence.
        # It reaches exactly one GraphQL mutation,
        # `unresolveReviewThread`, so an agent can reopen a review thread that
        # still holds an active finding. The helper builds the request itself
        # from a review comment URL and takes no query, mutation, or endpoint
        # from argv; every value travels as a typed GraphQL variable. Fence
        # allow rules are token-prefix matches, so trailing arguments are
        # permitted; that is safe here because the helper accepts one URL and
        # rejects every other token itself, exiting 64. The family-wide
        # `gh api` deny below is unaffected, and `gh-api-safe` stays read-only.
        "gh-review-unresolve"
        # gh-review-withdraw-approval is a fixed GitHub write path allowed
        # under Fence. It reaches `dismissPullRequestReview` scoped strictly to
        # `APPROVED` reviews authored by the authenticated caller (`viewer`),
        # so an agent can withdraw its own prior approval when raising or
        # confirming a finding without dismissing another reviewer's approval.
        # The family-wide `gh api` deny below is unaffected, and `gh-api-safe`
        # stays read-only.
        "gh-review-withdraw-approval"
        # gh extension discovery reads. These pair with the family-wide
        # `gh extension`, `gh extensions`, and `gh ext` denies below so
        # the agent can search and browse without being able to install,
        # remove, exec, or upgrade extensions.
        "gh extension list"
        "gh extension search"
        "gh extension browse"
        "gh extensions list"
        "gh extensions search"
        "gh extensions browse"
        "gh ext list"
        "gh ext search"
        "gh ext browse"
        # gh release reads. These pair with the family-wide `gh release`
        # deny below so the agent can inspect and download published
        # artefacts without being able to publish, edit, or delete them.
        "gh release list"
        "gh release view"
        "gh release download"
        # gh project reads, plus the two item writes the task commands use.
        # These pair with the family-wide `gh project` deny below so the
        # agent can inspect project boards, add an issue to a project, and
        # set one field on an item, without being able to create, edit,
        # delete, or archive projects, fields, views, or items.
        "gh project view"
        "gh project list"
        "gh project field-list"
        "gh project item-list"
        "gh project item-add"
        "gh project item-edit"
        # gh label create: authorised smoke tests need to create the input
        # label they attach to a fixture pull request. Creation adds a new
        # name; it does not change an existing one. Fence allow rules are
        # token-prefix matches, so this entry also lets `--force` past the
        # Fence layer, and `--force` turns creation into an overwrite of a
        # label the repository already has. The gh dispatcher rejects every
        # force spelling itself, so that widening stops there. `edit`,
        # `delete`, and `clone` stay denied by the family-wide entry below.
        "gh label create"
        # Discovery reads under otherwise family-wide-denied gh
        # namespaces. The principle is: list-like subcommands stay
        # available so the agent can inspect state, while any mutation
        # remains denied by the family-wide entry below. Name and
        # fingerprint disclosure under identity-material and
        # CI-configuration namespaces is accepted as the cost of
        # discovery; secret values are not exposed because the only
        # read subcommand carved out is the name-listing one.
        "gh codespace list"
        "gh codespace view"
        "gh cs list"
        "gh cs view"
        "gh gpg-key list"
        "gh ssh-key list"
        "gh label list"
        "gh label view"
        "gh secret list"
        "gh variable list"
        "gh variable get"
        "gh repo deploy-key list"
      ];
      deny = [
        "just switch"
        "just switch-home"
        "just switch-host"
        "git reset"
        "git clean"
        "git rebase"
        # git config: family-wide deny to protect the Nix-managed
        # git configuration and stop the agent rewriting
        # credential helpers, `safe.directory` entries, aliases,
        # remote URLs, or any other config surface. Read-only
        # subcommands and flags are carved out in the allow block
        # above; every write form (bare positional assignment,
        # `--add`, `--unset`, `--unset-all`, `--replace-all`,
        # `--rename-section`, `--remove-section`, `--edit`, the
        # modern `set`/`unset`/`rename-section`/`remove-section`
        # subcommands) and every uncarved destination flag
        # (`--file`, `--blob`, etc.) falls through to this deny.
        "git config"
        # gitsign: signing and verification stay available so work commits
        # can be signed, because nothing else denies the
        # command. `initialize` rewrites the local TUF trust root, so an
        # agent that runs it repoints what later local verification trusts.
        # This is a multi-token deny, so under `path` mode Fence checks it
        # only when it is the initial fenced command and cannot enforce it
        # against a command the agent spawns from its own shell. The entry
        # stops the obvious case and records the intent; it is not a
        # boundary. Runtime enforcement would mean masking the `gitsign`
        # binary, which breaks the signing this policy exists to allow.
        # `gitsign` is deliberately not allow-listed: Fence's allow rules
        # take precedence over denies, so a bare `gitsign` allow would
        # shadow this longer prefix.
        "gitsign initialize"
        "home-manager switch"
        "home-manager switch-generation"
        "nixos-rebuild switch"
        "nixos-rebuild boot"
        "darwin-rebuild switch"
        "nh home switch"
        "nh os switch"
        "nh os boot"
        "nh darwin switch"
        "nix run nixpkgs#home-manager"
        "nix run home-manager"
        "nix run github:nix-community/home-manager"
        "nix run nixpkgs#nixos-rebuild"
        "nix run nixos-rebuild"
        "nix run nixpkgs#darwin-rebuild"
        "nix run nix-darwin"
        "nix run github:lnl7/nix-darwin"
        "nix-collect-garbage"
        "nix store gc"
        "nix store delete"
        "nix upgrade-nix"
        "nix-store --gc"
        "nix-store --delete"
        "systemctl poweroff"
        "systemctl reboot"
        "systemctl halt"
        "systemctl suspend"
        "systemctl hibernate"
        "systemctl rescue"
        "systemctl emergency"
        "docker rm"
        "docker rmi"
        "docker system prune"
        "docker volume prune"
        "docker container prune"
        "docker image prune"
        "docker network prune"
        "docker volume rm"
        "docker network rm"
        "sudo"
        "doas"
        "pkexec"
        "xargs sudo"
        "xargs doas"
        "xargs pkexec"
        "nohup sudo"
        "nohup doas"
        "nohup pkexec"
        "env sudo"
        "env doas"
        "env pkexec"
        "setsid sudo"
        "setsid doas"
        "setsid pkexec"
        "dd"
        "shred"
        "wipe"
        "srm"
        "truncate"
        "npm publish"
        "pnpm publish"
        "yarn publish"
        "cargo publish"
        "twine upload"
        "gem push"
        # Raw gh api is the escape hatch. Reads must go via
        # gh-api-safe; the literal allow entries above are the only
        # bypass.
        "gh api"
        # gh agent-task: list and view are carved out above. Creation starts
        # remote agent work and remains denied.
        "gh agent-task"
        # gh alias: shell aliasing is a configuration surface.
        "gh alias delete"
        "gh alias import"
        "gh alias set"
        # gh auth: the git-config-rewriting subcommand is denied to
        # protect the Nix-managed git configuration. `gh auth token`
        # is allow-listed above because Claude Code requires it.
        # `gh auth login --with-token` accepts a token on stdin (or
        # via `--with-token=PATH`) and silently rebinds the active
        # credential, so both the positional and `=`-presence forms
        # are denied.
        "gh auth setup-git"
        "gh auth login --with-token"
        "gh auth login --with-token="
        # gh cache: deletion mutates CI cache state.
        "gh cache delete"
        # gh codespace: creates and operates remote infrastructure.
        # Family-wide deny covers both the canonical name and the `cs`
        # alias, including `logs`, which can stream secret values
        # printed by codespace processes. Discovery reads (`list`,
        # `view`) are carved out above.
        "gh codespace"
        "gh cs"
        # gh config: the entire CLI-configuration namespace, including
        # reads. `gh config get oauth_token --host github.com` can
        # disclose the OAuth token stored in `~/.config/gh/hosts.yml`,
        # so no read carve-outs are offered here even though the rest
        # of the gh policy applies the list-like-read principle.
        "gh config"
        # gh copilot downloads or starts another agent, so the whole command
        # stays outside Fence.
        "gh copilot"
        # gh extension: family-wide deny. Discovery reads are carved
        # out in the allow block above.
        "gh extension"
        "gh extensions"
        "gh ext"
        # gh gist: creation, edit, and deletion are denied. Gists are
        # a public-by-default exfiltration channel: the agent can
        # publish arbitrary file contents in a single command and the
        # action is invisible to repo-level review. This reverses the
        # earlier "git-tracked, safe" decision on batfink's
        # exfil-channel finding. Reads (`view`, `list`, `clone`) stay
        # allow-by-default.
        "gh gist create"
        "gh gist edit"
        "gh gist delete"
        # gh gpg-key and gh ssh-key: identity material. The `list`
        # subcommand is carved out above so the agent can enumerate
        # registered keys; addition and removal remain denied.
        "gh gpg-key"
        "gh ssh-key"
        # gh issue: destructive and moderation-config subcommands.
        "gh issue delete"
        "gh issue lock"
        "gh issue unlock"
        "gh issue transfer"
        "gh issue pin"
        "gh issue unpin"
        # gh label: repo-level configuration of triage taxonomy.
        # Family-wide deny so per-project label management stays under
        # separate tooling. `gh label list` and `gh label view` are carved
        # out above for discovery, and `gh label create` for smoke-test
        # fixtures. `edit`, `delete`, and `clone` change or remove a label
        # the repository already uses, so they stay denied here.
        "gh label"
        # gh pr: merges and moderation. `update-branch` is intentionally
        # not denied so the agent can resolve out-of-date PR branches.
        # `gh pr review --approve` is intentionally allowed so review
        # workflows can set the verdict without an unfenced shell. Two
        # guards replace the old deny: GitHub itself refuses approval of
        # your own pull request, and `post-code-review` treats explicit
        # human invocation as the consent to post. Fence matches command
        # strings, so it cannot tell whose pull request is under review;
        # that judgement belongs in the command, not here.
        "gh pr merge"
        "gh pr lock"
        "gh pr unlock"
        # gh project: family-wide deny. Reads are carved out above.
        "gh project"
        # gh release: family-wide deny. Reads are carved out above.
        "gh release"
        # gh repo: enumerated mutations. Reads (view, list, clone, fork)
        # remain allow-by-default. `gh repo deploy-key` is family-wide
        # denied with `gh repo deploy-key list` carved out above.
        "gh repo create"
        "gh repo new"
        "gh repo archive"
        "gh repo unarchive"
        "gh repo autolink create"
        "gh repo autolink new"
        "gh repo autolink delete"
        "gh repo delete"
        "gh repo deploy-key"
        "gh repo edit"
        "gh repo rename"
        "gh repo set-default"
        "gh repo sync"
        # gh run: only deletion is denied; rerun and cancel remain
        # available as CI-debugging affordances.
        "gh run delete"
        # gh secret and gh variable: family-wide. Name listing is
        # carved out above (and `gh variable get` for non-secret
        # values); setting, deleting, and reading secret values stay
        # denied.
        "gh secret"
        # gh skill: discovery is carved out above. Installation, publication,
        # and updates change the available agent capabilities.
        "gh skill"
        "gh variable"
        # gh workflow: dispatch and enable/disable mutate CI state.
        "gh workflow disable"
        "gh workflow enable"
        "gh workflow run"
      ]
      # Fence runtime-masks a single-token deny only at its first PATH match,
      # which on NixOS is the setuid wrapper in /run/wrappers/bin. The
      # unwrapped binaries in the system profile stay runnable, so deny them
      # by absolute path. Fence resolves the symlink and masks the store file.
      ++ lib.optionals host.is.nixos [
        "/run/current-system/sw/bin/sudo"
        "/run/current-system/sw/bin/pkexec"
      ];
    };
  };
in
{
  config =
    lib.mkIf
      (
        (!host.is.server || noughtyLib.hostHasTag "moltis" || enabledOnRevan)
        && noughtyLib.userHasTag "developer"
      )
      {
        home = {
          packages = [
            fencePackage
            pkgs.socat
            (pkgs.callPackage ./audit/fence-audit { })
            (pkgs.callPackage ./audit/fence-audit-probe { })
          ]
          ++ lib.optionals host.is.linux [
            pkgs.bubblewrap
            pkgs.bpftrace
          ];

          activation = {
            # Fence skips missing write paths, so create only the user plug-in roots.
            fenceUserPluginDirectories = lib.mkIf studioWorkstation (
              lib.hm.dag.entryAfter [ "linkGeneration" ] ''
                run mkdir -p -- ${lib.escapeShellArgs userPluginPaths}
              ''
            );

            # Fence skips missing write paths, so ensure REA and Ghidra state roots exist.
            fenceReaDirectories = lib.mkIf config.agentic.rea.enable (
              lib.hm.dag.entryAfter [ "linkGeneration" ] ''
                run mkdir -p -- ${lib.escapeShellArgs reaWritePaths}
              ''
            );
          };
        };

        xdg.configFile."fence/fence.jsonc".text = builtins.toJSON (
          fenceConfig
          // lib.optionalAttrs host.is.darwin {
            macos.mach.lookup = [
              # Core Audio uses the hardware service to find the default output
              # and the component registrar to start the playback queue.
              "com.apple.audio.audiohald"
              "com.apple.audio.AudioComponentRegistrar"
              # Core Graphics queries WindowServer for online displays.
              "com.apple.windowserver.active"
              # AppKit window management and Core Animation compositing.
              "com.apple.windowmanager.server"
              "com.apple.CARenderServer"
              # Screen capture, and the privacy checks that guard capture and
              # Accessibility. macOS still needs the user's own grants.
              "com.apple.replayd"
              "com.apple.tccd"
              "com.apple.tccd.system"
              # Clipboard, including anything that the user copied.
              "com.apple.pasteboard.1"
              # Keyboard and pointer input, text input, Dock, and menu bar.
              "com.apple.iohideventsystem"
              "com.apple.backboard.hid-services.xpc"
              "com.apple.tsm.uiserver"
              "com.apple.dock.server"
              "com.apple.dock.fullscreen"
              "com.apple.window_proxies"
              "com.apple.MenuBarAgent.systemservices"
              # Launch Services and Apple Events, for `open` and `osascript`.
              # package.nix adds the matching lsopen and appleevent-send rules.
              "com.apple.CoreServices.coreservicesd"
              "com.apple.coreservices.appleevents"
              "com.apple.coreservices.quarantine-resolver"
              "com.apple.lsd.modifydb"
              "com.apple.lsd.open"
            ];
          }
        );

        systemd.user.tmpfiles.rules = lib.mkIf host.is.linux [
          # Shared launch directory for fenced agents, used as TMPDIR inside the
          # sandbox. It sits under ~/.cache rather than $XDG_RUNTIME_DIR so Fence
          # never has to cross the /run mount boundary. See the allowWrite note
          # above. Contents age out after a day.
          "d ${config.xdg.cacheHome}/fence-share 0700 - - 1d"

          # Per-launch Fence logs land in ${XDG_STATE_HOME}/fence. The fenced
          # wrappers create the directory on demand, but pin permissions and
          # retention here so a 14-day window applies even when the wrappers
          # have not run recently. The directory holds argv, blocked URLs, and
          # filesystem paths, so it stays mode 0700 with `e` for stat-time
          # ageing of regular files only.
          "d ${config.xdg.stateHome}/fence 0700 - - - -"
          "e ${config.xdg.stateHome}/fence - - - 14d"
        ];
      };
}
