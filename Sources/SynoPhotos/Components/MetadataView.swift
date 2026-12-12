import SwiftUI
import SynoPhotosCore

struct InfoRow: View {
    let label: String
    let value: String
    var dark = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(dark ? Color.white.opacity(0.5) : Color.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(dark ? Color.white.opacity(0.92) : Color.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MetadataSection<Content: View>: View {
    let title: String
    var dark = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(dark ? Color.white.opacity(0.55) : Color.secondary)
                .textCase(.uppercase)
                .tracking(0.4)
            VStack(alignment: .leading, spacing: 7) {
                content
            }
        }
    }
}

struct MetadataContent: View {
    let item: PhotoItem
    var dark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            MetadataSection(title: "信息", dark: dark) {
                InfoRow(label: "拍摄时间", value: DisplayFormat.dateTime(item.time), dark: dark)
                if let indexed = item.indexedTime {
                    InfoRow(label: "添加时间", value: DisplayFormat.dateTime(indexed), dark: dark)
                }
                InfoRow(label: "类型", value: typeText, dark: dark)
                if let dimensions = DisplayFormat.dimensions(item.resolution) {
                    InfoRow(label: "尺寸", value: dimensions, dark: dark)
                }
                InfoRow(label: "文件大小", value: DisplayFormat.fileSize(item.filesize), dark: dark)
                if let duration = DisplayFormat.duration(item.duration) {
                    InfoRow(label: "时长", value: duration, dark: dark)
                }
                InfoRow(label: "文件名", value: item.filename, dark: dark)
            }

            if let exif = item.exif, !exif.isEmpty {
                MetadataSection(title: "相机", dark: dark) {
                    if let camera = exif.camera { InfoRow(label: "相机", value: camera, dark: dark) }
                    if let lens = exif.lens { InfoRow(label: "镜头", value: lens, dark: dark) }
                    if let aperture = exif.aperture { InfoRow(label: "光圈", value: aperture, dark: dark) }
                    if let exposure = exif.exposureTime { InfoRow(label: "快门", value: exposure, dark: dark) }
                    if let iso = exif.iso {
                        InfoRow(label: "ISO", value: iso.hasPrefix("ISO") ? iso : "ISO \(iso)", dark: dark)
                    }
                    if let focal = exif.focalLength { InfoRow(label: "焦距", value: focal, dark: dark) }
                    if let software = exif.software { InfoRow(label: "软件", value: software, dark: dark) }
                }
            }

            if let location = item.locationText {
                MetadataSection(title: "位置", dark: dark) {
                    InfoRow(label: "地点", value: location, dark: dark)
                    if let gps = item.additional?.gps {
                        InfoRow(label: "坐标", value: gps.coordinateText, dark: dark)
                    }
                }
            }

            if let tags = item.additional?.tags, !tags.isEmpty {
                MetadataSection(title: "标签", dark: dark) {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                            if let name = tag.name, !name.isEmpty {
                                Text(name)
                                    .font(.system(size: 11))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        dark ? Color.white.opacity(0.10) : Color.secondary.opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                }
            }

            if let description = item.additional?.itemDescription, !description.isEmpty {
                MetadataSection(title: "说明", dark: dark) {
                    Text(description)
                        .font(.system(size: 12))
                        .foregroundStyle(dark ? Color.white.opacity(0.85) : Color.primary)
                        .italic()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let persons = item.additional?.persons, !persons.isEmpty {
                MetadataSection(title: "人物", dark: dark) {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(persons.enumerated()), id: \.offset) { _, person in
                            if let name = person.name, !name.isEmpty {
                                Text(name)
                                    .font(.system(size: 11))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        dark ? Color.white.opacity(0.10) : Color.secondary.opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                }
            }
        }
    }

    private var typeText: String {
        if item.isVideo { return "视频" }
        if item.isLivePhoto { return "实况照片" }
        return "照片"
    }
}
