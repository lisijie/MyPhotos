import AppKit
import SwiftUI

/// Forces overlay scrollers on SwiftUI scroll views, matching Photos' floating
/// rounded scroll indicator instead of the legacy full-height track.
struct ScrollChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> ConfiguratorView {
        ConfiguratorView()
    }

    func updateNSView(_ nsView: ConfiguratorView, context: Context) {
        nsView.scheduleConfiguration()
    }

    final class ConfiguratorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleConfiguration()
        }

        func scheduleConfiguration() {
            guard let window else { return }
            for delay in [0.0, 0.2, 0.8, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak window] in
                    guard let content = window?.contentView else { return }
                    Self.apply(to: content)
                }
            }
        }

        private static func apply(to view: NSView) {
            if let scroll = view as? NSScrollView {
                scroll.scrollerStyle = .overlay
                scroll.autohidesScrollers = true
            }
            for subview in view.subviews {
                apply(to: subview)
            }
        }
    }
}
