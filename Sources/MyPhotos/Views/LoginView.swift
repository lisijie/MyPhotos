import AppKit
import SwiftUI
import MyPhotosCore

enum LoginArtwork {
    static let hero: NSImage? = {
        let width = 1200
        let height = 1600
        if let data = DemoPhotoLibrary.heroImageData(width: width, height: height),
           let image = NSImage(data: data) {
            return image
        }
        guard let cgImage = DemoArtwork.render(seed: 0xA17C0DE, width: width, height: height) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }()
}

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var allowSelfSigned = true
    @State private var rememberPassword = true
    @FocusState private var focusedField: Field?
    @FocusState private var otpFocused: Bool

    private enum Field { case server, username, password, otp }

    private var isConnecting: Bool { model.sessionState == .connecting }
    private var needsOTP: Bool { model.sessionState == .needsOTP }

    var body: some View {
        HStack(spacing: 0) {
            heroPanel
                .frame(width: 500)
                .frame(maxHeight: .infinity)
            formPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppTheme.contentBackground(for: colorScheme).ignoresSafeArea())
        .ignoresSafeArea()
        // Keep the titlebar transparent and let the hero/form content reach the
        // top edge, matching the main window's chrome. Without the (empty)
        // toolbar the window keeps the lighter system titlebar material.
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar { }
        .background(WindowVibrancyConfigurator())
        .onAppear(perform: prefill)
    }

    private var heroPanel: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                if let hero = LoginArtwork.hero {
                    Image(nsImage: hero)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    AppTheme.brandGradient
                }
                LinearGradient(
                    colors: [.black.opacity(0.05), .black.opacity(0.30), .black.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                heroContent
                    .frame(width: max(0, proxy.size.width - 76), alignment: .leading)
                    .padding(.leading, 38)
                    .padding(.bottom, 38)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(.white.opacity(0.08))
                    .frame(width: 1)
            }
        }
    }

    private var heroContent: some View {
            VStack(alignment: .leading, spacing: 18) {
                AppLogo(size: 58)
                VStack(alignment: .leading, spacing: 7) {
                    Text("MyPhotos")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("你的群晖照片，原生的 Mac 体验")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                }
                VStack(alignment: .leading, spacing: 9) {
                    heroBullet("photo.on.rectangle.angled", "共享空间时间线与文件夹浏览")
                    heroBullet("heart", "收藏、搜索与人物")
                    heroBullet("arrow.down.circle", "原图下载与批量导出")
                    heroBullet("person.2", "人物、视频与实况分类")
                }
                .padding(.top, 6)
                Text("非官方客户端 · 使用 Synology Photos Web API")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heroBullet(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 18)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.72))
        }
    }

    private var formPanel: some View {
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(needsOTP ? "两步验证" : "连接到群晖 NAS")
                        .font(.system(size: 24, weight: .semibold))
                    Text(needsOTP
                         ? "请输入身份验证器应用中的 6 位验证码。"
                         : "使用 DSM 账号登录 Synology Photos。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                if needsOTP {
                    otpForm
                } else {
                    credentialsForm
                }

                if !needsOTP {
                    VStack(spacing: 10) {
                        Button(action: connect) {
                            HStack(spacing: 8) {
                                if isConnecting {
                                    ProgressView().controlSize(.small)
                                }
                                Text(isConnecting ? "正在连接…" : "连接")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(isConnecting)
                        .keyboardShortcut(.defaultAction)

                        Button(action: { model.startDemo() }) {
                            Label("浏览演示图库", systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(isConnecting)
                    }
                } else {
                    Button(action: { Task { await model.submitOTP() } }) {
                        HStack(spacing: 8) {
                            if isConnecting { ProgressView().controlSize(.small) }
                            Text(isConnecting ? "正在验证…" : "验证并连接")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isConnecting || model.pendingOTP.isEmpty)
                    .keyboardShortcut(.defaultAction)

                    Button("返回") { model.cancelOTP() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield")
                    Text("密码仅保存在本机钥匙串，不会发送到群晖以外的服务器。")
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 380, alignment: .leading)
            .padding(.horizontal, 56)
            .padding(.vertical, 48)
            .frame(maxWidth: .infinity)
            .frame(minHeight: geo.size.height, alignment: .center)
        }
        .scrollIndicators(.hidden)
        .onChange(of: needsOTP) { _, value in
            if value { otpFocused = true }
        }
        }
    }

    private var credentialsForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldLabel("服务器地址")
            inputField {
                TextField("https://192.168.1.10:5001", text: $server)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .server)
                    .onSubmit { focusedField = .username }
            }

            fieldLabel("账号")
            inputField {
                TextField("DSM 用户名", text: $username)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .username)
                    .onSubmit { focusedField = .password }
            }

            fieldLabel("密码")
            inputField {
                SecureField("DSM 密码", text: $password)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .password)
                    .onSubmit { connect() }
            }

            VStack(alignment: .leading, spacing: 9) {
                Toggle("信任自签名证书", isOn: $allowSelfSigned)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                Toggle("记住密码", isOn: $rememberPassword)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .help("密码保存在 macOS 钥匙串中")
            }
            .padding(.top, 2)

            Text("如果 NAS 使用自签名 HTTPS 证书，请开启“信任自签名证书”。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            if let error = model.loginError {
                errorBanner(error)
            }
        }
    }

    private var otpForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldLabel("验证码")
            inputField {
                TextField("6 位验证码", text: Binding(
                    get: { model.pendingOTP },
                    set: { model.pendingOTP = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .medium, design: .monospaced))
                .focused($otpFocused)
                .onSubmit { Task { await model.submitOTP() } }
            }
            if let error = model.loginError {
                errorBanner(error)
            }
            Text("在身份验证器应用中查看，或使用 NAS 绑定的设备验证。")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
    }

    private func inputField<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
            )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
    }

    private func prefill() {
        if let saved = model.savedAccount {
            server = saved.server
            username = saved.username
            allowSelfSigned = saved.allowSelfSigned
            rememberPassword = saved.rememberPassword
        }
        if model.sessionState == .needsOTP {
            otpFocused = true
        } else if server.isEmpty {
            focusedField = .server
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        Task {
            await model.connect(server: server, username: username, password: password,
                                allowSelfSigned: allowSelfSigned,
                                rememberPassword: rememberPassword)
        }
    }
}
