import Foundation

/// GitHub release 的精简字段。
struct GitHubRelease: Decodable {
    let name: String?
    let tagName: String?
    let body: String?

    enum CodingKeys: String, CodingKey {
        case name, body
        case tagName = "tag_name"
    }
}

/// 版本号解析和比较。纯 Foundation，方便单元测试，不依赖 Combine。
/// 版本号形如 “1.7.0.24”（营销版本 + 构建号），逐段按数字比较。
enum VersionCheck {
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
}
