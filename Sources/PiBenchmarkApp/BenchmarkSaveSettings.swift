import Foundation

enum BenchmarkSaveFormat: String, CaseIterable, Identifiable {
    case plainText
    case richText

    var id: String { rawValue }

    var label: String {
        switch self {
        case .plainText: "Plain Text"
        case .richText: "Rich Text"
        }
    }

    var fileExtension: String {
        switch self {
        case .plainText: "txt"
        case .richText: "rtf"
        }
    }
}

enum BenchmarkSaveSettings {
    private static let formatKey = "benchmarkSaveFormat"
    private static let folderName = "Pi Benchmark"

    static var saveFormat: BenchmarkSaveFormat {
        get {
            guard let raw = UserDefaults.standard.string(forKey: formatKey),
                  let format = BenchmarkSaveFormat(rawValue: raw) else {
                return .richText
            }
            return format
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: formatKey)
        }
    }

    static var defaultSaveDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documents.appendingPathComponent(folderName, isDirectory: true)
    }

    static func ensureDefaultDirectoryExists() throws -> URL {
        let directory = defaultSaveDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}