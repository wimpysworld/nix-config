# Gate: the flake check checks.x86_64-linux.llama-server-swap-service runs this test.
{ lib, flake }:
let
  inherit (flake.inputs) nixpkgs;
  runtime = import ../runtime.nix { inherit lib; };

  evalFor =
    {
      hostTags,
      hostVramGiB,
      acceleration ? null,
    }:
    nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit (flake) inputs; };
      modules = [
        ../../../../../lib/noughty
        {
          nixpkgs.overlays = builtins.attrValues flake.overlays;
          system.stateVersion = "25.11";
          noughty.host = {
            name = "testhost";
            kind = "computer";
            platform = "x86_64-linux";
            gpu.compute = {
              inherit acceleration;
              vram = hostVramGiB;
            };
            tags = hostTags;
          };
        }
        ../default.nix
      ];
    };

  inferenceEval = evalFor {
    acceleration = "vulkan";
    hostTags = [ "inference" ];
    hostVramGiB = 96;
  };

  strixHaloEval = evalFor {
    acceleration = "vulkan";
    hostTags = [
      "inference"
      "strix-halo"
    ];
    hostVramGiB = 96;
  };

  nonInferenceEval = evalFor {
    acceleration = "vulkan";
    hostTags = [ ];
    hostVramGiB = 96;
  };

  service = inferenceEval.config.systemd.services.llama-swap;
  swapConfig = inferenceEval.config.services.llama-swap;
  inherit (swapConfig.settings) models;
  strixHaloModels = strixHaloEval.config.services.llama-swap.settings.models;
  gufoModels = map (name: strixHaloModels.${name}) [
    "inkling-2-mini"
    "qwen3.8-27b"
    "qwen4-35b-a3b"
  ];
  gufo = builtins.unsafeDiscardStringContext (
    lib.getExe' flake.inputs.gufo.packages.x86_64-linux.default "gufo"
  );
  gufoRuntimeModels = lib.filter (model: model.engine == "gufo") (
    lib.attrValues
      (runtime.mkRuntime {
        acceleration = "vulkan";
        hostVramGiB = 96;
        strixHalo = true;
      }).selectedRuntimeModels
  );
in
assert inferenceEval.config.systemd.services ? llama-swap;
assert inferenceEval.config.systemd.services ? llama-models-preseed;
assert !(nonInferenceEval.config.systemd.services ? llama-swap);
assert swapConfig.listenAddress == "0.0.0.0";
assert !swapConfig.openFirewall;
assert lib.all (
  model: (lib.hasInfix " --mmproj " model.cmd) == (model.metadata.role != "embedding")
) (lib.attrValues models);
assert lib.all (
  model: (lib.hasInfix "--batch-size" model.cmd) == (model.metadata.role == "embedding")
) (lib.attrValues models);
assert lib.all (model: lib.hasInfix " ${gufo} " model.cmd) gufoModels;
assert lib.all (model: lib.hasInfix " --host 127.0.0.1 " model.cmd) gufoModels;
assert lib.all (model: lib.hasInfix " --served-model-name ${model.name} " model.cmd) gufoModels;
assert lib.all (
  model: model.useModelName == model.name && model.checkEndpoint == "/ready"
) gufoModels;
# Gufo ignores the llama.cpp flags, so it needs the sampler and reasoning
# effort as its own options.
assert lib.any (model: model.generation != null) gufoRuntimeModels;
assert lib.all (
  model:
  let
    inherit (strixHaloModels.${model.publicName}) cmd;
  in
  (model.generation == null || lib.hasInfix " --temperature " cmd)
  && (model.reasoningEffort == null || lib.hasInfix " --reasoning-effort " cmd)
) gufoRuntimeModels;
assert builtins.elem "llama-models-preseed.service" service.requires;
assert builtins.elem "llama-models-preseed.service" service.after;
true
