{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.noughty) host;
  name = builtins.baseNameOf (builtins.toString ./.);
  inherit (host.gpu.compute) vendor;
  isInference = builtins.elem "inference" host.tags;
  isStrixHalo = builtins.elem "strix-halo" host.tags;

  inherit (import ../../../../nixos/_mixins/server/llama-server/runtime.nix { inherit lib; })
    defaultCacheRoot
    mkRuntime
    ;
  hostVramGiB = host.gpu.compute.vram or 0;
  hostRuntime = mkRuntime { inherit hostVramGiB; };
  matchingTiers = lib.filter (tier: tier.minVramGiB <= hostVramGiB) hostRuntime.modelTiers;
  benchmarkTiers = if matchingTiers != [ ] then matchingTiers else [ hostRuntime.selectedModelTier ];
  tierRuntimeModels =
    tier:
    let
      inherit (mkRuntime { hostVramGiB = tier.minVramGiB; }) selectedRuntimeModels;
    in
    map (role: selectedRuntimeModels.${role}) (
      lib.filter (role: selectedRuntimeModels ? ${role}) [
        "moe"
        "dense"
      ]
    );
  # Walk tiers descending and keep the first entry per publicName so each host
  # benchmarks all lower-tier models at the highest fitting quantisation.
  suiteModels = lib.foldl' (
    acc: model:
    if lib.any (existing: existing.publicName == model.publicName) acc then acc else acc ++ [ model ]
  ) [ ] (lib.concatMap tierRuntimeModels benchmarkTiers);
  suiteModelNames = map (model: model.publicName) suiteModels;
  models = builtins.listToAttrs (map (model: lib.nameValuePair model.publicName model) suiteModels);
  profiles = lib.mapAttrs (
    _: model:
    let
      inherit (model) generation;
    in
    {
      inherit (model)
        microBatchSize
        mtpDraftTokens
        reasoning
        reasoningEffort
        ;
      supportsMtp = model.supportsMtp or false;
      sampling = lib.filterAttrs (_: value: value != null) {
        inherit (generation) temperature;
        top_k = generation.topK;
        top_p = generation.topP;
        min_p = generation.minP or null;
        repeat_penalty = generation.repetitionPenalty;
        presence_penalty = generation.presencePenalty or null;
      };
    }
    // lib.optionalAttrs (model ? resolvedPrimaryPathPattern) {
      snapshot = lib.removePrefix "${defaultCacheRoot}/" model.resolvedPrimaryPathPattern;
      inherit (model.download)
        downloadPaths
        hfRepo
        primaryPath
        projectorPath
        revision
        ;
    }
  ) models;

  backends =
    if vendor == "nvidia" then
      [ "cuda" ]
    else if vendor == "amd" then
      [
        "vulkan"
        "rocm"
      ]
    else if host.gpu.compute.acceleration == "vulkan" then
      [ "vulkan" ]
    else
      [ ];

  backendEnv = lib.concatMapStrings (
    backend:
    let
      llamaCpp = pkgs.llama-cpp.override (
        {
          cudaSupport = backend == "cuda";
          rocmSupport = backend == "rocm";
          vulkanSupport = backend == "vulkan";
        }
        // lib.optionalAttrs (backend == "rocm" && isStrixHalo) {
          rocmGpuTargets = [ "gfx1151" ];
        }
      );
      ollama = pkgs."ollama-${backend}";
      prefix = "BENCHMARK_MODELS_${lib.toUpper backend}";
    in
    ''
      export ${prefix}_SERVER=${lib.escapeShellArg "${llamaCpp}/bin/llama-server"}
      export ${prefix}_OLLAMA=${lib.escapeShellArg "${ollama}/bin/ollama"}
    ''
  ) backends;

  # Gufo runs the weights and drafters that the llama-server preseed carries for
  # Strix Halo hosts. A model joins the Gufo suite when it has a DFlash2 drafter.
  gufoDownloads =
    (mkRuntime {
      inherit hostVramGiB;
      strixHalo = true;
    }).selectedModelDownloads;
  gufoFiles = builtins.listToAttrs (
    map (
      download:
      lib.nameValuePair download.publicName {
        inherit (download)
          downloadPaths
          hfRepo
          primaryPath
          revision
          ;
        snapshot = "hub/models--${lib.replaceStrings [ "/" ] [ "--" ] download.hfRepo}/snapshots/${
          if download.revision == null then "*" else download.revision
        }/${download.primaryPath}";
        projectorPath = lib.findFirst (
          path: lib.hasPrefix "mmproj" (builtins.baseNameOf path)
        ) null download.downloadPaths;
      }
    ) gufoDownloads
  );
  gufoSuite = map (lib.removeSuffix "-dflash2") (
    lib.filter (lib.hasSuffix "-dflash2") (map (download: download.publicName) gufoDownloads)
  );
  gufoEnv = lib.optionalString isStrixHalo ''
    export BENCHMARK_MODELS_GUFO=${lib.escapeShellArg "${inputs.gufo.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/gufo"}
    export BENCHMARK_MODELS_GUFO_FILES=${lib.escapeShellArg (builtins.toJSON gufoFiles)}
    export BENCHMARK_MODELS_GUFO_SUITE=${lib.escapeShellArg (lib.concatStringsSep " " gufoSuite)}
  '';

  benchmarkEnv = ''
    BENCHMARK_COMPARISON_SCRIPT=${./focused.py}
    export BENCHMARK_MODELS_BACKENDS=${lib.escapeShellArg (lib.concatStringsSep " " backends)}
    export BENCHMARK_MODELS_PRESEED_CACHE=${lib.escapeShellArg defaultCacheRoot}
    export BENCHMARK_MODELS_PROFILES=${lib.escapeShellArg (builtins.toJSON profiles)}
    export BENCHMARK_MODELS_SUITE=${lib.escapeShellArg (lib.concatStringsSep " " suiteModelNames)}
  ''
  + backendEnv
  + gufoEnv;

  shellApplication = pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gawk
      jq
      python3
      huggingface-cli
    ];
    text = benchmarkEnv + builtins.readFile ./${name}.sh;
    derivationArgs.postCheck = ''
      ${pkgs.python3}/bin/python3 ${./test-focused.py} ${./focused.py}
    '';
  };

  shellApplicationAll = pkgs.writeShellApplication {
    name = "${name}-all";
    runtimeInputs = with pkgs; [
      huggingface-cli
      python3
    ];
    text = benchmarkEnv + builtins.readFile ./benchmark-models-all.sh;
  };
in
lib.mkIf (host.is.linux && isInference) {
  home.packages = [
    shellApplication
    shellApplicationAll
  ];
}
