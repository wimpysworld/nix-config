{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  compositor =
    if host.is.linux && host.is.workstation then
      lib.attrByPath [ host.desktop ] null (import ../../../../lib/wayland-compositors.nix).compositors
    else
      null;
  sessionTarget = if compositor == null then "graphical-session.target" else compositor.sessionTarget;
  # Every private gh backend runs the real gh through this script, which hides
  # the coding agent from gh inside Fence; see `gh-backend.sh`. The helpers
  # link `bin/.gh-wrapped` from their `gh` argument, so this package provides
  # that name.
  gh-backend = pkgs.writeShellApplication {
    name = "gh-backend";
    text = ''
      readonly GH_BACKEND_GH=${lib.escapeShellArg "${pkgs.gh}/bin/.gh-wrapped"}
    ''
    + builtins.readFile ./gh-backend.sh;
  };
  ghBackendPackage = pkgs.runCommand "gh-backend-wrapped" { } ''
    mkdir -p "$out/bin"
    ln -s ${lib.getExe gh-backend} "$out/bin/.gh-wrapped"
  '';
  gh-dispatch-gh = pkgs.runCommand "gh-dispatch-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-dispatch-gh"
  '';
  gh-api-safe-gh = pkgs.runCommand "gh-api-safe-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-api-safe-gh"
  '';
  gh-review-reply-gh = pkgs.runCommand "gh-review-reply-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-review-reply-gh"
  '';
  gh-review-resolve-gh = pkgs.runCommand "gh-review-resolve-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-review-resolve-gh"
  '';
  gh-review-unresolve-gh = pkgs.runCommand "gh-review-unresolve-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-review-unresolve-gh"
  '';
  gh-review-withdraw-approval-gh = pkgs.runCommand "gh-review-withdraw-approval-gh" { } ''
    mkdir -p "$out/bin"
    ln -s ${ghBackendPackage}/bin/.gh-wrapped "$out/bin/gh-review-withdraw-approval-gh"
  '';
  gh-bot-merge = pkgs.callPackage ./gh-bot-merge { gh = ghBackendPackage; };
  gh-code-scanning-dismiss = pkgs.callPackage ./gh-code-scanning-dismiss { gh = ghBackendPackage; };
  gh-notification-dismiss = pkgs.callPackage ./gh-notification-dismiss { gh = ghBackendPackage; };
  gh-security-release-tag = pkgs.callPackage ./gh-security-release-tag { gh = ghBackendPackage; };
  gh-workflow-approve = pkgs.callPackage ./gh-workflow-approve { gh = ghBackendPackage; };
  gh-release-notes-edit = pkgs.callPackage ./gh-release-notes-edit { gh = ghBackendPackage; };
  gh-review-inline = pkgs.callPackage ./gh-review-inline { gh = ghBackendPackage; };
  # The postCheck of each policy helper below runs its tests against the
  # helper source, with a stub backend in place of gh.
  policyTests =
    tests: helper:
    lib.optionalString pkgs.shellcheck-minimal.compiler.bootstrapAvailable ''
      ${lib.getExe pkgs.shellcheck-minimal} ${tests}
    ''
    + ''
      HOME="$(mktemp -d)" ${lib.getExe pkgs.bash} ${tests} ${helper}
    '';
  ghDashPackage = pkgs.symlinkJoin rec {
    pname = "gh-dash";
    version = pkgs.gh-dash.version;
    name = "${pname}-${version}-wrapped";
    paths = [ pkgs.gh-dash ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/gh-dash" \
        --prefix PATH : "${gh-dispatch}/bin" \
        --set GH_TELEMETRY false
    '';
  };

  # Fence-friendly wrapper around `gh api`. Lives in the GitHub mixin
  # rather than the Fence mixin so the policy enforcement is available
  # to agents whether or not they are running under Fence. The script
  # implements its own allow-list, deny-list, and best-effort GraphQL
  # heuristic; see `gh-api-safe.sh` for the policy details.
  gh-api-safe = pkgs.writeShellApplication {
    name = "gh-api-safe";
    text = ''
      readonly GH_API_SAFE_GH=${lib.escapeShellArg "${gh-api-safe-gh}/bin/gh-api-safe-gh"}
    ''
    + builtins.readFile ./gh-api-safe.sh;
    derivationArgs.postCheck = policyTests ./gh-api-safe-tests.sh ./gh-api-safe.sh;
  };
  gh-pr-watch = pkgs.callPackage ./gh-pr-watch { inherit gh-api-safe; };

  # Fence cannot enforce multi-token command rules after an agent starts a
  # shell under the path policy. This dispatcher applies the GitHub rules when
  # Fence sets FENCE_SANDBOX=1. Unfenced calls use the private backend without
  # policy checks, and raw fenced API reads use gh-api-safe.
  gh-dispatch = pkgs.writeShellApplication {
    name = "gh";
    text = ''
      readonly GH_DISPATCH_GH=${lib.escapeShellArg "${gh-dispatch-gh}/bin/gh-dispatch-gh"}
      readonly GH_DISPATCH_API_SAFE=${lib.escapeShellArg "${gh-api-safe}/bin/gh-api-safe"}
    ''
    + builtins.readFile ./gh-dispatch.sh;
    derivationArgs = {
      # The shell alias case writes a real alias with gh.
      nativeBuildInputs = [ pkgs.gh ];
      postCheck = policyTests ./gh-dispatch-tests.sh ./gh-dispatch.sh;
    };
  };
  ghPackage = pkgs.symlinkJoin {
    pname = "gh";
    version = "${pkgs.gh.version}-dispatched";
    name = "gh-${pkgs.gh.version}-dispatched";
    paths = [ pkgs.gh ];
    meta.mainProgram = "gh";
    postBuild = ''
      unlink "$out/bin/gh"
      ln -s ${gh-dispatch}/bin/gh "$out/bin/gh"
    '';
  };

  # Fence-friendly helper for replying inside a pull request review comment
  # thread. `gh` has no subcommand for it and `gh-api-safe` refuses every
  # POST by design, so this covers exactly one endpoint:
  # `repos/{owner}/{repo}/pulls/{pr}/comments/{id}/replies`. The script
  # validates every argument itself and builds the path from the validated
  # parts, so no other endpoint is reachable; see `gh-review-reply.sh`.
  gh-review-reply = pkgs.writeShellApplication {
    name = "gh-review-reply";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      readonly GH_REVIEW_REPLY_GH=${lib.escapeShellArg "${gh-review-reply-gh}/bin/gh-review-reply-gh"}
    ''
    + builtins.readFile ./gh-review-reply.sh;
    derivationArgs = {
      nativeBuildInputs = [ pkgs.jq ];
      postCheck = policyTests ./gh-review-reply-tests.sh ./gh-review-reply.sh;
    };
  };

  # Fence-friendly helper for marking a pull request review thread as
  # resolved. That is a GraphQL mutation only, `gh` has no subcommand for it,
  # and `gh-api-safe` is read-only, so this covers exactly one mutation:
  # `resolveReviewThread`. The script parses the thread out of a review
  # comment URL, sends every value as a typed GraphQL variable, and holds the
  # query and the mutation as fixed strings, so no other mutation is
  # reachable; see `gh-review-resolve.sh`.
  gh-review-resolve = pkgs.writeShellApplication {
    name = "gh-review-resolve";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      readonly GH_REVIEW_RESOLVE_GH=${lib.escapeShellArg "${gh-review-resolve-gh}/bin/gh-review-resolve-gh"}
    ''
    + builtins.readFile ./gh-review-resolve.sh;
    derivationArgs = {
      nativeBuildInputs = [ pkgs.jq ];
      postCheck = policyTests ./gh-review-resolve-tests.sh ./gh-review-resolve.sh;
    };
  };

  # Fence-friendly helper for marking a pull request review thread as
  # unresolved. That is a GraphQL mutation only, `gh` has no subcommand for it,
  # and `gh-api-safe` is read-only, so this covers exactly one mutation:
  # `unresolveReviewThread`. The script parses the thread out of a review
  # comment URL, sends every value as a typed GraphQL variable, and holds the
  # query and the mutation as fixed strings, so no other mutation is
  # reachable; see `gh-review-unresolve.sh`.
  gh-review-unresolve = pkgs.writeShellApplication {
    name = "gh-review-unresolve";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      readonly GH_REVIEW_UNRESOLVE_GH=${lib.escapeShellArg "${gh-review-unresolve-gh}/bin/gh-review-unresolve-gh"}
    ''
    + builtins.readFile ./gh-review-unresolve.sh;
  };

  # Fence-friendly helper for dismissing the authenticated caller's own
  # APPROVED reviews on a pull request. `gh pr review` has no subcommand flag
  # to dismiss an earlier approval, and `gh-api-safe` is read-only, so this
  # covers `dismissPullRequestReview` scoped strictly to reviews where
  # `author.login == viewer.login`; see `gh-review-withdraw-approval.sh`.
  gh-review-withdraw-approval = pkgs.writeShellApplication {
    name = "gh-review-withdraw-approval";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      readonly GH_REVIEW_WITHDRAW_APPROVAL_GH=${lib.escapeShellArg "${gh-review-withdraw-approval-gh}/bin/gh-review-withdraw-approval-gh"}
    ''
    + builtins.readFile ./gh-review-withdraw-approval.sh;
  };

  ghTokenVariables = [
    "GH_TOKEN"
    "GITHUB_TOKEN"
    "GHORG_GITHUB_TOKEN"
    "HOMEBREW_GITHUB_API_TOKEN"
  ];
  # `set -e` erases one variable per call. The fish body is a function, not an
  # alias: a fish alias appends `$argv` to its body, and a multi-line body
  # leaves `$argv` alone on a line, which fish rejects as an empty command.
  ghUnsetFish = lib.concatMapStringsSep "\n" (name: "set -e ${name}") ghTokenVariables;
  ghUnsetBash = "unset ${lib.concatStringsSep " " ghTokenVariables}";

  credentialSync = import ./credential-sync.nix { inherit config lib pkgs; };
  ghCredentialSync = credentialSync.package;
  ghMissingScopesFile = credentialSync.missingScopesFile;
  ghScopesFlag = "--scopes ${lib.concatStringsSep "," credentialSync.requiredScopes}";

  # A plain `gh auth login` or `gh auth refresh` requests only the default
  # scopes, so these shell functions add the required scopes to both. `gh`
  # merges repeated `--scopes` flags, so a scope the caller passes is kept.
  # `--with-token` rejects `--scopes`, so that login passes through unchanged.
  ghScopesWrapperBash = ''
    gh() {
      if [[ ''${1-} == auth && ( ''${2-} == login || ''${2-} == refresh ) && " $* " != *" --with-token "* ]]; then
        command gh auth "$2" ${ghScopesFlag} "''${@:3}"
      else
        command gh "$@"
      fi
    }
  '';
  ghScopesWrapperFish = ''
    if test (count $argv) -ge 2; and test "$argv[1]" = auth; and contains -- "$argv[2]" login refresh; and not contains -- --with-token $argv
      command gh auth $argv[2] ${ghScopesFlag} $argv[3..-1]
    else
      command gh $argv
    end
  '';

  # Print the pending scope warning, if any, without touching the network.
  ghScopeWarningBash = ''
    if [[ -s ${lib.escapeShellArg ghMissingScopesFile} ]]; then
      echo " GitHub token lacks: $(tr '\n' ' ' < ${lib.escapeShellArg ghMissingScopesFile})run '$(command -v mint-tokens >/dev/null && echo mint-tokens || echo 'gh auth refresh')'"
    fi
  '';
  ghScopeWarningFish = ''
    if test -s ${lib.escapeShellArg ghMissingScopesFile}
      set -l fix 'gh auth refresh'
      type -q mint-tokens; and set fix mint-tokens
      echo " GitHub token lacks: "(string join ' ' (cat ${lib.escapeShellArg ghMissingScopesFile}))" run '$fix'"
    end
  '';

  # Opt-in export of the token into the current shell, for a tool that reads
  # only the environment and has no wrapper below. Nothing runs this at shell
  # start: an exported `GH_TOKEN` outranks the stored credential, so a shell
  # that inherited one never saw a later `gh auth refresh`.
  ghTokenBash = ''
    gh-token() {
      local auth_status
      auth_status=$(${pkgs.gh}/bin/gh auth status 2>&1)
      local status_code=$?

      if [ $status_code -eq 0 ]; then
        local token
        token=$(${pkgs.gh}/bin/gh auth token)
        ${lib.concatMapStringsSep "\n    " (name: "export ${name}=\"$token\"") ghTokenVariables}
      elif [[ "$auth_status" == *"SAML"* ]]; then
        echo " GitHub SAML session expired. Run 'gh auth refresh'"
        return 1
      else
        echo " GitHub not authenticated. Run 'gh auth login'"
        return 1
      fi
    }
  '';
  ghTokenFish = ''
    set -l auth_status (${pkgs.gh}/bin/gh auth status 2>&1)
    set -l status_code $status

    if test $status_code -eq 0
      set -l token (${pkgs.gh}/bin/gh auth token)
      ${lib.concatMapStringsSep "\n  " (name: "set -gx ${name} $token") ghTokenVariables}
    else if string match -q "*SAML*" $auth_status
      echo " GitHub SAML session expired. Run 'gh auth refresh'"
      return 1
    else
      echo " GitHub not authenticated. Run 'gh auth login'"
      return 1
    end
  '';

  # Tools that read a token only from the environment get it for one
  # invocation, read from the stored credential at that moment. Exposure stops
  # at the tool, and a refreshed token is used on the next call.
  toolWrappersBash =
    lib.optionalString host.is.workstation ''
      ghorg() {
        GHORG_GITHUB_TOKEN="$(${pkgs.gh}/bin/gh auth token)" command ghorg "$@"
      }
      act() {
        command act -s GITHUB_TOKEN="$(${pkgs.gh}/bin/gh auth token)" "$@"
      }
    ''
    + lib.optionalString host.is.darwin ''
      brew() {
        HOMEBREW_GITHUB_API_TOKEN="$(${pkgs.gh}/bin/gh auth token)" command brew "$@"
      }
    '';
  toolWrappersFish =
    lib.optionalAttrs host.is.workstation {
      ghorg = {
        wraps = "ghorg";
        body = "GHORG_GITHUB_TOKEN=(${pkgs.gh}/bin/gh auth token) command ghorg $argv";
      };
      act = {
        wraps = "act";
        body = "command act -s GITHUB_TOKEN=(${pkgs.gh}/bin/gh auth token) $argv";
      };
    }
    // lib.optionalAttrs host.is.darwin {
      brew = {
        wraps = "brew";
        body = "HOMEBREW_GITHUB_API_TOKEN=(${pkgs.gh}/bin/gh auth token) command brew $argv";
      };
    };

  shellAliases = {
    gh-login = "gh auth login -p https";
    gh-refresh = "gh auth refresh";
    gh-status = "${pkgs.gh}/bin/gh auth status";
    gh-sync = lib.getExe ghCredentialSync;
    gh-test = "${pkgs.openssh}/bin/ssh -T github.com";
  };
  bashShellAliases = shellAliases // {
    gh-unset = ghUnsetBash;
  };
in
lib.mkMerge [
  {
    home = {
      packages = [
        gh-api-safe
        gh-pr-watch
        gh-bot-merge
        gh-code-scanning-dismiss
        gh-notification-dismiss
        gh-security-release-tag
        gh-workflow-approve
        gh-release-notes-edit
        gh-review-inline
        gh-review-reply
        gh-review-resolve
        gh-review-unresolve
        gh-review-withdraw-approval
        ghCredentialSync
      ];
    };

    # The user `nix.conf` only includes the token file the sync writes. Nix
    # reads this file for every fetch, so a refreshed token reaches flake
    # fetching without any environment variable.
    xdg.configFile."nix/nix.conf".text = ''
      !include ${credentialSync.nixAccessTokensFile}
    '';

    systemd.user = lib.mkIf host.is.linux {
      # The keyring stays locked until desktop login, so a workstation also
      # runs the sync when the session starts. The timer refreshes it later.
      services.gh-credential-sync = {
        Unit = {
          Description = "Check gh token scopes and write the Nix access token file";
        }
        // lib.optionalAttrs host.is.workstation {
          After = [ sessionTarget ];
          PartOf = [ sessionTarget ];
        };
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe ghCredentialSync;
          # A locked keyring or a network failure is not a unit failure.
          SuccessExitStatus = credentialSync.uncheckedExitStatus;
        };
        Install = lib.optionalAttrs host.is.workstation {
          WantedBy = [ sessionTarget ];
        };
      };
      timers.gh-credential-sync = {
        Unit.Description = "Check gh token scopes on a schedule";
        Timer = {
          OnBootSec = "2m";
          OnUnitActiveSec = "6h";
          RandomizedDelaySec = "5m";
          Unit = "gh-credential-sync.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };

    launchd.agents.gh-credential-sync = lib.mkIf host.is.darwin {
      enable = true;
      config = {
        ProgramArguments = [ (lib.getExe ghCredentialSync) ];
        RunAtLoad = true;
        StartInterval = 6 * 60 * 60;
      };
    };

    programs = {
      bash = {
        shellAliases = bashShellAliases;
        initExtra = ''
          ${ghTokenBash}
          ${ghScopesWrapperBash}
          ${toolWrappersBash}
          if [[ $- == *i* ]]; then
            ${ghScopeWarningBash}
          fi
        '';
      };
      fish = {
        inherit shellAliases;
        functions = {
          gh = {
            description = "Request the required scopes on gh auth login and refresh";
            body = ghScopesWrapperFish;
          };
          gh-unset = {
            description = "Erase the GitHub token variables that gh-token exported";
            body = ghUnsetFish;
          };
          gh-token = {
            description = "Export the stored gh token into this shell";
            body = ghTokenFish;
          };
        }
        // toolWrappersFish;
        interactiveShellInit = ghScopeWarningFish;
      };
      gh = {
        enable = true;
        package = ghPackage;
        extensions = lib.optionals (!host.is.server) (
          with pkgs;
          [
            gh-enhance
            gh-markdown-preview
            gh-notify
          ]
        );
        settings = {
          #editor = "fresh";
          git_protocol = "https";
          prompt = "enabled";
        };
      };
      zsh = {
        shellAliases = bashShellAliases;
        initContent = lib.mkMerge [
          (lib.mkOrder 500 ''
            ${ghTokenBash}
            ${ghScopesWrapperBash}
            ${toolWrappersBash}
          '')
          (lib.mkOrder 1000 ''
            if [[ -o interactive ]]; then
              ${ghScopeWarningBash}
            fi
          '')
        ];
      };
    };
  }

  (lib.mkIf host.is.workstation {
    catppuccin.gh-dash = {
      enable = config.programs.gh-dash.enable;
      accent = "blue";
    };

    home = {
      packages =
        (with pkgs; [
          act # Run GitHub Actions locally
          actionlint
          ghbackup # Backup GitHub repositories
          ghorg # Clone all repositories in a GitHub organization
        ])
        ++ [
          inputs.tailor.packages.${pkgs.stdenv.hostPlatform.system}.tailor
        ];
      sessionVariables = {
        GHORG_CLONE_PROTOCOL = "https";
        GHORG_ABSOLUTE_PATH_TO_CLONE_TO = "${config.home.homeDirectory}/Development";
        GHORG_INCLUDE_SUBMODULES = "true";
        GHORG_COLOR = "enabled";
        GHORG_SKIP_ARCHIVED = "true";
        GHORG_SKIP_FORKS = "true";
      };
    };

    programs = {
      gh-dash = {
        enable = true;
        package = ghDashPackage;
        settings = {
          pager.diff = "${lib.getExe pkgs.diffnav}";
          prSections = [
            {
              title = "My Pull Requests";
              filters = "is:open author:@me";
            }
            {
              title = "Needs My Review";
              filters = "is:open review-requested:@me";
            }
            {
              title = "Involved";
              filters = "is:open involves:@me -author:@me";
            }
            {
              title = "All PRs";
              filters = "is:open";
            }
          ];
          issuesSections = [
            {
              title = "My Issues";
              filters = "is:open author:@me";
            }
            {
              title = "Assigned";
              filters = "is:open assignee:@me";
            }
            {
              title = "Involved";
              filters = "is:open involves:@me -author:@me";
            }
            {
              title = "All Issues";
              filters = "is:open";
            }
          ];
          keybindings.prs = [
            {
              # gh-dash runs built-in keys before custom commands.
              # Move built-in merge away from "m" so "m" can request auto-merge.
              key = "ctrl+x";
              name = "built-in merge";
              builtin = "merge";
            }
            {
              key = "m";
              name = "auto-merge";
              command = "gh pr merge --rebase --admin --delete-branch --repo '{{.RepoName}}' '{{.PrNumber}}'";
            }
            {
              key = "T";
              name = "enhance";
              command = "${lib.getExe gh-dispatch} enhance -R {{.RepoName}} {{.PrNumber}}";
            }
          ];
        };
      };
      zed-editor = lib.mkIf config.programs.zed-editor.enable {
        extensions = [
          "github-actions"
        ];
      };
    };

    sops = {
      secrets = {
        act-env = {
          path = "${config.xdg.configHome}/act/secrets";
          sopsFile = ../../../../secrets/act.yaml;
          mode = "0660";
        };
      };
    };
  })
]
