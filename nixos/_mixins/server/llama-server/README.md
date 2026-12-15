# Local inference with llama-server

`llama-swap` serves local GGUF models on demand through an OpenAI-compatible HTTP API on TCP port `8080`. Each inference host selects its models from [model-policy.nix](model-policy.nix) by configured GPU memory.

## Inference hosts and VRAM tiers

Hosts with the `inference` tag in [registry-systems.toml](../../../../lib/registry-systems.toml) run `services.llama-swap` and `llama-models-preseed.service`.

| Host | Hardware | Registry VRAM | Acceleration | Policy tier |
|---|---|---:|---|---|
| `skrye` | AMD Ryzen AI Max+ 395 (Strix Halo, 128 GiB unified) | 96 GiB | `vulkan` | `vram64` |
| `zannah` | AMD Ryzen AI Max+ 395 (Strix Halo, 128 GiB unified) | 96 GiB | `vulkan` | `vram64` |
| `maul` | NVIDIA GPU server | 24 GiB | `cuda` | `vram22` |
| `revan` | Intel i9-9900K + NVIDIA RTX 2000e Ada Generation | 16 GiB | `cuda` | `vram16` |

On Strix Halo, `vram = 96` in the registry is the conservative inference budget rather than physical capacity. The `traya` macOS workstation does not carry the `inference` tag, but its Moltis module runs a user `launchd` `llama-swap` agent on `127.0.0.1:8080` that serves `qwen3-embedding-0.6b` only. Other workstations (`bane`, `ravi`) define compute GPU metadata and inherit the matching tier if tagged `inference`. Active `inference` hosts require at least 16 GiB of configured compute VRAM.

## Model policy

All inference hosts share [model-policy.nix](model-policy.nix) and [model-downloads.nix](model-downloads.nix).

| Tier | moe | dense (vision) | embedding (qwen3-embedding-0.6b) |
| --- | --- | --- | --- |
| `vram64` (`skrye`, `zannah`) | `qwen4-35b-a3b` (vision), `UD-Q4_K_XL`, 384K, `mtp 2` (~34.6 GiB weights) | `qwen3.8-27b`, `UD-Q4_K_XL`, 256K, `mtp 3`, `reasoning medium` (~28.8 GiB) | `Q8_0`, 8K (~0.9 GiB) |
| `vram32` (`bane`, `ravi`, `traya`) | `mellum2.1-12b` (text-only), `Q8_0`, 128K (~14.9 GiB) | `qwen3.8-27b`, `UD-Q4_K_XL`, 256K, `mtp 3`, `reasoning medium` (~28.8 GiB) | `Q8_0`, 8K (~0.9 GiB) |
| `vram22` (`maul`) | `mellum2.1-12b` (text-only), `Q8_0`, 128K (~14.9 GiB) | `qwen3.5-9b`, `UD-Q4_K_XL`, 256K, `mtp 4`, `reasoning off` (~13.5 GiB) | `Q8_0`, 8K (~0.9 GiB) |
| `vram16` (`revan`) | `mellum2.1-12b` (text-only), `Q6_K`, 128K (~13.0 GiB) | `qwen3.5-9b`, `UD-Q4_K_XL`, 128K, `mtp 4`, `reasoning off` (~11.4 GiB) | `Q8_0`, 8K (~0.9 GiB) |

Policy rules that apply across tiers:

- **Quantisation and context floor:** every generation model runs with at least 128K context and `q8_0` KV cache. `qwen4-35b-a3b`, `qwen3.8-27b`, and `qwen3.5-9b` use `UD-Q4_K_XL`. `mellum2.1-12b` (`JetBrains/Mellum2.1-12B-A2.5B-Thinking-GGUF`, Apache 2.0, 12B total and 2.5B active MoE) uses `Q8_0` (12.04 GiB) on `vram32` and `vram22` and `Q6_K` (10.13 GiB) on `vram16`. Its 128K (`131072`) context is its native 16x layer-selective YaRN ceiling (7 full-attention GQA layers and 21 sliding-window 1,024 layers). Do not push it to 256K.
- **Vision and text-only models:** `qwen4-35b-a3b`, `qwen3.8-27b`, and `qwen3.5-9b` download and load `mmproj-BF16.gguf` on GPU. `mellum2.1-12b` is text-only and loads no vision projector.
- **Slot allocation and tuning:** every generation model runs with single-slot serving (`--parallel 1 --no-context-shift`). `mellum2.1-12b` omits MTP speculative decoding (JetBrains measured 1.00x to 1.10x at `n_max=1` and slowdowns at `>=2`). MTP applies on both Vulkan and CUDA when `mtpDraftTokens` is set: `qwen4-35b-a3b` enables `--spec-type draft-mtp --spec-draft-n-max 2` on Vulkan (`vram64`), `qwen3.8-27b` enables `--spec-type draft-mtp --spec-draft-n-max 3` on Vulkan (`vram64` and `vram32`), and `qwen3.5-9b` (`unsloth/Qwen3.5-9B-MTP-GGUF`) enables `--reasoning off` and `--spec-type draft-mtp --spec-draft-n-max 4` on CUDA (`vram22` and `vram16`). On `revan` (RTX 2000e Ada, CUDA), `mtp 4` lifts `qwen3.5-9b` decode from 29.6 to 48.1 tok/s (+62.5%) for roughly 0.6 to 0.7 GiB extra VRAM (prefill 1,413.0 versus 1,471.4 tok/s).
- **Pinned snapshots:** `qwen4-35b-a3b` (`unsloth/Qwen4-35B-A3B-GGUF`) pins revision `3260a77d6f04ad2a5b227b1915b6a1d148140fad`, and `qwen3.8-27b` (`unsloth/Qwen3.8-27B-GGUF`) pins revision `4af51b3542f775b0a8e4b310bfb3f17e01c306c9`.
- **Split GGUF:** `qwen4-35b-a3b` ships `UD-Q4_K_XL` as two shards under `UD-Q4_K_XL/`. Pre-seeding and `benchmark-models` download both shards, and `llama-server` loads the second shard from the directory of the first.
- **Embeddings:** every tier serves `Qwen/Qwen3-Embedding-0.6B-GGUF:Q8_0` at 8,192 tokens with `--batch-size 8192 --ubatch-size 8192 --embedding --pooling last` and no sampler.

### Generation sampler policy

[model-policy.nix](model-policy.nix) passes each model's sampling flags directly to `llama-server`.

| Model | Temp | Top-p | Top-k | Min-p | Repeat penalty | Extra flags |
|---|---:|---:|---:|---:|---:|---|
| `qwen4-35b-a3b` | `1.0` | `0.95` | `20` | `0.0` | `1.0` | `--presence-penalty 0.0` |
| `mellum2.1-12b` | `0.6` | `0.95` | `20` | `0.0` | `1.0` | None |
| `qwen3.8-27b` | `1.0` | `0.95` | `20` | `0.0` | `1.0` | `--presence-penalty 0.0 --reasoning-effort medium` |
| `qwen3.5-9b` | `0.7` | `0.8` | `20` | `0.0` | `1.0` | `--presence-penalty 1.5 --reasoning off` |

Override `qwen3.8-27b` reasoning effort per request with `reasoning_effort` in the request body.

## Gufo on Strix Halo

On hosts tagged `strix-halo` (`skrye`, `zannah`), [Gufo](https://github.com/gufo-org/gufo) serves the chat models behind the same `llama-swap` port, model IDs and groups. `qwen3-embedding-0.6b` stays on `llama-server`.

| Model | Engine | Speculative mode | Sessions | Context |
|---|---|---|---:|---:|
| `qwen4-35b-a3b` | `gufo` | `mtp` (built in) | 1 | 393,216 |
| `qwen3.8-27b` | `gufo` | `dflash2` (`z-lab/Qwen3.8-27B-DFlash2-GGUF`) | 1 | 262,144 |
| `inkling-2-mini` | `gufo` | `dflash2` (`gufo-org/Inkling-2-Mini-DFlash2-GGUF`) | 1 | 262,144 |
| `qwen3-embedding-0.6b` | `llama-cpp` | none | 1 | 8,192 |

- **Package:** the `gufo` flake input pins a published stable tag and uses `packages.x86_64-linux.default` from that tag. Gufo keeps its own ROCm 10.1 fork of `nixpkgs` to match the binaries on `gufo.cachix.org`. Strix Halo hosts and the builder workflow trust that cache. The freshener checks for a new stable release on Tuesdays and Thursdays. It opens a pull request only when Cachix has the default build for that tag. The Dependabot companion merges the pull request when CI passes, as for other Freshener updates.
- **Settings:** `strixHaloModels` in [model-policy.nix](model-policy.nix) holds each model's `engine`, `speculative`, `sessions` and `context` in one place.
- **Service:** `gufo-launch` resolves the Hugging Face cache paths like the `llama-server` launcher, then runs `gufo serve --host 127.0.0.1` with `--served-model-name`. Gufo has no authentication, so it binds loopback only. Each `llama-swap` entry sets `useModelName` and `checkEndpoint: /ready`, and the service sets `LimitMEMLOCK=infinity`.
- **MTP depth:** Gufo ignores `--draft-tokens` and adapts the draft length per step, so there is no depth to tune. Compare speculative modes instead.
- **Weights:** the Qwen GGUF files are the same files that `llama.cpp` uses. Strix Halo hosts also pre-seed the three DFlash2 drafters and `unsloth/Inkling-2-Mini-GGUF` (`Inkling-2-Mini-UD-Q4_K_XL.gguf` and `mmproj-BF16.gguf`), about 18.6 GiB in total.
- **Rollback:** set `engine = "llama-cpp"` for a model in `strixHaloModels` and switch the host.

## November 2026 Strix Halo benchmarks

Both Strix Halo workstations ran the full suite with `llama.cpp` `b12628` and `ollama` from `nixpkgs-unstable`, testing the same local pre-seeded GGUF files (`prompt=4096 tok, output=512 tok, runs=3`, `ctx=8192`, `q8_0` KV cache, shared sampler policy, medians over three measured runs after one warm-up).

### `skrye` (`suite-89sgvx1w`)

| Model | Runner | Backend | Mode | Prefill tok/s | Decode tok/s | TTFT ms | Peak GPU Mem | Status |
|---|---|---|---|---:|---:|---:|---:|---|
| `inkling-2-mini` | `llama.cpp` | `vulkan` | `off` | 364.4 | 26.6 | 11243 | 23.5 GiB | ok |
| `inkling-2-mini` | `llama.cpp` | `rocm` | `off` | 292.1 | 22.3 | 14027 | 23.0 GiB | ok |
| `inkling-2-mini` | `ollama` | `vulkan` | `off` | - | - | - | - | unsupported: unknown model architecture: `'inkling2_loop'` |
| `inkling-2-mini` | `ollama` | `rocm` | `off` | - | - | - | - | unsupported: unknown model architecture: `'inkling2_loop'` |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `off` | 369.1 | 10.6 | 11101 | 23.5 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `off` | 358.4 | 10.8 | 11431 | 23.1 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp2` | 353.2 | 24.1 | 11599 | 24.2 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `mtp2` | 347.7 | 23.9 | 11782 | 24.5 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp3` | 355.9 | 27.7 | 11511 | 25.6 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `mtp3` | 346.2 | 26.4 | 11835 | 25.9 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp4` | 356.9 | 27.2 | 11479 | 25.7 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp6` | 357.1 | 27.5 | 11472 | 26.3 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp8` | 357.1 | 17.4 | 11472 | 26.5 GiB | ok |
| `qwen3.8-27b` | `ollama` | `vulkan` | `off` | 360.5 | 11.6 | 11425 | 24.8 GiB | ok |
| `qwen3.8-27b` | `ollama` | `rocm` | `off` | 377.6 | 11.6 | 10873 | 24.1 GiB | ok |

### `zannah` (`suite-es116ulj`)

| Model | Runner | Backend | Mode | Prefill tok/s | Decode tok/s | TTFT ms | Peak GPU Mem | Status |
|---|---|---|---|---:|---:|---:|---:|---|
| `inkling-2-mini` | `llama.cpp` | `vulkan` | `off` | 355.7 | 26.5 | 11519 | 17.9 GiB | ok |
| `inkling-2-mini` | `llama.cpp` | `rocm` | `off` | 290.5 | 22.4 | 14100 | 17.6 GiB | ok |
| `inkling-2-mini` | `ollama` | `vulkan` | `off` | - | - | - | - | unsupported: unknown model architecture: `'inkling2_loop'` |
| `inkling-2-mini` | `ollama` | `rocm` | `off` | - | - | - | - | unsupported: unknown model architecture: `'inkling2_loop'` |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `off` | 385.8 | 11.9 | 10620 | 17.9 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `off` | 370.0 | 11.8 | 11072 | 17.5 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp2` | 362.8 | 25.8 | 11293 | 18.8 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `mtp2` | 358.4 | 25.5 | 11431 | 18.8 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp3` | 366.0 | 29.4 | 11194 | 18.9 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `rocm` | `mtp3` | 355.8 | 28.6 | 11516 | 19.0 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp4` | 370.2 | 28.8 | 11067 | 19.1 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp6` | 360.4 | 29.0 | 11369 | 19.4 GiB | ok |
| `qwen3.8-27b` | `llama.cpp` | `vulkan` | `mtp8` | 368.6 | 18.3 | 11117 | 19.7 GiB | ok |
| `qwen3.8-27b` | `ollama` | `vulkan` | `off` | 374.8 | 12.0 | 10969 | 17.7 GiB | ok |
| `qwen3.8-27b` | `ollama` | `rocm` | `off` | 368.4 | 11.4 | 11148 | 17.5 GiB | ok |

### Key conclusions

- **Vulkan beats ROCm for production serving:** on `llama.cpp`, Vulkan leads ROCm decode by 18.3% to 19.3% on `inkling-2-mini` and speeds up prefill by 22.4% to 24.8%. On `qwen3.8-27b`, both backends hit the LPDDR5X memory bandwidth ceiling at `mode=off`, and Vulkan stays 2.8% to 4.9% ahead at `mtp3`.
- **`qwen3.8-27b` peaks at `mtp3`:** multi-token prediction lifts Vulkan decode from 10.6 to 27.7 tok/s on `skrye` (2.6x) and from 11.9 to 29.4 tok/s on `zannah` (2.5x). Draft limits of `mtp4` and `mtp6` plateau just below `mtp3` while using more memory, and `mtp8` drops decode by 37% (`17.4` tok/s on `skrye`, `18.3` tok/s on `zannah`). Production policy therefore pins `mtpDraftTokens = 3` on `vram64` Vulkan hosts.
- **`llama.cpp` stays ahead of Ollama:** setting `OLLAMA_IGPU_ENABLE=1` on Vulkan places Ollama slightly ahead of `llama.cpp` `mode=off` on `qwen3.8-27b`, but production requires `llama.cpp` because `qwen3.8-27b` with `mtp3` runs 2.4x faster than Ollama (`27.7` to `29.4` tok/s versus `11.6` to `12.0` tok/s), Ollama rejects `inkling-2-mini` with `unknown model architecture: 'inkling2_loop'`, and `llama.cpp` serves `mmproj-BF16.gguf` vision projectors directly for `inkling-2-mini`, `qwen3.8-27b`, and `qwen3.5-9b`.
- **Hardware variance and desktop GPU baseline:** `zannah` runs roughly 5% to 7% faster than `skrye` on `qwen3.8-27b`. Across every case, `skrye` records 5.4 to 6.4 GiB higher `Peak GPU Mem` than `zannah` because of its active dual-display desktop GPU baseline (two 2560x2880 displays), not higher model allocation.

## December 2026 Gufo benchmark on `zannah` (`suite-kgeb23p6`)

An earlier, wider Gufo sweep ran Gufo at `e771d31` against the production `llama.cpp` Vulkan configuration, with 2,048 new prompt tokens and 256 output tokens, one warm-up and two timed runs. Values are medians in tokens per second at 1 session.

| Model | Engine | Mode | PP depth 0 | Gen depth 0 | PP depth 16K | Gen depth 16K | Draft acceptance |
|---|---|---|---:|---:|---:|---:|---|
| `qwen4-35b-a3b` | `llama.cpp` | `mtp2` | 968.2 | 77.1 | 787.1 | 76.8 | 92% to 99% |
| `qwen4-35b-a3b` | `gufo` | `off` | 3352.9 | 57.8 | 3053.8 | 57.6 | - |
| `qwen4-35b-a3b` | `gufo` | `mtp` | 3214.2 | 169.4 | 2849.4 | 162.6 | 86% to 87% |
| `qwen4-35b-a3b` | `gufo` | `dflash2` | 3284.2 | 169.4 | 2993.4 | 142.2 | 79% to 91% |
| `qwen3.8-27b` | `llama.cpp` | `mtp3` | 373.3 | 30.0 | 318.3 | 32.0 | 73% to 91% |
| `qwen3.8-27b` | `gufo` | `off` | 623.0 | 12.2 | 532.0 | 11.6 | - |
| `qwen3.8-27b` | `gufo` | `dflash2` | 577.1 | 56.3 | 498.1 | 59.9 | 82% to 85% |
| `inkling-2-mini` | `gufo` | `off` | 2666.9 | 49.6 | 2273.7 | 44.0 | - |
| `inkling-2-mini` | `gufo` | `dflash2` | 2570.2 | 98.7 | 2155.5 | 104.1 | 73% to 86% |

- Gufo generates 2.2x faster than `llama.cpp` on `qwen4-35b-a3b` and 1.9x faster on `qwen3.8-27b`, and processes prompts 3.3x and 1.5x faster.
- `qwen4-35b-a3b` uses `mtp`: it ties `dflash2` at depth 0 and holds 162.6 against 142.2 tok/s at 16K, with a smaller spread.
- A second session cuts per-request generation by about 45% (`qwen4-35b-a3b` `mtp`: 92.8 tok/s), so production keeps one session, as `llama.cpp` did.
- Each chosen mode passed the tool-call gate 3/3. The benchmark ran Gufo at a 20,480-token context, and a separate start check confirmed that each model reached `/ready` at its production context in 5 to 7 s.
- The repetitive code-like prompt text can raise draft acceptance above real agent traffic.
- The run took 1,197 s. `qwen3.8-27b` passed its 600 s budget, so its last three two-session `gufo` cells were skipped.

## Benchmarking with `benchmark-models`

Linux inference hosts install `benchmark-models` and `benchmark-models-all` from [home-manager/_mixins/scripts/benchmark-models/default.nix](../../../../home-manager/_mixins/scripts/benchmark-models/default.nix).

```bash
benchmark-models-all [--llama-only|--ollama-only] [--json] [--runs N]
benchmark-models [--llama-only|--ollama-only] [--json] MODEL [runs]
benchmark-models --purge
```

- `benchmark-models-all` benchmarks every generation model from tiers up to the host's VRAM tier at the highest fitting quantisation, and defaults to `--runs 3`. Strix Halo hosts run the Gufo suite instead, described below, which defaults to two timed runs.
  - `vram64`: `qwen4-35b-a3b` (`UD-Q4_K_XL`), `qwen3.8-27b` (`UD-Q4_K_XL`), `mellum2.1-12b` (`Q8_0`), and `qwen3.5-9b` (`UD-Q4_K_XL`).
  - `vram32`: `qwen3.8-27b` (`UD-Q4_K_XL`), `mellum2.1-12b` (`Q8_0`), and `qwen3.5-9b` (`UD-Q4_K_XL`).
  - `vram22`: `mellum2.1-12b` (`Q8_0`) and `qwen3.5-9b` (`UD-Q4_K_XL`).
  - `vram16`: `mellum2.1-12b` (`Q6_K`) and `qwen3.5-9b` (`UD-Q4_K_XL`).
- `benchmark-models` benchmarks one model from the host's supported list. On Strix Halo hosts, a Gufo model runs the Gufo suite. Other generation models in the host's tier suite run the shared Python harness (`focused.py`, default 3 runs), and requests for models above the host's VRAM tier exit with an unsupported-model error. Opt-in `qwen3-embedding-0.6b` uses the shell runner (default 5 runs).
- `benchmark-models --purge` removes `~/Volatile/benchmark-models` without touching `/var/lib/llama-models/huggingface`.
- On hosts tagged `strix-halo`, the build bakes in the Gufo suite, and `benchmark-models-all` runs it alone, with no Ollama and no `llama.cpp` sweep. The suite covers `qwen4-35b-a3b` in `mtp` and `dflash2` modes, and `qwen3.8-27b` and `inkling-2-mini` in `dflash2` mode, at 1 session. Each mode starts Gufo once, primes a 32,768-token history, then sends 2,048 new prompt tokens and generates 256 tokens, for one warm-up and two timed runs (`--runs` changes the timed runs). The table reports prompt and generation rates with median, spread and draft acceptance. The tool-call gate then tries each model's modes from fastest to slowest generation rate at that depth, and accepts the first mode that passes three native tool-call requests with `reasoning_content`. The suite took 385 s on zannah and 409 s on skrye in December 2026. `--llama-only` and `--ollama-only` do not apply to it.
- Set `BENCHMARK_MODELS_ROOT` to move caches and logs (default `~/Volatile/benchmark-models`) or `BENCHMARK_MODELS_OLLAMA_HOST` for the shell runner's temporary Ollama port (default `127.0.0.1:11435`).

### Suite methodology

The Python suite in `focused.py` enforces parity between `llama.cpp` and Ollama:

- **Shared weights and settings:** both engines load the exact same GGUF file from `/var/lib/llama-models/huggingface` (falling back to `hf download` into `~/Volatile/benchmark-models/huggingface` if missing) with `ctx=8192`, `q8_0` KV cache, `seed=42`, single slot, aligned micro-batch size, and the sampler policy from [model-policy.nix](model-policy.nix).
- **Calibrated 4,096-token prompts:** `llama-server` tokenises an exact 4,096-token prompt and generates 512 output tokens. Ollama calibrates line counts to match 4,096 prompt tokens within tolerance (`±32` during calibration, maximum drift `256`).
- **No prefix cache reuse:** `llama-server` disables prompt caching (`--no-cache-prompt --cache-ram 0`). Ollama prepends a unique per-sample nonce to every request so slot prefix KV caching cannot reuse prefill state across probes, warm-up, or timed runs.
- **Backend selection:** NVIDIA hosts benchmark `cuda` only (avoiding Vulkan binding to an Intel integrated GPU on hybrid hosts such as `revan`), while AMD hosts benchmark `vulkan` and `rocm`.
- **Vulkan iGPU enablement:** Ollama receives `OLLAMA_VULKAN=1` and `OLLAMA_IGPU_ENABLE=1` on Vulkan so it does not drop AMD integrated GPUs.
- **Unified GPU memory reporting:** on AMD hosts, a 200 ms sampler sums `mem_info_vram_used + mem_info_gtt_used` from `amdgpu` sysfs. On NVIDIA hosts without `amdgpu` counters, the sampler polls `nvidia-smi` (`memory.used`) every 200 ms. Both paths report `Peak GPU Mem` and `Delta GPU Mem` (`peak - pre-load baseline`).
- **Default MTP matrix:** for models whose GGUF carries MTP tensors (`qwen4-35b-a3b`, `qwen3.8-27b`, and `qwen3.5-9b`), the default sweep tests `off`, `mtp2`, `mtp3`, and `mtp4` on Vulkan, `off`, `mtp2`, `mtp3`, `mtp4`, `mtp5`, and `mtp6` on CUDA, and `off`, `mtp2`, and `mtp3` on ROCm.

Results, per-case JSONL streams, logs, and `summary.json` save under `~/Volatile/benchmark-models/suite-*` (or `<model>-*`).

## NixOS infrastructure

### Packages and service layout

- **Package pins ([overlays/default.nix](../../../../overlays/default.nix)):** `pkgs.llama-swap`, `pkgs.huggingface-cli` and `pkgs.llama-cpp` track `nixpkgs-unstable` on every platform. `llama.cpp` 1.1.1 (build 12977) and later support Qwen4 (`qwen4exp`), and cache.nixos.org serves the Vulkan build.
- **`llama-swap` service ([swap.nix](swap.nix)):** listens on port `8080`, allocates backend ports from `10001`, sets `globalTTL = 0` and `healthCheckTimeout = 500`, and builds `pkgs.llama-cpp` with `vulkanSupport`, `cudaSupport`, or `rocmSupport` from `host.gpu.compute.acceleration`.
- **Process groups:** `embedding` sets `exclusive = false` and `swap = false` so `qwen3-embedding-0.6b` stays resident. `generation` sets `exclusive = false` and `swap = true` so generation models load on demand and replace each other without unloading embeddings.
- **Accelerator flags ([runtime.nix](runtime.nix)):** Vulkan hosts add `--flash-attn on --load-mode none`, expose `/run/opengl-driver` libraries and ICD data, and run in the `render` and `video` groups. CUDA hosts (`maul`, `revan`) omit `--flash-attn on --load-mode none`. Both Vulkan and CUDA hosts emit `--spec-type draft-mtp --spec-draft-n-max <N>` when `mtpDraftTokens` is set (`mtp 2` on `qwen4-35b-a3b`, `mtp 3` on `qwen3.8-27b`, `mtp 4` on `qwen3.5-9b`).
- **Pre-seeding ([preseed.nix](preseed.nix)):** `llama-models-preseed.service` runs before `llama-swap.service`, downloads the host's selected files via `hf download` into `/var/lib/llama-models/huggingface`, and prunes retired repositories (`LLAMA_PRESEED_PRUNE=1`) only after every selected file passes verification.

### Strix Halo host configuration

Both `skrye` and `zannah` import `nixos-hardware.nixosModules.framework-desktop-amd-ai-max-300-series` and give the GPU all of `MemTotal` except 4 GiB, as Gufo's `docs/install.md` requires, in [nixos/skrye/default.nix](../../../skrye/default.nix) and [nixos/zannah/default.nix](../../../zannah/default.nix):

```nix
boot.extraModprobeConfig = ''
  options amdgpu gttsize=123986
  options ttm pages_limit=31740416
'';
```

- `zannah` reports a `MemTotal` of 128,082 MiB, so the GTT pool is 123,986 MiB (31,740,416 pages of 4 KiB). `gufo diagnose` recommends exactly these values. `skrye` uses the same values, because it has the same hardware.
- Set BIOS `UMA Frame Buffer Size` to `512 MB` (`Advanced -> AMD CBS -> NBIO -> GFX Configuration`) so the OS keeps system RAM and TTM claims GPU memory dynamically.
- Leave GPU clock management on `auto` DPM and omit IOMMU kernel parameters. The iGPU boosts automatically under load without overrides.
- Monitor Strix Halo clocks, power, and memory with `amdgpu_top`.

## Client routing and monitoring

Active services in this repository consume `llama-swap` directly over localhost or Tailscale:

| Service | Host | Endpoint | Models used |
|---|---|---|---|
| LibreChat | `revan` | `http://127.0.0.1:8080/v1`, `http://skrye.<tailnet>:8080/v1`, `http://zannah.<tailnet>:8080/v1` | `qwen3.5-9b` on `revan` (titles, activity labels, memory), `qwen4-35b-a3b` on `skrye`, `qwen3.8-27b` on `zannah`, `inkling-2-mini` on both |
| Silo | `revan` | `http://127.0.0.1:8080/v1` | `qwen3-embedding-0.6b` (media recommendations) |
| Moltis | `skrye`, `zannah`, `traya` | `http://127.0.0.1:8080/v1` | `qwen3-embedding-0.6b` (agent memory) |
| Homepage | `revan` | `http://127.0.0.1:8080/health`, `/running`, Tailscale `8080` links | Health and loaded-model monitoring across `revan`, `skrye`, and `zannah` |

For the GPU trade-off analysis on `revan` between its current 16 GB RTX 2000e Ada (`vram16`) and a 22 GB modded RTX 2080 Ti (`vram22`), see [RTX-2000e-Ada Generation-vs-2080Ti-22GB.md](RTX-2000e-Ada%20Generation-vs-2080Ti-22GB.md).
