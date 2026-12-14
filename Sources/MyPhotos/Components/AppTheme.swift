import AppKit
import SwiftUI
import MyPhotosCore

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum AppTheme {
    static let windowBackground = Color(nsColor: .windowBackgroundColor)
    static let sidebarBackground = Color(nsColor: .underPageBackgroundColor)

    /// Opaque canvas behind the library grid, viewer and inspector. The dark
    /// value matches the DeepSeek Harness main panel (#151517), while the
    /// sidebar stays translucent over window vibrancy.
    static let darkCanvas = Color(red: 21.0 / 255.0, green: 21.0 / 255.0, blue: 23.0 / 255.0)

    static func contentBackground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? darkCanvas
            : Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 244.0 / 255.0)
    }

    /// Unified surface for the window chrome: toolbar and inspector. In dark
    /// mode it matches the darker right-hand canvas.
    static func chromeTint(for colorScheme: ColorScheme) -> Color {
        contentBackground(for: colorScheme)
    }

    /// Foreground tint over `.sidebar` vibrancy, mirroring DSH's dark macOS
    /// sidebar (50% of the #1B1B1C fill). Every layer stays transparent so the
    /// window vibrancy can show through.
    static func sidebarGlassTint(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 27.0 / 255.0, green: 27.0 / 255.0, blue: 28.0 / 255.0).opacity(0.5)
            : Color(red: 249.0 / 255.0, green: 250.0 / 255.0, blue: 251.0 / 255.0).opacity(0.4)
    }

    static func sidebarWashTop(for colorScheme: ColorScheme) -> Color {
        let alpha: Double = colorScheme == .dark ? 0.08 : 0.10
        return Color(red: 122.0 / 255.0, green: 155.0 / 255.0, blue: 240.0 / 255.0)
            .opacity(alpha)
    }

    static func sidebarWashBottom(for colorScheme: ColorScheme) -> Color {
        let alpha: Double = colorScheme == .dark ? 0.07 : 0.09
        return Color(red: 143.0 / 255.0, green: 137.0 / 255.0, blue: 184.0 / 255.0)
            .opacity(alpha)
    }

    /// Tint for the pinned year/month section bars. The dark value is a step
    /// above the #151517 canvas instead of the old ~#2C2C2D material tint.
    static func sectionHeaderTint(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 32.0 / 255.0, green: 32.0 / 255.0, blue: 34.0 / 255.0).opacity(0.85)
            : Color(nsColor: .windowBackgroundColor).opacity(0.55)
    }
    static let accent = Color(hex: 0x0A84FF)
    static let brandGradient = LinearGradient(
        colors: [Color(hex: 0x37A4FF), Color(hex: 0x5C6CFF), Color(hex: 0x9A5CFF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let warmGradient = LinearGradient(
        colors: [Color(hex: 0xFFB56B), Color(hex: 0xFF7A8A), Color(hex: 0x8C5CFF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct AppLogo: View {
    var size: CGFloat = 56
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(AppTheme.brandGradient)
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.white.opacity(0.35), .clear, .black.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "photo.stack.fill")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: size * 0.04, y: size * 0.02)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: size * 0.12, y: size * 0.05)
    }
}

struct PhotoPlaceholder: View {
    var seed: Int = 0
    var compact = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(nsColor: .controlBackgroundColor),
                    Color(nsColor: .underPageBackgroundColor),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !compact {
                Image(systemName: "photo")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.secondary.opacity(0.45))
            }
        }
    }
}

struct ShimmerPlaceholder: View {
    var cornerRadius: CGFloat = 7
    @State private var bright = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.quaternary)
            .opacity(bright ? 0.55 : 0.95)
            .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: bright)
            .onAppear { bright = true }
    }
}

struct RemoteThumbnail: View {
    let item: PhotoItem
    var size: ThumbnailSize = .small
    var contentMode: ContentMode = .fill
    @Environment(AppModel.self) private var model

    @State private var image: NSImage?
    @State private var loadedItemKey: String?

    var body: some View {
        ZStack {
            if contentMode == .fit {
                Color.black
            } else {
                PhotoPlaceholder(seed: item.id, compact: true)
            }
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            }
        }
        .clipped()
        .task(id: taskID) {
            // Views such as the inspector thumbnail keep their state when the
            // displayed item changes; drop the previous image before loading
            // the new one so stale thumbnails never linger.
            let key = itemKey
            if loadedItemKey != key {
                image = nil
                loadedItemKey = key
            }
            guard image == nil else { return }

            let loaded = await model.store?.image(for: item, size: size,
                                                  forceRetry: model.imageRetryToken > 0)
            guard !Task.isCancelled, itemKey == key else { return }
            image = loaded

            if loaded == nil {
                // A transient NAS timeout should not leave a permanently blank
                // cell. Retry once after the store's initial backoff window.
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled, itemKey == key else { return }
                let retried = await model.store?.image(for: item, size: size, forceRetry: true)
                guard !Task.isCancelled, itemKey == key else { return }
                image = retried
            }
        }
    }

    private var itemKey: String {
        "\(item.stableKey)-\(size.apiValue)-\(model.isDemo ? "demo" : "live")"
    }

    private var taskID: String {
        "\(itemKey)-\(model.imageRetryToken)"
    }
}

struct GridSectionHeader: View {
    let section: DateSection
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(section.title)
                .font(.system(size: 17, weight: .semibold))
            Text("\(section.items.count)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(AppTheme.sectionHeaderTint(for: colorScheme))
            }
        }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 42, weight: .thin))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

struct ToastView: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.black.opacity(0.78), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .padding(.bottom, 22)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
