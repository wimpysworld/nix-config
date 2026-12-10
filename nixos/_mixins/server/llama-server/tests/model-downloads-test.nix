# Gate: the flake check checks.x86_64-linux.llama-server-model-downloads runs this test.
{ lib }:
let
  modelPolicy = import ../model-policy.nix { inherit lib; };
  modelDownloads = import ../model-downloads.nix;
  runtime = import ../runtime.nix { inherit lib; };
  selectedRefs = modelPolicy.selectedModelReferences;
  strixHaloRepos = lib.mapAttrsToList (_ref: download: download.hfRepo) (
    lib.filterAttrs (_ref: download: download.strixHaloOnly) modelDownloads
  );
  manifestRepos =
    strixHalo:
    map (download: download.hfRepo)
      (runtime.mkRuntime {
        hostVramGiB = 96;
        inherit strixHalo;
      }).selectedModelDownloads;

  validateRepoRelativePath =
    pathValue:
    pathValue != ""
    && !lib.hasPrefix "/" pathValue
    && lib.all (component: component != "" && component != "." && component != "..") (
      lib.splitString "/" pathValue
    );

  validateDownloadPath =
    path:
    (lib.hasSuffix ".gguf" path || lib.hasSuffix ".gguf_file" path) && validateRepoRelativePath path;

  validateModelDownloads =
    refs: downloads:
    let
      missingRefs = lib.filter (ref: !builtins.hasAttr ref downloads) refs;
      invalidRefs = lib.filter (
        ref:
        let
          metadata = downloads.${ref};
          downloadPaths = metadata.downloadPaths or [ ];
          projectorPath = metadata.projectorPath or null;
        in
        !(metadata ? hfRepo && metadata ? primaryPath && metadata ? downloadPaths)
        || metadata.hfRepo == ""
        || !(validateDownloadPath metadata.primaryPath)
        || downloadPaths == [ ]
        || !(lib.all validateDownloadPath downloadPaths)
        || !(builtins.elem metadata.primaryPath downloadPaths)
        || (
          projectorPath != null
          && (projectorPath == metadata.primaryPath || !(builtins.elem projectorPath downloadPaths))
        )
      ) refs;
    in
    {
      inherit missingRefs invalidRefs;
    };

  validation = validateModelDownloads (builtins.attrNames modelDownloads) modelDownloads;
  qwen4Downloads = lib.filterAttrs (
    _: download: download.publicName == "qwen4-35b-a3b"
  ) modelDownloads;
  mellumDownloads = lib.filterAttrs (
    _: download: download.publicName == "mellum2.1-12b"
  ) modelDownloads;
  pinnedDownloads = lib.filterAttrs (
    _: download:
    builtins.elem download.publicName [
      "qwen3.8-27b"
      "qwen4-35b-a3b"
    ]
  ) modelDownloads;
  visionDownloads = lib.filterAttrs (
    _: download:
    builtins.elem download.publicName [
      "inkling-2-mini"
      "qwen3.5-9b"
      "qwen3.8-27b"
      "qwen4-35b-a3b"
    ]
  ) modelDownloads;
  textOnlyDownloads = lib.filterAttrs (
    _: download:
    builtins.elem download.publicName [
      "inkling-2-mini-dflash2"
      "mellum2.1-12b"
      "qwen3-embedding-0.6b"
      "qwen3.8-27b-dflash2"
      "qwen4-35b-a3b-dflash2"
    ]
  ) modelDownloads;
  unmappedValidation = validateModelDownloads [ "broken:model" ] modelDownloads;
  invalidMetadataValidation = validateModelDownloads [ "broken:model" ] {
    "broken:model" = {
      hfRepo = "example/broken";
      primaryPath = "../broken.gguf";
      downloadPaths = [ "../broken.gguf" ];
    };
  };
in
assert validation.missingRefs == [ ];
assert validation.invalidRefs == [ ];
assert
  lib.subtractLists selectedRefs (
    builtins.attrNames (lib.filterAttrs (_ref: download: !download.strixHaloOnly) modelDownloads)
  ) == [ ];
# Preseed prunes every repository that the manifest omits, so Gufo files must
# reach Strix Halo manifests and no other manifest.
assert strixHaloRepos != [ ];
assert lib.subtractLists (manifestRepos true) strixHaloRepos == [ ];
assert lib.intersectLists (manifestRepos false) strixHaloRepos == [ ];
# llama.cpp loads the second shard from the primary path's directory, so both
# shards and the projector must download.
assert lib.all (
  download:
  lib.hasSuffix "-00001-of-00002.gguf" download.primaryPath
  &&
    download.downloadPaths == [
      download.primaryPath
      (lib.replaceStrings [ "-00001-of-" ] [ "-00002-of-" ] download.primaryPath)
      download.projectorPath
    ]
  && download.supportsMtp
) (lib.attrValues qwen4Downloads);
assert qwen4Downloads != { };
assert builtins.length (lib.attrValues mellumDownloads) == 2;
assert lib.all (
  download:
  lib.hasPrefix "Mellum2.1-12B-A2.5B-Thinking-" download.primaryPath
  && lib.hasSuffix ".gguf" download.primaryPath
  && download.projectorPath == null
  && download.downloadPaths == [ download.primaryPath ]
  && !download.supportsMtp
) (lib.attrValues mellumDownloads);
assert lib.all (download: builtins.match "[a-f0-9]{40}" download.revision != null) (
  lib.attrValues pinnedDownloads
);
assert
  builtins.length (lib.attrValues visionDownloads)
  + builtins.length (lib.attrValues textOnlyDownloads)
  == builtins.length (lib.attrValues modelDownloads);
assert lib.all (download: download.projectorPath == "mmproj-BF16.gguf") (
  lib.attrValues visionDownloads
);
assert lib.all (download: download.projectorPath == null) (lib.attrValues textOnlyDownloads);
assert unmappedValidation.missingRefs == [ "broken:model" ];
assert invalidMetadataValidation.invalidRefs == [ "broken:model" ];
true
