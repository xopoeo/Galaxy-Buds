import SwiftUI

struct MoreView: View {
    @ObservedObject var bluetooth: BluetoothMonitor

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(selection: $bluetooth.refreshInterval) {
                        Text("手动刷新").tag(0)
                        Text("1 分钟").tag(60)
                        Text("5 分钟").tag(300)
                        Text("15 分钟").tag(900)
                        Text("30 分钟").tag(1800)
                    } label: {
                        Label("自动刷新电量", systemImage: "arrow.triangle.2.circlepath")
                    }
                } footer: {
                    Text("仅在应用打开时自动刷新。每次扫描最多 12 秒，首页保留最近一次读数。")
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    Toggle(isOn: $bluetooth.liveActivityEnabled) {
                        Label("锁屏和灵动岛电量", systemImage: "platter.filled.top.iphone")
                    }
                    .tint(Theme.accent)
                } footer: {
                    Text(liveActivityFooter)
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    NavigationLink {
                        DiagnosticsView(bluetooth: bluetooth)
                    } label: {
                        Label("蓝牙诊断与日志", systemImage: "stethoscope")
                    }
                    NavigationLink {
                        WidgetHelpView()
                    } label: {
                        Label("桌面小组件", systemImage: "square.grid.2x2")
                    }
                }
                .listRowBackground(Theme.cardFill)

                Section("关于") {
                    LabeledContent("版本", value: DeviceInfo.appVersion)
                    LabeledContent("适用设备", value: "Galaxy Buds FE（第一代）")
                }
                .listRowBackground(Theme.cardFill)
            }
            .screen()
            .navigationTitle("更多")
        }
    }
}

extension MoreView {
    var liveActivityFooter: String {
        if !bluetooth.liveActivityAllowed {
            return "系统没有允许实时活动。请在 iPhone「设置」中打开本应用的「实时活动」。"
        }
        return "在锁屏和灵动岛显示电量，只在应用刷新电量时更新，不会持续扫描。关闭后会立即结束，也能省电。"
    }
}

struct WidgetHelpView: View {
    var body: some View {
        List {
            Section("电量共享") {
                Label(Reading.defaults == nil ? "主应用无法访问共享容器" : "主应用可访问共享容器",
                      systemImage: Reading.defaults == nil ? "xmark.circle" : "checkmark.circle")
                Text("桌面小组件需要主应用和小组件共用下方的应用组，这要求签名用的描述文件包含「应用组」权限。通用型企业描述文件通常不包含，此时桌面小组件无法显示电量。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("没有应用组权限时，请使用「更多」里的「锁屏和灵动岛电量」，它不依赖应用组。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Reading.group).font(.footnote.monospaced()).textSelection(.enabled)
            }
            .listRowBackground(Theme.cardFill)
            Section("添加到主屏幕") {
                Text("长按主屏幕空白处，轻点「编辑」和「添加小组件」，搜索「耳机电量」并选择尺寸。")
                Text("小组件显示上次读取的数据和时间。打开应用刷新后，系统会安排更新。")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.cardFill)
        }
        .screen()
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
    }
}
