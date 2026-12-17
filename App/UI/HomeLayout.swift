import SwiftUI
import Observation

enum HomeBlock: String, CaseIterable, Identifiable {
    case levels = "耳机电量"
    case power = "续航与使用"
    case trip = "出行检查"
    case recent = "近期曲线"
    case controls = "噪声控制"
    var id: String { rawValue }
}

@Observable final class HomeLayout {
    static let shared = HomeLayout()
    var order: [HomeBlock] {
        didSet { UserDefaults.standard.set(order.map(\.rawValue), forKey: "dashboardOrder") }
    }
    var hidden: Set<HomeBlock> {
        didSet { UserDefaults.standard.set(hidden.map(\.rawValue), forKey: "dashboardHidden") }
    }
    init() { order = []; hidden = []; reload() }
    func reload() {
        var items = [HomeBlock]()
        for value in UserDefaults.standard.stringArray(forKey: "dashboardOrder") ?? [] {
            if let block = HomeBlock(rawValue: value), !items.contains(block) { items.append(block) }
        }
        order = items + HomeBlock.allCases.filter { !items.contains($0) }
        hidden = Set((UserDefaults.standard.stringArray(forKey: "dashboardHidden") ?? []).compactMap(HomeBlock.init(rawValue:))).subtracting([.levels])
    }
}

struct LayoutEditor: View {
    private let layout = HomeLayout.shared
    var body: some View {
        List {
            Section {
                ForEach(layout.order) { item in
                    HStack {
                        Button {
                            if layout.hidden.contains(item) { layout.hidden.remove(item) }
                            else { layout.hidden.insert(item) }
                        } label: {
                            Image(systemName: layout.hidden.contains(item) ? "eye.slash" : "eye")
                                .frame(width: 32, height: 32)
                        }.buttonStyle(.borderless).disabled(item == .levels)
                            .accessibilityLabel(layout.hidden.contains(item) ? "显示" : "隐藏")
                        Text(item.rawValue)
                    }
                }.onMove { source, offset in layout.order.move(fromOffsets: source, toOffset: offset) }
            } footer: {
                Text("拖动右侧排序，轻点眼睛隐藏。耳机电量始终保留，其余卡片还需满足对应显示条件。")
            }
            Button("恢复默认布局") { layout.order = HomeBlock.allCases; layout.hidden = [] }
        }.environment(\.editMode, .constant(.active)).navigationTitle("自定义首页")
    }
}
