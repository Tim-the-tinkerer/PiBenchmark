import Foundation
import PiBenchmark

struct BenchmarkDigitSection {
    let title: String
    let note: String?
    let body: String
}

enum BenchmarkDigitFormatting {
    private static let lineWidth = 80
    private static let maxSavedDigits = 10_000

    static func section(for result: BenchmarkResult) -> BenchmarkDigitSection {
        switch result.device {
        case .cpu:
            let (content, note) = limitedDecimalBody(for: result)
            return BenchmarkDigitSection(
                title: "π (decimal, exact)",
                note: note ?? "CPU mode computes exact base-10 digits.",
                body: wrapped(content)
            )
        case .gpu:
            return BenchmarkDigitSection(
                title: "π (hexadecimal, base 16)",
                note: "GPU mode computes exact hex digits via integer BBP modpow. Letters A–F are normal in hex.",
                body: wrapped(result.digits)
            )
        case .npu:
            return BenchmarkDigitSection(
                title: "π (Monte Carlo estimate)",
                note: "NPU mode accumulates random samples across Core ML inferences. Precision grows like 1/√N — this is a throughput benchmark, not exact digit generation.",
                body: result.digits
            )
        }
    }

    private static func limitedDecimalBody(for result: BenchmarkResult) -> (String, String?) {
        guard result.digitCount > maxSavedDigits, result.digits.count > maxSavedDigits + 2 else {
            return (result.digits, nil)
        }

        let prefix = String(result.digits.prefix(maxSavedDigits + 2))
        let note = "Showing first \(formattedCount(maxSavedDigits)) of \(formattedCount(result.digitCount)) decimal digits in this report."
        return (prefix, note)
    }

    private static func wrapped(_ text: String, width: Int = lineWidth) -> String {
        guard !text.isEmpty else { return text }

        var lines: [String] = []
        var index = text.startIndex

        while index < text.endIndex {
            let end = text.index(index, offsetBy: width, limitedBy: text.endIndex) ?? text.endIndex
            lines.append(String(text[index..<end]))
            index = end
        }

        return lines.joined(separator: "\n")
    }

    private static func formattedCount(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }
}