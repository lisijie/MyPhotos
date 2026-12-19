import SwiftUI
import MyPhotosCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("通用", systemImage: "slider.horizontal.3") }
            accountTab
                .tabItem { Label("账号", systemImage: "person.crop.circle") }
            aboutTab
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 560, height: 430)
        .padding(.top, 6)
        .background(AppTheme.windowBackground)
    }

    private var generalTab: some View {
        Form {
            Section("浏览") {
                Picker("分组方式", selection: Binding(
                    get: { model.groupMode },
                    set: { model.setGroupMode($0) }
                )) {
                    ForEach(GroupMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("缩略图大小")
                    Slider(value: Binding(get: { model.zoom }, set: { model.setZoom($0) }), in: 0...1)
                        .frame(maxWidth: 220)
                    Image(systemName: "photo")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }

                Toggle("启动时显示信息面板", isOn: Binding(
                    get: { model.inspectorVisible },
                    set: { model.setInspectorVisible($0) }
                ))
            }
            Section("缓存") {
                LabeledContent("图片缓存（缩略图 + 原图）") {
                    Text(DisplayFormat.fileSize(model.cacheUsage))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("刷新缓存大小") { model.refreshCacheUsage() }
                    Button("清除缓存", role: .destructive) { model.clearCache() }
                }
                Text("自动清理：缩略图最多 \(DisplayFormat.fileSize(ThumbnailStore.thumbnailDiskLimit))（30 天），原图最多 \(DisplayFormat.fileSize(ThumbnailStore.originalDiskLimit))（14 天）；超额时优先删除最久未访问的文件。加载失败的图片会自动退避重试。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("MyPhotos 使用 macOS 原生 SwiftUI 构建，缩略图与元数据均来自你的群晖 NAS。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var accountTab: some View {
        Form {
            if model.isDemo {
                Section("当前连接") {
                    LabeledContent("模式") { Text("演示图库") }
                    LabeledContent("账号") { Text("内置离线数据") }
                    Text("演示模式不使用网络。连接真实 NAS 后即可浏览你的照片。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button("退出演示") { model.signOut(removeAccount: false) }
                }
            } else if let saved = model.savedAccount {
                Section("当前连接") {
                    LabeledContent("服务器") {
                        Text(model.serverDisplay)
                            .textSelection(.enabled)
                    }
                    LabeledContent("账号") { Text(saved.username) }
                    LabeledContent("状态") {
                        HStack(spacing: 5) {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Text("已连接")
                        }
                    }
                }
                Section("操作") {
                    Button("刷新资料库") { model.refresh() }
                    Button("重新载入文件夹与人物") {
                        Task {
                            await model.loadCatalogs()
                            await model.reloadPeople()
                        }
                    }
                    Button("退出登录", role: .destructive) {
                        model.signOut(removeAccount: false)
                    }
                    Button("移除已保存账号", role: .destructive) {
                        model.signOut(removeAccount: true)
                    }
                }
                Section {
                    Text("退出登录会从钥匙串中删除保存的密码；移除账号还会清除服务器地址和用户名。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Text("尚未连接 NAS。")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 14) {
            AppLogo(size: 72)
                .padding(.top, 14)
            VStack(spacing: 4) {
                Text("MyPhotos")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("版本 1.0.0")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text("一个使用 SwiftUI 原生构建的群晖 Synology Photos 桌面客户端。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Divider().frame(width: 300).opacity(0.5)
            VStack(spacing: 5) {
                Text("界面灵感来自 macOS 照片 App。")
                Text("非 Synology 官方产品。使用非官方 Web API。")
                Text("请确保 NAS 已安装 Synology Photos 套件并启用相册服务。")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            Spacer()
            Button("打开缓存文件夹") {
                let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                    .appendingPathComponent("MyPhotos/Thumbnails", isDirectory: true)
                if let url {
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.link)
            .font(.system(size: 10))
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
    }
}
