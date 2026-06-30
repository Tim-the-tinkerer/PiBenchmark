import SwiftUI
import WebKit

struct HelpView: View {
    var body: some View {
        Group {
            if let url = AppResourceLocator.url(forResource: "PiBenchmarkHelp", withExtension: "html") {
                HelpWebView(url: url)
            } else {
                ContentUnavailableView(
                    "Help Unavailable",
                    systemImage: "questionmark.circle",
                    description: Text("PiBenchmarkHelp.html was not found in the app bundle.")
                )
            }
        }
        .frame(minWidth: 680, minHeight: 620)
    }
}

private struct HelpWebView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        if nsView.url != url {
            nsView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }
}