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

      fresh = final.unstable.fresh-editor.overrideAttrs (oldAttrs: {
        buildInputs = (oldAttrs.buildInputs or [ ]) ++ [ final.unstable.oniguruma ];
      });

      herdr = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.herdr;
      herdr-app = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.herdr-app;

      inherit (final.unstable) gotosocial;
      inherit (final.unstable) ollama;
      inherit (final.unstable) ollama-cuda;
      inherit (final.unstable) ollama-rocm;
      inherit (final.unstable) ollama-vulkan;

      # Keep this Linux pin until nixpkgs includes Inkling model support.
      # Darwin hosts only serve embeddings through llama-swap and use the
      # cached nixpkgs-unstable binary instead of building from source.
      llama-cpp =
        if final.stdenv.hostPlatform.isLinux then
          final.unstable.llama-cpp.overrideAttrs (
            oldAttrs:
            let
              buildNumber = "12628";
              rev = "8a97fa98ab1a454709bbf5ac979661feaeadec40";
              inherit (final.lib) cmakeBool cmakeFeature hasPrefix;
            in
            {
              version = "b${buildNumber}";
              src = final.unstable.fetchFromGitHub {
                owner = "ggml-org";
                repo = "llama.cpp";
                inherit rev;
                hash = "sha256-7t6RSlRkIENJdBdkCgdmPRgVI0UfOJU/NiU9FoFz0e0=";
              };

              # This revision no longer ships the tools/ui npm project.
              nativeBuildInputs = final.lib.subtractLists [
                final.unstable.nodejs_latest
                final.unstable.npmHooks.npmConfigHook
              ] oldAttrs.nativeBuildInputs;
              # Upstream llama.cpp includes <nvml.h> unconditionally for CUDA builds,
              # and nixpkgs-unstable omits cuda_nvml_dev from llama-cpp's buildInputs.
              buildInputs =
                (oldAttrs.buildInputs or [ ])
                ++ final.lib.optionals (builtins.elem (cmakeBool "GGML_CUDA" true) (oldAttrs.cmakeFlags or [ ])) [
                  final.unstable.cudaPackages.cuda_nvml_dev
                ];
              npmDeps = null;
              preConfigure = null;
              cmakeFlags =
                builtins.filter (
                  flag: !(hasPrefix "-DLLAMA_BUILD_NUMBER:" flag || hasPrefix "-DLLAMA_BUILD_COMMIT:" flag)
                ) oldAttrs.cmakeFlags
                ++ [
                  (cmakeFeature "LLAMA_BUILD_NUMBER" buildNumber)
                  (cmakeFeature "LLAMA_BUILD_COMMIT" (builtins.substring 0 7 rev))
                  (cmakeBool "LLAMA_BUILD_UI" false)
                  (cmakeBool "LLAMA_USE_PREBUILT_UI" false)
                ];
              # Like test-conversion-fp8, this tests the Python converter and needs PyTorch.
              disabledTests = oldAttrs.disabledTests ++ [ "test-kv-cache-scales" ];
            }
          )
        else
          final.unstable.llama-cpp;
      llama-cpp-rocm = llama-cpp.override { rocmSupport = true; };
      llama-cpp-vulkan = llama-cpp.override { vulkanSupport = true; };

      inherit (final.unstable) huggingface-cli llama-swap;

      # Packages tracking the unstable channel ahead of their stable releases.
      inherit (final.unstable) apko;
      inherit (final.unstable) bun;
      inherit (final.unstable) cosign;
      inherit (final.unstable) framework-tool;
      # The Cargo setup hook sets LIBGIT2_NO_VENDOR, so libgit2-sys needs the
      # system libgit2. Remove this override once nixos-unstable contains
      # https://github.com/NixOS/nixpkgs/pull/585577.
      framework-tool-tui = final.unstable.framework-tool-tui.overrideAttrs (oldAttrs: {
        buildInputs = (oldAttrs.buildInputs or [ ]) ++ [ final.unstable.libgit2 ];
      });
      # Reverse Engineer Anything (`rea`) requires Ghidra 12.2+ with JDK 25 and Unblob 26.6.x.
      inherit (final.unstable) ghidra ghidra-bin unblob;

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
      inherit (final.unstable) mango;
      inherit (final.unstable) zed-editor;
      inherit (final.unstable) markless;
      inherit (final.unstable) mas;
      inherit (final.unstable) melange;
      inherit (final.unstable) reaper;
      inherit (final.unstable) swayosd;
      inherit (final.unstable) tmux;
      inherit (final.unstable) wezterm;

      # Claude Code tracks the llm-agents flake on Linux (pinned alongside the
      # other agent tooling there) and unstable nixpkgs elsewhere.
      # https://github.com/numtide/llm-agents.nix
      claude-code =
        if final.stdenv.hostPlatform.isLinux then
          inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-code
        else
          final.unstable.claude-code;
      inherit (final.unstable) cliproxyapi;
      inherit (final.unstable) librechat;
      inherit (final.unstable) playwright-driver;

      # The Claude desktop client comes from the llm-agents flake for its numtide
      # cache, so it tracks that pin alongside the rest of the agent tooling.
      # https://github.com/numtide/llm-agents.nix
      claude-desktop =
        if final.stdenv.hostPlatform.isLinux then
          inputs.llm-agents.packages.${final.stdenv.hostPlatform.system}.claude-desktop
        else
          throw "claude-desktop is only available on Linux";

      linuxPackages_6_12 = prev.linuxPackages_6_12.extend (
        _lpself: lpsuper: {
          mwprocapture = lpsuper.mwprocapture.overrideAttrs (_old: rec {
            pname = "mwprocapture";
            subVersion = "4420";
            version = "1.3.${subVersion}";
            src = prev.fetchurl {
              url = "http://www.magewell.com/files/support/ProCaptureForLinux_${version}.tar.gz";
              sha256 = "sha256-aX8vhousQQ48QPgfLjESGbBw26egDB46AmSkruUaM5g=";
            };
          });
        }
      );

      linuxPackages_6_18 = prev.linuxPackages_6_18.extend (
        _lpself: lpsuper: {
          mwprocapture = lpsuper.mwprocapture.overrideAttrs (old: rec {
            pname = "mwprocapture";
            subVersion = "4429";
            version = "1.3.${subVersion}";
            src = prev.fetchurl {
              url = "https://www.magewell.com/files/drivers/ProCaptureForLinux_${version}.tar.gz";
              sha256 = "sha256-sYwMVEAvYMKCn4DKQiCtnTxd1chMUd0atgswpC+CZ5g=";
            };
            meta = old.meta // {
              broken = false;
            };
          });
        }
      );

      linuxPackages = prev.linuxPackages.extend (
        _lpself: lpsuper: {
          mwprocapture = lpsuper.mwprocapture.overrideAttrs (old: rec {
            pname = "mwprocapture";
            subVersion = "4429";
            version = "1.3.${subVersion}";
            src = prev.fetchurl {
              url = "https://www.magewell.com/files/drivers/ProCaptureForLinux_${version}.tar.gz";
              sha256 = "sha256-sYwMVEAvYMKCn4DKQiCtnTxd1chMUd0atgswpC+CZ5g=";
            };
            meta = old.meta // {
              broken = false;
            };
          });
        }
      );

      linuxPackages_latest = prev.linuxPackages_latest.extend (
        _lpself: lpsuper: {
          mwprocapture = lpsuper.mwprocapture.overrideAttrs (old: rec {
            pname = "mwprocapture";
            subVersion = "4429";
            version = "1.3.${subVersion}";
            src = prev.fetchurl {
              url = "https://www.magewell.com/files/drivers/ProCaptureForLinux_${version}.tar.gz";
              sha256 = "sha256-sYwMVEAvYMKCn4DKQiCtnTxd1chMUd0atgswpC+CZ5g=";
            };
            meta = old.meta // {
              broken = false;
            };
          });
        }
      );

      # Prowler 5.12.3 in nixos-26.05 fails to build because python3.13-imageio
      # 2.37.2 fails two tests against pillow 13.0.0. mcp-nixos in nixos-26.05
      # fails to build python3.13-fastmcp 3.2.3 from source. Use the cached
      # unstable builds until nixos-26.05 caches the fixes.
      inherit (final.unstable) mcp-nixos;
      prowler = final.unstable.prowler.override {
        kingfisher = final.unstable.kingfisher.overrideAttrs (oldAttrs: {
          buildInputs = (oldAttrs.buildInputs or [ ]) ++ [ final.unstable.aws-lc ];
        });
      };

      # Determinate Nix 3.23 emits unknown activity and result types, which nom
      # 2.2.0 rejects with a ParseNixJSONMessageError. Apply the upstream fix
      # that handles unknown activity and result types gracefully. Remove this
      # override once a nom release that includes the fix reaches nixpkgs.
      # https://github.com/maralorn/nix-output-monitor/issues/320
      # https://github.com/maralorn/nix-output-monitor/pull/321
      nix-output-monitor = prev.nix-output-monitor.override {
        extraComposeFunctions = [
          (prev.haskell.lib.compose.appendPatch (
            prev.fetchpatch2 {
              url = "https://github.com/maralorn/nix-output-monitor/commit/d48ff7935da72a5a5764ee8c5358d38417b0f337.patch";
              relative = "nix-output-monitor";
              hash = "sha256-OVem8p/Q2MAo+fZk2MmqO8cBANDFRJQdtpd6ypUIdP0=";
            }
          ))
        ];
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
