import Foundation

enum PiBenchmarkResourceBundle {
    private static let bundleName = "PiBenchmark_PiBenchmark"

    static let bundle: Bundle = {
        if let url = Bundle.main.url(forResource: bundleName, withExtension: "bundle"),
           let bundle = Bundle(url: url) {
            return bundle
        }

        if let executableURL = Bundle.main.executableURL {
            let siblingURL = executableURL
                .deletingLastPathComponent()
                .appendingPathComponent("\(bundleName).bundle")
            if let bundle = Bundle(url: siblingURL) {
                return bundle
            }
        }

        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        fatalError("Could not locate \(bundleName).bundle in the app bundle.")
        #endif
    }()
}