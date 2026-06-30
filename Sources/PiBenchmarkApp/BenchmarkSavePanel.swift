import AppKit
import UniformTypeIdentifiers

enum BenchmarkSavePanel {
    @MainActor
    static func saveAs(
        suggestedFilename: String,
        format: BenchmarkSaveFormat,
        defaultDirectory: URL,
        write: (URL) throws -> Void
    ) async -> String? {
        let panel = NSSavePanel()
        panel.title = "Save Benchmark Results"
        panel.nameFieldStringValue = suggestedFilename
        panel.directoryURL = defaultDirectory
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [format.contentType]
        panel.message = "Choose where to save your benchmark report."
        panel.prompt = "Save"

        let response: NSApplication.ModalResponse
        if let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = panel.runModal()
        }

        guard response == .OK, let url = panel.url else {
            return nil
        }

        do {
            try write(url)
            return url.path
        } catch {
            presentError(error)
            return nil
        }
    }

    @MainActor
    static func revealInFinder(_ path: String) {
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }

    @MainActor
    private static func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could Not Save Results"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

private extension BenchmarkSaveFormat {
    var contentType: UTType {
        switch self {
        case .plainText: .plainText
        case .richText: .rtf
        }
    }
}