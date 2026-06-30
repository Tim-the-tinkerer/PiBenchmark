import Foundation

enum AppResourceLocator {
    private static let appResourceBundleName = "PiBenchmark_PiBenchmarkApp"

    static func url(forResource name: String, withExtension ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }

        if let executableURL = Bundle.main.executableURL {
            let bundleURL = executableURL
                .deletingLastPathComponent()
                .appendingPathComponent("\(appResourceBundleName).bundle")
            if let bundle = Bundle(url: bundleURL),
               let url = bundle.url(forResource: name, withExtension: ext) {
                return url
            }
        }

        return nil
    }
}