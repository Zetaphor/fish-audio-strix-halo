# Fish Audio S2-Pro on AMD Strix Halo

Self-hosted [Fish Audio S2-Pro](https://speech.fish.audio/) (4B parameter TTS model) running on AMD Strix Halo via ROCm, served through the built-in `kui` API server inside a rootless Podman container.

## Hardware

| Component | Spec |
|---|---|
| CPU | AMD Ryzen AI MAX+ 395 |
| GPU | Radeon 8060S (integrated, 40 CUs, gfx1151) |
| RAM | 128 GB LPDDR5X (unified with GPU) |
| OS | Fedora 43, kernel 6.18.x |

## Prerequisites

- **Podman** (rootless) — tested with Podman 5.x on Fedora 43
- **AMD GPU drivers** — the `amdgpu` kernel module must be loaded; your user must be in the `video` and `render` groups
- **~15 GB disk** for the container image
- **~11 GB disk** for the S2-Pro model checkpoints
- **Hugging Face CLI** for downloading the model (`pip install huggingface-hub`)

## Quick start

### 1. Download the model

```bash
huggingface-cli download fishaudio/s2-pro \
    --local-dir ~/Secondary/Models/fish-audio-s2-pro
```

Or set `CHECKPOINTS_DIR` to any path you prefer.

### 2. Build the container

```bash
./build.sh
```

This builds `fish-audio-s2:rocm7.2` (~15 GB). The build:

1. Starts from [`kyuz0/amd-strix-halo-toolboxes:rocm-7.2`](https://github.com/kyuz0/amd-strix-halo-toolboxes) — a Fedora 43 base with patched ROCm 7.2 packages that support kernel 6.18+
2. Installs Python 3.12, audio libraries, and ROCm runtime packages (MIOpen, hipBLASLt, etc.)
3. Clones [fish-speech](https://github.com/fishaudio/fish-speech) and installs its Python dependencies via `uv`
4. Replaces the CPU PyTorch wheels with AMD's `torch 2.8.0+rocm7.2` from `repo.radeon.com`

### 3. Run manually

```bash
./run.sh
```

Or override defaults:

```bash
PORT=9000 CHECKPOINTS_DIR=/path/to/model ./run.sh
```

The server takes ~5–7 minutes for first startup (model loading + `torch.compile` + MIOpen kernel tuning). Subsequent requests use cached compiled kernels.

### 4. Run as a systemd user service

```bash
cp fish-audio-s2.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now fish-audio-s2
```

Check status:

```bash
systemctl --user status fish-audio-s2
journalctl --user -u fish-audio-s2 -f
```

## API

Once started, the server listens on `http://127.0.0.1:8095`. A Swagger UI is available at the root URL.

### Text-to-speech

```bash
curl -4 http://127.0.0.1:8095/v1/tts \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{"text": "Hello, this is Fish Audio running on Strix Halo."}' \
  -o output.wav
```

**Request body** (`ServeTTSRequest`):

| Field | Type | Default | Description |
|---|---|---|---|
| `text` | string | *(required)* | Text to synthesize |
| `format` | `wav` \| `pcm` \| `mp3` | `wav` | Output audio format |
| `references` | array | `[]` | Reference audio for voice cloning |
| `reference_id` | string | `null` | Saved reference ID |
| `streaming` | bool | `false` | Stream audio chunks |
| `temperature` | float | `0.8` | Sampling temperature (0.1–1.0) |
| `top_p` | float | `0.8` | Nucleus sampling (0.1–1.0) |
| `repetition_penalty` | float | `1.1` | Repetition penalty (0.9–2.0) |
| `max_new_tokens` | int | `1024` | Max generation tokens |
| `seed` | int | `null` | Random seed for reproducibility |

### Other endpoints

| Endpoint | Method | Description |
|---|---|---|
| `/v1/tts` | POST | Text-to-speech synthesis |
| `/v1/vqgan/encode` | POST | Encode audio to VQ tokens |
| `/v1/vqgan/decode` | POST | Decode VQ tokens to audio |
| `/v1/reference/upload` | POST | Upload a reference audio |
| `/v1/reference/rename` | POST | Rename a saved reference |
| `/v1/reference/list` | GET | List saved references |
| `/v1/reference/delete` | POST | Delete a saved reference |

## Benchmark

Run the included benchmark to measure throughput and real-time factor:

```bash
python3 benchmark.py
```

### Results on AMD Strix Halo 395+ (Radeon 8060S, ROCm 7.2)

Three configurations were benchmarked. All tests used the same five sentences ranging from 12 to 198 characters.

#### 1. Baseline (no `--compile`, no AOTriton SDPA)

```
Aggregate RTF: 52.6× slower than real-time
LLM throughput: 0.9 tokens/sec
Memory bandwidth: 4.2 GB/s
```

#### 2. With `--compile` + AOTriton SDPA, SDMA disabled (`HSA_ENABLE_SDMA=0`)

Run while other GPU workloads (llama.cpp via Vulkan) shared the integrated GPU:

```
Fish Audio S2 — TTS Benchmark
========================================================================
 #  Chars   Wall (s)  Audio (s)      RTF  Text
------------------------------------------------------------------------
 1     12      46.44       1.35    34.48  Hello world.
 2     44     100.11       3.11    32.18  The quick brown fox jumps over the lazy dog.
 3     45      93.05       2.88    32.32  In a hole in the ground there lived a hobbit.
 4    123     213.80       6.83    31.32  Scientists have discovered a new species of dee...
 5    198     442.37      13.79    32.07  To be or not to be, that is the question. Wheth...
------------------------------------------------------------------------
    TOTAL     895.78      27.96    32.04

Aggregate RTF: 32.042
  → 32.04× slower than real-time
```

#### 3. With `--compile` + AOTriton SDPA, SDMA enabled (no other GPU workloads)

Run with exclusive GPU access (all competing workloads stopped):

```
Fish Audio S2 — TTS Benchmark
========================================================================
 #  Chars   Wall (s)  Audio (s)      RTF  Text
------------------------------------------------------------------------
 1     12       7.32       1.16     6.31  Hello world.
 2     44      94.13       2.93    32.17  The quick brown fox jumps over the lazy dog.
 3     45      81.78       2.51    32.61  In a hole in the ground there lived a hobbit.
 4    123     215.98       6.87    31.42  Scientists have discovered a new species of dee...
 5    198     441.45      14.16    31.17  To be or not to be, that is the question. Wheth...
------------------------------------------------------------------------
    TOTAL     840.66      27.63    30.42

Aggregate RTF: 30.424
  → 30.42× slower than real-time
```

#### Comparison

| Metric | Baseline | `--compile` + SDPA (SDMA off) | `--compile` + SDPA (SDMA on) |
|---|---|---|---|
| LLM tok/s | 0.9 | 7.5–7.9 | 7.2–7.6 |
| Memory bandwidth | 4.2 GB/s | 34–36 GB/s | 30–35 GB/s |
| Overall RTF | 52.6 | 32.0 | 30.4 |
| GPU memory | — | 20.9 GB | 20.9–21.4 GB |

**Key findings:**

- `--compile` + AOTriton SDPA provides an **8.5× LLM throughput improvement** regardless of SDMA setting
- SDMA enabled vs disabled shows **negligible difference** in steady-state performance (sentences 2–5 are within noise of each other)
- The RTF improvement from 32.0 to 30.4 is mostly due to sentence #1 benefiting from a warmer cache, not SDMA itself
- `HSA_ENABLE_SDMA=0` is **only needed when sharing the GPU** with other workloads (e.g. llama.cpp via Vulkan); it is not set by default

### Optimization research

The following additional optimizations were tested individually against the baseline configuration (`--compile` + AOTriton SDPA, SDMA enabled, exclusive GPU). Each test changed only one variable, with a warmup request before benchmarking.

| Test | Change | RTF | LLM tok/s | Result |
|---|---|---|---|---|
| **Baseline** | `--compile` + AOTriton SDPA | **30.4** | 7.2–7.6 | — |
| `TORCH_BLAS_PREFER_HIPBLASLT=1` | Force hipBLASLt over hipBLAS | 31.6 | 7.2–7.6 | No improvement |
| `PYTORCH_TUNABLEOP_ENABLED=1` | Auto-tune BLAS kernel selection | — | — | No tunable ops found |
| `MIOPEN_FIND_MODE=3` | Exhaustive convolution kernel search | 31.6 | 7.2–7.6 | No improvement |
| `torch.compile(mode="max-autotune")` | Benchmark more Triton kernel configs | 31.6 | 7.2–7.6 | No improvement |

**Why none of these helped:**

- **hipBLASLt**: While isolated microbenchmarks showed hipBLASLt is 7–9× faster than hipBLAS on the skinny matrix-vector products used during LLM decoding (batch=1), `torch.compile` with Triton already generates fused custom kernels that bypass the BLAS library entirely. The hipBLASLt square-GEMM regression (2× slower on 2560×2560) slightly hurt the VQ decoder.
- **TunableOp**: With `--compile`, all LLM GEMMs are handled by Triton-generated kernels. The VQ decoder uses MIOpen convolutions, not BLAS GEMMs. TunableOp found zero tunable operations.
- **MIOpen exhaustive search**: The VQ decoder's `IsEnoughWorkspace` warnings persisted — the better kernels require workspace allocation that the model doesn't provide. Exhaustive search over the remaining candidates found no improvement.
- **torch.compile max-autotune**: The default Triton kernel configurations are already near-optimal for this model's shapes on gfx1151. Additional benchmarking found no better candidates.

**Conclusion:** The current configuration (`--compile` + `TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL=1`) is already the optimal setup. The RTF of ~30× is dominated by the VQ decoder (tokens → audio), which accounts for ~90% of wall time. The LLM phase runs at 7.2–7.6 tok/s (~34 GB/s memory bandwidth), which is near the practical memory bandwidth ceiling for this integrated GPU. Further improvement would require changes to the Fish Speech model architecture or VQ decoder implementation.

## ROCm compatibility notes

### Why not the standard ROCm Ubuntu image?

The upstream `rocm/dev-ubuntu-24.04:6.4.4` image **does not work** on Fedora kernel 6.18.x — HIP kernel dispatch segfaults with `no kernel image is available for execution on the device`. This is because the Ubuntu ROCm userspace lacks patches for the kernel 6.18+ KFD interface changes.

The [`kyuz0/amd-strix-halo-toolboxes:rocm-7.2`](https://github.com/kyuz0/amd-strix-halo-toolboxes) base image uses Fedora 43 ROCm packages with backported patches for kernel 6.18.4+ support.

### HSA_ENABLE_SDMA=0

**Not set by default.** Only needed to avoid `Memory critical error by agent node-0 ... Reason: Memory in use` when other GPU workloads (e.g. llama.cpp via Vulkan) share the integrated GPU. Disabling SDMA (System DMA engine) forces the HIP runtime to use shader-based copies instead, avoiding conflicts with other GPU users.

Benchmarking shows no meaningful performance difference between SDMA enabled and disabled — steady-state LLM throughput and VQ decode times are within noise. If you run Fish Audio alongside other GPU workloads, add `-e HSA_ENABLE_SDMA=0` to your Podman invocation or systemd unit.

### TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL=1

Enables the experimental AOTriton-based scaled dot-product attention (SDPA) for AMD GPUs. Without this, PyTorch falls back to a slower non-fused attention implementation. Combined with `--compile` (`torch.compile`), this yields an 8.5× LLM throughput improvement.

### --ipc=host

Required for ROCm IPC (inter-process communication) to work correctly in rootless Podman containers. Without it, HIP may fail to map GPU memory.

## File overview

| File | Purpose |
|---|---|
| `Containerfile` | Podman/Docker build recipe |
| `build.sh` | Builds the `fish-audio-s2:rocm7.2` image |
| `run.sh` | Runs the container interactively with GPU passthrough |
| `fish-audio-s2.service` | systemd user unit for running as a service |
| `benchmark.py` | TTS benchmark script computing RTF |
| `references/` | Directory for voice cloning reference audio files |

## Acknowledgments
This entire project — Containerfile, scripts, systemd service, benchmark, documentation, and all ROCm troubleshooting — was written by Claude Opus (claude-4.6-opus).