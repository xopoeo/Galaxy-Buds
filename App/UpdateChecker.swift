import Foundation

/// 检查 GitHub 上是否有更新。版本号形如 “1.7.0.24”（营销版本 + 构建号），逐段按数字比较。
@MainActor
final class UpdateChecker: ObservableObject {
    struct Release: Equatable {
        let version: String
        let url: URL
    }

    enum State: Equatable {
        case idle, checking
        case upToDate(checked: Date)
        case available(Release)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private let owner = "xopoeo"
    private let repo = "Galaxy-Buds"
    private let session: URLSession
    /// 两次自动检查之间至少隔这么久。
    private let minInterval: TimeInterval = 6 * 3600
    private var lastChecked: Date?

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 本机版本：营销版本（CFBundleShortVersionString）加构建号（CFBundleVersion）。
    var currentVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short).\(build)"
    }

    var releaseURL: URL {
        URL(string: "https://github.com/\(owner)/\(repo)/releases/latest")!
    }

    /// 启动或回到前台时调用：距上次检查够久才真正发请求。
    func checkIfDue() {
        if let last = lastChecked, Date().timeIntervalSince(last) < minInterval { return }
        Task { await check() }
    }

    func check() async {
        if case .checking = state { return }
        state = .checking
        do {
            let latest = try await fetchLatest()
            lastChecked = Date()
            if Self.compare(latest.version, currentVersion) > 0 {
                state = .available(latest)
            } else {
                state = .upToDate(checked: Date())
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func fetchLatest() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateError.badResponse
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard let version = Self.extractVersion(release) else { throw UpdateError.noVersion }
        return Release(version: version, url: releaseURL)
    }

    /// 从 release 的说明里读 “<!-- version: x -->” 标记，没有就退回用标题或 tag。
    static func extractVersion(_ release: GitHubRelease) -> String? {
        if let body = release.body,
           let range = body.range(of: #"version:\s*([0-9][0-9.]*)"#, options: .regularExpression) {
            let marker = String(body[range])
            if let v = marker.range(of: #"[0-9][0-9.]*"#, options: .regularExpression) {
                return String(marker[v])
            }
        }
        for text in [release.name, release.tagName].compactMap({ $0 }) {
            if let v = text.range(of: #"[0-9]+(\.[0-9]+)+"#, options: .regularExpression) {
                return String(text[v])
            }
        }
        return nil
    }

    /// 逐段比较点分版本号。返回 1 表示 a 更新，-1 表示 b 更新，0 相等。
    static func compare(_ a: String, _ b: String) -> Int {
        let lhs = a.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(lhs.count, rhs.count) {
            let l = i < lhs.count ? lhs[i] : 0
            let r = i < rhs.count ? rhs[i] : 0
            if l != r { return l > r ? 1 : -1 }
        }
        return 0
    }

    enum UpdateError: LocalizedError {
        case badResponse, noVersion
        var errorDescription: String? {
            switch self {
            case .badResponse: return "无法连接 GitHub"
            case .noVersion: return "未能识别最新版本号"
            }
        }
    }
}

struct GitHubRelease: Decodable {
    let name: String?
    let tagName: String?
    let body: String?

    enum CodingKeys: String, CodingKey {
        case name, body
        case tagName = "tag_name"
    }
}
