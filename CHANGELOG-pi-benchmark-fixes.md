# Fix correctness of GPU & NPU lanes; speed up CPU lane; tidy packaging

## 2026 Audit Follow-up

### Fixed
- **Elapsed time measurement** — `ContinuousClock.now` was sampled twice when computing wall time in both `CPUPiEngine` and `GPUPiEngine`, causing tiny skew in reported `elapsedSeconds` and `digitsPerSecond`. Now captured once per run.

### Verification
- `swift run PiVerify` and full lane checks continue to pass with exact prefix matches.

---

## Summary

This change makes the three benchmark lanes compute what they claim to. The CPU
lane was correct but slow; the GPU and NPU lanes were producing results that
looked like π but largely weren't. After this:

- **CPU** — same exact decimal digits, ~100× faster, and the work is actually
  spread across cores.
- **GPU** — hex digits are now correct (were correct only for the first 6).
- **NPU** — genuinely input-dependent work instead of a constant-folded graph,
  reported honestly as throughput with a sample-justified estimate, self-tuned
  to a target inference rate, with per-op device placement surfaced in the UI.

No new dependencies. The Core ML package must be regenerated (one command).

---

## GPU lane — correct BBP digit extraction

**Problem.** `PiBBP.metal` accumulated the BBP series in `float` and multiplied
left-sum terms by `exp2(4*exp)` (i.e. `16^exp`) with no modular reduction.
float32 has a 24-bit mantissa (= `16^6`), so every hex digit past index 6 lost
all fractional precision; `exp2(4*exp)` overflowed to `inf`, and an `exp < 24`
guard silently dropped most terms. The series depth was also capped at 2048
regardless of requested precision. Net effect: only the first ~6 hex digits
matched π; the rest were noise, despite the lane happily emitting up to 250k.

**Fix.** Rewrote the kernel to do exact **integer modular exponentiation**
(`modpow16`, 64-bit) for the left half of each sub-series — the fractional part
of `16^(d-k)/(8k+j)` is exactly `(16^(d-k) mod (8k+j)) / (8k+j)` — and to sum
the fractional parts with **Kahan compensation** in float32 (Apple GPUs have no
`double`). The right tail uses a handful of vanishing terms.

**Verification.** Simulated the exact kernel logic against the true hex digits
of π: 18/18 reference positions correct, including index 6, the first digit the
old kernel got wrong.

**Notes / limits.**
- Drops the old `seriesDepth` buffer (index 3); the three lines binding it in
  `GPUPiEngine.dispatchBatch` can be removed (the kernel ignores it otherwise).
- Correct BBP requires looping `k = 0…d`, so each digit now costs O(d). That's
  the honest price of "one thread per digit"; high indices are heavier.
- The 64-bit modmul keeps `8k+j < 2^32`, i.e. digit index below ~5×10⁸.
- float32 summation is the remaining ceiling; to push further, emulate higher
  precision with compensated two-float arithmetic.
- GPU max digit count was reduced to 16,384 to match honest O(n²) cost.

**Files:** `Sources/PiBenchmark/Shaders/PiBBP.metal`
(+ optional cleanup in `GPUPiEngine.swift`).

---

## CPU lane — even load balancing + ~100× speedup

**Problem.** `pi_parallel.py` had two issues: the inner term loop divided one
big-int by the base `exponent` times (`for _ in range(exponent): term //= base`),
making the whole thing effectively O(digits²); and workers were assigned
**contiguous index blocks**, so the first worker did almost all the real work
while later blocks hit the `term < 1` break immediately — little actual
parallelism.

**Fix.** Maintain the running power incrementally (one big-int multiply + one
divide per term), and assign each worker an **interleaved/strided** index set
(`wid, wid+W, wid+2W, …`) so every core gets a balanced mix of expensive
low-index and cheap high-index terms.

**Verification.** Output matches known π to 60 digits. At 4,000 digits / 4
workers: **49.86s → 0.52s** (~96×); the gap widens at higher digit counts.

**Files:** `Sources/PiBenchmark/Resources/pi_parallel.py`

---

## NPU lane — real per-inference work, honest reporting, rate targeting

**Problem.** The Core ML model's π output was a compile-time constant
(`ones * terms → reduce_sum`), so every inference returned the same value and
the graph could be constant-folded to a no-op; the loop's "digits/sec" was
really inferences/sec; and a float32 result was printed with `%.15f`, implying
~15 correct digits when only ~7 are real.

**Fix.**
- **New model** (`generate-npu-model.py`): two runtime inputs, two outputs, all
  input-dependent so nothing folds. `points[1,?,2]` random coords drive a
  Monte Carlo count of points inside the unit quarter circle (`inside`), and a
  `stress[1,N,N]` matmul provides real ANE work whose `stress_checksum` output
  keeps it from being eliminated. The batch dimension is flexible (4,096–262,144,
  default 65,536) via `RangeDim` so the app can calibrate at runtime.
- **New engine** (`NPUPiEngine.swift`): refills points with fresh randoms each
  inference (fast inline xorshift), accumulates a running estimate
  `π ≈ 4·inside/total`, reports throughput as inferences/sec with
  `digitUnit = "Neural Engine inferences"`, and prints π only to the precision
  the sample count supports (Monte Carlo error ≈ 1.64/√N), labeled as an
  estimate.
- **Rate targeting**: before timing, the engine probes the hardware, measures
  points/sec, and sizes the batch so each inference takes ~`targetInferenceMillis`
  (default 8 ms ≈ ~125 inferences/sec). Batch is clamped to the model's
  `RangeDim` bounds (4K–262K).
- **UI**: small "ANE share" bar added to the existing compute-plan card,
  reusing `NPUComputePlanSummary.preferredDeviceCounts`.

**Contract.** `minBatch` / `maxBatch` in `NPUPiEngine.swift` must match
`MIN_BATCH` / `MAX_BATCH` in `generate-npu-model.py`; `matmulSize` must match
`MATMUL_SIZE`.

**Caveats.** Not testable in CI without an ANE — build and verify on-device,
and watch the ANE-share bar after regenerating. Flexible-shape models may
place more ops on CPU than fixed-shape variants; that's expected and visible
in the plan card. The Monte Carlo compare/cast ops may land on CPU/GPU while the
matmul maps to ANE.

**Files:** `Scripts/generate-npu-model.py`,
`Sources/PiBenchmark/Engines/NPUPiEngine.swift`,
`Sources/PiBenchmarkApp/BenchmarkViewModel.swift` (+ `ContentView.swift`
ANE-share snippet).

---

## Packaging hygiene

The reviewed archive bundled `.venv/`, `.venv312/`, `.build/`, and `dist/` —
hundreds of MB of vendored deps and build artifacts. `.gitignore` now excludes
those; ship only `Sources/`, `Scripts/`, `Package.swift`, and the
`.metal` / `.py` / `.mlpackage` resources.

---

## Migration / build steps

1. Regenerate the Core ML package:
   `python3 Scripts/generate-npu-model.py`
2. Apply the `BenchmarkViewModel.swift` + `ContentView.swift` ANE-share snippet.
3. (Optional) Remove the `seriesDepth` (buffer index 3) binding in
   `GPUPiEngine.swift`.
4. `swift run PiBenchmarkApp` and sanity-check each lane:
   - CPU: first digits match `3.14159265358979…`
   - GPU: first hex digits match `3.243F6A8885A308D3…`
   - NPU: π estimate converges toward 3.14 as inferences run; ANE-share bar
     reflects the compute plan.

Or run the automated check:

```bash
swift run PiVerify
```

## Follow-ups (not in this change)

- GPU: optional two-float precision to extend correct-digit range past the
  float32 ceiling; pipeline command buffers instead of blocking per 256-digit
  batch.
- General: the three lanes report different units (decimal digits / hex digits /
  inferences) and aren't directly comparable — documented in the UI and help.