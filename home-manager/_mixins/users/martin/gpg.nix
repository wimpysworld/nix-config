{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  gnupgSopsFile = ../../../../secrets/gnupg.yaml;
in
lib.mkIf (noughtyLib.isUser [ "martin" ]) {
  home = {
    # Import GPG private keys after public keys are in place. Each key is
    # decrypted from gnupg.yaml straight into gpg, so it never lands in the
    # sops-nix secrets directory, which fenced agents can read.
    # Ordered after linkGeneration because Home Manager's importGpgKeys
    # (which handles publicKeys when mutableKeys = true) runs after linkGeneration.
    # See README.md "Activation Ordering" for the full technical rationale.
    activation.importGpgPrivateKeys = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      GPG="${pkgs.gnupg}/bin/gpg"
      export SOPS_AGE_KEY_FILE=${lib.escapeShellArg config.sops.age.keyFile}

      # Each entry pairs a key fingerprint with its gnupg.yaml key. A key that
      # already has secret material in the keyring is skipped, because a
      # repeat import makes gpg log "IMPORT_KEY failed: File exists".
      for ENTRY in \
        "5E7585ADFF106BFFBBA319DC654B877A0864983E:gpg_private_0864983E" \
        "79F9461BF24B27F50DEB8A507454357CFFEE1E5C:gpg_private_FFEE1E5C" \
        "8F04688C17006782143279DA61DF940515E06DA3:gpg_private_15E06DA3"; do
        FPR="''${ENTRY%%:*}"
        KEY="''${ENTRY#*:}"
        if ! $GPG --batch --list-secret-keys "$FPR" >/dev/null 2>&1; then
          if ! (
            set -o pipefail
            ${lib.getExe pkgs.sops} -d --extract "[\"$KEY\"]" ${gnupgSopsFile} 2>/dev/null \
              | $GPG --batch --yes --pinentry-mode loopback \
                --allow-secret-key-import --import 2>/dev/null
          ); then
            warnEcho "importGpgPrivateKeys: cannot decrypt or import $KEY, so $FPR has no secret key"
          fi
        fi
      done
      unset SOPS_AGE_KEY_FILE
    '';
  };
  programs = {
    # Declarative GPG public keys and trust for Martin's keys.
    # mutableKeys must be true (the default) to allow private key import
    # to update pubring.kbx metadata. See GnuPG.md Section 8.3.
    gpg = {
      mutableKeys = true;
      mutableTrust = false;
      publicKeys = [
        {
          source = ./gpg-pubkey-0864983E.asc;
          trust = "full";
        }
        {
          source = ./gpg-pubkey-FFEE1E5C.asc;
          trust = "full";
        }
        {
          source = ./gpg-pubkey-15E06DA3.asc;
          trust = "ultimate"; # Primary key, used for DEBSIGN
        }
      ];
      # Prevent the PCSC-Lite conflicting with gpg-agent
      # https://wiki.nixos.org/wiki/Yubikey#Smartcard_mode
      scdaemonSettings = lib.mkIf host.is.linux {
        disable-ccid = true;
      };
    };
  };
}
