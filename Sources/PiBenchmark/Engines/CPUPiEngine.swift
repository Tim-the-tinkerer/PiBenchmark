import Foundation

public struct CPUPiEngine: PiEngine {
    public let device: ComputeDevice = .cpu
    public let digitUnit = "decimal digits"
    public let maxDigits = 500_000

    public let coreCount: Int

    public init() {
        coreCount = ProcessInfo.processInfo.processorCount
    }

    public func compute(
        digits: Int,
        progress: @escaping @Sendable (BenchmarkProgress) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> BenchmarkResult {
        guard digits >= 1, digits <= maxDigits else {
            throw BenchmarkError.invalidDigitCount
        }

        progress(BenchmarkProgress(
            fraction: 0.1,
            message: "Starting parallel Machin series on \(coreCount) CPU cores…"
        ))
        if isCancelled() { throw BenchmarkError.cancelled }

        let start = ContinuousClock.now
        let piString = try runPythonMachin(
            digits: digits,
            workers: coreCount,
            isCancelled: isCancelled
        ) { fraction, message in
            progress(BenchmarkProgress(fraction: 0.1 + fraction * 0.85, message: message))
        }

        let end = ContinuousClock.now
        let elapsed = Double(start.duration(to: end).components.seconds)
            + Double(start.duration(to: end).components.attoseconds) / 1e18
        let rate = Double(digits) / max(elapsed, 1e-9)

        progress(BenchmarkProgress(fraction: 1.0, message: "Done"))

        return BenchmarkResult(
            digits: piString,
            digitCount: digits,
            elapsedSeconds: elapsed,
            digitsPerSecond: rate,
            device: device,
            digitUnit: digitUnit
        )
    }

    private func runPythonMachin(
        digits: Int,
        workers: Int,
        isCancelled: @escaping @Sendable () -> Bool,
        report: (Double, String) throws -> Void
    ) throws -> String {
        try report(0.05, "Launching Python worker pool (\(workers) cores)…")

        guard let scriptURL = PiBenchmarkResourceBundle.bundle.url(forResource: "pi_parallel", withExtension: "py") else {
            throw BenchmarkError.computationFailed("Parallel pi script not found in app bundle.")
        }

        let pythonCandidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3",
        ]
        guard let pythonPath = pythonCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw BenchmarkError.computationFailed("Python 3 was not found on this Mac.")
        }

        try report(0.2, "Computing decimal digits across \(workers) cores…")

        let result = try CancellableSubprocess.run(
            executableURL: URL(fileURLWithPath: pythonPath),
            arguments: [scriptURL.path, String(digits), String(workers)],
            isCancelled: isCancelled
        )

        guard result.exitCode == 0,
              let output = String(data: result.stdout, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              output.hasPrefix("3.")
        else {
            let stderr = String(data: result.stderr, encoding: .utf8) ?? "Unknown Python error"
            throw BenchmarkError.computationFailed(stderr)
        }

        try report(1.0, "Finalizing result…")
        return output
    }
}