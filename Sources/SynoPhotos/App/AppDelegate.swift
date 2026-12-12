import AppKit
import SwiftUI

/// The main window is a singleton Scene. SwiftUI's openWindow action is the
/// only public way to recreate it after the user closes the window, so keep a
/// reference captured from a live view.
@MainActor
final class WindowCoordinator {
    static let shared = WindowCoordinator()
    var openWindow: OpenWindowAction?

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow?(id: "main")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            WindowCoordinator.shared.openMainWindow()
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }
}
