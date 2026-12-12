import SwiftUI
import MyPhotosCore

struct AddToAlbumSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var newAlbumName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("添加到相册")
                    .font(.system(size: 20, weight: .semibold))
                Spacer()
                Text("已选 \(model.albumItemsToAdd.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Text("选择一个已有相册，或新建相册后添加。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Group {
                if model.albums.isEmpty {
                    Text("还没有可用相册")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 70)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(model.albums) { album in
                                Button {
                                    model.addToAlbum(album)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "rectangle.stack")
                                            .foregroundStyle(.secondary)
                                            .frame(width: 20)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(album.name)
                                                .font(.system(size: 13, weight: .medium))
                                                .lineLimit(1)
                                            Text("\(album.itemCount) 项")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                    .background(.secondary.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .disabled(model.isAddingToAlbum)
                            }
                        }
                    }
                    .frame(maxHeight: 250)
                }
            }

            Divider()

            Text("新建相册")
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 8) {
                TextField("相册名称", text: $newAlbumName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.createAlbumAndAdd(named: newAlbumName) }
                Button("新建并添加") {
                    model.createAlbumAndAdd(named: newAlbumName)
                }
                .disabled(newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || model.isAddingToAlbum)
            }

            if let error = model.albumMutationError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            HStack {
                if model.isAddingToAlbum {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button("取消") {
                    model.cancelAddToAlbum()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(model.isAddingToAlbum)
            }
        }
        .padding(22)
        .frame(width: 480)
        .interactiveDismissDisabled(model.isAddingToAlbum)
    }
}
