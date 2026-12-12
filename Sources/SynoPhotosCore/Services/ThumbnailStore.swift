import AppKit
import Foundation

/// Two-level (memory + disk) image cache with request coalescing.
@MainActor
public final class ThumbnailStore {
    public let service: any PhotoLibraryService
    public let namespace: String

    private let memory = NSCache<NSString, NSImage>()
    private let diskRoot: URL
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var failed: Set<String> = []

    public init(service: any PhotoLibraryService, namespace: String) {
        self.service = service
        self.namespace = namespace
        memory.countLimit = 600
        memory.totalCostLimit = 320 * 1024 * 1024
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let sanitizedNamespace = namespace
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        diskRoot = base.appendingPathComponent("SynoPhotos/Thumbnails", isDirectory: true)
            .appendingPathComponent(sanitizedNamespace, isDirectory: true)
        try? FileManager.default.createDirectory(at: diskRoot, withIntermediateDirectories: true)
    }

    public func image(for item: PhotoItem, size: ThumbnailSize) async -> NSImage? {
        let key = cacheKey(item: item, size: size)
        if let cached = memory.object(forKey: key as NSString) { return cached }
        if failed.contains(key) { return nil }
        if let task = inflight[key] { return await task.value }

        let url = diskURL(for: key)
        let service = self.service
        let task = Task<NSImage?, Never> { [weak self] in
            if let data = try? Data(contentsOf: url), let image = NSImage(data: data) {
                return image
            }
            do {
                let data = try await service.thumbnailData(for: item, size: size)
                guard let image = NSImage(data: data) else { return nil }
                await self?.storeOnDisk(data: data, at: url)
                return image
            } catch {
                return nil
            }
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil
        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            memory.setObject(image, forKey: key as NSString, cost: cost)
        } else {
            failed.insert(key)
        }
        return image
    }

    /// Loads the original image (used by the viewer). Falls back to a large
    /// thumbnail when the original download fails.
    public func originalImage(for item: PhotoItem) async -> NSImage? {
        let key = cacheKey(item: item, sizeName: "orig")
        if let cached = memory.object(forKey: key as NSString) { return cached }
        if let task = inflight[key] { return await task.value }

        let url = diskURL(for: key)
        let service = self.service
        let task = Task<NSImage?, Never> { [weak self] in
            if let data = try? Data(contentsOf: url), let image = NSImage(data: data) {
                return image
            }
            do {
                let data = try await service.originalData(for: item)
                guard let image = NSImage(data: data) else { return nil }
                await self?.storeOnDisk(data: data, at: url)
                return image
            } catch {
                // Some NAS accounts are not allowed to download originals.
                // Fall back to the largest generated thumbnail.
                guard let data = try? await service.thumbnailData(for: item, size: .large),
                      let image = NSImage(data: data) else { return nil }
                return image
            }
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil
        if let image {
            memory.setObject(image, forKey: key as NSString,
                             cost: Int(image.size.width * image.size.height * 4))
        }
        return image
    }

    public func cachedImage(for item: PhotoItem) -> NSImage? {
        memory.object(forKey: cacheKey(item: item, size: .small) as NSString)
            ?? memory.object(forKey: cacheKey(item: item, size: .medium) as NSString)
    }

    public func prefetch(_ items: [PhotoItem], size: ThumbnailSize) {
        for item in items.prefix(40) {
            Task { _ = await image(for: item, size: size) }
        }
    }

    public func isEmpty(for item: PhotoItem) -> Bool {
        memory.object(forKey: cacheKey(item: item, size: .small) as NSString) == nil
    }

    public func clearAll() {
        memory.removeAllObjects()
        inflight.removeAll()
        failed.removeAll()
        try? FileManager.default.removeItem(at: diskRoot)
        try? FileManager.default.createDirectory(at: diskRoot, withIntermediateDirectories: true)
    }

    public func diskUsageBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: diskRoot,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: - Private

    private func storeOnDisk(data: Data, at url: URL) async {
        await Task.detached(priority: .utility) {
            try? data.write(to: url, options: .atomic)
        }.value
    }

    private func cacheKey(item: PhotoItem, size: ThumbnailSize) -> String {
        cacheKey(item: item, sizeName: size.apiValue)
    }

    private func cacheKey(item: PhotoItem, sizeName: String) -> String {
        let raw = "\(item.cacheKeyString)-\(sizeName)"
        return stableHash(raw)
    }

    private func diskURL(for key: String) -> URL {
        diskRoot.appendingPathComponent("\(key).img")
    }

    private func stableHash(_ value: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}
