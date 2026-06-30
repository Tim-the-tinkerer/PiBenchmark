import Foundation
import Metal

public struct GPUPiEngine: PiEngine {
    public let device: ComputeDevice = .gpu
    public let digitUnit = "hex digits"
    /// Exact BBP extraction is O(n²) overall; keep the cap practical on consumer GPUs.
    public let maxDigits = 16_384

    private static let batchSize = 256

    private let metalDevice: MTLDevice
    private let pipeline: MTLComputePipelineState
    private let gpuName: String

    public init() throws {
        guard let metalDevice = MTLCreateSystemDefaultDevice() else {
            throw BenchmarkError.metalUnavailable
        }
        self.metalDevice = metalDevice
        self.gpuName = metalDevice.name

        let library = try MetalLibrary.load(device: metalDevice)

        guard let function = library.makeFunction(name: "compute_pi_hex") else {
            throw BenchmarkError.metalShaderFailed("Kernel 'compute_pi_hex' not found.")
        }

        do {
            pipeline = try metalDevice.makeComputePipelineState(function: function)
        } catch {
            throw BenchmarkError.metalShaderFailed(error.localizedDescription)
        }
    }

    var displayName: String { gpuName }

    public func compute(
        digits: Int,
        progress: @escaping @Sendable (BenchmarkProgress) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> BenchmarkResult {
        guard digits >= 1, digits <= maxDigits else {
            throw BenchmarkError.invalidDigitCount
        }

        progress(BenchmarkProgress(fraction: 0.05, message: "Preparing Metal buffers on \(gpuName)…"))

        let digitBuffer = metalDevice.makeBuffer(
            length: digits,
            options: .storageModeShared
        )
        guard let digitBuffer else {
            throw BenchmarkError.computationFailed("Failed to allocate GPU buffer.")
        }

        guard let commandQueue = metalDevice.makeCommandQueue() else {
            throw BenchmarkError.computationFailed("Failed to create Metal command queue.")
        }

        if isCancelled() { throw BenchmarkError.cancelled }

        let start = ContinuousClock.now
        var completedDigits = 0

        for batchStart in stride(from: 0, to: digits, by: Self.batchSize) {
            if isCancelled() { throw BenchmarkError.cancelled }

            let batchCount = min(Self.batchSize, digits - batchStart)
            let fraction = 0.1 + (Double(completedDigits) / Double(digits)) * 0.8
            progress(BenchmarkProgress(
                fraction: fraction,
                message: "GPU batch \(completedDigits + 1)–\(completedDigits + batchCount) of \(digits)…"
            ))

            try dispatchBatch(
                queue: commandQueue,
                buffer: digitBuffer,
                batchStart: batchStart,
                batchCount: batchCount,
                isCancelled: isCancelled
            )

            completedDigits += batchCount
        }

        if isCancelled() { throw BenchmarkError.cancelled }

        progress(BenchmarkProgress(fraction: 0.92, message: "Reading GPU results…"))

        let pointer = digitBuffer.contents().bindMemory(to: UInt8.self, capacity: digits)
        let hexChars = Array("0123456789ABCDEF")
        var hexString = String()
        hexString.reserveCapacity(digits + 2)
        hexString.append("3.")
        for i in 0..<digits {
            hexString.append(hexChars[Int(pointer[i])])
        }

        let end = ContinuousClock.now
        let elapsed = Double(start.duration(to: end).components.seconds)
            + Double(start.duration(to: end).components.attoseconds) / 1e18
        let rate = Double(digits) / max(elapsed, 1e-9)

        progress(BenchmarkProgress(fraction: 1.0, message: "Done"))

        return BenchmarkResult(
            digits: hexString,
            digitCount: digits,
            elapsedSeconds: elapsed,
            digitsPerSecond: rate,
            device: device,
            digitUnit: digitUnit
        )
    }

    private func dispatchBatch(
        queue: MTLCommandQueue,
        buffer: MTLBuffer,
        batchStart: Int,
        batchCount: Int,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws {
        guard let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder()
        else {
            throw BenchmarkError.computationFailed("Failed to create Metal command encoder.")
        }

        var digitCount = UInt32(batchCount)
        var digitOffset = UInt32(batchStart)

        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(buffer, offset: batchStart, index: 0)
        encoder.setBytes(&digitCount, length: MemoryLayout<UInt32>.size, index: 1)
        encoder.setBytes(&digitOffset, length: MemoryLayout<UInt32>.size, index: 2)

        let width = pipeline.threadExecutionWidth
        let threadsPerGroup = MTLSize(width: width, height: 1, depth: 1)
        let groups = (batchCount + width - 1) / width
        let threadgroups = MTLSize(width: groups, height: 1, depth: 1)

        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        encoder.endEncoding()

        try waitForCompletion(commandBuffer, isCancelled: isCancelled)

        if let error = commandBuffer.error {
            throw BenchmarkError.computationFailed(error.localizedDescription)
        }
    }

    private func waitForCompletion(
        _ commandBuffer: MTLCommandBuffer,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws {
        let semaphore = DispatchSemaphore(value: 0)
        commandBuffer.addCompletedHandler { _ in
            semaphore.signal()
        }
        commandBuffer.commit()

        while true {
            switch semaphore.wait(timeout: .now() + 0.05) {
            case .success:
                return
            case .timedOut:
                if isCancelled() {
                    throw BenchmarkError.cancelled
                }
            }
        }
    }
}