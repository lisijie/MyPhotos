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
    private var toolbarDoubleClickMonitor: Any?
    private var consumeNextMouseUp = false

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            WindowCoordinator.shared.openMainWindow()
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        // A unified SwiftUI toolbar does not consistently honor the system
        // titlebar double-click action, so drive the window zoom ourselves.
        toolbarDoubleClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp]
        ) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDown, self.handleToolbarDoubleClick(event) {
                self.consumeNextMouseUp = true
                return nil
            }
            if event.type == .leftMouseUp, self.consumeNextMouseUp {
                self.consumeNextMouseUp = false
                return nil
            }
            return event
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let toolbarDoubleClickMonitor {
            NSEvent.removeMonitor(toolbarDoubleClickMonitor)
            self.toolbarDoubleClickMonitor = nil
        }
    }

    /// Maximizes the window on the first double-click and restores the previous
    /// frame on the next one. Only the non-interactive toolbar/titlebar
    /// background participates; buttons, the search field and the slider keep
    /// their normal double-click behavior.
    private func handleToolbarDoubleClick(_ event: NSEvent) -> Bool {
        let modifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        guard event.clickCount == 2,
              event.modifierFlags.intersection(modifiers).isEmpty,
              let window = event.window,
              window.toolbar != nil,
              !window.styleMask.contains(.fullScreen),
              event.locationInWindow.y > window.contentLayoutRect.maxY,
              let themeFrame = window.contentView?.superview,
              let hit = themeFrame.hitTest(event.locationInWindow),
              !AppDelegate.isInteractiveToolbarControl(hit)
        else { return false }

        window.performZoom(nil)
        return true
    }

    private static func isInteractiveToolbarControl(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if current is NSControl { return true }
            let className = String(describing: type(of: current))
            if className.contains("Button") || className.contains("Slider")
                || className.contains("SearchField") || className.contains("PopUp")
                || className.contains("Widget") || className.contains("TextField") {
                return true
            }
            view = current.superview
        }
        return false
    }
}
