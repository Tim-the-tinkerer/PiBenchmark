import CoreML
import Foundation

/// NPU lane = honest Neural Engine THROUGHPUT benchmark with runtime batch
/// calibration.
///
/// Each inference feeds the model a fresh batch of random points (output depends
/// on input -> never constant-folded) plus a matmul stress input. We accumulate
/// inside/total across inferences for a running Monte Carlo estimate
/// (pi ~= 4 * inside / total).
///
/// Before the timed run, the engine PROBES the hardware and sizes the points
/// batch so each inference takes ~`targetInferenceMillis` -- i.e. it targets a
/// specific inference rate (~1000 / targetInferenceMillis per second) regardless
/// of which Mac it runs on. Requires the flexible-batch model produced by
/// generate-npu-model.py; if the model's `points` input is fixed, it gracefully
/// falls back to the model's declared batch.
public struct NPUPiEngine: PiEngine, @unchecked Sendable {
    public let device: ComputeDevice = .npu
    public let digitUnit = "Neural Engine inferences"
    public let maxDigits = 200_000

    public let backendSummary: String
    public let compiledModelURL: URL
    public let modelConfiguration: MLModelConfiguration

    private let model: MLModel
    private let stressInput: MLMultiArray

    private static let matmulSize = 512          // must match MATMUL_SIZE in the generator
    private static let targetInferenceMillis = 8.0   // ~125 inferences/sec target
    private static let probeBatch = 16_384
    private static let probeCount = 5
    private static let minBatch = 4_096
    private static let maxBatch = 262_144

    public init() throws {
        guard let modelURL = PiBenchmarkResourceBundle.bundle.url(forResource: "PiNPU", withExtension: "mlpackage") else {
            throw BenchmarkError.npuUnavailable
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine

        let compiledURL = try MLModel.compileModel(at: modelURL)
        compiledModelURL = compiledURL
        modelConfiguration = configuration
        model = try MLModel(contentsOf: compiledURL, configuration: configuration)
        backendSummary = "Core ML throughput (ANE if available)"

        guard let stress = try? MLMultiArray(
            shape: [1, NSNumber(value: Self.matmulSize), NSNumber(value: Self.matmulSize)],
            dataType: .float32
        ) else {
            throw BenchmarkError.computationFailed("Failed to allocate Core ML stress buffer.")
        }
        let sp = stress.dataPointer.bindMemory(to: Float.self, capacity: stress.count)
        for i in 0..<stress.count { sp[i] = 0.01 }
        stressInput = stress
    }

    public func compute(
        digits: Int,
        progress: @escaping @Sendable (BenchmarkProgress) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> BenchmarkResult {
        guard digits >= 1, digits <= maxDigits else {
            throw BenchmarkError.invalidDigitCount
        }

        var rng = XorShift128(seed: 0x9E3779B9)

        // ---- Calibrate batch to hit the target inference rate -------------
        progress(BenchmarkProgress(fraction: 0.03, message: "Calibrating Neural Engine batch size…"))
        if isCancelled() { throw BenchmarkError.cancelled }

        let batch = (try? calibrateBatch(rng: &rng, isCancelled: isCancelled))
            ?? declaredBatch()
            ?? Self.probeBatch

        guard let points = try? makePoints(batch: batch) else {
            throw BenchmarkError.computationFailed("Failed to allocate Core ML points buffer.")
        }
        let pointsPtr = points.dataPointer.bindMemory(to: Float.self, capacity: points.count)

        // ---- Timed run ----------------------------------------------------
        let start = ContinuousClock.now
        var totalInside = 0.0
        var totalPoints = 0.0
        let progressStride = max(1, digits / 100)

        for iteration in 0..<digits {
            if isCancelled() { throw BenchmarkError.cancelled }

            for i in 0..<(batch * 2) { pointsPtr[i] = rng.nextUnitFloat() }
            let inside = try runInference(points: points)
            totalInside += inside
            totalPoints += Double(batch)

            if iteration % progressStride == 0 || iteration == digits - 1 {
                let est = totalPoints > 0 ? 4.0 * totalInside / totalPoints : 0
                let fraction = 0.1 + (Double(iteration + 1) / Double(digits)) * 0.85
                progress(BenchmarkProgress(
                    fraction: fraction,
                    message: "Inference \(iteration + 1)/\(digits) · batch \(batch) · π ≈ \(String(format: "%.4f", est))"
                ))
            }
        }

        let elapsed = Double(start.duration(to: .now).components.seconds)
            + Double(start.duration(to: .now).components.attoseconds) / 1e18
        let rate = Double(digits) / max(elapsed, 1e-9)

        // Show pi only to the precision the sample count actually supports.
        let piEstimate = totalPoints > 0 ? 4.0 * totalInside / totalPoints : 0
        let stdError = 1.64 / max(sqrt(totalPoints), 1)
        let decimals = max(1, min(4, Int(floor(-log10(max(stdError, 1e-9))))))
        let estStr = String(format: "%.\(decimals)f", piEstimate)
        let digitsString = "\(estStr)  (Monte Carlo estimate, \(formattedCount(totalPoints)) samples)"

        progress(BenchmarkProgress(fraction: 1.0, message: "Done"))

        return BenchmarkResult(
            digits: digitsString,
            digitCount: digits,
            elapsedSeconds: elapsed,
            digitsPerSecond: rate,
            device: device,
            digitUnit: digitUnit
        )
    }

    @available(macOS 14.4, *)
    public func loadComputePlanSummary() async -> NPUComputePlanSummary? {
        await NPUComputePlanInspector.summarize(
            compiledModelURL: compiledModelURL,
            configuration: modelConfiguration
        )
    }

    // MARK: - Calibration

    /// Runs a few probe inferences, measures points/sec, and sizes the batch so
    /// one inference takes ~`targetInferenceMillis`. Throws if the model can't
    /// accept the probe batch (i.e. it's a fixed-shape model) so the caller can
    /// fall back to the declared batch.
    private func calibrateBatch(
        rng: inout XorShift128,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> Int {
        let probe = try makePoints(batch: Self.probeBatch)
        let ptr = probe.dataPointer.bindMemory(to: Float.self, capacity: probe.count)

        // One warmup (compilation / first-run cost excluded from timing).
        for i in 0..<(Self.probeBatch * 2) { ptr[i] = rng.nextUnitFloat() }
        _ = try runInference(points: probe)

        let clock = ContinuousClock.now
        for _ in 0..<Self.probeCount {
            if isCancelled() { throw BenchmarkError.cancelled }
            for i in 0..<(Self.probeBatch * 2) { ptr[i] = rng.nextUnitFloat() }
            _ = try runInference(points: probe)
        }
        let elapsed = Double(clock.duration(to: .now).components.seconds)
            + Double(clock.duration(to: .now).components.attoseconds) / 1e18

        let pointsPerSecond = Double(Self.probeBatch * Self.probeCount) / max(elapsed, 1e-9)
        let targetPoints = pointsPerSecond * (Self.targetInferenceMillis / 1000.0)
        return min(Self.maxBatch, max(Self.minBatch, Int(targetPoints.rounded())))
    }

    /// The batch dimension declared in the model (fallback for fixed models or
    /// if calibration fails).
    private func declaredBatch() -> Int? {
        guard let constraint = model.modelDescription.inputDescriptionsByName["points"]?.multiArrayConstraint else {
            return nil
        }
        let shape = constraint.shape.map { $0.intValue }
        guard shape.count == 3, shape[1] > 0 else { return nil }
        return shape[1]
    }

    // MARK: - Inference helpers

    private func makePoints(batch: Int) throws -> MLMultiArray {
        try MLMultiArray(shape: [1, NSNumber(value: batch), 2], dataType: .float32)
    }

    private func runInference(points: MLMultiArray) throws -> Double {
        let provider = try MLDictionaryFeatureProvider(dictionary: [
            "points": MLFeatureValue(multiArray: points),
            "stress": MLFeatureValue(multiArray: stressInput),
        ])
        let output = try model.prediction(from: provider)
        guard let inside = output.featureValue(for: "inside")?.multiArrayValue else {
            throw BenchmarkError.computationFailed("Core ML model did not return an 'inside' count.")
        }
        return inside[0].doubleValue
    }

    private func formattedCount(_ n: Double) -> String {
        if n >= 1e9 { return String(format: "%.1fB", n / 1e9) }
        if n >= 1e6 { return String(format: "%.1fM", n / 1e6) }
        if n >= 1e3 { return String(format: "%.0fK", n / 1e3) }
        return String(Int(n))
    }
}

/// Fast xorshift128 RNG producing Float in [0, 1). Keeps the CPU side cheap so
/// the ANE inference stays the bottleneck during the timed run.
private struct XorShift128 {
    private var s0: UInt32, s1: UInt32, s2: UInt32, s3: UInt32
    init(seed: UInt32) {
        s0 = seed | 1
        s1 = 0x243F6A88
        s2 = 0xB7E15162
        s3 = 0xDEADBEEF
    }
    mutating func nextUnitFloat() -> Float {
        let t = s1 << 9
        var r = s0 &+ s3
        r = (r << 7 | r >> 25) &+ s0
        s2 ^= s0; s3 ^= s1; s1 ^= s2; s0 ^= s3; s2 ^= t
        s3 = s3 << 11 | s3 >> 21
        return Float(r >> 8) * (1.0 / 16_777_216.0)   // 24-bit mantissa -> [0,1)
    }
}