# Eval-time suite for the llama-server model policy and its runtime wiring.
# It checks tier boundaries, model shapes, and download metadata without
# evaluating a host configuration.
# Gate: the flake check checks.x86_64-linux.llama-server-model-policy runs this test.
{ lib }:
let
  modelPolicy = import ../model-policy.nix { inherit lib; };
  runtime = import ../runtime.nix { inherit lib; };

  inherit (modelPolicy) modelMatrix modelTiers;
  qwen35Tiers = [
    modelMatrix.vram22
    modelMatrix.vram16
  ];

  isNumber = value: builtins.isInt value || builtins.isFloat value;
  allModels = lib.flatten (map (tier: lib.attrValues tier.models) modelTiers);
  allGenerationModels = lib.filter (model: model.generation != null) allModels;
  allButLastTierIndex = lib.range 0 (lib.length modelTiers - 2);
  allTierIndex = lib.range 0 (lib.length modelTiers - 1);

  tierNamesAreUnique =
    lib.length (lib.unique (map (tier: tier.name) modelTiers)) == lib.length modelTiers;

  # The tier list must stay ordered from most to least VRAM, otherwise
  # `findFirst` in `mkSelection` resolves hosts to the wrong tier.
  tierMinimumsDecrease = lib.all (
    i: (builtins.elemAt modelTiers i).minVramGiB > (builtins.elemAt modelTiers (i + 1)).minVramGiB
  ) allButLastTierIndex;

  # A host with exactly a tier's minimum VRAM selects that tier, and a host one
  # GiB short falls through to the next tier down. The last tier doubles as the
  # fallback, so a host below its minimum still selects it.
  tierBoundariesHold = lib.all (
    i:
    let
      tier = builtins.elemAt modelTiers i;
      atMinimum = (modelPolicy.mkSelection { hostVramGiB = tier.minVramGiB; }).selectedModelTier;
      oneGiBShort = (modelPolicy.mkSelection { hostVramGiB = tier.minVramGiB - 1; }).selectedModelTier;
      nextTierDown =
        if i + 1 < lib.length modelTiers then builtins.elemAt modelTiers (i + 1) else lib.last modelTiers;
    in
    atMinimum.name == tier.name && oneGiBShort.name == nextTierDown.name
  ) allTierIndex;

  tierRolesHold = lib.all (
    tier:
    builtins.attrNames tier.models == [
      "dense"
      "embedding"
      "moe"
    ]
  ) modelTiers;

  modelRolesAreDistinct = lib.all (
    tier:
    let
      refs = map (model: model.modelRef) (lib.attrValues tier.models);
    in
    lib.length (lib.unique refs) == lib.length refs
  ) modelTiers;

  modelRefShape =
    model:
    let
      parts = lib.splitString ":" model.modelRef;
    in
    lib.length parts == 2 && lib.all (part: part != "") parts;

  # The policy standardises on one quantised KV cache for every model, so both
  # halves must agree and be set.
  kvCacheIsQuantised = model: model.kvCache.k == model.kvCache.v && model.kvCache.k != "";

  maxContextIsSane = model: builtins.isInt model.maxContext && model.maxContext > 0;

  generationShape =
    generation:
    generation == null
    || (
      isNumber generation.temperature
      && generation.temperature > 0.0
      && generation.temperature <= 2.0
      && isNumber generation.topP
      && generation.topP > 0.0
      && generation.topP <= 1.0
      && isNumber generation.topK
      && generation.topK >= 0
      && isNumber generation.repetitionPenalty
      && generation.repetitionPenalty > 0.0
      && (
        !(generation ? minP)
        || (isNumber generation.minP && generation.minP >= 0.0 && generation.minP < 1.0)
      )
      && (
        !(generation ? presencePenalty)
        || (isNumber generation.presencePenalty && generation.presencePenalty >= 0.0)
      )
    );

  moeContextNonIncreasing =
    let
      contexts = map (tier: tier.models.moe.maxContext) modelTiers;
    in
    lib.head contexts > lib.last contexts && contexts == lib.sort (a: b: a > b) contexts;

  qwen35ContextNonIncreasing =
    let
      contexts = map (tier: tier.models.dense.maxContext) qwen35Tiers;
    in
    lib.head contexts > lib.last contexts && contexts == lib.sort (a: b: a > b) contexts;

  allowedGenerationQuants = [
    "UD-Q4_K_XL"
    "Q6_K"
    "Q8_0"
  ];

  modelRefQuant = ref: builtins.elemAt (lib.splitString ":" ref) 1;

  generationModelsMeetFloor = lib.all (
    model:
    model.maxContext >= 131072 && builtins.elem (modelRefQuant model.modelRef) allowedGenerationQuants
  ) allGenerationModels;

  embeddingIsUniform = lib.all (
    tier: tier.models.embedding == modelMatrix.vram16.models.embedding
  ) modelTiers;

  vulkanRuntime = runtime.mkRuntime {
    acceleration = "vulkan";
    hostVramGiB = 96;
  };
  midCudaRuntime = runtime.mkRuntime {
    acceleration = "cuda";
    hostVramGiB = 22;
  };
  cudaRuntime = runtime.mkRuntime {
    acceleration = "cuda";
    hostVramGiB = 16;
  };

  modelRefRepo = ref: builtins.elemAt (lib.splitString ":" ref) 0;

  downloadMetadataConsistent =
    model:
    model.hfRepo == modelRefRepo model.modelRef
    && model.primaryPath != ""
    && builtins.elem model.primaryPath model.downloadPaths;

  publicNamesAreUsable =
    rt:
    let
      names = map (model: model.publicName) (lib.attrValues rt.selectedRuntimeModels);
    in
    lib.all (name: name != "") names && lib.length (lib.unique names) == lib.length names;

  downloadsCoverSelection =
    rt:
    lib.length rt.selectedModelDownloads == lib.length (lib.attrValues rt.selectedRuntimeModels)
    &&
      lib.length (lib.unique (map (download: download.hfRepo) rt.selectedModelDownloads))
      == lib.length rt.selectedModelDownloads;

  vulkanEmbedding = vulkanRuntime.selectedRuntimeModels.embedding;
in
assert tierNamesAreUnique;
assert tierMinimumsDecrease;
assert tierBoundariesHold;
assert tierRolesHold;
assert modelRolesAreDistinct;
assert lib.all modelRefShape allModels;
assert lib.all kvCacheIsQuantised allModels;
assert lib.all maxContextIsSane allModels;
assert lib.all (model: generationShape model.generation) allModels;
assert moeContextNonIncreasing;
assert qwen35ContextNonIncreasing;
assert generationModelsMeetFloor;
assert embeddingIsUniform;
assert lib.all downloadMetadataConsistent (lib.attrValues vulkanRuntime.selectedRuntimeModels);
assert lib.all downloadMetadataConsistent (lib.attrValues midCudaRuntime.selectedRuntimeModels);
assert lib.all downloadMetadataConsistent (lib.attrValues cudaRuntime.selectedRuntimeModels);
assert publicNamesAreUsable vulkanRuntime;
assert publicNamesAreUsable midCudaRuntime;
assert publicNamesAreUsable cudaRuntime;
assert downloadsCoverSelection vulkanRuntime;
assert downloadsCoverSelection midCudaRuntime;
assert downloadsCoverSelection cudaRuntime;
# Embedding models carry no generation block, so sampler flags must stay absent,
# and their batch sizes must match maxContext to avoid 512-token clamping.
assert vulkanEmbedding.generation == null;
assert vulkanEmbedding.batchSize == vulkanEmbedding.maxContext;
assert vulkanEmbedding.microBatchSize == vulkanEmbedding.maxContext;
assert builtins.elem "--batch-size" vulkanEmbedding.runtimeArgs;
assert builtins.elem "--ubatch-size" vulkanEmbedding.runtimeArgs;
assert lib.all (model: model.batchSize == null) allGenerationModels;
assert !builtins.elem "--temp" vulkanEmbedding.runtimeArgs;
assert !builtins.elem "--reasoning" vulkanEmbedding.runtimeArgs;
assert !builtins.elem "--reasoning-effort" vulkanEmbedding.runtimeArgs;
true
