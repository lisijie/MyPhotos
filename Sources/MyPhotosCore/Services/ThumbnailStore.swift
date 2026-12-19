import AppKit
import CoreImage
import Foundation

/// Limits simultaneous image network requests so a slow NAS is not flooded by
/// prefetching plus visible cells.
private actor AsyncSemaphore {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        available = max(1, limit)
    }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            available += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// Two-level (memory + disk) image cache with request coalescing, a global
/// network gate, bounded disk use and failure backoff.
@MainActor
public final class ThumbnailStore {
    public let service: any PhotoLibraryService
    public let namespace: String

    public static let thumbnailDiskLimit: Int64 = 1_500_000_000
    public static let originalDiskLimit: Int64 = 4_000_000_000

    private let thumbnailMemory = NSCache<NSString, NSImage>()
    private let originalMemory = NSCache<NSString, NSImage>()
    private let diskRoot: URL
    private let originalDiskRoot: URL
    private let networkGate = AsyncSemaphore(limit: 6)

    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var failures: [String: Failure] = [:]
    private var writesSinceMaintenance = 0

    private let thumbnailMaxAge: TimeInterval = 30 * 24 * 60 * 60
    private let originalMaxAge: TimeInterval = 14 * 24 * 60 * 60

    private struct Failure {
        var attempts: Int
        var nextRetry: Date
    }

    public init(service: any PhotoLibraryService, namespace: String) {
        self.service = service
        self.namespace = namespace

        thumbnailMemory.countLimit = 600
        thumbnailMemory.totalCostLimit = 320 * 1024 * 1024
        originalMemory.countLimit = 30
        originalMemory.totalCostLimit = 384 * 1024 * 1024

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let sanitizedNamespace = namespace
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        diskRoot = base.appendingPathComponent("MyPhotos/Thumbnails", isDirectory: true)
            .appendingPathComponent(sanitizedNamespace, isDirectory: true)
        originalDiskRoot = base.appendingPathComponent("MyPhotos/Originals", isDirectory: true)
            .appendingPathComponent(sanitizedNamespace, isDirectory: true)
        try? FileManager.default.createDirectory(at: diskRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: originalDiskRoot, withIntermediateDirectories: true)

        scheduleMaintenance()
    }

    public func image(for item: PhotoItem, size: ThumbnailSize,
                      forceRetry: Bool = false) async -> NSImage? {
        let key = cacheKey(item: item, size: size)
        let service = self.service
        return await loadThumbnailImage(key: key, preferHDR: size == .large,
                                        forceRetry: forceRetry) {
            try await service.thumbnailData(for: item, size: size)
        }
    }

    /// Person avatars use the same memory/disk cache, network gate, request
    /// coalescing and failure backoff as item thumbnails, but are fetched with
    /// `type="person"` and the person's own `additional.thumbnail.cache_key`.
    public func image(for person: PhotoPerson, space: PhotoSpace,
                      forceRetry: Bool = false) async -> NSImage? {
        let key = cacheKey(person: person, space: space)
        let service = self.service
        return await loadThumbnailImage(key: key, preferHDR: false,
                                        forceRetry: forceRetry) {
            try await service.personThumbnailData(for: person, space: space)
        }
    }

    private func loadThumbnailImage(
        key: String,
        preferHDR: Bool,
        forceRetry: Bool,
        fetch: @escaping @Sendable () async throws -> Data
    ) async -> NSImage? {
        if let cached = thumbnailMemory.object(forKey: key as NSString) { return cached }
        if forceRetry { failures.removeValue(forKey: key) }
        if let failure = failures[key], failure.nextRetry > Date() { return nil }
        if let task = inflight[key] { return await task.value }

        let url = diskURL(for: key)
        let gate = networkGate
        let task = Task<NSImage?, Never> { [weak self] in
            if let data = try? Data(contentsOf: url),
               let image = Self.decode(data, preferHDR: preferHDR) {
                Self.touch(url)
                return image
            }

            await gate.acquire()
            let data: Data
            do {
                data = try await fetch()
            } catch {
                await gate.release()
                return nil
            }
            await gate.release()

            guard let image = Self.decode(data, preferHDR: preferHDR) else { return nil }
            await self?.storeOnDisk(data: data, at: url, original: false)
            return image
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil

        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            thumbnailMemory.setObject(image, forKey: key as NSString, cost: cost)
            // One successful request means the NAS is reachable again; let all
            // cells that failed during an outage retry immediately.
            if !failures.isEmpty { failures.removeAll() }
        } else {
            recordFailure(for: key)
        }
        return image
    }

    /// Loads the original image (used by the viewer). Falls back to a large
    /// thumbnail when the original download fails.
    public func originalImage(for item: PhotoItem) async -> NSImage? {
        let key = cacheKey(item: item, sizeName: "orig")
        if let cached = originalMemory.object(forKey: key as NSString) { return cached }
        if let task = inflight[key] { return await task.value }

        let url = originalDiskRoot.appendingPathComponent("\(key).img")
        let service = self.service
        let gate = networkGate
        let task = Task<NSImage?, Never> { [weak self] in
            if let data = try? Data(contentsOf: url),
               let image = Self.decode(data, preferHDR: true) {
                Self.touch(url)
                return image
            }

            await gate.acquire()
            let data: Data
            do {
                data = try await service.originalData(for: item)
            } catch {
                await gate.release()
                // Some NAS accounts are not allowed to download originals.
                // Use the largest generated thumbnail instead.
                return await self?.image(for: item, size: .large)
            }
            await gate.release()

            guard let image = Self.decode(data, preferHDR: true) else { return nil }
            await self?.storeOnDisk(data: data, at: url, original: true)
            return image
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil

        if let image {
            originalMemory.setObject(image, forKey: key as NSString,
                                     cost: Int(image.size.width * image.size.height * 4))
        }
        return image
    }

    public func cachedImage(for item: PhotoItem) -> NSImage? {
        thumbnailMemory.object(forKey: cacheKey(item: item, size: .small) as NSString)
            ?? thumbnailMemory.object(forKey: cacheKey(item: item, size: .medium) as NSString)
    }

    /// Warms the grid cache with a bounded number of requests. The grid itself
    /// uses `.small`, so prefetch must use the same size to be useful.
    public func prefetch(_ items: [PhotoItem], size: ThumbnailSize = .small,
                         limit: Int = 40, concurrency: Int = 4) {
        let slice = Array(items.prefix(limit))
        guard !slice.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                var next = 0
                let initial = min(max(1, concurrency), slice.count)
                for _ in 0..<initial {
                    let item = slice[next]
                    next += 1
                    group.addTask { _ = await self.image(for: item, size: size) }
                }
                while await group.next() != nil {
                    guard next < slice.count else { continue }
                    let item = slice[next]
                    next += 1
                    group.addTask { _ = await self.image(for: item, size: size) }
                }
            }
        }
    }

    public func isEmpty(for item: PhotoItem) -> Bool {
        thumbnailMemory.object(forKey: cacheKey(item: item, size: .small) as NSString) == nil
    }

    public func clearFailures() {
        failures.removeAll()
    }

    public var hasFailures: Bool { !failures.isEmpty }

    public func clearAll() {
        thumbnailMemory.removeAllObjects()
        originalMemory.removeAllObjects()
        inflight.removeAll()
        failures.removeAll()
        try? FileManager.default.removeItem(at: diskRoot)
        try? FileManager.default.removeItem(at: originalDiskRoot)
        try? FileManager.default.createDirectory(at: diskRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: originalDiskRoot, withIntermediateDirectories: true)
        writesSinceMaintenance = 0
    }

    public func diskUsageBytes() -> Int64 {
        Self.diskUsage(root: diskRoot) + Self.diskUsage(root: originalDiskRoot)
    }

    // MARK: - Disk

    private func storeOnDisk(data: Data, at url: URL, original: Bool) async {
        await Task.detached(priority: .utility) {
            try? data.write(to: url, options: .atomic)
        }.value
        writesSinceMaintenance += 1
        if writesSinceMaintenance >= 50 {
            writesSinceMaintenance = 0
            scheduleMaintenance()
        }
    }

    private func scheduleMaintenance() {
        let thumbnails = diskRoot
        let originals = originalDiskRoot
        let thumbnailLimit = Self.thumbnailDiskLimit
        let originalLimit = Self.originalDiskLimit
        let thumbnailAge = thumbnailMaxAge
        let originalAge = originalMaxAge
        Task.detached(priority: .utility) {
            Self.prune(root: thumbnails, maxBytes: thumbnailLimit, maxAge: thumbnailAge)
            Self.prune(root: originals, maxBytes: originalLimit, maxAge: originalAge)
        }
    }

    nonisolated private static func prune(root: URL, maxBytes: Int64, maxAge: TimeInterval) {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let cutoff = Date().addingTimeInterval(-maxAge)
        var entries: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0

        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .fileSizeKey, .contentModificationDateKey
            ]), values.isRegularFile == true else { continue }
            let date = values.contentModificationDate ?? .distantPast
            let size = Int64(values.fileSize ?? 0)
            if date < cutoff {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            entries.append((url, size, date))
            total += size
        }

        guard total > maxBytes else { return }
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard total > maxBytes else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    nonisolated private static func diskUsage(root: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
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

    nonisolated private static func touch(_ url: URL) {
        Task.detached(priority: .utility) {
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()], ofItemAtPath: url.path
            )
        }
    }

    // MARK: - Failure backoff

    private func recordFailure(for key: String) {
        let attempts = (failures[key]?.attempts ?? 0) + 1
        let exponent = Double(min(attempts - 1, 5))
        let delay = min(60, 5 * pow(2, exponent))
        failures[key] = Failure(attempts: attempts,
                                nextRetry: Date().addingTimeInterval(delay))
    }

    // MARK: - Keys

    /// Decode with the HDR gain map applied when the file carries one. Plain
    /// `NSImage(data:)` only reads the SDR base image, which makes HDR originals
    /// look darker than the NAS thumbnail.
    private static func decode(_ data: Data, preferHDR: Bool) -> NSImage? {
        if preferHDR,
           let ciImage = CIImage(data: data, options: [
               .expandToHDR: true,
               .applyOrientationProperty: true,
           ]) {
            let image = NSImage(size: NSSize(width: ciImage.extent.width,
                                             height: ciImage.extent.height))
            image.addRepresentation(NSCIImageRep(ciImage: ciImage))
            return image
        }
        return NSImage(data: data)
    }

    private func cacheKey(item: PhotoItem, size: ThumbnailSize) -> String {
        cacheKey(item: item, sizeName: size.apiValue)
    }

    private func cacheKey(item: PhotoItem, sizeName: String) -> String {
        let raw = "\(item.cacheKeyString)-\(sizeName)"
        return stableHash(raw)
    }

    private func cacheKey(person: PhotoPerson, space: PhotoSpace) -> String {
        let raw = "person-\(namespace)-\(space.rawValue)-\(person.id)-" +
            "\(person.thumbnailCacheKey ?? "none")"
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
