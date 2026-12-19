import Foundation

/// Error returned by a DSM API inside a `success: false` envelope.
public struct DSMServerError: LocalizedError, Sendable {
    public let code: Int
    public let api: String

    public init(code: Int, api: String) {
        self.code = code
        self.api = api
    }

    public var errorDescription: String? {
        switch code {
        case 100: return "NAS 返回了未知错误。"
        case 101: return "请求参数不正确（代码 101）。"
        case 102: return "NAS 上找不到该 API（代码 102），请确认已安装 Synology Photos。"
        case 103: return "NAS 不支持该操作（代码 103）。"
        case 104: return "NAS 不支持该 API 版本（代码 104）。"
        case 105: return "当前账号没有执行该操作的权限。"
        case 106: return "登录会话已超时，请重新连接。"
        case 107: return "登录会话被中断，请重新连接。"
        case 119: return "登录会话已失效，请重新连接。"
        case 803: return "没有该共享空间文件夹的访问权限（代码 803）。"
        case 400: return "账号或密码错误。"
        case 401: return "访客账号已被停用。"
        case 402: return "账号已被停用。"
        case 403: return "需要两步验证或没有权限。"
        case 404: return "需要两步验证。"
        case 407: return "当前 IP 已被 NAS 禁止访问。"
        case 409: return "密码已过期，请在 DSM 中修改。"
        default: return "NAS 返回错误（代码 \(code)）。"
        }
    }

    public var isAuthenticationExpired: Bool {
        [106, 107, 119].contains(code)
    }

    /// Whether a fresh login followed by one retry may recover this error.
    ///
    /// Photos normally reports an invalid session as 106/107/119, but a Shared
    /// Space folder request can also answer 803 ("no folder permission") when
    /// DSM has discarded the session, for example after a NAS reboot. Retry
    /// once with a new session; a persistent 803 is a real permission error.
    public var canRetryAfterReauthentication: Bool {
        isAuthenticationExpired || code == 803
    }
}

public enum SynologyAuthError: LocalizedError, Sendable {
    case invalidServer
    case invalidCredentials
    case otpRequired
    case otpInvalid
    case accountDisabled
    case ipBlocked
    case http(Int)
    case network(String)
    case server(code: Int, message: String)
    case notConnected

    public var errorDescription: String? {
        switch self {
        case .invalidServer:
            return "服务器地址无效，请填写形如 https://192.168.1.10:5001 的地址。"
        case .invalidCredentials:
            return "账号或密码错误，请重试。"
        case .otpRequired:
            return "该账号启用了两步验证，请输入验证码。"
        case .otpInvalid:
            return "两步验证码不正确或已过期。"
        case .accountDisabled:
            return "该账号已被停用。"
        case .ipBlocked:
            return "当前 IP 已被 NAS 禁止登录。"
        case .http(let status):
            return "服务器返回 HTTP \(status)，请检查地址与端口。"
        case .network(let message):
            return "无法连接 NAS：\(message)"
        case .server(_, let message):
            return message
        case .notConnected:
            return "尚未连接 NAS。"
        }
    }
}


public extension Notification.Name {
    /// Posted when an automatic re-login fails and the user must sign in again.
    static let synologyLoginRequired = Notification.Name("com.myphotos.mac.loginRequired")
}
