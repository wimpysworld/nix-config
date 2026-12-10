let
  modelFiles =
    {
      hfRepo,
      path,
      extraPaths ? [ ],
      projectorPath ? null,
      publicName,
      revision ? null,
      strixHaloOnly ? false,
      supportsMtp ? false,
    }:
    {
      inherit
        hfRepo
        projectorPath
        publicName
        revision
        strixHaloOnly
        supportsMtp
        ;
      primaryPath = path;
      downloadPaths = [
        path
      ]
      ++ extraPaths
      ++ (if projectorPath == null then [ ] else [ projectorPath ]);
    };

  mellum =
    quant:
    modelFiles {
      hfRepo = "JetBrains/Mellum2.1-12B-A2.5B-Thinking-GGUF";
      path = "Mellum2.1-12B-A2.5B-Thinking-${quant}.gguf";
      publicName = "mellum2.1-12b";
    };

  qwen = modelFiles {
    hfRepo = "unsloth/Qwen3.8-27B-GGUF";
    path = "Qwen3.8-27B-UD-Q4_K_XL.gguf";
    projectorPath = "mmproj-BF16.gguf";
    publicName = "qwen3.8-27b";
    revision = "4af51b3542f775b0a8e4b310bfb3f17e01c306c9";
    supportsMtp = true;
  };

  qwen4 = modelFiles {
    hfRepo = "unsloth/Qwen4-35B-A3B-GGUF";
    path = "UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
    extraPaths = [ "UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf" ];
    projectorPath = "mmproj-BF16.gguf";
    publicName = "qwen4-35b-a3b";
    revision = "3260a77d6f04ad2a5b227b1915b6a1d148140fad";
    supportsMtp = true;
  };
in
{
  "JetBrains/Mellum2.1-12B-A2.5B-Thinking-GGUF:Q8_0" = mellum "Q8_0";
  "JetBrains/Mellum2.1-12B-A2.5B-Thinking-GGUF:Q6_K" = mellum "Q6_K";
  "unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_XL" = qwen;
  "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL" = qwen4;
  "unsloth/Qwen3.5-9B-MTP-GGUF:UD-Q4_K_XL" = modelFiles {
    hfRepo = "unsloth/Qwen3.5-9B-MTP-GGUF";
    path = "Qwen3.5-9B-UD-Q4_K_XL.gguf";
    projectorPath = "mmproj-BF16.gguf";
    publicName = "qwen3.5-9b";
    supportsMtp = true;
  };

  "Qwen/Qwen3-Embedding-0.6B-GGUF:Q8_0" = modelFiles {
    hfRepo = "Qwen/Qwen3-Embedding-0.6B-GGUF";
    path = "Qwen3-Embedding-0.6B-Q8_0.gguf";
    publicName = "qwen3-embedding-0.6b";
  };

  # Gufo on Strix Halo hosts needs these files. No policy role selects them.
  "z-lab/Qwen3.8-27B-DFlash2-GGUF:Q4_K_M" = modelFiles {
    hfRepo = "z-lab/Qwen3.8-27B-DFlash2-GGUF";
    path = "Qwen3.8-27B-DFlash2-Q4_K_M.gguf";
    publicName = "qwen3.8-27b-dflash2";
    revision = "2d9571f8ce46e151f61c6499c99dee6079e1d610";
    strixHaloOnly = true;
  };
  "gufo-org/Qwen4-35B-A3B-DFlash2-GGUF:Q4_K_M" = modelFiles {
    hfRepo = "gufo-org/Qwen4-35B-A3B-DFlash2-GGUF";
    path = "Qwen4-35B-A3B-DFlash2-Q4_K_M.gguf";
    publicName = "qwen4-35b-a3b-dflash2";
    revision = "66d7eb473e4a26ce6331e7cf78a2551b439e341a";
    strixHaloOnly = true;
  };
  "unsloth/Inkling-2-Mini-GGUF:UD-Q4_K_XL" = modelFiles {
    hfRepo = "unsloth/Inkling-2-Mini-GGUF";
    path = "Inkling-2-Mini-UD-Q4_K_XL.gguf";
    projectorPath = "mmproj-BF16.gguf";
    publicName = "inkling-2-mini";
    revision = "8078d149286eec7193795413b9e0643da6d11fa1";
    strixHaloOnly = true;
  };
  "gufo-org/Inkling-2-Mini-DFlash2-GGUF:Q4_K_M" = modelFiles {
    hfRepo = "gufo-org/Inkling-2-Mini-DFlash2-GGUF";
    path = "Inkling-2-Mini-DFlash2-Q4_K_M.gguf";
    publicName = "inkling-2-mini-dflash2";
    revision = "96e03104870e60b3ac1220ed24150bba9c4eb5a6";
    strixHaloOnly = true;
  };
}
