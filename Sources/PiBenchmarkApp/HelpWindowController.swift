import AppKit
import SwiftUI

@MainActor
enum HelpWindowController {
    private static var window: NSWindow?

    static func show() {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let helpView = HelpView()
        let hosting = NSHostingController(rootView: helpView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Pi Benchmark Help"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 760, height: 720))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }
}