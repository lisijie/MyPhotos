import Foundation

/// Synology's multi-item download endpoint returns a ZIP archive for most
/// requests. When the viewer asks for a single original we still unpack it
/// transparently.
public enum ZipExtractor {
    public enum Error: Swift.Error, LocalizedError {
        case toolMissing
        case failed(String)
        case emptyArchive

        public var errorDescription: String? {
            switch self {
            case .toolMissing: return "找不到系统解压工具。"
            case .failed(let message): return "解压下载内容失败：\(message)"
            case .emptyArchive: return "下载的压缩包中没有文件。"
            }
        }
    }

    public static func isZip(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06])
    }

    /// Extracts the largest file from a ZIP archive. Downloads are usually a
    /// single photo, so this is enough for the viewer.
    public static func extractLargestFile(from data: Data) throws -> Data {
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory
            .appendingPathComponent("SynoPhotosUnzip-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: work) }

        let archive = work.appendingPathComponent("download.zip")
        try data.write(to: archive)

        let unzip = URL(fileURLWithPath: "/usr/bin/unzip")
        guard fileManager.isExecutableFile(atPath: unzip.path) else { throw Error.toolMissing }

        let output = work.appendingPathComponent("out", isDirectory: true)
        try fileManager.createDirectory(at: output, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = unzip
        process.arguments = ["-qq", "-o", archive.path, "-d", output.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw Error.failed(message.isEmpty ? "unzip 退出码 \(process.terminationStatus)" : message)
        }

        guard let enumerator = fileManager.enumerator(
            at: output,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { throw Error.emptyArchive }

        var best: (URL, Int)?
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            let size = values?.fileSize ?? 0
            if best == nil || size > best!.1 { best = (url, size) }
        }
        guard let best else { throw Error.emptyArchive }
        return try Data(contentsOf: best.0)
    }
}
