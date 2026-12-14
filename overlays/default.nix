# This file defines overlays
{ inputs, ... }:
let
  inherit (inputs) handy;
  upstreamBun2nix = handy.inputs.bun2nix;
  bun2nixInputs = upstreamBun2nix.inputs // {
    self = bun2nix;
  };
  bun2nixModules = upstreamBun2nix.inputs.import-tree (upstreamBun2nix.outPath + "/nix");
  bun2nixOutputs =
    upstreamBun2nix.inputs.flake-parts.lib.mkFlake
      {
        inputs = bun2nixInputs;
        self = bun2nix;
        moduleLocation = upstreamBun2nix.outPath + "/flake.nix";
      }
      (
        bun2nixModules
        // {
          # Handy only supports Linux. Exclude unsupported systems before bun2nix
          # creates its flake-parts package sets.
          systems = inputs.nixpkgs.lib.mkForce [
            "aarch64-linux"
            "x86_64-linux"
          ];
        }
      );
  bun2nix = upstreamBun2nix // bun2nixOutputs // { inputs = bun2nixInputs; };
  handyPackages =
    ((import (handy.outPath + "/flake.nix")).outputs {
      self = handy;
      inherit (inputs) nixpkgs;
      inherit bun2nix;
    }).packages;
in
{
  # This one brings our custom packages from the 'pkgs' directory
  localPackages = final: _prev: import ../pkgs final;

  # This one contains whatever you want to overlay
  # You can change versions, add patches, set compilation flags, and more.
  # https://nixos.wiki/wiki/Overlays
  modifiedPackages =
    final: prev:
    let
      catppuccinPalette = builtins.fromJSON (builtins.readFile ../lib/catppuccin-palette.json);
      handyAttrs = prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        handy = handyPackages.${prev.stdenv.hostPlatform.system}.handy.overrideAttrs (oldAttrs: {
          # The nixpkgs Cargo setup hook makes libsqlite3-sys link the system
          # library instead of its bundled copy.
          buildInputs = (oldAttrs.buildInputs or [ ]) ++ [ prev.sqlite ];
          postPatch = (oldAttrs.postPatch or "") + ''
            patch -p1 < ${
              prev.runCommand "handy-scale-and-catppuccin.patch"
                {
                  src = ./patches/handy/scale-and-catppuccin.patch;
                  mochaBase = catppuccinPalette.mocha.colors.base.hex;
                  mochaBlue = catppuccinPalette.mocha.colors.blue.hex;
                  mochaCrust = catppuccinPalette.mocha.colors.crust.hex;
                  mochaLavender = catppuccinPalette.mocha.colors.lavender.hex;
                  mochaOverlay0 = catppuccinPalette.mocha.colors.overlay0.hex;
                  mochaRed = catppuccinPalette.mocha.colors.red.hex;
                  mochaSubtext0 = catppuccinPalette.mocha.colors.subtext0.hex;
                  mochaText = catppuccinPalette.mocha.colors.text.hex;
                  mochaYellow = catppuccinPalette.mocha.colors.yellow.hex;
                }
                ''
                  substituteAll "$src" "$out"
                ''
            }
          '';
        });
      };
      # Make the password mask dot size and spacing configurable through
      # visuals.input.mask_size and visuals.input.mask_spacing. Add
      # visuals.placeholder.font_size and visuals.placeholder.opacity, so the
      # placeholder can be larger than the input text and fully opaque.
      veilaAttrs = prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        veila = inputs.veila.packages.${prev.stdenv.hostPlatform.system}.default.overrideAttrs (oldAttrs: {
          patches = (oldAttrs.patches or [ ]) ++ [
            ./patches/veila/mask-size.patch
            ./patches/veila/placeholder-style.patch
          ];
        });
      };
    in
    rec {
      cage = prev.cage.overrideAttrs (oldAttrs: {
        patches = (oldAttrs.patches or [ ]) ++ [ ./patches/cage/teardown-order.patch ];
      });

      fresh = prev.fresh-editor.overrideAttrs (oldAttrs: {
        buildInputs = (oldAttrs.buildInputs or [ ]) ++ [ prev.oniguruma ];
      });

      herdr = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.herdr;
      herdr-app = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.herdr-app;

      # Always track unstable to keep this tooling current, even
      # when the stable release ships the same version.
      inherit (final.unstable) apko cosign melange;

      inherit (final.unstable) ollama;
      inherit (final.unstable) ollama-cuda;
      inherit (final.unstable) ollama-rocm;
      inherit (final.unstable) ollama-vulkan;

      # llama.cpp 1.1.1 and later support Qwen4 (`qwen4exp`).
      llama-cpp = final.unstable.llama-cpp;
      llama-cpp-rocm = llama-cpp.override { rocmSupport = true; };
      llama-cpp-vulkan = llama-cpp.override { vulkanSupport = true; };

      # REA 6.10.1 strictly matches `sigrok-cli 0.7.2` with libsigrokdecode,
      # whereas nixpkgs tracks a 0.8.0-unstable snapshot.
      sigrok-cli = prev.sigrok-cli.overrideAttrs (_oldAttrs: {
        version = "0.7.2";
        src = prev.fetchFromGitHub {
          owner = "sigrokproject";
          repo = "sigrok-cli";
          tag = "sigrok-cli-0.7.2";
          hash = "sha256-KwycQcJzQmhw5/GXh2FkqJh59TDjITwrUJuaTrmlkd8=";
        };
      });

      # REA 6.10.1 requires WABT >=1.0.42 <1.1.0. Remove this override once
      # https://github.com/NixOS/nixpkgs/pull/563659 reaches nixpkgs-unstable.
      wabt = final.unstable.wabt.overrideAttrs (_oldAttrs: {
        version = "1.0.42";
        src = final.unstable.fetchurl {
          url = "https://github.com/WebAssembly/wabt/releases/download/1.0.42/wabt-1.0.42.tar.xz";
          hash = "sha256-p2zaPBdKQwl4Y6B/wLDCAvdw9T4hgG6iY28WfR/7HjA=";
        };
      });
      # Mango 0.19 renamed configuration keys, and nixos-26.11 ships 0.18.
      inherit (final.unstable) mango;

      # Claude Code tracks the llm-agents flake on Linux (pinned alongside the
      # other agent tooling there) and unstable nixpkgs elsewhere.
      # https://github.com/numtide/llm-agents.nix
      claude-code =
        if final.stdenv.hostPlatform.isLinux then
          inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-code
        else
          final.unstable.claude-code;

      # The Claude desktop client comes from the llm-agents flake for its numtide
      # cache, so it tracks that pin alongside the rest of the agent tooling.
      # https://github.com/numtide/llm-agents.nix
      claude-desktop =
        if final.stdenv.hostPlatform.isLinux then
          inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-desktop
        else
          throw "claude-desktop is only available on Linux";

      # nixpkgs 26.11 signs out-of-tree kernel modules with kmodigest through
      # kernelModuleMakeFlags, and aggregateModules needs the .ko.cer file
      # that the signing step writes. The mwprocapture package does not pass
      # those flags yet, so add them for every kernel package set.
      kernelPackagesExtensions = (prev.kernelPackagesExtensions or [ ]) ++ [
        (_lpself: lpsuper: {
          mwprocapture = lpsuper.mwprocapture.overrideAttrs (oldAttrs: {
            makeFlags = (oldAttrs.makeFlags or [ ]) ++ lpsuper.kernelModuleMakeFlags;
          });
        })
      ];

      # Noto Color Emoji 2.051 stops at Emoji 17, so the Emoji 18 entries in
      # the emoji picker fall back to the Unifont Upper bitmap glyphs. Install
      # the prebuilt upstream Emoji 18 font instead of building from source.
      # Remove this override once https://github.com/NixOS/nixpkgs/pull/568697
      # or a later update reaches nixpkgs.
      noto-fonts-color-emoji = prev.noto-fonts-color-emoji.overrideAttrs (_oldAttrs: rec {
        version = "2026-09-24-unicode18_0";
        src = prev.fetchurl {
          url = "https://raw.githubusercontent.com/googlefonts/noto-emoji/v${version}/2D/fonts/NotoColorEmoji.ttf";
          hash = "sha256-FWcSFat2n9xxYqBF1W/X1+R3xRsE5rPHYdkU2P3WzEQ=";
        };
        nativeBuildInputs = [ ];
        # The nixpkgs postPatch edits the source Makefile.
        postPatch = "";
        dontUnpack = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          install -Dm644 "$src" "$out/share/fonts/noto/NotoColorEmoji.ttf"
          runHook postInstall
        '';
      });

      # ConnectionTests::testConnection fails in the nixos-26.11 build sandbox
      # ("Unable to load certificate used by Syncthing"), even with a 20 second
      # timeout. nixpkgs has no cached build, so skip the tests until it does.
      syncthingtray = prev.syncthingtray.overrideAttrs { doCheck = false; };

      # nh clean also deletes the GC roots that nix-direnv keeps in each
      # project's .direnv, so the next garbage collection removes every dev
      # shell. Always pass --no-direnv to the clean subcommands. This covers the
      # Home Manager and NixOS clean services, the dev shell and `just gc`.
      # Plain `nix store gc` and `nix-collect-garbage` never delete GC roots.
      nh =
        let
          nhUnwrapped = prev.nh;
          nhExe = prev.lib.getExe nhUnwrapped;
          wrapper = prev.writeShellApplication {
            name = "nh";
            text = ''
              if [[ "''${1:-}" == clean ]]; then
                case "''${2:-}" in
                  all | user | profile)
                    exec ${nhExe} clean "$2" --no-direnv "''${@:3}"
                    ;;
                esac
              fi
              exec ${nhExe} "$@"
            '';
          };
        in
        # The wrapper comes first, so its bin/nh replaces the real one, while
        # the shell completions and man pages still come from nh.
        prev.symlinkJoin {
          inherit (nhUnwrapped) pname version meta;
          paths = [
            wrapper
            nhUnwrapped
          ];
          passthru.unwrapped = nhUnwrapped;
        };

      # Override rofi-unwrapped to remove desktop entries (this is where they come from!)
      rofi-unwrapped = prev.rofi-unwrapped.overrideAttrs (oldAttrs: {
        postInstall = (oldAttrs.postInstall or "") + ''
          rm -f $out/share/applications/rofi.desktop
          rm -f $out/share/applications/rofi-theme-selector.desktop
        '';
      });
    }
    // handyAttrs
    // veilaAttrs;

  # When applied, the unstable nixpkgs set (declared in the flake inputs) will
  # be accessible through 'pkgs.unstable'
  unstablePackages = final: _prev: {
    unstable = import inputs.nixpkgs-unstable {
      inherit (final.stdenv.hostPlatform) system;
      config.allowUnfree = true;
    };
  };
}
