# Gate: the flake check checks.x86_64-linux.llama-server-preseed-service runs this test.
{ flake }:
let
  inherit (flake.inputs) nixpkgs;

  evalFor =
    hostTags: hostVramGiB:
    nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ../../../../../lib/noughty
        {
          nixpkgs.overlays = with flake.overlays; [
            modifiedPackages
            unstablePackages
          ];
          system.stateVersion = "25.11";
          noughty.host = {
            name = "testhost";
            kind = "computer";
            platform = "x86_64-linux";
            gpu.compute.vram = hostVramGiB;
            tags = hostTags;
          };
        }
        ../preseed.nix
      ];
    };

  inferenceEval = evalFor [ "inference" ] 96;
  nonInferenceEval = evalFor [ ] 96;
  service = inferenceEval.config.systemd.services.llama-models-preseed;
  assertionMessages = map (assertion: assertion.message) inferenceEval.config.assertions;
in
assert inferenceEval.config.systemd.services ? llama-models-preseed;
assert !(nonInferenceEval.config.systemd.services ? llama-models-preseed);
assert service.serviceConfig.Type == "exec";
assert service.serviceConfig.User == "root";
assert service.serviceConfig.Restart == "on-failure";
assert service.serviceConfig.RestartSec == "30s";
assert builtins.elem "network-online.target" service.after;
assert builtins.elem "network-online.target" service.wants;
assert !(builtins.elem "llama-server.service" service.after);
assert builtins.elem "llama-swap.service" service.before;
assert builtins.elem "llama-swap.service" service.requiredBy;
assert service.environment.LLAMA_PRESEED_CACHE_ROOT == "/var/lib/llama-models/huggingface";
assert service.environment.HF_HOME == "/var/lib/llama-models/huggingface";
assert service.environment.HF_HUB_CACHE == "/var/lib/llama-models/huggingface/hub";
assert builtins.elem "llama-server preseed requires a non-empty selected model set."
  assertionMessages;
assert builtins.elem
  "llama-server inference hosts require at least 16 GiB of configured compute VRAM."
  assertionMessages;
true
