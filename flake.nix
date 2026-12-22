{
  description = "Wimpy's NixOS, nix-darwin and Home Manager Configuration";
  inputs = {
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-darwin.url = "github:LnL7/nix-darwin/nix-darwin-26.11";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    # Shared transitive inputs; most flake-utils users depend on nix-systems/default.
    systems.url = "github:nix-systems/default";
    flake-utils.url = "github:numtide/flake-utils";
    flake-utils.inputs.systems.follows = "systems";
    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix";
    # Gufo serves the chat models on Strix Halo hosts. It keeps its own nixpkgs
    # fork for ROCm, so do not make it follow nixpkgs: gufo.cachix.org only has
    # binaries built against that fork. The freshener selects published stable tags.
    gufo.url = "github:gufo-org/gufo/v0.42.0";
    sidra.url = "github:wimpysworld/sidra/latest";
    jive-vocals.url = "github:linuxmatters/jive-vocals/latest";
    jive-encoder.url = "github:linuxmatters/jive-encoder/latest";
    jive-visualiser.url = "github:linuxmatters/jive-visualiser/latest";
    veila.url = "github:naurissteins/Veila/0.6.0";
    veila.inputs.nixpkgs.follows = "nixpkgs";
    lan-mouse.url = "github:feschber/lan-mouse/v0.11.0";
    lan-mouse.inputs.nixpkgs.follows = "nixpkgs";
    lan-mouse.inputs.rust-overlay.follows = "rust-overlay";
    handy.url = "github:cjpais/Handy/v0.10.3";
    handy.inputs.nixpkgs.follows = "nixpkgs";
    catppuccin.url = "github:catppuccin/nix/release-26.11";
    catppuccin.inputs.nixpkgs.follows = "nixpkgs";
    direnv-instant.url = "github:Mic92/direnv-instant";
    direnv-instant.inputs.nixpkgs.follows = "nixpkgs";
    direnv-instant.inputs.flake-parts.follows = "flake-parts";
    disko.url = "https://flakehub.com/f/nix-community/disko/1.13.0.tar.gz";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    kolide-launcher.url = "github:/kolide/nix-agent/main";
    kolide-launcher.inputs.flake-compat.follows = "determinate/nix/git-hooks-nix/flake-compat";
    kolide-launcher.inputs.nixpkgs.follows = "nixpkgs";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    nix-index-database.url = "github:Mic92/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";
    nix-flatpak.url = "https://flakehub.com/f/gmodena/nix-flatpak/0.7.0.tar.gz";
    nix-snapd.url = "github:nix-community/nix-snapd";
    nix-snapd.inputs.nixpkgs.follows = "nixpkgs";
    nix-snapd.inputs.flake-parts.follows = "flake-parts";
    nix-snapd.inputs.flake-compat.follows = "determinate/nix/git-hooks-nix/flake-compat";
    mac-app-util.url = "github:hraban/mac-app-util";
    mac-app-util.inputs.nixpkgs.follows = "nixpkgs-unstable";
    mac-app-util.inputs.cl-nix-lite.inputs.nixpkgs.follows = "nixpkgs-unstable";
    mac-app-util.inputs.cl-nix-lite.inputs.systems.follows = "systems";
    mac-app-util.inputs.cl-nix-lite.inputs.flake-parts.follows = "flake-parts";
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    tailor.url = "github:wimpysworld/tailor/latest";
    wonkey.url = "github:wimpysworld/WonKey/latest";
    xdg-override.url = "github:koiuo/xdg-override";
    xdg-override.inputs.nixpkgs.follows = "nixpkgs";
    xdg-override.inputs.flake-parts.follows = "flake-parts";
    # Keep wildcard FlakeHub inputs last because Dependabot misparses their URL suffixes.
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/*";
    fh.url = "https://flakehub.com/f/DeterminateSystems/fh/*";
  };
  outputs =
    {
      self,
      nixpkgs,
      ...
    }@inputs:
    let
      inherit (self) outputs;
      stateVersion = "26.05";
      darwinStateVersion = 7;
      users = builtins.fromTOML (builtins.readFile ./lib/registry-users.toml);
      systems = builtins.fromTOML (builtins.readFile ./lib/registry-systems.toml);

      builder = import ./lib {
        inherit
          inputs
          outputs
          stateVersion
          darwinStateVersion
          users
          ;
      };
    in
    {
      lib = builder // {
        assistantCatalogue = import ./home-manager/_mixins/agentic/assistants/catalogue.nix {
          inherit (nixpkgs) lib;
        };
      };

      nixosConfigurations = builder.mkAllNixos systems;
      darwinConfigurations = builder.mkAllDarwin systems;
      homeConfigurations = builder.mkAllHomes systems;

      overlays = import ./overlays { inherit inputs; };
      nixosModules = import ./modules/nixos;

      packages = builder.mkPackages {
        inherit (self) overlays;
        localPackagesPath = ./pkgs;
        linuxOnlyFlakeInputs = {
          inherit (inputs)
            sidra
            ;
        };
      };

      checks = builder.forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          includeHostConfigurations = system == "x86_64-linux";
          llamaServer = ./nixos/_mixins/server/llama-server;
          # Building the check forces the test's assertions.
          mkEvalCheck =
            name: result:
            pkgs.runCommand name { } (
              assert result;
              "touch $out"
            );
        in
        nixpkgs.lib.optionalAttrs includeHostConfigurations {
          # The module test evaluates its assertions while forcing the
          # returned autostart derivation, so building this check runs it.
          reframe = import ./nixos/_mixins/server/reframe/tests/module-test.nix {
            flake = self;
            homeFlake = self;
            inherit (nixpkgs) lib;
          };
          llama-server-model-downloads = mkEvalCheck "llama-server-model-downloads" (
            import (llamaServer + "/tests/model-downloads-test.nix") { inherit (nixpkgs) lib; }
          );
          llama-server-model-policy = mkEvalCheck "llama-server-model-policy" (
            import (llamaServer + "/tests/model-policy-test.nix") { inherit (nixpkgs) lib; }
          );
          llama-server-preseed-integration = mkEvalCheck "llama-server-preseed-integration" (
            import (llamaServer + "/tests/preseed-integration-test.nix") { inherit (nixpkgs) lib; }
          );
          llama-server-preseed-module = mkEvalCheck "llama-server-preseed-module" (
            import (llamaServer + "/tests/preseed-module-test.nix") { inherit (nixpkgs) lib; }
          );
          llama-server-preseed-service = mkEvalCheck "llama-server-preseed-service" (
            import (llamaServer + "/tests/preseed-service-test.nix") { flake = self; }
          );
          llama-server-swap-service = mkEvalCheck "llama-server-swap-service" (
            import (llamaServer + "/tests/swap-service-test.nix") {
              flake = self;
              inherit (nixpkgs) lib;
            }
          );
          llama-server-preseed-models =
            pkgs.runCommand "llama-server-preseed-models"
              {
                nativeBuildInputs = with pkgs; [
                  findutils
                  gnugrep
                  jq
                ];
              }
              ''
                bash ${llamaServer}/tests/preseed-models-test.sh
                touch "$out"
              '';
          librechat-code-sandbox-vm = import ./nixos/_mixins/server/librechat/tests/sandbox-vm-test.nix {
            inherit pkgs;
          };
          moltis-tools = import ./lib/tests/moltis-tools.nix {
            inherit (nixpkgs) lib;
            inherit pkgs;
            inherit (self) homeConfigurations;
          };
          private-matrix = import ./lib/tests/private-matrix.nix {
            inherit (nixpkgs) lib;
            inherit pkgs;
            inherit (self) nixosConfigurations homeConfigurations;
          };
          pi-extension-delivery = import ./lib/tests/pi-extension-delivery.nix {
            inherit pkgs;
            homeFiles = self.homeConfigurations."martin@zannah".config.home-files;
            piPackage = (inputs.llm-agents.packages.${system}.pi.override { useBun = false; }).overrideAttrs {
              dontNpmPrune = true;
            };
          };
          wayland-compositors = import ./lib/tests/wayland-compositors.nix {
            inherit (nixpkgs) lib;
            inherit pkgs;
            enableHostIntegration = true;
            inherit (self) nixosConfigurations;
            inherit (self) homeConfigurations;
          };
        }
        // {
          assistant-catalogue = pkgs.runCommand "assistant-catalogue" { } (
            nixpkgs.lib.concatMapStrings
              (kind: ''
                ${pkgs.diffutils}/bin/diff -u ${./home-manager/_mixins/agentic/assistants + "/${kind}/README.md"} \
                  ${pkgs.writeText "assistant-${kind}.md" self.lib.assistantCatalogue."${kind}Markdown"}
              '')
              [
                "commands"
                "agents"
                "skills"
              ]
            + ''
              touch "$out"
            ''
          );
          agent-guard = import ./lib/tests/agent-guard.nix {
            inherit (nixpkgs) lib;
            inherit pkgs;
          };
          compositor-query = import ./lib/tests/compositor-query.nix {
            inherit pkgs;
          };
          communication-rules-hooks = import ./lib/tests/communication-rules-hooks.nix {
            inherit (nixpkgs) lib;
            inherit pkgs;
          };
          export-agentic-dots = self.packages.${system}.export-agentic-dots.tests;
          merge-companion = pkgs.runCommand "merge-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_merge_companion.py
            touch "$out"
          '';
          review-companion = pkgs.runCommand "review-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_review_companion.py
            touch "$out"
          '';
          diagram-profiles = pkgs.runCommand "diagram-profiles" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/assistants}/tests/test_diagram_profiles.py
            touch "$out"
          '';
          linear-companion = pkgs.runCommand "linear-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_linear_companion.py
            touch "$out"
          '';
          contribution-companion = pkgs.runCommand "contribution-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_contribution_companion.py
            touch "$out"
          '';
          release-companion = pkgs.runCommand "release-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_release_companion.py
            touch "$out"
          '';
          tombstone-companion = pkgs.runCommand "tombstone-companion" { } ''
            PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${./home-manager/_mixins/agentic/companion}/test_tombstone_companion.py
            touch "$out"
          '';
          gh-code-scanning-dismiss = import ./lib/tests/gh-code-scanning-dismiss.nix {
            inherit pkgs;
          };
          mango-pinned-watch = import ./lib/tests/mango-pinned-watch.nix {
            inherit pkgs;
          };
          # Runs the ReGreet output setup fixture tests against fake
          # wlr-randr and ReGreet programs. The tests read the registry.
          regreet-output-setup =
            let
              source = nixpkgs.lib.fileset.toSource {
                root = ./.;
                fileset = nixpkgs.lib.fileset.unions [
                  ./lib/registry-systems.toml
                  ./nixos/_mixins/desktop/greeters/regreet-output-setup
                ];
              };
            in
            pkgs.runCommand "regreet-output-setup" { } ''
              export PATH=${
                nixpkgs.lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  pkgs.jq
                ]
              }
              ${pkgs.python3}/bin/python3 ${source}/nixos/_mixins/desktop/greeters/regreet-output-setup/tests/test-startup.py -v
              touch "$out"
            '';
          wayland-session-lifecycle = import ./lib/tests/wayland-session-lifecycle.nix {
            inherit pkgs;
          };
        }
      );

      formatter = builder.forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        pkgs.writeShellApplication {
          name = "nix-config-formatter";
          runtimeInputs = with pkgs; [
            deadnix
            nixfmt
            nixfmt-tree
            statix
          ];
          # Keep this in lockstep with the `format` recipe in the justfile.
          # `--no-lambda-pattern-names` stops deadnix stripping function
          # arguments whose call sites it cannot see, which breaks strict
          # `{ }:` patterns such as `mkCatppuccinPalette`.
          text = ''
            if [ "$#" -eq 0 ]; then
              deadnix --no-lambda-pattern-names --edit .
              statix fix .
              exec treefmt
            fi

            deadnix --no-lambda-pattern-names --edit "$@"
            for target in "$@"; do
              statix fix "$target"
            done
            exec nixfmt "$@"
          '';
        }
      );

      devShells = builder.mkDevShells {
        inherit (self) overlays;
        shellPackages =
          p: with p; [
            deadnix
            direnv
            file
            git
            home-manager
            jq
            just
            (runCommand "mcp-nixos-bin" { }
              "mkdir -p $out/bin && ln -s ${nixpkgs.lib.getExe mcp-nixos} $out/bin/mcp-nixos"
            )
            nh
            nixfmt-tree
            nixfmt
            nix-output-monitor
            nodejs
            openssh
            opentofu
            sops
            sqlite
            statix
            taplo
            zstd
          ];
        extraFlakeInputs = with inputs; [
          determinate
          disko
          fh
        ];
      };
    };
}
