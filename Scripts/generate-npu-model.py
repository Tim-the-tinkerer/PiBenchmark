#!/usr/bin/env python3
"""Generate the NPU throughput model with a FLEXIBLE points batch dimension.

Same idea as before -- every output depends on a runtime input, so nothing is
constant-folded -- but the Monte Carlo `points` input now has a symbolic batch
size. That lets the app pick the batch at runtime to hit a target inference
rate, instead of baking a magic number into the model.

  inputs : points[1, ?, 2]  (flexible batch),  stress[1, N, N]
  outputs: inside[1],        stress_checksum[1]

Caveat worth knowing: flexible-shape Core ML models more often get placed off
the ANE (Core ML can't pre-plan a fixed-size graph). Check the compute-plan
card after regenerating -- if ANE share drops, switch back to a fixed batch by
replacing `batch_dim` with an integer.
"""

import sys
from pathlib import Path

import coremltools as ct
import numpy as np
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import get_new_symbol, types

MIN_BATCH = 4_096        # must match NPUPiEngine.minBatch
MAX_BATCH = 262_144      # must match NPUPiEngine.maxBatch
DEFAULT_BATCH = 65_536   # default/example batch; runtime may choose another
MATMUL_SIZE = 512        # ANE matmul stress dimension

# Symbolic batch dimension -> flexible input shape.
batch_dim = get_new_symbol()


@mb.program(
    input_specs=[
        mb.placeholder(shape=(1, batch_dim, 2), dtype=types.fp32, name="points"),
        mb.placeholder(shape=(1, MATMUL_SIZE, MATMUL_SIZE), dtype=types.fp32, name="stress"),
    ]
)
def pi_npu_program(points, stress):
    # Monte Carlo: count points with x^2 + y^2 <= 1 (works with symbolic batch).
    squared = mb.mul(x=points, y=points)                  # [1, ?, 2]
    radius2 = mb.reduce_sum(x=squared, axes=[2])          # [1, ?]
    one = mb.const(val=np.float32(1.0))
    inside_mask = mb.less_equal(x=radius2, y=one)         # bool [1, ?]
    inside_f = mb.cast(x=inside_mask, dtype="fp32")       # [1, ?]
    inside = mb.reduce_sum(x=inside_f, axes=[1], name="inside")  # [1]

    # Real workload on the runtime `stress` input; checksum keeps it alive.
    weights = mb.const(val=(np.random.randn(MATMUL_SIZE, MATMUL_SIZE).astype(np.float32) * 0.01))
    mm = mb.matmul(x=stress, y=weights)                   # [1, N, N]
    stress_checksum = mb.reduce_sum(x=mm, axes=[1, 2], name="stress_checksum")  # [1]

    return inside, stress_checksum


def main(output_dir: Path) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)
    points_shape = ct.Shape(
        shape=(
            1,
            ct.RangeDim(lower_bound=MIN_BATCH, upper_bound=MAX_BATCH, default=DEFAULT_BATCH),
            2,
        )
    )
    mlmodel = ct.convert(
        pi_npu_program,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.macOS14,
        compute_precision=ct.precision.FLOAT32,
        inputs=[
            ct.TensorType(shape=points_shape, name="points"),
            ct.TensorType(shape=(1, MATMUL_SIZE, MATMUL_SIZE), name="stress"),
        ],
    )
    mlmodel.author = "Pi Benchmark"
    mlmodel.short_description = (
        "Neural Engine throughput: Monte Carlo pi (flexible batch) + matmul "
        "stress; both input-dependent so nothing is constant-folded."
    )
    package_path = output_dir / "PiNPU.mlpackage"
    mlmodel.save(str(package_path))
    print(f"Wrote {package_path}")
    print(f"  inputs : points[1, {MIN_BATCH}..{MAX_BATCH}, 2] (default {DEFAULT_BATCH}), stress[1, {MATMUL_SIZE}, {MATMUL_SIZE}]")
    print(f"  outputs: inside[1], stress_checksum[1]  (default batch {DEFAULT_BATCH})")


if __name__ == "__main__":
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("Sources/PiBenchmark/Resources/PiNPU.mlpackage")
    main(out)