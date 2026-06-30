import CoreML
import Foundation

public struct NPUComputePlanSummary: Sendable {
    public let operationCount: Int
    public let preferredDeviceCounts: [String: Int]
    public let summaryLine: String
    public let detailLines: [String]

    public var preferredBreakdown: String {
        guard !preferredDeviceCounts.isEmpty else { return "unknown" }
        return preferredDeviceCounts
            .sorted { $0.key < $1.key }
            .map { "\($0.value) \($0.key)" }
            .joined(separator: ", ")
    }
}

public enum NPUComputePlanInspector {
    @available(macOS 14.4, *)
    public static func summarize(compiledModelURL: URL, configuration: MLModelConfiguration) async -> NPUComputePlanSummary? {
        do {
            let plan = try await MLComputePlan.load(contentsOf: compiledModelURL, configuration: configuration)
            return summarize(plan: plan)
        } catch {
            return nil
        }
    }

    @available(macOS 14.4, *)
    public static func summarize(plan: MLComputePlan) -> NPUComputePlanSummary? {
        guard case .program(let program) = plan.modelStructure,
              let mainFunction = program.functions["main"] else {
            return nil
        }

        var preferredCounts: [String: Int] = [:]
        var detailLines: [String] = []

        for operation in mainFunction.block.operations {
            if let usage = plan.deviceUsage(for: operation) {
                let deviceName = name(for: usage.preferred)
                preferredCounts[deviceName, default: 0] += 1
                detailLines.append("\(operation.operatorName) → \(deviceName)")
            } else {
                detailLines.append("\(operation.operatorName) → constant / fused")
            }
        }

        let operationCount = preferredCounts.values.reduce(0, +)
        let totalOperations = mainFunction.block.operations.count
        let breakdown = preferredCounts
            .sorted { $0.key < $1.key }
            .map { "\($0.value) \($0.key)" }
            .joined(separator: ", ")

        let summaryLine: String
        if breakdown.isEmpty {
            summaryLine = "Compute plan unavailable"
        } else if preferredCounts.keys.allSatisfy({ $0 == "CPU" }), operationCount > 0 {
            summaryLine = "Planned: all \(operationCount) runtime ops on CPU"
        } else if preferredCounts["ANE"] == operationCount, operationCount > 0 {
            summaryLine = "Planned: all \(operationCount) runtime ops on ANE"
        } else {
            summaryLine = "Planned: \(breakdown)"
        }

        return NPUComputePlanSummary(
            operationCount: totalOperations,
            preferredDeviceCounts: preferredCounts,
            summaryLine: summaryLine,
            detailLines: detailLines
        )
    }

    @available(macOS 14.4, *)
    private static func name(for device: MLComputeDevice) -> String {
        switch device {
        case .neuralEngine:
            return "ANE"
        case .cpu:
            return "CPU"
        case .gpu(let gpu):
            return "GPU (\(gpu.metalDevice.name))"
        @unknown default:
            return device.description
        }
    }
}