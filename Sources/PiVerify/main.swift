import Foundation
@preconcurrency import PiBenchmark

func check(_ name: String, _ condition: Bool) {
    if condition {
        print("✓ \(name)")
    } else {
        print("✗ \(name)")
        exit(1)
    }
}

do {
    let cpu = CPUPiEngine()
    let cpuResult = try cpu.compute(digits: 50, progress: { _ in }, isCancelled: { false })
    let expectedDecimal = "3.14159265358979323846264338327950288419716939937510"
    print("  CPU got: \(cpuResult.digits)")
    check("CPU pi prefix", cpuResult.digits.hasPrefix(expectedDecimal))
    print("  CPU: \(String(format: "%.3f", cpuResult.elapsedSeconds))s, \(Int(cpuResult.digitsPerSecond))/s")

    let gpu = try GPUPiEngine()
    let expectedHex = "3.243F6A8885A308D313198A2E03707344A4093822299F31D0"
    let gpuResult = try gpu.compute(digits: 48, progress: { _ in }, isCancelled: { false })
    print("  GPU got: \(gpuResult.digits)")
    check("GPU pi hex prefix", gpuResult.digits.hasPrefix(expectedHex))
    print("  GPU: \(String(format: "%.4f", gpuResult.elapsedSeconds))s")

    let npu = try NPUPiEngine()
    let npuResult = try npu.compute(digits: 50, progress: { _ in }, isCancelled: { false })
    print("  NPU got: \(npuResult.digits) (\(npu.backendSummary))")
    check("NPU pi approx", npuResult.digits.hasPrefix("3.14"))

    if #available(macOS 14.4, *) {
        if let plan = await npu.loadComputePlanSummary() {
            print("  NPU plan: \(plan.summaryLine)")
            for line in plan.detailLines {
                print("    \(line)")
            }
        } else {
            print("  NPU plan: unavailable")
        }
    }

    print("All checks passed.")
} catch {
    print("Verification failed: \(error)")
    exit(1)
}