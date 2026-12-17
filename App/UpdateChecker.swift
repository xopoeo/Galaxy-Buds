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
            if VersionCheck.compare(latest.version, currentVersion) > 0 {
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
        guard let version = VersionCheck.extractVersion(release) else { throw UpdateError.noVersion }
        return Release(version: version, url: releaseURL)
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
