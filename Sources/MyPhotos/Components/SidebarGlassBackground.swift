import AppKit
import SwiftUI

/// DeepSeek Harness-style translucent sidebar: behind-window vibrancy with a
/// thin dark tint and subtle blue/purple top and bottom washes. The detail
/// canvas stays opaque, so the glass reads as a lighter left column.
struct SidebarGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            BehindWindowVibrancyView()
            AppTheme.sidebarGlassTint(for: colorScheme)
            LinearGradient(
                stops: [
                    .init(color: AppTheme.sidebarWashTop(for: colorScheme), location: 0),
                    .init(color: .clear, location: 0.35),
                    .init(color: .clear, location: 0.68),
                    .init(color: AppTheme.sidebarWashBottom(for: colorScheme), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }
}

/// The sidebar material must sample what is behind the window (the desktop),
/// not just the dark window background. `NSVisualEffectView` provides that
/// without relying on Liquid Glass APIs that need macOS 26.
private struct BehindWindowVibrancyView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .sidebar
        nsView.blendingMode = .behindWindow
        nsView.state = .followsWindowActiveState
    }
}
