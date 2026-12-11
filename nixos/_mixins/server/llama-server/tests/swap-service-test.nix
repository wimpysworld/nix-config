# Gate: the flake check checks.x86_64-linux.llama-server-swap-service runs this test.
{ lib, flake }:
let
  inherit (flake.inputs) nixpkgs;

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

  vram22Eval = evalFor {
    acceleration = "cuda";
    hostTags = [ "inference" ];
    hostVramGiB = 22;
  };

  vram16Eval = evalFor {
    acceleration = "cuda";
    hostTags = [ "inference" ];
    hostVramGiB = 16;
  };

  service = inferenceEval.config.systemd.services.llama-swap;
  swapConfig = inferenceEval.config.services.llama-swap;
  inherit (swapConfig.settings) models;
  vram22Models = vram22Eval.config.services.llama-swap.settings.models;
  vram16Models = vram16Eval.config.services.llama-swap.settings.models;
  revanModels = flake.nixosConfigurations.revan.config.services.llama-swap.settings.models;
  maulModels = flake.nixosConfigurations.maul.config.services.llama-swap.settings.models;
  strixHaloModels = strixHaloEval.config.services.llama-swap.settings.models;
  gufoModels = map (name: strixHaloModels.${name}) [
    "inkling-2-mini"
    "qwen3.8-27b"
    "qwen4-35b-a3b"
  ];
  gufo = builtins.unsafeDiscardStringContext (
    lib.getExe' flake.inputs.gufo.packages.x86_64-linux.default "gufo"
  );
  package = inferenceEval.pkgs.llama-cpp.override { vulkanSupport = true; };
  server = builtins.unsafeDiscardStringContext (lib.getExe' package "llama-server");
  groupNames = builtins.attrNames swapConfig.settings.groups;
in
assert inferenceEval.config.systemd.services ? llama-swap;
assert inferenceEval.config.systemd.services ? llama-models-preseed;
assert !(nonInferenceEval.config.systemd.services ? llama-swap);
assert swapConfig.enable;
assert swapConfig.listenAddress == "0.0.0.0";
assert !swapConfig.openFirewall;
assert swapConfig.package == inferenceEval.pkgs.llama-swap;
assert swapConfig.port == 8080;
assert service.serviceConfig.Type == "exec";
assert service.serviceConfig.DynamicUser;
assert service.serviceConfig.Restart == "on-failure";
assert service.serviceConfig.RestartSec == 3;
assert service.serviceConfig.CacheDirectory == "llama-swap";
assert service.serviceConfig.RuntimeDirectory == "llama-swap";
assert service.serviceConfig.StateDirectory == "llama-swap";
assert builtins.elem "network.target" service.after;
assert lib.hasInfix "--listen=${swapConfig.listenAddress}:${toString swapConfig.port}"
  service.serviceConfig.ExecStart;
assert service.environment.HOME == "%S/llama-swap";
assert service.environment.TMPDIR == "%t/llama-swap";
assert service.environment.XDG_CONFIG_HOME == "%S/llama-swap";
assert service.environment.XDG_DATA_HOME == "%S/llama-swap";
assert service.environment.LD_LIBRARY_PATH == "/run/opengl-driver/lib:/run/opengl-driver-32/lib";
assert service.environment.XDG_DATA_DIRS == "/run/opengl-driver/share:/run/opengl-driver-32/share";
assert builtins.elem inferenceEval.pkgs.llama-swap inferenceEval.config.environment.systemPackages;
assert builtins.elem package inferenceEval.config.environment.systemPackages;
assert lib.all (model: lib.hasInfix server model.cmd) (lib.attrValues models);
assert lib.hasInfix "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf" models."qwen4-35b-a3b".cmd;
assert lib.all (
  model: (lib.hasInfix " --mmproj " model.cmd) == (model.metadata.role != "embedding")
) (lib.attrValues models);
assert lib.hasInfix "--batch-size 8192 --ubatch-size 8192" models."qwen3-embedding-0.6b".cmd;
assert lib.all (
  model: (lib.hasInfix "--batch-size" model.cmd) == (model.metadata.role == "embedding")
) (lib.attrValues models);
assert vram22Models ? "mellum2.1-12b";
assert vram16Models ? "mellum2.1-12b";
assert lib.hasInfix "Mellum2.1-12B-A2.5B-Thinking-Q8_0.gguf" vram22Models."mellum2.1-12b".cmd;
assert lib.hasInfix "Mellum2.1-12B-A2.5B-Thinking-Q6_K.gguf" vram16Models."mellum2.1-12b".cmd;
assert !(lib.hasInfix " --mmproj " vram22Models."mellum2.1-12b".cmd);
assert !(lib.hasInfix " --mmproj " vram16Models."mellum2.1-12b".cmd);
assert !(lib.hasInfix "--spec-type" vram22Models."mellum2.1-12b".cmd);
assert !(lib.hasInfix "--spec-type" vram16Models."mellum2.1-12b".cmd);
assert lib.hasInfix " --mmproj " vram22Models."qwen3.5-9b".cmd;
assert lib.hasInfix " --mmproj " vram16Models."qwen3.5-9b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift --spec-type draft-mtp --spec-draft-n-max 4"
  vram22Models."qwen3.5-9b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift --spec-type draft-mtp --spec-draft-n-max 4"
  vram16Models."qwen3.5-9b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift" models."qwen3.8-27b".cmd;
assert lib.hasInfix "--spec-type draft-mtp --spec-draft-n-max 3" models."qwen3.8-27b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift" models."qwen4-35b-a3b".cmd;
assert lib.hasInfix "--spec-type draft-mtp --spec-draft-n-max 2" models."qwen4-35b-a3b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift --spec-type draft-mtp --spec-draft-n-max 4"
  revanModels."qwen3.5-9b".cmd;
assert lib.hasInfix "--parallel 1 --no-context-shift --spec-type draft-mtp --spec-draft-n-max 4"
  maulModels."qwen3.5-9b".cmd;
assert !(lib.hasInfix "--spec-type" revanModels."mellum2.1-12b".cmd);
assert !(lib.hasInfix "--spec-type" maulModels."mellum2.1-12b".cmd);
assert lib.all (model: lib.hasInfix " ${gufo} " model.cmd) gufoModels;
assert lib.all (model: lib.hasInfix " --host 127.0.0.1 " model.cmd) gufoModels;
assert lib.all (model: lib.hasInfix " --served-model-name ${model.name} " model.cmd) gufoModels;
assert lib.all (
  model: model.useModelName == model.name && model.checkEndpoint == "/ready"
) gufoModels;
assert
  lib.hasInfix " --temperature 1.000000 --top-p 0.950000 --top-k 20 "
    strixHaloModels."qwen3.8-27b".cmd
  && lib.hasInfix " --reasoning-effort medium" strixHaloModels."qwen3.8-27b".cmd;
assert lib.hasInfix server strixHaloModels."qwen3-embedding-0.6b".cmd;
assert strixHaloEval.config.systemd.services.llama-swap.serviceConfig.LimitMEMLOCK == "infinity";
assert strixHaloModels ? "inkling-2-mini" && !(models ? "inkling-2-mini");
assert builtins.elem "embedding" groupNames;
assert builtins.elem "generation" groupNames;
assert builtins.elem "llama-models-preseed.service" service.requires;
assert builtins.elem "llama-models-preseed.service" service.after;
assert !(nonInferenceEval.config.systemd.services.llama-swap.environment or { } ? HOME);
assert !(nonInferenceEval.config.systemd.services.llama-swap.environment or { } ? XDG_DATA_DIRS);
true
