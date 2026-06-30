import AppKit
import Foundation
import PiBenchmark

struct BenchmarkExportContext {
    let result: BenchmarkResult
    let previewDigits: String
    let cpuCores: Int
    let gpuName: String
    let npuBackendSummary: String?
    let npuComputePlanSummary: String?
    let exportedAt: Date
}

enum BenchmarkResultExporter {
    static func suggestedFilename(for context: BenchmarkExportContext, format: BenchmarkSaveFormat) -> String {
        let deviceSlug = context.result.device.rawValue
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
        let stamp = filenameDateFormatter.string(from: context.exportedAt)
        return "Pi Benchmark - \(deviceSlug) - \(stamp).\(format.fileExtension)"
    }

    static func write(
        context: BenchmarkExportContext,
        format: BenchmarkSaveFormat,
        to url: URL
    ) throws {
        switch format {
        case .plainText:
            try plainText(context).write(to: url, atomically: true, encoding: .utf8)
        case .richText:
            let attributed = richText(context)
            let range = NSRange(location: 0, length: attributed.length)
            guard let data = try? attributed.data(
                from: range,
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            ) else {
                throw BenchmarkSaveError.exportFailed("Failed to encode rich text.")
            }
            try data.write(to: url, options: .atomic)
        }
    }

    static func plainText(_ context: BenchmarkExportContext) -> String {
        let digitSection = BenchmarkDigitFormatting.section(for: context.result)
        var lines: [String] = [
            "Pi Benchmark Results",
            String(repeating: "=", count: 22),
            "",
            "Exported: \(displayDateFormatter.string(from: context.exportedAt))",
            "Device: \(context.result.device.rawValue)",
            "Workload: \(formattedCount(context.result.digitCount)) \(context.result.digitUnit)",
            "Elapsed: \(String(format: "%.3f", context.result.elapsedSeconds)) s",
            "Throughput: \(formatRate(context.result.digitsPerSecond))",
            "",
            "System",
            String(repeating: "-", count: 6),
            "CPU cores: \(context.cpuCores)",
            "GPU: \(context.gpuName)",
        ]

        if let npuBackendSummary = context.npuBackendSummary {
            lines.append("Core ML: \(npuBackendSummary)")
        }
        if let npuComputePlanSummary = context.npuComputePlanSummary {
            lines.append("Compute plan: \(npuComputePlanSummary)")
        }

        lines.append("")
        lines.append(digitSection.title)
        lines.append(String(repeating: "-", count: digitSection.title.count))
        if let note = digitSection.note {
            lines.append(note)
            lines.append("")
        }
        lines.append(digitSection.body)

        return lines.joined(separator: "\n")
    }

    static func richText(_ context: BenchmarkExportContext) -> NSAttributedString {
        let digitSection = BenchmarkDigitFormatting.section(for: context.result)
        let document = NSMutableAttributedString()

        appendTitle("Pi Benchmark", to: document)
        appendSubtitle("Benchmark Results", to: document)
        appendSpacer(to: document)

        appendSection("Summary", to: document)
        appendMetricRow(label: "Exported", value: displayDateFormatter.string(from: context.exportedAt), to: document)
        appendMetricRow(label: "Device", value: context.result.device.rawValue, to: document)
        appendMetricRow(
            label: "Workload",
            value: "\(formattedCount(context.result.digitCount)) \(context.result.digitUnit)",
            to: document
        )
        appendMetricRow(
            label: "Elapsed",
            value: String(format: "%.3f s", context.result.elapsedSeconds),
            to: document
        )
        appendMetricRow(label: "Throughput", value: formatRate(context.result.digitsPerSecond), to: document)
        appendSpacer(to: document)

        appendSection("System", to: document)
        appendMetricRow(label: "CPU cores", value: "\(context.cpuCores)", to: document)
        appendMetricRow(label: "GPU", value: context.gpuName, to: document)
        if let npuBackendSummary = context.npuBackendSummary {
            appendMetricRow(label: "Core ML", value: npuBackendSummary, to: document)
        }
        if let npuComputePlanSummary = context.npuComputePlanSummary {
            appendMetricRow(label: "Compute plan", value: npuComputePlanSummary, to: document)
        }
        appendSpacer(to: document)

        appendSection(digitSection.title, to: document)
        if let note = digitSection.note {
            appendNote(note, to: document)
        }
        appendMonospaceBlock(digitSection.body, to: document)

        return document
    }

    private static func appendTitle(_ text: String, to document: NSMutableAttributedString) {
        document.append(NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: NSColor(calibratedRed: 0.10, green: 0.55, blue: 0.95, alpha: 1),
        ]))
    }

    private static func appendSubtitle(_ text: String, to document: NSMutableAttributedString) {
        document.append(NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
    }

    private static func appendSection(_ text: String, to document: NSMutableAttributedString) {
        document.append(NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
        ]))
        document.append(NSAttributedString(string: String(repeating: "─", count: 28) + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.separatorColor,
        ]))
    }

    private static func appendNote(_ text: String, to document: NSMutableAttributedString) {
        document.append(NSAttributedString(string: text + "\n\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
    }

    private static func appendMetricRow(
        label: String,
        value: String,
        to document: NSMutableAttributedString
    ) {
        let row = NSMutableAttributedString()
        row.append(NSAttributedString(string: label + "\t", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        row.append(NSAttributedString(string: value + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ]))
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 120)]
        paragraph.defaultTabInterval = 120
        row.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: row.length))
        document.append(row)
    }

    private static func appendMonospaceBlock(_ text: String, to document: NSMutableAttributedString) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.paragraphSpacing = 6
        document.append(NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(calibratedRed: 0.20, green: 0.78, blue: 0.95, alpha: 1),
            .paragraphStyle: paragraph,
            .backgroundColor: NSColor(calibratedWhite: 0.12, alpha: 1),
        ]))
    }

    private static func appendSpacer(to document: NSMutableAttributedString) {
        document.append(NSAttributedString(string: "\n"))
    }

    private static func formattedCount(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    private static func formatRate(_ rate: Double) -> String {
        if rate >= 1_000_000 {
            return String(format: "%.2f M/s", rate / 1_000_000)
        }
        if rate >= 1000 {
            return String(format: "%.1f K/s", rate / 1000)
        }
        return String(format: "%.0f /s", rate)
    }

    private static let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }()
}

enum BenchmarkSaveError: LocalizedError {
    case noResult
    case exportFailed(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .noResult:
            "There are no benchmark results to save."
        case .exportFailed(let detail):
            detail
        case .writeFailed(let detail):
            detail
        }
    }
}