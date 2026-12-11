{
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  isInference = noughtyLib.hostHasTag "inference";
  isStrixHalo = noughtyLib.hostHasTag "strix-halo";
  accel = host.gpu.compute.acceleration;
  listenPort = 8080;

  llamaPackage =
    if accel == "cuda" then
      pkgs.llama-cpp.override {
        cudaSupport = true;
        rocmSupport = false;
      }
    else if accel == "rocm" then
      pkgs.llama-cpp.override {
        rocmSupport = true;
        cudaSupport = false;
      }
    else if accel == "vulkan" then
      pkgs.llama-cpp.override { vulkanSupport = true; }
    else
      pkgs.llama-cpp;
  llamaServer = lib.getExe' llamaPackage "llama-server";
  gufo = lib.getExe' inputs.gufo.packages.${pkgs.stdenv.hostPlatform.system}.default "gufo";

  runtime = import ./runtime.nix { inherit lib; };
  selectedRuntime = runtime.mkRuntime {
    acceleration = accel;
    hostVramGiB = host.gpu.compute.vram or 0;
    strixHalo = isStrixHalo;
  };

  embeddingMembers = lib.mapAttrsToList (_role: model: model.publicName) (
    lib.filterAttrs (_role: model: model.isEmbedding) selectedRuntime.selectedRuntimeModels
  );

  generationMembers = lib.mapAttrsToList (_role: model: model.publicName) (
    lib.filterAttrs (_role: model: !model.isEmbedding) selectedRuntime.selectedRuntimeModels
  );

  # Each launcher resolves the model and projector paths in the Hugging Face
  # cache, then runs execText.
  mkLauncher =
    name: execText:
    pkgs.writeShellApplication {
      inherit name;
      text = ''
        snapshotRoot="$1"
        revision="$2"
        primaryPath="$3"
        server="$4"
        port="$5"
        shift 5
        projectorRelativePath=""
        if [[ "''${1:-}" == --mmproj ]]; then
          projectorRelativePath="$2"
          shift 2
        fi

        if [[ "$revision" != '*' ]]; then
          modelPath="$snapshotRoot/$revision/$primaryPath"
        else
          mainRevision=""
          mainRef="$snapshotRoot/../refs/main"
          if [[ -f "$mainRef" && -r "$mainRef" ]]; then
            mainRevision="$(<"$mainRef")" || mainRevision=""
          fi
          shopt -s nullglob
          modelPathMatches=()
          for candidate in "$snapshotRoot"/*/"$primaryPath"; do
            snapshotPath="''${candidate%/"$primaryPath"}"
            if [[ ! -f "$candidate" ||
              ( -n "$projectorRelativePath" && ! -f "$snapshotPath/$projectorRelativePath" ) ]]; then
              continue
            fi
            if [[ "$snapshotPath" == "$snapshotRoot/$mainRevision" ]]; then
              modelPathMatches=("$candidate")
              break
            fi
            modelPathMatches+=("$candidate")
          done
          if [[ "''${#modelPathMatches[@]}" -ne 1 ]]; then
            printf 'Error: expected one model path for pattern %s (projector: %s), got %s\n' \
              "$snapshotRoot/*/$primaryPath" "''${projectorRelativePath:-none}" "''${#modelPathMatches[@]}" >&2
            exit 1
          fi
          modelPath="''${modelPathMatches[0]}"
        fi

        if [[ ! -f "$modelPath" ]]; then
          printf 'Error: model file is missing: %s\n' "$modelPath" >&2
          exit 1
        fi

        if [[ -n "$projectorRelativePath" ]]; then
          projectorPath="''${modelPath%/"$primaryPath"}/$projectorRelativePath"
          if [[ ! -f "$projectorPath" ]]; then
            printf 'Error: projector file is missing: %s\n' "$projectorPath" >&2
            exit 1
          fi
          set -- --mmproj "$projectorPath" "$@"
        fi

      ''
      + execText;
    };

  launchLlamaServer = mkLauncher "llama-server-launch" ''
    # Keep the snapshot path so llama.cpp can find sibling shards.
    exec "$server" --port "$port" -m "$modelPath" "$@"
  '';

  # The cmd passes Gufo's server options, then the llm modality, then its model
  # options. Gufo has no authentication, so the cmd binds 127.0.0.1.
  launchGufo = mkLauncher "gufo-launch" ''
    projectorArgs=()
    if [[ "''${1:-}" == --mmproj ]]; then
      projectorArgs=("$1" "$2")
      shift 2
    fi
    # Keep the snapshot path so Gufo can find sibling shards.
    exec "$server" serve --port "$port" "$@" --model "$modelPath" "''${projectorArgs[@]}"
  '';

  gufoArgs =
    model:
    [
      "--host"
      "127.0.0.1"
      "--sessions"
      (toString model.gufo.sessions)
      "llm"
      "--served-model-name"
      model.publicName
      "--context"
      (toString model.gufo.context)
      "--speculative"
      model.gufo.speculative
    ]
    ++ lib.optionals (model.gufoDrafterPath != null) [
      "--dflash-model"
      model.gufoDrafterPath
    ]
    ++ lib.optionals (model.generation != null) (
      [
        "--temperature"
        (toString model.generation.temperature)
        "--top-p"
        (toString model.generation.topP)
        "--top-k"
        (toString model.generation.topK)
        "--repeat-penalty"
        (toString model.generation.repetitionPenalty)
      ]
      ++ lib.optionals (model.generation ? minP) [
        "--min-p"
        (toString model.generation.minP)
      ]
      ++ lib.optionals (model.generation ? presencePenalty) [
        "--presence-penalty"
        (toString model.generation.presencePenalty)
      ]
    )
    ++ lib.optionals (model.reasoning != null) [
      "--think"
      model.reasoning
    ]
    ++ lib.optionals (model.reasoningEffort != null) [
      "--reasoning-effort"
      model.reasoningEffort
    ];

  mkModelConfig =
    model:
    let
      inherit (model.download) projectorPath;
      isGufo = model.engine == "gufo";
      modelArgs =
        lib.optionals (projectorPath != null) [
          "--mmproj"
          projectorPath
        ]
        ++ (if isGufo then gufoArgs model else model.runtimeArgs);
    in
    {
      cmd = ''
        ${
          lib.escapeShellArgs [
            (lib.getExe (if isGufo then launchGufo else launchLlamaServer))
            "${model.repoCacheDirectory}/snapshots"
            (if model.revision == null then "*" else model.revision)
            model.primaryPath
            (if isGufo then gufo else llamaServer)
          ]
        } ''${PORT} ${lib.escapeShellArgs modelArgs}
      '';
      metadata = {
        inherit (model)
          hfRepo
          modelRef
          role
          ;
      };
      name = model.publicName;
    }
    // lib.optionalAttrs isGufo {
      checkEndpoint = "/ready";
      useModelName = model.publicName;
    };

  llamaSwapModels = builtins.listToAttrs (
    lib.mapAttrsToList (_role: model: {
      name = model.publicName;
      value = mkModelConfig model;
    }) selectedRuntime.selectedRuntimeModels
  );

  llamaSwapSettings = {
    globalTTL = 0;
    healthCheckTimeout = 500;
    models = llamaSwapModels;
    startPort = 10001;
    groups =
      (lib.optionalAttrs (embeddingMembers != [ ]) {
        embedding = {
          exclusive = false;
          members = embeddingMembers;
          swap = false;
        };
      })
      // (lib.optionalAttrs (generationMembers != [ ]) {
        generation = {
          exclusive = false;
          members = generationMembers;
          swap = true;
        };
      });
  };

in
{
  config = lib.mkIf isInference {
    # Only gufo.cachix.org has Gufo and its ROCm closure prebuilt.
    nix.settings = lib.mkIf isStrixHalo {
      extra-substituters = [ "https://gufo.cachix.org" ];
      extra-trusted-public-keys = [
        "gufo.cachix.org-1:rfZe3n4lHINgyoACKzs5EthIZmBNvEyCCtufUpth0PE="
      ];
    };

    environment.systemPackages = [
      llamaPackage
      pkgs.llama-swap
    ];

    services.llama-swap = {
      enable = true;
      # Bind all interfaces while keeping openFirewall = false so Tailscale
      # peers (trustedInterfaces) can reach llama-swap and LAN stays blocked.
      listenAddress = "0.0.0.0";
      openFirewall = false;
      package = pkgs.llama-swap;
      port = listenPort;
      settings = llamaSwapSettings;
    };

    # Browsers force HTTPS for every ts.net name, so the Homepage link to the
    # web UI needs an HTTPS site. Only the tailnet reaches it. The port avoids
    # 18080, which benchmark-models binds on loopback.
    services.caddy.virtualHosts."${host.name}.${config.noughty.network.tailNet}:18443" =
      lib.mkIf config.services.tailscale.enable
        {
          extraConfig = ''
            tls {
              get_certificate tailscale
            }
            route {
              @notTailscale {
                not remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
              }
              respond @notTailscale 403

              reverse_proxy 127.0.0.1:${toString listenPort}
            }
          '';
          logFormat = ''
            output file /var/log/caddy/tailscale.log
          '';
        };

    systemd.services.llama-swap = {
      requires = [ "llama-models-preseed.service" ];
      after = [ "llama-models-preseed.service" ];
      environment = {
        HOME = "%S/llama-swap";
        TMPDIR = "%t/llama-swap";
        XDG_CONFIG_HOME = "%S/llama-swap";
        XDG_DATA_HOME = "%S/llama-swap";
      }
      // lib.optionalAttrs (accel == "vulkan") {
        LD_LIBRARY_PATH = "/run/opengl-driver/lib:/run/opengl-driver-32/lib";
        XDG_DATA_DIRS = "/run/opengl-driver/share:/run/opengl-driver-32/share";
      };
      serviceConfig = {
        CacheDirectory = "llama-swap";
        RuntimeDirectory = "llama-swap";
        StateDirectory = "llama-swap";
        SupplementaryGroups = [
          "render"
          "video"
        ];
      }
      # Gufo runs as a child of llama-swap and locks model memory.
      // lib.optionalAttrs isStrixHalo {
        LimitMEMLOCK = "infinity";
      };
    };
  };
}
