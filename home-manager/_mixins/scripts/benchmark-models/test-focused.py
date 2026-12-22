# The benchmark-models build runs these unit tests through default.nix postCheck.
import importlib.util
import sys
import unittest
from pathlib import Path
from unittest import mock

SCRIPT_PATH = Path(sys.argv[1])
sys.argv[1:] = []


def load_focused():
    spec = importlib.util.spec_from_file_location("focused_under_test", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FocusedBenchmarkTests(unittest.TestCase):
    def test_classify_ollama_error_unwraps_http_500_json_and_server_log(self):
        mod = load_focused()
        raw_http_500 = (
            "/api/generate: HTTP 500: b'{\"error\":\"llama-server process has terminated: "
            "exit status 1: error loading model: unknown model architecture: "
            "\\'qwen4exp\\'\\nerror loading model: unknown model architecture: "
            "\\'qwen4exp\\'\"}'"
        )
        status, reason = mod.classify_ollama_error(raw_http_500)
        self.assertEqual(status, "unsupported")
        self.assertEqual(reason, "unknown model architecture: 'qwen4exp'")

        formatted = mod.format_http_error(
            "/api/generate",
            500,
            b'{"error":"llama-server process has terminated: exit status 1: '
            b'error loading model: unknown model architecture: \'qwen4exp\'"}',
        )
        status_fmt, reason_fmt = mod.classify_ollama_error(formatted)
        self.assertEqual(status_fmt, "unsupported")
        self.assertEqual(reason_fmt, "unknown model architecture: 'qwen4exp'")

        server_log = "\n".join(
            [
                "llama_model_load: error loading model: unknown model architecture: 'qwen4exp'",
                "llama_model_load_from_file_impl: failed to load model",
                'time=2026-11-26T16:44:12.397Z level=ERROR source=llama_server.go:1073 msg="llama-server terminated" error="exit status 1"',
            ]
        )
        status_log, reason_log = mod.classify_ollama_error(
            "/api/generate: HTTP 500: llama-server process has terminated: exit status 1",
            server_log=server_log,
        )
        self.assertEqual(status_log, "unsupported")
        self.assertEqual(reason_log, "unknown model architecture: 'qwen4exp'")

        truncated_json = (
            '/api/generate: HTTP 500: {"error":"llama-server process has terminated: '
            "exit status 1: error loading model: unknown model architecture: 'qwen4exp'"
        )
        status_trunc, reason_trunc = mod.classify_ollama_error(truncated_json)
        self.assertEqual(status_trunc, "unsupported")
        self.assertEqual(reason_trunc, "unknown model architecture: 'qwen4exp'")

    def test_ollama_env_enables_igpu_for_vulkan_only(self):
        mod = load_focused()
        base_env = {"PATH": "/usr/bin"}
        vulkan_env = mod.build_ollama_env("vulkan", 11435, Path("/tmp/h"), Path("/tmp/m"), base_env=base_env)
        self.assertEqual(vulkan_env["OLLAMA_IGPU_ENABLE"], "1")
        self.assertEqual(vulkan_env["OLLAMA_VULKAN"], "1")

        rocm_env = mod.build_ollama_env("rocm", 11435, Path("/tmp/h"), Path("/tmp/m"), base_env=base_env)
        self.assertNotIn("OLLAMA_IGPU_ENABLE", rocm_env)
        self.assertNotIn("OLLAMA_VULKAN", rocm_env)

        cuda_env = mod.build_ollama_env("cuda", 11435, Path("/tmp/h"), Path("/tmp/m"), base_env=base_env)
        self.assertNotIn("OLLAMA_IGPU_ENABLE", cuda_env)

    def test_ollama_cache_busting_prompts(self):
        mod = load_focused()
        prompts = [
            mod.build_benchmark_prompt_text(190, nonce=mod.make_ollama_nonce("deadbeef", step))
            for step in range(4)
        ]
        self.assertEqual(len(set(prompts)), 4)
        first_lines = [p.splitlines()[0] for p in prompts]
        self.assertEqual(first_lines, ["00-deadbeef", "01-deadbeef", "02-deadbeef", "03-deadbeef"])
        for prompt in prompts:
            self.assertIn("Application log:\n", prompt)
            self.assertIn("summarise_log(lines)", prompt)

    def test_ollama_prompt_calibration_targets_prompt_tokens(self):
        mod = load_focused()
        # Simulate Qwen3.8 (~21 tokens/line, 60 base tokens).
        estimated = mod.estimate_prompt_lines(4096, base_tokens=60, probe_lines=150, probe_tokens=60 + 150 * 21)
        self.assertEqual(estimated, 192)

        seen_prompts: list[str] = []

        def fake_generate(port, tag, prompt_text, profile, num_predict=mod.OUTPUT_TOKENS, require_eval=True):
            seen_prompts.append(prompt_text)
            self.assertEqual(num_predict, 1)
            self.assertFalse(require_eval)
            log_lines = sum(1 for ln in prompt_text.splitlines() if " worker=" in ln)
            prompt_n = 60 + log_lines * 21
            return {
                "ttft_ms": 10.0,
                "total_ms": 10.0,
                "prefill_tps": 1000.0,
                "decode_tps": 0.0,
                "timings": {"prompt_n": prompt_n, "predicted_n": 1},
            }

        step_counter = [0]
        with mock.patch.object(mod, "ollama_generate", side_effect=fake_generate):
            target_lines, base_tokens = mod.calibrate_ollama_prompt_lines(
                11435,
                "benchmark-qwen",
                {"sampling": {}},
                "cafebabe",
                step_counter,
            )
        self.assertEqual(base_tokens, 60)
        self.assertEqual(target_lines, 192)
        self.assertEqual(step_counter[0], 2)
        self.assertEqual(len(set(p.splitlines()[0] for p in seen_prompts)), 2)

    def test_peak_vram_bytes_sums_vram_and_gtt_per_card(self):
        mod = load_focused()
        # Strix Halo unified memory: 0.5 GiB VRAM carveout + ~46.8 GiB GTT.
        apu_peaks = {
            "card1/mem_info_preempt_used": 440_565_760,
            "card1/mem_info_vram_used": 528_506_880,
            "card1/mem_info_vis_vram_used": 528_506_880,
            "card1/mem_info_gtt_used": 50_224_361_472,
        }
        self.assertEqual(mod.peak_vram_bytes(apu_peaks), 528_506_880 + 50_224_361_472)

        # Discrete GPU with VRAM only.
        dgpu_peaks = {"card1/mem_info_vram_used": 10 * 1024 ** 3}
        self.assertEqual(mod.peak_vram_bytes(dgpu_peaks), 10 * 1024 ** 3)

        # Multi-card picks the highest per-card (vram + gtt) total.
        multi_peaks = {
            "card0/mem_info_vram_used": 2 * 1024 ** 3,
            "card0/mem_info_gtt_used": 1 * 1024 ** 3,
            "card1/mem_info_vram_used": 1 * 1024 ** 3,
            "card1/mem_info_gtt_used": 20 * 1024 ** 3,
        }
        self.assertEqual(mod.peak_vram_bytes(multi_peaks), 21 * 1024 ** 3)
        self.assertIsNone(mod.peak_vram_bytes(None))


if __name__ == "__main__":
    unittest.main()
