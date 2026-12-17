import Foundation

struct Reading: Codable {
    let date: Date
    let left: Int?
    let right: Int?
    let box: Int?
    var leftCharging: Bool?
    var rightCharging: Bool?
    var boxCharging: Bool?
    /// 识别出的耳机型号名称，小组件用它做标题。
    var deviceName: String?
    var artwork: String?

    static let originalGroup = "group.io.github.xopoeo.galaxybuds"

    /// 一个候选应用组，以及它在当前进程里能不能打开共享容器。
    struct GroupProbe {
        let name: String
        let source: String
        let accessible: Bool
    }

    /// 重签后实际授权的应用组可能和我们写在权限文件里的不同。
    /// 这里收集所有候选（签名工具写入的映射、描述文件授权的应用组、原始名称），
    /// 逐个试能否打开共享容器。
    static let probes: [GroupProbe] = {
        var seen = Set<String>()
        var list: [(String, String)] = []
        func add(_ name: String, _ source: String) {
            guard name.hasPrefix("group."), seen.insert(name).inserted else { return }
            list.append((name, source))
        }
        for bundle in [containingApp, Bundle.main].compactMap({ $0 }) {
            for name in bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? [] {
                add(name, "签名工具映射")
            }
            for name in provisionedGroups(in: bundle) { add(name, "描述文件") }
        }
        add(originalGroup, "默认")
        return list.map { entry in
            GroupProbe(name: entry.0, source: entry.1,
                       accessible: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: entry.0) != nil)
        }
    }()

    /// 实际使用的应用组。主应用和小组件各自计算：在能访问的候选里按名称排序取第一个，
    /// 两边拥有相同的应用组时就会选到同一个。
    static let group: String = {
        probes.filter(\.accessible).map(\.name).sorted().first ?? originalGroup
    }()

    private static var containingApp: Bundle? {
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "appex" else { return nil }
        return Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent())
    }

    /// 读取安装包内描述文件授权的应用组。
    private static func provisionedGroups(in bundle: Bundle) -> [String] {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return [] }
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>"),
              start.lowerBound < end.upperBound,
              let xml = text[start.lowerBound..<end.upperBound].data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        return groups
    }

    static let defaults: UserDefaults? = {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return nil }
        return UserDefaults(suiteName: group)
    }()

    static var latest: Reading? {
        guard let data = defaults?.data(forKey: "reading") else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static var cached: Reading? {
        guard let data = UserDefaults.standard.data(forKey: "reading") else { return latest }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? latest
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: "reading")
        Self.defaults?.set(data, forKey: "reading")
    }
}
