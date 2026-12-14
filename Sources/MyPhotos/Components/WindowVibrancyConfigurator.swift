import AppKit
import SwiftUI

/// Makes the window background transparent so the sidebar's
/// `NSVisualEffectView(.behindWindow)` can blend with the desktop, and makes
/// the titlebar transparent so the content backgrounds can extend under it.
/// Used by both the library and login screens; opaque content still covers
/// everything except the translucent sidebar.
struct WindowVibrancyConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowReaderView {
        WindowReaderView()
    }

    func updateNSView(_ nsView: WindowReaderView, context: Context) {
        nsView.configureWindow()
    }

    final class WindowReaderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindow()
        }

        func configureWindow() {
            guard let window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
        }
    }
}
