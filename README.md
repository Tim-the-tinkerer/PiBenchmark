# Pi Benchmark

A native macOS app that races three pieces of your Mac to compute π: the **CPU**,
the **GPU (Metal)**, and the **Neural Engine (Core ML)**. Each lane uses the
algorithm that suits its hardware, shows live progress, throughput, and a π
preview, and reports your core count and GPU name.

## The three lanes

- **CPU — exact decimal digits.** A Machin arctan series in Python big-integers,
  spread evenly across every core (interleaved work assignment, incremental
  powers). Computes real, verifiable decimal digits of π, up to 500K.

- **GPU — exact hex digits.** The Bailey–Borwein–Plouffe formula on a Metal
  compute shader, one thread per digit. Each thread does exact integer modular
  exponentiation, so the hexadecimal digits are genuinely correct (not just the
  first handful). Because Apple GPUs have no `double`, the per-digit fractional
  sum runs in Kahan-compensated float32 — rock solid into the thousands of
  digits and beyond, with graceful degradation far out.

- **NPU — Neural Engine throughput (with a π party trick).** This lane is a
  *throughput* benchmark, not a digit cruncher. Every inference throws a fresh
  batch of random darts at a quarter circle (Monte Carlo) and runs a real matmul
  on the Neural Engine. The app tallies the darts into a running π **estimate**
  and measures how many inferences per second your ANE sustains. The batch size
  auto-calibrates to a target inference rate, and the compute-plan card shows how
  much of the work Core ML actually placed on the ANE.

## Requirements

- macOS 14 or later (14.4+ to see the Core ML compute plan)
- Apple Silicon or an Intel Mac with Metal support
- `python3` on PATH (for the CPU lane)

## Build & Run

```bash
cd PiBenchmark
python3 Scripts/generate-npu-model.py   # builds the Core ML package
swift run PiBenchmarkApp                 # run directly
./Scripts/build-app.sh                   # or build Pi Benchmark.app
open "dist/Pi Benchmark.app"
```

Verify all three lanes:

```bash
swift run PiVerify
```

## Notes — read this before comparing the numbers

- **The lanes aren't directly comparable.** CPU reports *decimal* digits, GPU
  reports *hexadecimal* digits, and NPU reports *inferences* — three different
  units. "Digits per second" means something different in each lane, so treat
  the head-to-head as entertainment, not a controlled measurement.

- **CPU is the one to trust for real precision.** Want a verifiable, exact π to
  many digits? Use CPU mode. Its first digits should read `3.14159265358979…`.

- **GPU digits are hex.** They should start `3.243F6A8885A308D3…`. The math is
  exact via integer modpow; the float32 accumulation is the eventual ceiling, so
  very deep digits can drift (the UI flags how many are considered reliable).

- **The NPU π is a Monte Carlo *estimate*, by design.** Monte Carlo converges
  like 1/√N, so the estimate is deliberately low-precision and shown only to the
  digits the sample count justifies. The point of this lane is ANE throughput —
  the π readout is the fun part, not the deliverable.

- **Where does the NPU actually run?** Core ML decides per operation. The
  compute-plan card (and its ANE-share bar) shows the split. If it says CPU,
  power monitors like mactop will show the ANE idle — that's honest, not a bug.

## Packaging

Ship `Sources/`, `Scripts/`, `Package.swift`, and bundled resources — not `.venv*`,
`.build/`, or `dist/` (see `.gitignore`).

See [CHANGELOG-pi-benchmark-fixes.md](CHANGELOG-pi-benchmark-fixes.md) for a
detailed account of the GPU, CPU, and NPU correctness fixes.