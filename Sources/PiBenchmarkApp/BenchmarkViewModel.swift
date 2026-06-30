import Foundation
import Metal
import Observation
import PiBenchmark

final class BenchmarkCancellation: @unchecked Sendable {
    private var flag = false
    private let lock = NSLock()

    func cancel() {
        lock.withLock { flag = true }
    }

    func reset() {
        lock.withLock { flag = false }
    }

    func isCancelled() -> Bool {
        lock.withLock { flag }
    }
}

@MainActor
@Observable
final class BenchmarkViewModel {
    var selectedDevice: ComputeDevice = .cpu {
        didSet { applyDeviceDefaults() }
    }
    var digitCount = 10_000
    var isRunning = false
    var progress: Double = 0
    var statusMessage = "Ready"
    var result: BenchmarkResult?
    var errorMessage: String?
    var previewDigits = "3.14159265358979323846264338327950288419716939937510…"

    let cpuCores = ProcessInfo.processInfo.processorCount
    let gpuName: String
    let gpuAvailable: Bool
    let npuAvailable: Bool
    let npuBackendSummary: String
    var npuComputePlanSummary = "Compute plan: loading…"
    var npuComputePlanDetails: [String] = []
    var npuPreferredDeviceCounts: [String: Int] = [:]
    var showNPUComputePlanDetails = false
    var saveFormat: BenchmarkSaveFormat {
        didSet { BenchmarkSaveSettings.saveFormat = saveFormat }
    }
    var saveStatusMessage: String?
    var lastSavedPath: String?

    private let npuEngine: NPUPiEngine?
    private let cancellation = BenchmarkCancellation()
    private var benchmarkTask: Task<Void, Never>?

    init() {
        saveFormat = BenchmarkSaveSettings.saveFormat

        if let device = MTLCreateSystemDefaultDevice() {
            gpuName = device.name
            gpuAvailable = true
        } else {
            gpuName = "Not available"
            gpuAvailable = false
        }

        if let npu = try? NPUPiEngine() {
            npuAvailable = true
            npuBackendSummary = npu.backendSummary
            npuEngine = npu
            loadNPUComputePlan()
        } else {
            npuAvailable = false
            npuBackendSummary = "Not available"
            npuEngine = nil
            npuComputePlanSummary = "Compute plan unavailable"
            npuPreferredDeviceCounts = [:]
        }

        applyDeviceDefaults()
    }

    /// Fraction of planned runtime ops Core ML intends to run on the ANE.
    var npuANEShare: Double? {
        let total = npuPreferredDeviceCounts.values.reduce(0, +)
        guard total > 0 else { return nil }
        return Double(npuPreferredDeviceCounts["ANE", default: 0]) / Double(total)
    }

    var workloadLabel: String {
        switch selectedDevice {
        case .cpu, .gpu: "Digits to compute"
        case .npu: "Inferences to run"
        }
    }

    var maxDigits: Int {
        switch selectedDevice {
        case .cpu: 500_000
        case .gpu: 16_384
        case .npu: 200_000
        }
    }

    var digitPresets: [Int] {
        switch selectedDevice {
        case .cpu: [1_000, 10_000, 50_000, 100_000, 250_000]
        case .gpu: [64, 256, 1_024, 4_096, 8_192, 16_384]
        case .npu: [1_000, 5_000, 10_000, 25_000, 50_000, 100_000]
        }
    }

    func clampDigits() {
        digitCount = min(max(digitCount, 1), maxDigits)
    }

    func isDeviceAvailable(_ device: ComputeDevice) -> Bool {
        switch device {
        case .cpu: true
        case .gpu: gpuAvailable
        case .npu: npuAvailable
        }
    }

    var modeFootnote: String {
        switch selectedDevice {
        case .cpu:
            "CPU mode computes exact decimal digits using all cores."
        case .gpu:
            "GPU mode computes hexadecimal digits (base 16) via exact BBP modpow on Metal. Cost grows with digit count; cross-device “digits/s” is not directly comparable to CPU decimals or NPU inferences."
        case .npu:
            "NPU mode measures Core ML inference throughput. Each inference feeds fresh random points into a Monte Carlo π estimate plus a matmul stress workload — nothing is constant-folded. π precision grows with sample count (~1/√N). Core ML may place ops on CPU, GPU, or ANE — check the compute plan above."
        }
    }

    private func loadNPUComputePlan() {
        guard let npuEngine else { return }

        if #available(macOS 14.4, *) {
            Task {
                if let summary = await npuEngine.loadComputePlanSummary() {
                    npuComputePlanSummary = summary.summaryLine
                    npuComputePlanDetails = summary.detailLines
                    npuPreferredDeviceCounts = summary.preferredDeviceCounts
                } else {
                    npuComputePlanSummary = "Compute plan unavailable"
                    npuComputePlanDetails = []
                    npuPreferredDeviceCounts = [:]
                }
            }
        } else {
            npuComputePlanSummary = "Compute plan requires macOS 14.4+"
            npuComputePlanDetails = []
            npuPreferredDeviceCounts = [:]
        }
    }

    func startBenchmark() {
        guard !isRunning else { return }
        clampDigits()
        cancellation.reset()
        isRunning = true
        progress = 0
        statusMessage = "Starting…"
        errorMessage = nil
        result = nil
        saveStatusMessage = nil
        lastSavedPath = nil

        let device = selectedDevice
        let digits = digitCount
        let cancellation = self.cancellation

        benchmarkTask = Task {
            do {
                let benchmarkResult = try await Task.detached(priority: .userInitiated) {
                    let engine: any PiEngine
                    switch device {
                    case .cpu:
                        engine = CPUPiEngine()
                    case .gpu:
                        engine = try GPUPiEngine()
                    case .npu:
                        engine = try NPUPiEngine()
                    }

                    return try engine.compute(
                        digits: digits,
                        progress: { update in
                            Task { @MainActor in
                                guard !Task.isCancelled else { return }
                                self.progress = update.fraction
                                self.statusMessage = update.message
                            }
                        },
                        isCancelled: {
                            cancellation.isCancelled() || Task.isCancelled
                        }
                    )
                }.value

                try Task.checkCancellation()
                result = benchmarkResult
                previewDigits = String(benchmarkResult.digits.prefix(80))
                    + (benchmarkResult.digits.count > 80 ? "…" : "")
                statusMessage = "Benchmark complete"
                progress = 1
                errorMessage = nil
            } catch is CancellationError {
                statusMessage = "Cancelled"
                errorMessage = nil
                progress = 0
            } catch BenchmarkError.cancelled {
                statusMessage = "Cancelled"
                errorMessage = nil
                progress = 0
            } catch {
                statusMessage = "Failed"
                errorMessage = error.localizedDescription
            }
            isRunning = false
            benchmarkTask = nil
        }
    }

    func cancelBenchmark() {
        guard isRunning else { return }
        cancellation.cancel()
        CancellableSubprocess.terminateActive()
        statusMessage = "Cancelling…"
        benchmarkTask?.cancel()
    }

    var defaultSaveDirectoryPath: String {
        BenchmarkSaveSettings.defaultSaveDirectory.path
    }

    var canSaveResult: Bool {
        result != nil && !isRunning
    }

    func saveResult() {
        guard let context = makeExportContext() else {
            saveStatusMessage = BenchmarkSaveError.noResult.localizedDescription
            return
        }

        do {
            let savedPath = try writeToDefaultLocation(context: context)
            lastSavedPath = savedPath
            saveStatusMessage = "Saved to \(savedPath)"
        } catch {
            saveStatusMessage = error.localizedDescription
        }
    }

    func saveResultAs() {
        guard let context = makeExportContext() else {
            saveStatusMessage = BenchmarkSaveError.noResult.localizedDescription
            return
        }

        let format = saveFormat
        let filename = BenchmarkResultExporter.suggestedFilename(for: context, format: format)

        Task {
            do {
                let directory = try BenchmarkSaveSettings.ensureDefaultDirectoryExists()
                if let savedPath = await BenchmarkSavePanel.saveAs(
                    suggestedFilename: filename,
                    format: format,
                    defaultDirectory: directory,
                    write: { url in
                        try BenchmarkResultExporter.write(context: context, format: format, to: url)
                    }
                ) {
                    lastSavedPath = savedPath
                    saveStatusMessage = "Saved to \(savedPath)"
                }
            } catch {
                saveStatusMessage = error.localizedDescription
            }
        }
    }

    func revealLastSavedFile() {
        guard let lastSavedPath else { return }
        BenchmarkSavePanel.revealInFinder(lastSavedPath)
    }

    private func makeExportContext() -> BenchmarkExportContext? {
        guard let result else { return nil }
        return BenchmarkExportContext(
            result: result,
            previewDigits: previewDigits,
            cpuCores: cpuCores,
            gpuName: gpuName,
            npuBackendSummary: npuAvailable ? npuBackendSummary : nil,
            npuComputePlanSummary: npuAvailable ? npuComputePlanSummary : nil,
            exportedAt: Date()
        )
    }

    private func writeToDefaultLocation(context: BenchmarkExportContext) throws -> String {
        let format = saveFormat
        let directory = try BenchmarkSaveSettings.ensureDefaultDirectoryExists()
        let filename = BenchmarkResultExporter.suggestedFilename(for: context, format: format)
        let destination = uniqueURL(in: directory, filename: filename)
        try BenchmarkResultExporter.write(context: context, format: format, to: destination)
        return destination.path
    }

    private func uniqueURL(in directory: URL, filename: String) -> URL {
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var candidate = directory.appendingPathComponent(filename)
        var counter = 1

        while FileManager.default.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(nextName)
            counter += 1
        }

        return candidate
    }

    private func applyDeviceDefaults() {
        clampDigits()
        switch selectedDevice {
        case .npu where digitCount > 10_000:
            digitCount = 10_000
        default:
            break
        }
    }
}