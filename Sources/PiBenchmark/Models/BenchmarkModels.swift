import Foundation

public enum ComputeDevice: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case gpu = "GPU (Metal)"
    case npu = "NPU (Core ML)"

    public var id: String { rawValue }
}

public struct BenchmarkResult: Sendable {
    public let digits: String
    public let digitCount: Int
    public let elapsedSeconds: Double
    public let digitsPerSecond: Double
    public let device: ComputeDevice
    public let digitUnit: String

    public init(
        digits: String,
        digitCount: Int,
        elapsedSeconds: Double,
        digitsPerSecond: Double,
        device: ComputeDevice,
        digitUnit: String
    ) {
        self.digits = digits
        self.digitCount = digitCount
        self.elapsedSeconds = elapsedSeconds
        self.digitsPerSecond = digitsPerSecond
        self.device = device
        self.digitUnit = digitUnit
    }
}

public struct BenchmarkProgress: Sendable {
    public let fraction: Double
    public let message: String

    public init(fraction: Double, message: String) {
        self.fraction = fraction
        self.message = message
    }
}

public enum BenchmarkError: LocalizedError, Sendable {
    case cancelled
    case metalUnavailable
    case metalShaderFailed(String)
    case invalidDigitCount
    case computationFailed(String)
    case npuUnavailable

    public var errorDescription: String? {
        switch self {
        case .cancelled: "Benchmark was cancelled."
        case .metalUnavailable: "Metal GPU is not available on this Mac."
        case .metalShaderFailed(let detail): "Metal shader error: \(detail)"
        case .invalidDigitCount: "Digit count must be between 1 and the maximum allowed."
        case .computationFailed(let detail): detail
        case .npuUnavailable: "Core ML Neural Engine is not available on this Mac."
        }
    }
}

public protocol PiEngine: Sendable {
    var device: ComputeDevice { get }
    var maxDigits: Int { get }
    var digitUnit: String { get }
    func compute(
        digits: Int,
        progress: @escaping @Sendable (BenchmarkProgress) -> Void,
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> BenchmarkResult
}