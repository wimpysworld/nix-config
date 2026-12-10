{
  config,
  lib,
  noughtyLib,
  ...
}:
lib.mkIf (noughtyLib.isUser [ "martin" ]) {
  home = {
    # Configure gpg-agent SSH keys for Git signing
    file.".gnupg/sshcontrol" = {
      text = ''
        # SSH key for Git commit signing (id_rsa)
        # Keygrip for: ${config.home.homeDirectory}/.ssh/id_rsa
        EAC48EAAD36DC5B3460F9FC8FBD68DEED4DECD0F 0
      '';
      force = true;
    };
  };

  programs = {
    git = {
      # Work repositories are nested clones and are signed with Sigstore
      # rather than the personal SSH key. The `gitdir:` condition matches one
      # path component before `**`, so it captures the nested clones at any
      # depth and skips a repository at the top of the work directory.
      includes = [
        {
          condition = "gitdir:~/Chainguard/*/";
          contents = {
            commit.gpgsign = true;
            gitsign.connectorID = "https://accounts.google.com";
            gpg = {
              format = "x509";
              # Home Manager defaults the x509 signer to gpgsm, so name gitsign.
              x509.program = "gitsign";
            };
            tag.gpgsign = true;
            user.name = "Martin Wimpress";
          };
        }
        # The work email lives in the private repository at the root of the
        # work directory. Git skips a missing include file, so a host without
        # that repository keeps the personal email.
        {
          condition = "gitdir:~/Chainguard/*/";
          path = "${config.home.homeDirectory}/Chainguard/.gitconfig";
        }
      ];
      settings = {
        gpg = {
          ssh = {
            allowedSignersFile = "${config.home.homeDirectory}/.ssh/allowed_signers";
          };
        };
        # Sign commits but not tags, so tag creation needs no signing key.
        tag.gpgSign = false;
        user = {
          email = "code@wimpress.io";
          name = "Martin Wimpress";
        };
      };
      signing = {
        format = "ssh";
        key = "${config.home.homeDirectory}/.ssh/id_rsa";
        signByDefault = true;
      };
    };
    lazygit.settings.git.commit = {
      # Add Signed-off-by trailer to commits (DCO compliance)
      signOff = true;
    };
  };
}
