{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  # sopsFile requires an absolute path - use path type to resolve correctly
  keysSopsFile = ../../../../secrets/ssh.yaml;
  # Helper function to generate SSH key secret definitions
  mkSshKeySecrets = keyNamePrefix: sshBaseName: {
    "${keyNamePrefix}_${sshBaseName}" = {
      sopsFile = keysSopsFile;
      path = "${config.home.homeDirectory}/.ssh/${keyNamePrefix}_${sshBaseName}";
    };
    "${keyNamePrefix}_${sshBaseName}_pub" = {
      sopsFile = keysSopsFile;
      path = "${config.home.homeDirectory}/.ssh/${keyNamePrefix}_${sshBaseName}.pub";
      mode = "0644";
    };
  };
  # List of ed25519_sk base names
  ed25519SkKeyIdentifiers = [
    "28L"
    "45L"
    "bane"
    "keyring"
    "skrye"
    "zannah"
  ];
  # Generate the attribute set for all ed25519_sk key secrets
  allEd25519SkSecrets = lib.foldl lib.recursiveUpdate { } (
    map (baseName: mkSshKeySecrets "id_ed25519_sk" baseName) ed25519SkKeyIdentifiers
  );
  # Private keys that activation writes to ~/.ssh as regular files, by sops
  # key. They are not sops-nix secrets: a sops-nix secret is a symlink into a
  # generation directory that each sops-nix run replaces, and Fence masks a
  # symlink at its target, so the mask in a running sandbox stops covering the
  # key. A regular file that is rewritten in place keeps its inode, so the
  # Fence mask on its ~/.ssh name holds across activations.
  sshPrivateKeys = {
    ssh_key = "id_rsa";
    ssh_key_martin = "id_ed25519_martin";
    ssh_semaphore_key = "id_rsa_semaphore";
  };
in
lib.mkIf (noughtyLib.isUser [ "martin" ]) {
  home = {
    # SSH allowed signers for Git verification
    file.".ssh/allowed_signers".text = ''
      ${config.programs.git.settings.user.email} ssh-rsa AAAAB3NzaC1yc2EAAAABIwAAAQEAywaYwPN4LVbPqkc+kUc7ZVazPBDy4LCAud5iGJdr7g9CwLYoudNjXt/98Oam5lK7ai6QPItK6ECj5+33x/iFpWb3Urr9SqMc/tH5dU1b9N/9yWRhE2WnfcvuI0ms6AXma8QGp1pj/DoLryPVQgXvQlglHaDIL1qdRWFqXUO2u30X5tWtDdOoR02UyAtYBttou4K0rG7LF9rRaoLYP9iCBLxkMJbCIznPD/pIYa6Fl8V8/OVsxYiFy7l5U0RZ7gkzJv8iNz+GG8vw2NX4oIJfAR4oIk3INUvYrKvI2NSMSw5sry+z818fD1hK+soYLQ4VZ4hHRHcf4WV4EeVa5ARxdw== Martin Wimpress
      ${config.programs.git.settings.user.email} ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBJeUfdVu6cy38crpBhsQVmoMizDfnZGetS0t8UNhUrB
    '';
    # Darwin openssh for FIDO2 support
    packages = lib.optionals host.is.darwin [ pkgs.openssh ];
    activation.pruneBrokenSshKeyLinks = lib.hm.dag.entryAfter [ "sops-nix" "linkGeneration" ] ''
      for stale_key in \
        "$HOME/.ssh/id_ed25519_sk_phasma" \
        "$HOME/.ssh/id_ed25519_sk_phasma.pub" \
        "$HOME/.ssh/id_ed25519_sk_vader" \
        "$HOME/.ssh/id_ed25519_sk_vader.pub"; do
        if [[ -L "$stale_key" && ! -e "$stale_key" ]]; then
          rm -f -- "$stale_key"
        fi
      done
    '';
    # The decrypted key stays in a shell variable and pipes, so it is never in
    # argv, a temporary file, or a log. The file is truncated and rewritten,
    # never replaced by rename, and only when its content differs. A symlink
    # left by an earlier sops-nix secret is removed first.
    activation.installSshPrivateKeys = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      export SOPS_AGE_KEY_FILE=${lib.escapeShellArg config.sops.age.keyFile}
      for entry in ${
        lib.escapeShellArgs (lib.mapAttrsToList (key: file: "${key}:${file}") sshPrivateKeys)
      }; do
        key="''${entry%%:*}"
        target="$HOME/.ssh/''${entry#*:}"
        # The trailing x keeps the final newline, which $() would strip.
        if ! value="$(${lib.getExe pkgs.sops} -d --extract "[\"$key\"]" ${keysSopsFile} 2>/dev/null && echo x)"; then
          warnEcho "installSshPrivateKeys: cannot decrypt $key, so $target is unchanged"
          continue
        fi
        value="''${value%x}"
        if [[ -L $target ]]; then
          run rm -f -- "$target"
        fi
        if ! printf '%s' "$value" | ${pkgs.diffutils}/bin/cmp -s - "$target"; then
          if [[ ! -v DRY_RUN ]]; then
            (umask 077 && printf '%s' "$value" >"$target")
          fi
        fi
        run chmod 600 "$target"
      done
      unset SOPS_AGE_KEY_FILE entry key target value
    '';
  };

  programs = {
    fish = lib.mkIf host.is.darwin {
      shellAliases = {
        ssh-agent-start = "eval (${pkgs.openssh}/bin/ssh-agent -c)";
        ssh-agent-stop = "${pkgs.openssh}/bin/ssh-agent -k";
      };
    };
    ssh = lib.mkIf host.is.darwin {
      enable = true;
      enableDefaultConfig = false;
      includes = [
        "${config.home.homeDirectory}/.ssh/local_config"
      ];
      settings."*".AddKeysToAgent = "yes";
      package = pkgs.openssh;
    };
  };

  sops.secrets = allEd25519SkSecrets // {
    ssh_config = {
      sopsFile = keysSopsFile;
      path =
        if host.is.darwin then
          "${config.home.homeDirectory}/.ssh/local_config"
        else
          "${config.home.homeDirectory}/.ssh/config";
    };
    ssh_pub = {
      sopsFile = keysSopsFile;
      path = "${config.home.homeDirectory}/.ssh/id_rsa.pub";
    };
    ssh_pub_martin = {
      sopsFile = keysSopsFile;
      path = "${config.home.homeDirectory}/.ssh/id_ed25519_martin.pub";
      mode = "0644";
    };
    ssh_semaphore_pub = {
      sopsFile = keysSopsFile;
      path = "${config.home.homeDirectory}/.ssh/id_rsa_semaphore.pub";
    };
  };
}
