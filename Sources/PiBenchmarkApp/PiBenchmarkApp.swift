import AppKit
import SwiftUI
import PiBenchmark

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        CancellableSubprocess.terminateActive()
    }
}

@main
struct PiBenchmarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 700, height: 780)
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button("Save Results") {
                    NotificationCenter.default.post(name: .saveBenchmarkResults, object: nil)
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save Results As…") {
                    NotificationCenter.default.post(name: .saveBenchmarkResultsAs, object: nil)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .help) {
                Button("Pi Benchmark Help") {
                    Task { @MainActor in
                        HelpWindowController.show()
                    }
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }
    }
}